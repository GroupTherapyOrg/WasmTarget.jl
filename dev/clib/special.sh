#!/usr/bin/env bash
# Build src/lib/special.a: the C libraries SpecialFunctions.jl calls, at the versions Julia 1.12.7 and OpenSpecFun_jll link:
# openlibm 0.8.7 (erfc, tgamma, the Bessel functions of integer order) and openspecfun 0.5.6 (the error functions of a complex
# number, Faddeeva; the Bessel, Hankel and Airy functions, AMOS). AMOS is Fortran: f2c translates it to C, as LAPACK's own C
# version is made of its Fortran (netlib's CLAPACK). special.txt has each function's wasm type.
#   bash dev/clib/special.sh <work directory>
# after build.sh, with the same work directory and the same CLANG and LLD; HOSTCC compiles f2c for this machine.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); lib=$here/../../src/lib
work=${1:?a work directory}; work=$(cd "$work" && pwd)
CLANG=${CLANG:-clang}; LLD=${LLD:-lld}; HOSTCC=${HOSTCC:-cc}; JOBS=${JOBS:-8}
SYS=$work/wasi-sysroot-24.0; RT=$work/libclang_rt.builtins-wasm32-wasi-24.0/libclang_rt.builtins-wasm32.a
[ -d "$SYS" ] || { echo "run build.sh in this work directory first" >&2; exit 1; }
fetch() { # name url sha512
  [ -f "$work/$1" ] || curl -fsSL -o "$work/$1" "$2"
  echo "$3  $work/$1" | shasum -a 512 -c - >/dev/null || { echo "$1: checksum mismatch" >&2; exit 1; }
  tar xf "$work/$1" -C "$B"
}
B=$work/special; rm -rf "$B"; mkdir -p "$B/obj" "$B/c"
fetch openlibm.tar.gz https://github.com/JuliaMath/openlibm/archive/refs/tags/v0.8.7.tar.gz \
  d7516398f63607924e75a756392e56125ad95f4a7dfff0e7c64afd3fb22560054fde1501df77b8b2596baa9bf9817dcb7b18842dffde31f5d38071203b372ac5
fetch openspecfun.tar.gz https://github.com/JuliaMath/openspecfun/archive/refs/tags/v0.5.6.tar.gz \
  1f92047aa60354f7296d22a5b64362af0204df3d58ff0b3129d2fe24818a576aefce6f94ae44219c96d0e44f68d8c57d1f42caf2d8f5bd55a2fe0a6498fd6df5
fetch f2c.tar.gz https://www.netlib.org/f2c/src.tgz \
  184304f3bdc18e2d9a5ceb6a8abb51087490b33fd1b00e99b92cb7ea792d3c0a56587d7db7429e30896059782f4838d4bc1765d615d953d268694c7a3a5b990e
M=$B/openlibm-0.8.7; A=$B/openspecfun-0.5.6
FLAGS="-O2 -fdata-sections -ffunction-sections -mbulk-memory -msign-ext -mnontrapping-fptoint -ffile-prefix-map=$B=. -w"
# openlibm as its own Makefile builds it for wasm32 (Make.inc:150)
LIBM="$CLANG --target=wasm32-unknown-unknown $FLAGS -std=c99 -fno-builtin -fno-strict-aliasing -ffreestanding -nostdlib -nostdinc -D_BSD_SOURCE -D__BSD_VISIBLE -I$M -I$M/wasm32 -I$M/include -I$M/src -I$M/ld80"
C="$CLANG --target=wasm32-wasip1 --sysroot=$SYS -isystem $SYS/include/wasm32-wasip1 $FLAGS"
# the sources a Makefile of openlibm's lists for wasm32, whose long double functions are not among them
sources() { (cd "$M/$1" && printf 'CUR_SRCS=S\nS=\ninclude Make.files\np:\n\t@echo $(S)\n' | make -s ARCH=wasm32 -f - p) | tr ' ' '\n' | sed "s#^#$M/$1/#"; }
compile() { xargs -P "$JOBS" -I{} sh -c 'exec '"$1"' -c "$1" -o "'"$2"'/$(basename "$1" .c).o"' _ {}; }
mkdir -p "$B/first"
{ sources src; sources bsdsrc; } > "$B/libm.txt"
compile "$LIBM" "$B/first" < "$B/libm.txt"
# a program links wasi-libc's functions of the same names beside these (src/lib/julia_c.o), so openlibm's are named apart: each
# function it defines, in what it compiles and in what openspecfun calls
nm -g "$B"/first/*.o | awk '$2 == "T" {print $3}' | sort -u > "$B/names.txt"
sed 's/.*/#define & openlibm_&/' "$B/names.txt" > "$B/rename.h"
# (its aliases quote the name they are of, here the new one)
printf '#define WT_QUOTED(x) #x\n' >> "$B/rename.h"
perl -pi -e 's/\(#sym\)/(WT_QUOTED(sym))/' "$M/src/cdefs-compat.h"
compile "$LIBM -include $B/rename.h" "$B/obj" < "$B/libm.txt"
# f2c, compiled for this machine, and AMOS translated by it: its local variables on the stack (-a), prototypes (-A)
(cd "$B/src" && $HOSTCC -O1 -w -o "$B/sysdeptest" sysdeptest.c && : > sysdep.hd && cat tokens defines.h > /dev/null &&
  grep -n . tokens | sed 's/\([^:]*\):\(.*\)/#define \2 \1/' > tokdefs.h &&
  $HOSTCC -O1 -w -std=gnu89 -DNO_LONG_LONG_CHECK -o "$B/f2c" main.c init.c gram.c lex.c proc.c equiv.c data.c format.c expr.c exec.c intr.c io.c misc.c error.c mem.c names.c output.c p1output.c pread.c put.c putpcc.c vax.c formatdata.c parse_args.c niceprintf.c cds.c sysdep.c version.c)
# openspecfun wrote AMOS's absolute values in Fortran 90, which f2c does not read; CDABS and DCMPLX are the same functions by
# their Fortran 77 names
perl -pi -e 's/^(?![Cc*])(.*)$/my $l = $1; $l =~ s{ZABS\(CMPLX\(}{CDABS(DCMPLX(}g; $l =~ s{,kind=KIND\(1\.0D0\)}{}g; $l/e' "$A"/amos/*.f
(cd "$A/amos" && "$B/f2c" -a -A -d"$B/c" *.f 2> "$B/f2c.log") || { cat "$B/f2c.log" >&2; exit 1; }
cp "$B/src/f2c.h" "$B/c/"
ls "$B"/c/*.c | compile "$C -I$B/c -include $B/rename.h" "$B/obj"
$C -I"$B/c" -include "$B/rename.h" -c "$here/f2c.c" -o "$B/obj/wt_f2c.o"
$C -I"$A/Faddeeva" -include "$B/rename.h" -c "$A/Faddeeva/Faddeeva.c" -o "$B/obj/Faddeeva.o"
cd "$B"
{ sed 's/^/openlibm_/' names.txt | grep -Ev '^openlibm_(__.*|is(inf|nan))$'; nm -g obj/Faddeeva.o | awk '$2 == "T" {print $3}'; 
  for f in zairy zbesh zbesi zbesj zbesk zbesy zbiry; do echo ${f}_; done; } | sort -u > "$here/special.txt"
"$LLD" -flavor wasm --no-entry --gc-sections --fatal-warnings $(sed 's/^/--export=/' "$here/special.txt") "$lib/julia_c.o" obj/*.o "$RT" -o all.wasm
rm -f "$lib/special.a"; ZERO_AR_DATE=1 ar -rcS "$lib/special.a" obj/*.o
"${JULIA:-julia}" --startup-file=no "$here/signatures.jl" all.wasm "$lib/special.txt"
cp "$M/LICENSE.md" "$lib/LICENSE.openlibm"; cp "$A/LICENSE.md" "$lib/LICENSE.openspecfun"
! strings "$lib/special.a" | grep -F "$work" || { echo "the archive names the building machine's folders" >&2; exit 1; }
ls -l "$lib"
