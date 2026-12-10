#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Refuse a livepatch whose changed functions have no ftrace location in the original build.
# usage: livepatch/check-ftrace.sh <klp-tmp dir> <klp-build log>
set -euo pipefail
tmp=$1 log=$2
bad=()
while read -r obj fn; do
  o=$tmp/1-orig/$obj
  [ -f "$o" ] || { bad+=("$fn ($obj not found)"); continue; }
  secs=$(readelf -SW "$o" | sed -n 's/^ *\[ *\([0-9]*\)\] \([^ ]*\) .*/\1 \2/p')
  hits=$(readelf -sW "$o" | awk -v f="$fn" '$4 == "FUNC" && $8 == f {print $7}' | sort -u)
  [ -n "$hits" ] || { bad+=("$fn (no symbol in $obj)"); continue; }
  for i in $hits; do
    sec=$(awk -v i="$i" '$1 == i {print $2}' <<<"$secs")
    # Reads all of objdump's output: exiting early would fail the pipeline on SIGPIPE.
    objdump -dr -j "$sec" "$o" | awk -v f="$fn" '$0 ~ "^[0-9a-f]+ <"f">:$" {on = 1; n = 0; next}
      on && /^[0-9a-f]+ </ {on = 0} on && ++n <= 8 && /R_X86_64_PLT32[ \t]+__fentry__/ {ok = 1}
      END {exit !ok}' || bad+=("$fn (in $sec)")
  done
done < <(sed -n 's/^\(\S*\): changed function: \(\S*\)$/\1 \2/p' "$log" | sort -u)
[ ${#bad[@]} = 0 ] || { echo "refused: changed function(s) without an ftrace location, so not livepatchable: ${bad[*]}" >&2; exit 3; }
