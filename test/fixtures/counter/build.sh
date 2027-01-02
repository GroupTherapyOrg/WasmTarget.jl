#!/bin/bash
# counter.a from counter.c, by a clang that writes WebAssembly ($CLANG)
set -euo pipefail
cd "$(dirname "$0")"
"${CLANG:-clang}" --target=wasm32-unknown-unknown -O2 -fno-builtin -c counter.c -o counter.o
rm -f counter.a; ZERO_AR_DATE=1 ar -rcS counter.a counter.o
rm -f counter.o
