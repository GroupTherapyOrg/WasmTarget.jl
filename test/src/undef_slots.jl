# What a slot holds that nothing was stored in, a memory's element or an object's field: against native.
# Julia clears an isbits union's bytes and its selector, so it reads as the union's first type; an atomic union is a
# reference, and #undef. (No case asks for the bits of a plain number left undefined: Julia leaves those arbitrary.)
module UndefSlotsTest
using Test, WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))

module Cases
const Opt, Num, Three = Union{Missing,Float64}, Union{Int64,Float64}, Union{Missing,Nothing,Int8}
read(n::Int64)::Int64 = (v = Vector{Opt}(undef, n); x = isassigned(v, 1) ? v[1] : 0.0; x === missing ? 1 : 2)
@noinline text(t::Tuple) = string(t)
splat(n::Int64)::Int64 = (v = Vector{Num}(undef, n); t = Tuple(v); 10 * length(text(t)) + (t[1] isa Int64 ? 1 : t[1] isa Float64 ? 2 : 3))
grown(n::Int64)::Int64 = (v = Opt[1.0]; resize!(v, n + 1); (v[1] === 1.0) + 2 * (v[n+1] === missing))
alike(n::Int64)::Int64 = count(ismissing, similar([1.0, missing], n + 1))
shown(n::Int64)::Int64 = sum(Int, codeunits(string(Vector{Opt}(undef, n))))
three(n::Int64)::Int64 = (v = Vector{Three}(undef, n); x = v[n]; x === missing ? 1 : x === nothing ? 2 : 3)
square(n::Int64)::Int64 = sum(ismissing.(Matrix{Union{Missing,Bool}}(undef, n, 2)))
copied(n::Int64)::Int64 = (v = Vector{Opt}(undef, n + 1); v[1] = 2.0; w = copy(v); (w[1] === 2.0) + 2 * (w[n+1] === missing) + 4 * isequal(v, w))

mutable struct Part; a::Int64; x::Opt; y::Num; Part(a) = new(a); Part(a, x) = new(a, x); end
field(n::Int64)::Int64 = (s = Part(n); isdefined(s, :x) + 2 * (s.x === missing) + 4 * (s.y isa Float64))
given(n::Int64)::Int64 = (s = n == 1 ? Part(n) : Part(n, 3.0); s.x === missing ? 1 : (s.x = missing; s.x === missing) ? 2 : 3)
const HELD = Part(4)
held(n::Int64)::Int64 = (HELD.x === missing) + 2 * (HELD.y isa Float64) + HELD.a * n
struct Fixed; a::Int64; x::Opt; Fixed(a) = new(a); end
same(n::Int64)::Int64 = (Fixed(n) === Fixed(n)) + 2 * (Fixed(n).x === missing) + 4 * (Fixed(n) === Fixed(n + 1))
# a type of bits with a union in a field, the first of a union too
struct Row; id::Int64; val::Opt; n::Union{Nothing,Int8}; end
struct Deep; r::Row; c::ComplexF32; s::Union{Row,Nothing}; end
struct Opted; x::Opt; end
mutable struct Box; a::Int64; b::Opted; d::Deep; Box(a) = new(a); end
pairs_of(n::Int64)::Int64 = (v = [1 => Float64(n), 2 => missing]; length(v) + 4 * (v[2].second === missing) + 8 * (v[1].second === Float64(n)))
collected(n::Int64)::Int64 = sum(p -> p.second === missing ? 10 : p.first, collect(Dict{Int64,Opt}(1 => 2.0, 2 => missing, 3 => n)))
rows(n::Int64)::Int64 = (v = Vector{Row}(undef, n + 1); v[1] = Row(1, 2.0, Int8(4)); (v[1].val === 2.0) + 2 * (v[2].val === missing) + 4 * (v[2].n === nothing) + 8 * (v[1].n === Int8(4)) + 16 * length(copy(v)))
deep(n::Int64)::Int64 = (v = Vector{Deep}(undef, n); (v[1].r.val === missing) + 2 * (v[1].s === nothing) + 4 * (v[1].r.n === nothing))
boxed(n::Int64)::Int64 = (b = Box(n); (b.b.x === missing) + 2 * (b.d.r.val === missing) + 4 * (b.d.s === nothing))
first_of(n::Int64)::Int64 = (v = Vector{Union{Opted,Int64}}(undef, n); x = v[1]; x isa Opted ? 1 + (x.x === missing) : 3)
wrapped(n::Int64)::Int64 = (v = Some{Opt}[Some{Opt}(1.0)]; resize!(v, n + 2); (v[n+2].value === missing) + 2 * (v[1].value === 1.0))
mutable struct Address; p::Ptr{Int64}; n::Int64; Address() = new(); end
address(n::Int64)::Int64 = (q = Address(); (q.p == C_NULL || q.p != C_NULL) + 2 * isdefined(q, :p))

mutable struct Cell; @atomic x::Union{Nothing,Int64}; @atomic y::Num; Cell() = new(); end
const EMPTY = Cell()
raises(f)::Bool = try; f(); false; catch e; e isa UndefRefError; end
cell(n::Int64)::Int64 = (c = Cell(); isdefined(c, :x) + 2 * isdefined(c, :y) + 4 * raises(() -> @atomic c.x) + 8 * raises(() -> @atomic c.y))
filled(n::Int64)::Int64 = (c = Cell(); n == 1 ? (@atomic c.x = nothing) : (@atomic c.x = n); isdefined(c, :x) + 2 * ((@atomic c.x) === nothing) + 4 * isdefined(c, :y))
empty(n::Int64)::Int64 = isdefined(EMPTY, :x) + 2 * isdefined(EMPTY, :y) + 4 * raises(() -> @atomic EMPTY.x)
once(n::Int64)::Int64 = (c = Cell(); a = @atomiconce c.x = n; b = @atomiconce c.x = n + 1; a + 2 * b + 4 * something(@atomic c.x))
elements(n::Int64)::Int64 = (m = Core.GenericMemory{:atomic,Union{Nothing,Int64},Core.CPU}(undef, 2); k = Core.GenericMemory{:atomic,Num,Core.CPU}(undef, 2);
    isassigned(m, n) + 2 * isassigned(k, n) + 4 * raises(() -> Core.memoryrefget(memoryref(m, n), :sequentially_consistent, true)) + 8 * raises(() -> Core.memoryrefget(memoryref(k, n), :sequentially_consistent, true)))
end

@testset "$f answers as native Julia" for (f, n) in ((Cases.read, 2), (Cases.splat, 2), (Cases.grown, 2), (Cases.alike, 2), (Cases.shown, 2), (Cases.three, 2), (Cases.square, 2), (Cases.copied, 2),
        (Cases.field, 2), (Cases.given, 2), (Cases.held, 2), (Cases.same, 2), (Cases.address, 1), (Cases.pairs_of, 2), (Cases.collected, 2), (Cases.rows, 2), (Cases.deep, 1), (Cases.boxed, 1), (Cases.first_of, 1), (Cases.wrapped, 2), (Cases.cell, 1), (Cases.filled, 2), (Cases.empty, 1), (Cases.once, 2), (Cases.elements, 2))
    local plain, optimized = WasmTarget.compile(f, (Int64,); optimize = false), WasmTarget.compile(f, (Int64,))
    for r in Main.WTChild.run_cases([Main.WTChild.RunCase("$f($k)", plain, (k,), Main.WTChild.native_answer(f, (k,)); optimized) for k in Int64.(1:n)])
        @test r.ok
        r.ok || @info r.label r.why
    end
end
end
