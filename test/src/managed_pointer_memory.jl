# A load and a store through a managed pointer (src/julia/classes.jl managed_pointer; src/intrinsics.jl pointer_load,
# pointer_store): Julia's pointerref and pointerset, and atomic_pointerref and atomic_pointerset of every valid order (the plain access), over the
# data array the pointer's base owns, as dart's ByteData over a typed list's buffer reads it: the array's own element where
# its storage is the value's and the offset falls on an element, else the value's bytes, little-endian, from a byte
# array; a pointer stored in a memory of boxed elements its reference, C_NULL the null (and the element's set flag 0
# where its memory keeps them, _unsetindex!'s #undef). Each function against native
# Julia; then the accesses WasmTarget does not hold, each the fatal arm at run time, named, or a rejection at compile
# time, located.
module ManagedPointerMemoryTest

using Test
using WasmTarget

include(joinpath(@__DIR__, "..", "codegen_helpers.jl"))

module PointerMemoryCases
# a byte array read as wider integers and floats, aligned and not, and written as them
bytes16() = UInt8[0x01, 0x82, 0x03, 0x84, 0x05, 0x86, 0x07, 0x88, 0x09, 0x8a, 0x0b, 0x8c, 0x0d, 0x8e, 0x0f, 0x90]
function bytes_u32(n::Int64)::Int64
    local v = bytes16()
    GC.@preserve v Int64(unsafe_load(Ptr{UInt32}(pointer(v)), n))
end
function bytes_u64_unaligned(n::Int64)::Int64
    local v = bytes16()
    GC.@preserve v reinterpret(Int64, unsafe_load(Ptr{UInt64}(pointer(v) + n)))
end
function bytes_i16(n::Int64)::Int64
    local v = bytes16()
    GC.@preserve v Int64(unsafe_load(Ptr{Int16}(pointer(v) + 1), n))
end
function bytes_store_u64(n::Int64)::Int64
    local v = zeros(UInt8, 16)
    GC.@preserve v unsafe_store!(Ptr{UInt64}(pointer(v) + n), 0x0102030405060708 * UInt64(n + 1))
    return sum(Int64(v[k]) * k for k in 1:16)
end
function bytes_store_u16(n::Int64)::Int64
    local v = zeros(UInt8, 8)
    GC.@preserve v unsafe_store!(Ptr{UInt16}(pointer(v) + 1), UInt16(0xa1b2 + n), n)
    return sum(Int64(v[k]) * k for k in 1:8)
end
function bytes_float64(n::Int64)::Float64
    local v = zeros(UInt8, 24)
    GC.@preserve v unsafe_store!(Ptr{Float64}(pointer(v) + n), Float64(n) / 3)
    GC.@preserve v unsafe_load(Ptr{Float64}(pointer(v) + n))
end
function bytes_float32(n::Int64)::Float64
    local v = zeros(UInt8, 12)
    GC.@preserve v unsafe_store!(Ptr{Float32}(pointer(v)), Float32(n) - 0.25f0, 2)
    GC.@preserve v Float64(unsafe_load(Ptr{Float32}(pointer(v)), 2)) + Float64(v[5])
end
function bytes_bool(n::Int64)::Int64
    local v = UInt8[0x00, 0x01, 0x01, 0x00]
    GC.@preserve v Int64(unsafe_load(Ptr{Bool}(pointer(v)), n))
end
# a memory's own elements, by index and by an offset on an element, read and written
function own_i64(n::Int64)::Int64
    local v = collect(Int64(10):Int64(10):Int64(50))
    GC.@preserve v begin
        unsafe_store!(pointer(v), -n, n)
        unsafe_load(pointer(v), n) * 100 + unsafe_load(pointer(v) + 8 * (n - 1), 1) + unsafe_load(pointer(v), 5)
    end
end
function own_i32(n::Int64)::Int64
    local v = Int32[-1, -2, 3, 4]
    GC.@preserve v Int64(unsafe_load(pointer(v), n)) + Int64(unsafe_load(Ptr{UInt32}(pointer(v)), n))
end
function own_f64(n::Int64)::Float64
    local v = [0.5, 1.5, 2.5]
    GC.@preserve v (unsafe_store!(pointer(v), 4.25 * n, n); unsafe_load(pointer(v), n) + unsafe_load(pointer(v), 1))
end
function own_u16(n::Int64)::Int64
    local v = UInt16[0x0102, 0xfffe, 0x0304]
    GC.@preserve v Int64(unsafe_load(Ptr{Int16}(pointer(v)), n))
end
function atomic_not_atomic(n::Int64)::Int64
    local v = collect(Int64(1):Int64(4))
    GC.@preserve v begin
        Core.Intrinsics.atomic_pointerset(pointer(v) + 8 * (n - 1), Int64(7 * n), :not_atomic)
        Core.Intrinsics.atomic_pointerref(pointer(v) + 8 * (n - 1), :not_atomic) + v[1]
    end
end
# a pointer in a memory of boxed elements: C_NULL stored is the element's #undef; an #undef read is C_NULL
function unset_string(n::Int64)::Int64
    local v = ["a", "b", "c"]
    GC.@preserve v unsafe_store!(Ptr{Ptr{Cvoid}}(pointer(v)), C_NULL, n)
    return (isassigned(v, n) ? 10 : 0) + (isassigned(v, 1) ? 1 : 0)
end
function undef_string(n::Int64)::Int64
    local v = Vector{String}(undef, 3)
    v[1] = "a"
    GC.@preserve v Int64(unsafe_load(Ptr{Ptr{Cvoid}}(pointer(v)), n) == C_NULL)
end
# a memory of pointers: its own elements, each an integer address here, made at run time (a constant one other
# than C_NULL is a host address, refused: src/constants.jl)
function own_pointers(n::Int64)::Int64
    local v = Ptr{Cvoid}[C_NULL, Ptr{Cvoid}(UInt64(8 * n + 16)), Ptr{Cvoid}(UInt64(8 * n + 24))]
    GC.@preserve v begin
        local q = unsafe_load(pointer(v), n)
        unsafe_store!(pointer(v), Ptr{Cvoid}(UInt64(8 * n)), 1)
        Int64(UInt(q)) * 100 + Int64(UInt(v[1]))
    end
end

# a value between two elements, and one read from another storage: its bytes within their elements (pointer_get_byte)
function misaligned(n::Int64)::Int64
    local v = collect(Int64(1):Int64(4))
    GC.@preserve v unsafe_load(Ptr{Int64}(pointer(v) + 4), n)
end
function other_storage(n::Int64)::Int64
    local v = Float64[1.0, 2.0]
    GC.@preserve v reinterpret(Int64, unsafe_load(Ptr{UInt64}(pointer(v)), n))
end
# no element WasmTarget holds at that address: the fatal arm at run time
function past_end(n::Int64)::Int64
    local v = zeros(UInt8, 4)
    GC.@preserve v Int64(unsafe_load(Ptr{UInt32}(pointer(v) + n)))
end
integer_address(n::Int64) = unsafe_load(Ptr{Int64}(UInt64(8 * n)))
# an element set in a memory that keeps set flags: an object's address
function set_flagged_load(n::Int64)::Int64
    local v = Any[1, nothing, 3]
    GC.@preserve v Int64(unsafe_load(Ptr{Ptr{Cvoid}}(pointer(v)), n) == C_NULL)
end
# C_NULL stored into, and read back from, an element of a memory that keeps its #undef in set flags (Julia's
# _unsetindex!, julia/base/genericmemory.jl:78): the element #undef, read as C_NULL
function unset_flagged(n::Int64)::Int64
    local v = Any[1, 2, 3]
    GC.@preserve v unsafe_store!(Ptr{Ptr{Cvoid}}(pointer(v)), C_NULL, n)
    local back = GC.@preserve v unsafe_load(Ptr{Ptr{Cvoid}}(pointer(v)), n) == C_NULL
    return (isassigned(v, n) ? 1 : 0) + 10 * Int64(back) + 100 * (isassigned(v, 1) ? 1 : 0) + 1000 * count(i -> isassigned(v, i), 1:3)
end

# every valid atomic order of a load and of a store, the plain access in a module of one thread (src/julia/nir.jl
# atomic_access_plain, LLVM's WebAssembly stripAtomics)
function atomic_orders(n::Int64)::Int64
    local v = collect(Int64(1):4)
    GC.@preserve v begin
        local p = pointer(v) + 8 * (n - 1)
        Core.Intrinsics.atomic_pointerset(p, Int64(10), :release)
        local a = Core.Intrinsics.atomic_pointerref(p, :acquire)
        Core.Intrinsics.atomic_pointerset(p, a + 1, :monotonic)
        local b = Core.Intrinsics.atomic_pointerref(p, :monotonic)
        Core.Intrinsics.atomic_pointerset(p, b + 1, :sequentially_consistent)
        local c = Core.Intrinsics.atomic_pointerref(p, :sequentially_consistent)
        Core.Intrinsics.atomic_pointerset(p, c + 1, :unordered)
        return Core.Intrinsics.atomic_pointerref(p, :unordered) * 100 + sum(v)
    end
end
# Julia's _unsetindex! of a boxed element as Base writes it (julia/base/genericmemory.jl:92): atomic_pointerset of
# C_NULL at :monotonic, the plain store (audit A126E1), the element #undef and the others kept
function unset_monotonic(n::Int64)::Int64
    local v = Any[1, "two", 3.0]
    GC.@preserve v Core.Intrinsics.atomic_pointerset(Ptr{Ptr{Cvoid}}(pointer(v)) + 8 * (n - 1), C_NULL, :monotonic)
    return (isassigned(v, n) ? 1 : 0) + 10 * count(i -> isassigned(v, i), 1:3) + 100 * (isassigned(v, 1) ? 1 : 0)
end
# an order jl_get_atomic_order refuses (a load's :release, a store's :acquire, a name of no order): Julia's
# emit_atomic_error, ConcurrencyViolationError("invalid atomic ordering") raised at the access (cleanup B.md:19),
# caught and read as native Julia reads it
function atomic_invalid(n::Int64)::Int64
    local v = collect(Int64(1):4)
    GC.@preserve v begin
        local p = pointer(v) + 8 * (n - 1)
        local a = try
            n == 1 ? Core.Intrinsics.atomic_pointerref(p, :release) :
            n == 2 ? (Core.Intrinsics.atomic_pointerset(p, Int64(5), :acquire); Int64(0)) :
                     Core.Intrinsics.atomic_pointerref(p, :no_such_order)
        catch e
            return e isa ConcurrencyViolationError ? (e.msg::String == "invalid atomic ordering" ? -1 : -3) : -2
        end
        return a + 10 * v[n]
    end
end
# Ptr{Any}: a boxed element's reference loaded and stored (emit_pointerref's and emit_pointerset's Any arms,
# julia/src/intrinsics.cpp:769, :852; cleanup B.md:22), an Any memory's and a String memory's read as Any
function any_load(n::Int64)::Int64
    local v = Any[7, "eight", 9.5, nothing]
    local x = GC.@preserve v unsafe_load(Ptr{Any}(pointer(v)), n)
    return x isa Int64 ? x : x isa String ? 10 * ncodeunits(x) : x isa Float64 ? 100 : x === nothing ? -1 : -2
end
# each value stored one a preserved array already holds: a store to a Ptr{Any} may drop the value's GC root
# (julia/src/intrinsics.cpp:853), so a box made for the store alone is no value native Julia keeps
function any_store(n::Int64)::Int64
    local v = Any[1, 2, 3]
    local w = Any["s", nothing, 2.5]
    GC.@preserve v w unsafe_store!(Ptr{Any}(pointer(v)), w[n], n)
    local x = v[n]
    return (x isa String ? 10 : x === nothing ? 20 : x isa Float64 ? 30 : 0) + count(i -> isassigned(v, i), 1:3)
end
function strings_as_any(n::Int64)::Int64
    local v = ["a", "bb", "ccc"]
    local x = GC.@preserve v unsafe_load(Ptr{Any}(pointer(v)), n)
    return x isa String ? ncodeunits(x) : -1
end
# a Ptr{Any} to a mutable object's Any field (pointer_from_objref, jl_value_ptr's base the object, the field at
# offset 0): its reference read and a String held by a preserved array written; TypeVar, a class whose fields are all
# const, is among the classes holding an Any field, named in the module by its test alone
mutable struct AnyCell
    x::Any
end
function any_object_field(n::Int64)::Int64
    local c = AnyCell(n)
    local w = Any["s"]
    GC.@preserve c w begin
        local p = Ptr{Any}(pointer_from_objref(c))
        local before = unsafe_load(p)
        unsafe_store!(p, w[1])
        return (before isa Int64 ? before : -1) * 10 + (c.x isa String ? 1 : 0)
    end
end
# no value at the address, or no Any a memory holds: the fatal arm at run time
function any_undef_load(n::Int64)::Int64
    local v = Vector{Any}(undef, 2)
    GC.@preserve v (unsafe_load(Ptr{Any}(pointer(v)), n) === nothing ? 1 : 0)
end
# a String memory written through a Ptr{Any}: a String, held by a preserved array, its element's reference
function any_store_strings(n::Int64)::Int64
    local v = ["a", "bb"]
    local w = Any["zzz"]
    GC.@preserve v w unsafe_store!(Ptr{Any}(pointer(v)), w[1], n)
    return ncodeunits(v[n]) * 10 + ncodeunits(v[3 - n])
end
# an Int written into a String memory: natively a word no String is, the fatal arm
function any_store_int_into_strings(n::Int64)::Int64
    local v = ["a", "bb"]
    local w = Any[n]
    GC.@preserve v w unsafe_store!(Ptr{Any}(pointer(v)), w[1], n)
    return ncodeunits(v[1])
end
# isbitstype tuple load through a managed pointer
tuple_load(n::Int64) = (v = [(n, n)]; GC.@preserve v unsafe_load(pointer(v))[1])
end

const P = PointerMemoryCases

@testset "a load and a store through a managed pointer, against native" begin
    for (name, f, xs) in (("bytes_u32", P.bytes_u32, [1, 2, 4]), ("bytes_u64_unaligned", P.bytes_u64_unaligned, [0, 3, 8]),
                          ("bytes_i16", P.bytes_i16, [1, 2, 7]), ("bytes_store_u64", P.bytes_store_u64, [0, 5, 8]),
                          ("bytes_store_u16", P.bytes_store_u16, [1, 3]), ("bytes_float64", P.bytes_float64, [0, 3, 16]),
                          ("bytes_float32", P.bytes_float32, [1, 6]), ("bytes_bool", P.bytes_bool, [1, 2, 4]),
                          ("own_i64", P.own_i64, [1, 3, 5]), ("own_i32", P.own_i32, [1, 2, 4]), ("own_f64", P.own_f64, [1, 3]),
                          ("misaligned", P.misaligned, [1, 2]), ("other_storage", P.other_storage, [1, 2]), ("own_u16", P.own_u16, [1, 2]), ("atomic_not_atomic", P.atomic_not_atomic, [1, 4]), ("atomic_orders", P.atomic_orders, [1, 3]), ("unset_monotonic", P.unset_monotonic, [1, 2, 3]), ("atomic_invalid", P.atomic_invalid, [1, 2, 3]), ("any_load", P.any_load, [1, 2, 3, 4]), ("any_store", P.any_store, [1, 2, 3]), ("strings_as_any", P.strings_as_any, [1, 3]), ("any_store_strings", P.any_store_strings, [1, 2]), ("any_object_field", P.any_object_field, [3, 7]),
                          ("unset_string", P.unset_string, [2, 3]), ("own_pointers", P.own_pointers, [1, 2, 3]), ("undef_string", P.undef_string, [2]),
                          ("unset_flagged", P.unset_flagged, [1, 2, 3]))
        queue_native!(name, W.compile(f, (Int64,); optimize = false), f, [(x,) for x in xs])
    end
end

@testset "the third oracle: every module queued above answers as native Julia" begin
    for r in WTChild.run_cases(NATIVE_RUNS)
        r.ok || println(r.label, ": ", r.why)
        @test r.ok
    end
end

@testset "no element WasmTarget holds at the address: the fatal arm at run time, named" begin
    # the cases' answers are never read: each module reports its gap and traps before it answers
    local fatal = WTChild.RunCase[]
    for (name, f, x, why) in (("past_end", P.past_end, 2, "past the end of the data array"),
                              ("integer_address", P.integer_address, 1, "with no base or into a data array of no storage it reads"),
                              ("set_flagged_load", P.set_flagged_load, 2, "from a boxed element holding an object"),
                              ("any_undef_load", P.any_undef_load, 1, "from an #undef element"),
                              ("any_store_int_into_strings", P.any_store_int_into_strings, 1, "of a value of another class"))
        push!(fatal, WTChild.RunCase("$name($x) $why", W.compile(f, (Int64,); optimize = false), (x,), 0))
    end
    for r in WTChild.run_cases(fatal)
        r.outcome === :unported || println(r.label, ": ", r.outcome, " ", r.why)
        @test r.outcome === :unported && occursin(split(r.label, ") ")[2], r.why)
    end
end

@testset "an isbitstype tuple element through a managed pointer: answers as native" begin
    local bytes = W.compile(P.tuple_load, (Int64,); optimize = false)
    local cases = [WTChild.RunCase("tuple_load($n)", bytes, (n,), P.tuple_load(n)) for n in Int64[-7, 0, 42]]
    for r in WTChild.run_cases(cases)
        r.ok || println(r.label, ": ", r.why)
        @test r.ok
    end
end

# a write of a value whose type is known, through a pointer that does not say whose element it is: what the array held before is no
# answer to a later read of it
module KnownWrites
store(n::Int64) = (v = Any[n]; w = ["s"]; GC.@preserve v w unsafe_store!(Ptr{Any}(pointer(v)), w[1]); string(v[1]))
store_atomic(n::Int64) = (v = Any[n]; w = ["s"]; GC.@preserve v w unsafe_store!(Ptr{Any}(pointer(v)), w[1], :sequentially_consistent); string(v[1]))
swap(n::Int64) = (v = Any[n]; w = ["s"]; GC.@preserve v w unsafe_swap!(Ptr{Any}(pointer(v)), w[1]); string(v[1]))
replace(n::Int64) = (v = Any[n]; w = ["s"]; GC.@preserve v w unsafe_replace!(Ptr{Any}(pointer(v)), v[1], w[1]); string(v[1]))
end
@testset "a write of a known type through a pointer to any object is not lost to the analysis" begin
    for f in (KnownWrites.store, KnownWrites.store_atomic, KnownWrites.swap, KnownWrites.replace)
        @test_throws "a write through a pointer in" W.compile(n -> ncodeunits(f(n)), (Int64,))
    end
end

end
