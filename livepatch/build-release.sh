#!/bin/bash
# Build the next cumulative livepatch for a release from releases/<release>/series.
# usage: livepatch/build-release.sh <release>
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
rel=${1:?release, e.g. 7.3.7-4-klp}
dir=$here/releases/$rel arch=${KLP_ARCHIVE:-/srv/kernel-archive}/$rel
[ -f "$dir/series" ] || { echo "no $dir/series" >&2; exit 2; }
[ -d "$arch" ] || { echo "no archive $arch" >&2; exit 2; }
exec 6>"$dir/.build.lock"
flock 6

mapfile -t names < <(sed -e 's/#.*//' -e 's/[[:space:]]*$//' -e '/^$/d' "$dir/series")
[ ${#names[@]} -gt 0 ] || { echo "$rel: series is empty, nothing to build"; exit 0; }
patches=()
for n in "${names[@]}"; do
  [ -f "$here/patches/$n" ] || { echo "missing patches/$n" >&2; exit 2; }
  patches+=("$here/patches/$n")
done

sum=$(for p in "${patches[@]}"; do sha256sum < "$p"; done | sha256sum | cut -d' ' -f1)
touch "$dir/history"
# Only the newest version's contents keep its number.
v=$(tail -1 "$dir/history" | awk -v s="$sum" '$2 == s {print $1}')
if [ -z "$v" ]; then
  v=$(( $(awk 'END {print $1 + 0}' "$dir/history") + 1 ))
  new=1
fi
mod=klp_$(tr '.-' '__' <<<"$rel")_v$v
echo "$rel: ${#patches[@]} patch(es), version $v ($mod)"

"$here/build-patch.sh" "$arch" "$mod" "${patches[@]}"

out=${KLP_WORK:-$HOME/work/klp-work}/$rel/out
mkdir -p "$arch/livepatch"
for f in "$mod.ko" "$mod.debug.ko"; do
  [ -f "$out/$f" ] && cp -n "$out/$f" "$arch/livepatch/"
done
[ -n "${new:-}" ] && echo "$v $sum $(date -u +%Y-%m-%dT%H:%MZ)" >> "$dir/history"
echo "$mod" > "$dir/current"
echo "$rel: current is $mod"
