# Julia's finalizers and weak references over what the host's collector offers a module (src/julia/runtime/gc.jl): `finalize(x)` runs an
# object's finalizers, the last registered first, once each, one that raises reported and passed over; a WeakRef answers its
# object while it lives, compares and hashes by it, and a WeakKeyDict holds by it. Each against native Julia. That an object no longer
# used is let go, with what was registered for it, is read from the host.
module FinalizerTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Finalizers
mutable struct Cell; v::Int64; end
mutable struct Other; s::String; end
const LOG = Int64[]
note(o::Cell) = (push!(LOG, o.v); nothing)
twice(o::Cell) = (push!(LOG, 2 * o.v); nothing)
note(o::Other) = (push!(LOG, ncodeunits(o.s)); nothing)
digits_of(v) = foldl((a, b) -> 100a + b, v; init = 0)
# the last registered runs first; the second call finds none
function a1(n::Int64)
    empty!(LOG)
    local o, p = Cell(n), Cell(n + 5)
    finalizer(note, o) === o || return -1
    finalizer(twice, o); finalizer(note, p); finalizer(x -> push!(LOG, 9), o)
    finalize(o)
    push!(LOG, 50)
    finalize(o); finalize(p)
    return digits_of(LOG)
end
# registered, never run
a2(n::Int64) = (empty!(LOG); o = Cell(n); finalizer(note, o); o.v + length(LOG))
# of two types, and one that registers another as it runs
function a3(n::Int64)
    empty!(LOG)
    local o, s = Cell(n), Other("a"^n)
    finalizer(note, s)
    finalizer(x -> (finalizer(twice, x); push!(LOG, 1)), o)
    finalize(s); finalize(o); finalize(o)
    return digits_of(LOG)
end
# one that raises goes no further, and the next runs
a4(n::Int64) = (empty!(LOG); o = Cell(n); finalizer(x -> error("in a finalizer"), o); finalizer(note, o); finalize(o); digits_of(LOG))
# what no finalizer can be registered for
a5(n::Int64) = try finalizer(identity, (n, n)); 0 catch e; e isa ErrorException ? ncodeunits(e.msg::String) : -1 end
# one whose code Julia resolved but did not inline, a count of owners kept beside the object (PooledArrays.jl)
mutable struct Pool; v::Vector{Int64}; owners::Threads.Atomic{Int}; end
pooled(v, owners) = (p = Pool(v, owners); finalizer(x -> Threads.atomic_sub!(x.owners, 1), p); p)
a6(n::Int64) = (c = Threads.Atomic{Int}(n); p = pooled([n], c); q = pooled([n], c); r = 10c[]; finalize(p); finalize(q); r + c[] + sum(p.v))
end

module Weak
mutable struct Cell; v::Int64; end
const KEPT = Any[]
keep(x) = (push!(KEPT, x); x)
b1(n::Int64) = (o = keep(Cell(n)); w = WeakRef(o); GC.gc(); (w.value::Cell).v + 100 * Int64(w.value === o))
b2(n::Int64) = (w = WeakRef(); Int64(w.value === nothing) + 2 * Int64(WeakRef(nothing) == w))
function b3(n::Int64)
    local s, t = keep(string("k", n)), keep(string("k", n))
    local v, w = WeakRef(s), WeakRef(t)
    return Int64(v == w) + 2 * Int64(v == t) + 4 * Int64(s == w) + 8 * Int64(hash(v) == hash(s)) + 16 * Int64(v === w) + 32 * Int64(isequal(v, w))
end
b4(n::Int64) = (w = WeakRef(keep(Cell(n))); w.value = keep(Cell(n + 1)); x = (w.value::Cell).v; w.value = nothing; x + 10 * Int64(w.value === nothing))
function b5(n::Int64)
    local d = WeakKeyDict{Cell,Int64}()
    local cells = [keep(Cell(i)) for i in 1:40]
    for c in cells; d[c] = c.v * n; end
    for c in cells[1:2:end]; delete!(d, c); end
    return sum(values(d)) + 1000 * length(d) + 100000 * Int64(haskey(d, cells[2])) + 200000 * Int64(haskey(d, cells[1])) + get(d, cells[4], 0)
end
b6(n::Int64) = ncodeunits(repr(WeakRef(keep(string("text ", n)))))
b7(n::Int64) = (w = WeakRef(keep(n > 1 ? Cell(n) : "s")); v = w.value; v isa Cell ? v.v : v isa String ? 100 : -1)
# the field itself, read and written by the builtins
b8(n::Int64) = (w = WeakRef(keep(Cell(n))); x = (getfield(w, :value)::Cell).v; setfield!(w, :value, keep(Cell(n + 5))); x + 10 * (getfield(w, 1)::Cell).v + 100 * (w.value::Cell).v)
end

module Released
mutable struct Cell; v::Int64; data::Vector{Int64}; end
const WEAK = WeakRef[]
const TABLE = WeakKeyDict{Cell,Int64}()
make(n::Int64)::Int64 = (for i in 1:n; c = Cell(i, zeros(Int64, 1000)); finalizer(identity, c); push!(WEAK, WeakRef(c)); TABLE[c] = i; end; length(WEAK))
alive()::Int64 = count(w -> w.value !== nothing, WEAK)
kept()::Int64 = TABLE.ht.count
end

@testset "finalize runs an object's finalizers as native Julia does" begin
    programs_match(Finalizers; inputs = 1:3)
end

# a task's result, of a type known only as it runs, printed in a program that has a finalizer
module Printed
mutable struct Held; x::Int64; Held(x) = finalizer(h -> (h.x = 0; nothing), new(x)); end
function a1(n::Int64)::Int64
    local h = Held(n)
    local t = @async h.x > 1 ? h : 2.5
    local said = codeunits(string(fetch(t))::String)
    finalize(h)
    return 10 * foldl((a, b) -> (31a + b) % 1000003, said; init = 0) + h.x
end
end

@testset "a task's result is printed in a program that has a finalizer" begin
    programs_match(Printed; inputs = 1:3)
end

@testset "weak references answer as native Julia's" begin
    programs_match(Weak; inputs = 1:3)
end

@testset "an object no longer used is let go, with its finalizers, its weak references and its table's entry" begin
    local bytes = W.compile([W.Entry(Released.make, (Int64,)), W.Entry(Released.alive, ()), W.Entry(Released.kept, ())])
    mktempdir() do dir
        write(joinpath(dir, "m.wasm"), bytes)
        write(joinpath(dir, "m.mjs"), """
        import { makeJuliaHost } from '$(Sys.iswindows() ? "file:///" : "file://")$(replace(joinpath(dirname(pathof(W)), "js", "julia_host.mjs"), '\\' => '/'))';
        import fs from 'fs';
        const module = await WebAssembly.compile(fs.readFileSync(new URL('m.wasm', import.meta.url)), { builtins: ['js-string'] });
        const host = makeJuliaHost(module);
        const { exports } = await WebAssembly.instantiate(module, host.imports);
        exports.make(100n);
        // a reference read or made is kept until the call's turn of the event loop ends
        for (let i = 0; i < 5; i++) { await new Promise((r) => setTimeout(r, 0)); gc(); }
        const alive = exports.alive();
        exports.make(100n);
        console.log(alive < 5n, exports.kept() < 150n);
        """)
        @test readchomp(`node --expose-gc $(joinpath(dir, "m.mjs"))`) == "true true"
    end
end

end # module
