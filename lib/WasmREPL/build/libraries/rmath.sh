#!/usr/bin/env bash
# Rmath-julia, the distributions of R's math library, for the page: rmath.sh <work directory> <out.wasm>, after base.sh. Under the GPL.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); work=$(cd "$1" && pwd); out=$2; JOBS=${JOBS:-8}
[ -f "$work/rmath.tar.gz" ] || curl -fsSL -o "$work/rmath.tar.gz" https://github.com/JuliaStats/Rmath-julia/archive/refs/tags/v0.5.2.tar.gz
echo "02c807a241c99fbeb45076609ba751cbf64a014106cc884a64d565da3e27eb0b  $work/rmath.tar.gz" | shasum -a 256 -c - >/dev/null
B=$work/rmath; rm -rf "$B"; mkdir -p "$B/obj"; tar xf "$work/rmath.tar.gz" -C "$B" --strip-components 1; cd "$B"
printf '#!/bin/sh\n%s -DMATHLIB_STANDALONE -std=c99 -Iinclude -c "$1" -o "obj/$(basename "$1" .c).o"\n' "$work/cc" > one
ls src/*.c | xargs -P "$JOBS" -n 1 sh one
nm obj/*.o | awk '$2 ~ /^[TDBC]$/ { print $3 }' | sort -u > names
"$here/link.sh" "$work" "$out" names obj/*.o
"$here/notice.sh" "$work" "$out" "Rmath-julia 0.5.2" https://github.com/JuliaStats/Rmath-julia/archive/refs/tags/v0.5.2.tar.gz "$B/COPYING"
