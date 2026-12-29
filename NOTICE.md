# Third-party code

WasmTarget.jl is under the Apache License 2.0 ([LICENSE.md](LICENSE.md)), except for the code named here, which keeps its own licence.

| Code | From | Licence |
|---|---|---|
| most of `src/`: the compiler, ported file by file (each definition names its source) | [dart2wasm and wasm_builder](https://github.com/dart-lang/sdk) | BSD, below |
| `src/patch/`, parts of `src/julia/` and `ext/`: methods of Julia's Base and standard libraries, and functions of its C runtime | [Julia](https://github.com/JuliaLang/julia) | MIT, below |
| `src/llvm/`, and the 128-bit division in `src/julia/runtime/` | [LLVM and compiler-rt](https://github.com/llvm/llvm-project) | Apache 2.0 with LLVM exceptions, `src/lib/LICENSE.llvm` |
| `src/julia/runtime/gmp.jl` | [GMP](https://gmplib.org) 6.3.0 | LGPL v3 or later, `src/lib/LICENSE.gmp` and `src/lib/LICENSE.gpl3` |
| `src/julia/runtime/mpfr.jl` | [MPFR](https://www.mpfr.org) 4.2.2 | LGPL v3 or later, `src/lib/LICENSE.mpfr` and `src/lib/LICENSE.gpl3` |
| the compiled libraries in `src/lib/` | listed in [src/lib/README.md](src/lib/README.md) | listed there |

A program that WasmTarget compiles holds the parts of this code that it uses.

## Dart

```
Copyright 2012, the Dart project authors.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:
    * Redistributions of source code must retain the above copyright
      notice, this list of conditions and the following disclaimer.
    * Redistributions in binary form must reproduce the above
      copyright notice, this list of conditions and the following
      disclaimer in the documentation and/or other materials provided
      with the distribution.
    * Neither the name of Google LLC nor the names of its
      contributors may be used to endorse or promote products derived
      from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

## Julia

MIT License

Copyright (c) 2009-2024: Jeff Bezanson, Stefan Karpinski, Viral B. Shah, and other contributors: https://github.com/JuliaLang/julia/contributors

Permission is hereby granted, free of charge, to any person obtaining
a copy of this software and associated documentation files (the
"Software"), to deal in the Software without restriction, including
without limitation the rights to use, copy, modify, merge, publish,
distribute, sublicense, and/or sell copies of the Software, and to
permit persons to whom the Software is furnished to do so, subject to
the following conditions:

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE
LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION
OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

end of terms and conditions

Please see [THIRDPARTY.md](./THIRDPARTY.md) for license information for other software used in this project.
