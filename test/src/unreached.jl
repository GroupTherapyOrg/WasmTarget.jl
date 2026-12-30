# Code behind a test that the types reaching it decide: what the type flow finds never to run asks nothing of the program, and what it finds
# to run, late or by an exception, is there (src/julia/type_flow.jl flow_alive!). Against native Julia.
module UnreachedTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

# each has code no compile could make, a type of a run-time tuple's own, behind a test no run passes
module Skipped
const VS = Any[1, 2.5, "a", true, 'c', 0x01, Int32(3)]
@noinline lost(v) = (T = typeof(Tuple(v)); string(T, length(Vector{T}(undef, 2))))
mutable struct Options
    filter::Any
    limit::Any
end
@noinline kept(@nospecialize(rows), v) = rows === nothing ? string(length(v)) : lost(v)
u1(n::Int64) = string(kept(nothing, VS[1:n]), "all")
@noinline by_option(o::Options, v) = o.filter !== nothing ? lost(v) : string(o.limit, length(v))
u2(n::Int64) = string(by_option(Options(nothing, n), VS), by_option(Options(nothing, "none"), VS))
@noinline by_kind(@nospecialize(x), v) = x isa AbstractString ? lost(v) : string(x)
u3(n::Int64) = string(by_kind(n, VS), by_kind(Any[n, 2.5][1 + n % 2], VS))
@noinline by_two(@nospecialize(x), @nospecialize(y), v) = (x === nothing || y !== nothing) ? string(length(v)) : lost(v)
u4(n::Int64) = string(by_two(nothing, n, VS), by_two(n, "y", VS))
end

# each has a branch that opens only for what a later statement, a later turn of a loop, another function or an exception brings
module Opened
const VS = Any[1, 2.5, "a", true, 'c', 0x01, Int32(3)]
mutable struct Box
    held::Any
end
@noinline show_it(@nospecialize(x)) = string("<", x, ">")
@noinline fill!(b::Box, i) = (b.held = VS[i]; nothing)
@noinline seen(b::Box) = b.held === nothing ? "none" : show_it(b.held)
o1(n::Int64) = (last = Ref{Any}(nothing); out = ""; for i in 1:n; last[] === nothing || (out *= show_it(last[])); last[] = VS[i]; end; out)
o2(n::Int64) = (b = Box(nothing); a = seen(b); n > 2 && fill!(b, n); string(a, seen(b)))
@noinline risky(i) = i > 3 ? throw(ArgumentError(string(i))) : i
o3(n::Int64) = (b = Box(nothing); try; risky(n); catch e; b.held = e; end; b.held isa ArgumentError ? string("caught ", b.held.msg) : seen(b))
o4(n::Int64) = (b = Box(nothing); for i in 1:n; t = b.held; t isa Int ? (b.held = "s$t") : t isa String ? (b.held = 'c') : (b.held = i); end; show_it(b.held))
end

@testset "code no run reaches asks nothing" begin
    texts_match(Skipped; inputs = 1:4)
end

@testset "code reached late" begin
    texts_match(Opened; inputs = 1:6)
end

# the same code, once a run may reach it, is refused as before
module Reached
using ..Skipped: kept, VS
r1(n::Int64) = string(kept(n > 100 ? VS[n] : nothing, VS[1:n]), "all")
end
@testset "code a run may reach is still refused" begin
    local why = try
        W.compile(W.Entry(Reached.r1, (Int64,)); config = W.Config(; optimize = false))
        "it was compiled"
    catch e
        sprint(showerror, e)
    end
    @test occursin("lost", why)
end

end # module
