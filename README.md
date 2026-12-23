# linux-klp: a livepatchable Alpine kernel

linux-klp is Alpine's `linux-lts` kernel with the `virt` configuration, built with livepatch
support for x86_64 virtual machines. Security fixes ship as signed, cumulative livepatch modules,
so a node picks up most fixes without a reboot.

This repository holds what's needed to build the kernel and its livepatches. It shows what
the public canary channel serves now: one kernel's build files, and the livepatch patches for the
kernels canary carries. Source for older and retired releases is published on
[kernel.nuvoletta.net](https://kernel.nuvoletta.net).

## Installing

On Alpine 3.22 or newer, x86_64:

```sh
wget -qO- https://kernel.nuvoletta.net/install.sh | sh
```

This adds the canary repository and its signing keys (the current one and the next),
installs `linux-klp`, `linux-klp-livepatch`, `klp-tools` with its boot service
(`klp-tools-openrc`) and the `klp-mitigations` list, and sets the kernel as the boot default.
It never reboots. Run `install.sh --help` for options, including `--remove`.
`ansible/klp.yml` does the same for a fleet.

## On a node

- `klp status` shows the running kernel's livepatch and the patches in it. It exits 1 while
  a livepatch is waiting to load.
- `klp apply` loads the newest livepatch for the running kernel. The `klp` service runs it
  at boot, and apk runs it whenever `linux-klp-livepatch` changes.

When a fix can't be livepatched safely, it waits for the next kernel release, which needs a
reboot. If a workaround (for example blacklisting a module, or setting a sysctl) protects the
node in the meantime, it's published as a *mitigation*. Mitigations are never applied
automatically:

- The `klp-mitigations` package lists the channel's mitigations and apk keeps it current.
  Details are in `/usr/share/klp/mitigations.txt`.
- `klp check-mitigations` checks a sysctl value or a module not loaded to see if a mitigation
  has been applied, and exits with 0 (OK) or 1 (mitigation missing or unchecked), for use in
  monitoring. To silence checking of a CVE, list it in `/etc/klp/mitigations.ignore` (one per
  line, with an optional reason).
- `klp mitigate <CVE>` (or `all`) applies the module and sysctl parts, after showing the details
  and asking. Remove them with `klp unmitigate <CVE>`.
- Once the node runs a kernel with the fix, `klp check-mitigations` stops reporting it.
- The mitigation list is published as RSS: [canary](https://kernel.nuvoletta.net/canary.xml),
  [testing](https://kernel.nuvoletta.net/testing.xml).

## What gets fixed

Kernel CVEs are checked every day. Those that are known to be exploited or likely to be (CISA
KEV, or EPSS 0.05 or more) are fixed wherever possible. We also review serious ones that can be
attacked over the network without a login (CVSS 7 or more). Many CVEs have no score, so once a
week we go through the new ones in networking code for any that look just as serious. These
network CVEs are livepatched where it makes sense, except in less common modules which are
marked `extras` in `linux-klp/module-groups.list`.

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
| `linux-klp/` | The kernel APKBUILD, config, patches and module split. `aports-sync` is the aports commit it follows. |
| `build.sh`, `archive.sh` | Build the kernel and keep everything a later livepatch build needs. |
| `livepatch/` | Livepatch build scripts, the patches, and per-release `series` and `history`. |
| `linux-klp-livepatch/` | The package that ships the livepatch modules. |
| `klp-tools/` | `klp`, which loads and reports livepatches on a node and checks mitigations. |
| `klp-mitigations/` | The package that ships a channel's mitigation list. |
| `install/`, `ansible/` | Node setup. |

## Building the kernel

On an Alpine x86_64 build host with `alpine-sdk`:

```sh
KERNEL_SIGNING_KEY=/path/to/signing-key.pem ./build.sh
./archive.sh /path/to/archive
```

The key signs the kernel's modules, and later every livepatch for that kernel.
The build tree is about 14 GB; set
`KLP_SCRATCH` to put it somewhere with room. `archive.sh` keeps the packages, `vmlinux`, the
config and the build tree for the livepatch builds.

## Building a livepatch

List the patches in `livepatch/releases/<release>/series`, then:

```sh
KERNEL_SIGNING_KEY=/path/to/signing-key.pem KLP_ARCHIVE=/path/to/archive \
  livepatch/build-release.sh <release>
```

`<release>` is the kernel release string, for example `7.3.7-4-klp` (`uname -r` on a node).

Each livepatch module contains every fix to date and loading it replaces an existing one.
`build-patch.sh` runs the kernel's own `klp-build`, with three gates:

- **Gate A** (`check-orig.sh`): klp-build's rebuild of the original kernel must match the
  archived build exactly, function by function and section by section. Otherwise the livepatch
  would be made against a different kernel than the one nodes run.
- **Gate B**: no change, even through inlining, to a function some task is always inside
  (`always-on-stack.txt`). Such a livepatch would never finish loading.
- **ftrace** (`check-ftrace.sh`): every function the livepatch replaces must have an ftrace
  entry. Livepatching redirects a function through ftrace, so without one the livepatch would
  fail to load on nodes.

## More information

Technical details, source archives, and access to our free livepatching repository are at
[kernel.nuvoletta.net](https://kernel.nuvoletta.net).

## Licence

GPL-2.0-only. See `LICENSE`.
