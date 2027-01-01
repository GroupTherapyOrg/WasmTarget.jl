# Tuples whose own type only run time knows: compared and hashed by Base's loop (src/julia/runtime/tuples.jl), held by Base's wrappers of an
# iterator (src/julia/runtime/iterators.jl), and given to methods that take a value apart or pass it over (src/julia/type_flow.jl
# flow_taken_apart, flow_passed_over). Each text against native Julia.
module OpenTuplesTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Compared
const VALUES = Any[1, 2.5, "a", nothing, :b, NaN, -0.0, 0.0]
numbers(n) = ntuple(i -> iseven(i) ? 1.5i : i, n)
pick(n, k) = ntuple(i -> VALUES[(i + k) % 8 + 1], n)
gap(n, at) = ntuple(i -> i == at ? missing : i, n)
t1(n::Int64) = string(isequal(numbers(3n), numbers(3n)), isequal(numbers(3n), numbers(3n - 1)), isequal(pick(8, n), pick(8, n)), isequal(pick(4, n), pick(4, 0)))
t2(n::Int64) = string(pick(8, n) == pick(8, n), pick(3, n) == pick(3, n), pick(3, n) == pick(3, n + 1), pick(2, n) == (1, 2.5), () == pick(n - 1, 0))
t3(n::Int64) = string(gap(n + 2, 2) == gap(n + 2, 2), gap(4, 5) == gap(4, n), gap(4, 1) == (n, 9, 3, 4), isequal(gap(4, n), gap(4, n)))
t4(n::Int64) = string(hash(numbers(n)) == hash(Tuple(collect(Any, numbers(n)))), hash(numbers(3n - n - n - n + 3)) == hash((1, 3.0, 3)), hash(pick(n - 1, 0)) == hash(()))
t5(n::Int64) = string(numbers(n) < numbers(3), numbers(3) < numbers(n), isless(numbers(n), numbers(3)), isless(numbers(3), numbers(n)), gap(3, n) < gap(3, 3))
# as the keys of a dictionary, beside keys that are no tuples
t6(n::Int64) = (d = Dict{Any,Int64}(); for k in 0:4; d[pick(k, 0)] = k; end; d["x"] = 9; string(d[pick(n, 0)], get(d, pick(n, 1), -1), get(d, n, -2), d["x"]))
end

module Added
# a package's own method for a tuple of its type is the one called
struct Tag
    at::Int64
end
Base.isequal(a::Tuple{Tag,Any}, b::Tuple{Tag,Any}) = a[1].at == b[1].at
const LIST = Any[Tag(1), 2, 3.0]
u1(n::Int64) = string(isequal((LIST[1], LIST[n]), (LIST[1], LIST[2])), isequal((LIST[2], LIST[n]), (LIST[2], LIST[2])))
end

module Held
const VALUES = Any[1, 2.5, "a", nothing, :b]
pick(n, k) = ntuple(i -> VALUES[(i + k) % 5 + 1], n)
w1(n::Int64) = (s = ""; for (a, b) in zip(pick(6, n), ntuple(i -> iseven(i) ? 1.5i : i, 6)); s *= string(a, b, ";"); end; s)
w2(n::Int64) = (s = ""; for (i, a) in enumerate(pick(6, n)); s *= string(i, a, ";"); end; s)
w3(n::Int64) = join((string(x) for x in pick(6, n)), ",")
w4(n::Int64) = (s = ""; for (a, b) in zip(pick(6, n), 1:n); s *= string(a, b, ";"); end; string(s, length(zip(pick(6, n))), length(zip(pick(6, n), 1:n))))
# where the tuple's type is known, the wrapper's element type is Julia's
w5(n::Int64) = string(collect(enumerate((n, 2.5, "a"))), collect(zip((n, 2), (2.5, "b"))), eltype(zip((n, 2.0), [1])))
end

module Apart
# a method of one body that takes a value apart and calls itself, as DataFrames' make_pair_concrete
whole(@nospecialize(x::Pair)) = whole(x.first) => whole(x.second)
whole(@nospecialize(x)) = x
kind(p::Pair{Symbol,<:Pair{<:Function,Symbol}}) = string(p.first, p.second.second)
kind(p::Pair{Symbol,Symbol}) = string(p.first, "=", p.second)
kind(@nospecialize(p)) = "other"
const GIVEN = Any[:x => sum => :s, :a => :b, :x => (:y => (sum => :z))]
v1(n::Int64) = kind(whole(GIVEN[n]))
# an argument the method never reads, of many types
last_of(xs::Tuple, passed::Any, more::Any) = xs[end]
const PASSED = Any[1, 2.0, "s", :t, nothing, 'c', [1], (1, 2)]
v2(n::Int64) = string(last_of((1, PASSED[n]), PASSED[n+1], PASSED[n+2]), last_of(("q",), PASSED[n+3], PASSED[n+4]))
# an index joined to another, whose length is both of theirs: a number's tuple is of one value
function v3(n::Int64)
    local a = [Float64(i * j + n) for i in 1:3, j in 1:4]
    for after in CartesianIndices((4,)), i in 2:3
        a[i, after] += a[i-1, after]
    end
    for before in CartesianIndices((3,)), j in 2:4
        a[before, j, CartesianIndex()] -= a[before, j-1]
    end
    return string(sum(a), CartesianIndex(n, CartesianIndex(1, 2)), CartesianIndex(CartesianIndex(n), 7), Tuple(n), Tuple(1 => n), Tuple((a = n, b = "x")), Tuple([n, 2]))
end
end

module Shared
# one body for the columns of many tables, which knows how many they are, and what was looked up in each beside them (DataFrames'
# row_group_slots!)
struct Looked{V}
    of::V
end
const COLUMNS = Any[[1, 2], [1.5, 2.5], ["a", "b"], 1:2, [:s, :t], [true, false]]
table(n, k) = ntuple(i -> COLUMNS[(i + k) % 6 + 1], n)
rows(cols::NTuple{<:Any,AbstractVector}, looked::Tuple, at::Int) = string(length(cols), cols[1][at], length(looked), looked[1].of[at])
rows(cols::Tuple{}, looked::Tuple, at::Int) = "none"
x1(n::Int64) = (cols = table(n, n); rows(cols, map(Looked, cols), 1))
x2(n::Int64) = join((rows(table(2, k), map(Looked, table(2, k + n)), 2) for k in 1:6), " ")
# a Ref of any value holds what was put in it, not what every other does
again((x,)::Ref{Any}) = x
x3(n::Int64) = (a = Ref{Any}(n > 1 ? 1 : 2.5); b = Ref{Any}("s"); c = again(a); b[] = :t; string(c, again(b), again(Ref{Any}(c))))
end

module Widened
# a table's columns filled row by row, and widened where a value does not fit (DataFrames' fill_row! and _combine_rows_with_first!): two
# tuples of open length in one call, whose method turns on the length of the second
const VALUES = Any[1, 2.5, true, 0x03]
column(T, len) = Array{T,1}(undef, len)
function fill_row(row, cols::NTuple{N,AbstractVector}) where {N}
    for j in 1:N
        local val, col = row[j], cols[j]
        typeof(val) <: eltype(col) || promote_type(typeof(val), eltype(col)) <: eltype(col) || return j
        col[1] = val
    end
    return 0
end
widen(cols, row, j) = ntuple(length(cols)) do k
    U = promote_type(typeof(row[j]), eltype(cols[k]))
    j != k || U <: eltype(cols[k]) ? cols[k] : column(U, length(cols[k]))
end
c1(n::Int64) = (cols = ntuple(k -> column(typeof(VALUES[k]), 2), n); row = ntuple(k -> VALUES[mod1(k + 1, 4)], n); j = fill_row(row, cols);
    j == 0 ? "fits" : string(j, " ", length(widen(cols, row, j))))
lengths(a::Tuple, b::NTuple{N,Any}) where {N} = N * 10 + length(a)
c2(n::Int64) = string(lengths(ntuple(k -> VALUES[k], n), ntuple(k -> VALUES[mod1(k, 4)], n + 1)))
# an array's type made by another function of the element type and of a number the program writes (DataAPI's defaultarray)
array_type(::Type{T}, N) where {T} = Array{T,N}
made(T, len) = (a = array_type(T, 1)(undef, len); Missing <: T && fill!(a, missing); a)
c4(n::Int64) = (a = made(typeof(VALUES[n]), 3); string(length(a), eltype(a)))
c5(n::Int64) = string(eltype(made(promote_type(typeof(VALUES[n]), typeof(VALUES[mod1(n + 1, 4)])), 3)))
# columns kept in a Ref of columns, beside a tuple of other things as long: each read through Base's one `getindex` gives what its own holds
const COLUMNS = Any[[1, 2], [1.5, 2.5], [:s, :t]]
pick(t, k) = t[k]
function c6(n::Int64)
    cols = ntuple(k -> COLUMNS[k], n)
    marks = ntuple(k -> k == 2 ? nothing : typeof(COLUMNS[k]), n)
    r = Ref{NTuple{<:Any,AbstractVector}}(cols)
    r[] = let cols = r[]
        ntuple(k -> pick(cols, k), length(cols))
    end
    return string(length(r[]), length(marks), pick(marks, 1))
end
c3(n::Int64) = (a = UInt8[1, 2]; a[1] = n > 1; string(a[1], a[2]))
end

module Methods
# whether a type has a method of its own, asked of the methods themselves (DataAPI's `levels`)
levels(x) = 1
levels(x::Vector{Int}) = 2
own(x) = which(levels, Tuple{typeof(x)}) !== which(levels, Tuple{Any})
m1(n::Int64) = string(own([1, 2]), own("a"), own(Any[n]))
m2(n::Int64) = string(which(sin, Tuple{Float64}) === which(sin, (Float64,)), hasmethod(levels, Tuple{Int}), hasmethod(sin, Tuple{String}))
end

module Stored
# a variable that a closure takes and that is assigned again is kept in a box, and what one box holds is no answer for another: that of `r` is
# gone once its method is optimized, that of `s` is not (ImageMorphology's SEBox{N}(ax; r))
const VALUES = Any[1, 2.5, "a", :b]
struct Shape{N}
    r::NTuple{N,Int}
end
@noinline shape(r) = (r = r isa Integer ? ntuple(_ -> r, 2) : r; Shape{2}(r))
@noinline call(f) = f()
function said(n)
    local s = "s"
    local f = () -> s
    s = string(VALUES[n], s)
    return call(f)
end
b1(n::Int64) = string(said(n), shape((n, 2n)).r)
b2(n::Int64) = string(said(n), shape(n).r)
# the same of a field any value may be in, by its constructor and by a store
struct Held
    x::Any
end
mutable struct Kept
    x::Any
end
const HELD, KEPT = Any[Held("h"), Held("i"), Held("j")], Any[Kept("k"), Kept("l"), Kept("m")]
put!(k::Kept, x) = (k.x = x; k)
@noinline held(n) = (h = Held((n, 2n)); h.x isa Tuple{Int,Int} ? h.x[2] : -1)
@noinline kept(n) = (k = put!(Kept("k"), (n, 3n)); k.x isa Tuple{Int,Int} ? k.x[2] : -1)
b3(n::Int64) = string(VALUES[n], HELD[n].x, held(n))
# and of an object no statement makes: a constant, by its name or as what a call answers
const ONE = Held(1)
@noinline one() = Held(1)
@noinline one(b) = b ? Held(1) : Held("z")
@noinline function constant(n)
    local h = n > 0 ? ONE : Held(n == 0 ? "a" : "b")
    return h.x isa Int ? 1 : 0
end
@noinline function answered(n)
    local h = n > 0 ? one() : Held(n == 0 ? "a" : "b")
    return h.x isa Int ? 1 : 0
end
@noinline function answered_of(n)
    local h = n > 0 ? one(true) : Held(n == 0 ? "a" : "b")
    return h.x isa Int ? 1 : 0
end
b5(n::Int64) = string(VALUES[n], HELD[n].x, constant(n))
b6(n::Int64) = string(VALUES[n], HELD[n].x, answered(n))
b7(n::Int64) = string(VALUES[n], HELD[n].x, answered_of(n))
b4(n::Int64) = string(VALUES[n], KEPT[n].x, kept(n))
end

@testset "tuples of open type are compared and hashed as native Julia's" begin
    texts_match(Compared; inputs = 1:4)
    texts_match(Added; inputs = 1:3)
end

@testset "zip, enumerate and a generator over a tuple of open type" begin
    texts_match(Held; inputs = 1:4)
end

@testset "one body for the tuples of a length, and a Ref for each place one is made" begin
    texts_match(Shared; inputs = 1:4)
end

@testset "a row put in columns of open types, and the columns widened" begin
    texts_match(Widened; inputs = 1:3)
end

@testset "which method a call of known types would run" begin
    texts_match(Methods; inputs = 1:1)
end

@testset "a method that takes a value apart, and one that passes it over" begin
    texts_match(Apart; inputs = 1:3)
end

@testset "a variable in a box, and a field of any type, beside others of their type" begin
    texts_match(Stored)
end

end # module
