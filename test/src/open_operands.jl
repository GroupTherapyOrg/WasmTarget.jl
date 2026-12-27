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
# how many fields a value of any type has
struct Three; a::Int; b::Any; c::Float64; end
counted(@nospecialize(x)) = nfields(x)
f3(n::Int64) = join((counted(x) for x in Any[n, "a", (; a = n), (; b = 1, c = "x"), Three(n, 1, 2.0), (1, n, 'c'), 1:n, [n], Int64, Vector, :s, nothing, sin]), " ")
f4(n::Int64) = (t = Any[(; a = n), (; b = 1, c = "x")][n > 3 ? 1 : 2]; string(length(t::NamedTuple), " ", length(values(t))))
end

@testset "operands and searches of values of any type, as native Julia" begin
    texts_match(Operands)
end
@testset "types made of types as the program runs, as native Julia" begin
    texts_match(Types)
    texts_match(Functions)
end
# a name that is neither an index nor a Symbol is Julia's TypeError
module Names
@noinline at(x, k) = getfield(x, k)
says(f) = try string(f()) catch e; sprint(showerror, e) end
f1(n::Int64) = (s = ""; for x in Any[:a => "b", (1, 'c'), 2:n], k in Any[n == 5, 0x01, 1.5, n, :first]; s *= says(() -> at(x, k)) * "\n"; end; s)
end

# the ids of values whose types nest past the depth Julia's inference carries a constant to
module Ids
struct Leaf; a::UInt8; b::Int32; end
struct Mid; l::Leaf; r::Tuple{UnitRange{Int64},Leaf}; end
struct Top; m::Tuple{Mid,Tuple{Mid,Int16}}; z::Float32; end
mid(n) = Mid(Leaf(n % UInt8, n % Int32), (n:2n, Leaf(0x07, Int32(-n))))
o1(n::Int64) = string(objectid(Top((mid(n), (mid(n + 1), Int16(n))), 1.5f0)), " ", objectid(((((n:3,),),),)), " ", objectid((mid(n), 0x01)))
o2(n::Int64) = (v = Any[mid(n), (1:n,), ((1:n,), 2), ntuple(i -> i + n, Val(21)), (ntuple(i -> n % UInt8, Val(12)), ntuple(i -> (i, 0x01), Val(13)))]; string([objectid(x) for x in v]))
end

@testset "an object id is native Julia's however deep its type" begin
    texts_match(Ids)
end
@testset "a field some of the values lack, as native Julia" begin
    texts_match(Fields)
    texts_match(Names)
end

end # module
