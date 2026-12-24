# linux-klp: a livepatchable Alpine kernel

linux-klp is Alpine's `linux-lts` kernel with the `virt` configuration, built with livepatch
support for x86_64 virtual machines. Security fixes ship as signed, cumulative livepatch modules,
so a node picks up most fixes without a reboot.

This repository holds what's needed to build the kernel and its livepatches. It shows what
the public canary channel serves now: one kernel's build files, and the livepatch patches for the
kernels canary carries. Source for older and retired releases is published on
[kernel.nuvoletta.net](https://kernel.nuvoletta.net).

## How to use it

### Installing

On Alpine 3.22 or newer, x86_64:

```sh
wget -qO- https://kernel.nuvoletta.net/install.sh | sh
```

This adds the canary repository and its signing keys (the current one and the next),
installs `linux-klp`, `linux-klp-livepatch`, `klp-tools` with its boot service
(`klp-tools-openrc`) and the `klp-mitigations` list, and sets the kernel as the boot default.
It never reboots. Run `install.sh --help` for options, including `--remove`.

To manage multiple nodes using Ansible, see [`ansible/klp.yml`](ansible/klp.yml).

See [Getting started](https://kernel.nuvoletta.net/getting-started.html) for details, including
other channels.

### Keeping the system patched

New livepatches and kernels are installed via `apk upgrade`. Livepatches load automatically, as soon
as they're installed and at every boot. A new kernel takes effect at the next reboot.
[How it works](https://kernel.nuvoletta.net/how-it-works.html) has examples of how to automate
`apk upgrade` or pin a kernel version.

When a fix can't be livepatched safely, it waits for the next kernel release, which needs a reboot.
There may be a mitigation that can protect the node until it reboots into that kernel.

### Mitigations

If a workaround (for example blacklisting a module, or setting a sysctl) protects the node until it
can reboot into a fixed kernel, it's published as a *mitigation*. Mitigations are never applied
automatically. To manage them, use the `klp` tool, from the `klp-tools` package:

- `klp check-mitigations` lists the ones the running kernel currently needs.
- `klp mitigate <CVE>` applies one, after showing the details and asking.
- New mitigations are also published as RSS: [canary](https://kernel.nuvoletta.net/canary.xml),
  [testing](https://kernel.nuvoletta.net/testing.xml).

### Status and monitoring

The `klp` tool also reports on the node:

- `klp status` shows the running kernel's livepatch and the patches in it.
- `klp check` is for monitoring (Naemon, Nagios and similar). It alerts when a livepatch isn't
  applied, when a fix needs a mitigation or a reboot, or when the running kernel stops getting
  livepatches.

See [klp-tools/README.md](klp-tools/README.md) for all `klp` commands and options, and what
`klp check` reports in each situation.

## What gets fixed

Kernel CVEs are checked every day. Those that are known to be exploited or likely to be (CISA
KEV, or EPSS 0.05 or more) are fixed wherever possible. We also review serious ones that can be
attacked over the network without a login (CVSS 7 or more). Many CVEs have no score, so once a
week we go through the new ones in networking code for any that look just as serious. These
network CVEs are livepatched where it makes sense, except in less common modules which are
marked `extras` in `linux-klp/module-groups.list`.

Each livepatch must also pass the checks described in
[BUILDING.md](BUILDING.md#building-a-livepatch).

Other bugs wait for the next kernel release. Most exploits requiring local access will be in
this category, so don't rely on this kernel to isolate malicious local users or containers on
your system.

## Supported platforms

- **Architecture:** x86_64. ARM (aarch64) is planned.
- **Alpine:** 3.22 or newer.
- **Boot loaders:** the installer finds the boot loader and makes linux-klp its default:
  - GRUB, on BIOS or UEFI;
  - extlinux, for BIOS installs.

  It stops if it finds none, or more than one. systemd-boot is detected but not supported yet.
- **Hypervisors:** the kernel uses Alpine's `virt` configuration, so it should run as a guest
  on the usual hypervisors. It's mostly tested on KVM.

## Layout

| Path | What it is |
|---|---|
| `BUILDING.md` | How to build, sign and host the kernel and livepatches yourself. |
| `linux-klp/` | The kernel APKBUILD, config, patches and module split. `aports-sync` is the aports commit it follows. |
| `build.sh`, `archive.sh` | Build the kernel and keep everything a later livepatch build needs. |
| `livepatch/` | Livepatch build scripts, the patches, and per-release `series` and `history`. |
| `linux-klp-livepatch/` | The package that ships the livepatch modules. |
| `klp-tools/` | `klp`, which loads livepatches on a node, reports its status and applies mitigations. |
| `klp-mitigations/` | The package that ships a channel's mitigation list. |
| `install/`, `ansible/` | Node setup. |

## Building it yourself

To build the kernel and livepatches yourself and sign them with your own keys, see
[BUILDING.md](BUILDING.md).

## More information

Technical details, source archives, and access to our free livepatching repository are at
[kernel.nuvoletta.net](https://kernel.nuvoletta.net).

## Licence

GPL-2.0-only. See `LICENSE`.
