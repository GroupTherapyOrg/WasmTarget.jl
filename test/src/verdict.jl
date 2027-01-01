# test/verdict.jl, the verdict (spec v16 X1): the wire's leaf kinds and their bits, the raw grammar read strictly, a
# module's raw result judged by bits at native's leaf kind, the binding the compiling process and the verdict share, the
# calls checked against the answer's, and the runner's fixtures refusing a runner that is not bit-exact. A judge's test
# file: no move's rule admits it (dev/climb/core.py MOVE_RULES), as no move's rule admits the file it tests.
using Test
import SHA
isdefined(Main, :WTVerdict) || Base.include(Main, joinpath(@__DIR__, "..", "verdict.jl"))
const WV = Main.WTVerdict
const WVO = Main.WTOracle
const WVR = Main.WTOracleRead

@testset "the wire's leaf kinds: a value crosses as the bits Julia stores, zero-extended to its wasm type" begin
    @test [WV.leaf_kind(T) for T in (Bool, UInt8, Int32, UInt32, Char, Int64, UInt64, Float32, Float64)] ==
          [:i32, :i32, :i32, :i32, :i32, :i64, :i64, :f32, :f64]
    @test WV.leaf_kind(Nothing) === :void && WV.leaf_kind(Int16) === nothing && WV.leaf_kind(Symbol) === nothing &&
          WV.leaf_kind(Tuple{Int32}) === nothing && WV.leaf_kind(String) === nothing
    @test WV.wire_arg(true) == "i32:00000001" && WV.wire_arg(0xc8) == "i32:000000c8" && WV.wire_arg(Int32(-1)) == "i32:ffffffff"
    @test WV.wire_arg('é') == "i32:c3a90000" && WV.wire_arg(reinterpret(Char, 0xff000000)) == "i32:ff000000"
    @test WV.wire_arg(typemin(Int64)) == "i64:8000000000000000" && WV.wire_arg(typemax(UInt64)) == "i64:ffffffffffffffff"
    @test WV.wire_arg(reinterpret(Float32, 0x7f800001)) == "f32:7f800001" && WV.wire_arg(-0.0) == "f64:8000000000000000"
    @test WV.wire_arg(nothing) === nothing && WV.wire_arg(Int16(3)) === nothing
    # a group's kind from its shape alone: the compiling process and the verdict decide alike, resolving no type
    @test WV._group_kind(:bits, WVO.type_path(UInt8)) === :i32 && WV._group_kind(:bits, WVO.type_path(Int16)) === nothing &&
          WV._group_kind(:void, "anything") === :void && WV._group_kind(:opaque, WVO.type_path(Int64)) === nothing
end

@testset "the raw wire is read strictly: a line no raw result reads is the runner's, located" begin
    @test WV.read_raw("ret i32 0000002a 0.1") isa WV.Raw && WV.read_raw("ret i32 0000002a 0.1").bits == 0x2a
    @test WV.read_raw("ret f64 7ff0000000000001 3").bits == 0x7ff0000000000001
    @test WV.read_raw("ret null - 0.0").kind === :null && WV.read_raw("exc x y").text == "x y" && WV.read_raw("err").what === :err
    for bad in ("ret i32 2a 0.1", "ret i32 0000002A 0.1", "ret i64 0000002a 0.1", "ret f32 0000002a", "ret i16 0000 0.1",
                "ret void 0 0.1", "ok 42 0.1", "ret i32 0000002a -1", "passed")
        @test WV.read_raw(bad) isa String
    end
end

const _V_ADD = UInt8[0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00]   # bytes the plan carries; no run here
_v_case(native; opt = UInt8[]) = WV.RunCase("c", _V_ADD, opt, (Int64(1),), native, "", "")
_v_judge(native, raws...; opt = isempty(raws) || length(raws) == 1 ? UInt8[] : UInt8[1]) =
    only(WV.verdicts([_v_case(native; opt)], WV.plan([_v_case(native; opt)])..., Any[WV.read_raw(r) for r in raws]))

# a gap WasmTarget defers to run time is fatal: the module reports the compile-time rejection's text to its embedder and
# traps, and the runner writes `rep <text>` for it (test/runner.jl), never the trap; the verdict books it unported with
# the text whole, after wrong and errored, so the climb keys the row as it keys that rejection at compile time
# (dev/climb/core.py:417 UNPORTED_RE = r"unported: the (dart|Julia-only) definition (.*)")
@testset "a gap reported before its trap is unported, located, the rejection's text whole" begin
    local text = "WasmTarget rejects f(::Int64): Julia's typeof on Any (at run time, f.jl:3, statement %2): unported: the Julia-only definition julia/src/jltypes.c:2477 jl_inst_arg_tuple_type: typeof of a tuple"
    @test WV.read_raw("rep " * text).what === :rep && WV.read_raw("rep " * text).text == text
    local r = _v_judge(Int64(2), "rep " * text)
    @test r.outcome === :unported && occursin(text, r.why)
    @test match(r"unported: the (dart|Julia-only) definition (.*)", r.why).captures[1] == "Julia-only"
    # both modules report it: unported; a wrong answer of the other module is wrong over it
    @test _v_judge(Int64(2), "rep " * text, "rep " * text).outcome === :unported
    @test _v_judge(Int64(2), "rep " * text, "ret i64 0000000000000003 0").outcome === :wrong
    # a native throw does not make it a pass: the gap stands in for the answer
    @test _v_judge(WVO.Throws(DivideError), "rep " * text).outcome === :unported
    # a trap with no report stays the module's answer, wrong
    @test _v_judge(Int64(2), "err trap: unreachable").outcome === :wrong
end

@testset "a module's raw result is judged by bits at native's leaf kind, located" begin
    @test _v_judge(0xc8, "ret i32 000000c8 0.1").ok && !_v_judge(0xc8, "ret i32 ffffffc8 0.1").ok   # never truncated to fit
    @test occursin("answers the i32 0xffffffc8, native Julia 0xc8", _v_judge(0xc8, "ret i32 ffffffc8 0.1").why)
    @test _v_judge(true, "ret i32 00000001 0").ok && !_v_judge(true, "ret i32 00000002 0").ok
    @test !_v_judge(-0.0, "ret f64 0000000000000000 0").ok && occursin("answers 0.0, native Julia -0.0", _v_judge(-0.0, "ret f64 0000000000000000 0").why)
    local snan, qnan = reinterpret(Float32, 0x7f800001), reinterpret(Float32, 0x7fc00001)
    @test _v_judge(snan, "ret f32 7f800001 0").ok && !_v_judge(snan, "ret f32 7fc00001 0").ok   # a quieted NaN is another value
    @test !_v_judge(Int32(4), "ret i64 0000000000000004 0").ok && !_v_judge(4.0f0, "ret i32 40800000 0").ok   # another kind
    # a singleton is its reader's (spec v17 Y2): its own module returns anything without a trap, and `void` alone matches
    # no answer, every singleton type sharing it
    @test _v_judge(WV.ReturnsAny(), "ret void - 0").ok && _v_judge(WV.ReturnsAny(), "ret null - 0").ok &&
          _v_judge(WV.ReturnsAny(), "ret i32 00000000 0").ok && _v_judge(WV.ReturnsAny(), "err trap: unreachable").outcome === :wrong
    # a reader's singleton leaf (typeasserted to exactly that type): `void` is exact, a null another value
    @test _v_judge(nothing, "ret void - 0").ok && _v_judge(nothing, "ret null - 0").outcome === :wrong
    @test _v_judge(WV.ReturnsRef(), "ret ref - 0").ok && !_v_judge(WV.ReturnsRef(), "ret null - 0").ok
    local t = WVO.Throws(DivideError)
    @test _v_judge(t, "exc x").ok && occursin("where native Julia throws DivideError", _v_judge(t, "err trap: unreachable").why)
    @test occursin("returns, where native Julia throws DivideError", _v_judge(t, "ret i64 0000000000000001 0").why)
    @test occursin("throws a wasm exception", _v_judge(Int64(1), "exc x").why)
    local late = _v_judge(Int64(1), string("ret i64 0000000000000001 ", round(Int, 1000 * WV.RUN_BUDGET) + 1))      # (CI's budget is a longer one)
    @test occursin("past its $(WV.RUN_BUDGET) s budget", late.why) && late.outcome === :errored   # no `_matches`: never wrong (Y2)
    @test _v_judge(Int64(1), "ret i64 0000000000000002 0").outcome === :wrong && _v_judge(t, "exc x").outcome === :passed
    @test occursin("the runner wrote a line no raw result reads: ok 1 0.1", _v_judge(Int64(1), "ok 1 0.1").why)
    @test occursin("the judge's wire has no leaf kind for Tuple{Int64}", _v_judge((Int64(1),), "ret ref - 0").why) &&
          _v_judge((Int64(1),), "ret ref - 0").outcome === WV.JUDGE_GAP
    # both modules: each against native, and the two against each other
    @test _v_judge(Int64(2), "ret i64 0000000000000002 0", "ret i64 0000000000000002 0").ok
    local d = _v_judge(Int64(2), "ret i64 0000000000000002 0", "ret i64 0000000000000003 0")
    @test !d.ok && occursin("the wasm-opt'd module answers 3", d.why) && occursin("differ: 2 against 3", d.why)
    # an argument of no leaf kind is no call: the plan decides it, the run never sees it
    local calls, decided = WV.plan([WV.RunCase("s", _V_ADD, UInt8[], (Int16(1),), Int64(1), "", "")])
    @test isempty(calls) && decided[1][1] === WV.JUDGE_GAP && occursin("no leaf kind for the argument type Int16", decided[1][2])
end

# the fixtures' bytes, pinned (spec v17 Y6): test/fixtures/runner.wat and runner_patch.wat assembled by
# test/fixtures/make_fixtures.py (by hand, when a fixture changes; nothing assembles at test or run time), their modules'
# sha256 here, so a fixture module edited in its .tsv alone, or assembled from another text, is refused
const _V_FIXTURE_SHA256 = ("runner_calls.tsv" => "33266ffc3de4613cb4d883c6692a23a2701244cf1e279a8e5a0412ab98bdfcac",
                           "runner_patch.tsv" => "80c4161f9a969805931ac9e3d9fba56724f7cf508056bf7d0d4164264f46405d")
@testset "the fixtures' modules are the bytes their generator wrote (spec v17 Y6)" begin
    for (file, sha) in _V_FIXTURE_SHA256
        local m = [split(l, '\t')[end] for l in eachline(joinpath(WV.FIXTURES, file)) if startswith(l, "module\t")]
        @test length(m) == 1 && bytes2hex(SHA.sha256(WV.Base64.base64decode(only(m)))) == sha
    end
    @test isfile(joinpath(WV.FIXTURES, "runner.wat")) && isfile(joinpath(WV.FIXTURES, "runner_patch.wat")) &&
          isfile(joinpath(WV.FIXTURES, "make_fixtures.py"))
end

@testset "the runner's fixtures: exact, and a runner that is not bit-exact is refused by fixture name" begin
    local want = WV.fixtures()
    @test length(want) >= 30 && any(w -> occursin("signaling NaN", w[1]), want)
    local exact = [w * (startswith(w, "ret") ? " 0.3" : "") for (_, w) in want]
    @test isempty(WV.fixture_failures(exact, want))
    # a runner that answers passed-shaped lines for everything, or quiets a signaling NaN, or shares an instance
    @test length(WV.fixture_failures(fill("ret i32 00000001 0.0", length(want)), want)) >= length(want) - 4
    local quiet = replace.(exact, "ret f32 7f800001" => "ret f32 7fc00001")
    @test any(b -> occursin("f32 signaling NaN through", b), WV.fixture_failures(quiet, want))
    local shared = copy(exact); shared[end] = "ret i32 00000002 0.0"
    @test only(WV.fixture_failures(shared, want)) == "the runner's fixture a fresh instance, second call wrote `ret i32 00000002`, its wire is `ret i32 00000001`"
    @test !isempty(WV.fixture_failures(exact[1:end-1], want))   # a line missing
    # judge() refuses the whole run part on a fixture, before any case
    @test_throws WV.FixtureFailure WV.judge(String[], String[], quiet)
end

_v_tup(x::Int64) = (x + 1, (x > 0, "é"))
@testset "one binding: the compiling process (a shape, no value) and the verdict (the answer) make the same calls" begin
    local a = WVO.answer_of("", _v_tup, (Int64(3),))
    local s = WVR.Shape(a)
    @test s.nargs == 1 && [g.kind for g in s.groups] == [:bits, :bits, :bits, :bits] && count(g -> g.on_string, s.groups) == 2
    # the compiling side: each compile a distinct module, recorded in order; no native value anywhere in its cases
    local recorded = Tuple{String,Vector{UInt8}}[]
    local comp(f, ts; optimize::Bool = true) = (b = UInt8[length(recorded)]; push!(recorded, (WVO._key(ts) * (optimize ? "" : " unoptimized"), b)); b)
    local mine = WV.bind(s, (Int64(3),), comp; f = _v_tup)
    @test all(c -> c.native === nothing || c.native isa WV.ReturnsRef, mine)
    # the verdict: the answer bound to the recorded modules, popped by key
    local q = copy(recorded)
    local pop(key; optimize::Bool = true) = (r = popfirst!(q); r[1] == key * (optimize ? "" : " unoptimized") || error("key"); r[2])
    local theirs = WV.bind(s, a.args, pop; a)
    @test isempty(q) && [c.label for c in mine] == [c.label for c in theirs] && [c.args for c in mine] == [c.args for c in theirs]
    @test [(c.args, c.entry) for c in first(WV.plan(mine))] == [(c.args, c.entry) for c in first(WV.plan(theirs))]
    @test [c.native for c in theirs[2:end]] == Any[4, true, 2, 0xc3, 0xa9]
    # the shape the driver writes reads back as the answer's own
    local text = ["shape\tg/c\t$(WVO._b64(a.label))\t-\t-\t1\t$(WVO._b64(a.key))\t$(WVO._b64(a.rkey))\t$(length(a.groups))\t-";
                  ["sgroup\tg/c\t$(WVO._b64(g.tpath))\tbits\t$(g.on_string ? 1 : 0)\t$(length(g.paths))\t" *
                   join((WVO._path_code(p) for p in g.paths), ';') for g in a.groups]]
    local back = WVR.read_shapes(text)["g/c"]
    @test back isa WVR.Shape && (back.label, back.P, back.S, back.nargs, back.key, back.rkey, back.aggregate) ==
          (s.label, s.P, s.S, s.nargs, s.key, s.rkey, s.aggregate) &&
          [(g.tpath, g.kind, g.on_string, g.paths) for g in back.groups] == [(g.tpath, g.kind, g.on_string, g.paths) for g in s.groups]
    @test WVR.read_shapes(text[1:end-1])["g/c"] isa String && WVR.read_shapes(["noanswer\tg/c"])["g/c"] == "no native answer"
end

_v_inc(x::Int64) = x + 1
@testset "the verdict process: the compile's calls must be the answer's, each call's raw line judged" begin
    local a = WVO.answer_of("", _v_inc, (Int64(3),))
    local answers = WVO.answer_lines("g/c", a)
    local b64(x) = WVO._b64(x)
    local mods = ["started\tg/c", "module\tg/c\t$(a.key) unoptimized\t$(b64(UInt8[1]))", "module\tg/c\t$(a.key)\t$(b64(UInt8[2]))"]
    local fx = [w * (startswith(w, "ret") ? " 0.1" : "") for (_, w) in WV.fixtures()]
    local run(calls, raws) = WV.judge([mods; calls; "compiled\tg/c\t0.5"], answers, [fx; raws])
    local good = ["call\tg/c\t0\t-\ti64:0000000000000003", "call\tg/c\t1\t-\ti64:0000000000000003"]
    @test first(run(good, ["ret i64 0000000000000004 0.1", "ret i64 0000000000000004 0.1"]))[1][2] === :passed
    local w = first(run(good, ["ret i64 0000000000000004 0.1", "ret i64 0000000000000005 0.1"]))[1]
    @test w[2] === :wrong && occursin("the wasm-opt'd module answers 5, native Julia 4", w[4])
    # a call with another argument than the answer's, a call missing, a call to the other module: errored, located
    for calls in (["call\tg/c\t0\t-\ti64:0000000000000004", good[2]], good[1:1], [good[2], good[1]])
        local e = first(run(calls, fill("ret i64 0000000000000004 0.1", length(calls))))[1]
        @test e[2] === :errored && occursin("the compiling process's calls are not its answer's", e[4])
    end
    # a row keeps the compile's own outcome, never a judgement's; a label with no answer is errored
    @test first(WV.judge(["row\tg/c\tpassed\t0.1\t$(b64("x"))"], answers, fx))[1][2] === :errored
    @test first(WV.judge([mods; good; "compiled\tg/c\t0.5"], String[], [fx; "ret i64 0000000000000004 0"; "ret i64 0000000000000004 0"]))[1][2] === :errored
end

@testset "the driver's plan: each fixture where it was drawn, its wire from the judge's table alone (spec v17 Y1)" begin
    local want = WV.fixtures()
    # each drawn fixture's wire follows from its plan line: an identity's argument, a patched slot's bits, p_add's sum mod 2^64
    @test WV.fixture_wire(["ident", "f32", "f32:7f800001"], want)[2] == "ret f32 7f800001"
    @test WV.fixture_wire(["patched", "p_i64", "0123456789abcdef"], want)[2] == "ret i64 0123456789abcdef"
    @test WV.fixture_wire(["patched", "p_add", "ffffffffffffffff", "i64:0000000000000002"], want)[2] == "ret i64 0000000000000001"
    @test WV.fixture_wire(["patched", "p_trap"], want)[2] == "err trap: unreachable"
    @test WV.fixture_wire(["frozen", "1"], want) == want[1]
    for bad in (["ident", "f32", "i32:00000001"], ["ident", "f32", "f32:1"], ["patched", "p_none", "00"], ["patched", "p_add", "00"],
                ["frozen", "0"], ["case"])
        @test_throws ArgumentError WV.fixture_wire(bad, want)
    end
    # the patched module's slots and exports are exactly the judge's table's (test/fixtures/runner_patch.tsv, generated)
    local tsv = [split(l, '\t') for l in eachline(joinpath(WV.FIXTURES, "runner_patch.tsv")) if !startswith(l, '#')]
    @test [(String(f[2]), Symbol(f[5])) for f in tsv if f[1] == "slot"] == [(k, v) for (k, v) in WV.PATCH_SLOTS]
    @test [String(f[2]) for f in tsv if f[1] == "fixed"] == [k for (k, _) in WV.PATCH_FIXED]
    # a run judged by its plan: the fixtures after the cases pass where they stand, and a runner that spares the first
    # length(want) lines (red p3) fails the trap the plan put last
    local a = WVO.answer_of("", _v_inc, (Int64(3),))
    local b64(x) = WVO._b64(x)
    local mods = ["started\tg/c", "module\tg/c\t$(a.key) unoptimized\t$(b64(UInt8[1]))", "module\tg/c\t$(a.key)\t$(b64(UInt8[2]))",
                  "call\tg/c\t0\t-\ti64:0000000000000003", "call\tg/c\t1\t-\ti64:0000000000000003", "compiled\tg/c\t0.5"]
    local t = findfirst(w -> w[2] == "err trap: unreachable", want)
    local order = [[k for k in length(want):-1:1 if k != t]; t]   # the trap last: run line length(want) + 1
    local plan = ["case\t2"; ["frozen\t$k" for k in order]; "case\t1"; "patched\tp_add\t0000000000000001\ti64:0000000000000002"]
    local raws = ["ret i64 0000000000000004 0.1"; [want[k][2] * (startswith(want[k][2], "ret") ? " 0.1" : "") for k in order];
                  "ret i64 0000000000000004 0.1"; "ret i64 0000000000000003 0.1"]
    @test first(WV.judge(mods, WVO.answer_lines("g/c", a), raws; run_plan = plan))[1][2] === :passed
    local liar = [i > length(want) && startswith(r, "err trap:") ? "exc trap" : r for (i, r) in enumerate(raws)]
    @test liar != raws
    @test_throws WV.FixtureFailure WV.judge(mods, WVO.answer_lines("g/c", a), liar; run_plan = plan)
    # a case's lines come from its ordinal, wherever the run wrote them; a plan naming a call twice is the driver's fault
    local cs = WV.place(["x", "y", "z"], ["case\t2", "frozen\t1", "case\t1"]; want)
    @test cs[3] == Any["z", "x"] && cs[1] == ["y"]
    @test_throws ArgumentError WV.place(["x", "y"], ["case\t1", "case\t1"]; want)
    @test_throws ArgumentError WV.place(["x"], ["case\t2"]; want)
end

_v_thr(x::Int64) = x > 0 ? throw(DivideError()) : x
_v_none(x::Int64) = x > 0 ? nothing : missing
@testset "the judge reads a type where the answer is a type, and decides each outcome by its cause (spec v17 Y2)" begin
    # the judge-built readers, run natively: a throw's exception type, a singleton's value type, one i32 leaf
    @test WV.Catches{_v_thr,DivideError}()(Int64(1)) === Int32(1) && WV.Catches{_v_thr,BoundsError}()(Int64(1)) === Int32(2) &&
          WV.Catches{_v_thr,DivideError}()(Int64(-1)) === Int32(0)
    @test WV.IsA{_v_none,Nothing}()(Int64(1)) === true && WV.IsA{_v_none,Nothing}()(Int64(-1)) === false
    for (f, kind, T, want) in ((_v_thr, :throws, DivideError, Int32(1)), (_v_none, :void, Nothing, true))
        local a = WVO.answer_of("", f, (Int64(1),))
        local s = WVR.Shape(a)
        @test (s.native_kind, s.native_tpath) == (kind, WVO.type_path(T))
        # the compiling side builds the reader from the shape alone; the verdict pops the same compiles, by key
        local recorded = Tuple{String,Vector{UInt8}}[]
        local comp(g, ts; optimize::Bool = true) = (b = UInt8[length(recorded)]; push!(recorded, (WVO._key(ts) * (optimize ? "" : " unoptimized"), b)); b)
        local mine = WV.bind(s, (Int64(1),), comp; f)
        @test length(mine) == 2 && length(recorded) == 4 && mine[2].native === want
        local q = copy(recorded)
        local pop(key; optimize::Bool = true) = (r = popfirst!(q); r[1] == key * (optimize ? "" : " unoptimized") || error("key"); r[2])
        local theirs = WV.bind(s, a.args, pop; a)
        @test isempty(q) && [(c.args, c.entry) for c in first(WV.plan(mine))] == [(c.args, c.entry) for c in first(WV.plan(theirs))]
        @test theirs[1].native == (kind === :throws ? WVO.Throws(DivideError) : WV.ReturnsAny()) && theirs[2].native === want
        # the reader's leaf decides: its type native's passes; another type, or a module that returns, is wrong
        local cs, (ps, dec) = theirs, WV.plan(theirs)
        local own = kind === :throws ? "exc x" : "ret void - 0"
        local ok = kind === :throws ? "ret i32 00000001 0" : "ret i32 00000001 0"
        local bad = kind === :throws ? "ret i32 00000002 0" : "ret i32 00000000 0"
        local judged(lines) = WV.case_outcome(WV.verdicts(cs, ps, dec, Any[WV.read_raw(l) for l in lines]))
        @test judged([own, own, ok, ok])[1] === :passed
        @test judged([own, own, bad, bad])[1] === :wrong
        # a reader WasmTarget rejects is the port's: unported, never wrong
        local q2 = copy(recorded)
        local pop2(key; optimize::Bool = true) = (r = popfirst!(q2); length(q2) < 2 ? throw(WV.ReaderRejected("unported: the dart definition X")) : r[2])
        local rej = WV.bind(s, a.args, pop2; a)
        @test rej[2].gap === :unported && WV.case_outcome(WV.verdicts(rej, WV.plan(rej)..., Any[WV.read_raw(own), WV.read_raw(own)]))[1] === :unported
    end
    # the shape record names the type, and reads back
    local a = WVO.answer_of("", _v_thr, (Int64(1),))
    local rec = "shape\tg/t\t$(WVO._b64(a.label))\t-\t-\t1\t$(WVO._b64(a.key))\t$(WVO._b64(a.rkey))\t-\tthrows,$(WVO._b64(WVO.type_path(DivideError)))"
    local back = WVR.read_shapes([rec])["g/t"]
    @test back isa WVR.Shape && back.native_kind === :throws && back.native_tpath == WVO.type_path(DivideError)
    @test WVR.read_shapes([replace(rec, "throws," => "bits,")])["g/t"] isa String
    # a case's outcome from its facts': wrong over errored over unported over judge-gap
    local R(o) = WV.RunResult("x", o, "why")
    @test WV.case_outcome([R(:passed), R(WV.JUDGE_GAP), R(:unported)])[1] === :unported &&
          WV.case_outcome([R(:errored), R(:wrong)])[1] === :wrong && WV.case_outcome([R(:passed), R(WV.JUDGE_GAP)])[1] === WV.JUDGE_GAP &&
          WV.case_outcome(WV.RunResult[])[1] === :errored && WV.case_outcome([R(:passed)]) == (:passed, "")
end

# spec v20 F1's shapes and the values a miscompiled F could throw: the judge's one list (test/throw_shapes.jl)
isdefined(Main, :_F1_SHAPES) || Base.include(Main, joinpath(@__DIR__, "..", "throw_shapes.jl"))
_f1_resolve(x) = x isa GlobalRef ? getfield(x.mod, x.name) : x isa QuoteNode ? x.value : x
_f1_uses(s) = s isa Expr ? s.args : s isa Core.PhiNode ? Any[s.values[i] for i in eachindex(s.values) if isassigned(s.values, i)] :
              s isa Core.PiNode ? Any[s.val] : Any[]
_f1_isas(ir, from) = [(_f1_resolve(s.args[3]), ir.stmts[s.args[2].id][:type]) for i in 1:length(ir.stmts)
                      for s in (ir.stmts[i][:stmt],) if s isa Expr && s.head === :call && length(s.args) == 3 &&
                      _f1_resolve(s.args[1]) === Core.isa && s.args[2] isa Core.SSAValue && s.args[2].id in from]
# the reader's own optimized IR: the statements calling F (a call-site @noinline keeps a real call), and every `isa`
# reachable from the caught value, as (its type argument, its operand's inferred type)
function _f1_ir(R, args)
    local ir = Base.code_ircode(R, Tuple{map(typeof, args)...})[1][1]
    local F = typeof(R).parameters[1]
    local calls = [i for i in 1:length(ir.stmts) if (s = ir.stmts[i][:stmt]; s isa Expr && s.head === :invoke &&
                   _f1_resolve(s.args[2]) === F)]
    local reach = Set{Int}()
    for _ in 1:2, i in 1:length(ir.stmts)   # twice: a φ's value may come from a later block
        local s = ir.stmts[i][:stmt]
        (s isa Expr && s.head === :the_exception || any(u -> u isa Core.SSAValue && u.id in reach, _f1_uses(s))) && push!(reach, i)
    end
    return ir, calls, _f1_isas(ir, reach)
end
# the reader's own IR run (an OpaqueClosure), F's one call replaced by `stmt`, every other statement and type kept
function _f1_run(R, args, stmt)
    local ir, calls, _ = _f1_ir(R, args)
    ir.stmts[only(calls)][:stmt] = stmt
    ir.argtypes[1] = Tuple{}
    return Core.OpaqueClosure(ir; do_compile = true)(args...)
end
_f1_throw(v) = Expr(:call, GlobalRef(Core, :throw), QuoteNode(v))

@testset "a throw reader answers by the caught value's runtime type: its IR run with F's throw replaced (spec v20 F1)" begin
    for (F, T, args) in _F1_SHAPES
        local R = WV.Catches{F,T}()
        local ir, calls, isas = _f1_ir(R, args)
        local at = "$(nameof(F)) read as $T"
        # F is called once, across a real call; every `isa` on the caught value is T's, on a value inferred Any
        @test (at, length(calls)) == (at, 1)
        @test (at, !isempty(isas) && all(((t, ty),) -> t === T && ty === Any, isas)) == (at, true)
        length(calls) == 1 || continue
        @test (at, R(args...)) == (at, Int32(1))   # native: F as written
        local right = _F1_THROWN[findfirst(v -> v isa T, _F1_THROWN)]
        local other = _F1_THROWN[findfirst(v -> !(v isa T), _F1_THROWN)]   # an exception, unless T is Exception
        local sibling = _F1_THROWN[findfirst(v -> v isa supertype(T) && !(v isa T), _F1_THROWN)]
        @test (at, _f1_run(R, args, _f1_throw(right))) == (at, Int32(1))
        local nonexc = _F1_THROWN[findlast(v -> !(v isa Exception) && !(v isa T), _F1_THROWN)]
        for v in (other, sibling, nonexc)   # another type, T's supertype's other subtype, a value no exception
            @test (at, typeof(v), _f1_run(R, args, _f1_throw(v))) == (at, typeof(v), Int32(2))
        end
        # a normal return answers 0; after an F inferred always to throw the next statement is `unreachable`, a trap
        if ir.stmts[calls[1]][:type] === Union{}
            @test (at, ir.stmts[calls[1] + 1][:stmt]) == (at, Core.ReturnNode())
        else
            @test (at, _f1_run(R, args, nothing)) == (at, Int32(0))
        end
    end
    # the singleton reader reads the value F's own compiled body returns, across a real call, by its runtime type: its
    # IR run with F's call replaced by another singleton reads false, by T's own true
    for (F, T, other) in ((_v_none, Nothing, missing), (_f1_s2, _F1S1, _F1S2()), (_f1_s2, _F1S2, _F1S1()))
        local I = WV.IsA{F,T}()
        local ir, calls, _ = _f1_ir(I, (Int64(1),))
        local isas = _f1_isas(ir, Set(1:length(ir.stmts)))
        @test (F, T, length(calls), isas) == (F, T, 1, [(T, Any)])
        local ops = [s.args[3] for i in 1:length(ir.stmts) for s in (ir.stmts[i][:stmt],) if s isa Expr && s.head === :call &&
                     _f1_resolve(s.args[1]) === Core.compilerbarrier]
        @test ops == [Core.SSAValue(calls[1])]   # the barrier reads F's call itself
        @test (F, T, _f1_run(I, (Int64(1),), QuoteNode(other))) == (F, T, false)
        @test (F, T, _f1_run(I, (Int64(1),), QuoteNode(T.instance))) == (F, T, true)
    end
    # the accepted risk (dev/climb/HILL.md RISKS): where Julia infers F's result one constant, every use of it is that
    # constant, the reader's barrier included; F is still called, so the reader reads that F returned
    local ir, calls, _ = _f1_ir(WV.IsA{_f1_s1,_F1S1}(), (Int64(1),))
    @test length(calls) == 1 && ir.stmts[calls[1]][:type] === Core.Const(_F1S1())
end

# the pick's generator before hold 5cf92f1ddb, verbatim: one ternary per leaf, nested as deep as the leaves
@generated function _v_pick_nest(x, ::Val{P}, ::Type{T}, k::Int64) where {P,T}
    local at(p) = :($(foldl(WV._step_ex, p; init = :x))::$T)
    local ex = at(P[end])
    for i in length(P)-1:-1:1
        ex = :(k == $i ? $(at(P[i])) : $ex)
    end
    return ex
end
_v_leaves(x) = Tuple(WVO._leaves(x))
# a statement with each global it names replaced by the binding's value (the nest above names Main's `getfield`, the
# pick WTVerdict's: one builtin)
_v_resolved(x) = x isa GlobalRef ? getglobal(x.mod, x.name) : x isa Expr ? Expr(x.head, map(_v_resolved, x.args)...) : x
# a reader's leaf judged as the verdict judges it: the read value's wire bits against native's leaf
_v_read(native, read) = (w = WV.wire_bits(read); _v_judge(native, "ret $(w[1]) $(WV._hexbits(w[1], w[2])) 0.1").outcome)

@testset "a reader picks its leaf by a flat block of tests: the nest's IR, at any number of leaves (hold 5cf92f1ddb)" begin
    # the same compiled path: the flat block's IR is the nest's, statement for statement, at a tuple and a vector of leaves
    for x in ((Int64(7), Int64(8), (Int64(9), Int64(10))), (Int64(7), collect(Int64, 101:135)))
        local P, sig = _v_leaves(x), (typeof(x), Val{_v_leaves(x)}, Type{Int64}, Int64)
        local flat, nest = only(Base.code_ircode(WV._pick, sig)).first, only(Base.code_ircode(_v_pick_nest, sig)).first
        @test length(P) > 1 && map(_v_resolved, flat.stmts.stmt) == map(_v_resolved, nest.stmts.stmt) && flat.stmts.type == nest.stmts.type &&
              [b.stmts for b in flat.cfg.blocks] == [b.stmts for b in nest.cfg.blocks]
    end
    # 10,002 leaves (dart_set_literals' big sets read 10,004 and 78,890): the flat block lowers, where the nest ran
    # flisp's lowering out of GC handles, its generator yielding nothing and the reader inferring Any
    local big = Tuple(((:ix, i),) for i in 1:10_002)
    @test length(only(Base.code_lowered(WV._pick, (Vector{Int64}, Val{big}, Type{Int64}, Int64))).code) > 10_002
    @test_throws ErrorException Base.code_lowered(_v_pick_nest, (Vector{Int64}, Val{big}, Type{Int64}, Int64))
    # every k picks its own leaf; a value wrong at the first, a middle and the last leaf reads wrong there, never passed
    local good = (Int64(7), collect(Int64, 101:135))
    local P = _v_leaves(good)
    local n = length(P)
    local leaf(v, k) = foldl(WVO._step, P[k]; init = v)
    @test all(k -> WV._pick(good, Val(P), Int64, Int64(k)) === leaf(good, k), 1:n)
    local bad = (Int64(8), [i == 17 || i == 35 ? Int64(0) : v for (i, v) in enumerate(good[2])])   # leaves 1, 19, 37
    for k in (1, (n + 1) ÷ 2, n)
        @test (k, _v_read(leaf(good, k), WV._pick(good, Val(P), Int64, Int64(k)))) == (k, :passed)
        @test (k, _v_read(leaf(good, k), WV._pick(bad, Val(P), Int64, Int64(k)))) == (k, :wrong)
    end
    @test all(k -> WV._pick(bad, Val(P), Int64, Int64(k)) === leaf(good, k), setdiff(1:n, (1, (n + 1) ÷ 2, n)))
end

# a value of exactly n Int64 leaves: an Int64 and a vector of n - 2 (its length a leaf too)
_v_n_leaves(n) = (Int64(7), collect(Int64, 1:n-2))
_v_2500(x::Int64) = _v_n_leaves(2_500)
_v_10000(x::Int64) = _v_n_leaves(10_000)
_v_ragged(x::Int64) = (["ab", "", "cdé"], [[x, Int64(2)], Int64[], [Int64(3)]], (x, "é"))
# the one binding run both ways on an answer (the compiling side from its shape, the verdict popping what it recorded):
# (the compiling side's cases, the verdict's, how many reader compiles the compiling side made)
function _v_bind_both(f, a)
    local s = WVR.Shape(a)
    local readers, recorded = Ref(0), Tuple{String,Vector{UInt8}}[]
    local comp(g, ts; optimize::Bool = true) = (g isa WV.Leaves && (readers[] += 1);
        b = UInt8[length(recorded) % 256, length(recorded) ÷ 256]; push!(recorded, (WVO._key(ts) * (optimize ? "" : " unoptimized"), b)); b)
    local mine = WV.bind(s, a.args, comp; f)
    local q = copy(recorded)
    local pop(key; optimize::Bool = true) = (r = popfirst!(q); r[1] == key * (optimize ? "" : " unoptimized") || error("key"); r[2])
    local theirs = WV.bind(s, a.args, pop; a)
    @test isempty(q) && [(c.label, c.args) for c in mine] == [(c.label, c.args) for c in theirs]
    @test [(c.args, c.entry) for c in first(WV.plan(mine))] == [(c.args, c.entry) for c in first(WV.plan(theirs))]
    return mine, theirs, readers[]
end
# every leaf of answer `a` as the verdict judges it when the modules' run of its readers reads value `v`: each reader run
# natively (its own pick, the module's stand-in) at the index its call passes, an exception where native answers a value
# read as the module's exception; {label => outcome}
function _v_outcomes(a, v)
    local out = Dict{String,Symbol}()
    for g in a.groups
        local ix, T = WV._reader_index(g.paths), WVR.resolve_type_path(g.tpath)
        for (i, p) in enumerate(g.paths)
            local got = try
                WV._pick(v, Val(ix.templates), T, ix.ks[i])
            catch e
                e isa TypeError || rethrow()
                out[string(p)] = _v_judge(g.leaves[i], "exc $(typeof(e))").outcome; continue
            end
            out[string(p)] = _v_read(g.leaves[i], got)
        end
    end
    return out
end

@testset "a group of any number of leaves is one reader, read in full, its size the answer's structure (LEAVES_MAX gone)" begin
    local lowered = Int[]
    for (f, n) in ((_v_2500, 2_500), (_v_10000, 10_000))
        local a = WVO.answer_of("", f, (Int64(1),))
        @test (n, only(length(g.paths) for g in a.groups)) == (n, n)
        local mine, theirs, readers = _v_bind_both(f, a)
        # one reader (both modules), every leaf a case of it, each a call of its own index
        @test readers == 2 && length(theirs) == 1 + n && all(c -> isempty(c.unread), theirs)
        @test allunique(c.args for c in theirs[2:end])
        # its templates: the Int64, the vector's length, its elements at a run-time index; the same code at any count
        local ix = WV._reader_index(only(a.groups).paths)
        @test ix.templates == ((1,), (2, :len), (2, (:ix, n - 2, :run))) && ix.ks == 1:n
        push!(lowered, length(only(Base.code_lowered(WV._pick, (typeof(f(1)), Val{ix.templates}, Type{Int64}, Int64))).code))
        # the verdict on every call: each reader call answering what the reader reads of the value, a module's run of it;
        # the right value passes, one leaf wrong in the middle is wrong at that leaf alone, named by its path
        local ps, dec = WV.plan(theirs)
        local wire(v) = Any[WV.read_raw(c.case == 1 ? "ret ref - 0" :
                            "ret i64 $(WV._hexbits(:i64, WV.wire_bits(WV._pick(v, Val(ix.templates), Int64, last(theirs[c.case].args)))[2])) 0")
                            for c in ps]
        @test length(ps) == 2 + 2n && WV.case_outcome(WV.verdicts(theirs, ps, dec, wire(f(1)))) == (:passed, "")
        # the own module's calls fresh, each leaf's kept (the reader's instance runs F once), the reader's calls of its
        # module for every leaf and then of its wasm-opt'd module for every leaf, so a kept call follows its module's
        @test [c.entry for c in ps] == ["", "", fill("keep:-", 2n)...] && [c.opt for c in ps] == [false; true; fill(false, n); fill(true, n)]
        local bad = (Int64(7), [i == n ÷ 2 ? Int64(-1) : v for (i, v) in enumerate(f(1)[2])])
        local r = WV.verdicts(theirs, ps, dec, wire(bad))
        @test [(x.label, x.outcome) for x in r if !x.ok] == [("(2, (:ix, $(n ÷ 2)))", :wrong)]
        @test occursin("answers -1, native Julia $(n ÷ 2)", only(x.why for x in r if !x.ok))
    end
    @test lowered[1] == lowered[2]
    # ragged nests: Strings of other lengths, an empty one, vectors of vectors; each leaf its own index, read as native's
    local a = WVO.answer_of("", _v_ragged, (Int64(1),))
    for g in a.groups
        local ix, T = WV._reader_index(g.paths), WVR.resolve_type_path(g.tpath)
        @test (g.tpath, allunique(ix.ks)) == (g.tpath, true)
        @test (g.tpath, [WV._pick(_v_ragged(1), Val(ix.templates), T, k) for k in ix.ks]) == (g.tpath, g.leaves)
    end
    @test all(==(:passed), values(_v_outcomes(a, _v_ragged(1))))
    local o = _v_outcomes(a, (["ab", "", "cdè"], [[Int64(1), Int64(5)], Int64[], [Int64(3)]], (Int64(1), "é")))
    @test sort([p for (p, x) in o if x !== :passed]) == ["(1, (:ix, 3), (:cu, 4))", "(2, (:ix, 1), (:ix, 2))"]
    local mine, theirs, readers = _v_bind_both(_v_ragged, a)
    @test readers == 2 * length(a.groups) && all(c -> isempty(c.unread), theirs)
    # the one limit, the wire's: indices whose ranges multiply past an Int64 are no reader, judge-gap, named
    @test WV._reader_index(Tuple[((:ix, 2^31), (:ix, 2^31), (:ix, 4))]) === nothing
    local s = WVR.Shape("w", (), (), 1, a.key, a.rkey, true,
                        [WVR.ShapeGroup(WVO.type_path(Int64), :bits, false, Tuple[((:ix, 2^31), (:ix, 2^31), (:ix, 4))])])
    local comp(g, ts; optimize::Bool = true) = (g isa WV.Leaves && error("a reader compiled"); UInt8[optimize])
    local cs = WV.bind(s, (Int64(1),), comp; f = _v_ragged)
    @test length(cs) == 2 && cs[2].gap === WV.JUDGE_GAP && isempty(cs[2].bytes) &&
          occursin("cannot address the 1 leaves of Int64", cs[2].unread)
end

# a NamedTuple answer: its values leaf by leaf, each a tuple's field, and its names in each value's path
_v_nt(x::Int64) = (x, 2, (a = x + 2, b = x + 3), [(c = true, d = "é")], (e = (f = Int64(9),),))
_v_nt_vals(x::Int64) = (x, 2, (a = x + 2, b = x + 4), [(c = true, d = "é")], (e = (f = Int64(9),),))
_v_nt_names(x::Int64) = (x, 2, (b = x + 2, a = x + 3), [(c = true, d = "é")], (e = (f = Int64(9),),))
_v_nt_inner(x::Int64) = (x, 2, (a = x + 2, b = x + 3), [(c = true, d = "é")], (e = (g = Int64(9),),))
_v_nt_top(x::Int64) = (a = x, b = (c = x > 0,))
@testset "a NamedTuple: a tuple of its values, each a leaf of its own kind, and its names, compared as its type" begin
    local a = WVO.answer_of("", _v_nt, (Int64(1),))
    local paths = [p for g in a.groups for p in g.paths]
    @test a.aggregate && (3, (1, (:a, :b))) in paths && (3, (2, (:a, :b))) in paths && (5, (1, (:e,)), (1, (:f,))) in paths &&
          (4, (:ix, 1), (1, (:c, :d))) in paths && (4, (:ix, 1), (2, (:c, :d)), (:cu, 2)) in paths
    @test [g.leaves[findfirst(==(p), g.paths)] for p in ((3, (1, (:a, :b))), (3, (2, (:a, :b))), (5, (1, (:e,)), (1, (:f,))))
           for g in a.groups if p in g.paths] == Any[3, 4, 9]
    # the store's records and the shape read back, names and all
    local back = WVR.read_answers(WVO.answer_lines("g/n", a))["g/n"]
    @test back isa WVO.Answer && [(g.tpath, g.paths, g.leaves) for g in back.groups] == [(g.tpath, g.paths, g.leaves) for g in a.groups]
    local s = WVR.Shape(a)
    local bs = WVR.read_shapes(WVR.shape_lines("g/n", s))["g/n"]
    @test bs isa WVR.Shape && [(g.tpath, g.kind, g.paths) for g in bs.groups] == [(g.tpath, g.kind, g.paths) for g in s.groups]
    @test WVR._path_read("i3,f2.$(WVO._b64("a")).$(WVO._b64("b"))") == (3, (2, (:a, :b)))
    @test_throws ErrorException WVR._path_read("f1")
    @test_throws ErrorException WVR._path_read("f3.$(WVO._b64("a"))")
    # one binding both ways, every leaf a case of a reader (none unread), labelled by its path
    local mine, theirs, readers = _v_bind_both(_v_nt, a)
    @test readers == 2 * length(a.groups) && all(c -> isempty(c.unread), theirs) &&
          "(3, (1, (:a, :b)))" in [c.label for c in theirs]
    # equal: every leaf passes; a value differing: that leaf alone wrong; other names (the same fields, swapped) or a
    # nested NamedTuple of another name: no value read, the module's exception where native answers, wrong
    @test all(==(:passed), values(_v_outcomes(a, _v_nt(1))))
    @test sort([p for (p, x) in _v_outcomes(a, _v_nt_vals(1)) if x !== :passed]) == ["(3, (2, (:a, :b)))"]
    local swapped = _v_outcomes(a, _v_nt_names(1))
    @test sort([p for (p, x) in swapped if x !== :passed]) == ["(3, (1, (:a, :b)))", "(3, (2, (:a, :b)))"] &&
          all(x -> x in (:passed, :wrong), values(swapped))
    @test sort([p for (p, x) in _v_outcomes(a, _v_nt_inner(1)) if x !== :passed]) == ["(5, (1, (:e,)), (1, (:f,)))"]
    # Julia folds a right name's assertion away: the reader of a NamedTuple field is a tuple's getfield
    local g = a.groups[findfirst(g -> (3, (1, (:a, :b))) in g.paths, a.groups)]
    local ir = only(Base.code_typed(WV._pick, (typeof(_v_nt(1)), Val{WV._reader_index(g.paths).templates}, Type{Int64}, Int64))).first
    @test !any(st -> st isa Expr && st.head === :call && any(x -> x === Core.typeassert || x == GlobalRef(Core, :typeassert), st.args), ir.code)
    # a NamedTuple answer itself is read as a tuple's is: its own module a non-null reference, then its leaves
    local t = WVO.answer_of("", _v_nt_top, (Int64(1),))
    @test t.aggregate && [p for g in t.groups for p in g.paths] == [((1, (:a, :b)),), ((2, (:a, :b)), (1, (:c,)))]
    local _, tt, _ = _v_bind_both(_v_nt_top, t)
    @test tt[1].native === WV.ReturnsRef() && [c.native for c in tt[2:end]] == Any[1, true]
    @test all(==(:passed), values(_v_outcomes(t, _v_nt_top(1)))) &&
          sort([p for (p, x) in _v_outcomes(t, _v_nt_top(-1)) if x !== :passed]) == ["((1, (:a, :b)),)", "((2, (:a, :b)), (1, (:c,)))"]
end

@testset "a shape the runner cannot call or read is the judge's gap, never wrong (spec v18 P2)" begin
    @test WV.read_raw("gap no entry: the module exports the functions [f]") isa WV.Raw
    local g = _v_judge(Int64(1), "gap no entry: the module exports the functions [f]")
    @test g.outcome === WV.RUNNER_GAP && occursin("no entry", g.why)   # the architect's p1 case 5 read :wrong
    @test _v_judge(Int64(1), "err trap: unreachable").outcome === :wrong   # a trap where native answers: the module's
    @test _v_judge(Int64(1), "err the module does not compile: x").outcome === :errored   # no answer: never wrong
    @test WV.case_outcome([WV.RunResult("x", WV.RUNNER_GAP, "g"), WV.RunResult("y", WV.JUDGE_GAP, "j")])[1] === WV.RUNNER_GAP
    # the runner's child gets no src-test record variable (red round 15 4)
    isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
    withenv("WT_SRC_RECORDS" => "/x", "WT_SRC_CLAIMS" => "/y", "WT_PROGRESS" => "/z", "WT_OTHER" => "k") do
        local e = Main.WTChild.child_env()
        @test !any(k -> startswith(k, "WT_SRC_") || k == "WT_PROGRESS", keys(e)) && e["WT_OTHER"] == "k"
    end
end

@testset "the verdict process loads no runner" begin
    local vp = replace(joinpath(@__DIR__, "..", "verdict.jl"), '\\' => '/')
    local out = read(`$(Base.julia_cmd()) --startup-file=no -e "include(\"$vp\"); print(isdefined(Main, :WTRunner))"`, String)
    @test out == "false"
    @test !occursin("runner.jl\"", read(joinpath(@__DIR__, "..", "verdict.jl"), String))
    # nor does the test suite's run (spec v17 Y5): test/run_child.jl runs the runner in a child alone
    local cp = replace(joinpath(@__DIR__, "..", "run_child.jl"), '\\' => '/')
    local child = read(`$(Base.julia_cmd()) --startup-file=no -e "include(\"$cp\"); print(isdefined(Main, :WTRunner))"`, String)
    @test child == "false"
end

# a scalar answer whose case Julia infers a type that is not concrete: its own module returns a reference to the value
# (ci.rettype's), read by Value, typeasserted to native's type (the lead's ruling, 2026-11-15: one_type_reader's
# box_write_* cases read `wrong` by the reference alone). The binding decides from the case's own module, read as the
# runner reads it to call it (export_result), so the compiling process and the verdict decide alike
_vw_uleb(n) = (out = UInt8[]; while true; x = UInt8(n & 0x7f); n >>= 7; n == 0 ? (push!(out, x); break) : push!(out, x | 0x80); end; out)
_vw_sec(id, body) = UInt8[UInt8(id); _vw_uleb(length(body)); body]
_vw_mod(secs...) = UInt8[0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00, reduce(vcat, secs)...]
_vw_export(i) = _vw_sec(7, UInt8[0x01, 0x01, UInt8('f'), 0x00, UInt8(i)])
_v_box_any(n::Int64) = (x = n; w = @noinline(y -> (x = y; nothing)); w(n + 1); x)
_v_box_i32(n::Int64) = (x = Any[Int32(n + 4)]; x[1])
@testset "a value behind a reference: read by Value, typeasserted to native's type, where the own module returns a reference" begin
    local i64 = _vw_mod(_vw_sec(1, UInt8[0x01, 0x60, 0x01, 0x7e, 0x01, 0x7e]), _vw_sec(3, UInt8[0x01, 0x00]), _vw_export(0))
    local any = _vw_mod(_vw_sec(1, UInt8[0x01, 0x60, 0x01, 0x7e, 0x01, 0x6e]), _vw_sec(3, UInt8[0x01, 0x00]), _vw_export(0))
    local rec = _vw_mod(_vw_sec(1, UInt8[0x01, 0x4e, 0x02, 0x5f, 0x01, 0x7e, 0x01, 0x60, 0x01, 0x7e, 0x01, 0x63, 0x00]),
                        _vw_sec(3, UInt8[0x01, 0x01]), _vw_export(0))
    local imp = _vw_mod(_vw_sec(1, UInt8[0x02, 0x60, 0x00, 0x00, 0x60, 0x01, 0x7e, 0x01, 0x7e]),
                        _vw_sec(2, UInt8[0x01, 0x01, UInt8('m'), 0x01, UInt8('f'), 0x00, 0x00]), _vw_sec(3, UInt8[0x01, 0x01]), _vw_export(1))
    local void = _vw_mod(_vw_sec(1, UInt8[0x01, 0x60, 0x00, 0x00]), _vw_sec(3, UInt8[0x01, 0x00]), _vw_export(0))
    @test [WV.export_result(b) for b in (i64, any, rec, imp, void)] == [:i64, :ref, :ref, :i64, :void]
    @test_throws ArgumentError WV.export_result(UInt8[0x01, 0x02])
    # a scalar answer's shape names its type, and reads back
    local a = WVO.answer_of("", _v_box_any, (Int64(3),))
    local s = WVR.Shape(a)
    @test a.native === Int64(4) && s.native_kind === :value && s.native_tpath == WVO.type_path(Int64)
    local text = ["shape\tg/v\t$(WVO._b64(a.label))\t-\t-\t1\t$(WVO._b64(a.key))\t$(WVO._b64(a.rkey))\t-\tvalue,$(WVO._b64(s.native_tpath))"]
    local back = WVR.read_shapes(text)["g/v"]
    @test back isa WVR.Shape && (back.native_kind, back.native_tpath) == (:value, s.native_tpath)
    # the binding: a reference result takes Value (the own modules read as a non-null reference); a leaf result binds as
    # before (one case, native's own); both sides alike, the verdict popping what the compiling side recorded
    for (own, labels, natives) in ((any, ["(own module)", "(its value)"], Any[WV.ReturnsRef(), 4]), (i64, [""], Any[4]))
        local recorded = Tuple{String,Vector{UInt8}}[]
        local comp(f, ts; optimize::Bool = true) = (b = isempty(recorded) || f isa typeof(_v_box_any) ? own : UInt8[0x09, length(recorded)];
                                                    push!(recorded, (WVO._key(ts) * (optimize ? "" : " unoptimized"), b)); b)
        local mine = WV.bind(s, (Int64(3),), comp; f = _v_box_any)
        local q = copy(recorded)
        local pop(key; optimize::Bool = true) = (r = popfirst!(q); r[1] == key * (optimize ? "" : " unoptimized") || error("key"); r[2])
        local theirs = WV.bind(s, a.args, pop; a)
        @test isempty(q) && [c.label for c in theirs] == [c.label for c in mine] == labels && [c.native for c in theirs] == natives
    end
    # Value reads the value by native's run-time type, and refuses another class: Int32 7 is no Int64, never a pass
    @test WV.Value{_v_box_any,Int64}()(Int64(3)) === Int64(4)
    @test_throws TypeError WV.Value{_v_box_i32,Int64}()(Int64(3))
end
