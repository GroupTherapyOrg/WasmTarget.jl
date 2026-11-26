# A field read on a receiver Julia left abstract goes through the field's selector (src/dispatch_table.jl), whose
# signature is each parameter's and the return's upper bound across the targets (dart2wasm/lib/dispatch_table.dart:118
# SelectorInfo._computeSignature). Where the targets' field types have different wasm types, dart's _upperBound
# (dispatch_table.dart:239) boxes a primitive in its boxed class's struct; a Julia primitive is boxed in its own
# class's box, the class the target's field type is, and the getter boxes the field there (ImplicitFieldAccessor).
# Each read's answer is native Julia's, compared in both modules. A setter's value boxed the same way rejects,
# located: Julia checks the value against each target's own field type (julia/src/builtins.c:1073 jl_f_setfield).
module FieldSelectorBoxingTest
using Test, WasmTarget
const W = WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))

module BoxCases
abstract type Held end
# one field name, four wasm types: i64, f64, i32 and a reference (an Int32 boxed in Any)
struct IntHeld <: Held; bval::Int64; end
struct FloatHeld <: Held; bval::Float64; end
struct FlagHeld <: Held; bval::Bool; end
struct AnyHeld <: Held; bval::Any; end
@noinline _held(x::Int64)::Held = x > 1 ? IntHeld(10x) : x == 1 ? FloatHeld(2.5) : x == 0 ? FlagHeld(true) : AnyHeld(Int32(x))
function read_bval(x::Int64)::Float64
    local v = getfield(_held(x), :bval)
    v isa Int64 && return Float64(v)
    v isa Float64 && return 2v
    v isa Bool && return v ? 7.0 : 8.0
    v isa Int32 && return Float64(v) - 0.5
    return -1.0
end
# two numeric field types alone: their boxes' nearest common struct
abstract type Num end
struct IntNum <: Num; nval::Int64; end
struct FloatNum <: Num; nval::Float64; end
@noinline _num(x::Int64)::Num = x > 0 ? IntNum(x) : FloatNum(x / 4)
read_nval(x::Int64)::Float64 = (local v = getfield(_num(x), :nval); v isa Int64 ? Float64(3v) : v::Float64)
# a setter of the same shape: Julia raises TypeError where the value is not the target's field type
abstract type Cell end
mutable struct IntCell <: Cell; cval::Int64; end
mutable struct FloatCell <: Cell; cval::Float64; end
@noinline _cell(x::Int64)::Cell = x > 0 ? IntCell(x) : FloatCell(0.5)
function set_cval(x::Int64)::Int64
    setfield!(_cell(x), :cval, x)
    return 1
end
end

const BC = BoxCases

@testset "a field selector's return boxes each primitive field in its own class's box" begin
    local cases = Main.WTChild.RunCase[]
    for (f, xs) in ((BC.read_bval, (2, 1, 0, -3)), (BC.read_nval, (5, -2)))
        local (p, o) = Main.WTVerdict._modules(WasmTarget.compile, f, (Int64(1),))
        for x in xs
            push!(cases, Main.WTChild.RunCase("field_selector_boxing/$(nameof(f))($x)", p, (Int64(x),), Main.WTChild.native_answer(f, (Int64(x),)); optimized = o))
        end
    end
    # native's answers: Int64's 20, Float64's 2.5 doubled, Bool's true, an Int32 held in Any; then Int64's and Float64's
    @test [c.native for c in cases] == [20.0, 5.0, 7.0, -3.5, 15.0, -0.5]
    for r in Main.WTChild.run_cases(cases)
        @test r.ok || (@info r.label r.why; false)
    end
end

@testset "a field selector's setter whose value would be boxed rejects, located (jl_f_setfield's check)" begin
    @test_throws TypeError BC.set_cval(Int64(0))
    local e = try; WasmTarget.compile(BC.set_cval, (Int64,)); nothing; catch x; x isa W.RejectionError ? x : rethrow(); end
    @test (e isa W.RejectionError && e.rejection isa W.Unquarantined &&
           occursin("the setter cval's value, boxed where its targets' field types", e.rejection.row) &&
           occursin("builtins.c:1073 jl_f_setfield", e.rejection.row)) || (@info "set_cval" (e === nothing ? "no rejection" : sprint(showerror, e)); false)
end
end
