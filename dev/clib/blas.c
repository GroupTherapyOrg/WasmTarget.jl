// What OpenBLAS's memory.c and xerbla.c (driver/others) do for one thread, in a module that has no operating system.
#include <stdlib.h>
#include <string.h>
#include "common.h"
int blas_cpu_number = 1, blas_num_threads = 1, blas_server_avail = 0;
// the room its kernels pack their operands in (memory.c's, which maps BUFFER_SIZE of pages each): a call holds one or two at a time
static struct { void *p; int used; } held[4];
void *blas_memory_alloc(int unused) {
  for (int k = 0; k < 4; k++) if (!held[k].used) {
    if (!held[k].p && !(held[k].p = aligned_alloc(4096, BUFFER_SIZE + 65536))) __builtin_trap();
    held[k].used = 1;
    return held[k].p;
  }
  __builtin_trap();
}
void blas_memory_free(void *p) { for (int k = 0; k < 4; k++) if (held[k].p == p) held[k].used = 0; }
void *blas_memory_alloc_nolock(int unused) { return blas_memory_alloc(unused); }
void blas_memory_free_nolock(void *p) { blas_memory_free(p); }
int blas_get_cpu_number(void) { return 1; }
// C's exit writes what its files still hold and asks the system to end the process; a module has neither, and stops
_Noreturn void exit(int unused) { __builtin_trap(); }
// the line xerbla.c prints where a routine refuses an argument, kept for the program to print (c_blas_refusal)
static char line[80];
int BLASFUNC(xerbla)(char *name, blasint *info, int length) {
  static const char before[] = " ** On entry to ", between[] = " parameter number ", after[] = " had an illegal value\n";
  char *p = line;
  size_t n = 0;
  int k = (int)*info;
  while (n < 16 && name[n]) n++;
  memcpy(p, before, sizeof before - 1); p += sizeof before - 1;
  for (size_t i = n; i < 6; i++) *p++ = ' ';
  memcpy(p, name, n); p += n;
  memcpy(p, between, sizeof between - 1); p += sizeof between - 1;
  *p++ = k > 9 ? '0' + k / 10 % 10 : ' ';
  *p++ = '0' + k % 10;
  memcpy(p, after, sizeof after);
  return 0;
}
const char *wt_blas_refusal(void) { static char said[80]; if (!line[0]) return 0; memcpy(said, line, sizeof said); line[0] = 0; return said; }
