# invoke of a method named by its signature: each argument is checked by itself (julia/src/subtype.c:2464 jl_tuple_isa), so a type is
# of `Type{Int64}`, which the tuple that holds it is not of.
module InvokeArgumentsTest
using Test, WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))
module Invoked
const TS = DataType[Int64, Float64, String, Bool, Char]
const XS = Any[1, 2.5, "a", 0x03, nothing]
@noinline g(::Type{Int64})::Int64 = 42
@noinline h(::Type{<:Real}, x)::Int64 = 7
@noinline h(::Type, x)::Int64 = 8
@noinline r(x::Real)::Int64 = 1
@noinline r(x::Int64)::Int64 = 2
@noinline v(x::Int64, ys::Real...)::Int64 = 10x + length(ys)
kind(e) = e isa TypeError ? -1 : -2
e1(i::Int64)::Int64 = try; invoke(g, Tuple{Type{Int64}}, TS[i])::Int64; catch e; kind(e); end
e2(i::Int64)::Int64 = try; invoke(h, Tuple{Type{<:Real},Any}, TS[i], i)::Int64; catch e; kind(e); end
e3(i::Int64)::Int64 = invoke(h, Tuple{Type,Any}, TS[i], i)::Int64
e4(i::Int64)::Int64 = try; invoke(r, Tuple{Real}, XS[i])::Int64; catch e; kind(e); end
e5(i::Int64)::Int64 = try; invoke(v, Tuple{Int64,Vararg{Real}}, i, XS[i], 1.5)::Int64; catch e; kind(e); end
end
@testset "invoke checks each argument by itself, as native Julia" begin
    programs_match(Invoked; inputs = 1:5)
end
end # module
