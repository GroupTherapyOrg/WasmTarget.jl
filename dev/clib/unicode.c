// The one field of utf8proc's property record Julia reads by its address (Unicode.combining_class), which a module reads by a call.
#include "utf8proc.h"
int wt_combining_class(int c) { return utf8proc_get_property(c)->combining_class; }
