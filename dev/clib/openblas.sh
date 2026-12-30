#!/usr/bin/env bash
# Build src/lib/openblas.a: OpenBLAS 0.3.29 with its LAPACK, the release Julia 1.12.7 links (julia/deps/openblas.version), with
# Julia's 64-bit integers, one thread and its kernels in plain C. It holds the routines LinearAlgebra calls (openblas.txt) and
# what they reach; a compile links from it what a program calls (src/julia/wasm_link.jl).
#   bash dev/clib/openblas.sh <work directory>
# after build.sh, with the same work directory and the same CLANG and LLD.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); lib=$here/../../src/lib
work=${1:?a work directory}; work=$(cd "$work" && pwd)
CLANG=${CLANG:-clang}; LLD=${LLD:-lld}; JOBS=${JOBS:-8}
SYS=$work/wasi-sysroot-24.0; RT=$work/libclang_rt.builtins-wasm32-wasi-24.0/libclang_rt.builtins-wasm32.a
[ -d "$SYS" ] || { echo "run build.sh in this work directory first" >&2; exit 1; }
[ -f "$work/openblas.tar.gz" ] || curl -fsSL -o "$work/openblas.tar.gz" https://github.com/OpenMathLib/OpenBLAS/releases/download/v0.3.29/OpenBLAS-0.3.29.tar.gz
echo "046316b4297460bffca09c890ecad17ea39d8b3db92ff445d03b547dd551663d37e40f38bce8ae11e2994374ff01e622b408da27aa8e40f4140185ee8f001a60  $work/openblas.tar.gz" | shasum -a 512 -c - >/dev/null || { echo "openblas.tar.gz: checksum mismatch" >&2; exit 1; }
B=$work/openblas; rm -rf "$B"; mkdir -p "$B/bin" "$B/obj" "$B/inc/sys"
tar xf "$work/openblas.tar.gz" -C "$B"; O=$B/OpenBLAS-0.3.29

# `long` is 32 bits in wasm32, where a 64-bit integer is `long long`
perl -0pi -e 's/typedef BLASLONG blasint;\n#if defined\(OS_WINDOWS\) && defined\(__64BIT__\)/typedef long long blasint;\n#if 1/' "$O/common.h"
grep -q "typedef long long blasint;" "$O/common.h"
find "$O/lapack-netlib/SRC" "$O/lapack-netlib/INSTALL" -name '*.c' -exec perl -pi -e 's/^typedef BLASLONG blasint;/typedef long long blasint;/; s/^typedef int logical;/typedef long long logical;/; s/blasabs\(x\) labs\(x\)/blasabs(x) llabs(x)/' {} +
# wasm calls a function by its exact type, and OpenBLAS defines three by another than its LAPACK declares: trtrs, xerbla and lsame
perl -0pi -e 's/^int NAME\(/void NAME(/mg; s/return\s*\(?\s*0\s*\)?\s*;/return;/g' "$O/interface/lapack/trtrs.c" "$O/interface/lapack/ztrtrs.c"
perl -pi -e 's/^int NAME/long long NAME/' "$O/kernel/generic/lsame.c"
perl -pi -e 's/int dtrtrs_\(/void dtrtrs_(/' "$O/lapack-netlib/SRC/dgglse.c"
perl -pi -e 's/(xerbla\)\(char \*, blasint \*info, )blasint/$1int/' "$O/common_interface.h"
perl -pi -e 's/blasint length/int length/' "$O/driver/others/xerbla.c" "$O/interface/xerbla.c"

# OpenBLAS's makefiles take a compiler for a machine they know: its generic RISC-V, whose kernels are C, without that machine's flags
touch "$B/inc/sys/shm.h" "$B/inc/sys/ipc.h"
WASM="$CLANG --target=wasm32-wasip1 --sysroot=$SYS -isystem $SYS/include/wasm32-wasip1 -D__EMSCRIPTEN__ -D_WASI_EMULATED_PROCESS_CLOCKS \
  -D_WASI_EMULATED_SIGNAL -D_WASI_EMULATED_MMAN -I$B/inc -O2 -fdata-sections -ffunction-sections -mbulk-memory -msign-ext -mnontrapping-fptoint -ffile-prefix-map=$O=openblas -ffile-prefix-map=$here=clib -w"
cat > "$B/bin/cc" <<END
#!/bin/bash
a=(); for x in "\$@"; do case \$x in -march=*|-mabi=*|-mcmodel=*|-fPIC) ;; *) a+=("\$x");; esac; done
exec $WASM "\${a[@]}"
END
cat > "$B/bin/ar" <<END
#!/bin/bash
shift 2; for o in "\$@"; do [ -f "\$o" ] && cp "\$o" "$B/obj/"; done; exit 0
END
chmod +x "$B/bin/cc" "$B/bin/ar"
make -C "$O" -j"$JOBS" libs netlib CC="$B/bin/cc" HOSTCC="$CLANG" AR="$B/bin/ar" RANLIB=true TARGET=RISCV64_GENERIC NOFORTRAN=1 C_LAPACK=1 \
  NO_SHARED=1 NO_LAPACKE=1 USE_THREAD=0 USE_OPENMP=0 INTERFACE64=1 > "$work/openblas.log" 2>&1
$WASM -c "$here/exit.c" -o "$B/obj/wt_exit.o"
$WASM -DMAX_CPU_NUMBER=1 -DVERSION='"0.3.29"' -DF_INTERFACE_GFORT -DUSE64BITINT -I"$O" -c "$here/blas.c" -o "$B/obj/wt_blas.o"
rm -f "$B"/obj/{memory,xerbla,cblas_xerbla,openblas_env,openblas_set_num_threads,parameter}.o

# the objects those routines reach, with the parts of wasi-libc and of the compiler's own runtime julia_c.o has not; a type two of them give a function differently is an error
cd "$B"; mkdir -p libc rt
# (an archive's members, read here: macOS's ar does not know this format)
members() { perl -e 'local $/; open F, "<:raw", $ARGV[0]; $_ = <F>; my ($at, $names) = (8, "");
  while ($at < length) { my ($n, $size) = (substr($_, $at, 16), 0 + substr($_, $at + 48, 10)); my $data = substr($_, $at + 60, $size); $at += 60 + $size + $size % 2;
    $n =~ s/\s+$//; if ($n eq "//") { $names = $data; next } next if $n =~ m{^/(SYM64/)?$};
    $n = $1 if $n =~ m{^/(\d+)$} && substr($names, $1) =~ m{^([^/\n]+)/}; $n =~ s{/$}{}; open O, ">:raw", "$ARGV[1]/$n"; print O $data; close O }' "$1" "$2"; }
members "$SYS/lib/wasm32-wasip1/libc.a" libc; members "$RT" rt; rm libc/exit.o
"$LLD" -flavor wasm --no-entry --gc-sections --fatal-warnings --trace $(sed 's/^/--export=/' "$here/openblas.txt") --export=wt_blas_refusal "$lib/julia_c.o" \
  --start-lib obj/*.o libc/*.o rt/* --end-lib -o reached.wasm > reached.txt
rm -f "$lib/openblas.a"
ZERO_AR_DATE=1 ar -rcS "$lib/openblas.a" $(grep -E "^(obj|libc|rt)/" reached.txt | sort -u)
"${JULIA:-julia}" --startup-file=no "$here/signatures.jl" reached.wasm "$lib/openblas.txt"
cp "$O/LICENSE" "$lib/LICENSE.openblas"; cp "$O/lapack-netlib/LICENSE" "$lib/LICENSE.lapack"
! strings "$lib/openblas.a" | grep -F "$work" || { echo "the archive names the building machine's folders" >&2; exit 1; }
ls -l "$lib"
