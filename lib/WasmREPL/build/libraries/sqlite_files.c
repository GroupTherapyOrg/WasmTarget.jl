// SQLite's files, where there is no disk: each is a stretch of the library's memory, which lasts as long as the page (sqlite3_vfs, sqlite.org/vfs.html).
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "sqlite3.h"
typedef struct Data { char *name; char *bytes; sqlite3_int64 size, room; struct Data *next; } Data;
typedef struct { sqlite3_file base; Data *data; int temporary; } File;
static Data *all = 0;
static Data *find(const char *name) { for (Data *d = all; d; d = d->next) if (!strcmp(d->name, name)) return d; return 0; }
static void drop(Data *d) { for (Data **p = &all; *p; p = &(*p)->next) if (*p == d) { *p = d->next; break; } free(d->name); free(d->bytes); free(d); }
static int f_close(sqlite3_file *f) { File *x = (File *)f; if (x->temporary && x->data) drop(x->data); x->data = 0; return SQLITE_OK; }
static int f_read(sqlite3_file *f, void *to, int n, sqlite3_int64 at) {
  Data *d = ((File *)f)->data; sqlite3_int64 there = d->size > at ? d->size - at : 0;
  if (there >= n) { memcpy(to, d->bytes + at, n); return SQLITE_OK; }
  if (there) memcpy(to, d->bytes + at, there);
  memset((char *)to + there, 0, n - there);
  return SQLITE_IOERR_SHORT_READ;
}
static int f_write(sqlite3_file *f, const void *from, int n, sqlite3_int64 at) {
  Data *d = ((File *)f)->data;
  if (at + n > d->room) {
    sqlite3_int64 room = d->room * 2 > at + n ? d->room * 2 : at + n + 4096; char *b = realloc(d->bytes, room);
    if (!b) return SQLITE_FULL;
    memset(b + d->room, 0, room - d->room); d->bytes = b; d->room = room;
  }
  memcpy(d->bytes + at, from, n); if (at + n > d->size) d->size = at + n;
  return SQLITE_OK;
}
static int f_truncate(sqlite3_file *f, sqlite3_int64 size) { Data *d = ((File *)f)->data; if (size < d->size) { memset(d->bytes + size, 0, d->size - size); d->size = size; } return SQLITE_OK; }
static int f_sync(sqlite3_file *f, int how) { return SQLITE_OK; }
static int f_size(sqlite3_file *f, sqlite3_int64 *out) { *out = ((File *)f)->data->size; return SQLITE_OK; }
static int f_lock(sqlite3_file *f, int how) { return SQLITE_OK; }
static int f_locked(sqlite3_file *f, int *out) { *out = 0; return SQLITE_OK; }
static int f_control(sqlite3_file *f, int what, void *x) { return SQLITE_NOTFOUND; }
static int f_sector(sqlite3_file *f) { return 4096; }
static int f_traits(sqlite3_file *f) { return 0; }
static const sqlite3_io_methods METHODS = { 1, f_close, f_read, f_write, f_truncate, f_sync, f_size, f_lock, f_lock, f_locked, f_control, f_sector, f_traits };
static int v_open(sqlite3_vfs *v, const char *name, sqlite3_file *f, int flags, int *out) {
  static int unnamed = 0; char own[32]; File *x = (File *)f; x->base.pMethods = 0; x->temporary = !name || (flags & SQLITE_OPEN_DELETEONCLOSE);
  if (!name) { sqlite3_snprintf(sizeof own, own, "temporary-%d", ++unnamed); name = own; }
  Data *d = find(name);
  if (!d) {
    if (!(flags & SQLITE_OPEN_CREATE)) return SQLITE_CANTOPEN;
    d = calloc(1, sizeof *d); if (!d || !(d->name = strdup(name))) return SQLITE_NOMEM;
    d->next = all; all = d;
  }
  x->data = d; x->base.pMethods = &METHODS; if (out) *out = flags;
  return SQLITE_OK;
}
static int v_delete(sqlite3_vfs *v, const char *name, int sync) { Data *d = find(name); if (!d) return SQLITE_IOERR_DELETE_NOENT; drop(d); return SQLITE_OK; }
static int v_access(sqlite3_vfs *v, const char *name, int how, int *out) { *out = find(name) != 0; return SQLITE_OK; }
static int v_full(sqlite3_vfs *v, const char *name, int n, char *out) { sqlite3_snprintf(n, out, "%s", name); return SQLITE_OK; }
static int v_random(sqlite3_vfs *v, int n, char *out) {
  static unsigned long long x = 0; struct timespec t; if (!x) { clock_gettime(CLOCK_REALTIME, &t); x = (unsigned long long)t.tv_sec * 1000000007ull ^ (unsigned long long)t.tv_nsec | 1; }
  for (int i = 0; i < n; i++) { x ^= x << 13; x ^= x >> 7; x ^= x << 17; out[i] = (char)(x >> 24); }
  return n;
}
static int v_sleep(sqlite3_vfs *v, int us) { return us; }
static int v_time64(sqlite3_vfs *v, sqlite3_int64 *out) { struct timespec t; clock_gettime(CLOCK_REALTIME, &t); *out = 210866760000000ll + (sqlite3_int64)t.tv_sec * 1000 + t.tv_nsec / 1000000; return SQLITE_OK; }
static int v_time(sqlite3_vfs *v, double *out) { sqlite3_int64 t; v_time64(v, &t); *out = t / 86400000.0; return SQLITE_OK; }
static int v_error(sqlite3_vfs *v, int n, char *out) { if (n > 0) out[0] = 0; return 0; }
static sqlite3_vfs VFS = { 2, sizeof(File), 1024, 0, "page", 0, v_open, v_delete, v_access, v_full, 0, 0, 0, 0, v_random, v_sleep, v_time, v_error, v_time64 };
int sqlite3_os_init(void) { return sqlite3_vfs_register(&VFS, 1); }
int sqlite3_os_end(void) { return SQLITE_OK; }
