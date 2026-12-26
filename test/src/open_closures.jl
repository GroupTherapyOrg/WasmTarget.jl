# Closures over values whose types only run time knows (src/julia/wasm_interpreter.jl captured_type): made in a loop over values of any
# type, called at once, kept in a list, and holding one another. Against native Julia.
module OpenClosuresTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Captured
call(f) = f()
struct Bx{T}; x::T; end
k1(n::Int64) = (v = Any[n, "s", :t]; s = ""; for x in v; s *= call(() -> string(x, n)); end; s)
k2(n::Int64) = (v = Any[n, "s", :t]; b = Bx(v[n]); string(b))
k3(n::Int64) = (v = Any[n, "s", :t]; join(map(x -> call(() -> string(x, "!")), v)))
k4(n::Int64) = (s = ""; for (j, c) in enumerate(Any[n, "s", :t]); s *= call(() -> string(j, c, n)); end; s)
k5(n::Int64) = (s = ""; for (i, r) in enumerate([Any[1, 'c'], Any["d"]]); s *= call(() -> (t = ""; for (j, c) in enumerate(r); a = j == 1 ? :l : :r; t *= call(() -> string(c, a)); end; t)); end; s)
k6(n::Int64) = (s = ""; rows = Vector{Any}[Any[1, 'c'], Any["d"]]; io = IOBuffer(); call(() -> for (i, row) in enumerate(rows); call(() -> for (j, c) in enumerate(rows[i]); call(() -> print(io, c)); end); end); String(take!(io)))
k7(n::Int64) = (v = Any[n, Int, Vector, Union{Int,String}, Vector{T} where T<:Real]; s = ""; for x in v; s *= call(() -> string(x, x isa Type)); end; s)
k8(n::Int64) = (fs = Any[]; for x in Any[n, "s"]; push!(fs, y -> string(x, y)); end; string(fs[1](2), fs[2](n)))
k9(n::Int64) = (s = ""; for x in Any[n, "s", :t, 2.5, 'c', 0x01, nothing, (1, n), [n]]; s *= call(() -> string(x)); end; s)
end

module Kept
j1(n::Int64) = (v = [1, 2, 3]; i = findfirst(==(n), v); g = () -> i === nothing ? -1 : i + 1; string(g()))
j2(n::Int64) = (fs = Any[]; for k in 1:3; let f = isempty(fs) ? identity : last(fs); push!(fs, x -> f(x) + k); end; end; string(fs[3](n)))
j3(n::Int64) = (x = n > 1 ? n : "a"; g = y -> (x isa Int ? x + y : 0); string(map(g, [1, 2])))
j4(n::Int64) = (fs = Any[]; push!(fs, identity); f = fs[1]; push!(fs, x -> f(x) + n); string(fs[2](n)))
end

@testset "a closure over a value of any type, as native Julia" begin
    texts_match(Captured)
end
@testset "closures kept in a list, and one that holds another, as native Julia" begin
    texts_match(Kept)
end

end # module
