module WasmTargetUnsafeArraysExt

using Base.Broadcast: Broadcasted, Extruded, preprocess, throwdm
using Base.Experimental: @consistent_overlay
using Core: memoryrefget, memoryrefnew, memoryrefset!
using UnsafeArrays: UnsafeArray
using WasmTarget: EXT_METHOD_TABLE, wasm_pointer_based, wasm_pointer_direct, wasm_pointer_memory, wasm_pointer_offset, wasm_pointer_same_base

# An UnsafeArray is an address and a size. An address here is an object and an offset into it, so where the object is a Memory of the
# array's own elements they are read as elements, and anywhere else as the bytes they are made of, as Julia's unsafe_load reads them
"Which element a pointer into a memory of its own elements is at, from 0."
@inline first_at(p::Ptr{T}) where {T} = (wasm_pointer_offset(p) >> trailing_zeros(sizeof(T))) % Int
"The `i`-th element's place, with no check but the one a wasm array makes."
@inline element(m::Memory, i::Int) = memoryrefnew(memoryrefnew(m), i, false)
@noinline far_load(p::Ptr{T}, i::Int) where {T} = unsafe_load(p, i)::T
@noinline far_store!(p::Ptr{T}, v::T, i::Int) where {T} = (unsafe_store!(p, v, i); nothing)

# (natively an address is read: here it is, too, but where the memory is one of the array's own elements, the element in it)
@consistent_overlay EXT_METHOD_TABLE @inline function Base.getindex(A::UnsafeArray{T}, i::Integer) where {T}
    @boundscheck checkbounds(A, i)
    local p = A.pointer
    wasm_pointer_direct(p) && return memoryrefget(element(wasm_pointer_memory(p), first_at(p) + Int(i)), :not_atomic, false)
    return far_load(p, Int(i))
end
@consistent_overlay EXT_METHOD_TABLE @inline function Base.setindex!(A::UnsafeArray{T}, x, i::Integer) where {T}
    @boundscheck checkbounds(A, i)
    local v = convert(T, x)::T
    local p = A.pointer
    if wasm_pointer_direct(p)
        memoryrefset!(element(wasm_pointer_memory(p), first_at(p) + Int(i)), v, :not_atomic, false)
    else
        far_store!(p, v, Int(i))
    end
    return p
end
# whether two arrays may share memory: natively the order of their addresses, which two objects do not have here
@consistent_overlay EXT_METHOD_TABLE function Base.mightalias(A::UnsafeArray, B::UnsafeArray)
    local a, b = pointer(A, firstindex(A)), pointer(B, firstindex(B))
    wasm_pointer_based(a) && wasm_pointer_based(b) && !wasm_pointer_same_base(a, b) && return false
    local az, bz = pointer(A, lastindex(A)), pointer(B, lastindex(B))
    return (a <= b <= az) || (a <= bz <= az) || (b <= a <= bz)
end

# An operation on whole arrays asks once what memory they are in, and then runs on Julia's own Array of it (as dart's typed lists do)
@inline whole(A::UnsafeArray) = isempty(A) || wasm_pointer_direct(A.pointer)
@inline whole(::Any) = true
@inline whole(e::Extruded) = whole(e.x)
@inline whole(bc::Broadcasted) = all(map(whole, bc.args))
@inline function array(A::UnsafeArray{T,N}) where {T,N}
    isempty(A) && return Array{T,N}(undef, size(A))
    return @inbounds Base.wrap(Array, memoryrefnew(memoryrefnew(wasm_pointer_memory(A.pointer)), first_at(A.pointer) + 1, false), size(A))
end
@inline arrays(x) = x
@inline arrays(e::Extruded{<:UnsafeArray}) = Extruded(array(e.x), e.keeps, e.defaults)
@inline arrays(bc::Broadcasted) = Broadcasted(bc.style, bc.f, map(arrays, bc.args), bc.axes)
@inline function each!(dest, bc)
    @inbounds @simd for I in eachindex(bc)
        dest[I] = bc[I]
    end
    return nothing
end
@consistent_overlay EXT_METHOD_TABLE @inline function Base.copyto!(dest::UnsafeArray, bc::Broadcasted{Nothing})
    axes(dest) == axes(bc) || throwdm(axes(dest), axes(bc))
    local b = preprocess(dest, bc)
    whole(dest) && whole(b) ? each!(array(dest), arrays(b)) : each!(dest, b)
    return dest
end
@consistent_overlay EXT_METHOD_TABLE function Base.mapreduce_impl(f, op, A::UnsafeArray, ifirst::Integer, ilast::Integer, blksize::Int)
    whole(A) && return Base.mapreduce_impl(f, op, array(A), ifirst, ilast, blksize)
    return invoke(Base.mapreduce_impl, Tuple{Any,Any,Base.AbstractArrayOrBroadcasted,Integer,Integer,Int}, f, op, A, ifirst, ilast, blksize)
end
# a copy to or from an Array: of the elements, which an object's bytes are not where they are objects
@consistent_overlay EXT_METHOD_TABLE function Base.unsafe_copyto!(dest::Array{T}, doffs::Integer, src::UnsafeArray{T}, soffs::Integer, n::Integer) where {T}
    whole(src) ? unsafe_copyto!(dest, doffs, array(src), soffs, n) : unsafe_copyto!(pointer(dest, doffs), pointer(src, soffs), n)
    return dest
end
@consistent_overlay EXT_METHOD_TABLE function Base.unsafe_copyto!(dest::UnsafeArray{T}, doffs::Integer, src::Array{T}, soffs::Integer, n::Integer) where {T}
    whole(dest) ? unsafe_copyto!(array(dest), doffs, src, soffs, n) : unsafe_copyto!(pointer(dest, doffs), pointer(src, soffs), n)
    return dest
end

end # module WasmTargetUnsafeArraysExt
