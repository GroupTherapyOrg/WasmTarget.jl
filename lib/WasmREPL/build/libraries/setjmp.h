// A library that jumps out of an error does not go on after one here: it stops.
#ifndef WT_SETJMP_H
#define WT_SETJMP_H
typedef int jmp_buf[1];
typedef int sigjmp_buf[1];
#define setjmp(at) ((void)(at), 0)
#define sigsetjmp(at, mask) ((void)(at), 0)
#define longjmp(at, value) __builtin_trap()
#define siglongjmp(at, value) __builtin_trap()
#endif
