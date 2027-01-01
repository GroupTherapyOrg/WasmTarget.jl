# An apply_type operand compile time knows, the UnionAll `RtvFoo` of `RtvFoo{T}`, is a key of the statement's cache
# (src/julia/classes.jl apply_type_cache), never a run-time value; the same UnionAll held as a value is one a run-time test
# may meet, answered from the module's tables (src/julia/runtime/rtutils.jl OpenTypeTables). Both answer as native.
# The program is dart_is/is4's shape: Foo{T} made at run time, its methods testing values against T.
module RunTimeTypeValues
using Test, WasmTarget
const W = WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
struct RtvFoo{T} end
rtv_is_t(::RtvFoo{T}) where {T} = "a string" isa T
rtv_is_list_t(::RtvFoo{T}) where {T} = Int64[0, 1, 2] isa Vector{<:T}
rtv_all(o) = Int64(rtv_is_t(o)) + 2 * Int64(rtv_is_list_t(o))
# RtvFoo{T} made at run time (apply_type, its head the UnionAll RtvFoo a compile-time key), beside a run-time type test
# of a type value only run time knows
@noinline rtv_value_at(k::Int64)::Any = k == 1 ? Int64(1) : "a"
rtv_elt(j::Int64) = j == 1 ? Int64 : String
rtv_main(n::Int64) = rtv_all(RtvFoo{n == 1 ? String : Int64}()) * 10 + Int64(isa(rtv_value_at(n), rtv_elt(n + 1)))
# the UnionAll RtvFoo returned as a value, beside the same run-time test: a value the runtime's test could meet
@noinline rtv_wrapper_at(j::Int64)::Any = j == 1 ? RtvFoo : Int64
rtv_held(n::Int64) = rtv_main(n) + (rtv_wrapper_at(n) === Int64 ? 2 : 0)
@testset "a UnionAll applied, and one held as a value, beside a run-time type test" begin
    local (p, o) = Main.WTVerdict._modules(W.compile, rtv_main, (Int64(1),))
    local cases = [Main.WTChild.RunCase("rtv_main($n)", p, (n,), Main.WTChild.native_answer(rtv_main, (n,)); optimized = o) for n in (Int64(1), Int64(2))]
    local (hp, ho) = Main.WTVerdict._modules(W.compile, rtv_held, (Int64(1),))
    append!(cases, [Main.WTChild.RunCase("rtv_held($n)", hp, (n,), Main.WTChild.native_answer(rtv_held, (n,)); optimized = ho) for n in (Int64(1), Int64(2))])
    for r in Main.WTChild.run_cases(cases)
        @test r.ok || (@info r.label r.why; false)
    end
end

# an object whose type is made of a value only run time knows, the constants it may be written in the program
include(joinpath(@__DIR__, "..", "programs.jl"))
module OfValues
@noinline one(x::Int64) = Val(x)
@noinline name(x::Symbol) = Val(x)
@noinline all_of(xs::Int64...) = Val(xs)
@noinline after(p::Symbol, xs::Int64...) = (p, Val(xs))
const OPEN = Any[all_of, sin]
v1(n::Int64)::Int64 = (v = one(n == 1 ? 3 : 4); v isa Val{3} ? 1 : v isa Val{4} ? 2 : 0)
v2(n::Int64)::Int64 = (v = name(n == 1 ? :a : :b); v isa Val{:a} ? 1 : v isa Val{:b} ? 2 : 0)
v3(n::Int64)::Int64 = (v = all_of(n == 1 ? 1 : 4, n == 1 ? 2 : 3); v isa Val{(1, 2)} ? 12 : v isa Val{(4, 3)} ? 43 : 0)
v4(n::Int64)::Int64 = (v = OPEN[1](n == 1 ? 1 : 2, 5); v isa Val{(1, 5)} ? 1 : v isa Val{(2, 5)} ? 2 : 0)
v5(n::Int64)::Int64 = (v = after(:p, n == 1 ? 1 : 2, 7, 8)[2]; v isa Val{(1, 7, 8)} ? 1 : v isa Val{(2, 7, 8)} ? 2 : 0)
end
# one value on several paths to the type made of it, each naming its type there
module Paths
@noinline touch(x::Int64)::Int64 = x
@noinline two(n::Int64) = n == 1 ? 1 : :a
@noinline three(n::Int64) = n == 1 ? 1 : n == 2 ? :a : 2
which(v)::Int64 = v isa Val{1} ? 10 : v isa Val{:a} ? 20 : v isa Val{2} ? 30 : 0
function p1(n::Int64)::Int64
    x = n == 1 ? 1 : :a
    local y::Union{Int64,Symbol}
    if x isa Int64; touch(x); y = x else touch(0); y = x end
    return which(y isa Int64 ? Val(y) : Val(y))
end
p2(n::Int64)::Int64 = (x = n == 1 ? 1 : :a; y = ifelse(n < 5, x, x); which(Val(y)))
function p3(n::Int64)::Int64
    x = three(n)
    local y::Union{Int64,Symbol}
    if x isa Int64; touch(x); y = x else touch(0); y = x end
    return which(Val(y))
end
# a loop that hands its last value on
function p4(n::Int64)::Int64
    x::Union{Int64,Symbol} = 1
    local s = 0
    for i in 1:n
        s = 100s + which(Val(x))
        x = x isa Int64 ? (i == 1 ? :a : 2) : two(i)
    end
    return s
end
end
# a value from one call of many types, made the type of an argument of another
module FromCall
@noinline pick(x::Int64)::Symbol = :a
@noinline pick(x::String)::Symbol = :b
@noinline pick(x::Float64)::Symbol = :c
@noinline pick(x::Bool)::Symbol = :d
@noinline pick(x::Char)::Symbol = :e
const ITEMS = Any[1, "hi", 2.5, true, 'x']
for (k, s) in enumerate((:a, :b, :c, :d, :e))
    @eval @noinline handle(a::Int64, b::Int64, ::Val{$(QuoteNode(s))})::Int64 = a + b + $k
    @eval @noinline first_of(::Val{$(QuoteNode(s))}, x::$(typeof(ITEMS[k])))::Int64 = 10 * $k
end
@noinline first_of(::Val, x)::Int64 = 7
q1(i::Int64)::Int64 = (s = pick(ITEMS[i])::Symbol; handle(i, i + 1, Val(s)))
q2(i::Int64)::Int64 = (x = ITEMS[i]; s = pick(x)::Symbol; first_of(Val(s), x))
q3(i::Int64)::Int64 = (s = pick(ITEMS[i])::Symbol; first_of(Val(s), ITEMS[6-i]))
end
# a loop's call takes a type made of what it answered the time before, and a type made in a `try` is read in its `catch`
module Loops
@noinline next_state(::Val{:a})::Symbol = :b
@noinline next_state(::Val{:b})::Symbol = :c
@noinline next_state(::Val{:c})::Symbol = :d
@noinline next_state(::Val{:d})::Symbol = :e
@noinline next_state(::Val{:e})::Symbol = :a
code(::Val{S}) where {S} = Int64(first(string(S)))
s1(n::Int64)::Int64 = (x = Val(:a); for _ in 1:n; s = next_state(x)::Symbol; x = Val(s); end; x isa Val{:b} ? 1 : 0)
s2(n::Int64)::Int64 = (x = Val(:a); t = 0; for _ in 1:n; x = Val(next_state(x)::Symbol); t = 10t + (x isa Val{:a} ? 1 : x isa Val{:b} ? 2 : x isa Val{:c} ? 3 : x isa Val{:d} ? 4 : 5); end; t)
s3(n::Int64)::Int64 = (x = Val(:a); y = Val(:c); for k in 1:n; a, b = next_state(y)::Symbol, next_state(x)::Symbol; x = Val(a); y = isodd(k) ? Val(b) : y; end; (x === y) + 2 * (x isa Val{:e}))
end
# the types that `fieldtype` answers, and those a method for a family of types takes
module Families
@noinline tag(::Type{Real}) = 1
@noinline tag(::Type{String}) = 2
@noinline tag(::Type{Float64}) = 3
@noinline tag(::Type{Bool}) = 4
@noinline tag(::Type) = 5
# the type of a field of a tuple type that is not concrete
t2(n::Int64)::Int64 = (T = fieldtype(Tuple{Real,String,Float64,Bool}, n); tag(T))
t3(n::Int64)::Int64 = (T = fieldtype(Tuple{Union{Int64,Missing},String,Float64,Bool}, n); T === String ? 2 : 10 * tag(T))
t4(n::Int64)::Int64 = (T = fieldtype(@NamedTuple{a::Integer, b::String, c::Any, d::Bool}, n); tag(T))
t5(n::Int64)::Int64 = try; tag(fieldtype(Tuple{Real,String,Float64,Bool}, n + 1)); catch e; e isa BoundsError ? -1 : -2; end
# a family of types, one of them a tuple's that nothing else names
struct Held; v::Int64; end
@noinline classify(::Type{NTuple{3,T}}) where {T} = 1
@noinline classify(::Type) = 2
function t6(k::Int64)::Int64
    p = (Held(k), Held(k), Held(k))
    x = k == 1 ? p : k == 2 ? k : k == 3 ? 1.0 : k == 4 ? true : 'a'
    t = k == 5 ? typeof((Int64[k]...,)) : typeof(x)
    return classify(t)
end
end
# a type made in a `try` and asked for in its `catch` is a value only run time knows: refused, not dropped
module Caught
@noinline pick_sym(flag::Bool)::Symbol = flag ? :a : :b
@noinline sink(@nospecialize(x))::Nothing = (x === nothing && error("bad"); nothing)
function s4(n::Int64)::Int64
    s = pick_sym(isodd(n))
    local T::Any = Int64
    try
        T = Val{s}
        sink(T())
        n > 2 && error("boom")
    catch
        return T === nothing ? 1 : T === Int64 ? 2 : T === Val{:a} ? 3 : 4
    end
    return T === Val{:a} ? 5 : 6
end
end
# so is a named tuple's type whose names only run time knows, and a tuple's that ends in a `Vararg` only run time knows
module RunTimeNames
# (a value a loop's own type is made of, read from a tuple that holds the last)
function g4(n::Int64)::Int64
    x = Val(:a)
    for i in 1:n
        t = (x, :b)
        y = getfield(t, (i & 1) + 1)
        if y isa Symbol
            x = Val(y)
        end
    end
    return x isa Val{:b} ? 1 : 0
end
g2(n::Int64)::Bool = (x = n > 1 ? n : string(n); T = Tuple{typeof(x),Vararg{typeof(x)}}; x isa fieldtype(T, 1))
@noinline get_names(b::Bool) = b ? (:a,) : (:b,)
g1(n::Int64)::Bool = (x = n > 1 ? n : string(n); T = NamedTuple{get_names(n > 2),Tuple{typeof(x)}}; x isa fieldtype(T, 1))
end
# the type of a field of a type made as the program runs
module MadeFields
g3(n::Int64)::Bool = (x = n > 1 ? n : string(n); T = Pair{typeof(x),Int64}; x isa fieldtype(T, 1))
end
# a type's hash, which a table made as the program compiled is looked up by
module Hashes
const TABLE = Dict{Type,Int64}(Int64 => 1, Union{} => 42, Union{Int64,Nothing} => 5, Vector => 6)
const TYPES = Type[Int64, Float64, String, Union{Int64,Nothing}, Union{}, Vector]
h1(k::Int64)::Int64 = get(TABLE, TYPES[k], -1)
h2(k::Int64)::Int64 = Int64(hash(TYPES[k]) == hash(Union{})) + 2 * Int64(TYPES[k] in Set{Type}([Int64, Union{}]))
end
@testset "a type made of a run-time value, and a type's hash, as native Julia" begin
    programs_match(OfValues; inputs = 1:2)
    programs_match(Paths; inputs = 1:4)
    programs_match(FromCall; inputs = 1:5)
    programs_match(Loops; inputs = 1:6)
    programs_match(Families; inputs = 1:4)
    programs_match(MadeFields; inputs = 1:3)
    for f in (Caught.s4, RunTimeNames.g1, RunTimeNames.g2, RunTimeNames.g4)
        @test occursin("rejects", try W.compile(f, (Int64,)); "" catch e; sprint(showerror, e) end)
    end
    programs_match(Hashes; inputs = 1:6)
end

# a type made of a number the length of an array gives, seven of them, past what Julia splits a call by: how ForwardDiff picks how many derivatives one
# pass carries, and what DifferentiationInterface and NonlinearSolve hold of it
module Chunks
struct Chunk{N} end
@inline function Chunk(n::Int)
    n >= 12 && return Chunk{12}()
    n >= 8 && return Chunk{8}()
    n >= 4 && return Chunk{4}()
    n == 3 && return Chunk{3}()
    n == 2 && return Chunk{2}()
    n == 1 && return Chunk{1}()
    return Chunk{0}()
end
struct Dual{T,N}; x::T; p::NTuple{N,T}; end
struct Config{T,N,D}; seeds::NTuple{N,T}; duals::D; end
Config(x::Vector{T}, ::Chunk{N}) where {T,N} = Config{T,N,Vector{Dual{T,N}}}(ntuple(i -> T(i), Val(N)), Vector{Dual{T,N}}(undef, length(x)))
abstract type Prep{S} end
struct OnePrep{S,C,D} <: Prep{S}; _sig::Val{S}; config::C; contexts::D; end
struct Constant{T}; data::T; end
signature(f, x, contexts::Vararg{Constant,C}; strict::Val{S}) where {C,S} = S ? Val(typeof((f, x, contexts))) : Val(Nothing)
dual_type(::Config{T,N}) where {T,N} = Dual{T,N}
like(::Type{D}, c::Constant) where {D} = D
translate(::Type{D}, contexts::NTuple{C,Constant}) where {D<:Dual,C} = map(c -> similar([1.0], D), contexts)
function prepare(strict::Val, f::F, x, contexts::Vararg{Constant,C}) where {F,C}
    _sig = signature(f, x, contexts...; strict)
    config = Config(x, Chunk(length(x)))
    return OnePrep(_sig, config, translate(dual_type(config), contexts))
end
use(p::OnePrep{S,C,D}) where {S,C<:Config{T,N},D} where {T,N} = string(N, " ", sum(p.config.seeds), " ", length(p.config.duals), " ", length(p.contexts))
@noinline go(f, x, p) = use(prepare(Val(true), f, x, Constant(p)))
square(u, p) = u .* u .- p
struct Wrapped{F}; f::F; end
(w::Wrapped)(u, p) = w.f(u, p)
c1(n::Int64) = go(square, collect(1.0:n), 1.0)
c2(n::Int64) = go(Wrapped(square), collect(1.0:n), 1.0 + n)
mutable struct Cache{F,P}; f::F; prep::P; end
@noinline cached(f, x, p) = Cache(f, prepare(Val(true), f, x, Constant(p)))
c3(n::Int64) = (c = cached(Wrapped(square), collect(1.0:n), 1.0 + n); use(c.prep))
type_of(::Chunk{N}) where {N} = Dual{Float64,N}
size1(::Type{D}) where {D} = sizeof(D)
size2(::Type{D}) where {D<:Dual} = sizeof(D)
size3(::Type{D}, c::NTuple{C,Any}) where {D,C} = sizeof(D) + C
size4(::Type{D}, c::NTuple{C,Any}) where {D,C} = length(map(x -> similar([1.0], D), c))
size5(::Type{D}, c::NTuple{C,Any}) where {D<:Dual,C} = length(map(x -> similar([1.0], D), c))
size6(::Type{D}) where {D} = string(similar([1.0], D) isa Vector{D})
a1(n::Int64) = string(size1(type_of(Chunk(n))))
a2(n::Int64) = string(size2(type_of(Chunk(n))))
a3(n::Int64) = string(size3(type_of(Chunk(n)), (n,)))
a4(n::Int64) = string(size4(type_of(Chunk(n)), (n,)))
a5(n::Int64) = string(size5(type_of(Chunk(n)), (n,)))
a6(n::Int64) = size6(type_of(Chunk(n)))
end
@testset "a type made of one of many numbers" begin texts_match(Chunks) end
end
