# Reduction and matrix-literal specialization overlays: Base's mapreduce_empty_iter(f, op, itr, ItrEltype)
# leaves f and op untyped, so Julia's specialization heuristic widens them to ::Function and trim verification
# rejects Base.MappingRF(f::Function, op::Function) as an unresolved call (julia/base/reduce.jl:370); Base's
# hvcat_fill!(a::Array, xs::Tuple) is not inlined when typed_hvcat passes a vararg-widened tuple
# Tuple{T, Vararg{T}}, causing trim verification to reject the non-concrete call (julia/base/abstractarray.jl:2219).
# Both overlays are consistent: natively each computes Base's exact answer.
# precedent(dart: the wasm target's @patch libraries, sdk/lib/_internal/wasm; gpucompiler: a device's
# overlays of Base in its method table).

@quarantine pin"julia/base/reduce.jl:370 mapreduce_empty_iter" "julia/base/reduce.jl:370 mapreduce_empty_iter leaves f and op untyped, widening them to ::Function under trim verification; specializing f::F and op::OP keeps MappingRF(f, op) concrete" Base.mapreduce_empty_iter @consistent_overlay METHOD_TABLE @inline function Base.mapreduce_empty_iter(f::F, op::OP, itr, ItrEltype)::Any where {F, OP}
    return Base.reduce_empty_iter(Base.MappingRF(f, op), itr, ItrEltype)
end

@quarantine pin"julia/base/abstractarray.jl:2219 hvcat_fill!" "julia/base/abstractarray.jl:2219 hvcat_fill! is not inlined when typed_hvcat passes a vararg-widened Tuple{T, Vararg{T}}, causing trim verification to flag an unresolved call; inlining specializes the fill loop in the caller" Base.hvcat_fill! @consistent_overlay METHOD_TABLE @inline function Base.hvcat_fill!(a::Array, xs::Tuple)::Array
    local nr = size(a, 1)
    local nc = size(a, 2)
    local len = length(xs)
    if nr * nc != len
        throw(ArgumentError("argument count $(len) does not match specified shape $((nr, nc))"))
    end
    local k = 1
    for i in 1:nr
        @inbounds for j in 1:nc
            a[i, j] = xs[k]
            k += 1
        end
    end
    return a
end

@quarantine pin"julia/base/reduce.jl:362 mapreduce_empty" "julia/base/reduce.jl:362 mapreduce_empty leaves op and T untyped, widening op to ::Function under trim verification; specializing op::OP and ::Type{T} keeps reduce_empty(op, T) concrete" Base.mapreduce_empty @consistent_overlay METHOD_TABLE @inline function Base.mapreduce_empty(f::typeof(identity), op::OP, ::Type{T})::Any where {OP, T}
    return Base.reduce_empty(op, T)
end

@quarantine pin"julia/base/reduce.jl:363 mapreduce_empty" "julia/base/reduce.jl:363 mapreduce_empty leaves op and T untyped, widening op to ::Function under trim verification; specializing op::OP and ::Type{T} keeps reduce_empty(op, T) concrete" Base.mapreduce_empty @consistent_overlay METHOD_TABLE @inline function Base.mapreduce_empty(f::typeof(abs), op::OP, ::Type{T})::Any where {OP, T}
    return abs(Base.reduce_empty(op, T))
end

@quarantine pin"julia/base/reduce.jl:364 mapreduce_empty" "julia/base/reduce.jl:364 mapreduce_empty leaves op and T untyped, widening op to ::Function under trim verification; specializing op::OP and ::Type{T} keeps reduce_empty(op, T) concrete" Base.mapreduce_empty @consistent_overlay METHOD_TABLE @inline function Base.mapreduce_empty(f::typeof(abs2), op::OP, ::Type{T})::Any where {OP, T}
    return abs2(Base.reduce_empty(op, T))
end
