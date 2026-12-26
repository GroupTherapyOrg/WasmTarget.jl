# What a type's parameters hold, read of a type only run time knows, and the object ids of types and of vectors of values
# (src/julia/type_flow.jl VectorSlot, src/julia/runtime/jltypes.jl jl_object_id_of_type). Against native Julia.
module TypeParametersTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Parameters
struct Pt{N,T}
    x::NTuple{N,T}
end
const XS = Any[[1 2; 3 4], [1.5], Pt((1, 2, 3))]
const TS = Any[Int, Vector{Int}, Pt{3,Float64}, Union{Int,String}, Integer, Tuple{Int,String}, Union{}, Pt{2}]
p1(n::Int64) = string(TS[n + 1].parameters)
p2(n::Int64) = (x = XS[n]; string(typeof(x).parameters[1], " ", length(typeof(x).parameters)))
p3(n::Int64) = (s = 0; for q in typeof(XS[n]).parameters; q isa Int && (s += q); end; string(s))
end

# the ids are the compiling process's own
module Ids
using ..Parameters: TS
i1(n::Int64) = string([objectid(TS[k]) for k in n:6])
i2(n::Int64) = string(hash(TS[n]), " ", hash(TS[n + 3]))
i3(n::Int64) = (d = Dict{Any,Int}(); for (i, t) in enumerate(TS); d[t] = i; end; string(d[Vector{Int}], d[TS[n + 3]], length(d)))
i4(n::Int64) = string(hash(Core.svec(n, :a, Int)) == hash(Core.svec(n, :a, Int)), objectid(Core.svec(1, :a)) == objectid(Core.svec(n, :a)))
end

@testset "a type's parameters, as native Julia" begin
    texts_match(Parameters)
end
@testset "object ids of types, as native Julia" begin
    texts_match(Ids)
end
end # module
