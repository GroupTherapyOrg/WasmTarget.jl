#!/usr/bin/env bash
# One file of WebAssembly for a C library, whole in itself: link.sh <work directory> <out.wasm> <file of the functions it gives, one to a line> <objects…>
# after base.sh. LLD: Julia 1.14's linker, `<julia>/libexec/julia/lld` (1.12's is too old for 64-bit tables). WASM_OPT: Binaryen's wasm-opt.
set -euo pipefail
work=$(cd "$1" && pwd); out=$2; names=$3; shift 3
LLD=${LLD:-lld}; WASM_OPT=${WASM_OPT:-wasm-opt}
"$LLD" -flavor wasm -mwasm64 --no-entry --gc-sections --strip-all --fatal-warnings --stack-first --export-table --growable-table --error-limit=0 -z stack-size=1048576 \
  $(sed 's/^/--export-if-defined=/' "$names") --export=malloc --export=calloc --export=realloc --export=free \
  --start-lib "$@" "$work"/blas/*.o "$work"/libc/*.o --end-lib -o "$work/linked.wasm"
"$WASM_OPT" --all-features --memory64-lowering -O3 "$work/linked.wasm" -o "$out"
echo "$(basename "$out"): $(wc -c < "$out") bytes, $(gzip -9 -c "$out" | wc -c) compressed"
