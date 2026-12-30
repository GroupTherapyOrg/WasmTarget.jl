# What Base prints of a program's own values, of functions and of errors, byte for byte (each text's hash is compared).
module PrintingTest
using Test, WasmTarget
const W = WasmTarget

include(joinpath(@__DIR__, "..", "programs.jl"))

# the default show of a program's own values
module Shown
enc(x::Tuple) = (s = 0.0; for y in x; s = 7s + enc(y); end; s); enc(x) = Float64(x)::Float64
struct P; x::Int; y::Float64; end
struct Q{T}; a::T; b::Any; c::Union{Nothing,P}; end
mutable struct M; v::Int; next::Union{Nothing,M}; end
mutable struct U; s::String; U() = new(); end
struct E0; end
primitive type B16 16 end
h(s) = (v = 0.0; for c in codeunits(s); v = (31v + c) % 1.0e9; end; v)
a1(n::Int64) = enc(h(repr(P(n, n / 2))))
a2(n::Int64) = enc(h(repr(Q("s", n, P(n, 0.5)))))
a3(n::Int64) = enc(h(repr(Q(n, Any["x", n, P(1, 2.0)][n], nothing))))
a4(n::Int64) = enc((m = M(n, nothing); m.next = M(n + 1, m); h(repr(m))))
a5(n::Int64) = enc(h(repr(U())))
a6(n::Int64) = enc(h(repr(E0())))
a7(n::Int64) = enc(h(repr(Core.bitcast(B16, n % UInt16))))
a8(n::Int64) = enc(h(string(Any[P(n, 1.0), n, "a"][n])))
a9(n::Int64) = enc(h(repr([P(n, 1.0), P(2, 3.0)])))
# containers of containers, whose element types are printed where the elements do not tell them
c1(n::Int64) = enc(h(string(Dict(P(n, 1.0) => 1), Set([P(n, 1.0)]), P[], Any[1, 2.5], Union{Int,Missing}[n], [nothing, n])))
c2(n::Int64) = enc(h(string(Vector{P}[], Any[[1, 2], ["a"]], [[P(1, 2.0)], P[]], AbstractVector{P}[[P(1, 2.0)]], [Dict(1 => P(1, 2.0))])))
c3(n::Int64) = enc(h(string(Any[Dict(1 => 2), Set([2])], [Set([1])], Any[(1, P(n, 1.0)), (n, "a")], [(1, [P(n, 1.0)])])))
c4(n::Int64) = enc(h(string(Tuple[(1, [2])], Any[Set([(1, 2)]), (Set([n]), [1 => [2.5]])], [(1, 2.5) => [n]], Vector[])))
c5(n::Int64) = enc(h(repr([n > 1 ? sin : cos]) * string(typeof(sin).name, Base.typename(P)) * repr(Vector{Int}.name)))
c6(n::Int64) = enc(h(string(Any[Core, Base.Iterators, Inner][n], Any[Vector, Vector{Int}, Union{Int,String}][n], Any[NTuple{2,Int}, Tuple{Int,Vararg{Int}}, P][n])))
module Inner; g(x) = x; end
b1(n::Int64) = enc(h(string(Any[sin, a1, Inner.g][n])))
b2(n::Int64) = enc(h(repr(Any[sin, a1, Inner.g][n])))
b3(n::Int64) = enc(h(repr(x -> x + 1) == "" ? "a" : "b"))
b5(n::Int64) = enc(h(repr(Any[:a, Symbol("x y"), :(==)][n])))
b6(n::Int64) = enc(h(try; string(Int8(100n)); catch e; sprint(showerror, e); end))
b7(n::Int64) = enc(h(try; string(Any[1.5, 2.5, 1 // 3][n] |> Int); catch e; sprint(showerror, e); end))
b8(n::Int64) = enc(h(repr(MIME("text/plain"), Any[sin, a1, Inner.g, Core.Intrinsics.add_int, getfield, x -> n][n])))
b4(n::Int64) = enc(h(string((a2, n, Base.throw_boundserror))))
end

# lazy strings, whose parts are of any type, print each as Base does
module Lazy
enc(x::Tuple) = (s = 0.0; for y in x; s = 7s + enc(y); end; s); enc(x) = Float64(x)::Float64
h(s) = (v = 0.0; for c in codeunits(s); v = (31v + c) % 1.0e9; end; v)
struct P; x::Int; y::Float32; end
a1(n::Int64) = enc(h(String(Base.LazyString("v=", n, ",", 2.5f0 * n, 'c', :sym, nothing, true))))
a2(n::Int64) = enc(h(String(Base.LazyString("p=", P(n, 1.5), " t=", (n, "q"), " r=", 1:n))))
a3(n::Int64) = enc(h(String(Base.LazyString("v=", [n, 2n], UInt8(n), missing, Float16(n)))))
a4(n::Int64) = enc(h(sprint(showerror, DimensionMismatch(Base.LazyString("sizes ", (n, 2), " and ", (3, n))))))
a5(n::Int64) = enc(h(String(n > 1 ? Base.LazyString("a", n) : Base.LazyString("b", 1.5, 'x', n))))
end

# method errors, their messages up to Julia's list of candidates
module MethodErrors
f(x::Int) = 1; f(x::Int, y::Int) = 2
msg(g, n) = try; string(g(n)); catch e; sprint(showerror, e); end
prefix(s) = (r = findfirst("\n\nClosest", s); s = r === nothing ? s : s[1:first(r)-1]; h = findfirst("\nMaybe you", s); h === nothing ? s : s[1:first(h)-1])
A = Any["a", 2.5, [1, 2]]
@noinline message1(n::Int64) = msg(n -> f(A[n]), n)
@noinline message2(n::Int64) = msg(n -> A[n](n), n)
@noinline message3(n::Int64) = msg(n -> f(A[1:n]...), n)
@noinline message4(n::Int64) = msg(n -> [1, n] + A[2], n)
@noinline message5(n::Int64) = msg(n -> f(A[n]; k = 1), n)
@noinline message6(n::Int64) = msg(n -> throw(MethodError(f, (n,))), n)
h(s) = (v = 0.0; for c in codeunits(s); v = (31v + c) % 1.0e9; end; v)
b1(n::Int64) = h(prefix(message1(n)))
b2(n::Int64) = h(prefix(message2(n)))
b3(n::Int64) = h(prefix(message3(n)))
b4(n::Int64) = h(prefix(message4(n)))
b5(n::Int64) = h(prefix(message5(n)))
b6(n::Int64) = h(prefix(message6(n)))
end

@testset "the default show answers as native Julia" begin
    programs_match(Shown)
end

@testset "lazy strings print as native Julia" begin
    programs_match(Lazy)
end

@testset "a MethodError prints as native Julia, up to its list of candidates" begin
    programs_match(MethodErrors)
end

end # module
