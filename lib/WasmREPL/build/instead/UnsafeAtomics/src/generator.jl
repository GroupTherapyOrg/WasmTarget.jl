# In a page this takes the place of UnsafeAtomics' generator, which has LLVM build each atomic instruction. A page's Julia has one thread: a load, an
# operation and a store, with nothing between them, are as good as one instruction. (kernels on the GPU do not come here: WasmGPU has its own)
const AnyPtr{T} = Union{Ptr{T},LLVMPtr{T}}
const ATOMIC_SIZES = (1, 2, 4, 8, 16)
is_atomic_type(::Type{T}) where {T} = Base.issingletontype(T) || isprimitivetype(T) && sizeof(T) in ATOMIC_SIZES
check_atomic(::Type{T}) where {T} = is_atomic_type(T) || throw(ArgumentError("unsupported atomic type $T"))
@inline is_native() = true
@inline native_scope(name::Symbol) = name

@inline llvm_fence(::Val, ::Val, ::Val) = nothing
@inline llvm_load(ptr::Ptr{T}, ::Val, ::Val, ::Val, ::Val, ::Val) where {T} = (check_atomic(T); unsafe_load(ptr))
@inline llvm_store!(ptr::Ptr{T}, x::T, ::Val, ::Val, ::Val, ::Val, ::Val) where {T} = (check_atomic(T); unsafe_store!(ptr, x); nothing)
@inline function llvm_cmpxchg!(ptr::Ptr{T}, cmp::T, new::T, ::Val, ::Val, ::Val, ::Val, ::Val, ::Val, ::Val) where {T}
    check_atomic(T); old = unsafe_load(ptr); success = old === cmp; success && unsafe_store!(ptr, new)
    return (; old, success)
end
@inline function llvm_modify!(ptr::Ptr{T}, op, x::T, ::Val, ::Val, ::Val, ::Val, ::Val) where {T}
    check_atomic(T); old = unsafe_load(ptr); new = op(old, x)::T; unsafe_store!(ptr, new)
    return old => new
end
@inline llvm_fetch_modify!(ptr::Ptr, op, x, args::Vararg{Val,5}) = first(llvm_modify!(ptr, op, x, args...))
