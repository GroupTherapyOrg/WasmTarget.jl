# C's memcpy and memmove over managed pointers (src/patch/pointer.jl, src/julia/wasm_array.jl wasm_pointer_copy!,
# src/intrinsics.jl pointer_copy): one array.copy between two data arrays of one storage from each offset's element.
# Against native Julia: a byte copy between two vectors, an overlapping move within one Int64 vector in each
# direction, a copy from a later element, and a copy of no bytes.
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
function none(x::Int64)::Int64
    local a = Int64[x]; local b = Int64[7]
    GC.@preserve a b Base.memcpy(pointer(a), pointer(b), 0)
    return a[1]
end
end

@testset "memcpy and memmove over managed pointers: one array.copy, against native" begin
    local C = CopyCases
    queue_native!("bytes", W.compile(C.bytes, (Int64,); optimize = false), C.bytes, [(9,), (200,)])
    queue_native!("overlap", W.compile(C.overlap, (Int64,); optimize = false), C.overlap, [(1,), (0,)])
    queue_native!("none", W.compile(C.none, (Int64,); optimize = false), C.none, [(5,)])
end

@testset "the third oracle: every module queued above answers as native Julia" begin
    for r in WTChild.run_cases(NATIVE_RUNS)
        r.ok || println(r.label, ": ", r.why)
        @test r.ok
    end
end

end
