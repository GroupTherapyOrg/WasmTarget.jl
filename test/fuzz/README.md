# WT2 Differential Fuzzing (`Supposition.jl`) & Package QA (`Aqua.jl`)

Dedicated, offline-safe QA and property-based differential fuzzing environment for WasmTarget.jl (WT2, `dev/MARCH.md` row `1.V`).

Keeping `Aqua.jl` and `Supposition.jl` in `test/fuzz/Project.toml` keeps root `Project.toml` `[extras]` stdlib-only (`Base64`, `Test`) so offline landing checks (`CHECK_LANDING=1`) and air-gapped HPC jobs never require external test packages.

## Commands

```bash
# Aqua.jl package QA (method ambiguities, unbound args, undefined exports,
# project extras, stale deps, deps compat, piracies, persistent tasks)
julia --project=test/fuzz test/fuzz/run.jl aqua

# Fast bounded differential fuzz (~15-30s) + Aqua QA across all 5 suites
julia --project=test/fuzz test/fuzz/run.jl smoke

# Deep differential exploration + Aqua QA
julia --project=test/fuzz test/fuzz/run.jl sweep

# Targeted suite or fixed seed
julia --project=test/fuzz test/fuzz/run.jl smoke --suite=numerics --seed=0x1234
```

## Architecture

- `aqua.jl` — Runs `Aqua.test_all(WasmTarget)` (ignores `Binaryen_jll` in `stale_deps` because `src/julia/wasm_opt.jl` loads it lazily via `Base.require`).
- `diff_oracle.jl` — Bit-exact native-vs-wasm differential oracle (`C3`): compiles every program with both `optimize=false` and `optimize=true` via `WasmTarget.compile`, executes in Node.js 26+ via `test/runner.jl`, and judges bit-exact via `test/verdict.jl`.
- `generators.jl` — `Supposition.jl` edge-biased input generators (`Int8/16/32/64/128`, `UInt*`, `Float32/64`, `Bool`, UTF-8 `String`) and `@composed` AST generators for live expression and control-flow programs.
- `suites.jl` — Five differential test suites: `numerics`, `controlflow`, `structs`, `vectors`, and `strings`. Any mismatch auto-shrinks via `Supposition.jl` to a minimal reproducer.
