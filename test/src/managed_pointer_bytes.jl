# The byte view over a data array of 2-, 4- or 8-byte elements (src/intrinsics.jl pointer_get_byte, pointer_set_byte):
# a load or store through a managed pointer whose base's elements are wider than the value, or misaligned to it, reads
# and writes each byte within its element, as dart's ByteData over a typed list (typed_data.dart:624
# _I32ByteData._getUint8Unchecked, :630 _setUint8Unchecked). Against native Julia (little-endian on every host):
# bytes of a UInt32 vector, of an Int64 and a Float64 vector, a byte written into a UInt32 and a Float64 element,
# a UInt16 read across two UInt32 elements, and a UInt32 stored at an offset of one byte.
module ManagedPointerBytesTest

using Test
using WasmTarget

include(joinpath(@__DIR__, "..", "codegen_helpers.jl"))

module ByteCases
function u32_bytes(k::Int64)::Int64
    local v = UInt32[0x04030201, 0x08070605]
    GC.@preserve v Int64(unsafe_load(Ptr{UInt8}(pointer(v)), k))
end
function i64_bytes(k::Int64)::Int64
    local v = Int64[0x0807060504030201, -2]
    GC.@preserve v Int64(unsafe_load(Ptr{UInt8}(pointer(v)), k))
end
function f64_byte(k::Int64)::Int64
    local v = [1.5, -0.25]
    GC.@preserve v Int64(unsafe_load(Ptr{UInt8}(pointer(v)), k))
end
function u32_store(k::Int64)::Int64
    local v = UInt32[0x04030201, 0x08070605]
    GC.@preserve v unsafe_store!(Ptr{UInt8}(pointer(v)), UInt8(0xaa), k)
    return Int64(v[1]) * 7 + Int64(v[2])
end
function f64_store(k::Int64)::Float64
    local v = [1.5, -0.25]
    GC.@preserve v unsafe_store!(Ptr{UInt8}(pointer(v)), UInt8(0x40), k)
    return v[1] + 3 * v[2]
end
function straddle(k::Int64)::Int64
    local v = UInt32[0x04030201, 0x08070605]
    GC.@preserve v Int64(unsafe_load(Ptr{UInt16}(pointer(v) + k), 1))
end
function misaligned_store(k::Int64)::Int64
    local v = UInt32[0, 0, 0]
    GC.@preserve v unsafe_store!(Ptr{UInt32}(pointer(v) + k), 0xddccbbaa)
    return Int64(v[1]) + 3 * Int64(v[2]) + 5 * Int64(v[3])
end
end

@testset "the byte view over wider elements through a managed pointer, against native" begin
    local C = ByteCases
    for (name, f, xs) in (("u32_bytes", C.u32_bytes, 1:8), ("i64_bytes", C.i64_bytes, [1, 8, 9, 16]),
                          ("f64_byte", C.f64_byte, [7, 8, 16]), ("u32_store", C.u32_store, [1, 4, 5, 8]),
                          ("f64_store", C.f64_store, [1, 8, 16]), ("straddle", C.straddle, [0, 1, 3, 6]),
                          ("misaligned_store", C.misaligned_store, [1, 2, 3, 5]))
        queue_native!(name, W.compile(f, (Int64,); optimize = false), f, [(Int64(x),) for x in xs])
    end
end

@testset "the third oracle: every module queued above answers as native Julia" begin
    for r in WTChild.run_cases(NATIVE_RUNS)
        r.ok || println(r.label, ": ", r.why)
        @test r.ok
    end
end

end
