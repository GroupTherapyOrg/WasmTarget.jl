# C's memcpy, memmove and memcmp over managed pointers (src/patch/pointer.jl, src/julia/wasm_array.jl wasm_pointer_copy!,
# src/intrinsics.jl pointer_copy): one array.copy between two data arrays of one storage from each offset's element.
# Against native Julia: a byte copy between two vectors, an overlapping move within one Int64 vector in each
# direction, a copy from a later element, and a copy of no bytes; and the walk of the bytes where no array.copy does it: between arrays
# of two element types, and within one array by less than an element.
module ManagedPointerCopyTest

using Test
using WasmTarget

include(joinpath(@__DIR__, "..", "codegen_helpers.jl"))

module CopyCases
function bytes(x::Int64)::Int64
    local a = zeros(UInt8, 4); local b = UInt8[1, 2, 3, x % UInt8]
    GC.@preserve a b Base.memcpy(pointer(a), pointer(b), 4)
    return Int64(a[4]) + 10 * Int64(a[1])
end
function overlap(k::Int64)::Int64
    local v = collect(1:6)
    GC.@preserve v (k > 0 ? Base.memmove(pointer(v, 2), pointer(v, 1), 4 * 8) : Base.memmove(pointer(v, 1), pointer(v, 2), 4 * 8))
    local r = 0
    for x in v; r = r * 10 + x; end
    return r
end
function compared(x::Int64)::Int64
    local a = [1, 2, x]; local b = [1, 2, 5]
    return GC.@preserve a b 10 * sign(Base.memcmp(pointer(a), pointer(b), 24)) + Base.memcmp(pointer(a), pointer(b), 16)
end
function none(x::Int64)::Int64
    local a = Int64[x]; local b = Int64[7]
    GC.@preserve a b Base.memcpy(pointer(a), pointer(b), 0)
    return a[1]
end
# whole words, then the bytes past them, then a start between two words
function storages(x::Int64)::Int64
    local a = Int32[1, 2, x, 4, 5]; local b = zeros(Int64, 3); local c = zeros(UInt16, 12)
    GC.@preserve a b Base.memmove(pointer(b), pointer(a), 20)
    GC.@preserve a c Base.memmove(pointer(c, 2), pointer(a, 2), 15)
    return b[1] + 3 * b[2] + 5 * b[3] + sum(Int64(i) * c[i] for i in eachindex(c))
end
function within(k::Int64)::Int64
    local v = collect(1:4)
    GC.@preserve v (local q = Ptr{UInt8}(pointer(v)); k > 0 ? Base.memmove(q + 3, q, 20) : Base.memmove(q, q + 3, 20))
    return v[1] + 3 * v[2] + 5 * v[3] + 7 * v[4]
end
end

@testset "memcpy and memmove over managed pointers, against native" begin
    local C = CopyCases
    queue_native!("bytes", W.compile(C.bytes, (Int64,); optimize = false), C.bytes, [(9,), (200,)])
    queue_native!("overlap", W.compile(C.overlap, (Int64,); optimize = false), C.overlap, [(1,), (0,)])
    queue_native!("none", W.compile(C.none, (Int64,); optimize = false), C.none, [(5,)])
    queue_native!("compared", W.compile(C.compared, (Int64,); optimize = false), C.compared, [(3,), (5,), (-1,)])
    queue_native!("storages", W.compile(C.storages, (Int64,); optimize = false), C.storages, [(3,), (-9,)])
    queue_native!("within", W.compile(C.within, (Int64,); optimize = false), C.within, [(1,), (0,)])
end

@testset "the third oracle: every module queued above answers as native Julia" begin
    for r in WTChild.run_cases(NATIVE_RUNS)
        r.ok || println(r.label, ": ", r.why)
        @test r.ok
    end
end

end
