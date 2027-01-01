#!/usr/bin/env bash
# FFTW 3.3.11 in double and single precision, for the page: fftw.sh <work directory> <out.wasm>, after base.sh. One thread, no SIMD. Under the GPL.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); work=$(cd "$1" && pwd); out=$2; JOBS=${JOBS:-8}
[ -f "$work/fftw.tar.gz" ] || curl -fsSL -o "$work/fftw.tar.gz" https://www.fftw.org/fftw-3.3.11.tar.gz
echo "5630c24cdeb33b131612f7eb4b1a9934234754f9f388ff8617458d0be6f239a1  $work/fftw.tar.gz" | shasum -a 256 -c - >/dev/null
B=$work/fftw; rm -rf "$B"; mkdir -p "$B/obj" "$B/config"; tar xf "$work/fftw.tar.gz" -C "$B" --strip-components 1; cd "$B"
cat > config/config.h <<'END'
#define PACKAGE "fftw"
#define PACKAGE_VERSION "3.3.11"
#define VERSION "3.3.11"
#define FFTW_CC "clang"
#define CODELET_OPTIM ""
#define STDC_HEADERS 1
#define HAVE_STDLIB_H 1
#define HAVE_STRING_H 1
#define HAVE_STDINT_H 1
#define HAVE_INTTYPES_H 1
#define HAVE_STDDEF_H 1
#define HAVE_LIMITS_H 1
#define HAVE_MATH_H 1
#define HAVE_UINTPTR_T 1
#define HAVE_SNPRINTF 1
#define HAVE_MEMSET 1
#define HAVE_MEMMOVE 1
#define HAVE_STRCHR 1
#define HAVE_SQRT 1
#define HAVE_COSL 1
#define HAVE_SINL 1
#define HAVE_TANL 0
#define HAVE_DECL_COSL 1
#define HAVE_DECL_SINL 1
#define HAVE_DECL_COSQ 0
#define HAVE_DECL_SINQ 0
#define SIZEOF_INT 4
#define SIZEOF_UNSIGNED_INT 4
#define SIZEOF_LONG 8
#define SIZEOF_UNSIGNED_LONG 8
#define SIZEOF_LONG_LONG 8
#define SIZEOF_UNSIGNED_LONG_LONG 8
#define SIZEOF_SIZE_T 8
#define SIZEOF_PTRDIFF_T 8
#define SIZEOF_VOID_P 8
#define SIZEOF_FLOAT 4
#define SIZEOF_DOUBLE 8
#define WITH_SLOW_TIMER 1
#define HAVE_GETTIMEOFDAY 1
#define HAVE_SYS_TIME_H 1
END
# what its threads offer, where there is one
cat > config/threads.c <<'END'
#define ONE(p) int p##init_threads(void) { return 1; } void p##cleanup_threads(void) {} void p##plan_with_nthreads(int n) {} int p##planner_nthreads(void) { return 1; } \
  void p##make_planner_thread_safe(void) {} void p##threads_set_callback(void (*f)(void *(*)(char *), char *, unsigned long, int, void *), void *x) {}
ONE(fftw_) ONE(fftwf_)
END
cat > one <<END
#!/bin/sh
n=\$(echo "\$1" | tr / _)
for p in "" "-DFFTW_SINGLE"; do '$work/cc' \$p -DHAVE_CONFIG_H -Iconfig -I. -Ikernel -Iapi -Idft -Idft/scalar -Irdft -Irdft/scalar -Ireodft -c "\$1" -o "obj/\$n\$p.o"; done
END
(ls kernel/*.c api/*.c reodft/*.c dft/*.c rdft/*.c; find dft/scalar rdft/scalar -name '*.c') | grep -v "f77api\|f03api" | xargs -P "$JOBS" -n 1 sh one
"$work/cc" -c config/threads.c -o obj/threads.o
nm obj/*.o 2>/dev/null | awk '$2 ~ /^[TDBCRSVW]$/ && $3 ~ /^fftwf?_/ { print $3 }' | sort -u > names
"$here/link.sh" "$work" "$out" names obj/*.o
"$here/notice.sh" "$work" "$out" "FFTW 3.3.11" https://www.fftw.org/fftw-3.3.11.tar.gz "$B/COPYRIGHT" "$B/COPYING"
