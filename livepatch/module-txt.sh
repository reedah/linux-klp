#!/bin/bash
# Print the patch list for a release's livepatch module (read by people and klp-tools).
# usage: livepatch/module-txt.sh <release> <module>
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
rel=$1 mod=$2 d=$here/releases/$1
br=$(echo "$rel" | cut -d. -f1-2)
gits=("${STABLE_GIT:-$HOME/work/linux-stable-$br.git}" "${MAINLINE_GIT:-$HOME/work/linux-mainline}")
[ -d "${gits[0]}" ] || { echo "module-txt: no stable git ${gits[0]}" >&2; exit 1; }
# Flags a patch that is not byte-for-byte its upstream commit (git patch-id --stable).
upstream() {
  local sha g mine
  sha=$(sed -n '1s/^From \([0-9a-f]\{40\}\) .*/\1/p' "$1")
  [ -n "$sha" ] || { echo " | not an upstream commit"; return; }
  mine=$(git patch-id --stable < "$1" | cut -d' ' -f1)
  for g in "${gits[@]}"; do
    # mainline is shallow and blobless: fetching a missing commit there pulls GBs of history.
    GIT_NO_LAZY_FETCH=1 git --git-dir="$g" cat-file -e "$sha^{commit}" 2>/dev/null || continue
    [ "$(git --git-dir="$g" show --format= "$sha" | git patch-id --stable | cut -d' ' -f1)" = "$mine" ] \
      || echo " | modified from upstream ${sha:0:12}"
    return
  done
  echo " | upstream commit ${sha:0:12} not found"
}
echo "release: $rel"
echo "module: $mod"
sed -e 's/#.*//' -e 's/[[:space:]]*$//' -e '/^$/d' "$d/series" | while read -r p; do
  note=$(grep -F "$p" "$d/series" | sed -n 's/.*#[[:space:]]*//p' | head -1)
  # git format-patch may fold Subject: over several lines.
  subj=$(awk '/^Subject:/ {s = $0; while ((getline l) > 0 && l ~ /^[ \t]/) s = s l; print s; exit}' "$here/patches/$p" \
    | sed -e 's/^Subject: *//' -e 's/^\[PATCH[^]]*\] *//' -e 's/[[:space:]]\{1,\}/ /g')
  echo "patch: $p | $subj${note:+ | $note}$(upstream "$here/patches/$p")"
done
