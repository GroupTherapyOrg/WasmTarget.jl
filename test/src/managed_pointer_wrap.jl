# unsafe_wrap of a managed pointer (src/julia/classes.jl managed_pointer; src/intrinsics.jl ptr_to_genericmemory):
# Julia's jl_ptr_to_array_1d and jl_ptr_to_genericmemory, a new Memory over the data array the pointer's base owns,
# shared, of the length asked, its data's root that base, and a one-dimensional Array of it. Each function against
# native Julia: reads, a write through the wrap seen by the original and one through the original seen by the wrap, a
# shorter wrap, a Memory, float and byte elements, elements whose #undef is a set flag, and the wrap's data id and
# aliasing, one with the memory it wraps (julia/base/abstractarray.jl:1591 dataids, :1567 mightalias); then the
# pointers WasmTarget does not wrap, each the fatal arm at run time, named, or a rejection at compile time, located.
module ManagedPointerWrapTest

using Test
using WasmTarget

include(joinpath(@__DIR__, "..", "codegen_helpers.jl"))

module WrapCases
function wrap_read(n::Int64)::Int64
    local v = collect(1:n)
    GC.@preserve v (w = unsafe_wrap(Array, pointer(v), n); w[2] * 100 + length(w) * 10 + w[n])
end
function wrap_write(n::Int64)::Int64
    local v = collect(1:n)
    GC.@preserve v begin
        local w = unsafe_wrap(Array, pointer(v), n)
        w[1] = 100 * n
        v[n] = -7
        v[1] + w[n] * 1000
    end
end
function wrap_shorter(n::Int64)::Int64
    local v = collect(Int64(10):Int64(10):Int64(10 * n))
    GC.@preserve v (w = unsafe_wrap(Array, pointer(v), n - 1); sum(w) + 1000 * length(w))
end
function wrap_memory(n::Int64)::Int64
    local v = collect(1:n)
    GC.@preserve v (m = unsafe_wrap(Memory{Int64}, pointer(v), n); m[n] * 10 + length(m))
end
function wrap_float(n::Int64)::Float64
    local v = [0.5 * k for k in 1:n]
    GC.@preserve v (w = unsafe_wrap(Array, pointer(v), n); w[n] + 2 * w[1])
end
function wrap_bytes(n::Int64)::Int64
    local v = UInt8[0x01, 0x02, 0x03, 0x04, 0x05]
    GC.@preserve v (w = unsafe_wrap(Array, pointer(v), n); w[n] = 0x20; Int64(sum(w)) + 100 * Int64(v[n]))
end
function wrap_strings(n::Int64)::Int64
    local v = ["a", "bb", "ccc"]
    GC.@preserve v (w = unsafe_wrap(Array, pointer(v), n); s = 0; for k in 1:n; s += 10^k * ncodeunits(w[k]); end; s)
end
# a wrap's data is the data it wraps: one data id and mightalias true, natively one address; a wrap of a wrap, and a
# byte wrap of a String's pointer against the String's own byte Memory, the same; a copy apart
function wrap_aliases(n::Int64)::Int64
    local v = collect(1:n)
    local s = repeat("ab", n)
    GC.@preserve v s begin
        local w = unsafe_wrap(Array, pointer(v), n)
        local m = unsafe_wrap(Memory{Int64}, pointer(v), n)
        local w2 = unsafe_wrap(Array, pointer(w), n)
        local sb = unsafe_wrap(Memory{UInt8}, pointer(s), ncodeunits(s))
        Int64(Base.dataids(w) == Base.dataids(v)) + 2 * Int64(Base.mightalias(w, v)) +
            4 * Int64(Base.dataids(m) == Base.dataids(v.ref.mem)) + 8 * Int64(Base.mightalias(m, v)) +
            16 * Int64(!Base.mightalias(w, collect(1:n))) + 32 * Int64(Base.dataids(w2) == Base.dataids(v)) +
            64 * Int64(Base.dataids(sb) == Base.dataids(unsafe_wrap(Memory{UInt8}, s)))
    end
end
# a wrap of a memory whose elements keep their #undef in set flags (Any's): the flags shared as the data is, an
# element unset through the original #undef in the wrap and a write through the wrap seen by the original
function wrap_flagged(n::Int64)::Int64
    local v = Any[1, "two", 3.0, nothing]
    GC.@preserve v begin
        local w = unsafe_wrap(Array, pointer(v), n)
        Base._unsetindex!(v, 1)
        w[n] = "four"
        Int64(isassigned(w, 1)) + 10 * Int64(v[n] === "four") + 100 * Int64(w[2] === "two") +
            1000 * Int64(Base.mightalias(w, v)) + 10000 * count(i -> isassigned(w, i), 1:n)
    end
end

# no data array WasmTarget wraps at that pointer: the fatal arm at run time
function interior(n::Int64)::Int64
    local v = collect(1:n)
    GC.@preserve v (w = unsafe_wrap(Array, pointer(v, 2), n - 1); w[1])
end
function past_end(n::Int64)::Int64
    local v = collect(1:n)
    GC.@preserve v (w = unsafe_wrap(Array, pointer(v), n + 1); w[1])
end
# an integer address built at run time (a constant one other than C_NULL is a host address, refused: src/constants.jl)
integer_address(n::Int64) = unsafe_wrap(Array, Ptr{Int64}(UInt64(8 * n)), 1)[1]
function other_storage(n::Int64)::Float64
    local v = collect(1:n)
    GC.@preserve v (w = unsafe_wrap(Array, Ptr{Float64}(pointer(v)), n); w[1])
end

# rejected at compile time
owned(n::Int64) = (v = collect(1:n); GC.@preserve v unsafe_wrap(Array, pointer(v), n; own = true)[1])
end

const P = WrapCases

@testset "unsafe_wrap of a managed pointer, against native" begin
    for (name, f, xs) in (("wrap_read", P.wrap_read, [2, 5]), ("wrap_write", P.wrap_write, [1, 4]),
                          ("wrap_shorter", P.wrap_shorter, [2, 5]), ("wrap_memory", P.wrap_memory, [1, 3]),
                          ("wrap_float", P.wrap_float, [1, 4]), ("wrap_bytes", P.wrap_bytes, [1, 5]),
                          ("wrap_strings", P.wrap_strings, [1, 3]), ("wrap_aliases", P.wrap_aliases, [1, 3]),
                          ("wrap_flagged", P.wrap_flagged, [2, 4]))
        queue_native!(name, W.compile(f, (Int64,); optimize = false), f, [(x,) for x in xs])
    end
end

@testset "the third oracle: every module queued above answers as native Julia" begin
    for r in WTChild.run_cases(NATIVE_RUNS)
        r.ok || println(r.label, ": ", r.why)
        @test r.ok
    end
end

@testset "a pointer WasmTarget does not wrap: the fatal arm at run time, named" begin
    # the cases' answers are never read: each module reports its gap and traps before it answers
    local fatal = WTChild.RunCase[]
    for (name, f, x, why) in (("interior", P.interior, 3, "past its first element"),
                              ("past_end", P.past_end, 3, "more elements than its data array holds"),
                              ("integer_address", P.integer_address, 1, "with no base (an integer address)"),
                              ("other_storage", P.other_storage, 2, "into a data array of another storage"))
        push!(fatal, WTChild.RunCase("$name($x) $why", W.compile(f, (Int64,); optimize = false), (x,), 0))
    end
    for r in WTChild.run_cases(fatal)
        r.outcome === :unported || println(r.label, ": ", r.outcome, " ", r.why)
        @test r.outcome === :unported && occursin(split(r.label, ") ")[2], r.why)
    end
end

@testset "own_buffer set: rejected at compile time, located" begin
    local e = rejection(() -> W.compile(P.owned, (Int64,); optimize = false))
    @test e !== nothing && occursin("own_buffer 1", sprint(showerror, e))
end

end
