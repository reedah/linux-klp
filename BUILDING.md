# Building and hosting it yourself

This document provides an overview of how to build and sign the kernel and livepatches with your own
keys. By doing so, you don't have to trust our signing keys or our repository.

We don't support this route, and these instructions are not part of our testing and validation
process.

This is an overview, rather than a step-by-step guide, and there is no installer script for this
route. It is for people who already build Alpine Linux packages and are comfortable recovering a
machine that doesn't boot. Others should consider using the
[packages we publish](README.md#installing).

Building livepatches is not a one-time task. Every new fix means building, testing and publishing
another livepatch, and every new kernel release means starting again from a new kernel build. Doing
it manually every time there is a fix would be prohibitive; plan to automate your process.

## The kernel and its livepatch modules must match

A livepatch module only fits the exact kernel build it was made for. You cannot use a kernel we
build with a livepatch module you build, or vice versa, even if `uname -r` shows the same release.

So start by building your own kernel, archive that build, then make every livepatch from the archive
(using our patches if you wish), with the same compiler and tools. If you lose the archive, you'll
need to build the kernel again, reboot your nodes into the new build, and make future livepatches
from that.

## Keys

You need two keys:

- **A module signing key**, which signs the kernel's modules and later every livepatch for that
  kernel. It's one `.pem` file with the private key and its certificate. See the kernel's
  [module signing](https://docs.kernel.org/admin-guide/module-signing.html) documentation.
- **An apk signing key**, which signs your packages and repository index. `abuild-keygen` makes one.

To avoid trusting our module signing certificates as well as your own, create your own
`linux-klp/trusted-certs.pem` file containing only your certificate (not the private key), then run
`abuild checksum` in `linux-klp/` before you build the kernel.

## Building the kernel

On an Alpine x86_64 build host with `alpine-sdk` and the packages in the APKBUILD's `makedepends`
(`abuild deps` installs them):

```sh
KERNEL_SIGNING_KEY=/path/to/signing-key.pem ./build.sh
./archive.sh /path/to/archive
```

The build tree is about 14 GB; set `KLP_SCRATCH` to put it somewhere with room. `archive.sh` keeps
the packages, `vmlinux`, the config and the build tree for the livepatch builds.

## Building a livepatch

List the patches in `livepatch/releases/<release>/series`, then:

```sh
KERNEL_SIGNING_KEY=/path/to/signing-key.pem KLP_ARCHIVE=/path/to/archive \
  livepatch/build-release.sh <release>
```

`<release>` is the kernel release string, for example `7.3.7-4-klp` (`uname -r` on a node). The
module is written to `$KLP_WORK/<release>/out/`. Set `KLP_WORK` to somewhere with about another
15 GB of room.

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

The gates don't show that a patch is correct or safe to apply to a running kernel. Review each one,
and test the livepatch in a virtual machine before using it anywhere else.

## Packaging and hosting

Your packaging process will need to:

- Build `linux-klp-livepatch`, the package that delivers livepatch modules to your nodes, after
  copying these files into the `linux-klp-livepatch/` directory:
  - `<module>.ko`, the livepatch module;
  - `<module>.txt`, its list of patches, which `livepatch/module-txt.sh` prints;
  - `releases.list`, with one line per kernel you support: `<release> <module>`.
- Build `klp-tools`, after replacing our public keys in its APKBUILD with yours. Also remove the
  dependency on `klp-mitigations`, unless you make that package yourself.
- Form a repository by collecting the packages in an `x86_64/` directory, indexing them with
  `apk index`, signing the index with `abuild-sign`, and serving the directory over HTTPS.

## Setting up a node

Don't use `install.sh`: it always installs our keys, even with `--repo`. `ansible/klp.yml` does too,
unless you replace `klp_keys` in it. By hand, as root:

1. Keep a stock kernel such as `linux-virt` installed, to boot if yours fails.
2. Copy your public apk key to `/etc/apk/keys/`.
3. Add your repository to `/etc/apk/repositories`.
4. Install the packages you built: `linux-klp`, `linux-klp-livepatch`, `klp-tools` and
   `klp-tools-openrc` (the boot service, which is built along with `klp-tools`). Everything else
   they need comes from Alpine. Then check that `/boot/initramfs-klp` exists.
5. Enable the boot service: `rc-update add klp boot`.
6. Make the kernel the boot default:
   - GRUB: set `GRUB_TOP_LEVEL="/boot/vmlinuz-klp"` and `GRUB_DEFAULT=0` in `/etc/default/grub`,
     then run `grub-mkconfig -o /boot/grub/grub.cfg`.
   - extlinux: set `default=klp` in `/etc/update-extlinux.conf`, then run `update-extlinux`.
7. Reboot, then check `uname -r` and `klp status`.

## What you won't have

Our service provides more than a package repository. After following this overview, you would still
have some limitations:

- **Choosing the fixes.** We check new kernel CVEs every day and decide which to livepatch. If you
  don't want to follow our selections in the [`livepatch/patches/`](livepatch/patches/) directory,
  you'd need to go through that selection process yourself.
- **Mitigations.** Without the `klp-mitigations` package, `klp check-mitigations` and
  `klp mitigate` have nothing to work with. You'd need a different process for handling mitigations.
  To help with that, we also publish our mitigations list as
  [RSS](https://kernel.nuvoletta.net/canary.xml).
- **Full monitoring.** `klp check` is limited to reporting a livepatch that isn't applied, or a node
  running the wrong kernel. It returns 3 (unknown) otherwise, because it needs channel data from
  `klp-mitigations`, and `--online` doesn't work. The exit code of `klp status` does work: 1 while a
  livepatch is waiting to load, is still loading or is blocked.
- **Testing.** You would be responsible for testing your livepatches before they're published.
