#!/usr/bin/env bash
# SuiteSparse 7.14.0, the version Julia 1.14 has, for the page: suitesparse.sh <work directory> <out.wasm>, after base.sh. CHOLMOD with METIS, UMFPACK, SPQR, KLU
# and what they need, one file for all of Julia's `libcholmod`, `libumfpack`, `libspqr`, …: they share their settings. UMFPACK, SPQR, and parts of CHOLMOD are
# under the GPL.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); work=$(cd "$1" && pwd); out=$2; JOBS=${JOBS:-8}
[ -f "$work/suitesparse.tar.gz" ] || curl -fsSL -o "$work/suitesparse.tar.gz" https://github.com/DrTimothyAldenDavis/SuiteSparse/archive/refs/tags/v7.14.0.tar.gz
echo "c552c4b4bb7d0978796e57263a73295bca0c6b41ad137b45b4f264cfe9300fcb  $work/suitesparse.tar.gz" | shasum -a 256 -c - >/dev/null
B=$work/suitesparse; rm -rf "$B"; mkdir -p "$B/obj"
tar xf "$work/suitesparse.tar.gz" -C "$B" --strip-components 1 SuiteSparse-7.14.0/{SuiteSparse_config,AMD,CAMD,COLAMD,CCOLAMD,CHOLMOD,UMFPACK,SPQR,BTF,KLU,LDL,RBio,LICENSE.txt}
cd "$B"
# (OpenBLAS's potrf returns an int, which WebAssembly holds its callers to)
perl -0pi -e 's/void (SUITESPARSE_LAPACK_[SDCZ]POTRF)/int $1/g' SuiteSparse_config/SuiteSparse_config.h
flags="-DNDEBUG -DNPRINT -DNTIMER -DNOPENMP -DBLAS64 $(for d in SuiteSparse_config {AMD,CAMD,COLAMD,CCOLAMD,CHOLMOD,UMFPACK,SPQR,BTF,KLU,LDL,RBio}/Include CHOLMOD UMFPACK/Source CHOLMOD/SuiteSparse_metis/{include,GKlib,libmetis}; do printf -- '-I%s ' "$d"; done)"
cat > one <<END
#!/bin/sh
case \$1 in *.cpp) c='$work/c++'; std=c++11;; *) c='$work/cc'; std=gnu11;; esac
"\$c" -std=\$std $flags -c "\$1" -o "obj/\$(echo "\$1" | tr / _).o"
END
ls SuiteSparse_config/*.c {AMD,CAMD,COLAMD,CCOLAMD,BTF,KLU,LDL,RBio}/Source/*.c UMFPACK/Source2/*.c SPQR/Source/*.cpp CHOLMOD/{Check,Cholesky,MatrixOps,Modify,Partition,Supernodal,Utility}/cholmod*.c |
  xargs -P "$JOBS" -n 1 sh one
grep -ohE '\b(SuiteSparse|cholmod|umfpack|SuiteSparseQR_C|klu|btf|amd|camd|colamd|symamd|ccolamd|csymamd|ldl|RB)_[A-Za-z_0-9]*' SuiteSparse_config/SuiteSparse_config.h {AMD,CAMD,COLAMD,CCOLAMD,CHOLMOD,UMFPACK,SPQR,BTF,KLU,LDL}/Include/*.h | sort -u > names
echo SuiteSparseQR_C >> names
"$here/link.sh" "$work" "$out" names obj/*.o
"$here/notice.sh" "$work" "$out" "SuiteSparse 7.14.0" https://github.com/DrTimothyAldenDavis/SuiteSparse/archive/refs/tags/v7.14.0.tar.gz "$B/LICENSE.txt"
