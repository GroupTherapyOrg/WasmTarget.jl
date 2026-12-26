/* The functions of libf2c that AMOS translated by f2c calls (special.sh), each what libf2c's own is: libf2c/z_abs.c, d_sign.c and
   pow_dd.c. Fortran's output is asked for only where I1MACH, D1MACH or XERROR refuse an index no caller gives, so those end the
   program. */
#include "f2c.h"
#undef abs
double hypot(double, double);
double pow(double, double);
double copysign(double, double);

double z_abs(doublecomplex *z) { return hypot(z->r, z->i); }
double d_sign(doublereal *a, doublereal *b) { return copysign(*a, *b); }
double pow_dd(doublereal *a, doublereal *b) { return pow(*a, *b); }

int s_stop(char *s, ftnlen n) { __builtin_trap(); }
integer s_wsfe(cilist *a) { __builtin_trap(); }
integer e_wsfe(void) { __builtin_trap(); }
integer s_wsle(cilist *a) { __builtin_trap(); }
integer e_wsle(void) { __builtin_trap(); }
integer do_lio(ftnint *type, ftnint *number, char *ptr, ftnlen len) { __builtin_trap(); }
