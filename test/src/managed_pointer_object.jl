# A managed pointer to an object of its own (src/julia/classes.jl object_pointer_base; src/intrinsics.jl value_ptr,
# pointer_fields): Julia's jl_value_ptr of a mutable object (pointer_from_objref, a Ref's unsafe_convert) is the
# pointer whose base is the object and whose offset is 0, and a load or a store of a T through it reads or writes the
# field of exactly the type T at that byte offset in Julia's layout (fieldoffset). Each function against native
# Julia; then the accesses WasmTarget does not hold, each the fatal arm at run time, named, or a rejection at compile
# time, located.
module ManagedPointerObjectTest

using Test
using WasmTarget

include(joinpath(@__DIR__, "..", "codegen_helpers.jl"))

module PointerObjectCases
mutable struct Two
    a::Int32
    b::Float64
end
mutable struct Packed
    f::Bool
    n::UInt8
    k::Int16
end
mutable struct Holder
    p::Ptr{Cvoid}
end
mutable struct Fixed
    const a::Int64
    b::Int64
end
# the corpus's pointer_foreigncalls/ref_pointer_load: a Ref's unsafe_convert, its jl_value_ptr, then a load
ref_load(x::Int64) = (r = Ref(x); GC.@preserve r unsafe_load(Base.unsafe_convert(Ptr{Int64}, r)))
ref_f64(x::Int64) = (r = Ref(Float64(x) / 3); GC.@preserve r unsafe_load(Ptr{Float64}(pointer_from_objref(r))))
# the second field at its offset (8, past the Int32 and its padding), and the first at 0
function two_fields(x::Int64)::Float64
    local t = Two(Int32(x), Float64(x) * 1.5)
    GC.@preserve t unsafe_load(Ptr{Float64}(pointer_from_objref(t) + fieldoffset(Two, 2))) +
        Float64(unsafe_load(Ptr{Int32}(pointer_from_objref(t))))
end
# packed fields: a Bool, a UInt8 at 1 and an Int16 at 2, read and written
function packed(x::Int64)::Int64
    local s = Packed(isodd(x), UInt8(x % 200), Int16(-x))
    GC.@preserve s begin
        local p = pointer_from_objref(s)
        unsafe_store!(Ptr{UInt8}(p + 1), unsafe_load(Ptr{UInt8}(p + 1)) + 0x01)
        Int64(unsafe_load(Ptr{Bool}(p))) * 1_000_000 + Int64(s.n) * 1000 + Int64(unsafe_load(Ptr{Int16}(p + 2)))
    end
end
# a store through the pointer, seen by the field's own read
ref_store(x::Int64) = (r = Ref(x); GC.@preserve r unsafe_store!(Ptr{Int64}(pointer_from_objref(r)), 3x - 1); r[])
# a pointer held in a field, read through a pointer to its holder
function holder(x::Int64)::Int64
    local h = Holder(x > 0 ? Ptr{Cvoid}(UInt(8x)) : C_NULL)
    GC.@preserve h Int64(UInt(unsafe_load(Ptr{Ptr{Cvoid}}(pointer_from_objref(h)))))
end
# the identity: one object's pointers equal, two objects' not, an offset moved and back
function identity(x::Int64)::Int64
    local r = Ref(x); local q = Ref(x)
    GC.@preserve r q Int64(pointer_from_objref(r) == pointer_from_objref(r)) + 10 * Int64(pointer_from_objref(r) == pointer_from_objref(q)) +
        100 * Int64(pointer_from_objref(r) + 8 - 8 == pointer_from_objref(r)) + 1000 * Int64(pointer_from_objref(r) == C_NULL)
end

# no field of that type at that offset: the fatal arm at run time
misaligned(x::Int64) = (r = Ref(x); GC.@preserve r unsafe_load(Ptr{Int64}(pointer_from_objref(r) + 4)))
other_type(x::Int64) = (t = Two(Int32(x), 1.0); GC.@preserve t unsafe_load(Ptr{Float64}(pointer_from_objref(t))))
interior(x::Int64) = (s = Packed(true, 0x01, Int16(x)); GC.@preserve s Int64(unsafe_load(Ptr{UInt8}(pointer_from_objref(s) + 3))))
const_store(x::Int64) = (c = Fixed(x, x); GC.@preserve c unsafe_store!(Ptr{Int64}(pointer_from_objref(c)), 2x); c.a)
address(x::Int64) = (r = Ref(x); GC.@preserve r Int64(UInt(pointer_from_objref(r)) % 7))

# rejected at compile time: an immutable's, a String's, and the object back from its address
immutable_ptr(x::Int64) = ccall(:jl_value_ptr, Ptr{Cvoid}, (Any,), (x, x)) == C_NULL
string_ptr(x::Int64) = (s = string(x); GC.@preserve s pointer_from_objref(s) == C_NULL)
back(x::Int64) = (r = Ref(x); GC.@preserve r (unsafe_pointer_to_objref(pointer_from_objref(r)) === r))
end

const P = PointerObjectCases

@testset "a load and a store through a pointer to an object, against native" begin
    for (name, f, xs) in (("ref_load", P.ref_load, [5, -3]), ("ref_f64", P.ref_f64, [1, 7]), ("two_fields", P.two_fields, [2, -9]),
                          ("packed", P.packed, [3, 120]), ("ref_store", P.ref_store, [4, -1]), ("holder", P.holder, [0, 6]),
                          ("identity", P.identity, [1, 2]))
        queue_native!(name, W.compile(f, (Int64,); optimize = false), f, [(x,) for x in xs])
    end
end

@testset "the third oracle: every module queued above answers as native Julia" begin
    for r in WTChild.run_cases(NATIVE_RUNS)
        r.ok || println(r.label, ": ", r.why)
        @test r.ok
    end
end

@testset "no field of the access's type at the offset: the fatal arm at run time, named" begin
    # the cases' answers are never read: each module reports its gap and traps before it answers
    local fatal = WTChild.RunCase[]
    local nofield = "at a byte offset where Julia's layout (fieldoffset) holds no field of that type"
    for (name, f, why) in (("misaligned", P.misaligned, nofield), ("other_type", P.other_type, nofield),
                           ("interior", P.interior, nofield), ("const_store", P.const_store, "into the const field a of a"),
                           ("address", P.address, "read as an integer address"))
        push!(fatal, WTChild.RunCase("$name(3) $why", W.compile(f, (Int64,); optimize = false), (3,), 0))
    end
    for r in WTChild.run_cases(fatal)
        r.outcome === :unported || println(r.label, ": ", r.outcome, " ", r.why)
        @test r.outcome === :unported && occursin(split(r.label, ") "; limit = 2)[2], r.why)
    end
end

@testset "jl_value_ptr of no object of its own: rejected at compile time, located" begin
    for (f, why) in ((P.immutable_ptr, "jl_value_ptr of a value that may be a Tuple{Int64, Int64}"),
                     (P.string_ptr, "jl_value_ptr of a value that may be a String"))
        local e = rejection(() -> W.compile(f, (Int64,); optimize = false))
        e === nothing || occursin(why, sprint(showerror, e)) || println(f, ": ", sprint(showerror, e))
        @test e !== nothing && occursin(why, sprint(showerror, e))
    end
end

@testset "an object's own pointer answers the object back (unsafe_pointer_to_objref)" begin
    for r in WTChild.run_cases([WTChild.compiled_case("back", W.compile, P.back, (Int64(3),))])
        @test r.ok || (@info r.label r.why; false)
    end
end

end
