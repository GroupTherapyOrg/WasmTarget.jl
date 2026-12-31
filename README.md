<div align="center">

# WasmTarget.jl

### Julia programs that run in the browser

WasmTarget compiles a Julia function to WebAssembly. A web page or Node.js runs it without a server and without installing Julia.

[![CI](https://github.com/GroupTherapyOrg/WasmTarget.jl/actions/workflows/ci.yml/badge.svg)](https://github.com/GroupTherapyOrg/WasmTarget.jl/actions/workflows/ci.yml)
[![Aqua QA](https://juliatesting.github.io/Aqua.jl/dev/assets/badge.svg)](https://github.com/JuliaTesting/Aqua.jl)
[![Fuzzy Tests](https://raw.githubusercontent.com/Seelengrab/Supposition.jl/main/badge.svg)](https://github.com/Seelengrab/Supposition.jl)
[![Docs](https://img.shields.io/badge/docs-stable-blue.svg)](https://grouptherapyorg.github.io/WasmTarget.jl/)
[![License: Apache 2.0](https://img.shields.io/badge/License-Apache_2.0-blue.svg)](LICENSE.md)

</div>

## Install

```julia
using Pkg
Pkg.add("WasmTarget")
```

It needs Julia 1.12 or 1.13. On 1.13, `Meta.parse` and a few other calls are refused. To run the compiled files outside a browser, use Node.js 24 or newer.

## Compile a function

```julia
using WasmTarget

add(a, b) = a + b

write("add.wasm", WasmTarget.compile(add, (Float64, Int32)))
```

```javascript
import fs from "node:fs";

const { instance } = await WebAssembly.instantiate(fs.readFileSync("add.wasm"));
console.log(instance.exports.add(2.5, 4)); // 6.5
```

A program that prints, waits or uses the clock needs a small JavaScript file that comes with the package. [Getting started](https://grouptherapyorg.github.io/WasmTarget.jl/getting-started/) shows a whole page that runs one.

## What works

Ordinary Julia: structs, multiple dispatch, closures, arrays, dictionaries, exceptions, strings, printing, tasks and channels. Of the standard library: `LinearAlgebra`, `Statistics`, `Dates`, `Random`, `Printf`, `Logging`, `Markdown` and more. `BigInt`, `BigFloat`, regular expressions and matrix factorizations use the same C libraries as Julia, compiled to WebAssembly.

Not yet: `eval`, files and standard input, sparse solvers, and `combine` and joins in DataFrames.

[What works](https://grouptherapyorg.github.io/WasmTarget.jl/works/) has the full table, each row with the file that checks it. [Examples](https://grouptherapyorg.github.io/WasmTarget.jl/examples/) runs whole programs in the page. The [playground](https://grouptherapyorg.github.io/WasmTarget.jl/playground/) is a preview, still in development, of Julia itself with its compiler running in the browser.

## How answers are checked

The tests run the same functions in native Julia and in WebAssembly and compare the answers. Most must be equal to the last bit. Matrix results from OpenBLAS are compared to nine digits. Long calculations, such as a SciML solver or an image filter, can differ from native Julia in the last digits. [Differences](https://grouptherapyorg.github.io/WasmTarget.jl/differences/) lists every known difference from native Julia.

## When a program is refused

The whole program is compiled before it runs. If WasmTarget cannot find a method the program might call, `compile` stops with a `WasmTarget.RejectionError` that says which call and where. It usually helps to mark globals `const`, to give struct fields a concrete type or a type parameter, and to use arrays of one type.

## Packages built on it

- [Therapy.jl](https://github.com/GroupTherapyOrg/Therapy.jl): web pages with parts written in Julia.
- [WasmMakie.jl](https://github.com/GroupTherapyOrg/WasmMakie.jl): Makie plots that run in the browser.
- [Snapshot.jl](https://github.com/GroupTherapyOrg/Snapshot.jl): Pluto notebooks as pages that need no server.

## Run the tests

```bash
julia --project=. -e 'using Pkg; Pkg.test()'   # the package's tests, need Node.js 26
julia --project=. test/smoke.jl                # native Julia against WebAssembly, needs Node.js 26
julia --project=test/fuzz test/fuzz/run.jl smoke
```

## Build the docs

```bash
julia --project=docs -e 'using Pkg; Pkg.instantiate()'
julia --project=docs docs/app.jl build     # the first build compiles every example, which takes several minutes
julia --project=docs docs/app.jl preview   # then open http://127.0.0.1:4174/WasmTarget.jl/
```

## License

Apache License 2.0. See [LICENSE.md](LICENSE.md). The parts ported from Dart, Julia, LLVM, GMP and MPFR keep their own licences, listed in [NOTICE.md](NOTICE.md). A compiled program also contains the parts it uses of the C libraries in [src/lib](src/lib/README.md), under their own licences. `BigInt` and `BigFloat` bring in GMP and MPFR, which are LGPL v3.
