# Base's display functions that take a MIME type by its name (julia/base/multimedia.jl). The name makes the type whose methods show
# the value, MIME{Symbol(name)}, so Julia finds them as the program runs. Where a program writes the name, as nearly all do, inference
# knows it: each body here is Base's own, with the constant carried through it (Base.@constprop, julia/base/expr.jl:387) to the call.

@quarantine pin"julia/base/multimedia.jl:123 show" "Base's show by a MIME type's name; a module holds the methods its types name, so the name written in the program is carried to them" Base.show @consistent_overlay METHOD_TABLE function Base.show(io::IO, m::AbstractString, x)::Any
    Base.@constprop :aggressive
    @inline
    return show(io, MIME(m), x)
end

@quarantine pin"julia/base/multimedia.jl:160 repr" "Base's repr by a MIME type's name; a module holds the methods its types name, so the name written in the program is carried to them" Base.repr @consistent_overlay METHOD_TABLE function Base.repr(m::AbstractString, x; context = nothing)::Any
    Base.@constprop :aggressive
    @inline
    return repr(MIME(m), x; context)
end

# whether a type has a show method of a MIME type, a question inference answers where it knows the type (tfuncs.jl:3171
# _hasmethod_tfunc): Base's body, compiled for each type of value, where Base compiles one for all
@quarantine pin"julia/base/multimedia.jl:76 showable" "Base's showable asks for the method as the program runs; a module's methods are known when it is compiled" Base.showable @overlay METHOD_TABLE function Base.showable(::MIME{mime}, x::T)::Bool where {mime,T}
    return hasmethod(show, Tuple{IO,MIME{mime},T})
end

@quarantine pin"julia/base/multimedia.jl:77 showable" "Base's showable by a MIME type's name; the name written in the program is carried to the question" Base.showable @overlay METHOD_TABLE function Base.showable(m::AbstractString, x)::Bool
    Base.@constprop :aggressive
    @inline
    return showable(MIME(m), x)
end

@quarantine pin"julia/base/multimedia.jl:196 istextmime" "Base's istextmime by a MIME type's name; the name written in the program is carried to the question" Base.istextmime @overlay METHOD_TABLE function Base.istextmime(m::AbstractString)::Any
    Base.@constprop :aggressive
    @inline
    return istextmime(MIME(m))
end
