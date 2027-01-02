# ============================================================================
# WT2 Bit-Exact Differential Oracle for Supposition.jl Fuzzing (C3)
# ============================================================================
# Entrypoint: `julia --project=test/fuzz test/fuzz/run.jl [smoke|sweep|aqua]`.
#
# Native Julia is the ONLY ground truth (dev/CHARTER.md C3): every fuzzed
# program is compiled with WasmTarget.compile(f, argtypes; optimize=false) AND
# WasmTarget.compile(f, argtypes; optimize=true), executed in Node.js 26+ via
# WT2's official test/runner.jl, and judged bit-exact via test/verdict.jl.

isdefined(Main, :WTVerdict) || Base.include(Main, normpath(joinpath(@__DIR__, "..", "verdict.jl")))
isdefined(Main, :WTRunner) || Base.include(Main, normpath(joinpath(@__DIR__, "..", "runner.jl")))

module FuzzOracle

import Base64
using WasmTarget
using Main.WTOracle: WTOracle, Throws, native_answer, answer_of, _bound
using Main.WTOracleRead: WTOracleRead, Shape
using Main.WTVerdict: WTVerdict, RunCase, RunResult, leaf_kind, plan, verdicts, read_raw, case_outcome
using Main.WTRunner: WTRunner, run_lines, node_binary

export FuzzFailure, FuzzStats, STATS, reset_stats!
export compile_pair, check_batch, check_generated, eval_generated_fn, print_summary

struct FuzzFailure
    label::String
    category::Symbol     # :wrong, :errored, :unported, :compile_error, :outside_subset
    args::Any
    source::String
    why::String
end

mutable struct FuzzStats
    programs_compiled::Int
    generated_programs::Int
    cases_run::Int
    cases_passed::Int
    cases_wrong::Int
    cases_errored::Int
    cases_unported::Int
    cases_outside::Int
    failures::Vector{FuzzFailure}
end

FuzzStats() = FuzzStats(0, 0, 0, 0, 0, 0, 0, 0, FuzzFailure[])

const STATS = FuzzStats()

function reset_stats!(s::FuzzStats = STATS)
    s.programs_compiled = 0
    s.generated_programs = 0
    s.cases_run = 0
    s.cases_passed = 0
    s.cases_wrong = 0
    s.cases_errored = 0
    s.cases_unported = 0
    s.cases_outside = 0
    empty!(s.failures)
    return s
end

# Cache compiled (plain, optimized) wasm bytes per (callable, argtypes, world, check_opt)
# so input-fuzzing properties compile each kernel once and test hundreds of inputs rapidly.
const _MOD_CACHE = Dict{Any, Tuple{Vector{UInt8}, Vector{UInt8}}}()
const _SINGLE_CACHE = Dict{Any, Vector{UInt8}}()

function clear_cache!()
    empty!(_MOD_CACHE)
    empty!(_SINGLE_CACHE)
    return nothing
end

"""
    compile_pair(f, argtypes::Tuple; world, check_opt=true, stats=STATS) -> (plain, opt)

Compile `f` for `argtypes` at `world`, `muladd` in one rounding as on the machine it is compared with, with `optimize=false` and (when `check_opt`)
`optimize=true`, caching by `(f, argtypes, world, check_opt)`.
"""
function compile_pair(@nospecialize(f), argtypes::Tuple;
                      world::UInt = Base.get_world_counter(),
                      check_opt::Bool = true,
                      stats::FuzzStats = STATS)::Tuple{Vector{UInt8}, Vector{UInt8}}
    key = (f, argtypes, world, check_opt)
    cached = get(_MOD_CACHE, key, nothing)
    cached !== nothing && return cached
    plain = WasmTarget.compile(f, argtypes; optimize = false, exact_muladd = true, world = world)
    opt = check_opt ? WasmTarget.compile(f, argtypes; optimize = true, exact_muladd = true, world = world) : UInt8[]
    # If wasm-opt produced identical bytes, WTVerdict skips running the duplicate.
    pair = (plain, opt == plain ? UInt8[] : opt)
    _MOD_CACHE[key] = pair
    stats.programs_compiled += 1
    return pair
end

# Cached single-flag compile callback for WTVerdict.bind's aggregate readers (Leaves / IsA).
function _make_cached_compile(world::UInt, stats::FuzzStats)
    return function (@nospecialize(g), argtypes::Tuple; optimize::Bool = true, world::UInt = world)
        key = (g, argtypes, optimize, world)
        cached = get(_SINGLE_CACHE, key, nothing)
        cached !== nothing && return cached
        bytes = WasmTarget.compile(g, argtypes; optimize = optimize, exact_muladd = true, world = world)
        _SINGLE_CACHE[key] = bytes
        stats.programs_compiled += 1
        return bytes
    end
end

# Execute a batch of RunCases in ONE Node.js 26+ invocation via WTRunner.run_lines
# and judge them bit-exact via WTVerdict.verdicts.
function _run_and_judge(cases::Vector{RunCase}; run_budget::Float64 = 5.0)::Vector{RunResult}
    isempty(cases) && return RunResult[]
    calls, decided = plan(cases)
    if isempty(calls)
        return verdicts(cases, calls, decided, Any[]; run_budget = run_budget)
    end
    b64_cache = IdDict{Any, String}()
    wire_calls = Vector{Tuple{String, String, Vector{String}}}(undef, length(calls))
    for (i, c) in enumerate(calls)
        b64 = get!(b64_cache, c.bytes) do
            Base64.base64encode(c.bytes)
        end
        wire_calls[i] = (b64, c.entry, c.args)
    end
    raw_lines = run_lines(wire_calls; run_budget = run_budget)
    return verdicts(cases, calls, decided, map(read_raw, raw_lines); run_budget = run_budget)
end

function _record_failure!(stats::FuzzStats, f::FuzzFailure)
    # Keep up to 200 failures in memory (Supposition shrinking can revisit nearby inputs).
    length(stats.failures) < 200 && push!(stats.failures, f)
    return nothing
end

"""
    check_batch(label, f, arg_tuples; check_opt=true, world, source="", run_budget=5.0, stats=STATS) -> Bool

Differentially test `f` on every tuple in `arg_tuples` against native Julia in Node 26+
(both `optimize=false` and `optimize=true` when `check_opt=true`). Returns `true` iff
every single case passes bit-exact; returns `false` on any mismatch, trap/exception
divergence, optimizer divergence, or compiler error so `Supposition.@check` auto-shrinks.
"""
function check_batch(label::String, @nospecialize(f), arg_tuples::AbstractVector;
                     check_opt::Bool = true,
                     world::UInt = Base.get_world_counter(),
                     source::String = "",
                     run_budget::Float64 = 5.0,
                     stats::FuzzStats = STATS)::Bool
    isempty(arg_tuples) && return true
    # Partition by whether all args are wire-native (no String args) and all native
    # answers are scalar leaf/Throws (fast path: 1 compiled module for the whole batch).
    has_string_arg = any(args -> any(a -> a isa String, args), arg_tuples)
    natives = Any[native_answer(f, args, world) for args in arg_tuples]
    all_scalar = !has_string_arg && all(natives) do nv
        nv isa Throws || leaf_kind(typeof(nv)) !== nothing
    end

    if all_scalar
        argtypes = map(typeof, arg_tuples[1])
        plain, opt = try
            compile_pair(f, argtypes; world = world, check_opt = check_opt, stats = stats)
        catch e
            cat = e isa WasmTarget.OutsideSubset ? :outside_subset : :compile_error
            if cat === :outside_subset
                stats.cases_outside += length(arg_tuples)
            else
                stats.cases_errored += length(arg_tuples)
            end
            _record_failure!(stats, FuzzFailure(label, cat, arg_tuples[1], source, sprint(showerror, e)))
            return false
        end
        cases = RunCase[
            RunCase("$label[$i]", plain, args, natives[i]; optimized = opt)
            for (i, args) in enumerate(arg_tuples)
        ]
        results = _run_and_judge(cases; run_budget = run_budget)
        ok = true
        for (i, r) in enumerate(results)
            stats.cases_run += 1
            if r.outcome === :passed
                stats.cases_passed += 1
            else
                ok = false
                if r.outcome === :wrong
                    stats.cases_wrong += 1
                elseif r.outcome === :unported
                    stats.cases_unported += 1
                else
                    stats.cases_errored += 1
                end
                _record_failure!(stats, FuzzFailure(r.label, r.outcome, arg_tuples[i], source, r.why))
            end
        end
        return ok
    end

    # Aggregate return (Tuple / NamedTuple / Vector / String) or String argument path:
    # bind every input via WTOracle + WTVerdict.bind, batching all RunCases into ONE Node run.
    cached_compile = _make_cached_compile(world, stats)
    all_cases = RunCase[]
    ranges = UnitRange{Int}[]
    for (i, args) in enumerate(arg_tuples)
        clabel = "$label[$i]"
        _, f′, args′ = _bound(clabel, f, args)
        plain, opt = try
            compile_pair(f′, map(typeof, args′); world = world, check_opt = check_opt, stats = stats)
        catch e
            cat = e isa WasmTarget.OutsideSubset ? :outside_subset : :compile_error
            if cat === :outside_subset
                stats.cases_outside += 1
            else
                stats.cases_errored += 1
            end
            _record_failure!(stats, FuzzFailure(clabel, cat, args, source, sprint(showerror, e)))
            return false
        end
        a = answer_of(clabel, f, args; world = world)
        bound_cases = try
            WTVerdict.bind(Shape(a), args, cached_compile;
                           a = a, f = f, optimized = check_opt,
                           own = (plain, opt), world = world)
        catch e
            stats.cases_errored += 1
            _record_failure!(stats, FuzzFailure(clabel, :compile_error, args, source, sprint(showerror, e)))
            return false
        end
        lo = length(all_cases) + 1
        append!(all_cases, bound_cases)
        push!(ranges, lo:length(all_cases))
    end

    results = _run_and_judge(all_cases; run_budget = run_budget)
    ok = true
    for (i, rng) in enumerate(ranges)
        stats.cases_run += 1
        outcome, why = case_outcome(results[rng])
        if outcome === :passed
            stats.cases_passed += 1
        else
            ok = false
            if outcome === :wrong
                stats.cases_wrong += 1
            elseif outcome === :unported
                stats.cases_unported += 1
            else
                stats.cases_errored += 1
            end
            _record_failure!(stats, FuzzFailure("$label[$i]", outcome, arg_tuples[i], source, why))
        end
    end
    return ok
end

# Scratch module for dynamically generated Julia functions (world-aged per eval).
module _FuzzScratch end
const _GEN_COUNTER = Ref(0)

"""
    eval_generated_fn(arg_decls::Vector{Expr}, body) -> (fn, source_string, world)

Define a fresh top-level function in `_FuzzScratch` from a generated AST `body` and
typed parameter declarations `arg_decls`, returning `(fn, src, Base.get_world_counter())`.
"""
function eval_generated_fn(arg_decls::Vector{Expr}, body)
    _GEN_COUNTER[] += 1
    fdef = Expr(:->, Expr(:tuple, arg_decls...), body)
    fn = Core.eval(_FuzzScratch, fdef)
    world = Base.get_world_counter()
    src = string(fdef)
    return fn, src, world
end

"""
    check_generated(label, arg_decls, body, arg_tuples; check_opt=true, stats=STATS) -> Bool

Materialize a generated AST into a Julia function, compile with both `optimize=false`
and `optimize=true`, and differentially verify every input in `arg_tuples` against
native Julia in Node 26+.
"""
function check_generated(label::String, arg_decls::Vector{Expr}, body, arg_tuples::AbstractVector;
                         check_opt::Bool = true,
                         run_budget::Float64 = 5.0,
                         stats::FuzzStats = STATS)::Bool
    stats.generated_programs += 1
    fn, src, world = eval_generated_fn(arg_decls, body)
    return check_batch(label, fn, arg_tuples;
                       check_opt = check_opt, world = world,
                       source = src, run_budget = run_budget, stats = stats)
end

function print_summary(io::IO = stdout, s::FuzzStats = STATS)
    println(io, "\n" * "="^68)
    println(io, "WT2 Supposition.jl Differential Fuzz Summary (Node: $(something(node_binary(), "missing")))")
    println(io, "="^68)
    println(io, "  Programs compiled (opt=false + opt=true): $(s.programs_compiled)")
    println(io, "  Live generated AST programs tested:       $(s.generated_programs)")
    println(io, "  Differential cases run:                   $(s.cases_run)")
    println(io, "    passed (bit-exact native == wasm):      $(s.cases_passed)")
    println(io, "    wrong (differential mismatch!):         $(s.cases_wrong)")
    println(io, "    errored (compile/runtime error):        $(s.cases_errored)")
    println(io, "    unported:                               $(s.cases_unported)")
    println(io, "    outside subset:                         $(s.cases_outside)")
    if !isempty(s.failures)
        println(io, "\n  Recorded failures (showing up to 10):")
        for f in s.failures[1:min(10, length(s.failures))]
            println(io, "    - [$(f.category)] $(f.label) @ args=$(repr(f.args))")
            !isempty(f.source) && println(io, "      src: $(replace(f.source, '\n' => ' '))")
            println(io, "      why: $(first(f.why, 240))")
        end
    end
    println(io, "="^68)
end

end # module FuzzOracle
