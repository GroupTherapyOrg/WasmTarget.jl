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
    a == 0 && return Ptr{Int8}(0)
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

# The operands of a call of a linked library no port is written for (src/julia/apply_iterate.jl linked_call). Each pointer's
# data is copied into the library's memory before the call and out of it after, as Emscripten's ccall copies an array it is given
# (src/lib/libccall.js, its `array`). Two pointers into one array, a matrix's and one of its columns', are two addresses in
# one copy, as they are in Julia's process; the first of them holds the copy.
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the pointers a call is given and the copies of what they point into" Core.Ptr struct COperands
    pointers::Memory{Ptr{Cvoid}}
    copies::Memory{UInt32}
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "room for the operands of a call" Core.Memory function COperands(n::Int)::COperands
    return COperands(Memory{Ptr{Cvoid}}(undef, n), fill!(Memory{UInt32}(undef, n), UInt32(0)))
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a value in the C libraries' memory" Base.reinterpret @inline function c_store(a::UInt32, v::T)::Nothing where {T}
    return sizeof(T) == 8 ? c_store64(a, reinterpret(UInt64, v)) : sizeof(T) == 4 ? c_store32(a, reinterpret(UInt32, v)) :
        sizeof(T) == 2 ? (c_store8(a, UInt32(reinterpret(UInt16, v) & 0x00ff)); c_store8(a + UInt32(1), UInt32(reinterpret(UInt16, v) >> 8))) :
        c_store8(a, UInt32(reinterpret(UInt8, v)))
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a complex number in the C libraries' memory, its real part first" Base.real @inline function c_store(a::UInt32, v::Complex{T})::Nothing where {T}
    c_store(a, real(v))
    return c_store(a + (sizeof(T) % UInt32), imag(v))
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a value of the C libraries' memory, of the type a pointer is to" Base.reinterpret @inline function c_load(as::Ptr{T}, a::UInt32)::T where {T}
    return sizeof(T) == 8 ? reinterpret(T, c_load64(a)) : sizeof(T) == 4 ? reinterpret(T, c_load32(a)) :
        sizeof(T) == 2 ? reinterpret(T, (c_load8(a) | c_load8(a + UInt32(1)) << 8) % UInt16) : reinterpret(T, c_load8(a) % UInt8)
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a complex number of the C libraries' memory, its real part first" Base.complex @inline function c_load(as::Ptr{Complex{T}}, a::UInt32)::Complex{T} where {T}
    return complex(c_load(Ptr{T}(as), a), c_load(Ptr{T}(as), a + (sizeof(T) % UInt32)))
end
# the first byte of what a pointer points into, and how many it holds: an array's, or those of the one value of a Ref
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "what a pointer points into, whole" Core.Ptr function c_whole(p::Ptr{T})::Tuple{Ptr{T},Int} where {T}
    local n = wasm_pointer_extent(p)
    n < 0 && return (p, sizeof(T))
    return (p - wasm_pointer_offset(p), n)
end
# the address a call is given for a pointer: into the copy of its data, made here unless an earlier pointer's holds it. A
# pointer to nothing (C_NULL, or an address the library itself returned) is its own number
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the address a library is given for a pointer" Core.Ptr @noinline function c_operand(c::COperands, k::Int, p::Ptr{T})::UInt32 where {T}
    c.pointers[k] = Ptr{Cvoid}(p)
    wasm_pointer_based(p) || return wasm_pointer_offset(p) % UInt32
    local whole, n = c_whole(p)
    local at = (UInt(p - whole) % UInt32)
    for j in 1:k-1
        c.copies[j] != 0 && wasm_pointer_same_base(c.pointers[j], p) && return c.copies[j] + at
    end
    # C's malloc(0) may answer 0, which says the copy is another's
    local a = c_malloc(max(n, 8) % UInt32)
    a == 0 && throw(OutOfMemoryError())
    c.copies[k] = a
    local step = sizeof(T)
    for i in 1:div(n, step)
        c_store(a + (((i - 1) * step) % UInt32), unsafe_load(whole, i))
    end
    for i in n-rem(n, step):n-1
        c_store8(a + (i % UInt32), UInt32(unsafe_load(Ptr{UInt8}(whole), i + 1)))
    end
    return a + at
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "what a library wrote where a pointer points" Core.Ptr @noinline function c_result(c::COperands, k::Int, p::Ptr{T})::Nothing where {T}
    local a = c.copies[k]
    a == 0 && return nothing
    local whole, n = c_whole(p)
    local step = sizeof(T)
    for i in 1:div(n, step)
        unsafe_store!(whole, c_load(p, a + (((i - 1) * step) % UInt32)), i)
    end
    for i in n-rem(n, step):n-1
        unsafe_store!(Ptr{UInt8}(whole), c_load8(a + (i % UInt32)) % UInt8, i + 1)
    end
    c_free(a)
    return nothing
end
# a text, which a library reads to its NUL and does not write
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the address a library is given for a text" Base.unsafe_load @noinline function c_operand(c::COperands, k::Int, s::Cstring)::UInt32
    local p = Ptr{UInt8}(s)
    c.pointers[k] = Ptr{Cvoid}(p)
    wasm_pointer_based(p) || return wasm_pointer_offset(p) % UInt32
    local n = 0
    while unsafe_load(p, n + 1) != 0x00
        n += 1
    end
    local a = c_malloc((n + 1) % UInt32)
    a == 0 && throw(OutOfMemoryError())
    c.copies[k] = a
    c_copy_in(a, p, n)
    c_store8(a + (n % UInt32), UInt32(0))
    return a
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a text's copy, freed after the call" Base.Cstring @noinline function c_result(c::COperands, k::Int, s::Cstring)::Nothing
    c.copies[k] == 0 || c_free(c.copies[k])
    return nothing
end
# the address a library gave, as a pointer into what the program gave it where it lies there (C's `strchr` gives a place in its own argument);
# else `before`, what the operands before this one said
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "an address a library gives lies in its copy of an operand, and is the program's own pointer there" Core.Ptr @noinline function c_given(c::COperands, k::Int, p::Ptr{T}, a::UInt32, before::Ptr{Cvoid})::Ptr{Cvoid} where {T}
    local copy = c.copies[k]
    copy == 0 && return before
    local whole, n = c_whole(p)
    return copy <= a && a - copy <= n ? Ptr{Cvoid}(whole + Int(a - copy)) : before
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "an address a library gives in an untyped operand" Core.Ptr @noinline c_given(c::COperands, k::Int, p::Ptr{Cvoid}, a::UInt32, before::Ptr{Cvoid})::Ptr{Cvoid} =
    c_given(c, k, Ptr{UInt32}(p), a, before)
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "an address a library gives in a text it was given" Base.Cstring @noinline function c_given(c::COperands, k::Int, s::Cstring, a::UInt32, before::Ptr{Cvoid})::Ptr{Cvoid}
    local copy = c.copies[k]
    (copy == 0 || a < copy) && return before
    local p = Ptr{UInt8}(s)
    for i in 0:Int(a - copy)-1
        unsafe_load(p, i + 1) == 0x00 && return before
    end
    return Ptr{Cvoid}(p + Int(a - copy))
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a list of addresses is no data of the program's that a library gives a place in" Core.Ptr function c_given(c::COperands, k::Int, p::Ptr{Ptr{T}}, a::UInt32, before::Ptr{Cvoid})::Ptr{Cvoid} where {T}
    return before
end
# a pointer to addresses, a place a library writes one of its own in (`Ref{Ptr{Cvoid}}()`, for the handle it opens) or a list of them: each
# is 4 bytes in its memory and 8 in Julia's. One of Julia's own memory is no address there
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "how many addresses there are from a pointer on, in a list of them or in the one place of a Ref" Base.length @inline function c_addresses(p::Ptr{Ptr{T}})::Int where {T}
    return wasm_pointer_direct(p) ? length(wasm_pointer_memory(p)) - Int(wasm_pointer_offset(p) >> 3) : 1
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the address a library is given for a place that holds addresses" Core.Ptr @noinline function c_operand(c::COperands, k::Int, p::Ptr{Ptr{T}})::UInt32 where {T}
    c.pointers[k] = Ptr{Cvoid}(p)
    wasm_pointer_based(p) || return wasm_pointer_offset(p) % UInt32
    local n = c_addresses(p)
    local a = c_malloc((4 * n + 4) % UInt32)
    a == 0 && throw(OutOfMemoryError())
    c.copies[k] = a
    for i in 1:n
        local held = unsafe_load(p, i)
        wasm_pointer_based(held) && throw(ArgumentError("an address of Julia's memory in an array a C library reads, which has a memory of its own"))
        c_store32(a + ((4 * (i - 1)) % UInt32), UInt(held) % UInt32)
    end
    return a
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the addresses a library wrote where a pointer points" Core.Ptr @noinline function c_result(c::COperands, k::Int, p::Ptr{Ptr{T}})::Nothing where {T}
    local a = c.copies[k]
    a == 0 && return nothing
    for i in 1:c_addresses(p)
        unsafe_store!(p, Ptr{T}(UInt(c_load32(a + ((4 * (i - 1)) % UInt32)))), i)
    end
    c_free(a)
    return nothing
end
# a pointer to values of no declared type, C's `void *`: the words of the array it is into
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the address a library is given for an untyped pointer" Core.Ptr @noinline function c_operand(c::COperands, k::Int, p::Ptr{Cvoid})::UInt32
    wasm_pointer_based(p) && wasm_pointer_extent(p) < 0 && throw(ArgumentError("a Ptr{Cvoid} to an object that is no array, whose size a library's call needs"))
    return c_operand(c, k, Ptr{UInt32}(p))
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "what a library wrote where an untyped pointer points" Core.Ptr @noinline function c_result(c::COperands, k::Int, p::Ptr{Cvoid})::Nothing
    return c_result(c, k, Ptr{UInt32}(p))
end
# a struct a library's function is given or gives by value, at the address clang passes for it on wasm32, and its value read back
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a struct passed by value, in the C libraries' memory" Core.UInt32 @noinline function c_struct(v::T)::UInt32 where {T}
    local a = c_malloc(sizeof(T) % UInt32)
    a == 0 && throw(OutOfMemoryError())
    c_store(a, v)
    return a
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a struct a library's function returned, read from the C libraries' memory" Core.UInt32 @noinline function c_struct_out(as::Ptr{T}, a::UInt32)::T where {T}
    local v = c_load(as, a)
    c_free(a)
    return v
end
# the line OpenBLAS prints where a routine refuses an argument (driver/others/xerbla.c), which dev/clib/blas.c keeps
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a routine's refusal of an argument, on standard output as OpenBLAS prints it" Core.write @noinline function c_blas_refusal()::Nothing
    local a = ccall((:wt_blas_refusal, "julia_c"), UInt32, ())
    a == 0 && return nothing
    while true
        local c = c_load8(a) % UInt8
        c == 0x00 && return nothing
        Core.write(Core.stdout, c)
        a += UInt32(1)
    end
end
