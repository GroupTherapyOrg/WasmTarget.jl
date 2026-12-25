// GMP and MPFR with the `long` of the Julia they are matched against, 64 bits, on wasm32, whose own is 32: every operand Base
// passes as a Clong or a Culong, MPFR's exponent and precision, and the layout of its number (four 8-byte words, as Base's
// BigFloatLayout) are then the native ones. Force-included before each source: the C library's headers first, with their own
// `long`, then the 64-bit one, with the C library functions that take or give a `long` in their `long long` forms.
#include <alloca.h>
#include <ctype.h>
#include <errno.h>
#include <float.h>
#include <inttypes.h>
#include <limits.h>
#include <locale.h>
#include <math.h>
#include <signal.h>
#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <time.h>
#include <unistd.h>
#include <wchar.h>
// the types a `long` macro would break, by the names build.sh writes them with in its copies of the sources
typedef long double wt_ldouble;
typedef long long wt_llong;
typedef unsigned long long wt_ullong;
int wt_sprintf(char *, const char *, ...);
int wt_snprintf(char *, size_t, const char *, ...);
int wt_vsnprintf(char *, size_t, const char *, va_list);
#define strtol strtoll
#define strtoul strtoull
#define labs llabs
#define sprintf wt_sprintf
#define snprintf wt_snprintf
#define vsnprintf wt_vsnprintf
#undef LONG_MAX
#undef LONG_MIN
#undef ULONG_MAX
#define LONG_MAX LLONG_MAX
#define LONG_MIN LLONG_MIN
#define ULONG_MAX ULLONG_MAX
#define long long long
