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

@testset "closures of values of types only run time knows, as native Julia" begin
    texts_match(Closures)
end
@testset "the rest of a tuple and the tuple of an iterator, as native Julia" begin
    texts_match(Tuples)
end
end # module
