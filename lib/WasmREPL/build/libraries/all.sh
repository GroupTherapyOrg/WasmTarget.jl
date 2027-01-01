#!/usr/bin/env bash
# Every C library the page's site has, with their list: all.sh <work directory> <out folder>. CLANG, LLD, WASM_OPT as base.sh and link.sh say.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); mkdir -p "$1" "$2"; out=$(cd "$2" && pwd)
"$here/base.sh" "$1"
for x in zlib fftw rmath sqlite suitesparse; do "$here/$x.sh" "$1" "$out/$x.wasm"; done
cp "$here/index.json" "$out/"
