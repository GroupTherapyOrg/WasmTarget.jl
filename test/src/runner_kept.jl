# The runner's kept instance (test/runner.jl, test/verdict.jl's Leaves and plan): a reader's leaf calls (`keep:<entry>`)
# share the instance their module's first kept call made, which runs F once and keeps its answer; a call that does not
# return (a trap here) ends that instance, its own line the trap, and the next kept call starts a fresh one; every
# other call, a case's own module's and a fixture's, still runs in a fresh instance. Each program below counts its calls
# in a constant of its module, so what an instance has run is read from its answers.
module RunnerKeptTest
using Test, WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WV = Main.WTVerdict
const WVO = Main.WTOracle

module KeptCases
# each call counts itself in its instance's copy of the constant; leaf 5 divides by zero, the raw intrinsic (no
# Julia check), i64.div_s's trap
const N = Int64[0]
count_trap(x::Int64, k::Int64) = (N[1] += 1; k == 5 ? Core.Intrinsics.sdiv_int(N[1], k - 5) : N[1])
const M = Int64[0]
counter(x::Int64, k::Int64) = (M[1] += 1; M[1])
# F with a side effect: its answer holds how many times F has run in the instance
const C = Int64[0]
counted(x::Int64) = (C[1] += 1; (C[1], x, collect(Int64, 1:30)))
end
const KC = KeptCases

_kept(label, b, k, native; kept = true) = WV.RunCase(label, b, UInt8[], (Int64(1), Int64(k)), native, "", "", :none, kept)

@testset "a kept call reads its module's instance until a call of it traps; the leaves after the trap are judged" begin
    local b = WasmTarget.compile(KC.count_trap, (Int64, Int64); optimize = false)
    # calls 1-4 in one instance (it counts 1 to 4), call 5 traps, calls 6-10 in a fresh one (it counts 1 to 5)
    local want = Int64[1, 2, 3, 4, 5, 1, 2, 3, 4, 5]
    local cases = [_kept("trap($k)", b, k, want[k]) for k in 1:10]
    @test all(c -> startswith(c.entry, "keep:"), first(WV.plan(cases)))
    local rs = Main.WTChild.run_cases(cases)
    @test [r.outcome for r in rs] == [:passed, :passed, :passed, :passed, :wrong, :passed, :passed, :passed, :passed, :passed]
    @test occursin("trap", rs[5].why)
    # the same calls not kept: each in a fresh instance, each counting 1
    local fresh = Main.WTChild.run_cases([_kept("fresh($k)", b, k, Int64(1); kept = false) for k in (1, 2, 3, 4, 6)])
    @test all(r -> r.ok, fresh)
end

@testset "10,000 kept calls read one instance; a call not kept between them runs in its own" begin
    local b = WasmTarget.compile(KC.counter, (Int64, Int64); optimize = false)
    local cases = [_kept("count($k)", b, k, Int64(k)) for k in 1:10_000]
    insert!(cases, 5_001, _kept("own", b, 0, Int64(1); kept = false))   # a fresh instance: it counts 1
    local rs = Main.WTChild.run_cases(cases)
    @test length(rs) == 10_001 && all(r -> r.ok, rs) || (@info first(filter(r -> !r.ok, rs), 3); false)
end

@testset "a reader runs F once for its leaves: F's side effect is seen once, however many leaves are read" begin
    # the reader built and compiled before anything runs F natively, so its constant is the program's own
    local v = (Int64(1), Int64(1), collect(Int64, 1:30))   # F's answer in a fresh instance: its first run
    local paths = WVO._leaves(v)
    local ix = WV._reader_index(paths)
    local R = WV.Leaves{KC.counted,ix.templates,Int64}()
    local p, o = WV._modules(WasmTarget.compile, R, (Int64(1), Int64(1)))
    @test !isempty(p)
    local leaf(i) = foldl(WVO._step, paths[i]; init = v)
    # every leaf, the counter's (path (1,)) read again between each: it stays 1, F's one run in the instance
    local order = reduce(vcat, ([i, 1] for i in eachindex(paths)))
    local cases = [WV.RunCase("leaf $(paths[i])", p, o, (Int64(1), ix.ks[i]), leaf(i), "", "", :none, true) for i in order]
    local rs = Main.WTChild.run_cases(cases)
    @test length(rs) == 2 * length(paths) && all(r -> r.ok, rs) || (@info first(filter(r -> !r.ok, rs), 3); false)
    # one leaf planted wrong is wrong at that leaf alone
    local bad = [WV.RunCase(c.label, c.bytes, c.optimized, c.args, c.label == "leaf $(paths[end])" ? Int64(-1) : c.native,
                            c.entry, c.unread, c.gap, c.kept) for c in cases]
    @test [r.label for r in Main.WTChild.run_cases(bad) if !r.ok] == ["leaf $(paths[end])"]
end

_kept_big(x::Int64) = (x, collect(Int64, 1:9_998))
@testset "an answer of 10,000 leaves read end to end, every leaf kept, one wrong leaf caught" begin
    local cs, native = Main.WTChild.answer_cases("big", WasmTarget.compile, _kept_big, (Int64(1),))
    @test length(cs) == 1 + 10_000 && all(c -> c.kept, cs[2:end]) && !cs[1].kept
    @test all(r -> r.ok, Main.WTChild.run_cases(cs))
    local bad = [WV.RunCase(c.label, c.bytes, c.optimized, c.args, c.label == "big(2, (:ix, 4321))" ? Int64(0) : c.native,
                            c.entry, c.unread, c.gap, c.kept) for c in cs]
    local r = Main.WTChild.run_cases(bad)
    @test [x.label for x in r if !x.ok] == ["big(2, (:ix, 4321))"] && occursin("answers 4321, native Julia 0", only(x.why for x in r if !x.ok))
end
end
