// What WasmTarget's ports and the C libraries need beside them.
#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// The library's memory as the ports read and write it: one access each, which wasm-opt inlines once the library is linked in
// (WasmCodegen.jl's mem_load and mem_store exports, MIT).
uint32_t mem_load8(const uint8_t *p) { return *p; }
uint32_t mem_load32(const uint32_t *p) { return *p; }
uint64_t mem_load64(const uint64_t *p) { return *p; }
void mem_store8(uint8_t *p, uint32_t v) { *p = (uint8_t)v; }
void mem_store32(uint32_t *p, uint32_t v) { *p = v; }
void mem_store64(uint64_t *p, uint64_t v) { *p = v; }

// Operand room, one block per operand of a call, kept and grown; wt_trim gives back what a large number left.
static void *room[8];
static size_t size[8];
void *wt_room(uint32_t k, size_t n) {
  if (n > size[k]) {
    free(room[k]);
    size[k] = n < 256 ? 256 : n + n / 2;
    room[k] = malloc(size[k]);
    if (!room[k]) __builtin_trap();
  }
  return room[k];
}

// The numbers GMP writes a call's results in, each grown by GMP as its functions grow any mpz_t; two in a row are an mpq_t.
typedef struct { int alloc, size; uint64_t *d; } mpz;
static uint64_t none;
static mpz result[4] = {{0, 0, &none}, {0, 0, &none}, {0, 0, &none}, {0, 0, &none}};
void *wt_mpz(uint32_t k) { return &result[k]; }
void wt_trim(void) {
  for (int k = 0; k < 8; k++) { free(room[k]); room[k] = 0; size[k] = 0; }
  for (int k = 0; k < 4; k++) if (result[k].alloc) { free(result[k].d); result[k].alloc = result[k].size = 0; result[k].d = &none; }
}

// printf formats of GMP and MPFR, whose `l` is 64 bits here (long64.h): the C library's `ll`.
static void widen(char *out, const char *in, size_t n) {
  char *end = out + n - 3;
  int directive = 0;
  while (*in && out < end) {
    char c = *in++;
    *out++ = c;
    if (!directive) { directive = c == '%'; continue; }
    if (c == 'l') {
      if (*in == 'l') in++;
      *out++ = 'l';
    } else if (c == '%' || (c >= 'A' && c <= 'Z' && c != 'L') || (c >= 'a' && c <= 'z' && !strchr("hjzt", c))) directive = 0;
  }
  if (*in) __builtin_trap();
  *out = 0;
}
int wt_vsnprintf(char *s, size_t n, const char *fmt, va_list ap) {
  char wide[512];
  widen(wide, fmt, sizeof wide);
  return vsnprintf(s, n, wide, ap);
}
int wt_snprintf(char *s, size_t n, const char *fmt, ...) {
  va_list ap;
  va_start(ap, fmt);
  int r = wt_vsnprintf(s, n, fmt, ap);
  va_end(ap);
  return r;
}
int wt_sprintf(char *s, const char *fmt, ...) {
  va_list ap;
  va_start(ap, fmt);
  int r = wt_vsnprintf(s, (size_t)0x7fffffff, fmt, ap);
  va_end(ap);
  return r;
}

// MPFR's printf of the one number Base and Printf pass it, with the fixed arity a wasm import has.
int mpfr_asprintf(char **, const char *, ...);
int mpfr_snprintf(char *, size_t, const char *, ...);
int wt_mpfr_asprintf(char **out, const char *fmt, const void *x) { return mpfr_asprintf(out, fmt, x); }
int wt_mpfr_snprintf(char *s, size_t n, const char *fmt, const void *x) { return mpfr_snprintf(s, n, fmt, x); }

// The patches applied to MPFR's release, which its build writes into a source of its own: none.
const char *mpfr_get_patches(void) { return ""; }

// A failed assertion, a division by zero or an exhausted memory stops the module; no host is asked to print.
void abort(void) { __builtin_trap(); }
int raise(int sig) { (void)sig; __builtin_trap(); }
void __assert_fail(const char *a, const char *b, int c, const char *d) { (void)a; (void)b; (void)c; (void)d; __builtin_trap(); }
void __gmp_assert_header(const char *f, int l) { (void)f; (void)l; }
void __gmp_assert_fail(const char *f, int l, const char *e) { (void)f; (void)l; (void)e; __builtin_trap(); }
void *__gmp_default_allocate(size_t n) { void *p = malloc(n); if (!p) __builtin_trap(); return p; }
void *__gmp_default_reallocate(void *q, size_t old, size_t n) { (void)old; void *p = realloc(q, n); if (!p) __builtin_trap(); return p; }
void __gmp_default_free(void *p, size_t n) { (void)n; free(p); }
// C's streams reach no host: what the library would write to stderr before it stops, the trap says.
int __imported_wasi_snapshot_preview1_fd_write(int fd, int v, int n, int out) { (void)fd; (void)v; (void)n; (void)out; __builtin_trap(); }
int __imported_wasi_snapshot_preview1_fd_seek(int fd, long long o, int w, int out) { (void)fd; (void)o; (void)w; (void)out; __builtin_trap(); }
int __imported_wasi_snapshot_preview1_fd_close(int fd) { (void)fd; __builtin_trap(); }

void *(*__gmp_allocate_func)(size_t) = __gmp_default_allocate;
void *(*__gmp_reallocate_func)(void *, size_t, size_t) = __gmp_default_reallocate;
void (*__gmp_free_func)(void *, size_t) = __gmp_default_free;
