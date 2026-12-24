# klp-tools

`klp` loads livepatches on a node running a linux-klp kernel, reports the node's current status, and
applies mitigations. The newest installed livepatch loads automatically at boot and after each
upgrade.

## Commands

| Command | What it does |
|---|---|
| `klp status` | Shows the running kernel, its livepatch and the patches in it, and whether a reboot or a mitigation is needed. |
| `klp check [options]` | Prints one line and sets an exit code, for monitoring. See [Monitoring](#monitoring). |
| `klp check-mitigations` | Lists the mitigations this kernel currently needs and whether each one is in place. |
| `klp mitigate [-y] <CVE>` | Shows a mitigation's details, asks, then applies it. `-y` skips the question. Use `all` for every mitigation this kernel currently needs. |
| `klp mitigate --done <CVE> [note]` | Records a mitigation you applied by hand. |
| `klp mitigate --ignore <CVE> [note]` | Records that a CVE doesn't matter on this node, and stops alerts for it. |
| `klp unmitigate <CVE>` | Undoes any of the above, except work you did by hand. |
| `klp apply` | Loads the newest installed livepatch. Normally automatic. |

On Alpine, a kernel upgrade removes the running kernel's modules. `klp keep` saves a copy of them
and `klp restore` puts them back after the upgrade, so they can still be loaded until the reboot.
Both are triggered automatically, `klp keep` at boot and `klp restore` by a new kernel install, and
do not need to be run by a user.

`klp apply`, `klp mitigate` and `klp unmitigate` need root. The others don't.

### Exit codes

- `klp check`: 0 OK, 1 warning, 2 critical, 3 unknown.
- `klp status`: 1 while a livepatch is waiting to load, is still loading or is blocked, otherwise 0.
- `klp check-mitigations`: 1 if a mitigation is missing or can't be checked, otherwise 0.

## Monitoring

`klp check` works as a plugin for Naemon, Nagios and similar. Run it on the node, for example from
NRPE:

```
command[check_klp]=/usr/sbin/klp check --online
```

| Option | Effect |
|---|---|
| `--online` | Also compares the node with what its channel has now, for nodes that aren't upgraded automatically. It downloads one small file and sends nothing about the node. |
| `--grace HOURS` | How long a new package can be out before it causes an alert if it isn't installed. The default is 26. |
| `--mitigated-ok` | Doesn't warn about a mitigated CVE when a fixed kernel is available. |
| `--unfixed` | Warns about serious CVEs that have no fix or mitigation yet. |

### Livepatches and kernels

| Situation | Exit | Result |
|---|---|---|
| Newest installed livepatch active, nothing pending | 0 | OK |
| Routine new kernel installed, not rebooted yet | 0 | OK (mentioned) |
| Livepatch still being applied | 1 | Warning |
| Livepatch installed but not applied, or blocked | 2 | Critical |
| Livepatches for this kernel have ended or end within 14 days, and a newer kernel is available | 1 | Warning |
| Another kernel running, linux-klp installed | 1 | Warning: reboot |
| No linux-klp kernel running or installed | 3 | Unknown |
| No channel data installed (`klp-mitigations`) | 3 | Unknown |

### Serious CVEs that aren't livepatched

CVEs recorded with `klp mitigate --ignore` are skipped. For each of the others:

| Situation | Exit | Result |
|---|---|---|
| Fixed kernel available, not mitigated | 2 | Critical: reboot |
| Fixed kernel available, mitigated | 1 | Warning: reboot (with `--mitigated-ok`: 0, OK) |
| Mitigation available, not applied | 2 | Critical: apply it |
| Mitigated, no fixed kernel yet | 0 | OK (mentioned) |
| No fixed kernel or mitigation yet | 0 | OK (mentioned) (with `--unfixed`: 1, warning) |

- Critical is for CVEs that are known to be exploited or likely to be. For other serious network
  CVEs, it's a warning instead.
- A fixed kernel or mitigation that isn't installed yet only counts after the grace period.

### With `--online`

| Situation | Exit | Result |
|---|---|---|
| Newer livepatch out, not installed, within the grace period | 0 | OK (mentioned) |
| Newer livepatch out, not installed, after the grace period | 2 | Critical: upgrade |
| Channel status unreachable, or over 7 days old | 3 | Unknown |

If `klp check` finds several problems, the exit code is for the most serious one, in the order
critical, warning, unknown. The line lists them all.

## Environment variables

| Variable | Default | What it sets |
|---|---|---|
| `KLP_STATUS_URL` | `https://canary.nuvoletta.net/status` | Where `klp check --online` gets the channel's status, for example a local mirror. It downloads `<channel>.tsv` from there. |
| `KLP_MITIGATIONS_IGNORE` | `/etc/klp/mitigations.ignore` | The file where `--done` and `--ignore` are recorded. Set it for every `klp` command, including the monitoring check. |

The script reads other `KLP_` variables too. They are for testing it and may change.

## Files

| Path | What it is |
|---|---|
| `/usr/share/klp/status.tsv` | The channel's name, kernels and serious CVEs, from `klp-mitigations`. |
| `/usr/share/klp/mitigations.txt` | Details of the channel's mitigations, from `klp-mitigations`. |
| `/etc/klp/mitigations.ignore` | What `--done` and `--ignore` recorded, one CVE per line. |
| `/etc/modprobe.d/klp-<CVE>.conf`, `/etc/sysctl.d/90-klp-<CVE>.conf` | Mitigations applied by `klp mitigate`. |
| `/var/lib/klp/failed` | Names a livepatch that didn't finish loading before a reboot, so isn't tried again. Remove it to retry. |

If you [build and host your own packages](../BUILDING.md), you won't have the files from
`klp-mitigations`, so `klp mitigate`, `klp check-mitigations` and most of `klp check` won't work.
