#!/bin/bash
# Archive what later livepatch builds need from one kernel build, after build.sh.
# usage: ./archive.sh [<archive root>]
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
pkgdir=${KLP_PKGDIR:-$here/linux-klp}
root=${1:-/srv/kernel-archive}
staging=${ARCHIVE_STAGING:-$HOME/work/archive}
eval "$(grep -E "^(pkgver|pkgrel)=" "$pkgdir/APKBUILD")"
scratch=${KLP_SCRATCH:-/srv/klp-scratch}/abuild/linux-klp
src="$scratch/src"
kbuild="$src/build-klp.x86_64"
[ -f "$kbuild/vmlinux" ] || { echo "no built tree in $kbuild (run abuild -K first)" >&2; exit 1; }
release=$(cat "$kbuild/include/config/kernel.release")
out="$root/$release"
[ -e "$out" ] && { echo "$out exists; archives are write-once" >&2; exit 1; }
btrfs subvolume create "$out" >/dev/null 2>&1 || mkdir "$out"
mkdir -p "$out/packages" "$out/boot"

repo=$(. "${ABUILD_USERCONF:-$HOME/.abuild/abuild.conf}"; echo "${REPODEST:-$HOME/packages}")
for p in linux-klp linux-klp-extra-modules linux-klp-dev; do
  cp "$repo"/*/x86_64/"$p-$pkgver-r$pkgrel".apk "$out/packages/"
done
cp "$scratch/pkg/linux-klp/boot/"* "$out/boot/"
cp "$kbuild/vmlinux" "$kbuild/Module.symvers" "$out/"
cp "$kbuild/.config" "$out/config"
readelf -n "$kbuild/vmlinux" | awk '/Build ID/ {print $3}' > "$out/build-id"
mv "$staging/toolchain-apk-list-$pkgver-$pkgrel.txt" "$out/toolchain-apk-list.txt"
gcc --version | head -1 > "$out/gcc-version.txt"
cp "$pkgdir/APKBUILD" "$out/"
[ -f "$staging/abuild-$pkgver-$pkgrel.log" ] && mv "$staging/abuild-$pkgver-$pkgrel.log" "$out/abuild.log"
cp -a "$src" "$out/tree"
# abuild links the sources into srcdir; archive the files themselves.
find "$out/tree" -maxdepth 1 -type l | while read -r l; do cp --remove-destination "$(readlink -f "$l")" "$l"; done
(cd "$out/tree" && sed -n '/^sha512sums="/,/^"/p' "$out/APKBUILD" | grep -E '^[0-9a-f]{128}  ' | sha512sum -c --quiet) \
  || { echo "archived sources do not match the APKBUILD checksums" >&2; exit 1; }
rm -rf "$src" "$scratch/pkg"
(cd "$out" && find . -path ./tree -prune -o -type f ! -name sha256sums -print0 | sort -z | xargs -0 sha256sum > sha256sums)
chmod -R a-w "$out/packages" "$out/boot" "$out/vmlinux" "$out/Module.symvers" "$out/config" "$out/build-id"
echo "archived $release -> $out (build-id $(cat "$out/build-id"))"
