#!/usr/bin/env bash
# Build src/lib/julia_c.o: the C libraries Julia's Base calls, from their official releases, at the versions Julia 1.12.7 itself
# links (julia/deps/*.version, checked against julia/deps/checksums), with what they use of wasi-libc, as one relocatable
# wasm32 object. A compile links from it what a program calls and nothing else (src/julia/wasm_link.jl).
#   bash dev/clib/build.sh <work directory>
# Needs a clang with a wasm32 target and the lld Julia ships: LLD=<julia>/libexec/julia/lld.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); lib=$here/../../src/lib; mkdir -p "$lib"
work=${1:?a work directory}; mkdir -p "$work"; work=$(cd "$work" && pwd)
CLANG=${CLANG:-clang}; LLD=${LLD:-lld}; JOBS=${JOBS:-8}
fetch() { # name url sha bits
  [ -f "$work/$1" ] || curl -fsSL -o "$work/$1" "$2"
  echo "$3  $work/$1" | shasum -a "$4" -c - >/dev/null || { echo "$1: checksum mismatch" >&2; exit 1; }
  [ -d "$work/$5" ] || tar xf "$work/$1" -C "$work"
}
SDK=https://github.com/WebAssembly/wasi-sdk/releases/download/wasi-sdk-24
fetch pcre2.tar.bz2 https://github.com/PCRE2Project/pcre2/releases/download/pcre2-10.44/pcre2-10.44.tar.bz2 \
  ee91cc10a2962bc7818b03d368df3dd31f42ea9a7260ae51483ea8cd331b7431e36e63256b0adc213cc6d6741e7c90414fd420622308c0ae3fcb5dd878591be2 512 pcre2-10.44
fetch gmp.tar.bz2 https://gmplib.org/download/gmp/gmp-6.3.0.tar.bz2 \
  3b684c9bcb9ede2b7e54d0ba4c9764bfa17c20d4f3000017c553b6f1e135b536949580ff37341680c25dc236cfe0ba1db8cfdfe619ce013656189ef0871b89f8 512 gmp-6.3.0
fetch mpfr.tar.bz2 https://www.mpfr.org/mpfr-4.2.2/mpfr-4.2.2.tar.bz2 \
  0176e50808dcc07afbf5bc3e38bf9b7b21918e5f194aa0bfd860d99b00c470630aef149776c4be814a61c44269c3a5b9a4b0b1c0fcd4c9feb1459d8466452da8 512 mpfr-4.2.2
fetch sysroot.tar.gz $SDK/wasi-sysroot-24.0.tar.gz 35172f7d2799485b15a46b1d87f50a585d915ec662080f005d99153a50888f08 256 wasi-sysroot-24.0
fetch builtins.tar.gz $SDK/libclang_rt.builtins-wasm32-wasi-24.0.tar.gz 7e33c0df758b90469b1de3ca158e2d0a7f71934d5884525ba6a372de0b3b0ec7 256 libclang_rt.builtins-wasm32-wasi-24.0
SYS=$work/wasi-sysroot-24.0; RT=$work/libclang_rt.builtins-wasm32-wasi-24.0/libclang_rt.builtins-wasm32.a
# the file names in the object (MPFR's assertions) are the libraries' own, not the building machine's: -ffile-prefix-map
O=$work/obj; rm -rf "$O"; mkdir -p "$O"
WASM="$CLANG --target=wasm32-wasip1 -D_WASI_EMULATED_SIGNAL --sysroot=$SYS -isystem $SYS/include/wasm32-wasip1 -O2 -fdata-sections -ffunction-sections -mbulk-memory -msign-ext -mnontrapping-fptoint -ffile-prefix-map=$work=. -ffile-prefix-map=$here=clib -w"
each() { # prefix, compiler and flags; sources on stdin, each to $O/<prefix><name>.o, NAME its name
  printf '%s\n' 'NAME=$(basename "$1" .c)' "exec $2 -c \"\$1\" -o '$O/$1'\"\$NAME.o\"" > "$work/cc-$1.sh"
  xargs -P "$JOBS" -n 1 sh "$work/cc-$1.sh"
}
$WASM -c "$here/shim.c" -o "$O/shim.o"

# PCRE2 10.44: 8-bit, Unicode, no JIT, every other option its release's default, as Julia builds it (julia/deps/pcre.mk)
S=$work/pcre2-10.44/src; P=$work/pcre2-config; mkdir -p "$P"
cp "$S/config.h.generic" "$P/config.h"; cp "$S/pcre2.h.generic" "$P/pcre2.h"; cp "$S/pcre2_chartables.c.dist" "$P/pcre2_chartables.c"
{ for f in auto_possess chkdint compile config context convert dfa_match error extuni find_bracket maketables match match_data \
    newline ord2utf pattern_info script_run serialize string_utils study substitute substring tables ucd valid_utf xclass; do echo "$S/pcre2_$f.c"; done
  echo "$P/pcre2_chartables.c"; } |
  each pcre2_ "$WASM -DHAVE_CONFIG_H -DPCRE2_CODE_UNIT_WIDTH=8 -DSUPPORT_UNICODE -DPCRE2_STATIC -DHAVE_MEMMOVE -DHAVE_STRERROR \
    -DHAVE_STDINT_H -DHAVE_INTTYPES_H -I'$P' -I'$S'"

# GMP 6.3.0 in generic C: configured and made for the machine that builds, whose `long` and limb are the 64 bits long64.h gives
# wasm32, for its headers and its tables; then each source compiled for wasm32
G=$work/gmp-host
if [ ! -f "$G/.done" ]; then
  rm -rf "$G"; mkdir -p "$G"
  (cd "$G" && ../gmp-6.3.0/configure --disable-assembly --disable-shared --prefix="$G/inst" CC="$CLANG" CFLAGS="-O1 -std=gnu17" && make -j"$JOBS" && make install) > "$work/gmp-host.log" 2>&1
  touch "$G/.done"
fi
grep -q "define SIZEOF_UNSIGNED_LONG 8" "$G/config.h" || { echo "the building machine's long is not 64 bits" >&2; exit 1; }
C=$work/gmp-config; mkdir -p "$C"
sed -e 's/define SIZEOF_VOID_P 8/define SIZEOF_VOID_P 4/' -e '/define HAVE_\(NL_LANGINFO\|LANGINFO_H\|NL_TYPES_H\|RAISE\|QUAD_T\) 1/d' "$G/config.h" > "$C/config.h"
# a shift as wide as its type is an error: the sign of a `long` left at 32 bits
LONG64="${WASM% -w} -Wno-everything -Werror=shift-count-overflow -Werror=shift-overflow -std=gnu17 -include $here/long64.h"
spell() { # a copy of a source tree with the types a `long` macro would break under their names in long64.h, and with what the
  # macro cannot reach, a literal's `L` suffix and a builtin's `l`, in the `long long` form (`1UL << 32` is undefined in 32 bits)
  rm -rf "$2"; cp -RL "$1" "$2"
  find "$2" -name '*.[ch]' -exec perl -pi -e 's/\blong\s+double\b/wt_ldouble/g; s/\bunsigned long long( int)?\b/wt_ullong/g; s/\blong long( int)?\b/wt_llong/g;
    s/(?<![\w.])(0[xX][0-9a-fA-F]+|\d+)([uU]?)[lL]([uU]?)(?![\w.])/$1$2$3LL/g; s/\b(__builtin_(?:clz|ctz|ffs|popcount|parity))l\b/$1ll/g' {} +
}
spell "$work/gmp-6.3.0" "$work/gmp-src"; spell "$G/mpn" "$work/gmp-mpn"; spell "$work/mpfr-4.2.2/src" "$work/mpfr-src"
gmp() { # prefix, sources
  local prefix=$1; shift
  printf '%s\n' "$@" | each "$prefix" "$LONG64 -DHAVE_CONFIG_H -D__GMP_WITHIN_GMP -DOPERATION_\$NAME \
    -I'$C' -I'$G' -I'$work/gmp-mpn' -I'$work/gmp-src' -I'$work/gmp-src/mpn'"
}
gmp mpn_ "$work"/gmp-mpn/*.c
gmp mpz_ "$work"/gmp-src/mpz/*.c
gmp mpq_ $(ls "$work"/gmp-src/mpq/*.c | grep -v "/\(inp_str\|out_str\).c")
gmp printf_ $(ls "$work"/gmp-src/printf/*.c | grep -v "/\(repl-vsnprintf\|obprintf\|obvprintf\|obprntffuns\).c")
gmp mpf_ $(ls "$work"/gmp-src/mpf/*.c | grep -v "/\(inp_str\|out_str\|dump\).c")
for f in compat errno extract-dbl invalid mp_bpl mp_clz_tab mp_dv_tab mp_minv_tab mp_get_fns mp_set_fns version primesieve nextprime tal-reent; do echo "$work/gmp-src/$f.c"; done > "$work/gmp-top"
gmp gmp_ $(cat "$work/gmp-top")
gmp rand_ "$work"/gmp-src/rand/*.c                           # (mpz_probab_prime_p takes its bases from them, the same each time)
rm -f "$O"/mpz_{inp_raw,inp_str,out_raw,out_str}.o

# MPFR 4.2.2 over that GMP
M=$work/mpfr-src
# Julia widens the exponents to all MPFR has when its process starts (julia/base/mpfr.jl:46 __init__); a module runs no such code, so
# the library starts with them: 2^62 - 1, MPFR's own MPFR_EMAX_MAX for a 64-bit `long`
perl -pi -e 's/^(#define MPFR_EMAX_DEFAULT .*)1 << 30(.*)$/${1}1 << 62$2/' "$M/mpfr.h"
grep -q "MPFR_EMAX_DEFAULT .*1 << 62" "$M/mpfr.h" || { echo "MPFR's default exponent is no longer where it was" >&2; exit 1; }
DEFS="-DHAVE_STDIO_H=1 -DHAVE_INTTYPES_H=1 -DHAVE_STDINT_H=1 -DHAVE_LITTLE_ENDIAN=1 -DHAVE_LOCALE_H=1 -DHAVE_WCHAR_H=1 -DHAVE_STDARG=1 \
 -DHAVE_STRUCT_LCONV_DECIMAL_POINT=1 -DHAVE_STRUCT_LCONV_THOUSANDS_SEP=1 -DHAVE_ALLOCA_H=1 -DHAVE_ALLOCA=1 -DHAVE_UINTPTR_T=1 -DHAVE_VA_COPY=1 \
 -DHAVE_INTMAX_T=1 -DMPFR_HAVE_INTMAX_MAX=1 -DMPFR_HAVE_NORETURN=1 -DMPFR_HAVE_BUILTIN_UNREACHABLE=1 -DHAVE_SUBNORM_DBL=1 -DHAVE_SUBNORM_FLT=1 \
 -DHAVE_SIGNEDZ=1 -DHAVE_ROUND=1 -DHAVE_TRUNC=1 -DHAVE_FLOOR=1 -DHAVE_CEIL=1 -DHAVE_NEARBYINT=1 -DHAVE_DOUBLE_IEEE_LITTLE_ENDIAN=1 \
 -DMPFR_USE_STATIC_ASSERT=1 -DHAVE_ATTRIBUTE_MODE=1 -DMPFR_LONG_WITHIN_LIMB=1 -DMPFR_INTMAX_WITHIN_LIMB=1 -DPRINTF_L=1 -DPRINTF_T=1 -DPRINTF_A=1 \
 -DPRINTF_GROUPFLAG=1 -DHAVE___GMPN_SBPI1_DIVAPPR_Q=1"
cp "$M/generic/mparam.h" "$M/mparam.h"
ls "$M"/*.c | grep -v "_extracted.c$" | grep -v "/\(jyn_asympt\|round_raw_generic\|mpfr-mini-gmp\|buildopt\|inp_str\|out_str\|fpif\|dump\|get_float128\|set_float128\|get_d128\|set_d128\|get_d64\|set_d64\|get_ld\|set_ld\).c" |
  each mpfr_ "$LONG64 $DEFS -D__MPFR_WITHIN_MPFR -I'$M' -I'$G'"

"$LLD" -flavor wasm --relocatable --strip-debug "$O"/*.o -L"$SYS/lib/wasm32-wasip1" -lc "$RT" -o "$lib/julia_c.o"
cp "$work/pcre2-10.44/LICENCE" "$lib/LICENSE.pcre2"; cp "$work/gmp-6.3.0/COPYING.LESSERv3" "$lib/LICENSE.gmp"; cp "$work/mpfr-4.2.2/COPYING.LESSER" "$lib/LICENSE.mpfr"
# the LGPL is written as additions to the GPL, whose text goes with it
cp "$work/gmp-6.3.0/COPYINGv3" "$lib/LICENSE.gpl3"
! strings "$lib/julia_c.o" | grep -F "$work" || { echo "the object names the building machine's folders" >&2; exit 1; }
ls -l "$lib"
