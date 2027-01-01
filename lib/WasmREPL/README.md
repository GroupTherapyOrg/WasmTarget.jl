# WasmREPL

Julia itself in a web page. This is a package of its own, beside WasmTarget in one repository:

| | WasmTarget | WasmREPL |
|---|---|---|
| What it does | compiles a program ahead of time | runs Julia source text in the page |
| Julia | 1.12 and 1.13; 1.14 too from 0.10 | 1.14 and later |
| State | stable | early, not registered yet |

A page that only runs a compiled program needs WasmTarget alone. What the compiler learns here goes into WasmTarget, for every version of
Julia it works on; only what a running Julia needs is in this folder.

A small runtime that runs Julia's own lowered code: its types, dispatch, values and builtins, and an interpreter. Julia's Base,
its parser (JuliaSyntax) and its lowering (JuliaLowering) are not rewritten here. They run in it as they are, which is what lets a
page run Julia source text it has never seen.

## What works

| | |
|---|---|
| Source text | parsed, lowered, inferred and optimized by Julia 1.14's own code, running in the page |
| Speed | a function that runs often is compiled to WebAssembly in the page, by Julia's own compiler, itself written ahead as WebAssembly |
| Prompt | values shown as in Julia's REPL, `ans`, `;` to hide, `pkg>` with `]`, completion with Tab |
| Errors | Julia's own messages, with stack traces |
| Standard library | among others LinearAlgebra, Random, Statistics, Dates, Printf, Test and Pkg |
| Packages | `Pkg.add` of a package written in Julia, from the General registry. 40 popular ones come with their compiled code, so DataFrames loads in 1.4 s in Chromium |

`test/programs.txt` has 226 programs. All of them answer exactly as native Julia, interpreted and with each function compiled after its second
call. `test/everyday.txt` has 199 lines the image was not trained on. All but the eight that use random numbers or times were compared with native
Julia's output: 177 of 191 are the same. Two of the others need the eigenvalue routines of the next image, six list methods in another order, one
ends in another digit (the page has no LAPACK), two print times or random numbers, and three differ by how the comparison runs native Julia.

## What does not work yet

- A first visit downloads about 23 MB, compressed. This is the main thing to improve, with the time a new function takes to compile.
- Packages that need a C library other than those in `build/libraries`, or run a program while they install.
- `eigen(A, B)` and `schur(A, B)` of two general matrices, `readline()`, and more than one thread.
- A stack trace gives the line where a function of Julia's own starts, not the statement, and leaves out inlined functions.
- CSV comes without its compiled code: that asks for a part of zlib the page does not have.
- Package files come from jsDelivr by version tag and are not checked against the registry's `git-tree-sha1`.

## Build and run

From the repository's folder, with Julia 1.14 as `julia +rc` and Julia 1.12 as `julia`:

```sh
julia +rc --startup-file=no lib/WasmREPL/build/write.jl julia.image    # the image: Base, parser, lowering, compiler, standard library
julia --project=. lib/WasmREPL/build/compile.jl <folder>                   # the runtime, compiled to WasmGC by WasmTarget
node lib/WasmREPL/build/run.mjs <folder> julia.image "1 + 1"           # run source text in it
```

Writing the image needs about 10 GB of memory. [DESIGN.md](DESIGN.md) says where this goes: Julia's compiler, itself compiled ahead of time.

## Files

| File | What it is | Ported from |
|---|---|---|
| `src/types.jl`, `src/intersect.jl` | types, subtyping, specificity, intersection | `julia/src/subtype.c`, `jltypes.c` |
| `src/values.jl`, `src/modules.jl` | objects, memory, layouts, modules and bindings | `datatype.c`, `genericmemory.c`, `module.c` |
| `src/interpreter.jl` | lowered code, dispatch | `interpreter.c`, `gf.c` |
| `src/builtins.jl`, `src/intrinsics.jl`, `src/foreign.jl` | builtin functions, and the C functions Base calls | `builtins.c`, `runtime_intrinsics.c` |
| `src/library.jl` | calls of C libraries that are no part of the page, each in a memory of its own | `ccall.cpp`, `runtime_ccall.cpp` |
| `src/toplevel.jl`, `src/macros.jl` | top-level code, struct definitions, `macroexpand` | `toplevel.c`, `ast.c`, `macroexpand.scm` |
| `src/image.jl`, `build/write.jl` | the image, read when first asked for, and what writes it | `staticdata.c` in purpose |
| `src/optimized.jl`, `src/emit.jl` | code Julia's compiler makes in the page, and WebAssembly from it | V8's Liftoff; "Beyond Relooper" |
| `web/repl.mjs`, `web/repl.css` | the prompt as a card for any page: `mountRepl(element, { base })` | |
| `web/index.html`, `web/worker.js` | a page with one, and the worker that Julia runs in | |
| `build/bundle.jl` | the files a site serves, in one archive; the documentation's playground takes them from a release | |
| `src/package.jl`, `src/recording.jl`, `build/loading.jl` | a file for each package, written when it is first loaded from its source and read instead of it from then on | `.ji` files: `staticdata.c`, `loading.jl` |
| `build/pack.jl` | the writer's last step: the same image in half the bytes | |
| `src/whole.jl`, `build/whole.jl`, `build/weigh.jl` | the image's functions written ahead as WebAssembly (`compiler.wasm` beside the page), and what each takes of the browser's stack | |
| `src/compiled.jl`, `build/packages.mjs` | the compiled code in such a file, and what makes the files of the popular packages for a site | the native part of `.ji` files: `staticdata.c`, PrecompileTools |
| `build/registry.jl`, `build/sources.jl`, `web/registry.mjs` | the package registry and the sources of popular packages, which the site holds beside the page | |
| `src/files.jl`, `build/packages.jl` | files in memory, the registry, and Pkg in a page | Emscripten's MEMFS |
| `build/matrices.jl`, `build/eigenvalues.jl` | matrix routines in Julia | reference LAPACK |
| `src/page.jl` | what a page calls | |
| `src/lift.jl` | reads the image from the session that builds it | |

## Tests

Each is checked against native Julia, and runs with `julia +rc --startup-file=no lib/WasmREPL/test/<name>.jl`:

- `image.jl <image>` (any Julia): the programs of `programs.txt` from the image alone, output and error text included;
- `eval.jl`: the programs of `programs.txt`, given as source text;
- `calls.jl`: calls of Base's functions;
- `packages.jl <image>`: packages' files with their compiled code, made in one session and used in another;
- `types.jl`, `dispatch.jl`, `meet.jl`: subtyping, method choice and intersection over the signatures of Base's methods.
