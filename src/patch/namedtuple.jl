# Base's setindex of a named tuple (julia/base/namedtuple.jl). The name set makes the type of the answer, so Julia finds it as the
# program runs. Where a program writes the name, inference knows it: the body is Base's own, with the constant carried through it.

@quarantine pin"julia/base/namedtuple.jl:483 setindex" "Base's setindex makes a named tuple's type of the name it sets; the name written in the program is carried to it" Base.setindex @consistent_overlay METHOD_TABLE function Base.setindex(nt::NamedTuple, v, idx::Symbol)::NamedTuple
    Base.@constprop :aggressive
    @inline
    return merge(nt, (; idx => v))
end
