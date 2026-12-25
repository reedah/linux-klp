#!/bin/bash
# Build a signed livepatch module for one archived kernel: klp-build, then Gate A and B.
# usage: livepatch/build-patch.sh <archive dir> <module name> <patch>...
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
arch=$(cd "${1:?archive dir}" && pwd) name=${2:?module name}; shift 2
[ $# -gt 0 ] || { echo "no patches given" >&2; exit 2; }
patches=(); for p in "$@"; do patches+=("$(cd "$(dirname "$p")" && pwd)/$(basename "$p")"); done
key=${KERNEL_SIGNING_KEY:?set KERNEL_SIGNING_KEY to the module signing key (.pem)}
rel=$(basename "$arch") w=${KLP_WORK:-$HOME/work/klp-work}/$(basename "$arch")
[ -f "$key" ] || { echo "no signing key at $key" >&2; exit 2; }
mkdir -p "$w"
exec 9>"$w/.build.lock"
flock 9

if [ ! -f "$w/linux/.config" ]; then
  echo "setting up $w/linux"
  mkdir -p "$w/bin"
  src=("$arch"/tree/linux-*/)
  [ ${#src[@]} = 1 ] && [ -d "${src[0]}" ] || { echo "need one source tree in $arch/tree" >&2; exit 2; }
  cp -a "${src[0]%/}" "$w/linux.tmp" && chmod -R u+w "$w/linux.tmp"
  cp "$arch/config" "$w/linux.tmp/.config"
  cp "$arch/tree/build-klp.x86_64/localversion-alpine" "$w/linux.tmp/"
  # The config names the build's own copy of this file, which is gone by now.
  [ ! -f "$arch/tree/trusted-certs.pem" ] || sed -i \
    "s:^CONFIG_SYSTEM_TRUSTED_KEYS=.*trusted-certs.pem\"\$:CONFIG_SYSTEM_TRUSTED_KEYS=\"$arch/tree/trusted-certs.pem\":" "$w/linux.tmp/.config"
  mv "$w/linux.tmp" "$w/linux"
fi
ln -sf /usr/bin/mawk "$w/bin/awk"

banner=$(strings -n 20 "$arch/vmlinux" | grep '^Linux version ' | sed -n 1p)
uh=$(sed -E 's/^Linux version [^ ]+ \(([^)]+)\).*/\1/' <<<"$banner")
export KBUILD_BUILD_USER=${uh%@*} KBUILD_BUILD_HOST=${uh#*@}
export KBUILD_BUILD_VERSION=$(sed -E 's/.* #([^ ]+) .*/\1/' <<<"$banner")
export KBUILD_BUILD_TIMESTAMP=$(grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}$' <<<"$banner")
[ -n "$KBUILD_BUILD_TIMESTAMP" ] || { echo "can't read the build time from: $banner" >&2; exit 1; }
# Same compiler name as the banner (MAKEFLAGS acts as make command-line variables).
cc=$(sed -E 's/^Linux version [^ ]+ \([^)]+\) \(([^ ]+) .*/\1/' <<<"$banner")
export MAKEFLAGS="CC=$cc"
# Match the out-of-tree build's include/ path mapping.
export KCPPFLAGS="-fmacro-prefix-map=./="

mkdir -p "$w/out"
log=$w/klp-build-$name.log
echo "klp-build $rel: ${#patches[@]} patch(es), log $log"
# Reuse klp-build's original build (Gate A rechecks it); FULL=1 rebuilds it.
sc=(); [ -z "${FULL:-}" ] && [ -f "$w/linux/klp-tmp/1-orig/.complete" ] && sc=(-S 2)
( cd "$w/linux" && PATH=$w/bin:$PATH ./scripts/livepatch/klp-build -T "${sc[@]}" -o "$w/out/$name.ko" "${patches[@]}" ) > "$log" 2>&1 \
  || { tail -20 "$log"; echo "klp-build failed" >&2; exit 1; }
grep -E 'changed function|new function|SUCCESS' "$log" || :
# Gate B: no changes, inlined or not, to functions that are always on some stack.
stuck=$(grep -oE 'changed function: \S+' "$log" | awk '{sub(/\..*/, "", $3); print $3}' | sort -u \
  | grep -Fxf <(grep -v '^#' "$here/always-on-stack.txt") || :)
[ -z "$stuck" ] || { rm -f "$w/out/$name.ko"; echo "refused: changes always-on-stack function(s): $stuck" >&2; exit 3; }
"$here/check-ftrace.sh" "$w/linux/klp-tmp" "$log" || { rm -f "$w/out/$name.ko"; exit 3; }

"$here/check-orig.sh" "$arch" "$w/linux/klp-tmp" || { rm -f "$w/out/$name.ko"; exit 1; }

# Keep a .debug.ko for crash analysis; strip, then sign what ships.
cp "$w/out/$name.ko" "$w/out/$name.debug.ko"
strip --strip-debug "$w/out/$name.ko"
# Sign with the key's own certificate, which the kernel must trust (see .notes).
cert=$w/out/$name.signer.pem
openssl x509 -in "$key" -out "$cert"
fp() { openssl x509 -noout -fingerprint -sha256 "$@" | cut -d= -f2; }
want=$(fp -in "$cert")
known=$(fp -inform DER -in "$arch/tree/build-klp.x86_64/certs/signing_key.x509"
  [ ! -f "$arch/tree/trusted-certs.pem" ] || awk -v d="$w/out/.tc" '/BEGIN CERT/ {n++} n {print > (d n)}' "$arch/tree/trusted-certs.pem"
  for c in "$w"/out/.tc*; do [ -f "$c" ] && fp -in "$c"; done; rm -f "$w"/out/.tc*)
grep -qxF "$want" <<<"$known" || { echo "$key's certificate is not one $rel trusts" >&2; exit 1; }
"$w/linux/scripts/sign-file" sha512 "$key" "$cert" "$w/out/$name.ko"
mi() { modinfo -F "$1" "$w/out/$name.ko"; }
[ "$(mi livepatch)" = Y ] || { echo "not a livepatch module" >&2; exit 1; }
[ "$(mi vermagic | cut -d' ' -f1)" = "$rel" ] || { echo "vermagic $(mi vermagic) is not $rel" >&2; exit 1; }
cn=$(openssl x509 -in "$cert" -noout -subject -nameopt multiline | sed -n 's/^ *commonName *= *//p')
rm -f "$cert"
[ "$(mi signer)" = "$cn" ] \
  || { echo "signer $(mi signer) is not $cn" >&2; exit 1; }
echo "built $w/out/$name.ko ($(stat -c %s "$w/out/$name.ko") bytes): $(mi name), vermagic $(mi vermagic | cut -d' ' -f1), signed by $(mi signer)"
