#!/usr/bin/env bash
# What a C library of the page is built on (src/library.jl): a C compiler for it, and the parts of a C library, of the compiler's own runtime and of
# OpenBLAS that it may use. They are built for wasm64, where pointers, `long` and structs have the sizes and places they have on the 64-bit machine Julia's
# packages count on; link.sh then lowers the addresses to 32 bits, as Emscripten does (MEMORY64=2), which every browser runs.
#   bash build/libraries/base.sh <work directory>
# CLANG: a clang with a WebAssembly target.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=${1:?a work directory}; mkdir -p "$work"; work=$(cd "$work" && pwd)
CLANG=${CLANG:-clang}; JOBS=${JOBS:-8}
fetch() { # name, url, sha256, folder
  [ -f "$work/$1" ] || curl -fsSL -o "$work/$1" "$2"
  echo "$3  $work/$1" | shasum -a 256 -c - >/dev/null || { echo "$1: checksum mismatch" >&2; exit 1; }
  rm -rf "${work:?}/$4"; mkdir -p "$work/$4"; tar xf "$work/$1" -C "$work/$4" --strip-components 1
}
fetch sysroot.tar.gz https://github.com/WebAssembly/wasi-sdk/releases/download/wasi-sdk-24/wasi-sysroot-24.0.tar.gz 35172f7d2799485b15a46b1d87f50a585d915ec662080f005d99153a50888f08 sysroot
fetch wasi-libc.tar.gz https://github.com/WebAssembly/wasi-libc/archive/refs/tags/wasi-sdk-24.tar.gz 2e62e94a196644a9cd48eca2a26ab979f6965c971f04f1dfdf76ae67c487fd1b wasi-libc
fetch compiler-rt.tar.xz https://github.com/llvm/llvm-project/releases/download/llvmorg-19.1.0/compiler-rt-19.1.0.src.tar.xz 808b858e93b0bbae4002e13dcbe8bee850c514a58cbfb63b03d8b465ba95a3de compiler-rt
fetch openblas.tar.gz https://github.com/OpenMathLib/OpenBLAS/releases/download/v0.3.29/OpenBLAS-0.3.29.tar.gz 38240eee1b29e2bde47ebb5d61160207dc68668a54cac62c076bb5032013b1eb openblas

# wasi-libc's headers take their sizes from the compiler's `long`. WASI's own interface is for 32 bits only, and no library here calls it
I=$work/sysroot/include/wasm32-wasip1; mkdir -p "$work/include/wasi" "$work/include/sys"
perl -0pe 's/_Static_assert\(.*?\);//gs; s/^#error.*$//mg' "$I/wasi/api.h" > "$work/include/wasi/api.h"
cp "$here/setjmp.h" "$work/include/"
touch "$work/include/sys/shm.h" "$work/include/sys/ipc.h"
own=$("$CLANG" -print-resource-dir)/include
flags="-O2 -fdata-sections -ffunction-sections -mbulk-memory -msign-ext -mnontrapping-fptoint -fno-caret-diagnostics -w -D_WASI_EMULATED_SIGNAL -D_WASI_EMULATED_PROCESS_CLOCKS -ffile-prefix-map=$work=. -ffile-prefix-map=$here=."
printf '#!/bin/sh\nexec %s --target=wasm64-wasip1 -nostdinc -isystem %s -isystem %s -isystem %s %s "$@"\n' "$CLANG" "$own" "$work/include" "$I" "$flags" > "$work/cc"
printf '#!/bin/sh\nexec %s --target=wasm64-wasip1 -nostdinc -isystem %s -isystem %s -isystem %s -isystem %s %s -x c++ -fno-exceptions -fno-rtti "$@"\n' "$CLANG" "$I/c++/v1" "$own" "$work/include" "$I" "$flags" > "$work/c++"
chmod +x "$work/cc" "$work/c++"

# ---- C's own library: what asks no operating system for anything ----------------------------------------------------------------------------------
L=$work/wasi-libc; M=$L/libc-top-half/musl; O=$work/libc; rm -rf "$O"; mkdir -p "$O"
cat >> "$M/arch/wasm32/atomic_arch.h" <<'END'
#define a_cas_p a_cas_p
static inline void *a_cas_p(volatile void *p, void *t, void *s) { return __sync_val_compare_and_swap((void *volatile *)p, t, s); }
END
(cd "$M/src" && ls string/*.c math/*.c complex/*.c ctype/*.c errno/*.c internal/*.c multibyte/*.c locale/*.c stdlib/*.c search/*.c prng/*.c stdio/*.c time/*.c exit/assert.c) | sed "s#^#$M/src/#" > "$O/list"
ls "$L/dlmalloc/src/dlmalloc.c" "$L/libc-bottom-half/sources/sbrk.c" "$L/libc-bottom-half/sources/abort.c" >> "$O/list"
# (some of it is for threads, files and clocks, and does not build: a library that calls one is refused as it is linked)
cat > "$O/one" <<END
#!/bin/sh
cd '$M/src'; o=\$(basename "\$(dirname "\$1")")_\$(basename "\$1" .c).o
'$work/cc' -std=gnu99 -D_XOPEN_SOURCE=700 -Iinclude -Iinternal -I../arch/wasm32 -I../arch/generic -I'$L/libc-top-half/headers/private' \\
  -I'$L/libc-bottom-half/headers/private' -I'$L/libc-bottom-half/cloudlibc/src' -I'$L/libc-bottom-half/cloudlibc/src/include' -I'$L/dlmalloc/include' \\
  -I'$L/dlmalloc/src' -c "\$1" -o "$O/\$o" 2>/dev/null || true
END
xargs -P "$JOBS" -n 1 sh "$O/one" < "$O/list"
"$work/cc" -c "$here/system.c" -o "$O/system.o"
R=$work/compiler-rt/lib/builtins
# (WebAssembly's comparisons of long doubles answer an int)
perl -pi -e 's/^typedef (long long|long) CMP_RESULT;/typedef int CMP_RESULT;/' "$R/fp_compare_impl.inc"
for f in multi3 comparetf2 addtf3 subtf3 multf3 divtf3 extenddftf2 extendsftf2 trunctfdf2 trunctfsf2 fixtfsi fixtfdi fixunstfsi fixunstfdi floatsitf floatditf floatunsitf floatunditf \
  udivti3 divti3 umodti3 modti3 udivmodti4 ashlti3 lshrti3 powitf2 fp_mode; do "$work/cc" -c "$R/$f.c" -o "$O/rt_$f.o"; done

# ---- OpenBLAS with LAPACK, as dev/clib/openblas.sh builds WasmTarget's: 64-bit integers, one thread, kernels in C -----------------------------------
B=$work/openblas; O=$work/blas; rm -rf "$O"; mkdir -p "$O" "$work/bin"
perl -0pi -e 's/^int NAME\(/void NAME(/mg; s/return\s*\(?\s*0\s*\)?\s*;/return;/g' "$B/interface/lapack/trtrs.c" "$B/interface/lapack/ztrtrs.c"
perl -pi -e 's/^int NAME/long NAME/' "$B/kernel/generic/lsame.c"
perl -pi -e 's/int dtrtrs_\(/void dtrtrs_(/' "$B/lapack-netlib/SRC/dgglse.c"
perl -pi -e 's/(xerbla\)\(char \*, blasint \*info, )blasint/$1int/' "$B/common_interface.h"
perl -pi -e 's/blasint length/int length/' "$B/driver/others/xerbla.c" "$B/interface/xerbla.c"
find "$B/lapack-netlib/SRC" "$B/lapack-netlib/INSTALL" -name '*.c' -exec perl -pi -e 's/^typedef int logical;/typedef long logical;/' {} +
# (its makefiles take a compiler for a machine they know, a generic RISC-V, whose kernels are C)
printf '#!/bin/bash\na=(); for x in "$@"; do case $x in -march=*|-mabi=*|-mcmodel=*|-fPIC) ;; *) a+=("$x");; esac; done\nexec %s -D__EMSCRIPTEN__ -D_WASI_EMULATED_MMAN "${a[@]}"\n' "$work/cc" > "$work/bin/cc"
printf '#!/bin/bash\nshift 2; for o in "$@"; do [ -f "$o" ] && cp "$o" "%s/"; done; exit 0\n' "$O" > "$work/bin/ar"
chmod +x "$work/bin/cc" "$work/bin/ar"
make -C "$B" -j"$JOBS" libs netlib CC="$work/bin/cc" HOSTCC="$CLANG" AR="$work/bin/ar" RANLIB=true TARGET=RISCV64_GENERIC NOFORTRAN=1 C_LAPACK=1 \
  NO_SHARED=1 NO_LAPACKE=1 USE_THREAD=0 USE_OPENMP=0 INTERFACE64=1 > "$work/openblas.log" 2>&1
"$work/cc" -D__EMSCRIPTEN__ -D_WASI_EMULATED_MMAN -DMAX_CPU_NUMBER=1 -DVERSION='"0.3.29"' -DF_INTERFACE_GFORT -DUSE64BITINT -I"$B" -c "$here/../../../../dev/clib/blas.c" -o "$O/wt_blas.o"
rm -f "$O"/{memory,xerbla,cblas_xerbla,openblas_env,openblas_set_num_threads,parameter}.o
echo "$(ls "$work"/libc/*.o | wc -l) parts of C's library, $(ls "$work"/blas/*.o | wc -l) of OpenBLAS"
