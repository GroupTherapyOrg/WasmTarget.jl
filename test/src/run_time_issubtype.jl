# Julia's `<:` of two type values only run time knows (julia/src/builtins.c:572 jl_f_issubtype, src/intrinsics.jl's arm):
# each operand checked a type, then the runtime's subtype test, over the kinds dev/formal/TypeSubtype.tla models (a
# class's DataType with invariant parameters, a tuple type, Type{X}, a Union, Union{}, Any), each compared with the same
# function run natively. Tuples holding a Union (in a field, in a nested tuple, beside another field) against Unions of
# tuples are decided as Julia's walk decides them, by every choice of the left's Unions and some of the right's.
# Core.TypeofBottom, Union{}'s kind, is below Type{Union{}}, its supertype (subtype.c:1562 excludes it from the
# Type{Y} rule), and Type{Union{}} below it, Union{}'s kind.
module RunTimeIssubtypeTest
using Test, WasmTarget
const W = WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WTChild = Main.WTChild

module SubtypeCases
@noinline _rts_type(k::Int64) = k == 1 ? Int64 : k == 2 ? Real : k == 3 ? Vector{Int64} : k == 4 ? AbstractVector{Int64} :
    k == 5 ? AbstractVector{Real} : k == 6 ? Tuple{Int64,Int64} : k == 7 ? Tuple{Real,Real} : k == 8 ? Type{Int64} :
    k == 9 ? DataType : k == 10 ? Union{Int64,Float64} : k == 11 ? Union{} : k == 12 ? Any :
    k == 13 ? Tuple{Union{Int64,Float64}} : k == 14 ? Union{Tuple{Int64},Tuple{Float64}} :
    k == 15 ? Tuple{Tuple{Union{Int64,Float64}}} : k == 16 ? Union{Tuple{Tuple{Int64}},Tuple{Tuple{Float64}}} :
    k == 17 ? Tuple{Union{Int64,Float64},Int64} : k == 18 ? Union{Tuple{Int64,Int64},Tuple{Float64,Int64}} :
    k == 19 ? Union{Tuple{Int64},Tuple{Float64},Tuple{String}} : k == 20 ? Core.TypeofBottom : Type{Union{}}
# the bits of _rts_type(i) <: _rts_type(j) for every j, the row of i
function rts_row(i::Int64)::Int64
    local r = Int64(0)
    for j in 1:21
        r = r * 2 + Int64(_rts_type(i) <: _rts_type(j))
    end
    return r
end
# no `<:`: a sum, and a run-time isa (the runtime's _is_subtype, a root)
rts_plain(x::Int64)::Int64 = x + 1
rts_isa(x::Int64)::Int64 = Int64(x isa _rts_type(x))
# a value that is no type: TypeError naming <:
rts_not_type(x::Int64) = try; Int64((x > 0 ? (Int64 => 1) : Int64) <: Real); catch e; e isa TypeError ? Int64(-1) : Int64(-2); end
end
const SC = SubtypeCases

@testset "Julia's <: of two type values only run time knows, as native" begin
    local cases = WTChild.RunCase[]
    local (p, o) = Main.WTVerdict._modules(W.compile, SC.rts_row, (Int64(1),))
    for i in 1:21
        push!(cases, WTChild.RunCase("rts_row($i)", p, (Int64(i),), WTChild.native_answer(SC.rts_row, (Int64(i),)); optimized = o))
    end
    for x in (1, -1)
        push!(cases, WTChild.compiled_case("rts_not_type($x)", W.compile, SC.rts_not_type, (Int64(x),)))
    end
    for r in WTChild.run_cases(cases)
        @test (r.label => r.why) == (r.label => "")
    end
end

# jl_subtype and its union decisions are in a closed world where a statement calls the builtin <: (src/julia/subset.jl
# reached_runtime_ports), and in no other: a program with no run-time <: holds none of their classes
@testset "jl_subtype is in the closed world of a program that calls <:, in no other" begin
    local classes(f) = W.closed_world_classes(W.build_nir(W.check_subset(f, (Int64,), "run_time_issubtype", Base.get_world_counter()), "run_time_issubtype"), "run_time_issubtype")
    local held(f) = [T in classes(f) for T in (W.JlStEnv, W.JlUnionState)]
    @test held(SC.rts_row) == [true, true]
    @test held(SC.rts_plain) == [false, false]
    @test held(SC.rts_isa) == [false, false]
end
end
