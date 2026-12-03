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
| 2.0 | C0, C1, C6 | Multi-entry `Entry` + typed `Config` in `src/julia/entry.jl`, `NirHandoff.tla` updated spec-first, `downstream.yml` re-enabled on `main` for Therapy/WasmMakie/Snapshot, and `test/bench_sizes.jl` baseline | multi-entry differential + downstream CI green |
| 2.1 | C2, C6 | Layered `TRIM_METHOD_TABLE` (`trim_patches = true` default, zero Base mutation) + `EXT_METHOD_TABLE` for General-safe `[weakdeps]`/`[extensions]` (`Printf`, `Statistics`, `SparseArrays`, `TOML`, `Logging`) | all 5 stdlibs + JuliaC corpus differential green |
| 2.2 | C4, C8 | Tarjan-SCC cyclic heap serializer generalizing `dev/formal/CyclicConstant.tla` (mutable shells in locals, topological immutables, closing sets, lazy global publish) + `pre_image_hooks` | TLC green + `OrdinaryDiffEq.Tsit5` & MTK differential green |
| 2.3 | C2, C6, C10 | Full SciML + full `Images.jl` pure-WasmGC suite: `libblastrampoline` `RUNTIME_PORTS` + remaining 7 LAPACK routines, pure-Julia FFT extension (`AbstractFFTs`/`FFTW`), stiff `Rodas5P`/`LinearSolve`/`NonlinearSolve`/`ForwardDiff`, and `ImageCore`/`ImageFiltering`/`ImageTransformations`/`ImageMorphology`/`Canny`/`Otsu` | SciML + Images.jl differential suites green, zero C `_jll` |
| 2.4 | C6, C8, C10 | Opt-in `exception_mode` (`:values` default, `:control`/`:none` stripping `--traps-never-happen` & excstack roots), safe world-independent CFG cache (`ir_cache`), and Node 24 LTS verification | TLC green + size/latency benchmarks improved + Node 24 green |
| 2.5 | C9, C10 | Downstream upgrades: `Therapy.jl` multi-entry + `:none` + `ir_cache`, `Snapshot.jl` cyclic notebooks, `WasmMakie.jl` `WTGAP` cleanup + flagship zero-JSPI 3D SciML Lab & real-time `Images.jl` Studio | downstream suites & zero-JSPI browser showcases green |
| 1.J | - | Julia 1.14 bump with JuliaLowering provenance (`Project.toml` `~1.14`, `_trim_infer` 1.14 arm, `Base.iskindtype`) once 1.14 is installed | subset, classes and smoke green on 1.14 |
