# Broadcasting over a tuple whose own type only run time knows: of a length no type says, or of values of many types. Julia keeps the
# arguments of a broadcast in an object whose type holds each one's type (Base.Broadcast.Broadcasted), and so is such a tuple here: in one whose
# type holds what is known of the tuple's, its length most often. Base's broadcasting reads it as it reads the tuple, element by element, when
# the result is made. A call of `broadcasted` given one enters here (src/julia/type_flow.jl flow_cases).

@quarantine pin"julia/base/broadcast.jl:659 Extruded" "a tuple as an argument of a broadcast, whose type does not say its elements'" Core.Tuple struct OpenTuple{T<:Tuple}
    values::T
end
@quarantine pin"julia/base/broadcast.jl:47 Style" "the style of a broadcast over such a tuple, whose result is a tuple as Style{Tuple}'s is" Base.Broadcast.BroadcastStyle struct OpenTupleStyle <: Base.Broadcast.BroadcastStyle end

@quarantine pin"julia/base/broadcast.jl:49 BroadcastStyle" "the style of a tuple of an open type" Base.Broadcast.BroadcastStyle Base.Broadcast.BroadcastStyle(::Type{<:OpenTuple})::OpenTupleStyle = OpenTupleStyle()
@quarantine pin"julia/base/broadcast.jl:135 BroadcastStyle" "a tuple and a value of no dimensions make a tuple" Base.Broadcast.BroadcastStyle Base.Broadcast.BroadcastStyle(::Base.Broadcast.AbstractArrayStyle{0}, b::OpenTupleStyle)::OpenTupleStyle = b
@quarantine pin"julia/base/broadcast.jl:136 BroadcastStyle" "a tuple and an array make an array" Base.Broadcast.BroadcastStyle Base.Broadcast.BroadcastStyle(a::Base.Broadcast.AbstractArrayStyle, ::OpenTupleStyle)::Base.Broadcast.AbstractArrayStyle = a
@quarantine pin"julia/base/broadcast.jl:135 BroadcastStyle" "two tuples make a tuple" Base.Broadcast.BroadcastStyle Base.Broadcast.BroadcastStyle(::Base.Broadcast.Style{Tuple}, b::OpenTupleStyle)::OpenTupleStyle = b
@quarantine pin"julia/base/broadcast.jl:731 broadcastable" "a tuple is an argument of a broadcast as it is" Base.Broadcast.broadcastable function Base.Broadcast.broadcastable(t::T)::T where {T<:OpenTuple}
    return t
end
@quarantine pin"julia/base/tuple.jl:28 length" "a tuple's length" Base.length Base.length(t::OpenTuple)::Int = length(t.values)
@quarantine pin"julia/base/broadcast.jl:291 _maxndims" "a tuple has one dimension, as Base's own count of a broadcast's says" Base.ndims Base.ndims(::Type{<:OpenTuple})::Int = 1
@quarantine pin"julia/base/tuple.jl:32 axes" "a tuple's one axis" Base.axes Base.axes(t::OpenTuple)::Tuple{Base.OneTo{Int}} = (Base.OneTo(length(t.values)),)
@quarantine pin"julia/base/tuple.jl:33 getindex" "a tuple's element at a place of the result, a tuple of one its only one" Base.Broadcast._broadcast_getindex function Base.Broadcast._broadcast_getindex(t::OpenTuple, I)::Any
    return length(t.values) == 1 ? t.values[1] : t.values[I[1]]
end
@quarantine pin"julia/base/broadcast.jl:322 instantiate" "a tuple's broadcast needs no axes" Base.Broadcast.instantiate Base.Broadcast.instantiate(bc::Base.Broadcast.Broadcasted{OpenTupleStyle,Nothing})::Base.Broadcast.Broadcasted = bc
@quarantine pin"julia/base/broadcast.jl:1120 copy" "the tuple a broadcast over tuples makes, of a length only run time knows" Base.copy function Base.copy(bc::Base.Broadcast.Broadcasted{OpenTupleStyle})::Tuple
    local dim = axes(bc)
    length(dim) == 1 || throw(DimensionMismatch("tuple only supports one dimension"))
    # as many as the arguments' types say, where they do: the result's type then has the length too
    local n = known_length(bc)
    n === nothing || return ntuple(k -> @inbounds(Base.Broadcast._broadcast_getindex(bc, k)), n)
    return ntuple(k -> @inbounds(Base.Broadcast._broadcast_getindex(bc, k)), length(dim[1]))
end

# the length of what an argument of a broadcast makes, where its type says it: a value of no dimensions is one of any length
@quarantine pin"julia/base/broadcast.jl:503 combine_axes" "the length of a broadcast's result by its arguments' types" Base.fieldcount function known_length(::OpenTuple{T})::Union{Nothing,Val} where {T}
    return Base.isvatuple(T) ? nothing : Val(fieldcount(T))
end
@quarantine pin"julia/base/broadcast.jl:503 combine_axes" "the length of a tuple" Base.Val function known_length(::NTuple{N,Any})::Val{N} where {N}
    return Val(N)
end
@quarantine pin"julia/base/broadcast.jl:503 combine_axes" "the length of a broadcast in a broadcast" Base.Broadcast.Broadcasted known_length(bc::Base.Broadcast.Broadcasted)::Union{Nothing,Val} = joint_length(map(known_length, bc.args)...)
@quarantine pin"julia/base/broadcast.jl:503 combine_axes" "a value of no dimensions" Base.Val known_length(::Any)::Val{1} = Val(1)
@quarantine pin"julia/base/broadcast.jl:503 combine_axes" "one that is not known leaves the whole unknown" Core.Nothing joint_length(lengths::Vararg{Any})::Nothing = nothing
@quarantine pin"julia/base/broadcast.jl:503 combine_axes" "the length of one argument" Base.Val function joint_length(a::Val{N})::Val{N} where {N}
    return a
end
@quarantine pin"julia/base/broadcast.jl:503 combine_axes" "two arguments are of one length, or one of them of one element" Base.Val function joint_length(a::Val{N}, b::Val{M}, rest::Vararg{Val})::Val where {N,M}
    return joint_length(Val(N == 1 ? M : N), rest...)
end

# the arguments of a broadcast, each tuple among them in an object whose type says its length, or nothing. Which of the two is chosen by the
# types the call is written with (src/julia/wasm_interpreter.jl broadcast_entry), never by those its values turn out to have
@quarantine pin"julia/base/broadcast.jl:731 broadcastable" "a tuple as an argument of a broadcast, whose type says its length alone" Core.NTuple function sized_argument(t::NTuple{N,Any})::OpenTuple{NTuple{N,Any}} where {N}
    return OpenTuple{NTuple{N,Any}}(t)
end
@quarantine pin"julia/base/broadcast.jl:731 broadcastable" "any other argument of a broadcast is itself" Base.identity function sized_argument(x::T)::T where {T}
    return identity(x)
end
@quarantine pin"julia/base/broadcast.jl:731 broadcastable" "a tuple as an argument of a broadcast, whose type says nothing of its elements" Core.Tuple open_argument(t::Tuple)::OpenTuple{Tuple} = OpenTuple{Tuple}(t)
@quarantine pin"julia/base/broadcast.jl:731 broadcastable" "any other argument of a broadcast is itself" Base.identity function open_argument(x::T)::T where {T}
    return identity(x)
end
@quarantine pin"julia/base/broadcast.jl:1336 broadcasted" "the call of a broadcast given a tuple of an open type, of a length each tuple's type says" Base.Broadcast.broadcasted function sized_broadcasted(f::F, args::Vararg{Any,N})::Any where {F,N}
    return Base.Broadcast.broadcasted(f, map(sized_argument, args)...)
end
@quarantine pin"julia/base/broadcast.jl:1336 broadcasted" "the call of a broadcast given a tuple of an open type" Base.Broadcast.broadcasted function open_broadcasted(f::F, args::Vararg{Any,N})::Any where {F,N}
    return Base.Broadcast.broadcasted(f, map(open_argument, args)...)
end
