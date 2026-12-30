# WasmJulia

Julia itself in a web page. This is a package of its own, beside WasmTarget in one repository:

| | WasmTarget | WasmJulia |
|---|---|---|
| What it does | compiles a program ahead of time | runs Julia source text in the page |
| Julia | 1.12 and 1.13; 1.14 too from 0.10 | 1.14 and later |
| State | stable | early, not registered yet |

A page that only runs a compiled program needs WasmTarget alone. What the compiler learns here goes into WasmTarget, for every version of
Julia it works on; only what a running Julia needs is in this folder.

A small runtime that runs Julia's own lowered code: its types, dispatch, values and builtins, and an interpreter. Julia's Base,
its parser (JuliaSyntax) and its lowering (JuliaLowering) are not rewritten here. They run in it as they are, which is what lets a
page run Julia source text it has never seen.

Work in progress. `julia +rc --startup-file=no lib/WasmJulia/build/write.jl julia.image` writes the image from Julia 1.14: Base, its parser, its
lowering and its compiler. `lib/WasmJulia/build/compile.jl` compiles the runtime to WasmGC with WasmTarget, and `node lib/WasmJulia/build/run.mjs <folder>
<image> "<source>"` runs source text in it. All 119 programs of `test/programs.txt` answer as native Julia, interpreted or with each function
compiled to WebAssembly in the page. [DESIGN.md](DESIGN.md) says where this goes: Julia's compiler, itself compiled.

| File | What it is | Ported from |
|---|---|---|
| `src/types.jl`, `src/intersect.jl` | types, subtyping, specificity, intersection | `julia/src/subtype.c`, `jltypes.c` |
| `src/values.jl`, `src/modules.jl` | objects, memory, layouts, modules and bindings | `datatype.c`, `genericmemory.c`, `module.c` |
| `src/interpreter.jl` | lowered code, dispatch | `interpreter.c`, `gf.c` |
| `src/builtins.jl`, `src/intrinsics.jl`, `src/foreign.jl` | builtin functions, and the C functions Base calls | `builtins.c`, `runtime_intrinsics.c` |
| `src/toplevel.jl`, `src/macros.jl` | top-level code, struct definitions, `macroexpand` | `toplevel.c`, `ast.c`, `macroexpand.scm` |
| `src/image.jl`, `build/write.jl` | the image, read when first asked for, and what writes it | `staticdata.c` in purpose |
| `src/optimized.jl`, `src/emit.jl` | code Julia's compiler makes in the page, and WebAssembly from it | V8's Liftoff; "Beyond Relooper" |
| `src/page.jl` | what a page calls | |
| `src/lift.jl` | reads the image from the session that builds it | |

Tests, each against native Julia, run with `julia +rc --startup-file=no lib/WasmJulia/test/<name>.jl`:

- `image.jl <image>` (any Julia): the programs of `programs.txt` from the image alone, output and error text included;
- `eval.jl`: the programs of `programs.txt`, given as source text;
- `calls.jl`: calls of Base's functions;
- `types.jl`, `dispatch.jl`, `meet.jl`: subtyping, method choice and intersection over the signatures of Base's methods.
