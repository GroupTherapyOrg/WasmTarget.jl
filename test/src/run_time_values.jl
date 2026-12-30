# Programs whose types, lengths or globals only run time knows, and shapes of control flow the stackifier must hold.
module RunTimeValuesTest
using Test, WasmTarget
const W = WasmTarget

include(joinpath(@__DIR__, "..", "programs.jl"))

# stores the optimizer removes with their object, which the second inference must still see
module Stores
enc(x::Tuple) = (s = 0.0; for y in x; s = 7s + enc(y); end; s); enc(x) = Float64(x)::Float64
mutable struct LC; f::Any; end
struct LS; g::Any; end
a1(n::Int64) = enc((e = LC(100n); e.f = nothing; e.f === nothing ? 1 : 2))
a2(n::Int64) = enc((e = LC(100n); e.f === nothing ? nothing : (e.f = 200n); e.f = nothing; e.f === nothing ? (e.f = 200n) : e.f; r = e.f; v = Any[n, 2.5]; length(string(v[1])) + (r isa Int ? r : -1)))
@noinline mk(n) = LC(n)
a3(n::Int64) = enc((h = mk(n); e = LC(2.5); e.f = "x"; k = e.f; (h.f isa Int ? h.f : 0) + (k isa String ? 10 : k isa Int ? 20 : 30) + length(string(Any[n, 2.5][1]))))
a4(n::Int64) = enc((h = LS(n); q = LS("ab"); (q.g isa String ? 5 : 6) + length(string(Any[n, h.g][2]))))
a5(n::Int64) = enc((h = mk(n); f = x -> (h.f = x; h.f); f(n); y = f(2.5); (y isa Float64 ? 1 : 0) + length(string(Any[n, h.f][2]))))
end

# catch blocks that head loops, or that follow the end of one
module Catches
enc(x::Tuple) = (s = 0.0; for y in x; s = 7s + enc(y); end; s); enc(x) = Float64(x)::Float64
@noinline bad(i, n) = i < n ? throw(DomainError(i)) : i
a1(n::Int64) = enc((i = 0; while true; try; i += 1; return bad(i, 3n); catch; end; end))
a2(n::Int64) = enc((i = 0; s = 0; while i < 4n; i += 1; try; s += bad(i, n + 2); catch e; s += e isa DomainError ? 100 : 1; continue; end; end; s))
a3(n::Int64) = enc((i = 0; k = 0; while k < 3; try; while true; i += 1; bad(i, n + 5); i > 9 && break; end; k += 1; catch; k += 1; end; end; 10i + k))
a4(n::Int64) = enc((i = 0; @label again; try; i += 1; bad(i, n + 2); catch; i > 20 || @goto again; end; i))
a5(n::Int64) = enc((i = 0; s = 0; while true; try; i += 1; try; bad(i, n + 3); catch; s += 1; i == 2 && rethrow(); end; s += bad(i, 2n + 4); return s; catch; s += 10; i > 30 && return -1; end; end))
a6(n::Int64) = enc((r = 0; for j in 1:n + 2; try; for q in 1:j; r += bad(q, 2); end; catch; r += 5; finally; r += 1000; end; end; r))
end

# globals that are not constant, read by calls only run time resolves
module Globals
enc(x::Tuple) = (s = 0.0; for y in x; s = 7s + enc(y); end; s); enc(x) = Float64(x)::Float64
GA = 1; GB = Any[1, 2.5, "abc"]; global GC1::Any = "start"
a1(n::Int64) = enc((global GA = n > 1 ? "wide" : 2.5; x = GA; length(string(x))))
a2(n::Int64) = enc(length(string(GB[n])))
@noinline setit(n) = (global GC1 = n == 1 ? 7 : n == 2 ? "seven" : 7.5; nothing)
a3(n::Int64) = enc((global GC1 = "start"; a = length(string(GC1)); setit(n); 100a + length(string(GC1))))
end

# splats whose length only run time knows
module Splats
enc(x::Tuple) = (s = 0.0; for y in x; s = 7s + enc(y); end; s); enc(x) = Float64(x)::Float64
v(n) = Float64[k / 2 for k in 1:n]
w(n) = Int64[7 - 3k for k in 1:n]
a1(n::Int64) = enc(max(w(n)...))
a2(n::Int64) = enc(+(v(n)...) + *(1.0, v(n + 1)...))
a3(n::Int64) = enc(length(string(w(n)...)))
a4(n::Int64) = enc((x = vcat([v(k) for k in 1:n]...); sum(x) + length(x)))
a5(n::Int64) = enc((g(a, b...) = a + 10length(b); g(w(n)...)))
a6(n::Int64) = enc((h(a, b; k = 1) = a + b + k; h(a) = a; h() = 0; h(w(n - 1)...)))
a7(n::Int64) = enc(try; (h(a, b) = a + b; h(w(n)...)); catch e; e isa MethodError ? -length(e.args) : 0; end)
a8(n::Int64) = enc((g(xs...; k = 1) = sum(xs) * k; g(w(n)...; k = 3) + g(1, w(n)..., 2; k = 2)))
b1(n::Int64) = enc(max((k^2 for k in 1:n if k != 2)...))
b3(n::Int64) = enc((x = Any[1, 2.5, "ab"][1:n]; length(string(x...))))
b5(n::Int64) = enc((f(x::Int, xs::Int...) = x + f(xs...); f() = 0; f(w(n)...)))
b7(n::Int64) = enc(gcd((12 .* (1:n))...) + minimum(Set(w(n))) + max(Set(w(n))...))
b8(n::Int64) = enc((f(xs...) = maximum(xs) + sum(abs2, xs) + prod(xs); f(w(40n)...) % 1000003))
b9(n::Int64) = enc((f(xs...) = (r = 0; for (i, x) in pairs(w(n)); r += i * xs[i]; end; any(iseven, xs) ? r : -r); f(w(n)...)))
c1(n::Int64) = enc(invoke(sum, Tuple{Any}, w(n)))
end

# names of types and functions only run time knows
module Names
enc(x::Tuple) = (s = 0.0; for y in x; s = 7s + enc(y); end; s); enc(x) = Float64(x)::Float64
h(s) = (v = 0.0; for c in codeunits(s); v = (31v + c) % 1.0e9; end; v)
const A = Any[1, 2.5, "a", [1, 2]]; const F = Any[sin, +, length]
a1(n::Int64) = enc(h(String(nameof(typeof(A[n])))))
a2(n::Int64) = enc(h(String(typeof(A[n]).name.name)))
a3(n::Int64) = enc(h(String(nameof(F[n]::Function))))
a4(n::Int64) = enc(nameof(typeof(A[n])) === :Float64 ? 1.0 : 2.0)
a5(n::Int64) = enc(h(String(nameof(Vector{Int}))) + n)
end

# slices of a tuple by a range only run time knows, inside its bounds and past them
module Slices
enc(x::Tuple) = (s = 0.0; for y in x; s = 7s + enc(y); end; s); enc(x) = Float64(x)::Float64
a1(n::Int64) = enc(prod((4, 5, 6)[1:n]; init = 1))
a2(n::Int64) = enc(sum((4, 5, 6)[n:3]))
a3(n::Int64) = enc(prod((4, 5, 6)[1:n+1]; init = 1))
a4(n::Int64) = enc(try; Float64(prod((4, 5, 6)[1:n+1]; init = 1)); catch e; e isa BoundsError ? -1.0 : -2.0; end)
end

@testset "a store the optimizer removes is still seen" begin
    programs_match(Stores)
end

@testset "catch blocks and loops together answer as native Julia" begin
    programs_match(Catches)
end

@testset "globals of any type answer as native Julia" begin
    programs_match(Globals)
end

@testset "splats of a length only run time knows answer as native Julia" begin
    programs_match(Splats)
end

@testset "names of types and functions only run time knows" begin
    programs_match(Names)
end

@testset "tuple slices, in bounds and past them" begin
    programs_match(Slices)
end

end # module
