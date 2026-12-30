# Arguments a method gathers (`cs...`), objects made of values of types only run time knows, and a mutable's field given a type or a
# value as the program runs (src/julia/type_flow.jl flow_varargs, flow_joined; src/julia/wasm_interpreter.jl opened_constructor).
# Against native Julia.
module GatheredArgumentsTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Gathered
const VS = Any[1, 2.5, "a", :b, 'c', nothing, [1, 2], (3, 4)]
at(n, k) = VS[mod1(n + k, length(VS))]
# more combinations of types than a tuple's are held apart for: one body for them all
joined(head::Int64, cs...) = string(head, length(cs), " ", cs[end], " ", first(cs))
kinds(cs...) = join(map(c -> string(typeof(c)), cs), ",")
inner(cs...) = string(length(cs), kinds(cs...))
# a method that asks for each length and type of its own keeps a body for each
sized(cs::Vararg{Any,N}) where {N} = string(N, " ", typeof(cs[1]), typeof(cs[N]))
g1(n::Int64) = joined(n, at(n, 0), at(n, 3), at(n, 5))
g2(n::Int64) = kinds(at(n, 1), at(n, 2), at(n, 4))
g3(n::Int64) = inner(at(n, 1), at(n, 6))
g4(n::Int64) = sized(at(n, 1), at(n, 2))
# splatted into an array of a type with more than one representation
const COLS = Any[[1, 2], [2.5], ["a"]]
g5(n::Int64) = (v = AbstractVector[COLS[1:n]...]; string(length(v), " ", eltype(v), " ", v[end]))
end

# a tuple of a length and types only run time knows, where a test has found it one element type
module OneType
const SAME = Any[[1, 2], [3], [4]]
const MIXED = Any[[1, 2], [2.5], ["a"]]
summed(vals...) = (s = 0; if vals isa NTuple; for i in eachindex(vals); s += length(vals[i]); end; end; s)
counted(vals...) = vals isa NTuple ? nfields(vals) : -1
t1(n::Int64) = string(summed(SAME[1:n]...), " ", summed(MIXED[1:n]...))
t2(n::Int64) = string(counted(SAME[1:n]...), " ", counted(MIXED[1:n]...))
t3(n::Int64) = (t = Core.tuple(SAME[1:n]...); string(t isa NTuple ? length(t) : 0))
t4(n::Int64) = (v = AbstractVector[SAME[1:n]...]; string(length(v), " ", v[end]))
t5(n::Int64) = (v = Real[Any[1, 2.5, 3][1:n]...]; string(length(v), " ", v[end]))
end

module Made
struct Cache{S,T}; solver::S; tol::T; n::Int64; end
struct Outer{C,F}; c::C; f::F; end
abstract type Solver end
struct A <: Solver; x::Int64; end
struct B{T} <: Solver; y::T; end
mutable struct Hold; s::Solver; end
const SS = Any[A(1), B(2.5), B("q")]
weight(c::Cache{A}) = c.solver.x * c.n
weight(c::Cache{B{Float64}}) = c.solver.y * c.n
weight(c::Cache) = length(c.solver.y) + c.n
m1(n::Int64) = (h = Hold(SS[n]); c = Cache(h.s, 1e-3, n); string(weight(c), " ", c.tol))
m2(n::Int64) = (h = Hold(SS[n]); o = Outer(Cache(h.s, n, 7), sin); string(weight(o.c), " ", o.f(0.0), " ", o.c.tol))
m3(n::Int64) = (r = Ref{Any}(SS[n]); s = Some(r[]); string(something(s) isa A, " ", typeof(s)))
m4(n::Int64) = (r = Ref{Any}(SS[n]); p = r[] => n; string(last(p), " ", first(p) isa B))
end

module Columns
mutable struct Col
    type::Type
    any::Bool
    pool::Union{Float64,Tuple{Float64,Int64}}
end
const TS = Any[Int64, String, Float64]
const VS = Any["a", 1, 2.5]
s1(n::Int64) = (c = Col(Int64, false, 1.0); c.type = TS[n]; string(c.type))
s2(n::Int64) = (c = Col(Int64, false, 1.0); r = Ref{Any}(VS[n]); try; c.type = r[]; catch e; return string(typeof(e)); end; string(c.type))
s3(n::Int64) = (c = Col(Int64, false, 1.0); r = Ref{Any}(VS[n]); try; c.pool = r[]; catch e; return string(typeof(e)); end; string(c.pool))
end

@testset "arguments a method gathers, of any type, as native Julia" begin
    texts_match(Gathered)
end
@testset "tuples found to be of one element type, as native Julia" begin
    texts_match(OneType)
end
@testset "objects made of values of any type, as native Julia" begin
    texts_match(Made)
end
@testset "a mutable's field given a type or a value, as native Julia" begin
    texts_match(Columns)
end

end # module
