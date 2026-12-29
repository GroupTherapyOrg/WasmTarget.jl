# A pointer's comparisons by overlay: Base compares two pointers by their integer addresses
# (julia/base/pointer.jl:310-312, `UInt(x) == UInt(y)`, `<` and `-` likewise, UInt a bitcast of the bits,
# julia/base/boot.jl:968 UInt), and WasmTarget's pointer is a managed pointer, its base and its byte offset
# (src/julia/classes.jl managed_pointer, dart's byte view: a buffer's data array and its offsetInBytes,
# sdk/lib/_internal/wasm/common/typed_data.dart:93 ByteDataBase.offsetInBytes), whose address as an integer
# exists only where it has no base. Each method is replaced in WasmTarget's overlay method table
# (METHOD_TABLE, src/julia/interpreter.jl) by one that answers over the parts (src/julia/wasm_array.jl
# wasm_pointer_based, wasm_pointer_same_base, wasm_pointer_offset) only where Julia's answer is fixed by them:
# - two pointers of one base, the root holding their data (its owner, or for a wrap the memory whose data it
#   shares), by their offsets: the address of each is its data's plus its offset, as dart reads a view's byte at
#   its offsetInBytes plus the index within one buffer (typed_data.dart:515);
# - two of distinct bases, unequal: dart's two buffers are equal only when their data arrays are one object
#   (sdk/lib/_internal/wasm/common/typed_data.dart:1243 _I8ByteBuffer.==), one base holds one data range, and
#   Julia gives each memory its own storage, inline behind its own header or a block of its own
#   (julia/src/genericmemory.c:30 jl_alloc_genericmemory_unchecked), so no address within one is an address
#   within another. A pointer past one's end (`pointer(a) + sizeof(a)`, an offset of the array's length times
#   its elsize) is within none, and whether its native address equals another object's address depends on where
#   the allocator placed the two, which Julia's semantics do not define: Base's `==` of two pointers is the
#   equality of their integers (julia/base/pointer.jl:310 `==(x::Ptr, y::Ptr) = UInt(x) == UInt(y)`) and its `+`
#   adds bytes to the integer (:314 `+(x::Ptr, y::Integer) = add_ptr(x, (y % UInt) % UInt)`, whose intrinsic is
#   julia/src/runtime_intrinsics.c:1742 jl_add_ptr, `(char*)jl_unbox_long(ptr) + jl_unbox_ulong(offset)`), each
#   answering whatever addresses the allocator gave. So the differential oracle cannot decide that pair either (a
#   native run answers by its heap's layout), and false across bases is the one well-defined answer: Julia's own
#   for every pair within the two, and dart's buffer identity's;
# - C_NULL, address 0 (julia/base/pointer.jl:18 C_NULL), against a pointer into a data array: unequal and
#   below it, as Julia's allocator throws rather than return a null block (jl_gc_managed_malloc,
#   julia/src/gc-stock.c:3827), so no object's address is 0; and no unsigned address is below 0, Base's own
#   UInt order.
# Where the answer depends on where Julia placed an object (two objects' order or distance, an object's
# address against a nonzero integer), WasmTarget holds no answer, and dart's views of two buffers have no
# order either: Base's body reads the integer address, which a pointer into a data array does not have, the
# bitcast arm's gap at run time, located (src/intrinsics.jl's pointer arm), never an invented order. The
# overlays are consistent: natively every pointer has no base, so each computes Base's own answer.
# precedent(dart: the wasm target's @patch libraries, sdk/lib/_internal/wasm, its byte views compared by
# their buffers' data arrays). Julia's differs: Julia compares integer addresses; a pointer of no object is
# an integer here too, compared as Base compares it.

@quarantine pin"julia/base/boot.jl:968 UInt" "Base compares two pointers' integer addresses, UInt of each (julia/base/pointer.jl:310); a managed pointer into a data array has none, so two of one base compare their offsets, as dart's view reads at its offsetInBytes within one buffer, two of distinct data arrays are unequal, as dart's two buffers are equal only when their data arrays are identical and Julia gives each memory its own storage, the one well-defined answer (a pointer past one array's end equals another object's address natively only by the allocator's layout, which Julia's semantics, julia/base/pointer.jl:310 and :314's integer == and +, do not define, so the differential oracle cannot decide it either), and one into a data array is unequal to C_NULL, as no object's address is 0; any other pair reads the integer addresses, a located gap at run time where one has a base" Base.:(==) @consistent_overlay METHOD_TABLE function Base.:(==)(x::Ptr, y::Ptr)::Bool
    wasm_pointer_same_base(x, y) && return wasm_pointer_offset(x) == wasm_pointer_offset(y)
    # distinct bases: two owners of data, or one and an integer address
    wasm_pointer_based(x) && wasm_pointer_based(y) && return false
    (wasm_pointer_based(x) ? wasm_pointer_offset(y) : wasm_pointer_offset(x)) == 0 && return false
    return UInt(x) == UInt(y)
end

@quarantine pin"julia/base/boot.jl:968 UInt" "Base orders two pointers by their integer addresses, UInt of each (julia/base/pointer.jl:311); a managed pointer into a data array has none, so two of one base order by their offsets, as dart's view's offsetInBytes within one buffer, C_NULL's 0 is below every object's address, none of which is 0, and no unsigned address is below 0; two of distinct objects have no order WasmTarget holds and read the integer addresses, a located gap at run time" Base.:(<) @consistent_overlay METHOD_TABLE function Base.:(<)(x::Ptr, y::Ptr)::Bool
    wasm_pointer_same_base(x, y) && return wasm_pointer_offset(x) < wasm_pointer_offset(y)
    !wasm_pointer_based(x) && wasm_pointer_offset(x) == 0 && return true
    !wasm_pointer_based(y) && wasm_pointer_offset(y) == 0 && return false
    return UInt(x) < UInt(y)
end

@quarantine pin"julia/base/boot.jl:968 UInt" "Base's distance of two pointers is the difference of their integer addresses, UInt of each (julia/base/pointer.jl:312); two managed pointers of one base differ by their offsets, as dart's view's offsetInBytes within one buffer; two of distinct objects have no distance WasmTarget holds and read the integer addresses, a located gap at run time" Base.:(-) @consistent_overlay METHOD_TABLE function Base.:(-)(x::Ptr, y::Ptr)::UInt
    wasm_pointer_same_base(x, y) && return wasm_pointer_offset(x) - wasm_pointer_offset(y)
    return UInt(x) - UInt(y)
end

# the copy of `n` bytes C's memmove makes, over managed pointers: one array.copy where both are in arrays of one storage, on whole
# elements, else a walk, as dart's typed lists copy (sdk/lib/_internal/wasm/common/typed_data.dart:2459 _trySetRangeFastPath, then
# setRange's elements): eight bytes at a time where both arrays differ and both offsets allow it, and from the end where one array's
# bytes move up over themselves. An object that is no array has no bytes to walk: wasm_pointer_copy! ends the program, located
@quarantine pin"julia/base/cmem.jl:26 memmove" "Base's memmove is the C library's through a ccall no host supplies; over managed pointers it copies the data arrays their bases own" Base.unsafe_store! function _memmove_managed(dst::Ptr{Cvoid}, src::Ptr{Cvoid}, n::UInt)::Nothing
    if n == 0 || wasm_pointer_one_storage(dst, src, n) || wasm_pointer_extent(dst) < 0 || wasm_pointer_extent(src) < 0
        wasm_pointer_copy!(dst, src, n)
        return nothing
    end
    local (d, s) = Ptr{UInt8}(dst), Ptr{UInt8}(src)
    local (to, from) = wasm_pointer_offset(dst), wasm_pointer_offset(src)
    local same = wasm_pointer_same_base(dst, src)
    if same && to > from
        for i in n:-1:UInt(1)
            Base.unsafe_store!(d, unsafe_load(s, i), i)
        end
        return nothing
    end
    local words = !same && (to | from) & 0x07 == 0 ? n >> 3 : UInt(0)
    for i in UInt(1):words
        Base.unsafe_store!(Ptr{UInt64}(dst), unsafe_load(Ptr{UInt64}(src), i), i)
    end
    for i in (words<<3)+1:n
        Base.unsafe_store!(d, unsafe_load(s, i), i)
    end
    return nothing
end

# C's memcpy and memmove by overlay: Base calls the C library's through a ccall (julia/base/cmem.jl:12 memcpy, :26
# memmove), which no host supplies, and over managed pointers the bytes are the data arrays their bases own: each is
# replaced by the copy between those arrays (_memmove_managed), returning `dst` as C's
# do. The overlays are consistent: natively the copy is C's memmove, which memcpy's answer is wherever memcpy's is
# defined (the ranges apart).
@quarantine pin"julia/base/cmem.jl:12 memcpy" "Base's memcpy is the C library's through a ccall no host supplies; over managed pointers it copies the data arrays their bases own" Base.memcpy @consistent_overlay METHOD_TABLE function Base.memcpy(dst::Ptr, src::Ptr, n::Integer)::Ptr{Cvoid}
    Base.@_terminates_globally_meta
    _memmove_managed(Ptr{Cvoid}(dst), Ptr{Cvoid}(src), n % Csize_t)
    return Ptr{Cvoid}(dst)
end

@quarantine pin"julia/base/cmem.jl:26 memmove" "Base's memmove is the C library's through a ccall no host supplies; over managed pointers it copies the data arrays their bases own" Base.memmove @consistent_overlay METHOD_TABLE function Base.memmove(dst::Ptr, src::Ptr, n::Integer)::Ptr{Cvoid}
    Base.@_terminates_globally_meta
    _memmove_managed(Ptr{Cvoid}(dst), Ptr{Cvoid}(src), n % Csize_t)
    return Ptr{Cvoid}(dst)
end

# C's memcmp and memset the same way: the bytes read, or written, through the managed pointers
@quarantine pin"julia/base/cmem.jl:54 memcmp" "Base's memcmp is the C library's through a ccall no host supplies; over managed pointers it reads the bytes, the first two that differ deciding, by a sign alone, as C promises no more" Base.memcmp @overlay METHOD_TABLE function Base.memcmp(a::Ptr, b::Ptr, n::Integer)::Int
    Base.@_terminates_globally_meta
    local (x, y) = Ptr{UInt8}(a), Ptr{UInt8}(b)
    for i in 1:Int(n)
        local (c, d) = unsafe_load(x, i), unsafe_load(y, i)
        c == d || return c < d ? -1 : 1
    end
    return 0
end
@quarantine pin"julia/base/cmem.jl:40 memset" "julia/base/cmem.jl:40 calls C's memset, which no host supplies; over managed pointers the bytes are written one by one" Base.memset @overlay METHOD_TABLE function Base.memset(p::Ptr, val::Any, n::Integer)::Ptr{Cvoid}
    Base.@_terminates_globally_meta
    local (to, x) = Ptr{UInt8}(p), convert(Cint, val) % UInt8
    for i in 1:Int(n)
        Base.unsafe_store!(to, x, i)
    end
    return Ptr{Cvoid}(p)
end
