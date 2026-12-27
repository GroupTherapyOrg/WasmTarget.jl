# A refusal names where the type it turns on was first lost, however far from the call refused (src/julia/type_flow.jl flow_dropped!): one
# program for each way the type flow comes to know a type value by its kind alone. Each loses it in one function and is refused in another.
module LostTypesTest

using Test
using WasmTarget
const W = WasmTarget

module Lost
const VS = Any[1, 2.5, "a", true, 'c', 0x01, Int32(3)]
made(::Type{T}, n) where {T} = string("made ", T, " ", length(Vector{T}(undef, n)))
mutable struct Kept
    t::Any
end
@noinline use_there(k) = made(k.t, 2)
# the type of a tuple of a length only run time knows
@noinline kind_here(v) = typeof(Tuple(v))
through_a_field(n::Int64) = use_there(Kept(kind_here(VS[1:n])))
@noinline pick(list, i) = list[i]
through_an_array(n::Int64) = made(pick(Any[kind_here(VS[1:n]), Int64], n), 2)
# a type made of one lost before is lost where that was
@noinline listed(T) = Vector{T}
through_a_type(n::Int64) = use_there(Kept(listed(kind_here(VS[1:n]))))
# a value read through a pointer
@noinline read_here(p) = unsafe_load(Ptr{Any}(p))
through_a_pointer(n::Int64) = use_there(Kept(read_here(UInt(n))::DataType))
end

refusal(f)::String = try
    W.compile(W.Entry(f, (Int64,)); config = W.Config(; optimize = false))
    ""
catch e
    e isa W.RejectionError || rethrow()
    sprint(showerror, e)
end

@testset "a refusal names where a type was first lost: $name" for (name, needed, lost) in (
        (:through_a_field, "use_there", "kind_here"), (:through_an_array, "through_an_array", "kind_here"),
        (:through_a_type, "use_there", "kind_here"), (:through_a_pointer, "use_there", "read_here"))
    local text = refusal(getfield(Lost, name))
    local parts = split(text, "a type it turns on was first lost at ")
    @test length(parts) == 2
    @test occursin("whose method turns on a type or a length only run time knows", first(parts)) && occursin(needed, first(parts))
    @test occursin(lost, first(split(last(parts), "): "))) && occursin("lost_types.jl:", last(parts))
end
end # module
