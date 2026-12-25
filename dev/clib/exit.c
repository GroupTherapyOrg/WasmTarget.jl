// C's exit writes what its files still hold and asks the system to end the process; a module has neither, and stops
_Noreturn void exit(int unused) { __builtin_trap(); }
// (a source of its own: each archive holds it, and a program links one)
