# Julia in the page

A small runtime that runs Julia's own lowered code: its types, dispatch, values and builtins, and an interpreter. Julia's Base,
its parser (JuliaSyntax) and its lowering (JuliaLowering) are not rewritten here. They run in it as they are, which is what lets a
page run Julia source text it has never seen.

Work in progress. It needs Julia 1.14, and for now it runs inside a normal Julia session. The next steps are to write the image
(Base's methods and values) to a file, and to compile this runtime itself to WasmGC with WasmTarget.

| File | What it is | Ported from |
|---|---|---|
| `src/types.jl`, `src/intersect.jl` | types, subtyping, specificity, intersection | `julia/src/subtype.c`, `jltypes.c` |
| `src/values.jl`, `src/modules.jl` | objects, memory, layouts, modules and bindings | `datatype.c`, `genericmemory.c`, `module.c` |
| `src/interpreter.jl` | lowered code, dispatch | `interpreter.c`, `gf.c` |
| `src/builtins.jl`, `src/intrinsics.jl`, `src/foreign.jl` | builtin functions, and the C functions Base calls | `builtins.c`, `runtime_intrinsics.c` |
| `src/toplevel.jl`, `src/macros.jl` | top-level code, struct definitions, `macroexpand` | `toplevel.c`, `ast.c`, `macroexpand.scm` |
| `src/lift.jl` | reads the image from the session that builds it | |

Tests, each against native Julia, run with `julia +rc --startup-file=no page/test/<name>.jl`:

- `eval.jl`: the programs of `programs.txt`, given as source text;
- `calls.jl`: calls of Base's functions;
- `types.jl`, `dispatch.jl`, `meet.jl`: subtyping, method choice and intersection over the signatures of Base's methods.
