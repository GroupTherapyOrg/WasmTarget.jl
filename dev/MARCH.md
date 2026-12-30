# The plan — open work only

`dev/CHARTER.md` defines done; this file lists the work still open against it and nothing
else. When an item closes, the commit that closes it deletes its row here and adds one line to
`dev/HISTORY.md`; results, counts and narrative live in commit messages and in the ratchet's
output, not here (L129 keeps this file short and free of finished work).

## Phase 2 — v0.8.0: Pure-WasmGC Full SciML, Full Images.jl & Downstream Core
Order of work (Dale, 2026-12-03): absorb `juliac --trim` and `WasmCodegen.jl` superpowers without
mutating Base or regressing zero-JSPI browser support, zero-copy `wasm:js-string`, or formal locks.

| # | Clause | Work | Exit |
|---|---|---|---|
| 1.J | - | Julia 1.14 bump with JuliaLowering provenance (`Project.toml` `~1.14`, `_trim_infer` 1.14 arm, `Base.iskindtype`) once 1.14 is installed | subset, classes and smoke green on 1.14 |

## Phase 3: v0.9.0, all of Julia but its compiler
Each piece is ported from a named source; what has none says why (Dale, 2026-12-24). A program is
right or it is rejected with its reason and its line.

| # | Clause | Work | Exit |
|---|---|---|---|
| 3.1 | C6 | The type of a tuple of unknown length, made as the program runs (`typeof(Tuple(v))`), or nested past `MAX_TUPLE_DEPTH` (`"a" => (T, (x, y))` beside others); a type flow slot for each `Core.Box` | the language group of ordinary programs matches native |
| 3.5 | C6 | The packages most used (Dale, 2026-12-28): StaticArrays, SparseArrays, DataFrames, Distributions, StatsBase, JSON, CSV, ForwardDiff, the main ODE solvers; Reactant through its bridge. Each is a group of programs in the repository | each package's group matches native |
| 3.12 | C6 | An untyped array's elements by where it was made, and the methods of arrays followed for each, after WALA's `ContainerContextSelector`: arrays are told apart, and a DataFrames join is refused past the limit of the whole analysis, with 563 bodies of `row_group_slots!`, one for each mixture of its columns' types | the DataFrames join answers as native, and reaches only its own columns' types |
| 3.7 | C9 | Docs: short pages, live examples, one table of what is native, bridged and not possible, each row linked to its test | every claim has a test |
| 3.8 | C10 | Downstream compat, then the 0.9 release, once an independent adversarial review of the branch finds no blocker (Dale, 2026-12-28) | downstream suites green, the review's blockers closed |

## Phase 4: Julia's compiler in the page, right after v0.9.0 (Dale, 2026-12-25)

Two packages in this repository (Dale, 2026-12-30). WasmTarget is the one compiler, for Julia 1.12 to 1.14: 0.10 is the release that adds
1.14. `lib/WasmJulia`, a working name, is Julia itself in the page, for 1.14 and later, with versions of its own; nobody gets it who does
not add it. Work on the compiler goes to `main` in small pull requests tested on every version of Julia it supports, and what a program
that needs no running Julia compiles to does not grow by it (`test/probe_bytes.jl`).

| # | Clause | Work | Exit |
|---|---|---|---|
| 4.2 | C6 | `eval`: JuliaLowering compiled by WasmTarget, as JuliaSyntax is for `Meta.parse`, then a port of `julia/src/interpreter.c` over a method table that grows as the page runs; compiled Base stays a sealed world, only new methods and `invokelatest` dispatch by world. First a trial of these three alone, its size, compile time and time to the first answer measured, before the code generator changes. The specification to test it against: MilesCranmer/julia2lean, a Lean model of lowered IR, with its example programs | a page evaluates typed Julia code |
| 4.3 | C6 | The standard library: SuiteSparse linked as OpenBLAS is (recipe: pankgeorg/wasi-jll-recipes), whose LAPACK then takes the place of the hand-written ports; Serialization, Markdown | the stdlib group matches native |
| 4.4 | C6 | Struct elements held inline in arrays, after WasmCodegen.jl's `layout.jl` | the array benchmarks are faster, no corpus case worse |
| 4.1 | C6 | Julia's own inference compiled by WasmTarget, new code loaded into a running page: interpreted first, compiled once hot, after pankgeorg/julia#4 (`src/wasm-jit-tier.cpp`, `src/wasm-jit-link.cpp`); the types two modules share in one fixed group without brands | a method defined in the page runs compiled |
