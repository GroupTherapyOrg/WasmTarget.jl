# C libraries

`julia_c.o` holds the C libraries Julia's Base calls, compiled for WebAssembly from their official releases, at the versions Julia 1.12.7 uses. A program that uses none of them carries nothing from this folder. One that does carries only the functions it calls.

| Library | Version | Used for | Licence |
|---|---|---|---|
| PCRE2 | 10.44 | regular expressions | BSD (`LICENSE.pcre2`) |
| GMP | 6.3.0 | `BigInt` | LGPL v3 or later (`LICENSE.gmp`, `LICENSE.gpl3`) |
| MPFR | 4.2.2 | `BigFloat` | LGPL v3 or later (`LICENSE.mpfr`, `LICENSE.gpl3`) |

It also holds the parts of wasi-libc (MIT) and of LLVM's compiler-rt (Apache 2.0 with LLVM exceptions) that they use.

A module that uses `BigInt` or `BigFloat` contains LGPL code. If you share one, the LGPL asks that people can swap in their own build of the library.

To rebuild `julia_c.o`, or build it from changed sources:

```
CLANG=<a clang with a wasm32 target> LLD=<julia>/libexec/julia/lld bash dev/clib/build.sh <work folder>
```

The script downloads each release and checks its checksum.
