# zlib 1.3.1, the version Julia ships (Zlib_jll), whose streams CodecZlib.jl and ChunkCodecLibZlib.jl drive: its C compiled to
# wasm (dev/clib/stdlib.sh) and linked into the program (src/julia/wasm_link.jl). Its other functions are called as any linked
# library's are (src/julia/apply_iterate.jl linked_call); those here take a z_stream, whose two pointers are into arrays of
# Julia's and whose lengths stand beside them.
#
# The z_stream a package allocates has the layout of the machine Julia runs on, 112 bytes, or 88 on Windows, whose `long` has 32
# bits, and stays Julia's.
# zlib works on one of its own in its memory, 56 bytes on wasm32, whose address the `state` of Julia's holds, as a process's holds
# that of zlib's state. A call copies in what `next_in` has left, calls zlib once, copies out what it wrote, and sets the fields
# zlib sets. So each call reads, writes and answers what a native one does. zlib allocates by its C library's malloc: a
# program's own `zalloc` and `zfree` are not called.

@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "zlib's functions that take a z_stream, by a port each (zlib_port); its others are called as any linked library's" Core.Symbol const ZLIB_STREAM_FUNCTIONS::NTuple{10,Symbol} = (:deflateInit_,
    :deflateInit2_, :deflate, :deflateReset, :deflateEnd, :inflateInit_, :inflateInit2_, :inflate, :inflateReset, :inflateEnd)

# zlib's answers these ports give themselves (zlib.h)
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "zlib.h's Z_STREAM_ERROR, a stream not begun or of another layout" Core.Int32 const Z_STREAM_ERROR = Int32(-2)
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "zlib.h's Z_MEM_ERROR" Core.Int32 const Z_MEM_ERROR = Int32(-4)
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "zlib.h's Z_VERSION_ERROR, a caller made for another version or layout" Core.Int32 const Z_VERSION_ERROR = Int32(-6)

# where the fields of Julia's z_stream are (zlib.h z_stream_s): next_in is at 0 and avail_in at 8 on every machine
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the places of z_stream's fields, by the width of C's long" Base.sizeof const Z_PLACES = sizeof(Clong) == 8 ?
    (size = Int32(112), total_in = 16, next_out = 24, avail_out = 32, total_out = 40, msg = 48, state = 56, kind = 88, check = 96) :
    (size = Int32(88), total_in = 12, next_out = 16, avail_out = 24, total_out = 28, msg = 32, state = 40, kind = 72, check = 76)

# zlib's own z_stream, in its memory: the address the `state` of Julia's holds, 0 before it is begun and after it ends
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "zlib's own stream, by the state field of Julia's" Base.unsafe_load @inline zlib_stream(p::Ptr{Cvoid})::UInt32 = UInt(unsafe_load(Ptr{Ptr{Cvoid}}(p + Z_PLACES.state))) % UInt32

# the message zlib left, copied out, as Julia's `msg` points at a text
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the message zlib left in its stream, as a text of Julia's" Base.unsafe_store! function zlib_message(p::Ptr{Cvoid}, z::UInt32)::Nothing
    local m = c_load32(z + UInt32(24))
    unsafe_store!(Ptr{Ptr{UInt8}}(p + Z_PLACES.msg), m == 0 ? Ptr{UInt8}(0) : Ptr{UInt8}(c_string_out(m)))
    return nothing
end

# deflateInit2_ and the rest: the version and the layout the caller was made for checked as zlib checks them, then a stream of
# zlib's own begun by `begun`, kept where zlib takes it
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "zlib's *Init functions check the caller's version and layout first" Base.unsafe_load function zlib_begin(begun::F, p::Ptr{Cvoid}, version::Ptr{UInt8}, size::Int32)::Int32 where {F}
    (version == Ptr{UInt8}(0) || unsafe_load(version) != UInt8('1') || size != Z_PLACES.size) && return Z_VERSION_ERROR
    p == C_NULL && return Z_STREAM_ERROR
    local z = c_malloc(UInt32(56))
    z == 0 && return Z_MEM_ERROR
    for k in 0:6
        c_store64(z + ((8 * k) % UInt32), UInt64(0))
    end
    local answer = begun(z)
    zlib_message(p, z)
    zlib_counted(p, z, UInt(0), UInt(0))
    unsafe_store!(Ptr{Ptr{Cvoid}}(p + Z_PLACES.state), answer == 0 ? Ptr{Cvoid}(UInt(z)) : C_NULL)
    answer == 0 || c_free(z)
    return answer
end
# the counts and the check value a call leaves in a stream
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the totals, the kind of data and the check value of zlib's stream, set in Julia's" Base.unsafe_store! function zlib_counted(p::Ptr{Cvoid}, z::UInt32, total_in::UInt, total_out::UInt)::Nothing
    unsafe_store!(Ptr{Culong}(p + Z_PLACES.total_in), total_in % Culong)
    unsafe_store!(Ptr{Culong}(p + Z_PLACES.total_out), total_out % Culong)
    unsafe_store!(Ptr{Cint}(p + Z_PLACES.kind), reinterpret(Int32, c_load32(z + UInt32(44))))
    unsafe_store!(Ptr{Culong}(p + Z_PLACES.check), c_load32(z + UInt32(48)) % Culong)
    return nothing
end

@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "zlib's deflateInit2_, on its own stream" Core.Int32 @noinline function zlib_port(::Val{:deflateInit2_}, p::Ptr{Cvoid}, level::Int32, method::Int32, bits::Int32, memory::Int32, strategy::Int32, version::Ptr{UInt8}, size::Int32)::Int32
    return zlib_begin(p, version, size) do z
        ccall((:deflateInit2_, "julia_c"), Int32, (UInt32, Int32, Int32, Int32, Int32, Int32, UInt32, Int32), z, level, method, bits, memory, strategy, ccall((:zlibVersion, "julia_c"), UInt32, ()), Int32(56))
    end
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "zlib's deflateInit_, on its own stream" Core.Int32 @noinline function zlib_port(::Val{:deflateInit_}, p::Ptr{Cvoid}, level::Int32, version::Ptr{UInt8}, size::Int32)::Int32
    return zlib_begin(p, version, size) do z
        ccall((:deflateInit_, "julia_c"), Int32, (UInt32, Int32, UInt32, Int32), z, level, ccall((:zlibVersion, "julia_c"), UInt32, ()), Int32(56))
    end
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "zlib's inflateInit2_, on its own stream" Core.Int32 @noinline function zlib_port(::Val{:inflateInit2_}, p::Ptr{Cvoid}, bits::Int32, version::Ptr{UInt8}, size::Int32)::Int32
    return zlib_begin(p, version, size) do z
        ccall((:inflateInit2_, "julia_c"), Int32, (UInt32, Int32, UInt32, Int32), z, bits, ccall((:zlibVersion, "julia_c"), UInt32, ()), Int32(56))
    end
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "zlib's inflateInit_, on its own stream" Core.Int32 @noinline function zlib_port(::Val{:inflateInit_}, p::Ptr{Cvoid}, version::Ptr{UInt8}, size::Int32)::Int32
    return zlib_begin(p, version, size) do z
        ccall((:inflateInit_, "julia_c"), Int32, (UInt32, UInt32, Int32), z, ccall((:zlibVersion, "julia_c"), UInt32, ()), Int32(56))
    end
end

# deflate and inflate: one call of zlib's over a copy of all the input there is, with room for all the output there may be
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "zlib reads and writes in its own memory" Base.unsafe_load function zlib_step(step::F, p::Ptr{Cvoid})::Int32 where {F}
    p == C_NULL && return Z_STREAM_ERROR
    local z = zlib_stream(p)
    z == 0 && return Z_STREAM_ERROR
    local from, to = unsafe_load(Ptr{Ptr{UInt8}}(p)), unsafe_load(Ptr{Ptr{UInt8}}(p + Z_PLACES.next_out))
    local given, room = unsafe_load(Ptr{UInt32}(p + 8)), unsafe_load(Ptr{UInt32}(p + Z_PLACES.avail_out))
    # an address of its own where there is nothing to read or write, null where Julia's is null, which zlib refuses by itself
    local input = from == Ptr{UInt8}(0) ? UInt32(0) : c_malloc(max(given, UInt32(1)))
    local output = to == Ptr{UInt8}(0) ? UInt32(0) : c_malloc(max(room, UInt32(1)))
    if (input == 0) != (from == Ptr{UInt8}(0)) || (output == 0) != (to == Ptr{UInt8}(0))
        c_free(input)
        c_free(output)
        return Z_MEM_ERROR
    end
    input == 0 || c_copy_in(input, from, Int(given))
    c_store32(z, input)
    c_store32(z + UInt32(4), given)
    c_store32(z + UInt32(12), output)
    c_store32(z + UInt32(16), room)
    local answer = step(z)
    local read, written = given - c_load32(z + UInt32(4)), room - c_load32(z + UInt32(16))
    output == 0 || c_copy_out(to, output, Int(written))
    c_free(input)
    c_free(output)
    unsafe_store!(Ptr{Ptr{UInt8}}(p), from + read)
    unsafe_store!(Ptr{UInt32}(p + 8), given - read)
    unsafe_store!(Ptr{Ptr{UInt8}}(p + Z_PLACES.next_out), to + written)
    unsafe_store!(Ptr{UInt32}(p + Z_PLACES.avail_out), room - written)
    zlib_counted(p, z, UInt(unsafe_load(Ptr{Culong}(p + Z_PLACES.total_in))) + read, UInt(unsafe_load(Ptr{Culong}(p + Z_PLACES.total_out))) + written)
    zlib_message(p, z)
    return answer
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "zlib's deflate, on its own stream" Core.Int32 @noinline function zlib_port(::Val{:deflate}, p::Ptr{Cvoid}, flush::Int32)::Int32
    return zlib_step(z -> ccall((:deflate, "julia_c"), Int32, (UInt32, Int32), z, flush), p)
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "zlib's inflate, on its own stream" Core.Int32 @noinline function zlib_port(::Val{:inflate}, p::Ptr{Cvoid}, flush::Int32)::Int32
    return zlib_step(z -> ccall((:inflate, "julia_c"), Int32, (UInt32, Int32), z, flush), p)
end

# a stream begun again, or ended and its memory given back
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a stream of zlib's begun again, its totals 0" Core.Int32 function zlib_reset(reset::F, p::Ptr{Cvoid})::Int32 where {F}
    local z = p == C_NULL ? UInt32(0) : zlib_stream(p)
    z == 0 && return Z_STREAM_ERROR
    local answer = reset(z)
    answer == 0 && zlib_counted(p, z, UInt(0), UInt(0))
    zlib_message(p, z)
    return answer
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a stream of zlib's ended, its memory freed" Core.Int32 function zlib_end(ended::F, p::Ptr{Cvoid})::Int32 where {F}
    local z = p == C_NULL ? UInt32(0) : zlib_stream(p)
    z == 0 && return Z_STREAM_ERROR
    local answer = ended(z)
    c_free(z)
    unsafe_store!(Ptr{Ptr{Cvoid}}(p + Z_PLACES.state), C_NULL)
    return answer
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "zlib's deflateReset, on its own stream" Core.Int32 @noinline zlib_port(::Val{:deflateReset}, p::Ptr{Cvoid})::Int32 = zlib_reset(z -> ccall((:deflateReset, "julia_c"), Int32, (UInt32,), z), p)
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "zlib's inflateReset, on its own stream" Core.Int32 @noinline zlib_port(::Val{:inflateReset}, p::Ptr{Cvoid})::Int32 = zlib_reset(z -> ccall((:inflateReset, "julia_c"), Int32, (UInt32,), z), p)
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "zlib's deflateEnd, on its own stream" Core.Int32 @noinline zlib_port(::Val{:deflateEnd}, p::Ptr{Cvoid})::Int32 = zlib_end(z -> ccall((:deflateEnd, "julia_c"), Int32, (UInt32,), z), p)
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "zlib's inflateEnd, on its own stream" Core.Int32 @noinline zlib_port(::Val{:inflateEnd}, p::Ptr{Cvoid})::Int32 = zlib_end(z -> ccall((:inflateEnd, "julia_c"), Int32, (UInt32,), z), p)
