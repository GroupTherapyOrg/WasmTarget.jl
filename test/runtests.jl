# The suite (`using Pkg; Pkg.test()`): the QA families, each dealt to one shard. The differential
# corpus is test/smoke.jl's lane, the byte identity test/probe_bytes.jl's (dev/lanes.sh).
#
# WT_SHARD="i,N": this process runs the QA families dealt to shard i of N (dev/lanes.sh's suite
# lane runs two). WT_QA_ONLY="<name>\n<name>...": exactly these QA families, by their file name,
# and nothing else; a name that is no QA family fails the run.
using Test

const _WT_QA_ONLY = Set{String}(filter(!isempty, strip.(split(get(ENV, "WT_QA_ONLY", ""), '\n'))))
const _WT_QA_SEEN = Set{String}()
const (_WT_SHARD, _WT_NSHARDS) = let s = get(ENV, "WT_SHARD", "")
    isempty(s) ? (0, 1) : (parse(Int, split(s, ",")[1]), parse(Int, split(s, ",")[2]))
end
# The durations the shards are dealt by: test/phase_times.tsv, "<secs>\tQA: <file>" per QA family,
# measured on CI's runners. A missing entry takes the median.
const _PHASE_TIMES_TSV = joinpath(@__DIR__, "phase_times.tsv")
const _WT_TIMES = let d = Dict{String,Float64}()
    for ln in eachline(_PHASE_TIMES_TSV)
        local parts = split(ln, '\t'; limit = 2)
        length(parts) == 2 || continue
        local t = tryparse(Float64, parts[1])
        t === nothing || (d[String(parts[2])] = t)
    end
    d
end
const _WT_QA_MEDIAN = let c = sort!(collect(Float64, (t for (k, t) in _WT_TIMES if startswith(k, "QA: "))))
    isempty(c) ? 1.0 : c[(length(c) + 1) ÷ 2]
end
# The QA families are dealt in file order, each to the shard whose recorded load is least so far,
# so the N shards together run each exactly once and every process deals them alike. Each one run
# prints a WT_QA_TIME line.
const _WT_QA_LOAD = zeros(_WT_NSHARDS)
function _wt_qa(name::AbstractString)::Bool
    local s = argmin(_WT_QA_LOAD)
    _WT_QA_LOAD[s] += get(_WT_TIMES, "QA: " * name, _WT_QA_MEDIAN)
    push!(_WT_QA_SEEN, name)
    if !isempty(_WT_QA_ONLY)
        name in _WT_QA_ONLY || return false
    else
        s - 1 == _WT_SHARD || return false
    end
    println("WT_QA\t", name)
    return true
end
function _wt_qa_include(path::AbstractString)
    local name = isabspath(path) ? relpath(path, @__DIR__) : path
    _wt_qa(name) || return nothing
    local t = @elapsed include(path)
    println("WT_QA_TIME\t", round(t; digits = 3), "\t", name)
    return nothing
end

# every test of ported code, each file under test/src/ (late.jl, classes.jl, the serializer's among them),
# the same set a landing runs (dev/check.sh)
_wt_qa_include("src_tests.jl")
# The two families below check the repository and not the package: they need its git history and the pinned sources of Dart and Julia
# (dev/fetch_dart_sdk.sh). An installed package or a fresh clone has neither, and says so; CI and a run that names them never skip
const _WT_REPOSITORY = ispath(joinpath(@__DIR__, "..", ".git")) && (haskey(ENV, "CI") || isdir(joinpath(homedir(), ".cache", "wasmtarget", "dart-sdk"))) ||
    !isempty(_WT_QA_ONLY)
_WT_REPOSITORY || @info "the checks of the repository itself (depot_isolation.jl, parity_ratchet.jl) are left out: they need its git history and the pinned sources, dev/fetch_dart_sdk.sh"
# two worktrees loading alternately each keep their compiled image, in their private depots (dev/depot.sh)
_WT_REPOSITORY && _wt_qa_include("depot_isolation.jl")
# the charter's checks (dev/CHARTER.md): every lock at 0, every ratchet at most its baseline
if _WT_REPOSITORY && _wt_qa("parity_ratchet.jl")
    _wt_ratchet_t0 = time()
    ENV["WT_RATCHET_INCLUDED"] = "1"
    include("parity_ratchet.jl")
    @testset "parity ratchet (dev/CHARTER.md)" begin
        @test ParityRatchet.run()
    end
    println("WT_QA_TIME\t", round(time() - _wt_ratchet_t0; digits = 3), "\tparity_ratchet.jl")
end

# the Reactant extension's tests (Lux, NNlib, Enzyme, Tsit5, Adam, WebGPU), which need test/reactant's project
if get(ENV, "WT_REACTANT_TEST", "") == "1"
    _wt_qa_include("reactant/runtests.jl")
end

# WT_QA_ONLY: a name that is no QA family fails the run
if !isempty(_WT_QA_ONLY)
    let unknown = sort([n for n in _WT_QA_ONLY if !(n in _WT_QA_SEEN)])
        isempty(unknown) || (println("runtests: WT_QA_ONLY names no QA family ", join(unknown, ", ")); exit(1))
    end
end
