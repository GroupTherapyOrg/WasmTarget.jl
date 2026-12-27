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
Order of work (Dale, 2026-12-26): 3.9 and 3.11 first, so every later piece is built under them. 3.11 needs 3.12.

| # | Clause | Work | Exit |
|---|---|---|---|
| 3.1 | C6 | The type of a tuple of unknown length, made as the program runs (`typeof(Tuple(v))`), or nested past `MAX_TUPLE_DEPTH` (`"a" => (T, (x, y))` beside others); a type flow slot for each `Core.Box` | the language group of ordinary programs matches native |
| 3.2 | C6 | `eval`: JuliaLowering compiled by WasmTarget, as JuliaSyntax is for `Meta.parse`, then a port of `julia/src/interpreter.c` | a page evaluates typed Julia code |
| 3.3 | C6 | The standard library: SuiteSparse linked as OpenBLAS is (recipe: pankgeorg/wasi-jll-recipes), whose LAPACK then takes the place of the hand-written ports; Serialization, Markdown | the stdlib group matches native |
| 3.4 | C6 | Struct elements held inline in arrays, after WasmCodegen.jl's `layout.jl` | the array benchmarks are faster, no corpus case worse |
| 3.5 | C6 | Data, SciML and symbolics packages, each run here against native Julia; Reactant through a bridge | each package's group matches native |
| 3.9 | C6 | The type flow checked by what runs: a checking mode compares each value with the types the flow gave its slot, parameter or result, and names the place that differs, after V8's `--assert-types` | every source test and corpus case passes under it |
| 3.11 | C6 | The analysis ends: each way it grows has a limit, and a refusal past one names the code that grew | the DataFrames join and an ODE solve end, compiled or refused, inside a stated time |
| 3.12 | C6 | An untyped array's elements by where it was made, and the methods of arrays followed for each, after WALA's `ContainerContextSelector`: today one slot holds what every `Vector{Any}` does, so a table's columns may be any exception, and a DataFrames join reaches 16,000 methods | the DataFrames join answers as native, and reaches only its own columns' types |
| 3.7 | C9 | Docs: short pages, live examples, one table of what is native, bridged and not possible, each row linked to its test | every claim has a test |
| 3.8 | C10 | Downstream compat, then the 0.9 release, registered when Dale says so | downstream suites green |

## Phase 4: Julia's compiler in the page, right after v0.9.0 (Dale, 2026-12-25)

| # | Clause | Work | Exit |
|---|---|---|---|
| 4.1 | C6 | Julia's own inference compiled by WasmTarget, new code loaded into a running page: interpreted first, compiled once hot, after pankgeorg/julia#4 (`src/wasm-jit-tier.cpp`, `src/wasm-jit-link.cpp`) | a method defined in the page runs compiled |
