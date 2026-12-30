# Broadcasts and maps over tuples whose own type only run time knows (src/julia/runtime/broadcast.jl), and the tests of such a
# tuple by a type of one element type (src/julia/runtime/rtutils.jl one_element_type_isa). Against native Julia.
module OpenBroadcastsTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Broadcasts
const CS = Any[Any[[1, 2]], Any[[1, 2], ["a", "bb"]], Any[["a"], [2.5], [1]]]
pooled(x::Vector{Int}) = (nothing, x)
pooled(x::Vector{String}) = (["p"], [length(s) for s in x])
pooled(x) = (nothing, nothing)
columns(n) = (c = CS[n]; ntuple(i -> c[i], length(c)))
j1(n::Int64) = string(length(pooled.(columns(n))))
j2(n::Int64) = string(any(isnothing, first.(pooled.(columns(n)))))
j3(n::Int64) = (r = map(pooled, columns(n)); string(any(isnothing, first.(r)), any(isnothing, last.(r))))
j4(n::Int64) = string(length.(columns(n)), length.(columns(n)) .+ 1)
j5(n::Int64) = string(length.(columns(n)) .* [1, 2, 3][1:n])
end

# a tuple of such tuples, and a method that ties the lengths of two
module Nested
using ..Broadcasts: columns
inner(a::NTuple{N,AbstractVector}, b::NTuple{N,Symbol}) where {N} = (s = ""; for i in 1:N; s = string(s, b[i], length(a[i])); end; s)
names_of(n) = ntuple(i -> Symbol("x", i), n)
k1(n::Int64) = (r = Ref{Any}((columns(n), names_of(n))); q = r[]; string(length(q[1]), q[2][1], length(q[1][1])))
k2(n::Int64) = inner(columns(n), names_of(n))
end

# tuples whose type says their length and not their elements', several broadcasts of which one body makes
module Sized
const TS = Any[([1], [2, 3]), ([1], 2:4), (1, 2), "s"]
tagged(x) = (x, 1)
s1(n::Int64) = (t = (TS[n], TS[n + 1], n); r = tagged.(t); a = first.(r); b = last.(r) .+ (1, 2, 3); string(length(a), b, a[3], length.(TS[1]), length.(TS[1]) .+ 1))
s2(n::Int64) = (t = (TS[n], n); string(length.(t), length.(t) .+ 1, length.(t) .* [3, 4]))
s3(n::Int64) = try; string(length.((TS[n], TS[n + 1], n)) .+ (1, 2)); catch e; string(e isa DimensionMismatch); end
end

module OneType
const VS = Any[1, "a", 2.5, (1, 2), (1, "b"), Int, 3, nothing, (3, 4)]
tests(t) = string(t isa NTuple, t isa (NTuple{2,T} where T), t isa (NTuple{2,T} where T<:Real), t isa (NTuple{N,Real} where N), t isa NTuple{<:Any,Any}, t isa (Tuple{Vararg{T}} where T<:Tuple))
pair(k, m) = (r = Ref{Any}((VS[k], VS[m])); tests(r[]))
n1(n::Int64) = string(pair(1, 7), " ", pair(n, 2), " ", pair(4, 9), " ", pair(4, 5), " ", pair(6, 6), " ", pair(1, 3), " ", pair(8, 8), " ", pair(8, n))
n2(n::Int64) = (r = Ref{Any}(ntuple(i -> VS[i], n)); tests(r[]))
n3(n::Int64) = (r = Ref{Any}(ntuple(i -> VS[1 + 6 * (i % 2)], n)); tests(r[]))
end

# such a broadcast before its result is made
module Lazy
const VALUES = Any[1, 2.0, Int32(3), 4.0f0, Int16(5)]
b1(n::Int64) = (t = (VALUES[n], VALUES[n+1]); bc = Base.Broadcast.broadcasted(+, t, 1); string(ndims(bc), collect(bc) == collect(bc), sum(collect(bc))))
end
@testset "broadcasts over tuples of an open type, as native Julia" begin
    texts_match(Lazy)
    texts_match(Broadcasts)
    texts_match(Nested)
    texts_match(Sized)
end
@testset "tests by a tuple type of one element type, as native Julia" begin
    texts_match(OneType)
end
end # module
