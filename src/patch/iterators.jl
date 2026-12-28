# Base's iterators over a tuple whose own type only run time knows (src/julia/runtime/iterators.jl)

# Base asks a tuple's type for these, which says the same of every tuple
@quarantine pin"julia/base/generator.jl:94 IteratorSize" "a tuple's length is known whatever its type" Base.IteratorSize @consistent_overlay METHOD_TABLE Base.IteratorSize(::Tuple)::Base.HasLength = Base.HasLength()
@quarantine pin"julia/base/generator.jl:131 IteratorEltype" "a tuple has an element type whatever its type" Base.IteratorEltype @consistent_overlay METHOD_TABLE Base.IteratorEltype(::Tuple)::Base.HasEltype = Base.HasEltype()

# The element type of a wrapper of a tuple of open type, `collect(zip(t))`'s, is of the tuple's own type, which no type here says: it ends the
# program, saying so. No value's own type holds a tuple type that is not concrete, so a wrapper Julia would make never does
@quarantine pin"julia/base/generator.jl:94 IteratorSize" "whether a wrapper was made of a tuple of open type" Base.isconcretetype function open_tuple(::Type{T})::Bool where {T}
    return T <: Tuple && !isconcretetype(T)
end
@quarantine pin"julia/src/task.c:727 jl_no_exc_handler" "what only the tuple's own type says ends the program" Base.C_NULL function no_element_type()::Union{}
    ccall(:jl_no_exc_handler, Union{}, (Any, Ptr{Cvoid}), "WasmTarget: the element type of zip or enumerate over a tuple whose type only run time knows", C_NULL)
end
@quarantine pin"julia/base/iterators.jl:207 eltype" "the element type of an enumerated tuple of open type is not known" Base.eltype @consistent_overlay METHOD_TABLE function Base.eltype(::Type{Base.Iterators.Enumerate{I}})::Type where {I}
    open_tuple(I) && no_element_type()
    return Base.Iterators.TupleOrBottom(Int, eltype(I))
end
@quarantine pin"julia/base/iterators.jl:406 eltype" "the element type of a zipped tuple of open type is not known" Base.eltype @consistent_overlay METHOD_TABLE function Base.eltype(::Type{Base.Iterators.Zip{Is}})::Type where {Is<:Tuple}
    any(ntuple(k -> open_tuple(fieldtype(Is, k)), Val(fieldcount(Is)))) && no_element_type()
    return Base.Iterators.TupleOrBottom(map(eltype, fieldtypes(Is))...)
end
