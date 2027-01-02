# What a kernel can use on the GPU: arrays, memory of a group and of a work-item, atomics, and Base's Float32 math.
# The design of the arrays (one buffer, an array an offset into it) and the table of math functions follow WebGPU.jl (MIT).

# --- the operations the WGSL writer knows, each a call Julia's compiler keeps as it is
struct Name{S} end
unknown(::Type{T}) where {T} = Base.inferencebarrier(nothing)::T
@noinline heap_load(word::UInt32)::UInt32 = unknown(UInt32)
@noinline heap_store(word::UInt32, v::UInt32)::Nothing = (Base.donotdelete(word, v); nothing)
@noinline heap_atomic(op::Name, word::UInt32, v::UInt32)::UInt32 = unknown(UInt32)       # the word before
@noinline heap_cas(word::UInt32, old::UInt32, v::UInt32)::UInt32 = unknown(UInt32)
@noinline group_memory(words::Val)::UInt32 = unknown(UInt32)                              # where this call's words begin
@noinline group_load(word::UInt32)::UInt32 = unknown(UInt32)
@noinline group_store(word::UInt32, v::UInt32)::Nothing = (Base.donotdelete(word, v); nothing)
@noinline own_memory(words::Val)::UInt32 = unknown(UInt32)
@noinline own_load(word::UInt32)::UInt32 = unknown(UInt32)
@noinline own_store(word::UInt32, v::UInt32)::Nothing = (Base.donotdelete(word, v); nothing)
@noinline group_barrier()::Nothing = (Base.donotdelete(0x01); nothing)
@noinline place(what::Name)::UInt32 = unknown(UInt32)
@noinline math1(f::Name, x::Float32)::Float32 = unknown(Float32)
@noinline math2(f::Name, x::Float32, y::Float32)::Float32 = unknown(Float32)
const PRIMITIVES = (heap_load, heap_store, heap_atomic, heap_cas, group_memory, group_load, group_store, own_memory, own_load, own_store,
                    group_barrier, place, math1, math2)
# those that only read: one whose answer nobody uses is left out
const READS = (heap_load, group_load, own_load, place, math1, math2, group_memory, own_memory)

# --- values in words of 32 bits
words(::Type{T}) where {T} = (sizeof(T) + 3) >> 2
"Whether a value of type `T` is made of numbers a GPU has: of 4 or 8 bytes, without Float64."
function storable(@nospecialize(T))::Bool
    T isa DataType && isbitstype(T) || return false
    return isprimitivetype(T) ? (sizeof(T) in (4, 8) && T !== Float64) : all(storable, fieldtypes(T))
end
@generated function read_value(load::L, ::Type{T}, at::UInt32) where {L,T}
    part(P, o) = isprimitivetype(P) ? (sizeof(P) == 4 ? :(reinterpret($P, load(at + $(UInt32(o >> 2))))) :
            :(reinterpret($P, UInt64(load(at + $(UInt32(o >> 2)))) | (UInt64(load(at + $(UInt32((o >> 2) + 1)))) << 32)))) :
        Expr(:new, P, (part(fieldtype(P, k), o + Int(fieldoffset(P, k))) for k in 1:fieldcount(P))...)
    storable(T) || return :(throw(ArgumentError("a GPU array cannot hold this type")))
    return Expr(:block, Expr(:meta, :inline), part(T, 0))
end
@generated function write_value(store::S, x::T, at::UInt32) where {S,T}
    out = Any[Expr(:meta, :inline)]
    function part(P, o, e)
        if !isprimitivetype(P); foreach(k -> part(fieldtype(P, k), o + Int(fieldoffset(P, k)), :(getfield($e, $k))), 1:fieldcount(P))
        elseif sizeof(P) == 4; push!(out, :(store(at + $(UInt32(o >> 2)), reinterpret(UInt32, $e))))
        else push!(out, :(let u = reinterpret(UInt64, $e); store(at + $(UInt32(o >> 2)), u % UInt32); store(at + $(UInt32((o >> 2) + 1)), (u >> 32) % UInt32); end)) end
    end
    storable(T) || return :(throw(ArgumentError("a GPU array cannot hold this type")))
    part(T, 0, :x); push!(out, :(return nothing))
    return Expr(:block, out...)
end

# --- arrays
abstract type OnDevice{T,N} <: DenseArray{T,N} end
"An array of the GPU's memory, as a kernel sees it: its first word and its sizes."
struct DeviceArray{T,N} <: OnDevice{T,N}; first::UInt32; dims::NTuple{N,UInt32}; end
struct GroupArray{T,N,D} <: OnDevice{T,N}; first::UInt32; end
struct OwnArray{T,N,D} <: OnDevice{T,N}; first::UInt32; end
@inline Base.size(a::DeviceArray) = map(d -> d % Int, a.dims)
@inline Base.size(::GroupArray{T,N,D}) where {T,N,D} = D
@inline Base.size(::OwnArray{T,N,D}) where {T,N,D} = D
Base.IndexStyle(::Type{<:OnDevice}) = IndexLinear()
# an array of numbers of 1 or 2 bytes has some to a word, and its `first` is a byte: the others in a word may be another work-item's
const Small = Union{Bool,Int8,UInt8,Int16,UInt16}
bits_of(::Type{T}) where {T} = sizeof(T) == 1 ? UInt8 : UInt16
@inline at(a::DeviceArray{T}, i::Int) where {T<:Small} = a.first + ((i - 1) % UInt32) * (sizeof(T) % UInt32)
@inline Base.getindex(a::DeviceArray{T}, i::Int) where {T<:Small} = (@boundscheck checkbounds(a, i); b = at(a, i); u = heap_load(b >> 2) >> ((b & 0x00000003) << 3); T === Bool ? (u & 0x00000001 != 0x00000000) : u % T)
@inline function Base.setindex!(a::DeviceArray{T}, v, i::Int) where {T<:Small}
    @boundscheck checkbounds(a, i)
    b = at(a, i); s = (b & 0x00000003) << 3; x = convert(T, v)::T
    u = T === Bool ? ifelse(x, 0x00000001, 0x00000000) : UInt32(x % bits_of(T))
    heap_atomic(Name{:atomicAnd}(), b >> 2, ~(UInt32(typemax(bits_of(T))) << s)); heap_atomic(Name{:atomicOr}(), b >> 2, u << s)
    return a
end
@inline at(a::OnDevice{T}, i::Int) where {T} = a.first + ((i - 1) % UInt32) * (words(T) % UInt32)
for (A, load, store) in ((:DeviceArray, :heap_load, :heap_store), (:GroupArray, :group_load, :group_store), (:OwnArray, :own_load, :own_store))
    @eval @inline Base.getindex(a::$A{T}, i::Int) where {T} = (@boundscheck checkbounds(a, i); read_value($load, T, at(a, i)))
    @eval @inline Base.setindex!(a::$A{T}, v, i::Int) where {T} = (@boundscheck checkbounds(a, i); write_value($store, convert(T, v)::T, at(a, i)); a)
end

# (in a group's or a work-item's memory each has a word)
for (A, load, store) in ((:GroupArray, :group_load, :group_store), (:OwnArray, :own_load, :own_store))
    @eval @inline Base.getindex(a::$A{T}, i::Int) where {T<:Small} = (@boundscheck checkbounds(a, i); u = $load(at(a, i)); T === Bool ? u != 0x00000000 : u % T)
    @eval @inline Base.setindex!(a::$A{T}, v, i::Int) where {T<:Small} = (@boundscheck checkbounds(a, i); x = convert(T, v)::T; $store(at(a, i), T === Bool ? ifelse(x, 0x00000001, 0x00000000) : UInt32(x % bits_of(T))); a)
end

# --- what KernelAbstractions and Base say there
Base.Experimental.@MethodTable GPU
macro gpu(ex); esc(:(Base.Experimental.@overlay GPU $ex)); end
for (f, s, o) in ((:get_group_id, :group, 1), (:get_local_id, :local, 1), (:get_num_groups, :groups, 0), (:get_local_size, :size, 0))
    @eval @gpu @inline KI.$f(::Type{T}) where {T} = (; $((:($x = (place(Name{$(QuoteNode(Symbol(s, :_, x)))}()) % T) + $o % T) for x in (:x, :y, :z))...))
end
@gpu @inline KI.localmemory(::Type{T}, ::Val{D}) where {T,D} = (d = D isa Tuple ? D : (D,); GroupArray{T,length(d),d}(group_memory(Val(words(T) * prod(d)))))
@gpu @inline KA.Scratchpad(ctx, ::Type{T}, ::Val{D}) where {T,D} = (d = D isa Tuple ? D : (D,); OwnArray{T,length(d),d}(own_memory(Val(words(T) * prod(d)))))
@gpu @inline KI.barrier() = group_barrier()
@gpu @inline KI.barrier(::KI.MemFenceFlags) = group_barrier()
@gpu @inline KA.NDIteration.assume(::Bool) = nothing
for (n, o) in ((:add_nowrap, :+), (:sub_nowrap, :-), (:mul_nowrap, :*)), T in (Int32, Int64); @eval @gpu @inline KA.$n(a::$T, b::$T) = $o(a, b); end

# Base's goes by way of Int128, to be right where the last element is near typemax(Int)
@gpu @inline function Base.getindex(r::StepRange{T,S}, i::Integer) where {T<:Union{Int64,UInt64},S}
    @boundscheck 1 <= i <= length(r) || Base.throw_boundserror(r, i)
    return ((first(r) % Int + (i % Int - 1) * (step(r) % Int)) % T)
end

for f in (:sin, :cos, :tan, :asin, :acos, :atan, :sinh, :cosh, :tanh, :asinh, :acosh, :atanh, :exp, :exp2, :log, :log2)
    @eval @gpu @inline Base.$f(x::Float32) = math1(Name{$(QuoteNode(f))}(), x)
end
@gpu @inline Base.sqrt(x::Float32) = Base.Math.sqrt_llvm(x)
@gpu @inline Base.atan(y::Float32, x::Float32) = math2(Name{:atan2}(), y, x)
@gpu @inline Base.sincos(x::Float32) = (math1(Name{:sin}(), x), math1(Name{:cos}(), x))
@gpu @inline Base.:^(x::Float32, y::Float32) = math2(Name{:pow}(), x, y)
@gpu @inline Base.log10(x::Float32) = math1(Name{:log2}(), x) * 0.3010299956639812f0
@gpu @inline Base.expm1(x::Float32) = abs(x) < 1f-2 ? x * (1f0 + x * (0.5f0 + x * 0.16666667f0)) : math1(Name{:exp}(), x) - 1f0
@gpu @inline Base.log1p(x::Float32) = abs(x) < 1f-2 ? x * (1f0 - x * (0.5f0 - x * 0.33333334f0)) : math1(Name{:log}(), 1f0 + x)
@gpu @inline Base.cbrt(x::Float32) = copysign(x == 0f0 ? 0f0 : math2(Name{:pow}(), abs(x), 0.33333334f0), x)
@gpu @inline Base.sinpi(x::Float32) = math1(Name{:sin}(), 3.1415927f0 * (x - 2f0 * floor(0.5f0 * x)))
@gpu @inline Base.cospi(x::Float32) = math1(Name{:cos}(), 3.1415927f0 * (x - 2f0 * floor(0.5f0 * x)))
@gpu @inline Base.hypot(x::Float32, y::Float32) = (a = max(abs(x), abs(y)); b = min(abs(x), abs(y)); a == 0f0 ? 0f0 : (r = b / a; a * Base.Math.sqrt_llvm(1f0 + r * r)))
@gpu @inline Base.isfinite(x::Float32) = reinterpret(UInt32, x) & 0x7f800000 != 0x7f800000
@gpu @inline Base.isnan(x::Float32) = reinterpret(UInt32, x) & 0x7fffffff > 0x7f800000
@gpu @inline Base.isinf(x::Float32) = reinterpret(UInt32, x) & 0x7fffffff == 0x7f800000
@gpu @inline Base.max(x::Float32, y::Float32) = ifelse(isnan(x) | (x > y), x, y)
@gpu @inline Base.min(x::Float32, y::Float32) = ifelse(isnan(x) | (x < y), x, y)
for f in (:sin, :cos, :tan, :exp, :exp2, :log, :log2, :tanh, :sinh, :cosh, :atan, :asin, :acos, :sqrt)
    isdefined(Base.FastMath, Symbol(f, :_fast)) && @eval @gpu @inline Base.FastMath.$(Symbol(f, :_fast))(x::Float32) = $f(x)
end
@gpu @inline Base.FastMath.pow_fast(x::Float32, n::Integer) = x^n
@gpu @inline Base.FastMath.pow_fast(x::Float32, y::Float32) = x^y

# --- atomics, as Atomix.jl asks for them (`@atomic a[i] += x`)
const Whole = Union{Int32,UInt32}
for (f, n) in ((:+, :atomicAdd), (:-, :atomicSub), (:&, :atomicAnd), (:|, :atomicOr), (:xor, :atomicXor), (:max, :atomicMax), (:min, :atomicMin))
    @eval @inline atomic_word(::typeof($f), ::Type{T}, at::UInt32, x::T) where {T<:$(f in (:max, :min) ? :UInt32 : :Whole)} =
        reinterpret(T, heap_atomic(Name{$(QuoteNode(n))}(), at, reinterpret(UInt32, x)))
end
# what WGSL has no atomic for, a Float32 sum among them: read, compute, and put it back if nobody was faster
@inline function atomic_word(op::F, ::Type{T}, at::UInt32, x) where {F,T}
    old = heap_load(at)
    while true
        new = reinterpret(UInt32, convert(T, op(reinterpret(T, old), x))::T)
        seen = heap_cas(at, old, new)
        seen === old && return reinterpret(T, old)
        old = seen
    end
end
const Ref_ = Atomix.Internal.IndexableRef
@inline word_of(r) = (a = r.data; i = LinearIndices(a)[r.indices...]; (@boundscheck checkbounds(a, i)); at(a, i % Int))
@gpu @inline function Atomix.modify!(r::Ref_{<:DeviceArray{T}}, op::F, x, ::Atomix.Internal.Ordering) where {F,T}
    y = convert(T, x)::T; old = atomic_word(op, T, word_of(r), y)
    return old => convert(T, op(old, y))::T
end
@gpu @inline Atomix.get(r::Ref_{<:DeviceArray{T}}, ::Atomix.Internal.Ordering) where {T} = reinterpret(T, heap_load(word_of(r)))
@gpu @inline Atomix.set!(r::Ref_{<:DeviceArray{T}}, v, ::Atomix.Internal.Ordering) where {T} = (heap_store(word_of(r), reinterpret(UInt32, convert(T, v)::T)); nothing)
