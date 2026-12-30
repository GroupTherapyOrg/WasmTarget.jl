# What Julia answers about a type only run time knows: `isa`, `<:`, `==` and `::` against every kind of type, a UnionAll, a
# Vararg tuple and a `Type{X}` among them (src/julia/runtime/rtutils.jl OpenTypeTables), and what reflection reads of one:
# its names, its fields, its flags, its supertype, and a module's name and parent. Each program's text, by its hash, in Wasm
# against native Julia.
module RunTimeTypesTest
using Test, WasmTarget
const W = WasmTarget

include(joinpath(@__DIR__, "..", "programs.jl"))

h(s::String) = (v = 0; for c in codeunits(s); v = (31v + c) % 1_000_000_007; end; v)

module Tests
using ..RunTimeTypesTest: h
struct P{T}; x::T; end
const VALUES = Any[1, 2.5, "s", :a, nothing, [1, 2], [1.0], ["a"], Any[1], Dict(1 => 2), P(1), P("x"), (1, 2), (1, 2.0), (), (1, (2, 3)), ("a", 1, 2),
    Int, Vector, Vector{Int}, Real, Union{Int,String}, Tuple{Int,Vararg{Int}}, 1:3, true, Type{Int}, Set([1])]
const TYPES = Any[Vector, Array, AbstractArray, AbstractVector{<:Real}, Vector{<:Number}, Tuple, Tuple{Vararg{Int}}, Tuple{Int,Vararg}, Tuple{T,T} where T,
    Type, Type{<:Real}, Type{Vector}, Union{Vector,Int}, Union{Nothing,AbstractDict}, P, P{<:Integer}, Union{T,Nothing} where T<:Number, NTuple{2},
    NTuple{N,Int} where N, Int, Any, Union{}, DataType, Tuple{Any,Tuple}, AbstractRange, Dict{Int}]
bits(f) = (s = ""; for a in f; s *= a ? "1" : "0"; end; h(s))
# every value of a third of the values against every type
function a1(n::Int64)::Int64
    local s = ""
    for k in n:3:length(VALUES), T in TYPES
        s *= VALUES[k] isa (T::Type) ? "1" : "0"
    end
    return h(s)
end
function a2(n::Int64)::Int64
    local s = ""
    for k in n:3:length(TYPES), T in TYPES
        s *= (TYPES[k]::Type) <: (T::Type) ? "1" : "0"
        s *= (TYPES[k]::Type) == (T::Type) ? "1" : "0"
    end
    return h(s)
end
function a3(n::Int64)::Int64
    local s = ""
    for T in TYPES
        s *= try
            VALUES[5n]::(T::Type)
            "1"
        catch e
            e isa TypeError ? "0" : "?"
        end
    end
    return h(s)
end
end

module Reflection
using ..RunTimeTypesTest: h
a1(n::Int64)::Int64 = (T = Any[Int, Float64, Real][n]; h(string(supertype(T))))
a2(n::Int64)::Int64 = (T = Any[Int, Float64, Real][n]; h(string(isabstracttype(T), isconcretetype(T), T <: Number)))
a3(n::Int64)::Int64 = (T = Any[Int, Float64, 1:2][n]; h(T isa Type ? string(nameof(T), parentmodule(T)) : "a value"))
a4(n::Int64)::Int64 = (T = Any[Pair{Int,Int}, Complex{Int}, Int][n]; h(string(fieldnames(T), fieldcount(T))))
a5(n::Int64)::Int64 = (T = Any[Pair{Int,Int}, Ref{Int}, Vector{Int}][n]; h(string(ismutabletype(T), isstructtype(T), isprimitivetype(T), isbitstype(T))))
a6(n::Int64)::Int64 = h(string(eltype(Any[[1], [2.0], ["a"]][n]), typeof(Any[1, n, 2.0][n])))
a7(n::Int64)::Int64 = (m = Any[Core, Base.Iterators, Reflection][n]; h(string(nameof(m), parentmodule(m), m)))
a8(n::Int64)::Int64 = (T = Any[Pair, Vector, Union{Vector{Int},Matrix{Int}}][n]; h(string(Base.argument_datatype(T) === nothing)))
a9(n::Int64)::Int64 = (T = Any[(a = 1,), Dict(1 => 2), 3][n]; U = Any[Dict("a" => 1), 1, (b = 2,)][n]; h(string(typeof(T).name === typeof(U).name, typeof(T).name === Base.typename(NamedTuple))))
end

# equal types that are two objects, both held: Julia's `Type{T}` names the one the session made first
module Spelled
const TV = Any[Tuple{Int,Vararg}, Tuple{Int,Vararg{Any}}, Vector]
a1(n::Int64) = (s = ""; for T in TV; s *= (1, 2) isa (T::Type) ? "1" : "0"; end; s)
a2(n::Int64) = (a = TV[n]::Type; b = TV[n+1]::Type; string(a == b, a === b, a <: b))
a3(n::Int64) = (d = IdDict{Any,Int}(); for T in TV; d[T] = get(d, T, 0) + 1; end; string(length(d)))
end

# a field's type made of the types of values: an alias takes them in its own order, and a program's own `convert` runs
module Applied
struct Two{A,B}; a::A; b::B; end
const Swapped{B,A} = Two{A,B}
struct Odd; k::Int; end
Base.convert(::Type{Odd}, x::Odd) = Odd(x.k + 1)
struct Hold{T}; v::T; end
@noinline converted(@nospecialize(x)) = (T = Hold{typeof(x)}; convert(fieldtype(T, 1), x))
a1(n::Int64) = (v = Any[Odd(n), n, "a"]; string(converted(v[n]), Hold(v[n]).v))
# and a constant IdSet, whose index C made
const NAMES = Base.IdSet{Symbol}([:alpha, :beta])
a2(n::Int64) = string(:beta in NAMES, Symbol("al", "pha") in NAMES, :gamma in NAMES, length(NAMES), n)
@noinline swapped(@nospecialize(y), @nospecialize(x)) = (T = Swapped{typeof(y),typeof(x)}; y isa fieldtype(T, 1))
of_alias(n::Int64) = (v = Any[n, "s", 2.5]; swapped(v[n], v[n+1]))
end

# an array only a host makes: what its elements are no code of the program says
module Given
struct Row; cells::Vector{Any}; end
text(v::Vector{Any}) = ncodeunits(string(v[1]))
row(r::Row) = ncodeunits(string(r.cells[1]))
# the same, though the program makes and reads others of the type
struct Held; x::Any; end
beside(v::Vector{Any}) = (tmp = Any[1]; ncodeunits(string(v[1])) + (tmp[1]::Int64))
held(b::Held) = (tmp = Held(1); ncodeunits(string(b.x)) + (tmp.x::Int64))
# and though only the program's own test says which type a host's object is of
mutable struct Kept; x::Any; end
@noinline kept(n::Int64) = Kept(n)
narrowed(v::Vector{Any}) = (tmp = kept(1); h = v[1]; h isa Kept ? ncodeunits(string(h.x)) + (tmp.x::Int64) : 0)
asserted(v::Vector{Any}) = (tmp = kept(1); h = v[1]::Kept; ncodeunits(string(h.x)) + (tmp.x::Int64))
either(v::Vector{Any}) = (tmp = kept(1); h = v[1]::Union{Kept,Nothing}; h === nothing ? 0 : ncodeunits(string(h.x)) + (tmp.x::Int64))
struct Open; t::Tuple{Kept,Any}; end
of_tuple(h::Open) = (tmp = kept(1); ncodeunits(string(h.t[1].x)) + (tmp.x::Int64))
struct Paired; p::Pair{Kept}; end
of_pair(h::Paired) = (tmp = kept(1); ncodeunits(string(h.p.first.x)) + (tmp.x::Int64))
end
@testset "a field's type made of the types of values, as native Julia" begin
    texts_match(Applied)
    # refused, where the alias's order was once not seen and the test answered true
    @test_throws WasmTarget.RejectionError WasmTarget.compile(Applied.of_alias, (Int64,); optimize = false)
end
@testset "an array only a host makes is refused where its elements' types matter" begin
    for (f, T) in ((Given.text, Vector{Any}), (Given.row, Given.Row), (Given.beside, Vector{Any}), (Given.held, Given.Held),
                   (Given.narrowed, Vector{Any}), (Given.asserted, Vector{Any}),
                   (Given.either, Vector{Any}), (Given.of_tuple, Given.Open), (Given.of_pair, Given.Paired))
        why = try; WasmTarget.compile(f, (T,); optimize = false); ""; catch e; sprint(showerror, e); end
        @test occursin(f === Given.held ? "Given.Held, which no visible code fills" : "an entry point is given, which no visible code fills", why)
    end
end
@testset "two spellings of one type, as native Julia" begin
    texts_match(Spelled; inputs = 1:2)
end
@testset "a type only run time knows: isa, <:, == and :: against every kind of type, as native Julia" begin
    programs_match(Tests)
end
@testset "a type only run time knows: its names, fields, flags and supertype, as native Julia" begin
    programs_match(Reflection)
end
end
