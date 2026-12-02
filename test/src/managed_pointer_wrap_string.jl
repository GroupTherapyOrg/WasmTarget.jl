# String of a byte Memory (julia/src/genericmemory.c:189 jl_genericmemory_to_string) returns the owner String only
# where a String owns the memory's data (how 3, STRINGOWNED); every other memory, a wrap of a pointer (its owner
# NULL) and a Vector's own (its owner itself) among them, is copied. Against native Julia: a String taken from a wrap
# of a String's pointer, from a wrap of a Vector's pointer and from a Vector itself, then the original written
# through a pointer kept from before the take, and both read.
module ManagedPointerWrapStringTest

using Test
using WasmTarget

include(joinpath(@__DIR__, "..", "codegen_helpers.jl"))

module WrapStringCases
function of_string(n::Int64)::Int64
    local s = string('a', 'b', 'c', Char(96 + n))
    GC.@preserve s begin
        local w = unsafe_wrap(Array, pointer(s), 4)
        local t = String(w)
        local same = Int64(pointer(t) == pointer(s))
        unsafe_store!(pointer(s), UInt8('z'))
        return Int64(codeunit(t, 1)) * 10000 + Int64(codeunit(s, 1)) * 10 + same
    end
end
function of_vector(n::Int64)::Int64
    local v = UInt8[0x61, 0x62, 0x63, UInt8(96 + n)]
    GC.@preserve v begin
        local w = unsafe_wrap(Array, pointer(v), 4)
        local t = String(w)
        v[1] = 0x7a
        return Int64(codeunit(t, 1)) * 1000 + Int64(v[1]) + 100000 * length(w)
    end
end
# a Vector's own memory, past the size Julia allocates inline (its owner itself, how 1, GCMANAGED): a pointer kept
# from before String(v), a store through it after
function of_own(n::Int64)::Int64
    local v = fill(0x61, 4096 + n)
    v[4] = UInt8(96 + n)
    local p = pointer(v)
    local t = String(v)
    GC.@preserve v t unsafe_store!(p, UInt8('z'))
    return Int64(codeunit(t, 1)) * 1000 + Int64(codeunit(t, 4)) + 100000 * length(v)
end
end

@testset "String of a wrap, then the original mutated: against native" begin
    local C = WrapStringCases
    queue_native!("of_string", W.compile(C.of_string, (Int64,); optimize = false), C.of_string, [(Int64(4),)])
    queue_native!("of_vector", W.compile(C.of_vector, (Int64,); optimize = false), C.of_vector, [(Int64(4),)])
    queue_native!("of_own", W.compile(C.of_own, (Int64,); optimize = false), C.of_own, [(Int64(2),), (Int64(4),)])
end

@testset "the third oracle: every module queued above answers as native Julia" begin
    for r in WTChild.run_cases(NATIVE_RUNS)
        r.ok || println(r.label, ": ", r.why)
        @test r.ok
    end
end

end
