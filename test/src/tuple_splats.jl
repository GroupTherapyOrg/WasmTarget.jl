# Tuples splatted into being from values of any type, tuples of values of many types, and the answers a program's type flow gives the
# second inference of a call split by a tuple's length (src/julia/type_flow.jl flow_tuples, flow_sized). Against native Julia.
module TupleSplatsTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Splats
const SEG = Any[[:a, :b], (:c,), (; x = 1), "hi", [1, 2, 3]]
count_of(t::NTuple{N,Symbol}) where {N} = string("symbols ", N, t)
count_of(t::Tuple) = string("other ", t)
t1(n::Int64) = (t = tuple(SEG[n]...); string(length(t), t))
t2(n::Int64) = (t = tuple(SEG[n]..., 5); string(t[end], " ", length(t)))
t3(n::Int64) = count_of(tuple(SEG[n]...))
t4(n::Int64) = (r = Ref{Any}(tuple(SEG[n]...)); count_of(r[]))
t5(n::Int64) = string(map(string, tuple(SEG[n]...)))
u1(n::Int64) = string(tuple(string("ab", n)...))
u2(n::Int64) = string((1, (string(k) for k in 1:n)...))
u3(n::Int64) = string((Set([n])..., "x"))
end

# each length's own answer, and not only those of the lengths whose calls stay open
module Lengths
const SG = Any[[:a, :b], (1, 2), "hi"]
w1(n::Int64) = (t = tuple(SG[n]...); r = map(string, t); string(r[1]))
w2(n::Int64) = (t = tuple(SG[n]...); r = map(string, t); string(length(r)))
w3(n::Int64) = (t = tuple(SG[n]...); r = map(string, t); r isa Tuple{String,String} ? r[1] : "other")
end

# past a few combinations of its values' types, a tuple has one type for them all
module Joined
const VS = Any[1, 'c', "s", :q, 2.5, 3]
both(a, b) = string(a, "+", b)
v1(n::Int64) = (c = (VS[n], VS[n + 1]); both(c...))
v2(n::Int64) = string(map(string, (VS[n], VS[n + 1])))
v3(n::Int64) = string(map(x -> x isa Int ? x + 1 : x, (VS[n], VS[n + 1], VS[n + 2])))
end

# a call that turns on such a tuple's type has a body for each
module Apart
const VS = Any[1, 'c', "s", :q, 2.5, 3]
fields(t::T) where {T<:Tuple} = string(fieldcount(T), T === Tuple{Int,Char}, t)
q1(n::Int64) = (t = (VS[n], VS[n + 1]); string(objectid(t) == objectid((VS[n], VS[n + 1])), objectid(t) == objectid((1, 'c'))))
q2(n::Int64) = (t = (VS[n], VS[n + 1]); r = Ref{Any}(t); fields(r[]))
q4(n::Int64) = (t = (VS[n], (VS[n + 1], n)); r = Ref{Any}(t); fields(r[]))
end

@testset "splats of values of any type into tuples, as native Julia" begin
    texts_match(Splats)
    texts_match(Lengths)
end
@testset "tuples of values of many types, as native Julia" begin
    texts_match(Joined)
    texts_match(Apart)
end
end # module
