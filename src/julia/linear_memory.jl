# General-purpose zero-copy WebAssembly linear memory staging primitives for host interop
# (WebGPU, WebGL, WebAudio, Canvas, Image, and scientific visualization buffers).
#
# In native Julia, operations read and write a module-local growable Vector{UInt8} (initially 1
# WebAssembly 64 KiB page, zero-initialized) using IEEE-754 little-endian byte order so native
# unit tests match compiled WebAssembly bit-for-bit (Charter C3).
#
# In compiled Wasm, each primitive listed in LOWERED_PRIMITIVES (src/julia/lowered.jl) is lowered
# directly in src/intrinsics.jl (Val(:linear_memory)) to Wasm linear memory instructions
# (f32.store, f32.load, i32.store, i32.load, i32.store8, i32.load8_u, memory.size, memory.grow),
# lazily defining and exporting one module linear memory ("memory") only when referenced.

@quarantine pin"wasm_builder/lib/src/builder/memories.dart:18 MemoriesBuilder.define" "backing byte buffer for native Julia evaluation of module linear memory staging primitives (1 initial 64 KiB page, zero-initialized, matching WebAssembly linear memory semantics)" Base.zeros const _LINEAR_MEM_BUF::Vector{UInt8} = Base.zeros(UInt8, 65536)

@quarantine pin"wasm_builder/lib/src/builder/memories.dart:18 MemoriesBuilder.define" "resets the native Julia linear memory staging buffer to 1 zero-initialized 64 KiB page to match a freshly instantiated Wasm module during differential testing" Base.resize! function _linear_mem_reset!()::Nothing
    resize!(_LINEAR_MEM_BUF, 65536)
    fill!(_LINEAR_MEM_BUF, 0x00)
    return nothing
end

"""
    linear_mem_ensure!(byte_len::Int32) -> Int32

Ensure the module's linear memory has capacity for at least `byte_len` bytes, growing in 64 KiB
WebAssembly pages (zero-initialized) as needed, and return the current byte capacity.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1548 InstructionsBuilder.memory_grow" "ensures module linear memory holds at least byte_len bytes by growing in 64 KiB pages and returning current byte capacity; lowered to memory.size and memory.grow" Base.resize! @noinline function linear_mem_ensure!(byte_len::Int32)::Int32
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
end

"""
    linear_mem_store_f32!(byte_offset::Int32, val::Float32) -> Nothing

Store `val` in IEEE-754 little-endian representation at `byte_offset` in module linear memory.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1415 InstructionsBuilder.f32_store" "stores a Float32 in little-endian IEEE-754 bit layout into module linear memory at byte_offset; lowered directly to f32.store" Base.reinterpret @noinline function linear_mem_store_f32!(byte_offset::Int32, val::Float32)::Nothing
    local bits = reinterpret(UInt32, val)
    local off = Int(reinterpret(UInt32, byte_offset))
    off + 4 > length(_LINEAR_MEM_BUF) && throw(BoundsError(_LINEAR_MEM_BUF, off + 4))
    @inbounds begin
        _LINEAR_MEM_BUF[off + 1] = UInt8(bits & 0x000000ff)
        _LINEAR_MEM_BUF[off + 2] = UInt8((bits >> 8) & 0x000000ff)
        _LINEAR_MEM_BUF[off + 3] = UInt8((bits >> 16) & 0x000000ff)
        _LINEAR_MEM_BUF[off + 4] = UInt8((bits >> 24) & 0x000000ff)
    end
    return nothing
end

"""
    linear_mem_load_f32(byte_offset::Int32) -> Float32

Load a `Float32` in IEEE-754 little-endian representation from `byte_offset` in module linear memory.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1173 InstructionsBuilder.f32_load" "loads a Float32 in little-endian IEEE-754 bit layout from module linear memory at byte_offset; lowered directly to f32.load" Base.reinterpret @noinline function linear_mem_load_f32(byte_offset::Int32)::Float32
    local off = Int(reinterpret(UInt32, byte_offset))
    off + 4 > length(_LINEAR_MEM_BUF) && throw(BoundsError(_LINEAR_MEM_BUF, off + 4))
    @inbounds begin
        local b0 = UInt32(_LINEAR_MEM_BUF[off + 1])
        local b1 = UInt32(_LINEAR_MEM_BUF[off + 2])
        local b2 = UInt32(_LINEAR_MEM_BUF[off + 3])
        local b3 = UInt32(_LINEAR_MEM_BUF[off + 4])
        return reinterpret(Float32, b0 | (b1 << 8) | (b2 << 16) | (b3 << 24))
    end
end

"""
    linear_mem_store_i32!(byte_offset::Int32, val::Int32) -> Nothing

Store a 32-bit little-endian integer `val` at `byte_offset` in module linear memory.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1379 InstructionsBuilder.i32_store" "stores a 32-bit little-endian integer into module linear memory at byte_offset; lowered directly to i32.store" Base.reinterpret @noinline function linear_mem_store_i32!(byte_offset::Int32, val::Int32)::Nothing
    local bits = reinterpret(UInt32, val)
    local off = Int(reinterpret(UInt32, byte_offset))
    off + 4 > length(_LINEAR_MEM_BUF) && throw(BoundsError(_LINEAR_MEM_BUF, off + 4))
    @inbounds begin
        _LINEAR_MEM_BUF[off + 1] = UInt8(bits & 0x000000ff)
        _LINEAR_MEM_BUF[off + 2] = UInt8((bits >> 8) & 0x000000ff)
        _LINEAR_MEM_BUF[off + 3] = UInt8((bits >> 16) & 0x000000ff)
        _LINEAR_MEM_BUF[off + 4] = UInt8((bits >> 24) & 0x000000ff)
    end
    return nothing
end

"""
    linear_mem_load_i32(byte_offset::Int32) -> Int32

Load a 32-bit little-endian integer from `byte_offset` in module linear memory.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1147 InstructionsBuilder.i32_load" "loads a 32-bit little-endian integer from module linear memory at byte_offset; lowered directly to i32.load" Base.reinterpret @noinline function linear_mem_load_i32(byte_offset::Int32)::Int32
    local off = Int(reinterpret(UInt32, byte_offset))
    off + 4 > length(_LINEAR_MEM_BUF) && throw(BoundsError(_LINEAR_MEM_BUF, off + 4))
    @inbounds begin
        local b0 = UInt32(_LINEAR_MEM_BUF[off + 1])
        local b1 = UInt32(_LINEAR_MEM_BUF[off + 2])
        local b2 = UInt32(_LINEAR_MEM_BUF[off + 3])
        local b3 = UInt32(_LINEAR_MEM_BUF[off + 4])
        return reinterpret(Int32, b0 | (b1 << 8) | (b2 << 16) | (b3 << 24))
    end
end

"""
    linear_mem_store_u8!(byte_offset::Int32, val::UInt8) -> Nothing

Store an unsigned byte `val` at `byte_offset` in module linear memory.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1451 InstructionsBuilder.i32_store8" "stores an unsigned byte into module linear memory at byte_offset; lowered directly to i32.store8" Base.reinterpret @noinline function linear_mem_store_u8!(byte_offset::Int32, val::UInt8)::Nothing
    local off = Int(reinterpret(UInt32, byte_offset))
    _LINEAR_MEM_BUF[off + 1] = val
    return nothing
end

"""
    linear_mem_load_u8(byte_offset::Int32) -> UInt8

Load an unsigned byte from `byte_offset` in module linear memory.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:1217 InstructionsBuilder.i32_load8_u" "loads an unsigned byte from module linear memory at byte_offset; lowered directly to i32.load8_u" Base.reinterpret @noinline function linear_mem_load_u8(byte_offset::Int32)::UInt8
    local off = Int(reinterpret(UInt32, byte_offset))
    return _LINEAR_MEM_BUF[off + 1]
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
