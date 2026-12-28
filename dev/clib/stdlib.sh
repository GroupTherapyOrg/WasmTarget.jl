#!/usr/bin/env bash
# Build src/lib/stdlib.a: the smaller C libraries Julia's standard library and Base call beside OpenBLAS, at the versions Julia
# 1.12.7 links: dSFMT 2.2.5 (MersenneTwister), utf8proc 2.10.0 (Unicode.normalize) and zlib 1.3.1 (Zlib_jll). stdlib.txt has each
# function's wasm type.
#   bash dev/clib/stdlib.sh <work directory>
# after build.sh, with the same work directory and the same CLANG and LLD.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); lib=$here/../../src/lib
work=${1:?a work directory}; work=$(cd "$work" && pwd)
CLANG=${CLANG:-clang}; LLD=${LLD:-lld}
SYS=$work/wasi-sysroot-24.0; RT=$work/libclang_rt.builtins-wasm32-wasi-24.0/libclang_rt.builtins-wasm32.a
[ -d "$SYS" ] || { echo "run build.sh in this work directory first" >&2; exit 1; }
fetch() { # name url sha512
  [ -f "$work/$1" ] || curl -fsSL -o "$work/$1" "$2"
  echo "$3  $work/$1" | shasum -a 512 -c - >/dev/null || { echo "$1: checksum mismatch" >&2; exit 1; }
  tar xf "$work/$1" -C "$B"
}
B=$work/stdlib; rm -rf "$B"; mkdir -p "$B/obj"
fetch dsfmt.tar.gz https://github.com/MersenneTwister-Lab/dSFMT/archive/v2.2.5.tar.gz \
  951e8669350f750b8915a819e704eae0a9b9c9518b3e3b9a1905f9ca0d25cc4c2486cb479e258a4a114e9c26ceb73a6c4e9f1cc02ed19173aeb8f20189754f6b
fetch utf8proc.tar.gz https://github.com/JuliaStrings/utf8proc/archive/refs/tags/v2.10.0.tar.gz \
  4c948487c51e185e5d98e4a4b0fde1e2ba7123f8d343b1583c6b2c62318b5557d8ed98ac97693f5b13b4c3f795bd44ce3212635effff81944fd069473cba49df
fetch zlib.tar.gz https://github.com/madler/zlib/releases/download/v1.3.1/zlib-1.3.1.tar.gz \
  580677aad97093829090d4b605ac81c50327e74a6c2de0b85dd2e8525553f3ddde17556ea46f8f007f89e435493c9a20bc997d1ef1c1c2c23274528e3c46b94f
WASM="$CLANG --target=wasm32-wasip1 --sysroot=$SYS -isystem $SYS/include/wasm32-wasip1 -O2 -fdata-sections -ffunction-sections -mbulk-memory -msign-ext -mnontrapping-fptoint -ffile-prefix-map=$B=. -w"
# the period and the flags Julia builds it with (julia/deps/dsfmt.mk)
$WASM -DNDEBUG -DDSFMT_MEXP=19937 -DDSFMT_SHLIB -c "$B/dSFMT-2.2.5/dSFMT.c" -o "$B/obj/dsfmt.o"
$WASM -DUTF8PROC_STATIC -c "$B/utf8proc-2.10.0/utf8proc.c" -o "$B/obj/utf8proc.o"
$WASM -DUTF8PROC_STATIC -I"$B/utf8proc-2.10.0" -c "$here/unicode.c" -o "$B/obj/wt_unicode.o"
$WASM -c "$here/exit.c" -o "$B/obj/wt_exit.o"
# zlib's streams alone: its gzip files (gz*.c) are C's own files, which Julia does not use
for f in adler32 compress crc32 deflate inffast inflate inftrees trees zutil; do $WASM -DHAVE_UNISTD_H -c "$B/zlib-1.3.1/$f.c" -o "$B/obj/z_$f.o"; done
cd "$B"
"$LLD" -flavor wasm --no-entry --gc-sections --fatal-warnings $(sed 's/^/--export=/' "$here/stdlib.txt") --export=wt_combining_class "$lib/julia_c.o" obj/*.o "$RT" -o all.wasm
rm -f "$lib/stdlib.a"; ZERO_AR_DATE=1 ar -rcS "$lib/stdlib.a" obj/*.o
"${JULIA:-julia}" --startup-file=no "$here/signatures.jl" all.wasm "$lib/stdlib.txt"
cp "$B/dSFMT-2.2.5/LICENSE.txt" "$lib/LICENSE.dsfmt"; cp "$B/utf8proc-2.10.0/LICENSE.md" "$lib/LICENSE.utf8proc"
cp "$B/zlib-1.3.1/LICENSE" "$lib/LICENSE.zlib"
! strings "$lib/stdlib.a" | grep -F "$work" || { echo "the archive names the building machine's folders" >&2; exit 1; }
ls -l "$lib"
