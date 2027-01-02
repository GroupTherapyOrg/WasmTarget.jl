# Arrays that live on the GPU, as a GPUArrays.jl array type: broadcasting, sums, sorting and matrix products come from there, each a
# KernelAbstractions kernel. All arrays are parts of one buffer, so a kernel needs one only, and an array is an offset into it.

# --- what the browser does for a program (src/js/webgpu.mjs); `executor()` is the browser of a compiled program, or a test's
abstract type Executor end
const EXECUTOR = Ref{Any}(nothing)
executor() = EXECUTOR[]

"The one buffer's words: which are free, and how many there are. Word 0 is the error flag."
mutable struct Heap; free::Vector{Tuple{Int,Int}}; words::Int; end
const HEAP = Heap([], 0)
const STEP = 16                                              # (arrays begin at multiples of 64 bytes)
steps(n::Int) = max(1, cld(n, STEP)) * STEP
function take_words!(h::Heap, n::Int)::Int
    n = steps(n)
    while true
        for (i, (at, size)) in enumerate(h.free)
            size >= n || continue
            size == n ? deleteat!(h.free, i) : (h.free[i] = (at + n, size - n))
            return at
        end
        old = h.words; new = max(2 * old, old + n + STEP, 1 << 18); resize_heap(executor(), new); h.words = new
        give_words!(h, max(old, STEP), h.words - max(old, STEP))
    end
end
function give_words!(h::Heap, at::Int, n::Int)::Nothing
    n = steps(n); i = searchsortedfirst(h.free, (at, n))
    if i <= length(h.free) && at + n == h.free[i][1]; n += h.free[i][2]; deleteat!(h.free, i); end
    if i > 1 && h.free[i-1][1] + h.free[i-1][2] == at; h.free[i-1] = (h.free[i-1][1], h.free[i-1][2] + n)
    else insert!(h.free, i, (at, n)); end
    return nothing
end

"An array on the GPU. `WebGPUArray(x)` copies `x` there, `Array(a)` copies it back."
mutable struct WebGPUArray{T,N} <: AbstractGPUArray{T,N}
    data::DataRef{Tuple{Int,Int}}                            # its first word and how many, shared by the views of it
    offset::Int                                              # in bytes (a reinterpreted part may begin within an element)
    dims::Dims{N}
    function WebGPUArray{T,N}(::UndefInitializer, dims::Dims{N}) where {T,N}
        element_ok(T); all(>=(0), dims) || throw(ArgumentError("an array of the size $dims"))
        n = cld(prod(dims) * sizeof(T), 4)
        return own!(new{T,N}(DataRef(((at, k),) -> give_words!(HEAP, at, k), (take_words!(HEAP, n), n)), 0, dims))
    end
    WebGPUArray{T,N}(data::DataRef, offset::Int, dims::Dims{N}) where {T,N} =
        (element_ok(T); offset % min(4, Base.datatype_alignment(T)) == 0 || throw(ArgumentError("a part of an array that begins at byte $offset cannot be read as $T")); own!(new{T,N}(data, offset, dims)))
end
own!(a::WebGPUArray) = finalizer(GPUArrays.unsafe_free!, a)
element_ok(T) = can_store(T) || throw(ArgumentError("a WebGPUArray holds Float32, Bool, whole numbers of up to 64 bits, and structs and tuples of them, not $T" *
    (T === Float64 ? ": WebGPU has no 64-bit floats. Use Float32.(x)" : "")))
WebGPUArray{T,N}(::UndefInitializer, dims::NTuple{N,Integer}) where {T,N} = WebGPUArray{T,N}(undef, map(Int, dims))
WebGPUArray{T,N}(::UndefInitializer, dims::Vararg{Integer,N}) where {T,N} = WebGPUArray{T,N}(undef, map(Int, dims))
WebGPUArray{T}(::UndefInitializer, dims::NTuple{N,Integer}) where {T,N} = WebGPUArray{T,N}(undef, map(Int, dims))
WebGPUArray{T}(::UndefInitializer, dims::Vararg{Integer,N}) where {T,N} = WebGPUArray{T,N}(undef, map(Int, dims))
WebGPUArray{T,1}() where {T} = WebGPUArray{T,1}(undef, (0,))
WebGPUArray{T,N}(x::AbstractArray{<:Any,N}) where {T,N} = (a = WebGPUArray{T,N}(undef, size(x)); isempty(a) || write_heap(executor(), a.data[][1], to_words(convert(Array{T}, x), 1, length(x))); a)
WebGPUArray{T}(x::AbstractArray{<:Any,N}) where {T,N} = WebGPUArray{T,N}(x)
WebGPUArray(x::AbstractArray{T,N}) where {T,N} = WebGPUArray{T,N}(x)
WebGPUArray{T,N}(x::WebGPUArray{T,N}) where {T,N} = x
Base.convert(::Type{T}, x::T) where {T<:WebGPUArray} = x
const WebGPUVector{T} = WebGPUArray{T,1}
const WebGPUMatrix{T} = WebGPUArray{T,2}
const AnyWebGPUArray{T,N} = Union{WebGPUArray{T,N},WrappedArray{T,N,WebGPUArray,WebGPUArray{T,N}}}

GPUArrays.storage(a::WebGPUArray) = a.data
GPUArrays.memory_location(a::WebGPUArray) = (UInt(4 * a.data[][1]), a.offset)    # (where its own memory begins, for an array in a wrapper is known by that alone)
# (an array of smaller numbers can begin within a word: views of `Bool` only)
GPUArrays.derive(::Type{T}, a::WebGPUArray, dims::Dims{N}, offset::Int) where {T,N} =
    WebGPUArray{T,N}(copy(a.data), a.offset + offset * sizeof(T), dims)
Base.size(a::WebGPUArray) = a.dims
Base.elsize(::Type{<:WebGPUArray{T}}) where {T} = sizeof(T)
Base.sizeof(a::WebGPUArray{T}) where {T} = sizeof(T) * length(a)
Base.similar(a::WebGPUArray{T,N}) where {T,N} = WebGPUArray{T,N}(undef, size(a))
Base.similar(::WebGPUArray{T}, dims::Dims{N}) where {T,N} = WebGPUArray{T,N}(undef, dims)
Base.similar(::WebGPUArray, ::Type{T}, dims::Dims{N}) where {T,N} = WebGPUArray{T,N}(undef, dims)
Base.copy(a::WebGPUArray) = copyto!(similar(a), a)
Base.unsafe_convert(::Type{Ptr{T}}, ::WebGPUArray{T}) where {T} = error("an array on the GPU has no address in the program's memory")
byte_at(a::WebGPUArray{T}, i) where {T} = 4 * a.data[][1] + a.offset + (Int(i) - 1) * sizeof(T)

# --- to the GPU, back, and there
function to_words(x::Array{T}, i::Int, n::Int) where {T}
    isprimitivetype(T) && sizeof(T) >= 4 && return collect(reinterpret(UInt32, x[i:i+n-1]))
    w = zeros(UInt32, cld(n * sizeof(T), 4)); for k in 0:n-1; put_bytes!(w, k * sizeof(T), x[i+k]); end; return w
end
"`n` values from the byte `o` of the words `w`, into `d` from `i` on."
function from_words!(d::Array{T}, i::Int, w::Vector{UInt32}, o::Int, n::Int) where {T}
    if isprimitivetype(T) && sizeof(T) >= 4; copyto!(d, i, reinterpret(T, w), 1, n)
    else; for k in 0:n-1; d[i+k] = take_bytes(T, w, o + k * sizeof(T)); end; end
    return d
end
# structs and tuples, a number at a time by the layout of their type
@generated function put_bytes!(w::Vector{UInt32}, o::Int, x::T) where {T}
    out = Any[]
    function part(P, k, e)
        if !isprimitivetype(P); foreach(j -> part(fieldtype(P, j), k + Int(fieldoffset(P, j)), :(getfield($e, $j))), 1:fieldcount(P))
        elseif sizeof(P) == 8; push!(out, :(let u = reinterpret(UInt64, $e), a = o + $k; w[a >> 2 + 1] = u % UInt32; w[a >> 2 + 2] = (u >> 32) % UInt32; end))
        elseif sizeof(P) == 4; push!(out, :(w[(o + $k) >> 2 + 1] = reinterpret(UInt32, $e)))
        else push!(out, :(let a = o + $k; w[a >> 2 + 1] |= bits($e) << (8 * (a & 3)); end)) end
    end
    part(T, 0, :x); return Expr(:block, out..., :(return nothing))
end
@generated function take_bytes(::Type{T}, w::Vector{UInt32}, o::Int) where {T}
    part(P, k) = !isprimitivetype(P) ? Expr(:new, P, (part(fieldtype(P, j), k + Int(fieldoffset(P, j))) for j in 1:fieldcount(P))...) :
        sizeof(P) == 8 ? :(reinterpret($P, UInt64(w[(o + $k) >> 2 + 1]) | UInt64(w[(o + $k) >> 2 + 2]) << 32)) :
        sizeof(P) == 4 ? :(reinterpret($P, w[(o + $k) >> 2 + 1])) : :(from_bits($P, w[(o + $k) >> 2 + 1] >> (8 * ((o + $k) & 3))))
    return part(T, 0)
end
function in_bounds(d, i, s, j, n)
    n < 0 && throw(ArgumentError("a copy of $n elements"))
    checkbounds(d, i); checkbounds(d, i + n - 1); checkbounds(s, j); checkbounds(s, j + n - 1)
end
whole_words(a::WebGPUArray{T}, i, n) where {T} = byte_at(a, i) % 4 == 0 && n * sizeof(T) % 4 == 0      # (the others in a last word are another array's)
function Base.copyto!(d::WebGPUArray{T}, i::Integer, s::Array{T}, j::Integer, n::Integer) where {T}
    n == 0 && return d; in_bounds(d, i, s, j, n)
    if whole_words(d, i, n); write_heap(executor(), byte_at(d, i) ÷ 4, to_words(s, Int(j), Int(n)))
    else; t = WebGPUArray(s[j:j+n-1]); copyto!(d, i, t, 1, n); GPUArrays.unsafe_free!(t); end
    return d
end
function Base.copyto!(d::Array{T}, i::Integer, s::WebGPUArray{T}, j::Integer, n::Integer) where {T}
    n == 0 && return d; in_bounds(d, i, s, j, n)
    b = byte_at(s, j); first_ = b ÷ 4; last_ = (b + n * sizeof(T) - 1) ÷ 4
    w = read_heap(executor(), first_, last_ - first_ + 1); check_errors!(executor())
    from_words!(d, Int(i), w, b % 4, Int(n))
    return d
end
@kernel function copy_part!(d, i, @Const(s), j); k = @index(Global); @inbounds d[i+k] = s[j+k]; end
function Base.copyto!(d::WebGPUArray{T}, i::Integer, s::WebGPUArray{T}, j::Integer, n::Integer) where {T}
    n == 0 && return d; in_bounds(d, i, s, j, n)
    if d.data[] === s.data[] && abs(byte_at(d, i) - byte_at(s, j)) < n * sizeof(T)        # the parts overlap
        t = WebGPUArray{T,1}(undef, (Int(n),)); copyto!(t, 1, s, j, n); copyto!(d, i, t, 1, n); GPUArrays.unsafe_free!(t); return d
    end
    copy_part!(WebGPUBackend())(d, Int(i) - 1, s, Int(j) - 1; ndrange = Int(n))
    return d
end
for (D, S) in ((:WebGPUArray, :Array), (:Array, :WebGPUArray), (:WebGPUArray, :WebGPUArray))
    @eval Base.copyto!(d::$D{T}, s::$S{T}) where {T} = copyto!(d, 1, s, 1, length(s))
end
function Base.resize!(a::WebGPUVector{T}, n::Integer) where {T}
    b = WebGPUVector{T}(undef, n); copyto!(b, 1, a, 1, min(length(a), n)); GPUArrays.unsafe_free!(a)
    a.data = copy(b.data); a.offset = 0; a.dims = b.dims; return a
end
"An error raised in a kernel, such as an index out of bounds. It is seen when an array is read."
struct KernelError <: Exception end
Base.showerror(io::IO, ::KernelError) = print(io, "KernelError: a kernel run on the GPU since the last read raised an error, such as an index out of bounds")
check_errors!(x) = (read_heap(x, 0, 1)[1] == 0 && return; write_heap(x, 0, UInt32[0]); throw(KernelError()))

# --- broadcasting
struct WebGPUArrayStyle{N} <: AbstractGPUArrayStyle{N} end
WebGPUArrayStyle{M}(::Val{N}) where {N,M} = WebGPUArrayStyle{N}()
Base.Broadcast.BroadcastStyle(::Type{<:AnyWebGPUArray{T,N}}) where {T,N} = WebGPUArrayStyle{N}()
Base.similar(::Base.Broadcast.Broadcasted{WebGPUArrayStyle{N}}, ::Type{T}, dims) where {T,N} = similar(WebGPUArray{T}, dims)

# --- the backend
"Runs KernelAbstractions kernels with WebGPU."
struct WebGPUBackend <: KI.Backend end
struct ToDevice end
# `Ref(x)` in a broadcast, as a value
struct DeviceRef{T} <: Ref{T}; x::T; end
struct DeviceRefType{T} <: Ref{DataType}; end
Base.getindex(r::DeviceRef) = r.x
Base.getindex(::DeviceRefType{T}) where {T} = T
Adapt.adapt_structure(to::ToDevice, r::Base.RefValue) = DeviceRef(Adapt.adapt(to, r[]))
Adapt.adapt_structure(to::ToDevice, r::Base.RefValue{<:Union{DataType,Type}}) = DeviceRefType{r[]}()
# (the function of a broadcast may be a type, `Float32.(x)`, which is no plain data)
struct Make{T}; end
(::Make{T})(x...) where {T} = T(x...)
Adapt.adapt_structure(to::ToDevice, b::Base.Broadcast.Broadcasted{S,<:Any,Type{T}}) where {S,T} = Base.Broadcast.Broadcasted{S}(Make{T}(), Adapt.adapt(to, b.args), b.axes)
Adapt.adapt_storage(::ToDevice, a::WebGPUArray{T,N}) where {T,N} = DeviceArray{T,N}((in_bytes(T) ? byte_at(a, 1) : byte_at(a, 1) ÷ 4) % UInt32, map(d -> d % UInt32, a.dims))
Adapt.adapt_storage(::WebGPUBackend, x::AbstractArray) = Adapt.adapt(WebGPUArray, x)
Adapt.adapt_storage(::WebGPUBackend, x::WebGPUArray) = x
Adapt.adapt_storage(::Type{WebGPUArray}, x::AbstractArray) = isbits(x) ? x : WebGPUArray(x)
Adapt.adapt_storage(::Type{<:WebGPUArray{T}}, x::AbstractArray) where {T} = isbits(x) ? x : WebGPUArray{T}(x)
Adapt.adapt_storage(::Type{Array}, x::WebGPUArray) = Array(x)
KI.get_backend(::WebGPUArray) = WebGPUBackend()
KI.allocate(::WebGPUBackend, ::Type{T}, dims::Tuple) where {T} = WebGPUArray{T}(undef, dims)
KI.unsafe_free!(a::WebGPUArray) = GPUArrays.unsafe_free!(a)
KI.copyto!(::WebGPUBackend, d, s) = (length(d) == length(s) || throw(ArgumentError("arrays of $(length(d)) and $(length(s)) elements")); copyto!(d, s); d)
KI.functional(::WebGPUBackend) = executor() !== nothing
KI.synchronize(::WebGPUBackend) = nothing                    # (a read waits for everything before it)
KI.supports_float64(::WebGPUBackend) = false
KI.supports_atomics(::WebGPUBackend) = true
KI.max_work_group_size(::WebGPUBackend) = 256
KI.max_work_group_dims(::WebGPUBackend) = (256, 256, 64)     # what every WebGPU has
KI.max_num_groups(::WebGPUBackend) = (n = Int(typemax(Int32)); (n, n, n))      # (`KI.launch` splits them)
KI.max_work_group_size(::KI.Kernel{WebGPUBackend}) = 256
KI.launch_configuration(::KI.Kernel{WebGPUBackend}; nitems = nothing, max_work_group_size::Integer = typemax(Int)) = (; workgroupsize = min(64, Int(max_work_group_size)))
KI.argconvert(::WebGPUBackend, x) = Adapt.adapt(ToDevice(), x)
struct Program{F,G,TT}; f::F; end                            # the kernel, its type on the GPU, and its arguments'
function KI.kernel_function(b::WebGPUBackend, f::F, ::Type{TT} = Tuple{}; name = nothing, sub_group_size = nothing) where {F,TT}
    sub_group_size === nothing || throw(ArgumentError("WebGPU has no sub-groups of a set size"))
    G = typeof(Adapt.adapt(ToDevice(), f))
    return KI.Kernel{WebGPUBackend,Program{F,G,TT}}(b, Program{F,G,TT}(f))
end
function KI.launch(k::KI.Kernel{WebGPUBackend,Program{F,G,TT}}, groups::Dims{3}, items::Dims{3}, args::Tuple) where {F,G,TT}
    any(iszero, groups) && return nothing
    HEAP.words == 0 && give_words!(HEAP, take_words!(HEAP, 1), 1)                     # (a kernel may come before any array)
    given = (Adapt.adapt(ToDevice(), k.kern.f), map(a -> no_type(Adapt.adapt(ToDevice(), a)), args)...)
    words = argument_words(given, groups); n = length(words) - 6
    for z in 0:MOST_GROUPS:groups[3]-1, y in 0:MOST_GROUPS:groups[2]-1, x in 0:MOST_GROUPS:groups[1]-1
        words[n+1] = x % UInt32; words[n+2] = y % UInt32; words[n+3] = z % UInt32
        run_kernel(executor(), G, TT, words, items, min.(groups .- (x, y, z), MOST_GROUPS))
    end
    return nothing
end
# WebGPU starts at most so many groups at once in each dimension. A launch of more takes several dispatches, each told how many groups come before its
# own, as with Vulkan's vkCmdDispatchBase.
const MOST_GROUPS = 65535
# (a type among the arguments is known when the shader is made, and takes no bytes)
no_type(@nospecialize(::Type)) = nothing
no_type(x) = x
"The bytes of a kernel's arguments, as words, by the layout of the tuple, and after them the groups before the dispatch's own and the groups of all."
function argument_words(x::T, groups::Dims{3}) where {T<:Tuple}
    isbitstype(T) || throw(NotForTheGPU("an argument is not plain data, in " * string(T)))
    n = cld(sizeof(T), 4); w = zeros(UInt32, n + 6); put_bytes!(w, 0, x)
    for d in 1:3; w[n+3+d] = groups[d] % UInt32; end
    return w
end

# --- random numbers of any type
# GPUArrays keeps a work-item's count in a `Ref` and hands on a pointer to it, which a shader does not have: this keeps it in the work-item's own memory.
import Random
struct ItemRNG{C} <: Random.AbstractRNG; seed::UInt64; counter::UInt64; items::UInt64; count::C; end
@inline Random.rng_native_52(::ItemRNG) = UInt64
for T in (UInt64, UInt128, Int128)
    @eval @inline function Random.rand(rng::ItemRNG, ::Random.SamplerType{$T})
        sc = @inbounds(rng.count[1]) + rng.items
        @inbounds rng.count[1] = sc
        first(GPUArrays.philox_to_vals($T, GPUArrays.philox4x32_10(sc, rng.counter, rng.seed)...))
    end
end
@inline Random.rand(rng::ItemRNG, ::Random.SamplerType{T}) where {T<:Union{Bool,Base.BitInteger}} = rand(rng, Random.SamplerType{UInt64}()) % T
@kernel function item_rand!(seed::UInt64, counter::UInt64, A::AbstractArray{T}) where {T}
    i = @index(Global, Linear); count = @private UInt64 (1,)
    if i <= length(A)
        @inbounds count[1] = i % UInt64
        @inbounds A[i] = rand(ItemRNG(seed, counter, length(A) % UInt64, count), T)
    end
end
GPUArrays.rand_generic_kernel!(b::WebGPUBackend) = item_rand!(b)
