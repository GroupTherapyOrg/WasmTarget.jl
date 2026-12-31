module WasmTargetUnsafeArraysExt

using Base.Broadcast: Broadcasted, Extruded, preprocess, throwdm
using Base.Experimental: @consistent_overlay
using Core: memoryrefget, memoryrefnew, memoryrefset!
using UnsafeArrays: UnsafeArray
using WasmTarget: EXT_METHOD_TABLE, wasm_pointer_based, wasm_pointer_direct, wasm_pointer_memory, wasm_pointer_offset, wasm_pointer_same_base

# An UnsafeArray is an address and a size. An address here is an object and an offset into it, so where the object is a Memory of the
# array's own elements they are read as elements, and anywhere else as the bytes they are made of, as Julia's unsafe_load reads them
"Which element a pointer into a memory of its own elements is at, from 0."
@inline first_at(p::Ptr{T}) where {T} = ispow2(sizeof(T)) ? (wasm_pointer_offset(p) % Int) >> trailing_zeros(sizeof(T)) : div(wasm_pointer_offset(p) % Int, sizeof(T))
"The `i`-th element's place, with no check but the one a wasm array makes."
@inline element(m::Memory, i::Int) = memoryrefnew(memoryrefnew(m), i, false)
@noinline far_load(p::Ptr{T}, i::Int) where {T} = unsafe_load(p, i)::T
@noinline far_store!(p::Ptr{T}, v::T, i::Int) where {T} = (unsafe_store!(p, v, i); nothing)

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
# Whether two arrays may share memory: natively a question of their addresses, which two objects do not have here. In one object the offsets
# are compared, as numbers with a sign, for the last element of an empty array is before its first. An address of no object, which is what an
# empty array may be made of, is before every other; its last element is natively at the end of all memory, and so around every array
@consistent_overlay EXT_METHOD_TABLE function Base.mightalias(A::UnsafeArray, B::UnsafeArray)
    local in_a, in_b = wasm_pointer_based(A.pointer), wasm_pointer_based(B.pointer)
    in_a && in_b && (wasm_pointer_same_base(A.pointer, B.pointer) || return false)
    in_a == in_b || return in_a ? around_all(B) : around_all(A)
    in_a && return overlap(span(A, Int)..., span(B, Int)...)
    return overlap(span(A, UInt)..., span(B, UInt)...)
end
@inline span(A::UnsafeArray{T}, ::Type{I}) where {T,I} = (a = wasm_pointer_offset(A.pointer) % I; (a, a + ((length(A) - 1) * sizeof(T)) % I))
@inline overlap(a, az, b, bz) = (a <= b <= az) || (a <= bz <= az) || (b <= a <= bz)
@inline around_all(A::UnsafeArray{T}) where {T} = isempty(A) && wasm_pointer_offset(A.pointer) < sizeof(T)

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
    if bc.f === identity && bc.args isa Tuple{AbstractArray} && axes(dest) == axes(bc.args[1])
        return copyto!(dest, bc.args[1])
    end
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
