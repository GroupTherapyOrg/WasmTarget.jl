#!/usr/bin/env bash
# A C library of your own, for the page: library.sh <work directory> <out.wasm> <files of C…>, after base.sh. It gives every function the files define.
# A package that has the file, or a program that wrote it to the page's disk, calls it by its path: ccall((:f, "/path/to/out.wasm"), …).
# CFLAGS: more for the compiler. CLANG, LLD, WASM_OPT as base.sh and link.sh say.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); work=$(cd "$1" && pwd); out=$2; shift 2
B=$(mktemp -d); trap 'rm -rf "$B"' EXIT
for f in "$@"; do "$work/cc" ${CFLAGS:-} -c "$f" -o "$B/$(basename "$f" .c).o"; done
nm "$B"/*.o | awk '$2 == "T" || $2 == "D" || $2 == "B" { print $3 }' | sort -u > "$B/names"
"$here/link.sh" "$work" "$out" "$B/names" "$B"/*.o
