module WasmTargetBumperExt

using Base.Experimental: @overlay
using Bumper: Bumper, SlabBuffer
using UnsafeArrays: UnsafeArray
using WasmTarget: EXT_METHOD_TABLE, wasm_pointer_direct

"Memory of `n` elements for one scratch array."
@inline fresh(::Type{T}, n::Int) where {T} = pointer(Memory{T}(undef, n))

# A buffer counts, runs out of room and is given back by Bumper's own code: only the elements are in memory of their own type
@overlay EXT_METHOD_TABLE @inline function Bumper.alloc!(buf, ::Type{T}, s::Vararg{Integer,N}) where {T,N}
    local n = Int(prod(s))
    local p = Bumper.alloc_ptr!(buf, n * sizeof(T))
    sizeof(T) == 1 && return UnsafeArray(Ptr{T}(p), s)
    wasm_pointer_direct(Ptr{T}(p)) && return UnsafeArray(Ptr{T}(p), s)          # (a buffer over memory of that type)
    return UnsafeArray(fresh(T, n), s)
end
# (what is too large for a slab gets memory for itself alone, which is then the array's)
@overlay EXT_METHOD_TABLE @inline function Bumper.alloc!(buf::SlabBuffer{SlabSize}, ::Type{T}, s::Vararg{Integer,N}) where {SlabSize,T,N}
    local n = Int(prod(s)); local size = n * sizeof(T)
    sizeof(T) == 1 && return UnsafeArray(Ptr{T}(Bumper.alloc_ptr!(buf, size)), s)
    local own = fresh(T, n)
    if size >= SlabSize && buf.current + size > buf.slab_end
        push!(buf.custom_slabs, Ptr{Cvoid}(own))
    else
        Bumper.alloc_ptr!(buf, size)
    end
    return UnsafeArray(own, s)
end

end # module WasmTargetBumperExt
