# ============================================================================
# Aqua.jl Package QA for WasmTarget.jl (WT2)
# ============================================================================
# Entrypoint: `julia --project=test/fuzz test/fuzz/run.jl aqua` (or `smoke`).
#
# Checks method ambiguities, unbound type parameters, undefined exports,
# project extras, stale deps, deps compat, piracies, and persistent tasks.
#
# Note on `Binaryen_jll`:
# `src/julia/wasm_opt.jl` intentionally loads `Binaryen_jll` lazily via
# `Base.require(_BINARYEN_JLL)` on the first `run_wasm_opt` call rather than
# at top-level `using WasmTarget`, so `optimize = false` compiles do not pay
# JLL load overhead. `Binaryen_jll` is therefore declared in `[deps]` with
# exact pin `=0.130.0` and explicitly ignored in `stale_deps`.

module FuzzAqua

using Aqua
using Test
using WasmTarget

export run_aqua

function run_aqua()
    return @testset verbose = true "Aqua QA (WasmTarget)" begin
        Aqua.test_all(
            WasmTarget;
            ambiguities = true,
            unbound_args = true,
            undefined_exports = true,
            project_extras = true,
            stale_deps = (; ignore = [:Binaryen_jll]),
            deps_compat = true,
            piracies = true,
            persistent_tasks = true,
        )
    end
end

end # module FuzzAqua

if abspath(PROGRAM_FILE) == (@__FILE__)
    FuzzAqua.run_aqua()
end
