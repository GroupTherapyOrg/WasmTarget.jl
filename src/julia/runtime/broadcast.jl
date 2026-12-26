# Broadcasting over a tuple whose own type only run time knows: of a length no type says, or of values of many types. Julia keeps the
# arguments of a broadcast in an object whose type holds each one's type (Base.Broadcast.Broadcasted); such a tuple is kept in one
# of a type that does not, and Base's broadcasting reads it as it reads the tuple: element by element, when the result is made.
# A call of `broadcasted` given one enters here (src/julia/type_flow.jl flow_cases).

@quarantine pin"julia/base/broadcast.jl:659 Extruded" "a tuple as an argument of a broadcast, whose type does not say its elements'" Core.Tuple struct OpenTuple
    values::Tuple
end
@quarantine pin"julia/base/broadcast.jl:47 Style" "the style of a broadcast over such a tuple, whose result is a tuple as Style{Tuple}'s is" Base.Broadcast.BroadcastStyle struct OpenTupleStyle <: Base.Broadcast.BroadcastStyle end

@quarantine pin"julia/base/broadcast.jl:49 BroadcastStyle" "the style of a tuple of an open type" Base.Broadcast.BroadcastStyle Base.Broadcast.BroadcastStyle(::Type{OpenTuple})::OpenTupleStyle = OpenTupleStyle()
@quarantine pin"julia/base/broadcast.jl:135 BroadcastStyle" "a tuple and a value of no dimensions make a tuple" Base.Broadcast.BroadcastStyle Base.Broadcast.BroadcastStyle(::Base.Broadcast.AbstractArrayStyle{0}, b::OpenTupleStyle)::OpenTupleStyle = b
@quarantine pin"julia/base/broadcast.jl:136 BroadcastStyle" "a tuple and an array make an array" Base.Broadcast.BroadcastStyle Base.Broadcast.BroadcastStyle(a::Base.Broadcast.AbstractArrayStyle, ::OpenTupleStyle)::Base.Broadcast.AbstractArrayStyle = a
@quarantine pin"julia/base/broadcast.jl:135 BroadcastStyle" "two tuples make a tuple" Base.Broadcast.BroadcastStyle Base.Broadcast.BroadcastStyle(::Base.Broadcast.Style{Tuple}, b::OpenTupleStyle)::OpenTupleStyle = b
@quarantine pin"julia/base/broadcast.jl:731 broadcastable" "a tuple is an argument of a broadcast as it is" Base.Broadcast.broadcastable Base.Broadcast.broadcastable(t::OpenTuple)::OpenTuple = t
@quarantine pin"julia/base/tuple.jl:28 length" "a tuple's length" Base.length Base.length(t::OpenTuple)::Int = length(t.values)
@quarantine pin"julia/base/tuple.jl:32 axes" "a tuple's one axis" Base.axes Base.axes(t::OpenTuple)::Tuple{Base.OneTo{Int}} = (Base.OneTo(length(t.values)),)
@quarantine pin"julia/base/tuple.jl:33 getindex" "a tuple's element at a place of the result, a tuple of one its only one" Base.Broadcast._broadcast_getindex function Base.Broadcast._broadcast_getindex(t::OpenTuple, I)::Any
    return length(t.values) == 1 ? t.values[1] : t.values[I[1]]
end
@quarantine pin"julia/base/broadcast.jl:322 instantiate" "a tuple's broadcast needs no axes" Base.Broadcast.instantiate Base.Broadcast.instantiate(bc::Base.Broadcast.Broadcasted{OpenTupleStyle,Nothing})::Base.Broadcast.Broadcasted = bc
@quarantine pin"julia/base/broadcast.jl:1120 copy" "the tuple a broadcast over tuples makes, of a length only run time knows" Base.copy function Base.copy(bc::Base.Broadcast.Broadcasted{OpenTupleStyle})::Tuple
    local dim = axes(bc)
    length(dim) == 1 || throw(DimensionMismatch("tuple only supports one dimension"))
    return ntuple(k -> @inbounds(Base.Broadcast._broadcast_getindex(bc, k)), length(dim[1]))
end

# the arguments of a broadcast, each tuple among them in an object of one type
@quarantine pin"julia/base/broadcast.jl:731 broadcastable" "a tuple as an argument of a broadcast, whose type does not say its elements'" Core.Tuple open_argument(t::Tuple)::OpenTuple = OpenTuple(t)
@quarantine pin"julia/base/broadcast.jl:731 broadcastable" "any other argument of a broadcast is itself" Base.identity function open_argument(x::T)::T where {T}
    return identity(x)
end
@quarantine pin"julia/base/broadcast.jl:1336 broadcasted" "the call of a broadcast given a tuple of an open type" Base.Broadcast.broadcasted function open_broadcasted(f::F, args::Vararg{Any,N})::Any where {F,N}
    return Base.Broadcast.broadcasted(f, map(open_argument, args)...)
end
