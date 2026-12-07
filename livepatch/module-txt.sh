#!/bin/bash
# Print the patch list for a release's livepatch module (read by people and klp-tools).
# usage: livepatch/module-txt.sh <release> <module>
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
rel=$1 mod=$2 d=$here/releases/$1
echo "release: $rel"
echo "module: $mod"
sed -e 's/#.*//' -e 's/[[:space:]]*$//' -e '/^$/d' "$d/series" | while read -r p; do
  note=$(grep -F "$p" "$d/series" | sed -n 's/.*#[[:space:]]*//p' | head -1)
  # git format-patch may fold Subject: over several lines.
  subj=$(awk '/^Subject:/ {s = $0; while ((getline l) > 0 && l ~ /^[ \t]/) s = s l; print s; exit}' "$here/patches/$p" \
    | sed -e 's/^Subject: *//' -e 's/^\[PATCH[^]]*\] *//' -e 's/[[:space:]]\{1,\}/ /g')
  echo "patch: $p | $subj${note:+ | $note}"
done
