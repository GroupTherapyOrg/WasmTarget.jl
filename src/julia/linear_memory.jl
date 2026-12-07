# Module linear memory staging primitives for zero-copy host buffer interop
# (WebGPU, WebGL, WebAudio, Canvas, Image, and scientific visualization).
#
# In native Julia, these primitives operate on a module-local growable 64 KiB page-aligned
# Vector{UInt8} guarded by a ReentrantLock for thread safety, using little-endian IEEE-754
# byte order so native execution matches compiled WebAssembly linear memory bit-for-bit (Charter C3).
#
# In compiled Wasm, each leaf primitive listed in LOWERED_PRIMITIVES (src/julia/lowered.jl) is
# lowered directly in src/intrinsics.jl (Val(:linear_memory)) to Wasm linear memory instructions
# (f32.store/load, f64.store/load, i32.store/load, i64.store/load, i32.store16/load16_u,
# i32.store8/load8_u, memory.size, memory.grow, memory.fill), lazily defining and exporting one
# module linear memory ("memory") only when referenced.

@quarantine pin"wasm_builder/lib/src/builder/memories.dart:18 MemoriesBuilder.define" "backing byte buffer for native Julia evaluation of module linear memory staging primitives (1 initial 64 KiB page, zero-initialized, matching WebAssembly linear memory semantics)" Base.zeros const _LINEAR_MEM_BUF::Vector{UInt8} = Base.zeros(UInt8, 65536)

@quarantine pin"wasm_builder/lib/src/builder/memories.dart:18 MemoriesBuilder.define" "reentrant lock guarding native Julia accesses and resizes of _LINEAR_MEM_BUF for multi-threaded safety" Base.ReentrantLock const _LINEAR_MEM_LOCK::ReentrantLock = Base.ReentrantLock()

@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1548 InstructionsBuilder.memory_grow" "maximum 64 KiB page-aligned signed Int32 byte length (32767 * 65536 = 0x7fff0000) addressable by linear_mem_ensure! without signed Int32 overflow" Core.Int32 const _LINEAR_MEM_MAX_BYTES::Int32 = Core.Int32(32767 * 65536)

@quarantine pin"wasm_builder/lib/src/builder/memories.dart:18 MemoriesBuilder.define" "resets the native Julia linear memory staging buffer to 1 zero-initialized 64 KiB page to match a freshly instantiated Wasm module during differential testing" Base.resize! function _linear_mem_reset!()::Nothing
    Base.lock(_LINEAR_MEM_LOCK)
    try
        resize!(_LINEAR_MEM_BUF, 65536)
        fill!(_LINEAR_MEM_BUF, 0x00)
    finally
        Base.unlock(_LINEAR_MEM_LOCK)
    end
    return nothing
end

"""
    linear_mem_byte_length() -> Int32

Return the current capacity of the module's linear memory in bytes (always a multiple of 65536).
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1541 InstructionsBuilder.memory_size" "returns the current byte length of module linear memory; lowered directly to memory.size << 16" Base.length @noinline function linear_mem_byte_length()::Int32
    Base.lock(_LINEAR_MEM_LOCK)
    try
        return Int32(length(_LINEAR_MEM_BUF))
    finally
        Base.unlock(_LINEAR_MEM_LOCK)
    end
end

"""
    linear_mem_ensure!(byte_len::Int32) -> Int32

Ensure the module's linear memory has capacity for at least `byte_len` bytes, growing in 64 KiB
WebAssembly pages (zero-initialized) as needed, and return the current byte capacity.

`byte_len` must satisfy `0 <= byte_len <= Int32(32767 * 65536)` (2147418112 bytes, the maximum
64 KiB page-aligned signed `Int32` length). Negative or out-of-range values throw `ArgumentError`
on native Julia and trap cleanly via `unreachable` in WebAssembly; a failed `memory.grow` also
traps explicitly via `unreachable`.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1548 InstructionsBuilder.memory_grow" "ensures module linear memory holds at least byte_len bytes by growing in 64 KiB pages and returning current byte capacity; lowered to memory.size, bounds check, and memory.grow with unreachable trap on failure" Base.resize! @noinline function linear_mem_ensure!(byte_len::Int32)::Int32
    (byte_len < Int32(0) || byte_len > _LINEAR_MEM_MAX_BYTES) &&
        throw(ArgumentError("linear_mem_ensure!: byte_len $byte_len outside 0..$(Int(_LINEAR_MEM_MAX_BYTES))"))
    Base.lock(_LINEAR_MEM_LOCK)
    try
        local cur_bytes = Int32(length(_LINEAR_MEM_BUF))
        if byte_len > cur_bytes
            local needed_pages = ((byte_len - Int32(1)) >>> Int32(16)) + Int32(1)
            local new_bytes = Int(needed_pages) * 65536
            local old_len = length(_LINEAR_MEM_BUF)
            resize!(_LINEAR_MEM_BUF, new_bytes)
            @inbounds for i in (old_len + 1):new_bytes
                _LINEAR_MEM_BUF[i] = 0x00
            end
            return Int32(new_bytes)
        end
        return cur_bytes
    finally
        Base.unlock(_LINEAR_MEM_LOCK)
    end
end

"""
    linear_mem_store_f32!(byte_offset::Int32, val::Float32) -> Nothing

Store `val` in IEEE-754 little-endian representation at `byte_offset` in module linear memory.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1415 InstructionsBuilder.f32_store" "stores a Float32 in little-endian IEEE-754 bit layout into module linear memory at byte_offset; lowered directly to f32.store" Base.reinterpret @noinline function linear_mem_store_f32!(byte_offset::Int32, val::Float32)::Nothing
    local bits = reinterpret(UInt32, val)
    local off = Int(reinterpret(UInt32, byte_offset))
    Base.lock(_LINEAR_MEM_LOCK)
    try
        off + 4 > length(_LINEAR_MEM_BUF) && throw(BoundsError(_LINEAR_MEM_BUF, off + 4))
        @inbounds begin
            _LINEAR_MEM_BUF[off + 1] = UInt8(bits & 0x000000ff)
            _LINEAR_MEM_BUF[off + 2] = UInt8((bits >> 8) & 0x000000ff)
            _LINEAR_MEM_BUF[off + 3] = UInt8((bits >> 16) & 0x000000ff)
            _LINEAR_MEM_BUF[off + 4] = UInt8((bits >> 24) & 0x000000ff)
        end
    finally
        Base.unlock(_LINEAR_MEM_LOCK)
    end
    return nothing
end

"""
    linear_mem_load_f32(byte_offset::Int32) -> Float32

Load a `Float32` in IEEE-754 little-endian representation from `byte_offset` in module linear memory.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1173 InstructionsBuilder.f32_load" "loads a Float32 in little-endian IEEE-754 bit layout from module linear memory at byte_offset; lowered directly to f32.load" Base.reinterpret @noinline function linear_mem_load_f32(byte_offset::Int32)::Float32
    local off = Int(reinterpret(UInt32, byte_offset))
    Base.lock(_LINEAR_MEM_LOCK)
    try
        off + 4 > length(_LINEAR_MEM_BUF) && throw(BoundsError(_LINEAR_MEM_BUF, off + 4))
        @inbounds begin
            local b0 = UInt32(_LINEAR_MEM_BUF[off + 1])
            local b1 = UInt32(_LINEAR_MEM_BUF[off + 2])
            local b2 = UInt32(_LINEAR_MEM_BUF[off + 3])
            local b3 = UInt32(_LINEAR_MEM_BUF[off + 4])
            return reinterpret(Float32, b0 | (b1 << 8) | (b2 << 16) | (b3 << 24))
        end
    finally
        Base.unlock(_LINEAR_MEM_LOCK)
    end
end

"""
    linear_mem_store_f64!(byte_offset::Int32, val::Float64) -> Nothing

Store `val` in IEEE-754 little-endian representation at `byte_offset` in module linear memory.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1433 InstructionsBuilder.f64_store" "stores a Float64 in little-endian IEEE-754 bit layout into module linear memory at byte_offset; lowered directly to f64.store" Base.reinterpret @noinline function linear_mem_store_f64!(byte_offset::Int32, val::Float64)::Nothing
    local bits = reinterpret(UInt64, val)
    local off = Int(reinterpret(UInt32, byte_offset))
    Base.lock(_LINEAR_MEM_LOCK)
    try
        off + 8 > length(_LINEAR_MEM_BUF) && throw(BoundsError(_LINEAR_MEM_BUF, off + 8))
        @inbounds begin
            _LINEAR_MEM_BUF[off + 1] = UInt8(bits & 0x00000000000000ff)
            _LINEAR_MEM_BUF[off + 2] = UInt8((bits >> 8) & 0x00000000000000ff)
            _LINEAR_MEM_BUF[off + 3] = UInt8((bits >> 16) & 0x00000000000000ff)
            _LINEAR_MEM_BUF[off + 4] = UInt8((bits >> 24) & 0x00000000000000ff)
            _LINEAR_MEM_BUF[off + 5] = UInt8((bits >> 32) & 0x00000000000000ff)
            _LINEAR_MEM_BUF[off + 6] = UInt8((bits >> 40) & 0x00000000000000ff)
            _LINEAR_MEM_BUF[off + 7] = UInt8((bits >> 48) & 0x00000000000000ff)
            _LINEAR_MEM_BUF[off + 8] = UInt8((bits >> 56) & 0x00000000000000ff)
        end
    finally
        Base.unlock(_LINEAR_MEM_LOCK)
    end
    return nothing
end

"""
    linear_mem_load_f64(byte_offset::Int32) -> Float64

Load a `Float64` in IEEE-754 little-endian representation from `byte_offset` in module linear memory.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1186 InstructionsBuilder.f64_load" "loads a Float64 in little-endian IEEE-754 bit layout from module linear memory at byte_offset; lowered directly to f64.load" Base.reinterpret @noinline function linear_mem_load_f64(byte_offset::Int32)::Float64
    local off = Int(reinterpret(UInt32, byte_offset))
    Base.lock(_LINEAR_MEM_LOCK)
    try
        off + 8 > length(_LINEAR_MEM_BUF) && throw(BoundsError(_LINEAR_MEM_BUF, off + 8))
        @inbounds begin
            local b0 = UInt64(_LINEAR_MEM_BUF[off + 1])
            local b1 = UInt64(_LINEAR_MEM_BUF[off + 2])
            local b2 = UInt64(_LINEAR_MEM_BUF[off + 3])
            local b3 = UInt64(_LINEAR_MEM_BUF[off + 4])
            local b4 = UInt64(_LINEAR_MEM_BUF[off + 5])
            local b5 = UInt64(_LINEAR_MEM_BUF[off + 6])
            local b6 = UInt64(_LINEAR_MEM_BUF[off + 7])
            local b7 = UInt64(_LINEAR_MEM_BUF[off + 8])
            return reinterpret(Float64, b0 | (b1 << 8) | (b2 << 16) | (b3 << 24) |
                                        (b4 << 32) | (b5 << 40) | (b6 << 48) | (b7 << 56))
        end
    finally
        Base.unlock(_LINEAR_MEM_LOCK)
    end
end

"""
    linear_mem_store_i32!(byte_offset::Int32, val::Int32) -> Nothing

Store a 32-bit little-endian integer `val` at `byte_offset` in module linear memory.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1379 InstructionsBuilder.i32_store" "stores a 32-bit little-endian integer into module linear memory at byte_offset; lowered directly to i32.store" Base.reinterpret @noinline function linear_mem_store_i32!(byte_offset::Int32, val::Int32)::Nothing
    local bits = reinterpret(UInt32, val)
    local off = Int(reinterpret(UInt32, byte_offset))
    Base.lock(_LINEAR_MEM_LOCK)
    try
        off + 4 > length(_LINEAR_MEM_BUF) && throw(BoundsError(_LINEAR_MEM_BUF, off + 4))
        @inbounds begin
            _LINEAR_MEM_BUF[off + 1] = UInt8(bits & 0x000000ff)
            _LINEAR_MEM_BUF[off + 2] = UInt8((bits >> 8) & 0x000000ff)
            _LINEAR_MEM_BUF[off + 3] = UInt8((bits >> 16) & 0x000000ff)
            _LINEAR_MEM_BUF[off + 4] = UInt8((bits >> 24) & 0x000000ff)
        end
    finally
        Base.unlock(_LINEAR_MEM_LOCK)
    end
    return nothing
end

"""
    linear_mem_load_i32(byte_offset::Int32) -> Int32

Load a 32-bit little-endian integer from `byte_offset` in module linear memory.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1147 InstructionsBuilder.i32_load" "loads a 32-bit little-endian integer from module linear memory at byte_offset; lowered directly to i32.load" Base.reinterpret @noinline function linear_mem_load_i32(byte_offset::Int32)::Int32
    local off = Int(reinterpret(UInt32, byte_offset))
    Base.lock(_LINEAR_MEM_LOCK)
    try
        off + 4 > length(_LINEAR_MEM_BUF) && throw(BoundsError(_LINEAR_MEM_BUF, off + 4))
        @inbounds begin
            local b0 = UInt32(_LINEAR_MEM_BUF[off + 1])
            local b1 = UInt32(_LINEAR_MEM_BUF[off + 2])
            local b2 = UInt32(_LINEAR_MEM_BUF[off + 3])
            local b3 = UInt32(_LINEAR_MEM_BUF[off + 4])
            return reinterpret(Int32, b0 | (b1 << 8) | (b2 << 16) | (b3 << 24))
        end
    finally
        Base.unlock(_LINEAR_MEM_LOCK)
    end
end

"""
    linear_mem_store_i64!(byte_offset::Int32, val::Int64) -> Nothing

Store a 64-bit little-endian integer `val` at `byte_offset` in module linear memory.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1397 InstructionsBuilder.i64_store" "stores a 64-bit little-endian integer into module linear memory at byte_offset; lowered directly to i64.store" Base.reinterpret @noinline function linear_mem_store_i64!(byte_offset::Int32, val::Int64)::Nothing
    local bits = reinterpret(UInt64, val)
    local off = Int(reinterpret(UInt32, byte_offset))
    Base.lock(_LINEAR_MEM_LOCK)
    try
        off + 8 > length(_LINEAR_MEM_BUF) && throw(BoundsError(_LINEAR_MEM_BUF, off + 8))
        @inbounds begin
            _LINEAR_MEM_BUF[off + 1] = UInt8(bits & 0x00000000000000ff)
            _LINEAR_MEM_BUF[off + 2] = UInt8((bits >> 8) & 0x00000000000000ff)
            _LINEAR_MEM_BUF[off + 3] = UInt8((bits >> 16) & 0x00000000000000ff)
            _LINEAR_MEM_BUF[off + 4] = UInt8((bits >> 24) & 0x00000000000000ff)
            _LINEAR_MEM_BUF[off + 5] = UInt8((bits >> 32) & 0x00000000000000ff)
            _LINEAR_MEM_BUF[off + 6] = UInt8((bits >> 40) & 0x00000000000000ff)
            _LINEAR_MEM_BUF[off + 7] = UInt8((bits >> 48) & 0x00000000000000ff)
            _LINEAR_MEM_BUF[off + 8] = UInt8((bits >> 56) & 0x00000000000000ff)
        end
    finally
        Base.unlock(_LINEAR_MEM_LOCK)
    end
    return nothing
end

"""
    linear_mem_load_i64(byte_offset::Int32) -> Int64

Load a 64-bit little-endian integer from `byte_offset` in module linear memory.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1160 InstructionsBuilder.i64_load" "loads a 64-bit little-endian integer from module linear memory at byte_offset; lowered directly to i64.load" Base.reinterpret @noinline function linear_mem_load_i64(byte_offset::Int32)::Int64
    local off = Int(reinterpret(UInt32, byte_offset))
    Base.lock(_LINEAR_MEM_LOCK)
    try
        off + 8 > length(_LINEAR_MEM_BUF) && throw(BoundsError(_LINEAR_MEM_BUF, off + 8))
        @inbounds begin
            local b0 = UInt64(_LINEAR_MEM_BUF[off + 1])
            local b1 = UInt64(_LINEAR_MEM_BUF[off + 2])
            local b2 = UInt64(_LINEAR_MEM_BUF[off + 3])
            local b3 = UInt64(_LINEAR_MEM_BUF[off + 4])
            local b4 = UInt64(_LINEAR_MEM_BUF[off + 5])
            local b5 = UInt64(_LINEAR_MEM_BUF[off + 6])
            local b6 = UInt64(_LINEAR_MEM_BUF[off + 7])
            local b7 = UInt64(_LINEAR_MEM_BUF[off + 8])
            return reinterpret(Int64, b0 | (b1 << 8) | (b2 << 16) | (b3 << 24) |
                                      (b4 << 32) | (b5 << 40) | (b6 << 48) | (b7 << 56))
        end
    finally
        Base.unlock(_LINEAR_MEM_LOCK)
    end
end

"""
    linear_mem_store_u16!(byte_offset::Int32, val::UInt16) -> Nothing

Store a 16-bit unsigned little-endian integer `val` at `byte_offset` in module linear memory.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1469 InstructionsBuilder.i32_store16" "stores a 16-bit unsigned little-endian integer into module linear memory at byte_offset; lowered directly to i32.store16" Base.reinterpret @noinline function linear_mem_store_u16!(byte_offset::Int32, val::UInt16)::Nothing
    local off = Int(reinterpret(UInt32, byte_offset))
    Base.lock(_LINEAR_MEM_LOCK)
    try
        off + 2 > length(_LINEAR_MEM_BUF) && throw(BoundsError(_LINEAR_MEM_BUF, off + 2))
        @inbounds begin
            _LINEAR_MEM_BUF[off + 1] = UInt8(val & 0x00ff)
            _LINEAR_MEM_BUF[off + 2] = UInt8((val >> 8) & 0x00ff)
        end
    finally
        Base.unlock(_LINEAR_MEM_LOCK)
    end
    return nothing
end

"""
    linear_mem_load_u16(byte_offset::Int32) -> UInt16

Load a 16-bit unsigned little-endian integer from `byte_offset` in module linear memory.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1253 InstructionsBuilder.i32_load16_u" "loads a 16-bit unsigned little-endian integer from module linear memory at byte_offset; lowered directly to i32.load16_u" Base.reinterpret @noinline function linear_mem_load_u16(byte_offset::Int32)::UInt16
    local off = Int(reinterpret(UInt32, byte_offset))
    Base.lock(_LINEAR_MEM_LOCK)
    try
        off + 2 > length(_LINEAR_MEM_BUF) && throw(BoundsError(_LINEAR_MEM_BUF, off + 2))
        @inbounds begin
            local b0 = UInt16(_LINEAR_MEM_BUF[off + 1])
            local b1 = UInt16(_LINEAR_MEM_BUF[off + 2])
            return b0 | (b1 << 8)
        end
    finally
        Base.unlock(_LINEAR_MEM_LOCK)
    end
end

"""
    linear_mem_store_u8!(byte_offset::Int32, val::UInt8) -> Nothing

Store an unsigned byte `val` at `byte_offset` in module linear memory.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1451 InstructionsBuilder.i32_store8" "stores an unsigned byte into module linear memory at byte_offset; lowered directly to i32.store8" Base.reinterpret @noinline function linear_mem_store_u8!(byte_offset::Int32, val::UInt8)::Nothing
    local off = Int(reinterpret(UInt32, byte_offset))
    Base.lock(_LINEAR_MEM_LOCK)
    try
        off + 1 > length(_LINEAR_MEM_BUF) && throw(BoundsError(_LINEAR_MEM_BUF, off + 1))
        @inbounds _LINEAR_MEM_BUF[off + 1] = val
    finally
        Base.unlock(_LINEAR_MEM_LOCK)
    end
    return nothing
end

"""
    linear_mem_load_u8(byte_offset::Int32) -> UInt8

Load an unsigned byte from `byte_offset` in module linear memory.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1217 InstructionsBuilder.i32_load8_u" "loads an unsigned byte from module linear memory at byte_offset; lowered directly to i32.load8_u" Base.reinterpret @noinline function linear_mem_load_u8(byte_offset::Int32)::UInt8
    local off = Int(reinterpret(UInt32, byte_offset))
    Base.lock(_LINEAR_MEM_LOCK)
    try
        off + 1 > length(_LINEAR_MEM_BUF) && throw(BoundsError(_LINEAR_MEM_BUF, off + 1))
        @inbounds return _LINEAR_MEM_BUF[off + 1]
    finally
        Base.unlock(_LINEAR_MEM_LOCK)
    end
end

"""
    linear_mem_fill_u8!(byte_off::Int32, val::UInt8, len::Int32) -> Nothing

Fill `len` bytes of module linear memory starting at `byte_off` with `val`. Lowered directly to
WebAssembly `memory.fill` (unsigned 32-bit offset and length; out-of-bounds ranges throw
`BoundsError` natively and trap in WebAssembly).
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1555 InstructionsBuilder.memory_fill" "fills len bytes of module linear memory starting at byte_off with val; lowered directly to memory.fill" Base.reinterpret @noinline function linear_mem_fill_u8!(byte_off::Int32, val::UInt8, len::Int32)::Nothing
    local off = Int(reinterpret(UInt32, byte_off))
    local n = Int(reinterpret(UInt32, len))
    Base.lock(_LINEAR_MEM_LOCK)
    try
        off + n > length(_LINEAR_MEM_BUF) && throw(BoundsError(_LINEAR_MEM_BUF, off + n))
        @inbounds for i in (off + 1):(off + n)
            _LINEAR_MEM_BUF[i] = val
        end
    finally
        Base.unlock(_LINEAR_MEM_LOCK)
    end
    return nothing
end

"""
    linear_mem_copy_f32!(dst_byte_offset::Int32, src::Vector{Float32}, count::Int32) -> Nothing

Copy `count` `Float32` elements from `src[1:count]` into module linear memory starting at
`dst_byte_offset` using `linear_mem_store_f32!`. Compiles to a tight loop of direct `array.get`
and `f32.store` instructions with zero JS boundary crossings.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1415 InstructionsBuilder.f32_store" "copies count Float32 elements from a Julia Vector{Float32} into module linear memory via linear_mem_store_f32!, compiling directly to f32.store instructions without host calls" Base.Vector function linear_mem_copy_f32!(dst_byte_offset::Int32, src::Vector{Float32}, count::Int32)::Nothing
    count <= Int32(0) && return nothing
    local n = Int(count)
    n <= length(src) || throw(BoundsError(src, length(src) + 1))
    local off = dst_byte_offset
    @inbounds for i in 1:n
        linear_mem_store_f32!(off, src[i])
        off += Int32(4)
    end
    return nothing
end

"""
    linear_mem_copy_i32!(dst_off::Int32, src::Vector{Int32}, count::Int32) -> Nothing

Copy `count` `Int32` elements from `src[1:count]` into module linear memory starting at `dst_off`
using `linear_mem_store_i32!`. Compiles to a tight loop of direct `array.get` and `i32.store`
instructions with zero JS boundary crossings.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1379 InstructionsBuilder.i32_store" "copies count Int32 elements from a Julia Vector{Int32} into module linear memory via linear_mem_store_i32!, compiling directly to i32.store instructions without host calls" Base.Vector function linear_mem_copy_i32!(dst_off::Int32, src::Vector{Int32}, count::Int32)::Nothing
    count <= Int32(0) && return nothing
    local n = Int(count)
    n <= length(src) || throw(BoundsError(src, length(src) + 1))
    local off = dst_off
    @inbounds for i in 1:n
        linear_mem_store_i32!(off, src[i])
        off += Int32(4)
    end
    return nothing
end

"""
    linear_mem_copy_u8!(dst_off::Int32, src::Vector{UInt8}, count::Int32) -> Nothing

Copy `count` `UInt8` bytes from `src[1:count]` into module linear memory starting at `dst_off`
using `linear_mem_store_u8!`. Compiles to a tight loop of direct `array.get_u` and `i32.store8`
instructions with zero JS boundary crossings.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1451 InstructionsBuilder.i32_store8" "copies count UInt8 bytes from a Julia Vector{UInt8} into module linear memory via linear_mem_store_u8!, compiling directly to i32.store8 instructions without host calls" Base.Vector function linear_mem_copy_u8!(dst_off::Int32, src::Vector{UInt8}, count::Int32)::Nothing
    count <= Int32(0) && return nothing
    local n = Int(count)
    n <= length(src) || throw(BoundsError(src, length(src) + 1))
    local off = dst_off
    @inbounds for i in 1:n
        linear_mem_store_u8!(off, src[i])
        off += Int32(1)
    end
    return nothing
end
