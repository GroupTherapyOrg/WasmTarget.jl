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

# a tuple's slice by a range has a type among those of its own length and less, so its typeof is known
module Slices
said(f) = try string(f()) catch e; sprint(showerror, e) end
s1(n::Int64) = join((said(() -> (4, 'c', 6)[a:b]) for a in -1:5 for b in n:n+2), " ")
s2(n::Int64) = join((said(() -> (4, 5, 6)[r]) for r in (0x01:0xff, UInt(1):typemax(UInt), UInt(2):UInt(n), Int8(3):Int8(4), Base.OneTo(n), 1:20, -3:20, 9:8)), " ")
s3(n::Int64) = (t = ntuple(identity, Val(14)); join((said(() -> t[r]) for r in (1:n, 1:14, 1:12, 3:14, 4:14, 1:15)), " "))
s4(n::Int64) = string(typeof((n, 2.5, 'x')[n:end]))
s5(n::Int64) = string(cumprod([1, 2, n]), cumsum([1 2; n 4]; dims = 2), accumulate(max, [3, n, 5]))
end

# tuples of tuples whose elements are of many types each, of a known length and of any
module Many
const VS = AbstractVector[[1, 2], 1:3, [2.5], [true], ['c'], ["s"], [:q], Base.OneTo(2), 1:2:5, [0x01], [1.5f0]]
@noinline join_all(@nospecialize(t), r::Vector{Any}) = tuple(t..., r...)
m1(n::Int64) = (t = (VS[n], VS[n + 1], VS[n + 2]); s = join_all(t, Any[4, n]); string(length(s), s[2], s[4]))
m2(n::Int64) = (t = (VS[n], (VS[n + 1], VS[n + 2])); r = Ref{Any}(((t, n), VS[n + 3])); a = r[]; string(a[1][1][2][1], a[1][1][2][2], a[2]))
m3(n::Int64) = (a = Any[VS[n], 'x', n]; t = tuple(a...); u = tuple(t, VS[n + 1], t); string(length(u), u[1], length(u[3]), u[2]))
inner(x::Tuple{AbstractVector,AbstractVector}) = string("two ", length(x[1]) + length(x[2]))
inner(x) = string("other ", x)
# tuples that hold tuples of their own type, taken apart by a call
pick(x::Tuple{AbstractVector,Any}) = "leaf"
pick(x::Tuple{Any,Any}) = "node"
pick(x) = "none"
m5(n::Int64) = (t = Ref{Any}((VS[n], VS[n + 1])); for k in 1:n; t[] = (t[], (VS[k], t[])); end; string(pick(t[]), pick(t[][1]), pick(t[][2])))
m4(n::Int64) = (r = Ref{Any}(isodd(n) ? (VS[n], VS[n + 1]) : (VS[n], n)); w = (r[], n); inner(w[1]))
end

# a splat of values whose types choose the method, none of which takes every value of the array
module Chosen
one(x::Int64) = x + 1
one(x::Float64) = Int64(x) + 100
two(x::Int64, y::String) = string(x, y)
two(x::String, y::Int64) = string(y, x, y)
two(x::Int64) = string("only ", x)
m1(n::Int64) = string(one(Real[n]...), " ", one(Any[n + 0.0]...))
m2(n::Int64) = string(two((isodd(n) ? Any[n, "abc"] : Any["a", n])...), two(Any[n]...))
m3(n::Int64) = try string(two(Any["a", "b", n][1:n]...)) catch e; e isa MethodError ? string("no method, ", length(e.args)) : "another error" end
# two methods of any number of arguments, each more specific in one of them: a call of both is ambiguous
both(x::Int64, ys::Real...) = 1
both(x::Real, ys::Int64...) = 2
both(xs...) = 3
of_any(n::Int64) = (a = Any[n, isodd(n) ? n : 2.5]; try string(both(a...)) catch e; e isa MethodError ? "no one method" : "another error" end)
m4(n::Int64) = try string(both(fill(n, n + 1)...)) catch e; e isa MethodError ? "no one method" : "another error" end
end
# a generated function's code is written for a number of arguments
module Generated
@generated total(xs...) = Expr(:call, :+, 0, (:(xs[$i]) for i in 1:length(xs))...)
g1(n::Int64) = string(total([n, 2n, 3n][1:min(n, 3)]...))
g2(n::Int64) = string(isassigned(trues(3, 3), [1, 2n]...), isassigned(trues(3), [n]...))
end
# a type picked as the program runs, given an array's elements
module Constructed
struct P1; a::Int64; b::Int64; end
struct P2; a::Int64; b::Int64; end
struct Wide1; a::NTuple{12,Int64}; Wide1(xs::Vararg{Int64,12}) = new(xs); end
struct Wide2; a::NTuple{12,Int64}; Wide2(xs::Vararg{Int64,12}) = new(reverse(xs)); end
const TYPES = [P1, P2, P1]
const WIDE = [Wide1, Wide2, Wide1]
c1(n::Int64) = string(TYPES[n]([3, n]...))
c2(n::Int64) = (x = n == 1 ? P1(1, 2) : P2(1, 2); string(typeof(x)([5, 6]...)))
c3(n::Int64) = string(WIDE[n](collect(n:n+11)...))
c4(n::Int64) = string(TYPES[n]((3, n)...))
# atomic memory is read in an order of its own
c5(n::Int64) = (m = Base.AtomicMemory{Int64}(undef, 2); (@atomic m[1] = n); (@atomic m[2] = n + 1); string((m...,)))
c6(n::Int64) = (m = Base.AtomicMemory{Int64}(undef, 2); (@atomic m[1] = n); (@atomic m[2] = n + 1); string(max(m...), [m...]))
end

@testset "splats of values of any type into tuples, as native Julia" begin
    texts_match(Constructed)
    texts_match(Chosen)
    texts_match(Generated)
    texts_match(Splats)
    texts_match(Lengths)
    texts_match(Slices)
    texts_match(Many)
end
@testset "a splat of any types to methods none of which is the most specific is refused, where it once took one of them" begin
    @test_throws WasmTarget.RejectionError WasmTarget.compile(Chosen.of_any, (Int64,))
end
@testset "tuples of values of many types, as native Julia" begin
    texts_match(Joined)
    texts_match(Apart)
end
end # module
