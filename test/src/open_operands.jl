# What a program does with values and types only run time knows, where Julia's compiler is given one type: an operand of an intrinsic
# (src/julia/type_flow.jl open_operands), a byte looked for, the types Julia makes of other types, a type written with a bound in
# place, and a field no value there has. Against native Julia.
module OpenOperandsTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Operands
b1(n::Int64) = (v = UInt8[1, 2, 3, n, 5, 2, 9]; string(findfirst(==(0x02), v), findlast(==(0x02), v), findnext(==(0x02), v, 3), findprev(==(0x02), v, 5), findfirst(==(0x77), v), findlast(iszero, v), findfirst(iszero, v)))
b2(n::Int64) = (s = "banana$n"; string(findlast('a', s), findprev('a', s, 5), findlast(==('n'), s), findprev(==('é'), "éaé$n", 6), findlast("an", s), findlast('z', s)))
b3(n::Int64) = (v = Int8[-1, 2, n, 0]; string(findfirst(==(Int8(2)), v), findlast(==(Int8(2)), v), findfirst(iszero, v), readline(IOBuffer(UInt8[0x61, 0x0a, 0x62]); keep = true), readuntil(IOBuffer("a,b,$n"), ',')))
b4(n::Int64) = (a = Any[n, 'c', nothing]; t = convert(Tuple{Int,Char}, (n, a[2])); string(t))
b5(n::Int64) = try (a = Any[n, 'c', nothing]; t = convert(Tuple{Int,Char}, (n, a[1])); string(t)) catch e; string(typeof(e)) end
end

module Types
const TV = Any[Int64, Union{Nothing,Int64}, Union{Missing,String}, Nothing]
y1(n::Int64) = string(Base.typesplit(TV[n], TV[4]))
y3(n::Int64) = string(typejoin(typeof(Any[1, 2.0, "a"][n]), typeof(Any['c', 0x1, :s][n])))
y4(n::Int64) = string(TV[n] === Union{Nothing,Int64}, TV[n] isa Type{Union{Nothing,Int64}}, TV[4] isa Type{Nothing}, TV[4] === Nothing, TV[n] isa Union, TV[4] isa DataType, TV[n + 1] isa Type{Union{Missing,String}}, TV[n + 1] isa Type{Union{Nothing,Int64}})
u1(n::Int64) = (v = Vector{Vector{<:Real}}(); push!(v, [n]); push!(v, [1.5, n]); string(length(v), v[1], v[2]))
u2(n::Int64) = (v = Tuple{Int,<:Union{Int,Nothing}}[]; push!(v, (n, nothing)); push!(v, (n, 3)); string(v[1], v[2]))
u3(n::Int64) = (d = Dict{Symbol,Vector{<:Integer}}(); d[:a] = [n]; d[:b] = UInt8[1, 2]; string(d[:a], d[:b]))
end

# a function of types that is itself a value: every type the program's lists hold may meet each function
module Functions
const TV = Any[Int64, Union{Nothing,Int64}, Union{Missing,String}, Nothing]
y1(n::Int64) = (f = Any[Base.typesplit, Base.typejoin][1]; string(f(TV[n], TV[4])))
end

module Fields
using Base: AnnotatedString, annotatedstring
f1(n::Int64) = (s = ""; for x in Any[(; a = n), (; b = "x")]; s *= try string(x.a) catch e; sprint(showerror, e) end; end; s)
f2(n::Int64) = (v = Any["a$n", AnnotatedString("b", [(1:1, :face, :bold)])]; s = annotatedstring(v...); string(String(s), length(s.annotations)))
end

@testset "operands and searches of values of any type, as native Julia" begin
    texts_match(Operands)
end
@testset "types made of types as the program runs, as native Julia" begin
    texts_match(Types)
    texts_match(Functions)
end
@testset "a field some of the values lack, as native Julia" begin
    texts_match(Fields)
end

end # module
