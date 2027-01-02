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
# what a kernel cannot do, said as its shader is written
@noinline cannot(::Name{why}) where {why} = throw(Base.inferencebarrier(ArgumentError(string(why))))
const NO_FMA = Name{Symbol("it calls fma of 16-bit floats, which WebGPU does not have. muladd may round twice")}()
@generated no_atomic(::Type{T}) where {T} = Expr(:block, Expr(:meta, :inline), :(cannot($(Name{Symbol("it changes a ", T, " with @atomic, and WebGPU can do that to numbers of 32 bits only")}()))))
const PRIMITIVES = (heap_load, heap_store, heap_atomic, heap_cas, group_memory, group_load, group_store, own_memory, own_load, own_store,
                    group_barrier, place, math1, math2)
# those that only read: one whose answer nobody uses is left out
const READS = (heap_load, group_load, own_load, place, math1, math2, group_memory, own_memory)

# --- values in words of 32 bits
"Whether a number of 1 or 2 bytes is a part of `T`: then an array of them is counted in bytes."
has_small(@nospecialize(T)) = isprimitivetype(T) ? sizeof(T) < 4 : any(has_small, fieldtypes(T))
# (a number of fewer than 32 bits has a word of its own there: `words`, and where the `k`th part of a type begins)
# Where no part is that small, a type is laid out as Julia lays it out, with its gaps.
words_of(@nospecialize(T)) = isprimitivetype(T) ? (sizeof(T) + 3) >> 2 : has_small(T) ? sum(words_of, fieldtypes(T); init = 0) : sizeof(T) >> 2
@generated words(::Type{T}) where {T} = words_of(T)
before(@nospecialize(T), k::Int) = !has_small(T) ? Int(fieldoffset(T, k)) >> 2 : sum(words_of(fieldtype(T, j)) for j in 1:k-1; init = 0)
"Whether a value of type `T` is made of numbers a GPU has: of at most 8 bytes, without Float64 and Float16."
function storable(@nospecialize(T))::Bool
    T isa DataType && isbitstype(T) || return false
    return isprimitivetype(T) ? sizeof(T) <= 8 && T !== Float64 && T !== Float16 : all(storable, fieldtypes(T))
end
@generated can_store(::Type{T}) where {T} = storable(T)       # (known when compiled)
@generated in_bytes(::Type{T}) where {T} = has_small(T)
@generated function read_value(load::L, ::Type{T}, at::UInt32) where {L,T}
    part(P, o) = !isprimitivetype(P) ? Expr(:new, P, (part(fieldtype(P, k), o + before(P, k)) for k in 1:fieldcount(P))...) :
        sizeof(P) < 4 ? :(from_bits($P, load(at + $(UInt32(o))))) : sizeof(P) == 4 ? :(reinterpret($P, load(at + $(UInt32(o))))) :
        :(reinterpret($P, UInt64(load(at + $(UInt32(o)))) | (UInt64(load(at + $(UInt32(o + 1)))) << 32)))
    storable(T) || return :(throw(ArgumentError("a GPU array cannot hold this type")))
    return Expr(:block, Expr(:meta, :inline), part(T, 0))
end
@generated function write_value(store::S, x::T, at::UInt32) where {S,T}
    out = Any[Expr(:meta, :inline)]
    function part(P, o, e)
        if !isprimitivetype(P); foreach(k -> part(fieldtype(P, k), o + before(P, k), :(getfield($e, $k))), 1:fieldcount(P))
        elseif sizeof(P) < 4; push!(out, :(store(at + $(UInt32(o)), bits($e))))
        elseif sizeof(P) == 4; push!(out, :(store(at + $(UInt32(o)), reinterpret(UInt32, $e))))
        else push!(out, :(let u = reinterpret(UInt64, $e); store(at + $(UInt32(o)), u % UInt32); store(at + $(UInt32(o + 1)), (u >> 32) % UInt32); end)) end
    end
    storable(T) || return :(throw(ArgumentError("a GPU array cannot hold this type")))
    part(T, 0, :x); push!(out, :(return nothing))
    return Expr(:block, out...)
end
# the same where parts have 1 or 2 bytes, `at` a byte of the heap: the others in a word may be another work-item's
@inline bits(x::T) where {T} = T === Bool ? ifelse(x, 0x00000001, 0x00000000) : sizeof(T) == 1 ? UInt32(reinterpret(UInt8, x)) : UInt32(reinterpret(UInt16, x))
@inline from_bits(::Type{T}, u::UInt32) where {T} = T === Bool ? (u & 0x00000001 != 0x00000000) : sizeof(T) == 1 ? reinterpret(T, u % UInt8) : reinterpret(T, u % UInt16)
@inline heap_part(::Type{T}, b::UInt32) where {T} = from_bits(T, heap_load(b >> 2) >> ((b & 0x00000003) << 3))
@inline function heap_part!(x::T, b::UInt32) where {T}
    s = (b & 0x00000003) << 3
    heap_atomic(Name{:atomicAnd}(), b >> 2, ~((sizeof(T) == 1 ? 0x000000ff : 0x0000ffff) << s)); heap_atomic(Name{:atomicOr}(), b >> 2, bits(x) << s)
    return nothing
end
@generated function read_bytes(::Type{T}, at::UInt32) where {T}
    part(P, o) = !isprimitivetype(P) ? Expr(:new, P, (part(fieldtype(P, k), o + Int(fieldoffset(P, k))) for k in 1:fieldcount(P))...) :
        sizeof(P) < 4 ? :(heap_part($P, at + $(UInt32(o)))) : :(read_value(heap_load, $P, (at + $(UInt32(o))) >> 2))
    return Expr(:block, Expr(:meta, :inline), part(T, 0))
end
@generated function write_bytes(x::T, at::UInt32) where {T}
    out = Any[Expr(:meta, :inline)]
    part(P, o, e) = !isprimitivetype(P) ? foreach(k -> part(fieldtype(P, k), o + Int(fieldoffset(P, k)), :(getfield($e, $k))), 1:fieldcount(P)) :
        push!(out, sizeof(P) < 4 ? :(heap_part!($e, at + $(UInt32(o)))) : :(write_value(heap_store, $e, (at + $(UInt32(o))) >> 2)))
    part(T, 0, :x); push!(out, :(return nothing)); return Expr(:block, out...)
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
const Small = Union{Bool,Int8,UInt8,Int16,UInt16}
# (`first` is a byte where a part of an element has less than a word)
@inline byte_of(a::DeviceArray{T}, i::Int) where {T} = a.first + ((i - 1) % UInt32) * (sizeof(T) % UInt32)
@inline Base.getindex(a::DeviceArray{T}, i::Int) where {T} = (@boundscheck checkbounds(a, i); in_bytes(T) ? read_bytes(T, byte_of(a, i)) : read_value(heap_load, T, at(a, i)))
@inline Base.setindex!(a::DeviceArray{T}, v, i::Int) where {T} = (@boundscheck checkbounds(a, i); x = convert(T, v)::T; in_bytes(T) ? write_bytes(x, byte_of(a, i)) : write_value(heap_store, x, at(a, i)); a)
@inline at(a::OnDevice{T}, i::Int) where {T} = a.first + ((i - 1) % UInt32) * (words(T) % UInt32)
# in a group's or a work-item's memory each number has words of its own
for (A, load, store) in ((:GroupArray, :group_load, :group_store), (:OwnArray, :own_load, :own_store))
    @eval @inline Base.getindex(a::$A{T}, i::Int) where {T} = (@boundscheck checkbounds(a, i); read_value($load, T, at(a, i)))
    @eval @inline Base.setindex!(a::$A{T}, v, i::Int) where {T} = (@boundscheck checkbounds(a, i); write_value($store, convert(T, v)::T, at(a, i)); a)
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

# its last element without the case of a length past typemax(Int)
@gpu @inline function Base.steprange_last(start::T, step::T, stop::T) where {T<:Union{Int64,Int32}}
    step == 0 && throw(ArgumentError("step cannot be zero"))
    stop == start && return stop
    (step > 0) != (stop > start) && return step > 0 ? start - oneunit(T) : start + oneunit(T)
    return stop > start ? stop - (unsigned(stop - start) % unsigned(step)) % T : stop + (unsigned(start - stop) % unsigned(-step)) % T
end
# and a division by a number known before, by way of its inverse and Int128
@gpu @inline Base.div(a::Int64, b::Base.MultiplicativeInverses.SignedMultiplicativeInverse{Int64}) = div(a, b.divisor)
@gpu @inline Base.div(a::UInt64, b::Base.MultiplicativeInverses.UnsignedMultiplicativeInverse{UInt64}) = div(a, b.divisor)

for f in (:sin, :cos, :tan, :asin, :acos, :atan, :sinh, :cosh, :tanh, :asinh, :acosh, :atanh, :exp, :exp2, :log, :log2)
    @eval @gpu @inline Base.$f(x::Float32) = math1(Name{$(QuoteNode(f))}(), x)
end
@gpu @inline Base.sqrt(x::Float32) = Base.Math.sqrt_llvm(x)
@gpu @inline Base.atan(y::Float32, x::Float32) = math2(Name{:atan2}(), y, x)
@gpu @inline Base.sincos(x::Float32) = (math1(Name{:sin}(), x), math1(Name{:cos}(), x))
# WGSL leaves open what `pow` is for a number below zero, and for zero. (Julia raises an error for a broken power of one below zero. It is NaN here, as
# with CUDA.jl, and so are sqrt and log of it.)
@gpu @inline function Base.:^(x::Float32, y::Float32)
    a = abs(x); r = a == 0f0 ? ifelse(y > 0f0, 0f0, Inf32) : math2(Name{:pow}(), a, y)
    if reinterpret(UInt32, x) >> 31 != 0x00000000            # (-0.0 too)
        half = 0.5f0 * y; whole = floor(y) == y
        r = floor(half) != half && whole ? -r : ifelse(whole | (a == 0f0), r, NaN32)
    end
    return ifelse((y == 0f0) | (x == 1f0), 1f0, r)
end
# (a whole power: Base's goes by way of Float64)
@gpu @inline function Base.:^(x::Float32, n::Integer)
    b = n < 0 ? 1f0 / x : x; r = 1f0; k = (n < 0 ? zero(n) - n : n) % UInt32
    # (past 2^31 any number but 1 and -1 is long 0 or Inf: only whether the power is even still counts)
    sizeof(n) > 4 && (n >= 0x80000000 || n <= -0x80000000 % Int64) && (k = 0x80000000 | (k & 0x00000001))
    while k != 0x00000000; (k & 0x00000001) != 0x00000000 && (r *= b); b *= b; k >>= 0x00000001; end
    return r
end
@generated function times(x::Float32, ::Val{p}) where {p}
    parts = Any[:x]; out = Any[]; k = p                      # by squares, the product written out
    while k > 0; isodd(k) && push!(out, last(parts)); k >>= 1; k > 0 && (s = Symbol(:s, k); push!(parts, s)); end
    names = filter(q -> q !== :x, parts); before_ = [:x; names]
    return Expr(:block, Expr(:meta, :inline), (:($q = $(before_[j]) * $(before_[j])) for (j, q) in enumerate(names))..., length(out) == 1 ? out[1] : Expr(:call, :*, out...))
end
@gpu @inline Base.literal_pow(::typeof(^), x::Float32, ::Val{p}) where {p} = p isa Int && 0 < p <= 64 ? times(x, Val(p)) : x^p
@gpu @inline Base.log10(x::Float32) = math1(Name{:log2}(), x) * 0.3010299956639812f0
@gpu @inline Base.expm1(x::Float32) = abs(x) < 1f-2 ? x * (1f0 + x * (0.5f0 + x * 0.16666667f0)) : math1(Name{:exp}(), x) - 1f0
@gpu @inline Base.log1p(x::Float32) = abs(x) < 1f-2 ? x * (1f0 - x * (0.5f0 - x * 0.33333334f0)) : math1(Name{:log}(), 1f0 + x)
@gpu @inline Base.cbrt(x::Float32) = copysign(x == 0f0 ? 0f0 : math2(Name{:pow}(), abs(x), 0.33333334f0), x)
# (by a part of a turn between -1/2 and 1/2 quarters, where the zeros are exact)
@gpu @inline function Base.sinpi(x::Float32)
    r = x - 2f0 * round(0.5f0 * x); a = abs(r)
    return copysign(math1(Name{:sin}(), 3.1415927f0 * ifelse(a > 0.5f0, 1f0 - a, a)), ifelse(r == 0f0, x, r))
end
@gpu @inline Base.cospi(x::Float32) = math1(Name{:sin}(), 3.1415927f0 * (0.5f0 - abs(x - 2f0 * round(0.5f0 * x))))
@gpu @inline function Base.hypot(x::Float32, y::Float32)
    a = max(abs(x), abs(y)); b = min(abs(x), abs(y)); r = b / a
    return isinf(x) | isinf(y) ? Inf32 : a == 0f0 ? 0f0 : a * Base.Math.sqrt_llvm(1f0 + r * r)
end
# fma of Float32 with integers alone. WGSL's own may round twice, so a kernel works it out: the product of two 24-bit numbers is exact in 48 bits,
# the sum keeps whether anything fell off its end, and is rounded once, to even. (The steps are Berkeley SoftFloat's f32_mulAdd.)

"The number as `m * 2^e` with `m` of 24 bits. (Zero has no such `m`: it gets 0, and an exponent below all others.)"
@inline function apart32(x::Float32)
    local u = reinterpret(UInt32, x) & 0x7fffffff
    local e = Int32(u >> 23)
    local m = u & 0x007fffff
    e == Int32(0) || return (m | 0x00800000, e - Int32(150))
    m == 0x00000000 && return (m, Int32(-400))
    local s = (leading_zeros(m) % Int32) - Int32(8)
    return (m << (s % UInt32), Int32(-149) - s)
end

"`v >> n`, with the last bit set if any bit that fell off was."
@inline function shifted(v::UInt64, n::Int32)
    n <= Int32(0) && return v
    n > Int32(63) && return UInt64(v != UInt64(0))
    local k = n % UInt32
    return (v >> k) | UInt64(v << (UInt32(64) - k) != UInt64(0))
end

@gpu function Base.fma(a::Float32, b::Float32, c::Float32)
    local ua = reinterpret(UInt32, a); local ub = reinterpret(UInt32, b); local uc = reinterpret(UInt32, c)
    local big = 0x7f800000
    # (an infinity or a NaN is in the answer of plain arithmetic too, and so is the sign of a zero product; but a finite product may not pass for one)
    (uc & big) == big && (ua & big) != big && (ub & big) != big && return c
    if (ua & big) == big || (ub & big) == big || (ua << 1) == 0x00000000 || (ub << 1) == 0x00000000
        return a * b + c
    end
    local (ma, ea) = apart32(a); local (mb, eb) = apart32(b); local (mc, ec) = apart32(c)
    local p = (UInt64(ma) * UInt64(mb)) << 14                 # 2^60 <= p < 2^62
    local q = UInt64(mc) << 38                                # 2^61 <= q < 2^62, or 0
    local ep = ea + eb - Int32(14); local eq = ec - Int32(38)
    local e = max(ep, eq)
    p = shifted(p, e - ep); q = shifted(q, e - eq)
    local sp = (ua ⊻ ub) & 0x80000000; local sc = uc & 0x80000000
    local v = p + q; local sign = sp
    if sp != sc
        p == q && return 0.0f0
        if p > q; v = p - q; else; v = q - p; sign = sc; end
    end
    # 24 bits are kept, or fewer where the answer is below the least normal number
    local s = Int32(40) - (leading_zeros(v) % Int32)
    s = max(s, Int32(-149) - e)
    local r = if s <= Int32(0)
        v << ((-s) % UInt32)
    elseif s > Int32(63)
        UInt64(0)
    else
        local k = s % UInt32
        local kept = v >> k; local rest = v << (UInt32(64) - k); local half = UInt64(1) << 63
        kept + UInt64(rest > half || (rest == half && (kept & UInt64(1)) != UInt64(0)))
    end
    local top = e + s + Int32(149)                            # (r's own highest bit adds 1 to the exponent, and a carry one more)
    top >= Int32(254) && return reinterpret(Float32, sign | big)
    return reinterpret(Float32, sign | ((top % UInt32) << 23) + (r % UInt32))
end
@gpu @inline Base.isfinite(x::Float32) = reinterpret(UInt32, x) & 0x7f800000 != 0x7f800000
@gpu @inline Base.isnan(x::Float32) = reinterpret(UInt32, x) & 0x7fffffff > 0x7f800000
@gpu @inline Base.isinf(x::Float32) = reinterpret(UInt32, x) & 0x7fffffff == 0x7f800000
# a whole number of 32 bits beside a Float32, exactly: Base asks Float64, this is what it does for 64 bits
for T in (Int32, UInt32)
    top = Float32(typemax(T)); none = :(unsafe_trunc($T, f))
    @eval begin
        @gpu @inline Base.:(==)(x::Float32, y::$T) = (f = Float32(y); (x == f) & (f != $top) & (y == $none))
        @gpu @inline Base.:(==)(y::$T, x::Float32) = x == y
        @gpu @inline Base.:<(x::$T, y::Float32) = (f = Float32(x); (f < y) | ((f == y) & ((f == $top) | (x < $none))))
        @gpu @inline Base.:<=(x::$T, y::Float32) = (f = Float32(x); (f < y) | ((f == y) & ((f == $top) | (x <= $none))))
        @gpu @inline Base.:<(x::Float32, y::$T) = (f = Float32(y); (x < f) | ((x == f) & (f < $top) & ($none < y)))
        @gpu @inline Base.:<=(x::Float32, y::$T) = (f = Float32(y); (x < f) | ((x == f) & (f < $top) & ($none <= y)))
    end
end
# (of 0.0 and -0.0 the one with the sign that Julia gives)
@gpu @inline Base.max(x::Float32, y::Float32) = ifelse(x == y, reinterpret(Float32, reinterpret(UInt32, x) & reinterpret(UInt32, y)), ifelse(isnan(x) | (x > y), x, y))
@gpu @inline Base.min(x::Float32, y::Float32) = ifelse(x == y, reinterpret(Float32, reinterpret(UInt32, x) | reinterpret(UInt32, y)), ifelse(isnan(x) | (x < y), x, y))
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
    sizeof(T) == 4 || no_atomic(T)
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

# Base's own `@atomic a[i] += x`
@gpu @inline Base.modifyindex_atomic!(a::DeviceArray, order::Symbol, op::F, x, I::Integer...) where {F} = Atomix.modify!(Ref_(a, I), op, x, Atomix.Internal.seq_cst)
@gpu @inline Base.getindex_atomic(a::DeviceArray, order::Symbol, I::Integer...) = Atomix.get(Ref_(a, I), Atomix.Internal.seq_cst)
@gpu @inline Base.setindex_atomic!(a::DeviceArray, order::Symbol, x, I::Integer...) = Atomix.set!(Ref_(a, I), x, Atomix.Internal.seq_cst)
