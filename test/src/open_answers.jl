# Calls whose answer's type turns on a type only run time knows: a closure that holds such a value, which the caller and the body entered
# must take for one type (src/julia/type_flow.jl flow_inferred), and the tuple of the rest of one, or of an iterator's values, made without
# an array of each mixture of their types (src/patch/ntuple.jl, src/patch/runtime_internals.jl). Against native Julia.
module OpenAnswersTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Closures
const NS = Any[4, UInt8(3), Int32(5), 2.0]
pieces(len::Integer, np::Integer) = (string(1 + (i - 1) * len, "-", i * len) for i in 1:np)
adder(x::Number, y) = z -> (z + x, y)
c1(n::Int64) = (s = ""; for p in pieces(NS[n], 2); s = string(s, p, " "); end; s)
c2(n::Int64) = (f = adder(NS[n], "a"); r = f(1); string(r[1], r[2]))
c3(n::Int64) = (fs = [adder(NS[n], "a"), adder(NS[n+1], "b")]; string(map(f -> f(n)[1], fs), fs[2](0)))
c4(n::Int64) = (g = pieces(NS[n], NS[mod1(n + 1, 3)]); string(length(collect(g)), first(g)))
end

module Tuples
const VS = Any[[1], 2:3, "s", 2.5, (1, 2), [4.5]]
open_tuple(n) = (v = VS[1:n]; (v...,))
count_down(t::Tuple{Any}) = "."
count_down(t::Tuple) = string(length(t[1]), count_down(Base.tail(t)))
t1(n::Int64) = (t = open_tuple(n + 1); string(length(Base.tail(t)), count_down(t)))
t2(n::Int64) = string(Tuple(VS[k] for k in 1:n), Tuple(k + 0.5 for k in 1:n), Tuple(x for x in VS[1:n+1] if x isa AbstractVector))
t3(n::Int64) = try; string(Base.tail(open_tuple(n - 1))); catch e; string(e isa ArgumentError, e.msg); end
t4(n::Int64) = string(Tuple(k for k in 1:0), length(Tuple(string(k) for k in 1:(n + 12))), Base.tail((1, "a", n)))
end

module Elements
const MANY = Any[[1, 2], [1.5], ["a"], [true], ['c'], UInt8[1], Int32[1], 1:3, Float32[1], "s", 7]
@noinline hide(x) = Ref{Any}(x)[]
@noinline pairs_of(n) = ntuple(i -> (hide(MANY[i]), hide(MANY[i+1])), hide(n)::Int64)
@noinline shown(a) = string(a[1], a[2])
@noinline shown(a, b) = string(a[1], "/", b[2])
@noinline shown(a, b, rest...) = string(a[2], "/", b[1], "/", length(rest), rest[end][1])
# a tuple of run-time length of tuples of many types, read by an index, a loop and a splat
o1(n::Int64) = (t = tuple(pairs_of(n)...); string(t[n][1], " ", t[1][2]))
o2(n::Int64) = (s = ""; for p in tuple(pairs_of(n)...); s = string(s, p[2]); end; s)
o3(n::Int64) = shown(tuple(pairs_of(n)...)...)
o4(n::Int64) = (t = map(p -> p[1], tuple(pairs_of(n)...)); string(length(t), t[n]))
end

module Origins
@noinline hide(x) = Ref{Any}(x)[]
const OTHER = Any["text", 1.5, [1, 2], (1, 2.0), :s]
@noinline idx(n) = hide(n)
# a vector of any type made by a comprehension, through varargs and a splat, beside one that holds other things
v1(n::Int64) = (a = [idx(i) for i in 1:n]; b = push!(Any[], OTHER[n]); append!(a, setdiff(1:5, a)); string(a, length(b)))
v2(n::Int64) = (a = Any[idx(i) for i in 1:n]; b = push!(Any[], OTHER[n]); string(length(setdiff(1:5, a)), length(b)))
end

module Segments
const VS = Any[[1, 2], 1:3, [2.5], "abc", (1, 2), 'c', [true]]
@noinline hide(x) = Ref{Any}(x)[]
@noinline open_ints(n) = Tuple(collect(1:hide(n)::Int64))
s1(n::Int64) = (t = open_ints(n); string((t..., 7, t...)))
s2(n::Int64) = (I = CartesianIndex(n, CartesianIndex(2)); string(I[1] + I[2]))
s3(n::Int64) = (t = open_ints(n); u = (0.5, t..., "z"); string(length(u), u[1], u[end], u[2]))
s4(n::Int64) = (t = Tuple(VS[i] for i in 1:hide(n)::Int64); string((t..., n, t...)))
end

# a set of an empty Dict: the pairs it would give are of a type of Core's, but none is ever made
module Empties
e1(n::Int64) = string(length(Set([Set([n]), Dict()])))
e2(n::Int64) = string(length(Set([Dict()])))
e3(n::Int64) = (o = Set([Set([2n]), Set{Int64}()]); string(length(o), collect(first(o)) isa Vector))
end

@testset "closures of values of types only run time knows, as native Julia" begin
    texts_match(Closures)
end
@testset "the rest of a tuple and the tuple of an iterator, as native Julia" begin
    texts_match(Tuples)
end
@testset "a tuple of run-time length of tuples of many types, as native Julia" begin
    texts_match(Elements)
end
@testset "a vector handed on by a varargs method, as native Julia" begin
    texts_match(Origins)
end
# a splat of run-time length beside another call of the same function: each has an answer of its own
module Overlaps
a1(n::Int64) = (v = Any[n, "s", :t]; w = Any[v..., 1.5]; string(length(w), w[n]))
a2(n::Int64) = (v = Any[n, "s", :t]; w = Any[v..., 1.5]; x = w[n]; string(x isa Int64, x isa String, w isa Vector{Any}))
a3(n::Int64) = (v = Any[n, 2.5]; m = max(v...); w = Any["b", 'c', :d]; string(m, w[n]))
a4(n::Int64) = (v = Any["a", "bc", "def"]; s = string(v...); t = string(v[n]); string(ncodeunits(s), t))
end

@testset "a splat beside another call of its function, as native Julia" begin
    texts_match(Overlaps; inputs = 1:3)
end
@testset "a tuple of run-time length beside other values in a new tuple, as native Julia" begin
    texts_match(Segments)
end
@testset "a set of empty collections, as native Julia" begin
    texts_match(Empties)
end
end # module
