#!/bin/bash
# Build linux-klp with -K, keeping the tree for archive.sh. Needs KERNEL_SIGNING_KEY.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${KERNEL_SIGNING_KEY:?set KERNEL_SIGNING_KEY to the module signing key (.pem)}"
root=${ARCHIVE_STAGING:-$HOME/work/archive}
pkgdir=${KLP_PKGDIR:-$here/linux-klp}
eval "$(grep -E "^(pkgver|pkgrel)=" "$pkgdir/APKBUILD")"
mkdir -p "$root"
apk info -v 2>/dev/null | sort > "$root/toolchain-apk-list-$pkgver-$pkgrel.txt"
cd "$pkgdir"
scratch=${KLP_SCRATCH:-/srv/klp-scratch}/abuild/linux-klp
export srcdir=$scratch/src pkgbasedir=$scratch/pkg KERNEL_SIGNING_KEY
mkdir -p "$scratch"
# abuild -K keeps stale subpackage files in pkg/.
rm -rf "$pkgbasedir"
abuild -K > "$root/abuild-$pkgver-$pkgrel.log" 2>&1
