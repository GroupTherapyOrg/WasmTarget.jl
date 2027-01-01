#!/usr/bin/env bash
# Build SuiteSparse 7.8.3, the version Julia 1.12 links, for wasm32: UMFPACK, the LU that `A \ b` of a sparse matrix calls, with the orderings it
# uses. WasmTarget does not ship it (UMFPACK is under the GPL): a program is given it, `libraries = ["libumfpack" => "libumfpack.a"]`.
#   bash dev/clib/suitesparse.sh <work directory> <file to write>
# after build.sh, with the same work directory and the same CLANG.
set -euo pipefail
work=${1:?a work directory}; work=$(cd "$work" && pwd); to=${2:?the archive to write}
CLANG=${CLANG:-clang}; JOBS=${JOBS:-8}
SYS=$work/wasi-sysroot-24.0
[ -d "$SYS" ] || { echo "run build.sh in this work directory first" >&2; exit 1; }
[ -f "$work/suitesparse.tar.gz" ] || curl -fsSL -o "$work/suitesparse.tar.gz" https://github.com/DrTimothyAldenDavis/SuiteSparse/archive/refs/tags/v7.8.3.tar.gz
echo "fc0fd0aaf55a6712a3b8ca23bf7536a31d52033e090370ebbf291f05d0e073c7dcfd991a80b037f54663f524804582b87af86522c2e4435091527f0d3c189244  $work/suitesparse.tar.gz" | shasum -a 512 -c - >/dev/null
B=$work/suitesparse; rm -rf "$B"; mkdir -p "$B/obj"
tar xf "$work/suitesparse.tar.gz" -C "$B" --strip-components 1 SuiteSparse-7.8.3/{SuiteSparse_config,AMD,COLAMD,UMFPACK}
# its BLAS is WasmTarget's (src/lib/openblas.a): integers of 64 bits, names with an underscore and no suffix, no lengths of texts. Nothing is
# printed and no clock read, which would ask the host; METIS and CHOLMOD's orderings, which UMFPACK uses only when asked, are left out
C="$CLANG --target=wasm32-wasip1 --sysroot=$SYS -isystem $SYS/include/wasm32-wasip1 -O2 -fdata-sections -ffunction-sections -mbulk-memory -msign-ext -mnontrapping-fptoint -ffile-prefix-map=$B=. -w \
  -DNDEBUG -DNPRINT -DNTIMER -DNCHOLMOD -DNOPENMP -DBLAS64 -I$B/SuiteSparse_config -I$B/AMD/Include -I$B/COLAMD/Include -I$B/UMFPACK/Include -I$B/UMFPACK/Source"
ls "$B"/SuiteSparse_config/*.c "$B"/AMD/Source/*.c "$B"/COLAMD/Source/*.c "$B"/UMFPACK/Source2/*.c |
  xargs -P "$JOBS" -I{} sh -c "exec $C"' -c "$1" -o "'"$B/obj"'/$(basename "$1" .c).o"' _ {}
rm -f "$to"; ZERO_AR_DATE=1 ar -rcS "$to" "$B"/obj/*.o
ls -l "$to"
