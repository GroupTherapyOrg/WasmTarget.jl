# C libraries

`julia_c.o` holds the C libraries Julia's Base calls, compiled for WebAssembly from their official releases, at the versions Julia 1.12.7 uses. A program that uses none of them carries nothing from this folder. One that does carries only the functions it calls.

| Library | Version | Used for | Licence |
|---|---|---|---|
| PCRE2 | 10.44 | regular expressions | BSD (`LICENSE.pcre2`) |
| GMP | 6.3.0 | `BigInt` | LGPL v3 or later (`LICENSE.gmp`, `LICENSE.gpl3`) |
| MPFR | 4.2.2 | `BigFloat` | LGPL v3 or later (`LICENSE.mpfr`, `LICENSE.gpl3`) |

`openblas.a` holds the routines of OpenBLAS and LAPACK that Julia's LinearAlgebra calls. `openblas.txt` lists each one with its WebAssembly type.

| Library | Version | Used for | Licence |
|---|---|---|---|
| OpenBLAS | 0.3.29 | `LinearAlgebra` | BSD (`LICENSE.openblas`) |
| LAPACK | the one in OpenBLAS | `eigen`, `schur`, `exp` of a matrix and others | BSD (`LICENSE.lapack`) |

`stdlib.a` holds three smaller libraries, listed in `stdlib.txt` the same way.

| Library | Version | Used for | Licence |
|---|---|---|---|
| dSFMT | 2.2.5 | `MersenneTwister` | BSD (`LICENSE.dsfmt`) |
| utf8proc | 2.10.0 | `Unicode.normalize` | MIT (`LICENSE.utf8proc`) |
| zlib | 1.3.1 | CodecZlib.jl, and CSV.jl through it | zlib (`LICENSE.zlib`) |

`special.a` holds the libraries SpecialFunctions.jl calls, listed in `special.txt` the same way.

| Library | Version | Used for | Licence |
|---|---|---|---|
| openlibm | 0.8.7 | `gamma`, `erfc`, `besselj` of integer order | MIT, ISC and BSD (`LICENSE.openlibm`) |
| Faddeeva, in openspecfun | 0.5.6 | `erfcx`, `erfi`, `dawson`, `erf` of a complex number | MIT (`LICENSE.openspecfun`) |
| AMOS, in openspecfun | 0.5.6 | `airyai`, `besselj`, `hankelh1` and others | public domain (`LICENSE.openspecfun`) |

AMOS is Fortran, translated to C by netlib's f2c.

These files also hold the parts of wasi-libc (MIT) and of LLVM's compiler-rt (Apache 2.0 with LLVM exceptions) that these libraries use.

A module that uses `BigInt` or `BigFloat` contains LGPL code. If you share one, the LGPL asks that people can swap in their own build of the library.

To rebuild them, or build them from changed sources:

```
CLANG=<a clang with a wasm32 target> LLD=<julia>/libexec/julia/lld bash dev/clib/build.sh <work folder>
CLANG=<the same clang> LLD=<the same lld> bash dev/clib/openblas.sh <the same work folder>
CLANG=<the same clang> LLD=<the same lld> bash dev/clib/stdlib.sh <the same work folder>
CLANG=<the same clang> LLD=<the same lld> bash dev/clib/special.sh <the same work folder>
```

The scripts download each release and check its checksum.
