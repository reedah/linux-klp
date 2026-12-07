# Security

## Reporting a security problem

Please report security problems privately, with GitHub's **Report a vulnerability** button on
this repository's Security tab. Do not open a public issue for them. Anything that is not a
security problem goes to the Issues tab.

Useful to include: what is affected (package and version, or `uname -r` and `klp status` on a
node), how to reproduce it, and what an attacker gains.

## What this covers

- the `linux-klp` kernel package as built here (configuration, patches, module split);
- the livepatch modules and the scripts that build and sign them;
- `klp-tools`, `install.sh` and the Ansible role;
- the signing keys and the package repositories at `kernel.nuvoletta.net`.

A flaw in the Linux kernel itself, including in their patches, should be reported to the
kernel's security team (<https://docs.kernel.org/process/security-bugs.html>); we pick up their
fixes and do not write our own kernel security patches. Report security issues in Alpine Linux
packages (other than these ones) to Alpine directly.

Only kernel CVEs known to be exploited or likely to be (CISA KEV, or EPSS 0.05 or more) are
livepatched; the others are fixed in the next kernel package and should not be reported as
missing.

## What happens next

This is a small project, not a commercial service: there is no guaranteed response time.
We aim to acknowledge a report within a few days. Fixes that can be livepatched ship as a
livepatch, others in a new kernel package that takes effect at the next reboot.
