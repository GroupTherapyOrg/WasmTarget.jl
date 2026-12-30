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

@static if VERSION < v"1.14-"    # 1.14 fills by hvncat_fill!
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

# the two of a maximum, which Base answers with zero (the replacements above would stand before them)
@quarantine pin"julia/base/reduce.jl:366 mapreduce_empty" "julia/base/reduce.jl:366 mapreduce_empty leaves T untyped under trim verification; ::Type{T} keeps zero(T) concrete" Base.mapreduce_empty @consistent_overlay METHOD_TABLE @inline function Base.mapreduce_empty(f::typeof(abs), op::typeof(max), ::Type{T})::Any where {T}
    return abs(zero(T))
end

@quarantine pin"julia/base/reduce.jl:367 mapreduce_empty" "julia/base/reduce.jl:367 mapreduce_empty leaves T untyped under trim verification; ::Type{T} keeps zero(T) concrete" Base.mapreduce_empty @consistent_overlay METHOD_TABLE @inline function Base.mapreduce_empty(f::typeof(abs2), op::typeof(max), ::Type{T})::Any where {T}
    return abs2(zero(T))
end

# a fold over a tuple. Base wraps the tuple in a Generator and at once unwraps it into the reducing function
# (_xfadjoint_unwrap); the Generator's type holds the tuple's, which for a varargs tuple of open length only run time knows,
# so the function it unwraps to is made here directly
@quarantine pin"julia/base/reduce.jl:34 mapfoldl_impl" "Base's fold makes a Generator only to take it apart, whose type a tuple of open length would leave open" Base.mapfoldl_impl @overlay METHOD_TABLE function Base.mapfoldl_impl(f::F, op::OP, nt, itr::Tuple)::Any where {F,OP}
    local bottom = Base.BottomRF(op)
    local rf = f === identity ? bottom : Base.MappingRF(f, bottom)
    local v = Base._foldl_impl(rf, nt, itr)
    # nothing was folded: the tuple is the empty one, whose element type Base reads from the tuple's (foldl_impl)
    v isa Base._InitialValue && return Base.reduce_empty_iter(rf, ())
    return v
end

# past 32 elements Base folds a tuple as any iterator, over an Iterators.Rest of it, whose type holds the tuple's as the
# Generator's does; the loop is the same over the tuple and its state. A tuple whose length only run time knows takes the loop too:
# Base's splat of it would be compiled for each length and each element's type, and folds the same elements in the same order
@quarantine pin"julia/base/reduce.jl:59 _foldl_impl" "Base's fold of a long tuple makes an Iterators.Rest, whose type a tuple of open length would leave open" Base._foldl_impl @overlay METHOD_TABLE function Base._foldl_impl(op, init, itr::Union{Tuple,NamedTuple})::Any
    known_constant(length(itr)) && length(itr) <= 32 && return Base.afoldl(op, init, itr...)
    local y = iterate(itr)
    y === nothing && return init
    local v = op(init, y[1])
    y = iterate(itr, y[2])
    while y !== nothing
        v = op(v, y[1])
        y = iterate(itr, y[2])
    end
    return v
end

@static if VERSION >= v"1.14-"
# Julia 1.14 reads a tuple's element type as a static parameter, which the empty tuple leaves with no value and a module would ask of
# Julia's type system as it runs; the tuple's `eltype`, which Julia 1.13 reads here, is known as the program is compiled
@quarantine pin"julia/base/reduce.jl:374 reduce_empty_iter" "the element type of a tuple is read from its type, known as the program is compiled" Base.reduce_empty_iter @overlay METHOD_TABLE @inline function Base.reduce_empty_iter(op, itr::Tuple{Vararg{T}}, ::Base.HasEltype)::Any where {T}
    return Base.reduce_empty(op, eltype(itr))
end
end
