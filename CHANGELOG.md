# Changelog

## [0.9.7](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.9.6...v0.9.7) (unreleased)

### Changed

* An array of structs or tuples that hold only numbers, such as `Vector{ComplexF64}`, `Vector{Date}` or a vector of points, keeps its numbers side by side, as in native Julia, where it kept one object for each element (#153). This holds for elements of up to 16 numbers that are all of one kind, such as `Float64` or whole numbers of 8 bytes. Loops that compute with the fields are up to 4 times faster, and an array makes one object for the garbage collector. Moving whole elements about now copies their numbers: sorting pairs takes 1.4 times as long, and reversing an array of 16-number elements 8 times.

### Fixed

* When the generator of a generated function raised an error, the refusal said nothing of it. It gives the error now.

## [0.9.6](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.9.5...v0.9.6) (2027-01-01)

### Changed

* `muladd(x, y, z)` is `x * y + z` now, each step rounded, as LLVM does it for WebAssembly. `exp`, `sin` and most of Julia's other math is several times faster, and a result can differ from native Julia's in the last digits, or by more where nearly equal numbers cancel. `Core.Intrinsics.have_fma` is `false` to match. Compile with `exact_muladd = true` for the answers of before. Proposed by Beforerr (#151).

### Fixed

* A method added with `@wasm_overlay` did not reach code compiled before it, in the session or in WasmTarget's own image, such as the `muladd`s inside `exp`. Found and first fixed by Beforerr (#150).
* `hasmethod(f, Tuple{...})` was refused. It answers from the methods known when the program is compiled, as WaterLily.jl asks.
* A function with a docstring inside another function was refused, as the kernels KernelAbstractions' `@kernel` makes are.

## [0.9.5](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.9.4...v0.9.5) (2027-01-01)

### New

* Link a C library of your own: `compile(f, types; libraries = ["libz" => "libz.a"])`. Any archive built for wasm32 will do, and it needs no list beside it: its functions and their types are read from the archive. Structs passed by pointer, functions of Julia's for the library to call, functions with C's `...`, and libraries that need an operating system, are refused by name. Arrays of C's `long` or `size_t` are not caught: they are 4 bytes there and 8 in Julia, so write `int64_t` in the C code or pass an `Int32` array declared as `Ptr{Int32}`. Nor is a library that keeps a pointer to an array and reads it in a later call, as its copy is gone by then.
* Sparse LU works with SuiteSparse given: `lu(A) \ b`, `lu!`, `det` and the factors, real and complex, by SparseArrays' own code. `dev/clib/suitesparse.sh` builds the library; WasmTarget does not ship it, as UMFPACK is under the GPL.
* NonlinearSolve picks the chunk size of its derivatives itself: `NewtonRaphson()` and `TrustRegion()` need no option. So does any code that asks ForwardDiff for a chunk size as the program runs. `solve(problem)` with no solver named is still refused.
* Primes and Combinatorics work, big integers included: testing, listing and factoring primes, factorials, Fibonacci numbers, roots and Jacobi symbols. They use libgmp's own code, 13 functions of it that were not reachable. A result too large for the page raises `OutOfMemoryError`.
* A type made of a number or a symbol only run time knows, as `Dual{T,N}` is of an array's length, works where the program's constants say what it may be.

### Fixed

* A type named with a name that nothing defines, on a path the program may not take, was refused. It raises Julia's `UndefVarError` when reached.
* `similar(array, T)` was refused where `T` is one of more than four types.

## [0.9.4](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.9.3...v0.9.4) (2026-12-31)

### Images and Fourier transforms are tested again

* Images.jl's packages, FFTL and FFTW were not tested in 0.9.0 to 0.9.3, and some of their programs were refused there. Filters, edges, resizing, colours, thresholds, labels and transforms have tests now, each compared with native Julia.
* A filter with a large kernel needs no FFTW. Load FFTL as well (`import FFTL`) and it uses a Fourier transform where ImageFiltering would.
* WasmTarget can be installed beside ImageEdgeDetection, which needs an older Interpolations.
* `label_components`, `component_boxes` and the shapes `strel_diamond` and `strel_box` were refused.
* Recursive filters, and `imfilter` of integer pixels with `NA`, took a replacement meant for other arrays.

### New

* LoopVectorization: a `@turbo` loop runs as the loop it was written as.
* LinearSolve, NonlinearSolve and OrdinaryDiffEq's Vern7 have tests. NonlinearSolve needs the chunk size of its derivatives named, `NewtonRaphson(autodiff = AutoForwardDiff(chunksize = 2))`, or `AutoFiniteDiff()`: a solver that picks the size itself is refused.

### Fixed

* A program could answer wrongly, with no error, where a variable that a closure takes was assigned a second time, or where a struct has a field of any type, and another object of the same kind held a value of another type. ImageMorphology's `erode` and `dilate` were such programs.
* The same could happen where the other object was a constant of the program.
* On Julia 1.13, `hash` of a tuple whose types are known only as the program runs gave another number than Julia's, so such a tuple was not found in a `Dict` by an equal one.
* `@fastmath` refused whole powers, such as `x^2`, and comparing or negating plain floats, such as `x < y` and `-x`.
* `sizeof(T)` where `T` is known only as the program runs was refused. It gives the size, and raises Julia's error for a type without one.

## [0.9.3](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.9.2...v0.9.3) (2026-12-31)

### New

* [Bumper](https://github.com/MasonProtter/Bumper.jl) works, with every buffer it has. A scratch array has memory of its own element type, and Bumper's own code counts it, runs out of room and gives it back. So an array returned from its block raises Bumper's error, and a full `AllocBuffer` raises too. Subtracting the addresses of two scratch arrays ends the program. Started by Zijin Zhang.
* UnsafeArrays works, which Bumper's arrays are made of.

### Fixed

* A program that has a finalizer and prints a task's result, or an error that holds one, was refused.

## [0.9.2](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.9.1...v0.9.2) (2026-12-30)

### Fixed

* `getfield(t, 2)` where `t` is a tuple or `nothing` stopped the program. It reads the field, and raises as Julia does where there is none.

### Faster

* The first compile in a session that also loads large packages is quicker: a program that groups a DataFrame compiles in 29 seconds, where it took 71. Packages loaded after WasmTarget no longer make Julia compile it again. The modules are the same.

## [0.9.1](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.9.0...v0.9.1) (2026-12-30)

Fixes from a review of 0.9.0. No program that compiled correctly needs a change.

### Wrong answers

* `maximum(abs, x)` and `maximum(abs2, x)` of an empty `x` raised an error. They are zero, as in Julia.
* `fieldtype(T, k)` of a tuple type with a field of an abstract type or a `Union` could raise an error or end the program.
* A method for a family of tuple types, such as `f(::Type{NTuple{3,T}}) where T`, could be passed over for a more general one.
* `invoke` with a `Type{T}` in its signature raised a `TypeError` for an argument that fits.
* `getfield(x, name, order)` ignored the order where its type was known only as the program runs. It is checked, and raises as in Julia.
* A `WeakRef` read with a bounds check known only as the program runs gave the wrong object.
* `Tables.schema` of a table made of columns, and `Tables.Schema(names, Tuple{...})`, raised a `MethodError`.
* A `DateTime` read with the ISO format, where the format's text is chosen as the program runs, took more digits than Julia does.
* A `WeakRef` that refers to itself could not be printed: the program ran out of stack.
* `Threads.nthreadpools()` is 2, and `Threads.threadpoolsize` of a pool that does not exist raises, as in Julia.

### Programs that stopped the compiler

* A loop that makes a type of its last result, such as `x = Val(next_state(x))`. Where the value could be of more than one type, the program is refused, with the line.
* A call whose argument is a type made of another call's result.
* `setfield!` of a value that fits no field of that name. The `TypeError` is raised as the program runs.
* `getfield` with a name that is neither a `Symbol` nor an `Int`. The `TypeError` is raised as the program runs.
* A `NamedTuple` or `Vararg` type known only as the program runs. It is refused, with the line.

### New

* `empty!` of an `IdDict`, and `Threads.atomic_fence()`.
* The documentation lists more of what the WebGPU backend cannot do.

## [0.9.0](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.8.2...v0.9.0) (2026-12-29)

Most of Julia, its standard library and its most used packages now compile. A program WasmTarget cannot compile is refused, with the reason and the line. The documentation has a table of what works, and the test that checks each row.

### Before you update

* **Hosts:** a module may now import from `julia` (output, clock, random seed), `julia_task` (tasks) and `julia_event` (waiting), besides `dart`. The JavaScript WasmTarget writes gives them all. A page that writes its own must add them. Therapy islands need Therapy 0.5.5.
* **Entry points that hold values:** a closure that captures a variable, or a callable struct with fields, cannot be an entry point, as before. The error now names what it holds. Make the value `const` or pass it as an argument.
* **Undefined names:** a program whose every call ends at a name nothing defines is refused. Before, it compiled and always failed as it ran.

### New

* **Types known only as the program runs:** calls, arrays, tuples, broadcasts and splats of mixed types compile. The compiler follows the types through the whole program, as Dart's compiler does.
* **Tasks:** `@async`, `@sync`, `Channel`, locks, `sleep` and `Timer`, by JavaScript Promise Integration. `Threads.@threads` and `Threads.@spawn` run on one thread.
* **Text:** `print`, `show`, `display`, Julia's error messages, regular expressions, Markdown, styled text, dates and logging.
* **Numbers:** random numbers with Julia's own generators, `BigInt`, `BigFloat`, and gamma, error and Bessel functions.
* **Linear algebra:** solves, factorizations, eigenvalues and matrix functions, with OpenBLAS and LAPACK compiled to wasm.
* **`Meta.parse`:** Julia's own parser, compiled by WasmTarget.
* **Packages:** StaticArrays, ForwardDiff, StatsBase, Distributions, Interpolations, JSON, CSV, DataFrames and OrdinaryDiffEq, each with programs compared with native Julia in `test/packages`. `combine` and the joins of DataFrames are refused.
* **Your own methods come first:** where a program or a package defines a method more specific than one WasmTarget replaces, the module uses the program's, as Julia does.
* **Reactant:** `compile_reactant` runs and trains Reactant models in the page, with wasm SIMD or WebGPU.
* **`write_host_files(dir)`** writes the JavaScript files a page needs beside its module.
* **Options:** `trim = :unsafe_warn` compiles past a call that cannot be resolved and ends the program if it is reached. `show_errors = true` prints an error no code catches. `assert_types = true` checks the compiler's types as the program runs.

### Not on Windows

* A program that uses `BigFloat` is refused when compiled by Julia on Windows. Compile it on macOS, Linux or WSL.

### Licences

* A program that uses `BigInt` or `BigFloat` contains GMP and MPFR, which are under the LGPL v3. `NOTICE.md` lists the code ported from other projects. `src/lib/README.md` lists every library and its licence.

## [0.8.2](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.8.1...v0.8.2) (2026-12-15)

### Bug Fixes

* **Compile-time `Core._compute_sparams` folding ([#132](https://github.com/GroupTherapyOrg/WasmTarget.jl/issues/132)):** Fold statically resolvable `Core._compute_sparams(m, args...)` and constant `Core._svec_ref(sv, i)` in NIR (`src/julia/nir.jl`) via `jl_type_intersection_with_env` when every argument has an exact runtime `Core.Typeof` (or a small finite union yielding the identical `env`), and evaluate constant `Core.isa` in `_nir_simplify_const_branches!` so inlined parametric constructors with keyword outer constructors compile cleanly and prune dead parameter checks.
* **Host-runtime constant walk guards & iterative traversal (`src/julia/classes.jl`):** Reject unresolvable host compiler, method-table, and scheduler constants (`Core.Method`, `Core.MethodInstance`, `Core.CodeInstance`, `Core.CodeInfo`, `Core.MethodTable`, `Core.MethodCache`, `Core.TypeMapEntry`, `Core.TypeMapLevel`, `Core.DebugInfo`, `Task`) before field traversal via a shared `host_runtime_constant_unmade` guard with `MethodInstance` and statement provenance. Skip `TRIM_RESET_FIELDS` (`Core.Binding.backedges`) in `_meet_constant!`, convert `_meet_constant!` to an iterative worklist to prevent stack overflow on deep constant chains, and replace `foreach` closures in `_meet_constant!` and `_meet_class!` with plain loops.

## [0.8.1](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.8.0...v0.8.1) (2026-12-07)

### Highlights

* **Zero-copy Linear Memory Staging API:** Added public `WasmTarget.linear_mem_*` primitives for zero-copy host buffer interop (`WebGPU`, `WebGL`, `WebAudio`, `Canvas`, `Image`, and scientific visualization): `linear_mem_ensure!`, `linear_mem_byte_length`, `linear_mem_store_*!` / `linear_mem_load_*` (`f32`, `f64`, `i32`, `i64`, `u16`, `u8`), `linear_mem_fill_u8!` (lowering directly to Wasm `memory.fill`), and bulk copy helpers (`linear_mem_copy_f32!`, `linear_mem_copy_i32!`, `linear_mem_copy_u8!`). Modules that do not reference linear memory emit no Memory section or `"memory"` export; `linear_mem_ensure!` bounds-checks `0 <= byte_len <= Int32(32767 * 65536)` and traps explicitly via `unreachable` if `memory.grow` fails, with a `ReentrantLock`-guarded native Julia backing buffer for bit-exact C3 parity.
* **Compiler optimizations & defensive invariants:** Added C3-exact NIR dead `@inbounds` branch folding, O(1) intrusive basic-block layout with defensive `!mf.layout_in[b]` assertions and layout synchronization in `CFGStackify`, O(log B) `PriorityQueue` using `q.less` directly, and `strip_names` support under `optimize = false`.

## [0.8.0](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.7.1...v0.8.0) (2026-12-05)

### Highlights

* **Multi-entry `Entry` + typed `Config` API:** Added `Entry(f, argtypes; name)` and `Config(; host, optimize, opt_level, host_modules, world, trim_patches, pre_image_hooks, exception_mode, ir_cache, strip_names, unsafe_traps_never_happen)` for single-ClosedWorld multi-entrypoint WasmGC modules.
* **Exception modes & world-independent IR caching:** Added `exception_mode` (`:values`, `:control`, `:none`) verified with `dev/formal/ExceptionMode.tla` and opt-in `ir_cache = true` (`clear_ir_cache!()`).
* **General cyclic heap constants & stdlib extensions:** Added Tarjan-SCC cyclic constant serialization (`src/julia/cyclic_constants.jl`) and weakdep extensions (`Printf`, `TOML`, `Statistics`, `SparseArrays`, `SciMLBase`, `DiffEqBase`, `LinearSolve`, `ImageFiltering`, `FFTL`).

### Foundations Hardening

* **Exported `Union{}` return fix (`Translator.callTarget: no return after outputs`):** Treated `Union{}` as void on exported/imported signatures (`src/functions.jl`) so exported functions that always throw match `synthesize_no_return` when called internally in multi-entry modules.
* **Sound `wasm-opt` defaults (`--traps-never-happen`):** Removed Binaryen `--traps-never-happen` by default in `:values` and `:control` exception modes (`src/compile.jl`) so live Wasm traps (`Val(:fatal)`, casts, trapping intrinsics) are never hoisted or deleted as UB; added opt-in `Config(; unsafe_traps_never_happen = false)`.
* **Structural `ir_cache` keys:** Replaced `(ci, length(code))` / `stmts_len` cache keys in `_CFG_CACHE` and `_STACKIFY_CACHE` (`src/julia/nir.jl`, `src/julia/machine.jl`) with a structural `UInt64` hash over statements, jump targets, and `ssaflags` so equal-length IR rewrites never reuse stale layouts.
* **Cross-process & cross-OS deterministic `.wasm` builds:** Replaced unordered `IdDict` iteration in `FunctionCollector.initialize` (`src/functions.jl`) with DFS-ordered `translator.classes[]` and pinned `BINARYEN_CORES=1` across all platforms (`src/julia/wasm_opt.jl`).
* **Public SemVer API, `strip_names`, & `from_js_string` soundness:** Declared Julia 1.11+ `public` symbols in `src/julia/entry.jl`, exposed `Config(; strip_names = true)`, synced `Config` docstrings (`:Os`, `:Oz`, `:O2`, `:O3`), and switched `from_js_string` (`src/julia/wasm_array.jl`) from `intoCharCodeArray` (which Binaryen `--closed-world --gufa` miscompiled to constant zeros under `optimize = true`) to `wasm:js-string.charCodeAt`, emitting valid UTF-8 `U+FFFD` (`0xEF 0xBF 0xBD`) for unpaired UTF-16 surrogates.
* **Irrational float comparisons & rounding (`Base._irrational_to_float`):** Added a `TRIM_METHOD_TABLE` overlay (`src/julia/trim/base.jl`) returning exact IEEE-754 rounded `Float64`/`Float32` constants for `Base.MathConstants` (`pi`, `ℯ`, `γ`, `catalan`, `φ`) so `x < pi` / `Float64(pi, RoundDown)` compile without pulling `BigFloat`, `MPFR`, or `Base.ScopedValues` HAMT into trimmed WasmGC.
* **CI quality gates:** Wired Aqua.jl QA + Supposition.jl smoke fuzzing into CI and updated `downstream.yml` to Node 26.

## [0.7.1](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.7.0...v0.7.1) (2026-12-02)

### Highlights

* **Julia 1.13 `Base.print_to_string` / `Base.print` / `Base.string_with_env` TrimVerifier fix:** Added length-bound `Vararg{Any, N}` consistent overlays in `src/patch/io.jl` so heterogeneous multi-argument `string(...)`, `print(io, ...)`, `println(io, ...)`, `Base.string_with_env`, `prevind`, `nextind`, and `parse(Int, SubString(...))` specialize statically for arbitrary arities `N` instead of widening to `Vararg{Any}` under Julia 1.13's lowered `max_args` limits.
* **Julia 1.13 `Base.unsafe_takestring!(::IOBuffer)` overlay:** Routed Julia 1.13's `takestring!(::IOBuffer)` / `unsafe_takestring!(::IOBuffer)` (`jl_genericmemory_to_string`) through `wasm_memory_string`, unblocking `sprint`, `repr`, `parse`, and multi-arg `string` on Julia 1.13 with native Julia parity on both Julia 1.12 and 1.13.

## [0.7.0](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.6.0...v0.7.0) (2026-12-02)

### Highlights

* **Stdlib & SciML Unlocks (38/56 Ecosystem Audit PASS, +90%):**
  * **Pure-Julia `LinearAlgebra` (10/10 PASS, zero BLAS/LAPACK C dependencies):** `dot`, `norm`, `A * B`, `lu`, `qr`, `cholesky`, `det`, `eigvals`, `svd`, and idiomatic matrix literals `[a b; c d]` (`Base.hvcat_fill!`) compile to pure WasmGC with native Julia parity.
  * **`Random` (4/4 PASS):** Bulk vector `rand(Xoshiro(seed), Float64, n)` via pure-Julia `XoshiroSimd` overlay alongside scalar `rand`, `randn`, and `shuffle!`.
  * **`Statistics` & `StatsBase` (6/6 `StatsBase` PASS):** `mean`, `std`, `var`, `cor`, `sample`, `fit(Histogram, ...)`, `mean_and_std`, `zscore`, `autocor`, and `countmap` via specialized `Base.mapreduce_empty_iter` and dead-path error-formatting overlays.
  * **`ForwardDiff` & `NonlinearSolve`:** Heap `Vector` gradients with `ForwardDiff.GradientConfig(..., Chunk{N}())` verified bit-exact; `NonlinearSolve.SimpleNewtonRaphson()` (~2.1 KB) and `NewtonRaphson()` compile cleanly.
  * **Logging & `Bool` -> `AbstractFloat` intrinsics:** `Base.CoreLogging` dead-code folding (`@warn`/`@info`/`@debug`) and bit-exact `uitofp`/`sitofp` on `Bool`.
* **Compiler Performance & Binary Size:**
  * **Passive WasmGC data segments (`array.new_data`)** for constant numeric arrays: cuts 32k `Float64` LUT raw `.wasm` size by **54.4% (`2.19×` smaller)** and speeds up cold compile + instantiate + first-call by **5.59×**.
  * **Reusable `_codeUnitsCache` scratch buffer + fast ASCII path** in `to_js_string`: **1.76×–1.84× faster** with zero per-call `WasmArray{WasmI16}` allocations.
  * **`opt_level` keyword (`:Os` | `:O3` | `:O2` | `:Oz`)** in `WasmTarget.compile` (default `:Os`).
* **Platform, Julia 1.13 & Ecosystem Interop:**
  * Exported public **`WasmTarget.@wasm_overlay`** macro for dual native-CPU + WasmGC host bindings.
  * **Windows precompile fix:** normalized path separators (`\` -> `/`) across all load-time verification helpers.
  * **Julia 1.13 fix:** unwrapped 1-element foreigncall name tuples (`:jl_genericmemory_owner` / `Base.sizehint!`).
  * **Zero-warning precompilation** on Julia 1.12 & 1.13.
* **Fresh Documentation Site:** Rebuilt with `Therapy.jl` + `WasmMakie.jl`, plain-English guides, live WasmGC canvas demos, and an honest ecosystem `/support/` matrix.

## [0.6.0](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.5.3...v0.6.0) (2026-12-02)

### Highlights

* **Clean-room WasmGC compiler rebuilt by construction** following dart2wasm architecture over Julia typed IR (closed-world inference + `TrimVerifier` subset verification + typed instruction builder + `Binaryen_jll` `wasm-opt`).
* **Caller-declared `host_modules` & UTF-8 JS string interop:** `WasmTarget.compile(f, argtypes; host_modules=..., optimize=true)` supports typed `@noinline ccall((:op, "mod"), ...)` host imports and public `WasmTarget.to_js_string` / `WasmTarget.from_js_string` over standard `wasm:js-string` builtins (`WasmExternRef`).
* **Full Julia 1.12 & 1.13 support** with differential verification (Supposition.jl fuzzing, Aqua.jl QA, TLA+ formal models, and 12/12 Charter clauses closed).
* **Single-package distribution:** Folded internal `WasmInterpreter` into `src/julia/wasm_interpreter.jl` (only `Binaryen_jll` in `[deps]`).

## [0.5.3](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.5.2...v0.5.3) (2026-07-14)


### Bug Fixes

* discard framework root results without trapping ([#118](https://github.com/GroupTherapyOrg/WasmTarget.jl/issues/118)) ([cadb908](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/cadb908093efee3b08a065f50930d3337916391d))

## [0.5.2](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.5.1...v0.5.2) (2026-07-13)


### Bug Fixes

* preserve explicit IO calls in closed worlds ([#114](https://github.com/GroupTherapyOrg/WasmTarget.jl/issues/114)) ([f6b38cb](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/f6b38cb9a2534d41e518d854dbf86b0c5984000e))

## [0.5.1](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.5.0...v0.5.1) (2026-07-13)


### Features

* **builder:** complete the emit API — select/ref.test/ref.i31/i31.get/array.copy/array.fill ([45fcd8c](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/45fcd8ceb3220560ef0f853c22f11b63d3b22f26))
* **builder:** InstrBuilder — dart2wasm-style typed instruction emitter (Phase 0 foundation) ([c1f59f6](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/c1f59f62dc72f0d5f52b3356396c2b852a119052))
* **builder:** rich source-located diagnostics — the precision bug-finder ([ea4404a](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/ea4404a381bd6b32f66cb9b4ad64bae18e34174b))
* caller-facing diagnostics ledger — compile(...; diagnostics_sink=...) + WasmCompileError.all ([399ad9c](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/399ad9cfc63961f5df55a54e9a023b9ca547f35e))
* caller-facing diagnostics ledger (diagnostics_sink + WasmCompileError.all) ([0b40aaa](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/0b40aaa92e3862c9c44d32d3c92525a88f76d1b0))
* **codegen:** extensible is_struct_type carve-out registry — unblocks vector ODESolution ([c3a4457](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/c3a4457ea3cb35467618c7530db03959b682d91a))
* initialize framework state through typed roots ([319d50a](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/319d50aad1a981b648ba0646d7e0f560981bb173))
* interactive in-browser examples + memo dep auto-discovery + faster CI ([#64](https://github.com/GroupTherapyOrg/WasmTarget.jl/issues/64)) ([bfc9c8e](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/bfc9c8e8c7b9fff149fa028709165a18ac75abae))
* link typed framework adapters to canonical roots ([0b1018d](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/0b1018da9c664a726397f7b3c97a271c2e24ff1f))
* **parity:** the 2026-07-04 certification census — 15 dims scored, ~55% structural parity (was ~25-30%) ([dd98983](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/dd98983e01ced4be3e83057f71823179ea245b56))
* **sciml:** ForwardDiff integration - first SciML library, 100% in-scope ([#62](https://github.com/GroupTherapyOrg/WasmTarget.jl/issues/62)) ([800e7e6](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/800e7e63cb07a0340fddad89363d726999782b57))
* **sciml:** parameterized ODEs — overlay 4-arg ODEProblem(f,u0,tspan,p) ([961e714](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/961e714ae0af37277cf49dfd37a799fc85e51b9d))
* **sciml:** WasmTargetSimpleDiffEqExt — ODEProblem/solve overlays + carve-out registration ([963b5f0](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/963b5f0e49736369364fde02fc737de362593148))
* **staticarrays:** WasmTargetStaticArraysExt — SVector via carve-out + construct_type overlay ([1c88540](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/1c8854057ca14541f90b198cf89c58aceff5c968))


### Bug Fixes

* **1.13-rc1 + windows:** actual-type egal guards · array-rep union join · path-safe ratchet ([10977c2](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/10977c2c1461a2597347bd78dac0f58d33374bb7))
* **1.13-rc1:** element-wise builder transfer — works around a Julia 1.13.0-rc1 append! UNDEF-tail bug ([cf0898c](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/cf0898c85c4da037f6ebdf5f13f976b8f75c7837))
* **1.13:** route every io/print + N-way string-concat consumer through the M9 funnel ([39a4537](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/39a45372fb2e1b0269852cec110e3a9fb67ed040))
* align closed-world roots with runtime classes ([100b29f](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/100b29fc43931cb55e52487aabb2935f762a11bb))
* **builder:** declare string intrinsic scratch locals ([8a21b85](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/8a21b85f5ccf8305cc66949ae82a240ae29ea1fd))
* **builder:** pass unterminated global initializer expressions ([668a339](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/668a339d9269a72ccec3572df6eeb72b4156c0fb))
* **ci:** docs build — update the cached General registry ([119f77d](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/119f77d85a29596550a4f6f0230d73ffc4bc1784))
* **ci:** docs build — update the cached General registry, not just add it ([7983c26](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/7983c26e33ae2981223c6e88c86a229ab7019b53))
* **codegen:** project MemoryRef memory without offset ([b0915fc](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/b0915fc4a3a3d92d84e96e8a8337b2e1eec4d9a4))
* **codegen:** scoped type-level concrete-eval fold — close the cor cluster ([63f197d](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/63f197daf525f7de7a335a5b96010f14a19a038c))
* **dev:** gate watchdog threshold 12→25 min — cold precompile false-positive ([87cc686](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/87cc6864cb08651e7fcfb3efa00389295f64e853))
* **dev:** the gate runs in an ISOLATED WORKTREE — dev continues on the main tree (the pipeline mechanics) ([5721b8c](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/5721b8c2ba89d67a0acee8a7684b241c1fadcfcc))
* discover constant-folded runtime selector classes ([d5b28cd](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/d5b28cd5204a89eb7a0b72f8132394f525b4b832))
* **docs:** use registered Therapy 0.2.0 + WasmMakie as normal deps ([0adcb57](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/0adcb577c78756665e7fb05f729959e43907ce2b))
* emit local-less SSA aliases from their producer ([16facdc](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/16facdccae3cfc3d13232b24b4e55e9245a8fdb4))
* **flow:** root-fix multivar if/else phi-merge miscompile — route multi-phi to stackifier ([70deff2](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/70deff25a4144ff34e070c415554132756de7755))
* **march11:** the slot_types FIELD actually lands (the edit had searched without saving) ([cba4ae4](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/cba4ae49eed1afcab0ba884031fd22e7757edcda))
* **march12:** the sizeof site's stale trailing convert removed — the wrap already lands the array ([5a16ac1](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/5a16ac14b576207b7f52d0d4a22256b2f4b066df))
* **march13:** the forwarder chase handles the ::T-annotation phi join (M8.3 gate catch) + tuple dedup at table build ([96e8010](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/96e8010f76af24384a3a3b35921009626038ac80))
* **march16:** the vestigial discovery-conversion edits reverted (trimcollect owns type-keying); the unwrap arm gated on ACTUAL wrapping (vtable globals present) ([6e7fdd6](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/6e7fdd6bf713cf1215ee172d2bd0d6e121a5178e))
* **march4:** emit_int128_sle!/ule! builder forms — the sweep's latent UndefVar (fuzz-caught) ([d78a1b2](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/d78a1b2b3fe5be2905c58e6cf748fe66cc67f1f9))
* **march5, F2:** exclude Memory/MemoryRef from the closed-world collector — the _la_sub regression ([3862ba9](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/3862ba9ae07379813734768b284ee04ccc61f8ec))
* **march5, F2:** the closed world COLLECTS, never registers — and the isa bug's SECOND root falls ([9af563c](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/9af563c5e9818da3470fab82c7a417af588d182f))
* **march7:** interned Char fields use Julia's LEFT-PACKED bits, not the codepoint (gate-caught) ([98126bd](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/98126bdd6d8adfa5aa1dadeea1629aea46295267))
* **march7:** the ensureConstant funnel gains a LAYOUT GUARD — emit only when the registered struct layout matches ([c10f1d7](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/c10f1d702e06dd8655b75d715dde9e0dd1d6b1e2))
* **march8:** the Nothing decide-before-emit keeps the SEMANTIC SPLIT — null for concrete refs, the BoxedNothing singleton for generic refs ([b4f2bbf](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/b4f2bbf1fccd68cbaaec679f3465b2783000d034))
* normalize crossing terminal control-flow tails ([eaa7531](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/eaa7531b45b9ba6c8c3b6f095266aa1d2a48a68e))
* preserve exact type-object representation contracts ([394e034](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/394e03467a8c17bff2b407af16d29e82fd6a5328))
* preserve stack inputs across call fragments ([e95a928](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/e95a928298001aa0edd3d64d7557bfd37425284c))
* **ratchet:** R15 scoped to values.jl (the lazy creator's segment site is dart-shaped); two marker citations de-jargoned (R11 monotone holds) ([712c7dd](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/712c7ddd2307dfee25b5e978f640f4e720bfbeb4))
* reconstruct concrete vararg source tuples ([1ffc4f6](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/1ffc4f693074c5f30cb279991e82f9a56c4ac1d3))
* retain captured arithmetic operand ownership ([f14c8bf](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/f14c8bfee8a2abb2d2e5926d4d1483cbf743ae1f))
* retain exact captured-value dependencies ([4ec1a8a](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/4ec1a8a1a907ad342d969e4e2f85dd16706187c8))
* serialize Binaryen workers on Windows ([f7ca3d0](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/f7ca3d06c37bb1093badbdc2954b28d0a5598a90))
* skip js() interop intrinsic in closure dep auto-discovery (0.3.19 regression) ([#66](https://github.com/GroupTherapyOrg/WasmTarget.jl/issues/66)) ([6510a24](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/6510a24917241798f186f3003c9b17b840a38732))
* skip js() interop intrinsic in closure dep auto-discovery (0.3.19 regression). DarkModeToggle stays signal-backed. ([f4198d3](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/f4198d38754839a2132c61f461dd172eba2c5fe3))
* specialize explicit overlay invokes from concrete SSA types ([5daa1cb](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/5daa1cb02e7fa2b7b89a2147926d7cc3375ac05b))
* specialize singleton type-object invoke arguments ([65fff02](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/65fff02dda234082635aad6f873fb5ef2ddc2a85))
* **stackifier:** a loop closes at its LAST back-edge source — multi-continue loops miscompiled ([0018e90](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/0018e90c3934bdd0480c9d2b6645cd6a5ee17436))
* **step5:** the DAG resolver is nothing-safe for bare registries (the autodiscovery probe path) ([f9502b4](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/f9502b4fffcc5276482658383e83d85e3b57c0c9))
* **try:** route throw-arm-past-the-leave shapes to THE stackified try driver (silent wrong value) ([1debe19](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/1debe19a4a268a253249a2fc5da10c8d67f5edb7))
* unify framework roots and closed-world reachability ([fde49f8](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/fde49f82d1e317dde86f43a4b55642009ee577b0))


### Reverts

* **march13:** the tracked-type sink was too blunt — the stack top isn't always the stored value (25 smoke errors) ([3872af5](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/3872af5738058071ed18591a4d12385039eb563d))

## [0.5.0](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.4.12...v0.5.0) (2026-07-11)

### Features

* align the strict typed builder and code-generation architecture with the current dart2wasm oracle
* replace public numeric-depth branching with identity-bearing symbolic control labels
* collapse production compilation, structured flow, conversion, boxing, dispatch, and constant construction onto single machine-locked routes
* integrate Binaryen_jll as the package-owned optimization backend

### Correctness

* require exact Julia classes for numeric boxes and constant fields
* reject unsupported values and undefined captures instead of substituting null, zero, placeholder exceptions, or fabricated results
* preserve exact exception payloads, bottom control flow, closed-world discovery, recursive layouts, and selector signatures
* certify all parity invariants with fresh source audit, ten test shards, differential fuzzing, and downstream package matrices

## [0.4.12](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.4.11...v0.4.12) (2026-07-07)


### Bug Fixes

* **march16:** the vestigial discovery-conversion edits reverted (trimcollect owns type-keying); the unwrap arm gated on ACTUAL wrapping (vtable globals present) ([6e7fdd6](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/6e7fdd6bf713cf1215ee172d2bd0d6e121a5178e))

## [0.4.11](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.4.10...v0.4.11) (2026-07-06)


### Bug Fixes

* **march13:** the forwarder chase handles the ::T-annotation phi join (M8.3 gate catch) + tuple dedup at table build ([96e8010](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/96e8010f76af24384a3a3b35921009626038ac80))


### Reverts

* **march13:** the tracked-type sink was too blunt — the stack top isn't always the stored value (25 smoke errors) ([3872af5](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/3872af5738058071ed18591a4d12385039eb563d))

## [0.4.10](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.4.9...v0.4.10) (2026-07-06)


### Bug Fixes

* **march12:** the sizeof site's stale trailing convert removed — the wrap already lands the array ([5a16ac1](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/5a16ac14b576207b7f52d0d4a22256b2f4b066df))

## [0.4.9](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.4.8...v0.4.9) (2026-07-06)


### Bug Fixes

* **march11:** the slot_types FIELD actually lands (the edit had searched without saving) ([cba4ae4](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/cba4ae49eed1afcab0ba884031fd22e7757edcda))

## [0.4.8](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.4.7...v0.4.8) (2026-07-06)


### Bug Fixes

* **march7:** interned Char fields use Julia's LEFT-PACKED bits, not the codepoint (gate-caught) ([98126bd](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/98126bdd6d8adfa5aa1dadeea1629aea46295267))
* **march8:** the Nothing decide-before-emit keeps the SEMANTIC SPLIT — null for concrete refs, the BoxedNothing singleton for generic refs ([b4f2bbf](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/b4f2bbf1fccd68cbaaec679f3465b2783000d034))

## [0.4.7](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.4.6...v0.4.7) (2026-07-06)


### Bug Fixes

* **ratchet:** R15 scoped to values.jl (the lazy creator's segment site is dart-shaped); two marker citations de-jargoned (R11 monotone holds) ([712c7dd](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/712c7ddd2307dfee25b5e978f640f4e720bfbeb4))

## [0.4.6](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.4.5...v0.4.6) (2026-07-06)


### Bug Fixes

* **dev:** gate watchdog threshold 12→25 min — cold precompile false-positive ([87cc686](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/87cc6864cb08651e7fcfb3efa00389295f64e853))
* **dev:** the gate runs in an ISOLATED WORKTREE — dev continues on the main tree (the pipeline mechanics) ([5721b8c](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/5721b8c2ba89d67a0acee8a7684b241c1fadcfcc))

## [0.4.5](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.4.4...v0.4.5) (2026-07-05)


### Bug Fixes

* **march5, F2:** exclude Memory/MemoryRef from the closed-world collector — the _la_sub regression ([3862ba9](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/3862ba9ae07379813734768b284ee04ccc61f8ec))
* **march5, F2:** the closed world COLLECTS, never registers — and the isa bug's SECOND root falls ([9af563c](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/9af563c5e9818da3470fab82c7a417af588d182f))

## [0.4.4](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.4.3...v0.4.4) (2026-07-05)


### Features

* **parity:** the 2026-07-04 certification census — 15 dims scored, ~55% structural parity (was ~25-30%) ([dd98983](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/dd98983e01ced4be3e83057f71823179ea245b56))


### Bug Fixes

* **1.13-rc1:** element-wise builder transfer — works around a Julia 1.13.0-rc1 append! UNDEF-tail bug ([cf0898c](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/cf0898c85c4da037f6ebdf5f13f976b8f75c7837))
* **march4:** emit_int128_sle!/ule! builder forms — the sweep's latent UndefVar (fuzz-caught) ([d78a1b2](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/d78a1b2b3fe5be2905c58e6cf748fe66cc67f1f9))
* **stackifier:** a loop closes at its LAST back-edge source — multi-continue loops miscompiled ([0018e90](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/0018e90c3934bdd0480c9d2b6645cd6a5ee17436))
* **try:** route throw-arm-past-the-leave shapes to THE stackified try driver (silent wrong value) ([1debe19](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/1debe19a4a268a253249a2fc5da10c8d67f5edb7))

## [0.4.3](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.4.2...v0.4.3) (2026-07-03)


### Bug Fixes

* **1.13:** route every io/print + N-way string-concat consumer through the M9 funnel ([39a4537](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/39a45372fb2e1b0269852cec110e3a9fb67ed040))

## [0.4.2](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.4.1...v0.4.2) (2026-07-02)


### Features

* caller-facing diagnostics ledger — compile(...; diagnostics_sink=...) + WasmCompileError.all ([399ad9c](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/399ad9cfc63961f5df55a54e9a023b9ca547f35e))
* caller-facing diagnostics ledger (diagnostics_sink + WasmCompileError.all) ([0b40aaa](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/0b40aaa92e3862c9c44d32d3c92525a88f76d1b0))


### Bug Fixes

* **ci:** docs build — update the cached General registry ([119f77d](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/119f77d85a29596550a4f6f0230d73ffc4bc1784))
* **ci:** docs build — update the cached General registry, not just add it ([7983c26](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/7983c26e33ae2981223c6e88c86a229ab7019b53))

## [0.4.1](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.4.0...v0.4.1) (2026-07-02)


### Bug Fixes

* **1.13-rc1 + windows:** actual-type egal guards · array-rep union join · path-safe ratchet ([10977c2](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/10977c2c1461a2597347bd78dac0f58d33374bb7))

## [0.3.20](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.3.19...v0.3.20) (2026-06-26)


### Bug Fixes

* skip js() interop intrinsic in closure dep auto-discovery (0.3.19 regression) ([#66](https://github.com/GroupTherapyOrg/WasmTarget.jl/issues/66)) ([6510a24](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/6510a24917241798f186f3003c9b17b840a38732))

## [0.3.19](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.3.18...v0.3.19) (2026-06-26)


### Features

* interactive in-browser examples + memo dep auto-discovery + faster CI ([#64](https://github.com/GroupTherapyOrg/WasmTarget.jl/issues/64)) ([bfc9c8e](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/bfc9c8e8c7b9fff149fa028709165a18ac75abae))

## [0.3.18](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.3.17...v0.3.18) (2026-06-26)


### Features

* **sciml:** ForwardDiff integration - first SciML library, 100% in-scope ([#62](https://github.com/GroupTherapyOrg/WasmTarget.jl/issues/62)) ([800e7e6](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/800e7e63cb07a0340fddad89363d726999782b57))

## [0.3.17](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.3.16...v0.3.17) (2026-06-26)


### Miscellaneous Chores

* re-cut release 0.3.17 (SparseArrays) ([#60](https://github.com/GroupTherapyOrg/WasmTarget.jl/issues/60)) ([68bcf25](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/68bcf25847450740458b83fef36347bfb7e65d12))

## [0.3.16](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.3.15...v0.3.16) (2026-06-25)


### Features

* **stdlib:** LinearAlgebra integration + ≥95% coverage for LinearAlgebra/Statistics/Dates/Random ([#57](https://github.com/GroupTherapyOrg/WasmTarget.jl/issues/57)) ([aa3258d](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/aa3258d78a9739c34c40e8294acd5386b65fcbab))

## [0.3.15](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.3.14...v0.3.15) (2026-06-22)


### Miscellaneous Chores

* release WasmTarget 0.3.15 ([da0f8d1](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/da0f8d155f99f35eac055b5f987144f764bd0b51))

## [0.3.14](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.3.13...v0.3.14) (2026-06-22)


### Miscellaneous Chores

* record sweep gaps + release 0.3.14 ([cf2d431](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/cf2d431f3e5520fc4287f81592e0bb0e61144265))

## [0.3.13](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.3.12...v0.3.13) (2026-06-22)


### Features

* **codegen:** string(::Vector{Float64}) array-show overlay ([#40](https://github.com/GroupTherapyOrg/WasmTarget.jl/issues/40)) ([95c6a4d](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/95c6a4ddc40bfbef2506fb60f007256fefc4d700))


### Bug Fixes

* **codegen:** reset module-level io/type caches at start of each fresh compile ([#41](https://github.com/GroupTherapyOrg/WasmTarget.jl/issues/41)) ([f677465](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/f6774659fb35151f93b7da5300b64bab8887f8f1))

## [0.3.12](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.3.11...v0.3.12) (2026-06-20)


### Features

* **codegen:** [v...] splat-collect + array-show overlays (PI 30→33) ([c489c22](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/c489c2202760b8d97287e47f1577778a1665bc6b))
* **codegen:** [v...] splat-collect for Vector + string(::Vector{String}) ([677b1ae](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/677b1ae2cda9679ae6284a7eac07156df6e098ba))
* **codegen:** collect + range-slice for ref-element (String) vectors ([b5fe8e3](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/b5fe8e3de1efcb5d7cfd2dd4897d8e1efe9135c5))
* **codegen:** string(::Vector{Int64}) + string(::Nothing) overlays ([4a09462](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/4a09462fd57f92de48d21313b740920210d9cb81))


### Bug Fixes

* **codegen:** repeat(::Char, n) corrupts multibyte chars (soundness) ([2fc8292](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/2fc82927bff6d1c2a78f50e8fa92c33fdff5f758))

## [0.3.11](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.3.10...v0.3.11) (2026-06-20)


### Features

* **codegen:** string(::Complex) overlay + PlutoIslands island-fixtures testbed ([ed84425](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/ed844259c475fcc144b8b7188a9f7aa781028c48))
* **codegen:** string(::Complex) via byte-assembly overlay (closes cfd419793b0d) ([a9736ef](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/a9736ef56503c3b8be6b6592aacc450d44972e01))

## [0.3.10](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.3.9...v0.3.10) (2026-06-18)


### Features

* soundness loop — guardrails, dynamic dispatch on by default, ledger/verify hygiene, PlutoIslands integration ([9e12dc1](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/9e12dc11a2c5bd11857c1d7ddc3bb6298e2bb35a))

## [0.3.9](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.3.8...v0.3.9) (2026-06-16)


### Bug Fixes

* don't corrupt select_t / if ref-type operands in the wrap fixer ([9a5bf8b](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/9a5bf8b2746d7fa8a4bf6f53326ee9c67a77f8bf))
* don't corrupt select_t / if ref-type operands in the wrap fixer ([5ea46b2](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/5ea46b2f8d36c3f57221f666c890eee3e4a9f7de))

## [0.3.8](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.3.7...v0.3.8) (2026-06-13)


### Features

* make trim collection the default discovery ([be7ecd4](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/be7ecd41986f7db0fba67e2f714621af6bb50346))

## [0.3.7](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.3.6...v0.3.7) (2026-06-12)


### Features

* closed-world collection via upstream trim machinery (JuliaLang/julia[#62087](https://github.com/GroupTherapyOrg/WasmTarget.jl/issues/62087) alignment) ([4df8660](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/4df866047a2a2fc2709c6c73221017bb0fa3d686))
* discovery=:trim pipeline — compile_multi via closed-world collection ([b930bdd](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/b930bdda53ffb5c3c4097be006a5fe60cd648304))
* trim pipeline — per-collection cache partitions, entry-scoped strictness, width-matched stub defaults ([1581951](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/158195168cd185d9a3f650b996452bff3c30d390))


### Bug Fixes

* void wrapper blocks for Nothing-return try/catch + trim harness support ([51d3476](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/51d3476139db493c004f5c044d1b25420d538184))

## [0.3.6](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.3.5...v0.3.6) (2026-06-12)


### Features

* Random groundwork batch 2 — generic-arith anyref unbox, byte-reinterpret overlays, svec/type-intersection folds ([19935b5](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/19935b54ff879a46a521547617d4975db7be1094))
* Random groundwork batch 3 — hash_seed overlay, dynamic eq unbox, cross-width pointerset, dead-flag fix ([0efd531](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/0efd531b86f8a5f8139c124ebcca44e10568bd55))
* Random groundwork batch 4 — cross-width reads, Memory walk terminals, backing-array consolidation ([83ee1f1](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/83ee1f1f987ccc22a54968548d847b3ff3c54365))
* Random stdlib integration — seeded Xoshiro bit-exact on 1.12 (wide-from-narrow reads, offset-faithful pointers) ([e5faa29](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/e5faa2950f7bce9aea78205e710fecfcd483ca2b))


### Bug Fixes

* extend packed array.get_u/get_s results stored to i64 locals (Random seed! path) ([e42d7c8](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/e42d7c8fae9686175cf422b32fd012e6ae7ee931))
* ground-truth local types for boxed-union adapters (Random groundwork) ([9b732ae](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/9b732ae563aaae4db80452cd8582dbedeada4593))

## [0.3.5](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.3.4...v0.3.5) (2026-06-12)


### Features

* Dates stdlib integration — value layer + WasmTargetDatesExt rendering overlays ([eef47a7](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/eef47a72543f854bcdad5ed421ca3c89784a4457))

## [0.3.4](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.3.3...v0.3.4) (2026-06-12)


### Features

* fuzz-catalogue Statistics slice + first harvest (7 ledgered Int64-median gaps) ([15b164a](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/15b164a949f28f67a5210def7bd52a6728f3a00a))
* Statistics stdlib pilot — typed pointer machinery, copy handlers, layout folds (7/7 on 1.12, 5/7 on 1.13) ([1e7a7a1](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/1e7a7a1579c8c794d17cad966bbf52dde67bf60a))
* WasmTargetStatisticsExt weakdep extension — Statistics 7/7 on both versions ([e3cbab6](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/e3cbab6ab25efc069c1f9f02b9bbf30acc1881ba))


### Bug Fixes

* catch-arm split with GotoNode skip + merging arms (gap 10cc64efe535) ([9bf8241](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/9bf82417bdef368ef81e60528c74c78bfdc885d0))

## [0.3.3](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.3.2...v0.3.3) (2026-06-12)


### Bug Fixes

* closure-path compilation of WasmMakie islands — eight codegen fixes (WASMMAKIE-E-003) ([c98db5f](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/c98db5f99d67f6786ff7ad514e8cf2fc91c2ae71))
* closure-path compilation of WasmMakie islands (WASMMAKIE-E-003) ([73c2d01](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/73c2d0182dfeaa3ec6e3f89d19b7e346a1cad64e))

## [0.3.2](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.3.1...v0.3.2) (2026-06-12)


### Features

* getglobal handler + memmove array.copy (Ryu string(Float64) partial) ([0b44304](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/0b44304a75b4861fdb955d8281b66c04a9bab610))
* pointerref/pointerset over Vector{UInt8} storage pointers ([4026792](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/4026792dabbdde52fb2dea90fa608a322e7edd38))
* String comprehensions via collect-family whitelist ([342df71](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/342df7197f9769782925e5bc46df428f38eb8442))
* string concatenation overlays (_string varargs + String(::SubString)) ([3b577e0](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/3b577e0ccbe29f000be1ed8eff846210e749a202))
* string(::Float64) fully working — DataType layout-metadata folding ([e818f2b](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/e818f2bb9bcb71c06f7f1944c04095993bba0564))
* String*SubString / string-with-Char concat via concrete overlays ([0b24b23](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/0b24b23986fbe40db294daaaaa03c4d68d24bdc6))


### Bug Fixes

* branch-split dispatch picks the outermost spanning branch ([75e0560](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/75e0560024de928697253e5c3fcf1ef465983326))
* dead-return peephole misparsed LEB immediate as END opcode (gap 4c8236022172) ([3fd53cf](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/3fd53cf555cb515554f6b99aca8e230b48371ebd))
* if/else split inside outer try body (nested generator $else wrap) ([4757cfa](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/4757cfab70d3b0e2a3e24aedbffc6bd4c584bf06))
* Matrix types no longer registered with the Vector layout ([0556e48](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/0556e482dda889cdc514f6513e2bc63ec1f84247))
* merge-phi catch-try chains routed to new generator (gap ff6dc9760825) ([1fa9ad8](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/1fa9ad8959e5fe20267b34308dc9c1fa27f99231))
* narrow-int canonicalization in zext_int and signed shift results (gap da22976c7cd6) ([2a6915b](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/2a6915b2884317937117660f1a4da1636e83edc1))
* nested-try merge phis — skip branch lands at the merge ([1db16e7](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/1db16e730a26d0a8317bfd77a317a65ab10b5c42))
* recursive merge-phi catch-try chains (gap 73a575f2d651) ([bbff623](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/bbff6230fa62e7098848bdc0b199d25a42a88db0))
* reset stub flag before compiling the exit-branch condition ([533dffa](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/533dffab31efa4c69fe0645d02391f6ff1bb7cc5))
* shrinking resize! via _deleteend! overlay ([7be8ed9](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/7be8ed96b30f42906044100d5a219830c92ec805))
* sinh/cosh large-x precision — half-exponent squaring above H_LARGE_X ([0eb612c](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/0eb612c270223608c666edfdb668f99134065e70))
* struct_get type-check scan misread local.get 379 as struct.get ([f255a91](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/f255a9168bd1d4af190e0224a48e0eeabc818ab0))

## [0.3.1](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.3.0...v0.3.1) (2026-06-11)


### Features

* catch-arm branch-split generator (if/else with inner try inside catch) ([13e88b0](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/13e88b0cd9cbb903bd59f449be58ea2d3835c2c9))
* Float64 ranges, round(digits=), range broadcasts (WASMMAKIE W-002) ([78b1586](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/78b158663f3b7b420e31b44c14a0a27359e26450))
* Julia 1.13 support alongside 1.12 — CI matrix + docs ([dc36264](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/dc3626471ce443ac644a5655c08b37061aa93df9))
* Ryu writefixed/writeexp scalar overlays (WASMMAKIE W-004) ([5aeb98d](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/5aeb98d9b9727a17c3bdcc84c7844ef370053de4))


### Bug Fixes

* byte-vector in() memchr overlay + version-aware mod(x, Inf) semantics ([9b3ea5b](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/9b3ea5bcf59ff02de7d903c8fff4d5becff11525))
* catch-arm control flow + trunc_int width normalisation ([8a34688](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/8a34688ee5c7cb968e8c0dae451c19a7168bc244))
* forward-parse instruction boundaries in trailing type-safety checks ([0d5c88c](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/0d5c88cce2fd83137f082d285c3a432dff3b0948))
* Julia 1.13 String hashing, sinc/cosc evaluator, version-tolerant kwarg-body whitelist ([adbe30d](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/adbe30dee0263cfd88ef74065c4b44404104a7a3))
* nested-try generator fully stackified + normal-path skip block ([365a14e](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/365a14e9acb0f3c0fc6224d6fe0d54d3e3320bfc))
* sitofp narrow sign-extension + catchable Union{}-rettype invokes ([4166d8e](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/4166d8e0338c328843a0695f85e9584d7e75f7e7))
* stackify nested-try pre-outer and between-enter segments ([ff6eccc](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/ff6eccc7277b14101ee66cf24fe3d5024e924ce5))

## [0.3.0](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.2.1...v0.3.0) (2026-06-11)


### ⚠ BREAKING CHANGES

* ledger at 0 open. Full Pkg.test green.
* 4 closed, 0 still open. Full Pkg.test green.
* 7 closed, 0 still open. Full Pkg.test green.
* 2 closed, 0 still open. Full Pkg.test green.
* 4 closed across the batch, 0 still open. Full Pkg.test green.

### verify_gaps

* 2 closed, 0 still open. Full Pkg.test green. ([12976a2](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/12976a24aa9cb3da464a3a9e5d124de4293850c9))
* 4 closed across the batch, 0 still open. Full Pkg.test green. ([3c1caf4](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/3c1caf4f0e75cb349c4d189acc1aab7b029e98bf))
* 4 closed, 0 still open. Full Pkg.test green. ([7a1d4d1](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/7a1d4d149d54f24d061657d4b4a95f2e248abb68))
* 7 closed, 0 still open. Full Pkg.test green. ([2737229](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/2737229d73d4651f545b6852852fda75482601c4))
* ledger at 0 open. Full Pkg.test green. ([4cf486b](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/4cf486b2794ebf4b7818fda61da69aa4720863d6))


### Bug Fixes

* branches leaving a compiled block subset now route to an exit block ([12976a2](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/12976a24aa9cb3da464a3a9e5d124de4293850c9))
* byte-level wrap-stripping pass no longer desyncs on GC instructions; ([2737229](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/2737229d73d4651f545b6852852fda75482601c4))
* closures defined in Main now compile when invoked un-inlined; two new ([3c1caf4](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/3c1caf4f0e75cb349c4d189acc1aab7b029e98bf))
* lcm overflow throws catchably; Union{}-containing rettypes recognised ([4cf486b](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/4cf486b2794ebf4b7818fda61da69aa4720863d6))
* Phase 2 complete — try/catch soundness overhaul, 0 open divergences (batches 21-26) ([ecda643](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/ecda643b8adb250569db2dd72f130feab775d64f))
* try/catch machinery soundness overhaul + zero-divergence coverage matrix ([f8d1054](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/f8d1054fdf7ec2cfe8b934078787a01c8cc17f6c))
* un-inlined always-throwing invokes compile as catchable throws; if/else ([7a1d4d1](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/7a1d4d149d54f24d061657d4b4a95f2e248abb68))

## [0.2.1](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.2.0...v0.2.1) (2026-06-11)


### Features

* promote the fuzz oracle bridge to WasmTarget.Bridge ([27ed4a3](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/27ed4a35a2b0d23067192ea31016b2724b4d1080))
* promote the fuzz oracle bridge to WasmTarget.Bridge ([dca789a](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/dca789a4df78ab54ece25db007916315af9f1142))

## [0.2.0](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.1.1...v0.2.0) (2026-06-10)


### ⚠ BREAKING CHANGES

* strict-by-default soundness + differential combinatorial fuzzer (0.2.0)

### Features

* **fuzz:** add Dict/Set/Char/reduce categories + natural-sig sweep (inventory grows) ([a6ce229](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/a6ce229e8fcc8055c5ff92d731d6ff9dab51b738))
* **fuzz:** coverage metric + collect op ([f9123a4](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/f9123a43ecd3f1241ee42255b18d8a5c1b56c92f))
* **fuzz:** expand generator to ~146 ops + lazy construction for depth ≥4 ([8c86cb7](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/8c86cb79f7399382d88e5c356bfc956abb615ae2))
* **fuzz:** expand generator to vectors/strings/mixed-types + higher-order ops ([53f9d71](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/53f9d71c74a1073e1f6acc8a7dbf5c6e1425d9f0))
* **fuzz:** make generator TYPE-PARAMETRIC over the full lattice (168 → 538 ops) ([115c730](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/115c730a4329f354e17824a0d497864e2efb6cb0))
* **fuzz:** natural-signature fuzzing (Vector args) + depth-4 sweep inventory ([cb1670f](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/cb1670fabecc54d3ea4abb7cd6c12914bfde937e))
* **fuzz:** preserve hand-authored gap analysis across re-records ([3116117](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/311611731839ae94ca48bf5425f63274da13bee7))
* **fuzz:** vector marshalling — test functions in NATURAL signatures ([56c5a89](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/56c5a89c73f9da08ee194bd8298af705f7147223))
* strict-by-default soundness + differential combinatorial fuzzer (0.2.0) ([b2ee465](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/b2ee4654bb219b45a941f7ecd4687a1b32ce7060))


### Bug Fixes

* **codegen:** Julia-semantics integer shift (over-shift guard) ([3faf657](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/3faf6570da081f2e48c5b714346ef930eb4c1f84))
* **fuzz:** harden apparatus — eliminate false positives (mutation aliasing + NaN-vector compare) ([455218b](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/455218b66655f30dfd36f4bfeee843ebe16612aa))
* **overlay:** argmax/argmin NaN poisoning (return first NaN index) ([a25dc94](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/a25dc947058949250bbdc5e3982e893d7e79d852))
* **overlay:** argmax/argmin signed-zero tiebreak ([d363a81](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/d363a8193817740401256c92adeae819fd7fee97))
* **overlay:** Dict literal constructor (closes all 18 Dict gaps) ([1f33cc6](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/1f33cc6657ad9edc524c989b5aea979f30bc45ce))
* **overlay:** exact fmod for rem/mod(Float64) + Float32 exp/exp2/exp10 redirect ([5d1f028](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/5d1f0282de7bd08c27df8243f67f178b73beeff1))
* **overlay:** first/last(Vector) bounds-check on empty ([ad48bb9](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/ad48bb94d67866784fa0aed51815e4515a61b002))
* **overlay:** float mod/rem fmod-faithful at Inf/zero divisors ([35018fa](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/35018fa0e3632c57a1654ebb642d3dd9e11f5660))
* **overlay:** maximum/minimum signed comparison + NaN (closes maximum∘sort class) ([4b5e29b](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/4b5e29bd4ac58f4ca422a231c55c643169337894))
* **overlay:** startswith/endswith accept SubString (AbstractString) operands ([a3cfc97](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/a3cfc975d4dcca49f120ebc3e766dffb336842f3))
* **overlay:** string(Int64) typemin (negation overflow) ([968bebe](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/968bebeeef577eab2bb9e7d9cff8c0a57cd94349))
* **overlay:** unique dedups NaN (NaN-aware equality) ([fff920a](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/fff920a9f079626d8625f7c13ac11a9d93a63787))
* **overlay:** unique(Vector{Float}) keeps ±0.0 distinctly (isequal semantics) ([70b4cd6](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/70b4cd6bd869cb70680e16476bf79a46c87e4250))

## [0.2.0] - 2026-06-05

### ⚠ BREAKING CHANGES

* **`strict=true` is now the default** for `compile`/`compile_multi`. Constructs that
  would compile to a *wrong value* (`objectid`/`jl_object_id`, non-zero `memset`) now
  raise `WasmCompileError` (with the offending construct + source location) instead of
  emitting a silently-incorrect stub. Sound traps on dead error-branches still compile.
  Pass `strict=false` to restore the previous permissive behavior.

### Features

* Source-attributed diagnostics: `WasmDiagnostic`, `WasmCompileError`, and a single
  `record_unsupported!` choke point for every "give up" site (`src/codegen/diagnostics.jl`).
* **`validate=true` default**: every compiled module is checked with `wasm-tools validate`
  and a reject raises `WasmValidationError` (was previously unvalidated / `@warn` only).
* Type-directed differential fuzzer under `test/fuzz/` (Supposition.jl): generates
  well-typed compositions, checks native-vs-wasm, auto-shrinks counterexamples, persists
  a `DirectoryDB` corpus, and documents each finding as a self-reproducing, auto-closing
  "gap" in `test/fuzz/failures/`. A bounded pass runs in CI.

### Bug Fixes

* `jl_object_id` no longer returns a constant `42` / array length (a silently-wrong
  identity hash); non-zero `memset` no longer silently mis-fills.

## [0.1.1](https://github.com/GroupTherapyOrg/WasmTarget.jl/compare/v0.1.0...v0.1.1) (2026-04-20)


### Bug Fixes

* ship codegen + JSON 1.x migration fixes ([1f0ed5e](https://github.com/GroupTherapyOrg/WasmTarget.jl/commit/1f0ed5e35d7bf254a8e8ede9e057731813cdff8c))
