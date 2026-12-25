#!/bin/bash
# Print the patch list for a release's livepatch module (read by people and klp-tools).
# usage: livepatch/module-txt.sh <release> <module>
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
rel=$1 mod=$2 d=$here/releases/$1
br=$(echo "$rel" | cut -d. -f1-2)
stable=${STABLE_GIT:-$HOME/work/linux-stable-$br.git} mainline=${MAINLINE_LOG:-$HOME/work/linux-mainline-log.git}
[ -d "$stable" ] || { echo "module-txt: no stable git $stable" >&2; exit 1; }
has() { GIT_NO_LAZY_FETCH=1 git --git-dir="$1" cat-file -e "$2^{commit}" 2>/dev/null; }
# The mainline copy holds only commit messages, so git downloads what one commit changed when asked.
online() { timeout "${MODULE_TXT_TIMEOUT:-120}" git --git-dir="$mainline" "$@" 2>/dev/null; }
# Flags a patch that is not byte-for-byte its upstream commit (git patch-id --stable).
upstream() {
  local sha mine theirs
  sha=$(sed -n '1s/^From \([0-9a-f]\{40\}\) .*/\1/p' "$1")
  [ -n "$sha" ] || { echo " | not an upstream commit"; return; }
  mine=$(git patch-id --stable < "$1" | cut -d' ' -f1)
  if has "$stable" "$sha"; then
    theirs=$(git --git-dir="$stable" show --format= "$sha" | git patch-id --stable | cut -d' ' -f1)
  else
    has "$mainline" "$sha^" || online fetch -q --depth=2 origin "$sha" || :
    theirs=$(online show --format= "$sha" | git patch-id --stable | cut -d' ' -f1) || theirs=
    [ -n "$theirs" ] || { echo " | not compared with upstream ${sha:0:12}"; return; }
  fi
  [ "$theirs" = "$mine" ] || echo " | modified from upstream ${sha:0:12}"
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
