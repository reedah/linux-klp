#!/bin/sh
# Build the Debian canary repository from the Alpine canary packages. Uploads nothing.
# usage: build-repo.sh [output dir]
set -eu
here=$(cd "$(dirname "$0")" && pwd)
out=${1:-$HOME/work/debian/canary}
src=${KLP_CANARY:-$HOME/work/channels/canary/x86_64}
work=${KLP_DEB_WORK:-/srv/klp-scratch/debian-build}
repo_key=${KLP_REPO_KEY:-$HOME/.abuild/kernel@terriertech.net-2026.rsa}
module_key=${KERNEL_SIGNING_KEY:-$HOME/work/keys/klp-module-signing-2026.pem}
uid="Nuvoletta kernel <kernel@nuvoletta.net>"
created=1798002000
root=$work/root
pool=$out/pool

die() { echo "debian: $*" >&2; exit 1; }

make_root() {
  [ ! -e "$root/.ready" ] || return 0
  mkdir -p "$root"
  apk add -q --usermode --initdb --root "$root" --keys-dir /etc/apk/keys --no-cache --no-scripts \
    --repositories-file /etc/apk/repositories \
    bash busybox coreutils diffutils dpkg dpkg-dev apt findutils grep gzip openssl sbsigntool sed tar xz
  [ -e "$root/bin/sh" ] || ln -s busybox "$root/bin/sh"
  mkdir -p "$root/tmp" "$root/kit" "$root/x" "$root/out" "$root/proc" "$root/dev"
  : > "$root/module.pem"
  touch "$root/.ready"
}

# The signing key is bound into the root for the build, never copied.
in_root() {
  root=$root here=$here x=$x out=$out module_key=$module_key unshare -rm sh -c '
    mount --bind "$here" "$root/kit" && mount --bind "$x" "$root/x" && mount --bind "$out" "$root/out" &&
    mount --bind "$module_key" "$root/module.pem" && mount --rbind /proc "$root/proc" &&
    mount --rbind /dev "$root/dev" &&
    exec env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/tmp MODULE_KEY=/module.pem \
      SOURCE_DATE_EPOCH="$SOURCE_DATE_EPOCH" chroot "$root" "$@"' sh "$@"
}

unpack() { # <apk> <name>
  apk verify -q "$1" > /dev/null || die "bad signature: $1"
  mkdir -p "$x/$2"
  tar -xzf "$1" -C "$x/$2" 2>/dev/null
  SOURCE_DATE_EPOCH=$(sed -n 's/^builddate = //p' "$x/$2/.PKGINFO")
  export SOURCE_DATE_EPOCH
}

make_root
mkdir -p "$pool"
x=$(mktemp -d "$work/x.XXXXXX")
trap 'rm -rf "$x"' EXIT

for k in "$src"/linux-klp-[0-9]*.apk; do
  v=${k##*/linux-klp-}
  rm -rf "${x:?}"/*
  unpack "$src/linux-klp-extra-modules-$v" linux-klp-extra-modules
  unpack "$k" linux-klp
  cp "$here/../linux-klp/module-groups.list" "$x/"
  in_root bash /kit/build-debs.sh kernel /x /out/pool
done
rm -rf "${x:?}"/*
for p in klp-tools klp-mitigations linux-klp-livepatch; do
  set -- "$src/$p"-[0-9]*.apk
  [ $# = 1 ] && [ -f "$1" ] || die "expected one $p package in $src"
  unpack "$1" "$p"
done
in_root bash /kit/build-debs.sh common /x /out/pool

in_root sh -c 'cd /out && apt-ftparchive packages pool > Packages && xz -k -f Packages'
for f in Packages Packages.xz; do
  mkdir -p "$out/by-hash/SHA256"
  cp "$out/$f" "$out/by-hash/SHA256/$(sha256sum "$out/$f" | cut -d' ' -f1)"
done
rm -f "$out/Release" "$out/InRelease"
in_root sh -c 'cd /out && apt-ftparchive -o APT::FTPArchive::Release::Origin=linux-klp \
  -o APT::FTPArchive::Release::Label=linux-klp -o APT::FTPArchive::Release::Suite=canary \
  -o APT::FTPArchive::Release::Architectures=amd64 -o APT::FTPArchive::Release::Acquire-By-Hash=yes \
  release . > /tmp/Release && cp /tmp/Release Release'
"$here/openpgp.py" key "$repo_key" "$uid" "$created" > "$out/linux-klp.asc"
"$here/openpgp.py" clearsign "$repo_key" "$created" "$out/Release" > "$out/InRelease"
rm "$out/Release"
echo "debian: $(ls "$pool" | grep -c '\.deb$') packages in $out, nothing uploaded"
