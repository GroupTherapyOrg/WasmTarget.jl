# An overlay stands for a method of Julia's own (src/patch/). A program's method for its own type, more specific than the overlay, is still the one
# called (src/julia/wasm_interpreter.jl hidden_methods), in a call that names the type and in one whose value only run time knows; and a method added
# after a first compile is called by the next.
module ProgramMethodsTest
using Test, WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module P
using Dates: Date, TimeType
import Dates: format
struct Chart; svg::Bool; end
Base.show(io::IO, ::MIME"image/svg+xml", c::Chart) = print(io, "<svg/>")
Base.showable(::MIME"image/svg+xml", c::Chart) = c.svg
struct Plain; n::Int64; end
Base.show(io::IO, ::MIME"image/svg+xml", c::Plain) = print(io, "<svg/>")
a1(n::Int64) = Int64(showable(MIME("image/svg+xml"), Chart(n > 1)))
a2(n::Int64) = Int64(showable("image/svg+xml", Chart(n > 1))) + 2 * showable(MIME("image/svg+xml"), Plain(n)) + 4 * showable(MIME("image/svg+xml"), n)
a3(n::Int64) = sum(x -> Int64(showable(MIME("image/svg+xml"), x)), Any[Chart(n > 1), Plain(n), n, "s"])
struct Poly <: Function; c::Float64; end
(p::Poly)(x) = p.c * x
Base.show(io::IO, ::MIME"text/plain", p::Poly) = print(io, "Poly(", p.c, ")")
b1(n::Int64) = length(repr("text/plain", Poly(Float64(n))))
b2(n::Int64) = length(sprint(show, "text/plain", Poly(Float64(n)))) + 100 * length(repr("text/plain", sin))
b3(n::Int64) = sum(f -> length(repr("text/plain", f)), Any[Poly(Float64(n)), sin])
struct Screen <: AbstractDisplay; on::Bool; end
Base.displayable(d::Screen, ::MIME"text/plain") = d.on
# a method that shows one type, or each of a family of types: a type only run time knows is shown by its own
struct Unit{S} end
struct Grid{N,T} end
struct Bare end
Base.show(io::IO, ::Type{Unit{S}}) where {S} = print(io, "<", S, ">")
Base.show(io::IO, ::Type{Bare}) = print(io, "bare!")
const UNITS = Any[Unit{:m}, Unit{:kg}, Bare, Int64, Grid{2,Unit{:s}}]
e1(n::Int64) = length(string(UNITS[n]))
e2(n::Int64) = length(string(Unit{:m}, Bare)) + 100 * length(sprint(showerror, TypeError(:f, "", UNITS[n], n)))
e3(n::Int64) = length(try convert(n > 1 ? Int8 : Bool, big(2)^70) catch e; sprint(showerror, e) end)
# a family's method takes a type with parameters left open, a union of types and the type of nothing too
abstract type Measure end
struct Meter{T} <: Measure end
struct Second <: Measure end
kind_of(::Type{T}) where {T<:Measure} = 1
kind_of(::Type) = 0
const KINDS = Type[Meter, Meter{Int64}, Second, Union{Meter{Int64},Second}, Int64, Union{}, Vector, Union{Int64,Second}]
f1(n::Int64) = sum(k -> 2^k * kind_of(KINDS[k]), n:length(KINDS))
# methods of the program's that are ambiguous for a call are so before an overlay, as before the method it stands for
struct Mark end
Base.showable(::MIME, ::Mark) = false
Base.showable(::MIME"application/x-mark", ::Any) = true
struct Wall <: AbstractDisplay end
Base.displayable(::AbstractDisplay, ::MIME"application/x-mark") = true
said(f::F) where {F} = try; Int64(f()); catch e; e isa MethodError ? 7 : 8; end
g1(n::Int64) = said(() -> showable(MIME("application/x-mark"), Mark())) + 10 * said(() -> showable(MIME("application/x-mark"), n)) + 100 * said(() -> showable(MIME("text/plain"), Mark()))
g2(n::Int64) = said(() -> displayable(Wall(), MIME("application/x-mark"))) + 10 * said(() -> displayable(TextDisplay(IOBuffer()), MIME("application/x-mark"))) + 100 * said(() -> displayable(TextDisplay(IOBuffer()), MIME("text/plain")))
g3(n::Int64) = said(() -> displayable(n > 1 ? TextDisplay(IOBuffer()) : Wall(), MIME("application/x-mark")))
# an extension's replacement of a standard library's method
struct Week <: TimeType; n::Int64; end
format(w::Week, f::AbstractString) = string("week ", w.n, " ", f)
d1(n::Int64) = length(format(Week(n), "ww")) + 100 * length(format(Date(2026, 1, n), "yyyy-mm"))
c1(n::Int64) = Int64(displayable(Screen(n > 1), MIME("text/plain")))
end

module Later
struct Box; n::Int64; end
Base.show(io::IO, ::MIME"image/png", b::Box) = print(io, b.n)
asked(n::Int64) = Int64(showable(MIME("image/png"), Box(n)))
end

# replacements added after a first compile, whose code holds what they stand for
module Late
@inline place(n::Int64) = n
asked(n::Int64) = place(n) + 10
outer(n::Int64) = asked(n) + 1000
beside(n::Int64) = n + 5
far(n::Int64) = Int64(hypot(Float64(3n), Float64(4n)))         # (by code of WasmTarget's image)
function none end
unanswered(n::Int64) = try; none(n); catch; 7; end
# calls of every kind, each with the replacement that takes it and what it then answers
struct Made; n::Int64; Made(n::Int64) = new(n); Made(s::String, n::Int64) = new(n + 600); end
struct Scale; by::Int64; end
(s::Scale)(n::Int64) = s.by * n
@noinline some(n::Int64) = n
@noinline some(s::String) = 1
@noinline wide(n::Int64) = n
@noinline named(n::Int64; more::Int64 = 1) = n + more
@noinline picked(n::Integer) = n
@noinline each_(n::Int64) = n
@noinline held(f::F, n::Int64) where {F} = f(n)
@noinline given(n::Int64) = n
const KINDS = [
    (:run_time, n -> sum(x -> some(x), Any[n, n, "a"]), :(some(n::Int64) = n + 100), 203),
    (:splat, n -> some((n,)...), :(some(n::Int64) = n + 200), 201),
    (:wider, n -> wide(n), :(wide(n) = 300), 300),
    (:named, n -> named(n; more = 2), :(named(n::Int64; more::Int64 = 1) = n + more + 400), 403),
    (:invoke, n -> invoke(picked, Tuple{Integer}, n), :(picked(n::Integer) = n + 500), 501),
    (:constructor, n -> Made(n).n, :(Made(n::Int64) = Made("", n)), 601),
    (:callable, n -> Scale(3)(n), :((s::Scale)(n::Int64) = 700), 700),
    (:broadcast, n -> sum(each_.([n, n])), :(each_(n::Int64) = n + 800), 1602),
    (:handed_on, n -> held(given, n), :(given(n::Int64) = n + 900), 901),
]
end

# a replacement the program chooses (@wasm_overlay) stands before its own method and before WasmTarget's, for the calls it takes
module Chosen
using WasmTarget
struct Chart end
struct Other end
Base.showable(::MIME"image/svg+xml", ::Union{Chart,Other}) = false
Base.showable(::MIME, ::Chart) = false
WasmTarget.@wasm_overlay Base.showable(::MIME"image/svg+xml", ::Chart) = true
asked(n::Int64) = Int64(showable(MIME("image/svg+xml"), Chart())) + 10 * Int64(showable(MIME("text/plain"), Chart())) + 100 * Int64(showable(MIME("image/svg+xml"), Other())) + 1000n
of_any(n::Int64) = Int64(showable(MIME("image/svg+xml"), Any[Chart(), Other(), "text"][n]))
end

@testset "a program's own replacement stands before all" begin
    for (f, ns, answers) in ((Chosen.asked, 0:1, (1, 1001)), (Chosen.of_any, 1:3, (1, 0, 0)))
        local (plain, optimized) = Main.WTVerdict._modules(W.compile, f, (Int64(1),))
        for (n, answer) in zip(ns, answers)
            local r = only(Main.WTChild.run_cases([Main.WTChild.RunCase("$f($n)", plain, (Int64(n),), Int64(answer); optimized)]))
            @test r.ok || (@info r.label r.why; false)
        end
    end
end

@testset "a replacement added after a compile reaches the code compiled before it" begin
    local answers(f, n, answer) = begin
        local (plain, optimized) = Main.WTVerdict._modules(W.compile, f, (Int64(1),))
        local r = only(Main.WTChild.run_cases([Main.WTChild.RunCase("$f($n)", plain, (Int64(n),), Int64(answer); optimized)]))
        r.ok || (@info r.label r.why; false)
    end
    # the code a compile would take for the function now, by whose it is
    local held(f, ours) = [ci for mi in Base.specializations(only(methods(f))) if isdefined(mi, :cache) for ci in cached(mi) if (ci.owner isa W.WasmCacheOwner) == ours && ci.max_world == typemax(UInt)]
    local cached(mi) = (out = [mi.cache]; while isdefined(out[end], :next); push!(out, out[end].next); end; out)
    local replace_(body) = Core.eval(Late, :($W.@wasm_overlay $body))
    local take_away(sig) = Base.delete_method(only(Base._methods_by_ftype(sig, W.EXT_METHOD_TABLE, -1, Base.get_world_counter())).method)

    @test answers(Late.outer, 1, 1011) && answers(Late.beside, 1, 6)
    Late.outer(1)
    local kept = held(Late.beside, true)
    @test !isempty(kept) && !isempty(held(Late.outer, true)) && !isempty(held(Late.outer, false))
    replace_(:(place(n::Int64) = n + 100))
    @test answers(Late.outer, 1, 1111) && answers(Late.asked, 1, 111)
    # what does not call it stays, and so does what Julia compiled for itself
    @test held(Late.beside, true) == kept && !isempty(held(Late.outer, false)) && Late.outer(1) == 1011
    # one added in its place, and then both taken away (Julia 1.12 and newer go back to the one before)
    replace_(:(place(n::Int64) = n + 200))
    @test answers(Late.outer, 1, 1211)
    for answer in (1111, 1011)
        take_away(Tuple{typeof(Late.place),Int64})
        @test answers(Late.outer, 1, answer)
    end

    @test answers(Late.far, 1, 5)
    replace_(:(Base.Math._hypot(x::Float64, y::Float64) = x + y))
    @test answers(Late.far, 1, 7)
    take_away(Tuple{typeof(Base.Math._hypot),Float64,Float64})
    @test answers(Late.far, 1, 5)

    for (kind, f, body, after) in Late.KINDS
        @testset "$kind" begin
            @test answers(f, 1, kind === :splat ? 101 : Base.invokelatest(f, 1))
            replace_(body)
            @test answers(f, 1, after)
        end
    end

    # a compile in the world before a replacement leaves code the next one is not to take
    replace_(:(beside(n::Int64) = n + 1000))
    Core.eval(Late, :(above(n::Int64) = beside(n) + 1))
    @test answers(Late.above, 1, 1002)
    take_away(Tuple{typeof(Late.beside),Int64})
    local world = Base.get_world_counter()
    replace_(:(beside(n::Int64) = n + 2000))
    Base.invokelatest(W.compile, Late.above, (Int64,); world)
    @test answers(Late.above, 1, 2002)

    # a call that no method took
    @test answers(Late.unanswered, 1, 7)
    replace_(:(none(n::Int64) = n + 300))
    @test answers(Late.unanswered, 1, 301)
end

@testset "a program's own methods stand before an overlay" begin
    programs_match(P)
    @testset "one added after a compile" begin
        for add in (false, true)
            add && Core.eval(Later, :(Base.showable(::MIME"image/png", b::Box) = b.n > 1))
            local (plain, optimized) = Main.WTVerdict._modules(W.compile, Later.asked, (Int64(1),))
            for n in Int64(1):Int64(2)
                local r = only(Main.WTChild.run_cases([Main.WTChild.RunCase("Later/$add($n)", plain, (n,), Base.invokelatest(Later.asked, n); optimized)]))
                @test r.ok || (@info r.label r.why; false)
            end
        end
    end
end

end # module
