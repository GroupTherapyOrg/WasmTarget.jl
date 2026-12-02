# A String's NUL protector through a managed pointer (src/intrinsics.jl pointer_load): Julia allocates one byte past a
# String's last and sets it to 0 (julia/src/array.c:303 jl_alloc_string), the terminator a C-string reader meets
# (jl_cstr_to_string's strlen, array.c:315). Against native Julia: unsafe_string of a pointer into a String from each
# of its bytes, the byte at its length read through a pointer, and a SubString's pointer; then a byte past the
# terminator, and a byte Vector's byte at its length (no terminator Julia guarantees), each the fatal arm, named.
module ManagedPointerCStringTest

using Test
using WasmTarget

include(joinpath(@__DIR__, "..", "codegen_helpers.jl"))

module CStringCases
function from_each(k::Int64)::Int64
    local s = string('a', 'b', 'c', Char(96 + k))
    GC.@preserve s length(unsafe_string(pointer(s, k)))
end
function terminator(k::Int64)::Int64
    local s = string('x', 'y', Char(96 + k))
    GC.@preserve s Int64(unsafe_load(pointer(s) + ncodeunits(s))) + 10 * Int64(unsafe_load(pointer(s), k))
end
function substring_tail(k::Int64)::Int64
    local s = string('x', 'y', Char(96 + k), 'z')
    local ss = SubString(s, 3)
    GC.@preserve s length(unsafe_string(pointer(ss)))
end
function past_terminator(k::Int64)::Int64
    local s = string('x', Char(96 + k))
    GC.@preserve s Int64(unsafe_load(pointer(s) + ncodeunits(s) + 1))
end
function vector_at_length(k::Int64)::Int64
    local v = UInt8[0x61, UInt8(96 + k)]
    GC.@preserve v Int64(unsafe_load(pointer(v) + length(v)))
end
end

@testset "a String's NUL protector read through a managed pointer, against native" begin
    local C = CStringCases
    queue_native!("from_each", W.compile(C.from_each, (Int64,); optimize = false), C.from_each, [(Int64(k),) for k in 1:4])
    queue_native!("terminator", W.compile(C.terminator, (Int64,); optimize = false), C.terminator, [(Int64(k),) for k in 1:3])
    queue_native!("substring_tail", W.compile(C.substring_tail, (Int64,); optimize = false), C.substring_tail, [(Int64(4),)])
end

@testset "the third oracle: every module queued above answers as native Julia" begin
    for r in WTChild.run_cases(NATIVE_RUNS)
        r.ok || println(r.label, ": ", r.why)
        @test r.ok
    end
end

@testset "past a String's terminator, and a byte Vector at its length: the fatal arm, named" begin
    local fatal = WTChild.RunCase[]
    for (name, f) in (("past_terminator", CStringCases.past_terminator), ("vector_at_length", CStringCases.vector_at_length))
        push!(fatal, WTChild.RunCase("$name(2) past the end", W.compile(f, (Int64,); optimize = false), (2,), 0))
    end
    for r in WTChild.run_cases(fatal)
        r.outcome === :unported || println(r.label, ": ", r.outcome, " ", r.why)
        @test r.outcome === :unported && occursin("past the end", r.why)
    end
end

end
