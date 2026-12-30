# Core.setfield! on a receiver Julia's inference left abstract (a field selector's setter, src/dispatch_table.jl) of a
# value whose Julia type is not the target class's declared field type: Julia's jl_f_setfield checks the value against
# the object's own field type and raises TypeError (julia/src/builtins.c jl_f_setfield, jl_type_error_rt), never
# storing it. Two classes whose fields share a wasm type (an Int64 field and a UInt64 field, each i64) are where a
# store could take the bits unchecked. Each answer is native Julia's.
module SetfieldAbstractTest
using Test, WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))

module SetCases
abstract type AB end
mutable struct S1 <: AB; f::Int64; end
mutable struct S2 <: AB; f::UInt64; end
@noinline pick(k::Int64)::AB = k > 0 ? S1(1) : S2(UInt64(2))
# k > 0: an Int64 into S1's Int64 field (stored); k <= 0: an Int64 into S2's UInt64 field (natively a TypeError)
function store(k::Int64, v::Int64)::Int64
    local x = pick(k)
    try
        Core.setfield!(x, :f, v)
    catch e
        return e isa TypeError ? -1 : -2
    end
    return x isa S1 ? x.f : reinterpret(Int64, (x::S2).f)
end
end

const SC = SetCases

@testset "setfield! on an abstract receiver checks the value against each class's field type" begin
    @test SC.store(1, 7) == 7 && SC.store(-1, 7) == -1
    local both(f, a) = Main.WTVerdict._modules(WasmTarget.compile, f, a)
    local (plain, opt) = both(SC.store, (Int64(1), Int64(7)))
    local cases = [Main.WTChild.RunCase("setfield_abstract/store$a", plain, a, Main.WTChild.native_answer(SC.store, a); optimized = opt)
                   for a in ((Int64(1), Int64(7)), (Int64(-1), Int64(7)))]
    for r in Main.WTChild.run_cases(cases)
        @test r.ok || (@info r.label r.why; false)
    end
end

# a write no class takes, one through a value that may be nothing, and one of a value of any number (n of 1 to 5)
module Refused
struct A; score::Int64; end
struct B; score::Int64; end
mutable struct Fixed; const score::Int64; end
mutable struct Label; text::String; end
mutable struct Num; n::Int64; end
abstract type Counter end
mutable struct CounterA <: Counter; count::Int64; end
mutable struct CounterB <: Counter; count::Int64; end
const REALS = Real[1, 2.5, Int32(3), Int16(4), Int8(5)]
const MIXED = Any[1, 2.5, "a", :b, Int8(5)]
attempt(f) = try; string(f()); catch e; sprint(showerror, e); end
@noinline counter(n::Int64)::Counter = n < 3 ? CounterA(0) : CounterB(0)
@noinline label(n::Int64) = n == 1 ? nothing : Label("a")
@noinline num(n::Int64) = n == 1 ? nothing : Num(4)
@noinline text(n::Int64) = isodd(n) ? n : "bc"
held(c::Counter) = c isa CounterA ? c.count : c isa CounterB ? c.count : -1
s1(n::Int64) = (x = n > 2 ? A(n) : B(n); attempt(() -> setfield!(x, :score, 3)))
s2(n::Int64) = (x = n > 2 ? A(n) : Fixed(n); attempt(() -> x.score = 3))
s3(n::Int64) = (x = n > 2 ? A(n) : Fixed(n); attempt(() -> setfield!(x, :nope, 3)))
s4(n::Int64) = (x = label(n); v = text(n); string(try; setfield!(x, :text, v); 1; catch e; e isa TypeError ? 2 : e isa ErrorException ? 3 : 4; end, x isa Label ? x.text : "none"))
s5(n::Int64) = (x = num(n); v = text(n); string(try; setfield!(x, :n, v); 1; catch e; e isa TypeError ? 2 : e isa ErrorException ? 3 : 4; end, x isa Num ? x.n : 0))
s6(n::Int64) = (c = counter(n); v = REALS[n]; string(attempt(() -> setfield!(c, :count, v)), held(c)))
s7(n::Int64) = (c = counter(n); v = MIXED[n]; string(attempt(() -> setfield!(c, :count, v)), held(c)))
end
# the value of a write that was checked is the one given
module Written
import ..Refused: REALS
mutable struct Box; x::Int64; end
b1(n::Int64) = (b = Box(0); r = try; setfield!(b, :x, REALS[n]); catch e; e isa TypeError ? :type : :other; end; string(r, b.x))
b2(n::Int64) = (b = Box(0); r = try; setfield!(b, 1, REALS[n]); catch; nothing; end; string(r isa Int64, b.x))
end
# fields of several types that WebAssembly holds in one form, and a value of a type only run time knows
module Forms
import ..Refused: attempt
abstract type Tagged end
mutable struct T1 <: Tagged; tag_held::Int64; end
mutable struct T2 <: Tagged; tag_held::UInt64; end
mutable struct T3 <: Tagged; tag_held::Int64; end
mutable struct T4 <: Tagged; tag_held::UInt64; end
mutable struct T5 <: Tagged; tag_held::Int64; end
kept(t::Tagged)::String = t isa T1 ? string(t.tag_held) : t isa T2 ? string(t.tag_held) : t isa T3 ? string(t.tag_held) : t isa T4 ? string(t.tag_held) : string((t::T5).tag_held)
made(n::Int64)::Tagged = n == 1 ? T1(1) : n == 2 ? T2(2) : n == 3 ? T3(3) : n == 4 ? T4(4) : T5(5)
const VALUES = Integer[Int64(-10), UInt64(20), Int32(3), typemax(UInt64), Int64(9)]
w1(n::Int64) = (t = made(n); v = VALUES[n]; string(attempt(() -> setfield!(t, :tag_held, v)), kept(t)))
w3(n::Int64) = (t = made(n); v = n > 2 ? Int64(n) : UInt64(n); string(attempt(() -> setfield!(t, :tag_held, v)), kept(t)))
# a value of no field's type, of one type and of several
w4(n::Int64) = (t = made(n); v = n * 1.5; string(attempt(() -> setfield!(t, :tag_held, v)), kept(t)))
w5(n::Int64) = (t = made(n); v = string(n); string(attempt(() -> setfield!(t, :tag_held, v)), kept(t)))
w6(n::Int64) = (t = made(n); v = n > 2 ? 1.5 : nothing; string(attempt(() -> setfield!(t, :tag_held, v)), kept(t)))
w2(n::Int64) = (t = made(n); v = VALUES[6-n]; r = try; string(setfield!(t, :tag_held, v)); catch e; string(e isa TypeError); end; string(r, kept(t)))
end
# an array's element written past convert, by Julia's own memoryrefset! (julia/src/codegen.cpp:3956)
module Elements
import ..Refused: attempt, REALS
struct Held; x::Int64; end
@noinline maybe(n::Int64) = n == 1 ? nothing : "world"
@noinline either(n::Int64) = n == 1 ? [1] : "world"
@noinline held(n::Int64) = n == 1 ? nothing : Held(n)
m1(n::Int64) = (m = Memory{String}(undef, 1); m[1] = "hello"; v = maybe(n); string(attempt(() -> Core.memoryrefset!(memoryref(m), v, :not_atomic, true)), isassigned(m, 1), m[1]))
m2(n::Int64) = (m = Memory{String}(undef, 1); m[1] = "hello"; v = either(n); string(attempt(() -> Core.memoryrefset!(memoryref(m), v, :not_atomic, true)), m[1]))
m3(n::Int64) = (m = Memory{Int64}(undef, 1); m[1] = 0; v = REALS[n]; string(attempt(() -> Core.memoryrefset!(memoryref(m), v, :not_atomic, true)), m[1]))
m4(n::Int64) = (m = Memory{Held}(undef, 1); m[1] = Held(0); v = held(n); attempt(() -> Core.memoryrefset!(memoryref(m), v, :not_atomic, true)); string(m[1].x))
m5(n::Int64) = (m = Memory{String}(undef, 0); v = maybe(n); string(try; Core.memoryrefset!(memoryref(m), v, :not_atomic, true); catch e; nameof(typeof(e)); end))
end
@testset "writes that Julia refuses as they run, as native Julia" begin
    texts_match(Refused; inputs = 1:5)
    texts_match(Written; inputs = 1:5)
    texts_match(Forms; inputs = 1:5)
    texts_match(Elements; inputs = 1:5)
end

end # module
