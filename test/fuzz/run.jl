# ============================================================================
# WT2 Aqua.jl + Supposition.jl Differential Fuzzing Entrypoint (dev/MARCH.md 1.V)
# ============================================================================
#
# Usage (from repository root, using dedicated test/fuzz/Project.toml):
#
#   julia --project=test/fuzz test/fuzz/run.jl aqua     # Aqua.jl package QA only
#   julia --project=test/fuzz test/fuzz/run.jl smoke    # Aqua QA + fast bounded differential fuzz
#   julia --project=test/fuzz test/fuzz/run.jl sweep    # Aqua QA + deep differential exploration
#
# Optional flags:
#   --seed=<hex-or-int>       Deterministic RNG seed (default: 0x5754325f66757a7a)
#   --suite=<name>            Run a single fuzz suite (numerics|controlflow|structs|vectors|strings)
#   --no-aqua                 Skip Aqua QA in smoke/sweep mode

using Test

const FUZZ_DIR = @__DIR__

function _parse_args(args::Vector{String})
    mode = :smoke
    seed = UInt64(0x5754325f66757a7a)
    suite = nothing
    run_aqua = true

    for a in args
        if a in ("aqua", "smoke", "sweep")
            mode = Symbol(a)
        elseif startswith(a, "--seed=")
            seed = parse(UInt64, split(a, '='; limit = 2)[2])
        elseif startswith(a, "--suite=")
            suite = String(split(a, '='; limit = 2)[2])
        elseif a == "--no-aqua"
            run_aqua = false
        elseif a in ("-h", "--help")
            println("Usage: julia --project=test/fuzz test/fuzz/run.jl [smoke|sweep|aqua] [--seed=<uint>] [--suite=<name>] [--no-aqua]")
            exit(0)
        else
            error("Unknown argument: $a (expected smoke, sweep, aqua, --seed=..., --suite=..., --no-aqua)")
        end
    end
    return (; mode, seed, suite, run_aqua)
end

const _OPTS = abspath(PROGRAM_FILE) == (@__FILE__) ? _parse_args(ARGS) : (; mode = :smoke, seed = UInt64(0x5754325f66757a7a), suite = nothing, run_aqua = true)

if _OPTS.mode === :aqua || _OPTS.run_aqua
    include(joinpath(FUZZ_DIR, "aqua.jl"))
end

if _OPTS.mode !== :aqua
    include(joinpath(FUZZ_DIR, "diff_oracle.jl"))
    include(joinpath(FUZZ_DIR, "generators.jl"))
    include(joinpath(FUZZ_DIR, "suites.jl"))
end

if abspath(PROGRAM_FILE) == (@__FILE__)
    t0 = time()
    if _OPTS.mode === :aqua || _OPTS.run_aqua
        FuzzAqua.run_aqua()
    end
    if _OPTS.mode === :aqua
        println("\nCompleted Aqua QA in $(round(time() - t0; digits = 1))s.")
    else
        FuzzOracle.reset_stats!()
        try
            FuzzSuites.run_suites(; mode = _OPTS.mode, seed = _OPTS.seed, only = _OPTS.suite)
        finally
            FuzzOracle.print_summary()
            println("Completed $(_OPTS.mode) run in $(round(time() - t0; digits = 1))s.")
        end
    end
end
