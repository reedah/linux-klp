#!/bin/bash
# Gate A: klp-build's rebuild of the original must match the shipped kernel exactly.
# usage: livepatch/check-orig.sh <archive dir> <klp-tmp dir>
set -euo pipefail
arch=${1:?archive dir} tmp=${2:?klp-tmp dir}
shipped=$arch/vmlinux rebuilt=$tmp/1-orig/vmlinux tree=$arch/tree/build-klp.x86_64
[ -f "$shipped" ] && [ -f "$rebuilt" ] || { echo "missing $shipped or $rebuilt" >&2; exit 2; }
w=$(mktemp -d); trap 'rm -rf "$w"' EXIT
bad=0 n_ok=0 b_ok=0

funcs() { nm -S --defined-only "$1" | awk 'NF==4 && $3 ~ /^[tTwW]$/' | sort -k4,4 -k1,1; }

funcs "$shipped" > "$w/a"; funcs "$rebuilt" > "$w/b"
n=$(wc -l < "$w/a")
if cmp -s "$w/a" "$w/b"; then
  echo "ok   vmlinux: $n functions, same addresses and sizes"
else
  diff "$w/a" "$w/b" | grep '^[<>]' > "$w/d" || :
  echo "FAIL vmlinux: function symbols differ ($(wc -l < "$w/d") lines; first 20):"
  sed 20q "$w/d"
  bad=1
fi

# Loaded sections except .notes, whose build ID covers debug info and paths.
xsecs() { readelf -SW "$1" | sed -n 's/^ *\[ *[0-9]*\] //p' | awk '$0 ~ / A[WXMS]* / && $2 != "NOBITS" && $1 != ".notes" {print $1}'; }
for s in $(xsecs "$shipped"); do
  objcopy -O binary --only-section="$s" "$shipped" "$w/s" 2>/dev/null
  objcopy -O binary --only-section="$s" "$rebuilt" "$w/r" 2>/dev/null || : > "$w/r"
  if cmp -s "$w/s" "$w/r"; then
    n_ok=$((n_ok + 1)) b_ok=$((b_ok + $(stat -c %s "$w/s")))
  else
    echo "FAIL vmlinux $s: bytes differ ($(stat -c %s "$w/s") vs $(stat -c %s "$w/r"))"
    bad=1
  fi
done

echo "ok   vmlinux: $n_ok loaded sections, $b_ok bytes identical"

kfuncs() { nm -S --defined-only "$1" | awk 'NF==4 && $3 ~ /^[tTwW]$/ {print $2, $4}' | sort; }
dis() { objdump -d -r --no-addresses "$1" | sed 1,3d; }
while IFS= read -r ko; do
  rel=${ko#"$tmp"/1-orig/}
  if [ ! -f "$tree/$rel" ]; then echo "FAIL $rel: not in the archived build tree"; bad=1; continue; fi
  if cmp -s <(kfuncs "$tree/$rel") <(kfuncs "$ko") && cmp -s <(dis "$tree/$rel") <(dis "$ko"); then
    echo "ok   $rel: same functions and code"
  else
    echo "FAIL $rel: differs from the archived module"; bad=1
  fi
done < <(find "$tmp/1-orig" -name '*.ko')

[ $bad = 0 ] && echo "PASS: klp-build's original is the shipped kernel" || echo "FAIL: klp-build's original is not the shipped kernel; do not ship this patch"
exit $bad
