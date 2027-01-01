// What a library on its own asks an operating system for, where there is none.
#include <errno.h>
#include <stddef.h>
#include <sys/uio.h>
#undef errno
_Thread_local int errno = 0;
long sysconf(int name) { return 65536; }
int close(int fd) { errno = EBADF; return -1; }
long long __lseek(int fd, long long to, int from) { errno = ESPIPE; return -1; }
// what it prints goes to the page
__attribute__((import_module("env"), import_name("write"))) int page_write(int fd, const void *p, size_t n);
ssize_t writev(int fd, const struct iovec *v, int n) { ssize_t all = 0; for (int i = 0; i < n; i++) { page_write(fd, v[i].iov_base, v[i].iov_len); all += v[i].iov_len; } return all; }
#include <fcntl.h>
int fcntl(int fd, int what, ...) { errno = EBADF; return -1; }
int __isatty(int fd) { return 0; }
int __wasilibc_open_nomode(const char *path, int how) { errno = ENOENT; return -1; }
ssize_t readv(int fd, const struct iovec *v, int n) { return 0; }
ssize_t read(int fd, void *p, size_t n) { return 0; }
_Noreturn void exit(int code) { __builtin_trap(); }
int raise(int what) { __builtin_trap(); }
void (*signal(int what, void (*how)(int)))(int) { return 0; }
// one thread, which never ends: its keys are places in a table, and nothing is undone at its end
static void *of_key[128];
static unsigned keys = 0;
int pthread_key_create(unsigned *key, void (*undo)(void *)) { if (keys == 128) return EAGAIN; *key = keys++; return 0; }
int pthread_key_delete(unsigned key) { of_key[key] = 0; return 0; }
void *pthread_getspecific(unsigned key) { return of_key[key]; }
int pthread_setspecific(unsigned key, const void *x) { of_key[key] = (void *)x; return 0; }
int __cxa_atexit(void (*f)(void *), void *x, void *of) { return 0; }
// the page's clock: seconds since 1970
#include <time.h>
__attribute__((import_module("env"), import_name("now"))) double page_now(void);
struct __clockid { int id; };
const struct __clockid _CLOCK_REALTIME = { 0 }, _CLOCK_MONOTONIC = { 1 };
int __clock_gettime(clockid_t which, struct timespec *t) { double now = page_now(); t->tv_sec = (time_t)now; t->tv_nsec = (long)((now - (double)t->tv_sec) * 1e9); return 0; }
int clock_gettime(clockid_t which, struct timespec *t) { return __clock_gettime(which, t); }
