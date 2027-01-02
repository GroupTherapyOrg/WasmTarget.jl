// A small library with the shapes C's have: a handle it opens and keeps, a place it writes an address in, text both ways, numbers of each
// size, state of its own between calls. test/src/given_libraries.jl calls it; counter.a is this, built by build.sh.
typedef __SIZE_TYPE__ size_t;
void *malloc(size_t);
void free(void *);

typedef struct { int count; double total; char name[24]; } counter;

static int opened = 0;

int counter_open(const char *name, counter **out) {
  counter *c = malloc(sizeof(counter));
  if (!c) return 1;
  int i = 0;
  for (; name[i] && i < 23; i++) c->name[i] = name[i];
  c->name[i] = 0;
  c->count = 0;
  c->total = 0;
  opened++;
  *out = c;
  return 0;
}
void counter_add(counter *c, const double *xs, size_t n) {
  for (size_t i = 0; i < n; i++) { c->total += xs[i]; c->count++; }
}
double counter_mean(const counter *c, int *count) {
  *count = c->count;
  return c->count ? c->total / c->count : 0;
}
const char *counter_name(const counter *c) { return c->name; }
int counter_opened(void) { return opened; }
void counter_close(counter *c) { opened--; free(c); }
// the handles of a list, closed one by one
int counter_close_all(counter **cs, int n) {
  for (int i = 0; i < n; i++) { counter_close(cs[i]); cs[i] = 0; }
  return n;
}
void counter_double(short *xs, size_t n) { for (size_t i = 0; i < n; i++) xs[i] *= 2; }
float counter_scale(float x, long long k) { return x * (float)k; }
const char *counter_none(void) { return 0; }
const char *counter_find(const char *s, int c) { for (; *s; s++) if (*s == c) return s; return 0; }
const double *counter_largest(const double *xs, long long n) { const double *m = xs; for (long long i = 1; i < n; i++) if (xs[i] > *m) m = xs + i; return m; }
int counter_first(int n, ...) { __builtin_va_list a; __builtin_va_start(a, n); int r = __builtin_va_arg(a, int); __builtin_va_end(a); return r; }
double counter_apply(double (*f)(double), double x) { return f(x); }

// what only an operating system answers
__attribute__((import_module("wasi_snapshot_preview1"), import_name("sched_yield"))) int yield(void);
int counter_wait(void) { return yield(); }
