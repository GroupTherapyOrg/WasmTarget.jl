#!/usr/bin/env bash
# The text beside a library's file: where its source is, and the licences of what it is made of: notice.sh <work directory> <out.wasm> <name> <source> <its licence…>
set -euo pipefail
work=$1; to=${2%.wasm}.LICENSE.txt; name=$3; url=$4; shift 4
{
  echo "$(basename "$to" .LICENSE.txt).wasm is $name, compiled to WebAssembly."
  echo
  echo "Its source: $url"
  echo "How it is built, with every change that is made to the source: lib/WasmREPL/build/libraries in https://github.com/GroupTherapyOrg/WasmTarget.jl,"
  echo "on the branch feat/julia-in-the-page and in the source of the release that has this file."
  echo "It has parts of wasi-libc (https://github.com/WebAssembly/wasi-libc, tag wasi-sdk-24), which is musl and dlmalloc for the most, of LLVM's"
  echo "compiler-rt (https://github.com/llvm/llvm-project, tag llvmorg-19.1.0) and of OpenBLAS (https://github.com/OpenMathLib/OpenBLAS, tag v0.3.29)."
  echo "The licences follow: its own, then theirs."
  for f in "$@" "$work/wasi-libc/LICENSE" "$work/wasi-libc/LICENSE-MIT" "$work/wasi-libc/libc-top-half/musl/COPYRIGHT" "$work/compiler-rt/LICENSE.TXT" "$work/openblas/LICENSE" "$work/openblas/lapack-netlib/LICENSE"; do
    echo; echo "==== ${f#"$work/"} ===="; echo; cat "$f"
  done
} > "$to"
