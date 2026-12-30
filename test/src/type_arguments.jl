# Functions given a type as a value, where Julia makes one body for every type: what they answer may be of a type made of the one
# given, which that body cannot name (Core.Compiler.compileable_specialization, src/julia/wasm_interpreter.jl). FiniteDiff's
# GradientCache is written so. Against native Julia.
module TypeArgumentsTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Caches
struct Cache{A,F,T}; a::A; b::Vector{Float64}; end
function cache(x, fd = Val(:forward), T = eltype(x))
    fd isa Type && (fd = fd())
    a = zero(x)
    for k in eachindex(x)
        a[k] = fd == Val(:forward) ? x[k] : -x[k]
    end
    Cache{typeof(a),fd,T}(a, x)
end
@noinline kinds(c::Cache{A,F,T}) where {A,F,T} = string(F, T, c.a)
a1(n::Int64) = kinds(@noinline cache([1.0, n], Val{:forward}, Float64))
a2(n::Int64) = (c = @noinline cache([1.0, n], Val{:forward}, Float64); d = @noinline cache([1.0, n], Val{:forward}, Float32); string(kinds(c), kinds(d)))
a3(n::Int64) = (c = @noinline cache([1.0, n]); d = @noinline cache([2.0, n], Val(:central), String); string(kinds(c), kinds(d)))
a4(n::Int64) = kinds(@noinline cache([1.0, n], Val(:central), Vector{Union{Int,Nothing}}))
end

# a type picked among more than a call is split over, handed on by a keyword call's method, which takes it as any type (CSV's columns)
module Picked
detect(i::Int) = i == 1 ? Int64 : i == 2 ? Float64 : i == 3 ? String : i == 4 ? Bool : i == 5 ? UInt8 : i == 6 ? Int128 : i == 7 ? Missing : Char
build(::Type{T}, n::Int) where {T} = T === Missing ? 1 : length(Vector{T}(undef, n)) + sizeof(T === String ? Int8 : T)
sized(::Type{T}, n::Int; more::Int = 1) where {T} = build(T, n) + more
b1(n::Int64) = (v = Type[detect(i) for i in 1:n]; s = 0; for j in 1:n; s += sized(v[j], 3; more = n); end; string(s))
b2(n::Int64) = (v = Type[detect(i) for i in 1:n]; out = zeros(Int, n); f = j -> (out[j] = sized(v[j], 3; more = n)); foreach(f, 1:n); string(sum(out)))
end

# a type made of one picked as the program runs (CSV's columns, checked for being of theirs)
module Applied
struct Column{T}; values::Vector{T}; end
struct Pairs{T,N}; values::Vector{T}; end
pick(i::Int) = i % 5 == 0 ? Int64 : i % 5 == 1 ? Float64 : i % 5 == 2 ? String : i % 5 == 3 ? Bool : Char
column(::Type{T}, n) where {T} = Column{T}(Vector{T}(undef, n))
kind(::Type{T}, c::Union{Column{T},Pairs{T,2}}) where {T} = string(T, " ", length(c.values))
const TYPES = Type[Int64, Float64, String, Bool, Char, UInt8, Missing]
d1(n::Int64) = (out = ""; cs = Any[column(pick(i), 2) for i in 1:4]; for i in 1:4; T = pick(i + (n == 9 && i == 3)); out *= cs[i] isa Column{T} ? kind(T, cs[i]::Union{Column{T},Pairs{T,2}}) : "other"; end; out)
d2(n::Int64) = (T = TYPES[n%7+1]; string(Column{T}, " ", Union{T,Missing}, " ", Pairs{T,3} === Pairs{TYPES[n%5+1],3}))
end
# a type made of a value picked as the program runs, a constant of the program (PrettyTables' `Val(backend)`)
module Chosen
@noinline named(::Val{:text}, n) = "text $n"
@noinline named(::Val{:html}, n) = "html $n"
@noinline named(::Val{x}, n) where {x} = "other $x $n"
@noinline pick(n) = n == 1 ? :text : n == 2 ? :html : n == 3 ? :latex : :auto
@noinline shown(io, backend::Symbol, n) = (backend === :auto && (backend = :text); print(io, named(Val(backend), n)))
e1(n::Int64) = (io = IOBuffer(); for k in 1:4; shown(io, pick(k + n - n), n); print(io, "|"); end; String(take!(io)))
e2(n::Int64) = string(named(Val(n > 2), n), named(Val(isodd(n) ? :text : :b), n))
struct Of{x} end
@noinline kind(::Of{3}) = "three"
@noinline kind(::Of{x}) where {x} = string("of ", x)
e3(n::Int64) = kind(Of{n == 3 ? 3 : 4}())
# a method that is another's fallback, its answer a constant or nothing
@noinline asked(x::Int) = nothing
@noinline asked(x::String) = :html
@noinline asked(x::Symbol) = :latex
const GIVEN = Any[1, "a", :b]
e4(n::Int64) = named(Val(something(asked(GIVEN[n]), :text)), n)
# the same where the answer's type is not known (and a branch for one nothing gives, `something` of a Some)
@noinline or_text(@nospecialize(x)) = something(asked(x), :text)
e5(n::Int64) = named(Val(or_text(GIVEN[n])), n)
end
of_no_constant(n::Int64) = string(Val(Symbol("a", n)))
@testset "a type made of a value picked at run time" begin
    texts_match(Chosen; inputs = 1:3)
    # a value the program makes is no constant of it: refused as the program is compiled
    @test_throws "a type made at run time" W.compile(of_no_constant, (Int64,))
end

@testset "a type made of one picked at run time" begin
    texts_match(Applied; inputs = 7:10)
end

@testset "a type picked among many, through a keyword call" begin
    texts_match(Picked; inputs = 7:8)
end

@testset "a type given as a value, in the type of the answer" begin
    texts_match(Caches; inputs = 1:3)
end

end # module
