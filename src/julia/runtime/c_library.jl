# The C libraries a program links (src/julia/wasm_link.jl) as the ports of their functions reach them: a memory of their own, whose
# addresses and sizes are 32 bits, and the room a call's operands are copied to (dev/clib/shim.c). A program's own data stays
# Julia's: a call copies its operands in and its results out, and holds no address between calls but PCRE2's compiled patterns.
#
# The design is WasmCompat.jl's (ext/WasmCompatPCRE2Ext.jl, JuliaWASM, MIT).

@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the C libraries' memory is their own, reached by the accesses they export, where C's is the process's" Core.UInt32 c_malloc(n::UInt32)::UInt32 =
    ccall((:malloc, "julia_c"), UInt32, (UInt32,), n)
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the C libraries' memory is their own, reached by the accesses they export, where C's is the process's" Core.UInt32 c_free(a::UInt32)::Nothing =
    ccall((:free, "julia_c"), Cvoid, (UInt32,), a)
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the C libraries' memory is their own, reached by the accesses they export, where C's is the process's" Core.UInt32 c_load8(a::UInt32)::UInt32 =
    ccall((:mem_load8, "julia_c"), UInt32, (UInt32,), a)
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the C libraries' memory is their own, reached by the accesses they export, where C's is the process's" Core.UInt32 c_load32(a::UInt32)::UInt32 =
    ccall((:mem_load32, "julia_c"), UInt32, (UInt32,), a)
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the C libraries' memory is their own, reached by the accesses they export, where C's is the process's" Core.UInt32 c_load64(a::UInt32)::UInt64 =
    ccall((:mem_load64, "julia_c"), UInt64, (UInt32,), a)
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the C libraries' memory is their own, reached by the accesses they export, where C's is the process's" Core.UInt32 c_store8(a::UInt32, v::UInt32)::Nothing =
    ccall((:mem_store8, "julia_c"), Cvoid, (UInt32, UInt32), a, v)
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the C libraries' memory is their own, reached by the accesses they export, where C's is the process's" Core.UInt32 c_store32(a::UInt32, v::UInt32)::Nothing =
    ccall((:mem_store32, "julia_c"), Cvoid, (UInt32, UInt32), a, v)
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the C libraries' memory is their own, reached by the accesses they export, where C's is the process's" Core.UInt32 c_store64(a::UInt32, v::UInt64)::Nothing =
    ccall((:mem_store64, "julia_c"), Cvoid, (UInt32, UInt64), a, v)
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "room of at least n bytes for a call's operand k, kept for the next call" Core.UInt32 c_room(k::UInt32, n::UInt32)::UInt32 =
    ccall((:wt_room, "julia_c"), UInt32, (UInt32, UInt32), k, n)
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the memory a large operand or result left, freed" Core.Nothing c_trim()::Nothing =
    ccall((:wt_trim, "julia_c"), Cvoid, ())

# copies `n` bytes from `p` to `a` in the C libraries' memory, eight at a time; whether they are all ASCII
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a C library reads a text in its own memory" Base.unsafe_load @noinline function c_copy_in(a::UInt32, p::Ptr{UInt8}, n::Int)::Bool
    local i = 0
    local high = UInt64(0)
    while i + 8 <= n
        local w = unsafe_load(Ptr{UInt64}(p + i))
        high |= w
        c_store64(a + (i % UInt32), w)
        i += 8
    end
    while i < n
        local c = unsafe_load(p, i + 1)
        high |= c
        c_store8(a + (i % UInt32), UInt32(c))
        i += 1
    end
    return high & 0x8080808080808080 == 0
end
# the `n` bytes at `a` copied to `p`
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a text a C library wrote in its own memory" Base.unsafe_store! @noinline function c_copy_out(p::Ptr{UInt8}, a::UInt32, n::Int)::Nothing
    for i in 1:n
        unsafe_store!(p, c_load8(a + ((i - 1) % UInt32)) % UInt8, i)
    end
    return nothing
end
# a C string of the library's, and the bytes of one of Julia's with its NUL
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a C string a library returns, copied out with its NUL" Base.pointer @noinline function c_string_out(a::UInt32)::Ptr{Int8}
    local n = 0
    while c_load8(a + (n % UInt32)) != 0
        n += 1
    end
    local text = Memory{UInt8}(undef, n + 1)
    c_copy_out(pointer(text), a, n + 1)
    return Ptr{Int8}(pointer(text))
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a C string a library reads, copied in with its NUL" Base.unsafe_load @noinline function c_string_in(k::UInt32, p::Ptr{UInt8})::UInt32
    local n = 0
    while unsafe_load(p, n + 1) != 0x00
        n += 1
    end
    local a = c_room(k, (n + 1) % UInt32)
    c_copy_in(a, p, n)
    c_store8(a + (n % UInt32), UInt32(0))
    return a
end
