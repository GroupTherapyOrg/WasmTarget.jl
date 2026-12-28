# Functions given a type as a value, where Julia makes one body for every type: what they answer may be of a type made of the one
# given, which that body cannot name (Core.Compiler.compileable_specialization, src/julia/wasm_interpreter.jl). FiniteDiff's
# GradientCache is written so. Against native Julia.
module TypeArgumentsTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Caches
struct Cache{A,F,T}; a::A; b::Vector{Float64}; end
function cache(x, fd = Val(:forward), T = eltype(x))
    fd isa Type && (fd = fd())
    a = zero(x)
    for k in eachindex(x)
        a[k] = fd == Val(:forward) ? x[k] : -x[k]
    end
    Cache{typeof(a),fd,T}(a, x)
end
@noinline kinds(c::Cache{A,F,T}) where {A,F,T} = string(F, T, c.a)
a1(n::Int64) = kinds(@noinline cache([1.0, n], Val{:forward}, Float64))
a2(n::Int64) = (c = @noinline cache([1.0, n], Val{:forward}, Float64); d = @noinline cache([1.0, n], Val{:forward}, Float32); string(kinds(c), kinds(d)))
a3(n::Int64) = (c = @noinline cache([1.0, n]); d = @noinline cache([2.0, n], Val(:central), String); string(kinds(c), kinds(d)))
a4(n::Int64) = kinds(@noinline cache([1.0, n], Val(:central), Vector{Union{Int,Nothing}}))
end

# a type picked among more than a call is split over, handed on by a keyword call's method, which takes it as any type (CSV's columns)
module Picked
detect(i::Int) = i == 1 ? Int64 : i == 2 ? Float64 : i == 3 ? String : i == 4 ? Bool : i == 5 ? UInt8 : i == 6 ? Int128 : i == 7 ? Missing : Char
build(::Type{T}, n::Int) where {T} = T === Missing ? 1 : length(Vector{T}(undef, n)) + sizeof(T === String ? Int8 : T)
sized(::Type{T}, n::Int; more::Int = 1) where {T} = build(T, n) + more
b1(n::Int64) = (v = Type[detect(i) for i in 1:n]; s = 0; for j in 1:n; s += sized(v[j], 3; more = n); end; string(s))
b2(n::Int64) = (v = Type[detect(i) for i in 1:n]; out = zeros(Int, n); f = j -> (out[j] = sized(v[j], 3; more = n)); foreach(f, 1:n); string(sum(out)))
end

@testset "a type picked among many, through a keyword call" begin
    texts_match(Picked; inputs = 7:8)
end

@testset "a type given as a value, in the type of the answer" begin
    texts_match(Caches; inputs = 1:3)
end

end # module
