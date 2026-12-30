# Base's ntuple of more values than it writes out (julia/base/ntuple.jl). Base lists them in an array whose element type widens as they
# come; here the array is of the type inference gives them, so each is stored once and no array type is made of the values' own.

@quarantine pin"julia/base/ntuple.jl:36 _ntuple" "Base's _ntuple lists its values in an array that is made again for each new type among them, a type for each mixture; the tuple is of the values alone" Base._ntuple @consistent_overlay METHOD_TABLE function Base._ntuple(f::F, n::Int)::Tuple where {F}
    @noinline
    (n >= 0) || throw(ArgumentError(LazyString("tuple length should be ≥ 0, got ", n)))
    local listed = Vector{Base.promote_op(f, Int)}(undef, n)
    for i in 1:n
        listed[i] = f(i)
    end
    return (listed...,)
end

# The tuple of an iterator that does not say what its values are, in the same way: Base's collect makes the array again for each new type
@quarantine pin"julia/base/tuple.jl:488 _totuple" "Base's _totuple lists an iterator's values in an array that is made again for each new type among them, a type for each mixture; the tuple is of the values alone" Base._totuple @consistent_overlay METHOD_TABLE function Base._totuple(::Type{Tuple}, itr, s...)::Tuple
    local left = Iterators.rest(itr, s...)
    Base.IteratorEltype(left) isa Base.EltypeUnknown || return (collect(left)...,)
    return (collect(Base.@default_eltype(left), left)...,)
end

# The method above stands before every method of Base's for a plain Tuple, so those Base has for values whose number their type says are here
# too, each as Base's: without them inference knew no length for `Tuple(1)`, nor so for a CartesianIndex joined to another
@quarantine pin"julia/base/tuple.jl:491 _totuple" "Base's own method, which the one for any iterator would hide" Base._totuple @consistent_overlay METHOD_TABLE Base._totuple(::Type{Tuple}, itr::Array)::Tuple = (itr...,)
@quarantine pin"julia/base/tuple.jl:492 _totuple" "Base's own method, which the one for any iterator would hide" Base._totuple @consistent_overlay METHOD_TABLE Base._totuple(::Type{Tuple}, itr::Core.SimpleVector)::Tuple = (itr...,)
@quarantine pin"julia/base/tuple.jl:493 _totuple" "Base's own method, which the one for any iterator would hide" Base._totuple @consistent_overlay METHOD_TABLE Base._totuple(::Type{Tuple}, itr::NamedTuple)::Tuple = (itr...,)
@quarantine pin"julia/base/tuple.jl:494 _totuple" "Base's own method, which the one for any iterator would hide" Base._totuple @consistent_overlay METHOD_TABLE Base._totuple(::Type{Tuple}, p::Pair)::Tuple{Any,Any} = (p.first, p.second)
@quarantine pin"julia/base/tuple.jl:495 _totuple" "Base's own method, which the one for any iterator would hide" Base._totuple @consistent_overlay METHOD_TABLE Base._totuple(::Type{Tuple}, x::Number)::Tuple{Number} = (x,)

# A slice of a tuple by a range has no more values than the tuple. Base makes it by ntuple of the range's length, whose type does not bound it:
# a call given the slice was made for each length up to MAX_COUNTED's, though `axes(vector)[1:d]` holds one value at most. Here the values
# are taken off the tuple's ends, each step a tuple of a type inference knows. The index out of bounds named is the one Base meets first
@quarantine pin"julia/base/tuple.jl:343 front" "a tuple's first values, taken one at a time off its end" Base.front function first_values(t::Tuple, n::Int)::Tuple
    return n == length(t) ? t : first_values(Base.front(t), n)
end
@quarantine pin"julia/base/tuple.jl:343 front" "no values are the empty tuple's first" Core.Tuple first_values(t::Tuple{}, n::Int)::Tuple{} = t
@quarantine pin"julia/base/essentials.jl:522 tail" "a tuple's values from one position on, as many as asked" Base.tail function values_from(t::Tuple, from::Int, n::Int)::Tuple
    return from == 1 ? first_values(t, n) : values_from(Base.tail(t), from - 1, n)
end
@quarantine pin"julia/base/essentials.jl:522 tail" "the empty tuple has no values past it" Core.Tuple values_from(t::Tuple{}, from::Int, n::Int)::Tuple{} = t
@quarantine pin"julia/base/tuple.jl:36 getindex" "range.jl:437, the method for a unit range, makes a slice by ntuple of the range's length, which its type does not bound; a slice is taken from the tuple, whose length does" Base.getindex @consistent_overlay METHOD_TABLE function Base.getindex(t::Tuple, r::AbstractUnitRange)::Any
    @inline
    Base.require_one_based_indexing(r)
    if r isa AbstractUnitRange{<:Integer} && known_constant(length(t)) && length(t) <= 10
        local n = convert(Int, length(r))::Int
        n == 0 && return ()
        local from = convert(Int, first(r))::Int
        1 <= from <= length(t) || throw(BoundsError(t, from))
        n <= length(t) - from + 1 || throw(BoundsError(t, length(t) + 1))
        return values_from(t, from, n)
    end
    if length(r) <= 10
        return ntuple(i -> t[i + first(r) - 1], length(r))
    elseif first(r) == 1
        last(r) == length(t) && return t
        last(r) == length(t) - 1 && return Base.front(t)
        last(r) == length(t) - 2 && return Base.front(Base.front(t))
    elseif last(r) == length(t)
        first(r) == 2 && return Base.tail(t)
        first(r) == 3 && return Base.tail(Base.tail(t))
    end
    return (eltype(t)[t[ri] for ri in r]...,)
end
