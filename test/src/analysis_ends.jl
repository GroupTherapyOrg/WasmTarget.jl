# The type flow ends (src/julia/type_flow.jl): a program for each way it once grew with no end, or in a time that doubled with each step.
# Each against native Julia, with the types the compiler found checked as it runs (Config.assert_types).
module AnalysisEndsTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Grows
# values of many types, whose tuples have thousands of combinations
const MANY = Any[[1, 2], [1.5], ["a"], [true], ['c'], UInt8[1], Int32[1], view([1, 2, 3], 1:2), 1:3, Float32[1]]
const KINDS = Any[Int64, Float64, String, Bool, UInt8, Int32, Float32]
@noinline hide(x) = Ref{Any}(x)
total(t::Tuple) = sum(length, t)
total(t::Tuple{Vararg{AbstractVector}}, n) = sum(length, t) + n
# a method lookup of a tuple of unions, one in another
g1(n::Int64) = (t = (MANY[n], MANY[n+1], MANY[n+2], MANY[n+3]); string(total(t), t[1], t[4], total(t, n)))
# a method that calls itself with one argument less, a body for each combination of the rest (MAX_INSTANCES_PER_METHOD)
g2(n::Int64) = (t = hide((MANY[n], (MANY[n+1], (MANY[n+2], MANY[n+3], n))))[]; string(t[1], t[2][1], t[2][2][2], t[2][2][3]))
# types beside them, which the tuple's type says nothing of
g3(n::Int64) = (t = hide((KINDS[n], MANY[n], MANY[n+1], MANY[n+2], MANY[n+3]))[]; string(t[1], " ", t[2], t isa Tuple{DataType,Vector{Int64},Vararg} ? " int" : " other"))
# a value each step holds twice, which as many paths reach as there are steps doubled (flow_trace!)
function g4(n::Int64)
    local x = MANY[n]
    Base.Cartesian.@nexprs 24 i -> (x = hide((x, x))[]; x = i % 2 == n % 2 ? x[1] : x[2])
    return string(x)
end
# a tuple that holds itself one deeper at each turn (MAX_TUPLE_DEPTH)
function g5(n::Int64)
    local t = ()
    for i in 1:4n
        t = (MANY[mod1(i, 10)], t)
    end
    local depth = 0
    while t !== ()
        depth += length(t[1])
        t = t[2]
    end
    return string(depth)
end
# two that hold each other's last, and one that goes through a call: the same types whichever is asked for first
function g6(n::Int64)
    local t, s, d = (), (), 0
    for i in 1:3n
        t, s = (MANY[i % 5 + 1], s), (i, t)
    end
    while t !== ()
        d += t[1] isa Int64 ? t[1] : length(t[1])
        t = t[2]
    end
    return string(d)
end
function g7(n::Int64)
    local y = nothing
    for i in 1:n+2
        y = i % 3 == 0 ? hide((MANY[n], y))[] : (y, i)
    end
    return string(length(y), " ", y[2] isa Int64 ? y[2] : -1)
end
# one body for arrays of every type: what a read gives is what the arrays that reach it hold
const ARRAYS = Any[[1, 2], ["a", "b"], [1.5, 2.5], ['c', 'd'], Any[nothing, 3], [true, false], [:x, :y]]
@noinline item(@nospecialize(A::Array), i::Int) = A[i]
@noinline count_of(@nospecialize(A::Array)) = length(A)
g8(n::Int64) = string(item(ARRAYS[n], 1), " ", item(ARRAYS[n+1], 2))
function g9(n::Int64)
    local s = ""
    for A in ARRAYS
        s *= string(item(A, 1 + n % 2), count_of(A))
    end
    return s
end
g10(n::Int64) = try string(item(ARRAYS[n], 2n - 1)) catch e; e isa BoundsError ? "bounds" : "other" end
# a named tuple of named tuples, and the trie under a scope, whose iteration state holds the state before it (src/patch/hamt.jl)
function g11(n::Int64)
    local a = (; v = MANY[n])
    local b = (; a, w = MANY[n+1])
    local c = (; b, x = MANY[n+2])
    return string(length(c.b.a.v), " ", c.x)
end
const SCOPED = Base.ScopedValues.ScopedValue[Base.ScopedValues.ScopedValue(k) for k in 1:40]
g12(n::Int64) = Base.ScopedValues.with((SCOPED[k] => k * n for k in 1:10n)...) do
    local count, total = 0, 0
    for (key, value) in Core.current_scope().values
        # (Julia 1.14 runs a test set in a scope of its own, which the native answer finds here too)
        key in SCOPED || continue
        count += 1
        total += value::Int64
    end
    return string(count, " ", total)
end
# the scope entered by a method of any number of arguments, its caller's many given by a splat, one scope inside another
g13(n::Int64) = Base.ScopedValues.with((SCOPED[k] => 10k for k in 1:n)...) do
    local outer = sum(SCOPED[k][] for k in 1:5)
    local inner = Base.ScopedValues.with(() -> SCOPED[1][] + SCOPED[n+1][], (SCOPED[k] => -k for k in 1:n+1)...)
    return string(outer, " ", inner, " ", SCOPED[1][])
end
# the names of a type of its own at each step: refused, never followed without end (MAX_NAMED_DEPTH)
function endless(n::Int64)::Int64
    local s = nothing
    for i in 1:n
        s = (; parent = s, i)
    end
    local d = 0
    while s !== nothing
        d += s.i
        s = s.parent
    end
    return d
end
end

@testset "a program of many types is analysed in the end: $name" for name in (:g1, :g2, :g3, :g4, :g5, :g6, :g7, :g8, :g9, :g10, :g11, :g12, :g13)
    local text = getfield(Grows, name)
    local f = (n::Int64) -> text_hash(text(n))
    local bytes = W.compile(f, (Int64,); optimize = false, assert_types = true)
    for r in Main.WTChild.run_cases([Main.WTChild.RunCase("$name($n)", bytes, (Int64(n),), Main.WTChild.native_answer(f, (Int64(n),))) for n in 1:4])
        @test r.ok || (@info r.label r.why; false)
    end
end

# Julia 1.12.7 ends its process on the first of these: it reads a type it has just merged away (flow_united)
@testset "a union of tuples of open length is made without the type Julia merges away" begin
    @test W.flow_united(Any[Tuple{Int}, Tuple{String}, Tuple{Int,Int,Vararg{Int}}, Tuple{String,String,Vararg{String}}]) ==
        Union{Tuple{Int,Vararg{Int}},Tuple{String,Vararg{String}}}
    local kinds = (Int, String)
    local made = Any[Any[NTuple{n,T} for T in kinds for n in 0:2 if isodd(bits >> (n + 3(T === String)))] for bits in 0:63]
    for shorter in made, open in 1:3
        local members = Any[shorter; Any[Tuple{ntuple(_ -> T, open)...,Vararg{T}} for T in kinds]]
        local U = W.flow_united(members)
        @test all(any(m -> NTuple{n,T} <: m, members) == (NTuple{n,T} <: U) for T in kinds, n in 0:5)
    end
end
@testset "types without end are refused, with where they are made" begin
    local said = try
        W.compile(Grows.endless, (Int64,))
        ""
    catch e
        e isa W.RejectionError ? sprint(showerror, e) : rethrow()
    end
    @test occursin("a named tuple in endless(n::Int64)", said) && occursin("deep", said)
end

# a tuple of run-time length of more types than its own type may list (MAX_GATHERED_TYPES): Julia compares two such in a time that doubles with each
module Gathers
struct Kind{N} end
Base.length(::Kind{N}) where {N} = N
const KINDS = Any[Kind{n}() for n in 1:70]
@noinline hide(x) = Ref{Any}(x)[]
many(n::Int64)::Int64 = (t = tuple((hide(KINDS[i]) for i in 1:hide(n)::Int64)...); length(t[n]))
end
@testset "a splat of too many types, and an analysis of too much work, are refused with what grew" begin
    local said = try
        W.compile(Gathers.many, (Int64,))
        ""
    catch e
        e isa W.RejectionError ? sprint(showerror, e) : rethrow()
    end
    @test occursin("of values of 70 types ($(W.MAX_GATHERED_TYPES) at most)", said)
    local world = W.check_subset(Grows.g1, (Int64,), "g1", Base.get_world_counter())
    local flow = W.TypeFlow(Base.get_world_counter(), true, Any[], false, false, Base.IdSet{Method}())
    flow.walks = W.MAX_WALKS
    @test !W.resolve_open_calls!(flow, copy(world.codeinfos), met -> nothing)
    @test occursin("whose types still grew after $(W.MAX_WALKS) readings", something(flow.lost, ""))
end

@testset "a method lookup is given no union of many types" begin
    # what each takes by itself is what Julia's own lookup of the few finds
    local table = W.WasmMethodTable(Base.get_world_counter(), true)
    local flow = W.TypeFlow(Base.get_world_counter(), true, Any[], false, false, Base.IdSet{Method}())
    local lists(ts...) = Vector{Any}[collect(Any, t) for t in ts]
    for operands in (lists((typeof(length),), (Int64, String, Vector{Int64}, Tuple{Int64}, Dict{Int64,Int64}, UnitRange{Int64}, Nothing, Symbol, Set{Int64})),
                     lists((typeof(==),), (Int64, String, Missing), (Int64, Float64, String, Char, Bool, Nothing, Missing, Symbol, UInt8, Int32)))
        local found = Set(W.flow_candidates(operands, flow, table))
        for types in Iterators.product(operands...)
            local one = Core.Compiler.findall(Tuple{types...}, table; limit = 4)
            @test all(m -> m.method in found, one.matches)
        end
    end
end
end # module
