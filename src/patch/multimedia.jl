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
# _hasmethod_tfunc): Base's body, compiled for each type of value, where Base compiles one for all;
# called and not inlined, so a value whose type only run time knows is asked by the type it has
@quarantine pin"julia/base/multimedia.jl:76 showable" "Base's showable asks for the method as the program runs; a module's methods are known when it is compiled" Base.showable @overlay METHOD_TABLE @noinline function Base.showable(::MIME{mime}, x::T)::Bool where {mime,T}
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

# (Base's body, called and not inlined, so each type of display has its own answer, as showable above)
@quarantine pin"julia/base/multimedia.jl:364 displayable" "Base's displayable asks for the method as the program runs; a module's methods are known when it is compiled" Base.displayable @overlay METHOD_TABLE @noinline function Base.displayable(d::D, ::MIME{mime})::Bool where {D<:AbstractDisplay,mime}
    return hasmethod(display, Tuple{D,MIME{mime},Any})
end

@quarantine pin"julia/base/multimedia.jl:258 displayable" "Base's own method for its text display, which the one above would hide" Base.displayable @overlay METHOD_TABLE function Base.displayable(d::TextDisplay, M::MIME)::Any
    return istextmime(M)
end

@quarantine pin"julia/base/multimedia.jl:240 displayable" "Base's displayable by a MIME type's name; the name written in the program is carried to the question" Base.displayable @overlay METHOD_TABLE function Base.displayable(m::AbstractString)::Bool
    Base.@constprop :aggressive
    @inline
    return displayable(MIME(m))
end

@quarantine pin"julia/base/multimedia.jl:239 displayable" "Base's displayable by a MIME type's name; the name written in the program is carried to the question" Base.displayable @overlay METHOD_TABLE function Base.displayable(d::AbstractDisplay, m::AbstractString)::Any
    Base.@constprop :aggressive
    @inline
    return displayable(d, MIME(m))
end

@quarantine pin"julia/base/multimedia.jl:229 display" "Base's display by a MIME type's name; the name written in the program is carried to the call" Base.display @overlay METHOD_TABLE function Base.display(m::AbstractString, x)::Any
    Base.@constprop :aggressive
    @inline
    return display(MIME(m), x)
end

@quarantine pin"julia/base/multimedia.jl:228 display" "Base's display by a MIME type's name; the name written in the program is carried to the call" Base.display @overlay METHOD_TABLE function Base.display(d::AbstractDisplay, m::AbstractString, x)::Any
    Base.@constprop :aggressive
    @inline
    return display(d, MIME(m), x)
end

# The stack of displays a module's one instance starts with, Julia's as a session starts (base/multimedia.jl:302 reinit_displays): text to standard
# output. Every read of Base's own is of this one (src/julia/nir.jl nir_stream_ref), so what a program pushes and pops is its own
@quarantine pin"julia/base/multimedia.jl:272 displays" "Base's holds the compiling session's displays, of its own terminal" Base.Multimedia.AbstractDisplay const module_displays = Base.Multimedia.AbstractDisplay[Base.Multimedia.TextDisplay(Core.stdout)]
