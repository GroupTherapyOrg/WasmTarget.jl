# Each array of any type of element is told from the others by where it is made (src/julia/type_flow.jl flow_instance!), so what one
# holds is no other's. The same programs in Wasm, each type the analysis found checked as they run, and natively.
module ArraySitesTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Arrays
struct Pt; x::Int64; end
struct Box; v::Vector{Any}; end
@noinline total(v::Vector{Any}) = (s = 0; for x in v; s += x isa Int64 ? x : 1; end; s)
@noinline names_of(v) = (io = IOBuffer(); for x in v; print(io, x, ' '); end; String(take!(io)))
a1(n::Int64) = (a = Any[1, 2.5]; b = Any["s", 'c']; push!(a, n); push!(b, :q); string(names_of(a), names_of(b)))
a2(n::Int64) = (a = Any[]; for k in 1:40; push!(a, k); end; b = copy(a); push!(b, "x"); c = vcat(a, Any['c']); string(length(b), b[end], c[end], total(a), total(c)))
a3(n::Int64) = (b = Box(Any[Pt(n)]); append!(b.v, Any[n, "z"]); d = Dict{Any,Any}(:k => b.v, "m" => Any[1.5]); string(d[:k][1].x, d[:k][3], d["m"][1], length(d[:k])))
a4(n::Int64) = (m = map(x -> x isa Int64 ? x + 1 : x, Any[n, "t"]); f = filter(x -> x isa String, m); r = reverse(m); s = sort!(Any[3, n, 1]); string(m[1], f[1], r[1], s[1], s[3]))
a5(n::Int64) = (v = Vector{AbstractVector}(undef, 2); v[1] = [n, 2]; v[2] = 1:n; w = convert(Vector{Any}, v); u = Any[x for x in w]; push!(u, "e"); string(sum(v[1]), length(w[2]), u[3], length(v)))
a6(n::Int64) = (a = Any[1, 'c']; b = a; push!(b, "late"); r = Ref{Any}(a); (r[]::Vector{Any})[1] = 2.5; string(a[1], a[3], pop!(a), popfirst!(b), length(a)))
nest(n) = n == 0 ? Any[0] : Any[nest(n - 1), n]
a7(n::Int64) = (t = nest(n); k = 0; while t isa Vector{Any} && length(t) == 2; k += t[2]::Int64; t = t[1]; end; string(k, length(t)))
const HELD = Any[1, "two"]
a8(n::Int64) = (push!(HELD, n); x = HELD[end]; pop!(HELD); m = Any[1 2.5; 'c' n]; string(x, HELD[2], m[2, 1], m[2, 2], size(m, 1), m[:, 2][1]))
end

# `seen` is called with the elements of one array of the two alone, `other` with those of the second, though Base's one `push!` and
# `append!` grow both. (Two arrays a program's own function makes at one place are one to the analysis.)
module Apart
@noinline seen(x) = string("a", x)
@noinline other(x) = string("b", x)
f1(n::Int64) = (a = Any[n]; b = Any[:q]; push!(a, "s"); append!(b, Any[2.5]); string(seen(a[1]), seen(a[end]), other(b[1]), other(b[end])))
end

# `invoke` of a method named by its signature, with arguments whose types only run time knows
module Named
which_one(x::Tuple{Vararg{AbstractVector}}, y) = string("vecs", length(x), y)
which_one(x::Tuple{AbstractVector,AbstractVector}, y::Int64) = string("two", length(x[2]), invoke(which_one, Tuple{Tuple{Vararg{AbstractVector}},Any}, x, y))
which_one(x, y) = string("any", y)
const TS = Any[([1], [2, 3]), ([1], 2:4), (1, 2), "s"]
i1(n::Int64) = invoke(which_one, Tuple{Tuple{Vararg{AbstractVector}},Any}, TS[min(n, 2)], n)
i2(n::Int64) = try; invoke(which_one, Tuple{Tuple{Vararg{AbstractVector}},Any}, TS[n+2], n); catch e; string("no ", e isa TypeError); end
i3(n::Int64) = which_one(TS[n], n)
end

@testset "arrays of any type of element, as native Julia" begin
    texts_match(Arrays)
end
@testset "what one array holds is no other's" begin
    texts_match(Apart)
    world = W.check_subset(Apart.f1, (Int64,), "f1", Base.get_world_counter())
    given(name) = Set{Any}(Core.Compiler.get_ci_mi(c).specTypes.parameters[2] for c in world.codeinfos if c isa Core.CodeInstance && Core.Compiler.get_ci_mi(c).def.name === name)
    @test given(:seen) == Set{Any}([Int64, String])
    @test given(:other) == Set{Any}([Symbol, Float64])
end
# a varargs method that hands the tuple it gathers on whole says which array is in it, though the tuple's type is known
module Handed
@noinline held(x) = string(typeof(x))
@noinline beside(x) = string(x)
@noinline taken(t::Tuple) = (s = ""; for x in t[1]; s = string(s, held(x)); end; s)
@noinline handed(xs...) = taken(xs)
f1(n::Int64) = (a = Any[]; push!(a, n); push!(a, "x"); b = Any[]; push!(b, :s); push!(b, 1.5); length(handed(a)) + length(beside(b[n])))
end
@testset "a vector a varargs method hands on is known by where it was made" begin
    local world = W.check_subset(Handed.f1, (Int64,), "f1", Base.get_world_counter())
    @test Set{Any}(Core.Compiler.get_ci_mi(c).specTypes.parameters[2] for c in world.codeinfos if c isa Core.CodeInstance && Core.Compiler.get_ci_mi(c).def.name === :held) == Set{Any}([Int64, String])
end
@testset "invoke with arguments of types only run time knows, as native Julia" begin
    texts_match(Named)
end
end # module
