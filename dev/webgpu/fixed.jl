# AcceleratedKernels' algorithms with their sizes fixed: it picks a block's size while running and has a shader made for it, and a compiled
# program has only the shaders that were made with it. The kernels are its own.
const AK = Base.loaded_modules[only(k for k in keys(Base.loaded_modules) if k.name == "AcceleratedKernels")]
"The size of a block and how many elements each of its threads takes, for a reduction of `T` that holds `S`: what AcceleratedKernels would pick."
@generated reduce_sizes(::Type{T}, ::Type{S}) where {T,S} =
    (Val(AK.default_block_size(AK.ReduceTuning(), S)), Val(AK.default_items_per_thread(T)))
unval(::Val{x}) where {x} = x
"Whether GPUArrays knows that `op` gives the same in any order, answered from the types alone."
@generated commutes(::OP, ::Type{A}) where {OP,A} = (Base.issingletontype(OP) && GPUArrays._commutative(OP.instance, A)) ? Val(true) : Val(false)
any_order(known::Val{true}, given::Bool) = known
any_order(::Val{false}, given::Bool) = given ? Val(true) : Val(false)
function AK.mapreduce_whole(f::F, op::OP, src, b::WebGPUBackend, alg, ::Type{A}; init, seed, empty, partials, commutative) where {F,OP,A}
    if length(src) == 0
        init isa AK.NoInit || return init
        empty === nothing || return empty(A)
        throw(ArgumentError("reducing over an empty collection is not allowed without `init`; pass `init`"))
    end
    B, items = reduce_sizes(A, typeof(seed))
    # (known from the operator's type where it can be, so that a compiled program holds one kernel for a sum and not two)
    return convert(A, whole(f, op, src, b, B, items, init, seed, any_order(commutes(op, A), commutative)))::A
end
function whole(f::F, op::OP, src, b::WebGPUBackend, B::Val, items::Val, init, seed, commutative::Val) where {F,OP}
    last = whole_there(f, op, src, b, B, items, seed, commutative); x = Array(last)[1]; KI.unsafe_free!(last)
    return AK.finish(op, init, nothing, 0, x)
end
"The reduction as an array of one element, which stays on the GPU: for a kernel to go on with, or to read with others at once."
reduced(f::F, op::OP, src, seed) where {F,OP} = whole_there(f, op, src, WebGPUBackend(), reduce_sizes(typeof(seed), typeof(seed))..., seed, Val(true))
function whole_there(f::F, op::OP, src, b::WebGPUBackend, B::Val, items::Val, seed, commutative::Val) where {F,OP}
    from = AK.mapreduce_1d_view(src); n = length(src); blocks = AK.mapreduce_1d_blocks(n, unval(B), unval(items), 256)
    last = WebGPUArray{typeof(seed),1}(undef, (1,))
    if blocks == 1; reduce_pass!(b, B, items, from, last, f, op, seed, 1, commutative)
    else
        parts = WebGPUArray{typeof(seed),1}(undef, (blocks,))
        reduce_pass!(b, B, items, from, parts, f, op, seed, blocks, commutative); reduce_pass!(b, B, Val(16), parts, last, AK.PartialInputs(), op, seed, 1, commutative)
        KI.unsafe_free!(parts)
    end
    return last
end
reduce_pass!(b, ::Val{B}, items::Val, src, dst, f::F, op::OP, seed, blocks::Int, ::Val{true}) where {B,F,OP} =
    (AK.mapreduce_1d_kernel!(b, B)(src, dst, f, op, seed, AK.Unfinished(), blocks, Val(B), items, Val(0); ndrange = (B * blocks,)); nothing)
# (in their order: each block takes a run of neighbours, and the runs are put together as they stood)
reduce_pass!(b, ::Val{B}, items::Val, src, dst, f::F, op::OP, seed, blocks::Int, ::Val{false}) where {B,F,OP} =
    (n = length(src); AK.ordered_kernel!(b, B)(src, dst, f, op, seed, AK.Unfinished(), 0, (), (), (1,), (n,), 1, n, blocks, items, Val(0), Val(0); ndrange = (B * blocks,)); nothing)
