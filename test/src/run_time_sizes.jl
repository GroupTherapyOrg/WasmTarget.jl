# sizeof of types only run time knows (src/patch/runtime_internals.jl): each kind of type, and Julia's error for each that has no size
module RunTimeSizesTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Sizes
struct Holder{T}; x::T; y::Int8; end
mutable struct Mut; a::Int; b::Any; end
size_text(@nospecialize(T)) = try; string(sizeof(T)); catch e; sprint(showerror, e); end
function a1(n::Int64)
    TS = Any[Int64, UInt8, Tuple{Int32,Int8}, ComplexF64, Nothing, Holder{Float32}, Mut, @NamedTuple{a::Int8,b::Float64}, Base.RefValue{Int}, Ptr{Int}]
    return join([size_text(TS[mod1(k * n, length(TS))]) for k in 1:length(TS)], " ")
end
a2(n::Int64) = size_text(Any[Union{Int8,Int32}, Union{Nothing,Float64}, Union{Int,String}][n])
a3(n::Int64) = size_text(Any[String, Symbol, Memory{Int}][n])
a4(n::Int64) = size_text(Any[Real, AbstractArray, Union{}][n])
a5(n::Int64) = size_text(Any[Array, Holder, Holder{Real}][n])
# a type with a parameter left open has a size where its layout does not turn on it
a7(n::Int64) = join([size_text(T) for T in Any[Vector, Matrix, Ptr, Dict, Base.RefValue, Array, Tuple{Vararg{Int}}, Pair{Int}, Union{Vector,Int}][n:3n]], " ")
a6(n::Int64) = try; string(reinterpret(reshape, NTuple{3,Float64}, zeros(n + 3, 2))); catch e; sprint(showerror, e); end
end

@testset "sizeof of a type only run time knows answers as native Julia" begin
    texts_match(Sizes; inputs = 1:3)
end

end # module
