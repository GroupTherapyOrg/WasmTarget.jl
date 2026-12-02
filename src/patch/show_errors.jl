# Dead-path error and type formatting overlays for closed-world WasmGC:
# - Base._typeinfo_implicit (julia/base/arrayshow.jl:553) uses Core.invoke_in_world to avoid Dates invalidation;
#   in closed-world WasmGC call Base.typeinfo_implicit directly.
# - Base.with_output_color (julia/base/util.jl:73) marks f::Function @nospecialize, producing an unresolved call
#   inside show_circular -> printstyled; specializing f::F keeps the callback static.
# - Base.throw_eachindex_mismatch_indices (julia/base/abstractarray.jl:324, :327) calls Base.join, which pulls in
#   AnnotatedString and Core.invoke_in_world; emit a plain ASCII DimensionMismatch without AnnotatedString.
# - Base._show_type (julia/base/show.jl:969) dispatches Base.show(io, param::Any) dynamically across SimpleVector
#   type parameters and Vector{Any} union lists; provide a closed-world concrete type printer with zero dynamic calls.
# precedent(dart: the wasm target's @patch libraries, sdk/lib/_internal/wasm; gpucompiler: a device's
# overlays of Base in its method table).

@quarantine pin"julia/base/arrayshow.jl:553 _typeinfo_implicit" "julia/base/arrayshow.jl:553 _typeinfo_implicit calls Base.invoke_in_world to avoid world invalidation; in closed-world WasmGC call Base.typeinfo_implicit directly" Base._typeinfo_implicit @consistent_overlay METHOD_TABLE @inline function Base._typeinfo_implicit(@nospecialize(T))::Bool
    return Base.typeinfo_implicit(T)::Bool
end

@quarantine pin"julia/base/util.jl:73 with_output_color" "helper for julia/base/util.jl:73 with_output_color specializing callback f::F so trim verification sees a static call instead of f::Function" Base.IOBuffer function _with_output_color(f::F, color::Union{Int, Symbol}, io::IO_T, bold::Bool, italic::Bool, underline::Bool, blink::Bool, reverse::Bool, hidden::Bool, args...)::Any where {F, IO_T<:IO}
    local buf = IOBuffer()
    local iscolor = get(io, :color, false)::Bool
    try
        return f(IOContext(buf, io), args...)
    finally
        local str = String(take!(buf))
        if !iscolor
            print(io, str)
        else
            bold && color === :bold && (color = :nothing)
            italic && color === :italic && (color = :nothing)
            underline && color === :underline && (color = :nothing)
            blink && color === :blink && (color = :nothing)
            reverse && color === :reverse && (color = :nothing)
            hidden && color === :hidden && (color = :nothing)
            local enable_ansi = get(Base.text_colors, color, Base.text_colors[:default]) *
                (bold ? Base.text_colors[:bold] : "") *
                (italic ? Base.text_colors[:italic] : "") *
                (underline ? Base.text_colors[:underline] : "") *
                (blink ? Base.text_colors[:blink] : "") *
                (reverse ? Base.text_colors[:reverse] : "") *
                (hidden ? Base.text_colors[:hidden] : "")
            local disable_ansi = (hidden ? Base.disable_text_style[:hidden] : "") *
                (reverse ? Base.disable_text_style[:reverse] : "") *
                (blink ? Base.disable_text_style[:blink] : "") *
                (underline ? Base.disable_text_style[:underline] : "") *
                (bold ? Base.disable_text_style[:bold] : "") *
                (italic ? Base.disable_text_style[:italic] : "") *
                get(Base.disable_text_style, color, Base.text_colors[:default])
            local first = true
            for line in eachsplit(str, '\n')
                first || print(buf, '\n')
                first = false
                isempty(line) && continue
                print(buf, enable_ansi, line, disable_ansi)
            end
            print(io, String(take!(buf)))
        end
    end
end

@quarantine pin"julia/base/util.jl:73 with_output_color" "julia/base/util.jl:73 with_output_color widens f::Function via @nospecialize; specialize f::F for static dispatch" Base.with_output_color @consistent_overlay METHOD_TABLE function Base.with_output_color(f::F, color::Union{Int, Symbol}, io::IO, args...)::Any where {F}
    return _with_output_color(f, color, io, false, false, false, false, false, false, args...)
end

@quarantine pin"julia/base/util.jl:73 with_output_color" "keyword-argument entry for julia/base/util.jl:73 with_output_color specializing callback f::F for static dispatch" Core.kwcall @consistent_overlay METHOD_TABLE function Core.kwcall(kwargs::NamedTuple, ::typeof(Base.with_output_color), f::F, color::Union{Int, Symbol}, io::IO, args...)::Any where {F}
    local bold = haskey(kwargs, :bold) ? (kwargs[:bold]::Bool) : false
    local italic = haskey(kwargs, :italic) ? (kwargs[:italic]::Bool) : false
    local underline = haskey(kwargs, :underline) ? (kwargs[:underline]::Bool) : false
    local blink = haskey(kwargs, :blink) ? (kwargs[:blink]::Bool) : false
    local reverse = haskey(kwargs, :reverse) ? (kwargs[:reverse]::Bool) : false
    local hidden = haskey(kwargs, :hidden) ? (kwargs[:hidden]::Bool) : false
    return _with_output_color(f, color, io, bold, italic, underline, blink, reverse, hidden, args...)
end

@quarantine pin"julia/base/abstractarray.jl:324 throw_eachindex_mismatch_indices" "julia/base/abstractarray.jl:324 throw_eachindex_mismatch_indices formats indices via Base.join, pulling in AnnotatedString and Core.invoke_in_world; emit a plain ASCII DimensionMismatch" Base.throw_eachindex_mismatch_indices @overlay METHOD_TABLE @noinline function Base.throw_eachindex_mismatch_indices(::IndexLinear, inds...)::Union{}
    throw(DimensionMismatch("all inputs to eachindex must have the same indices"))
end

@quarantine pin"julia/base/abstractarray.jl:327 throw_eachindex_mismatch_indices" "julia/base/abstractarray.jl:327 throw_eachindex_mismatch_indices formats axes via Base.join, pulling in AnnotatedString and Core.invoke_in_world; emit a plain ASCII DimensionMismatch" Base.throw_eachindex_mismatch_indices @overlay METHOD_TABLE @noinline function Base.throw_eachindex_mismatch_indices(::IndexCartesian, inds...)::Union{}
    throw(DimensionMismatch("all inputs to eachindex must have the same axes"))
end

@quarantine pin"julia/base/show.jl:969 _show_type" "closed-world concrete type parameter printer supporting julia/base/show.jl:969 _show_type without dynamic Base.show(io, ::Any) dispatch" Base.print function _show_type_param(io::IO_T, @nospecialize(p))::Nothing where {IO_T<:IO}
    if p isa Type
        _show_type_closed(io, p)
    elseif p isa TypeVar
        print(io, p.name)
    elseif p isa Symbol
        print(io, ':', p)
    elseif p isa Bool
        print(io, p ? "true" : "false")
    elseif p isa Int64
        print(io, p)
    elseif p isa Int32
        print(io, p)
    elseif p isa UInt64
        print(io, p)
    elseif p isa UInt32
        print(io, p)
    elseif p isa Char
        print(io, '\'', p, '\'')
    elseif p isa Float64
        print(io, p)
    elseif p isa Float32
        print(io, p)
    elseif p isa Tuple
        print(io, '(')
        local n = Core.nfields(p)
        for i in 1:n
            i > 1 && print(io, ", ")
            _show_type_param(io, Core.getfield(p, i))
        end
        n == 1 && print(io, ',')
        print(io, ')')
    else
        print(io, '?')
    end
    return nothing
end

@quarantine pin"julia/base/show.jl:969 _show_type" "closed-world Union member printer supporting julia/base/show.jl:969 _show_type without Vector{Any} dynamic show" Base.print function _show_union_members(io::IO_T, @nospecialize(u), first::Bool)::Bool where {IO_T<:IO}
    if u isa Union
        first = _show_union_members(io, u.a, first)
        return _show_union_members(io, u.b, first)
    end
    first || print(io, ", ")
    _show_type_param(io, u)
    return false
end

@quarantine pin"julia/base/show.jl:969 _show_type" "closed-world concrete type printer supporting julia/base/show.jl:969 _show_type without dynamic Base.show(io, ::Any) calls" Base.print function _show_type_closed(io::IO_T, @nospecialize(x::Type))::Nothing where {IO_T<:IO}
    if x === Union{}
        print(io, "Union{}")
        return nothing
    elseif x isa DataType
        print(io, x.name.name)
        local params = x.parameters
        local n = length(params)
        if n > 0
            print(io, '{')
            for i in 1:n
                i > 1 && print(io, ", ")
                _show_type_param(io, params[i])
            end
            print(io, '}')
        end
        return nothing
    elseif x isa Union
        print(io, "Union{")
        _show_union_members(io, x, true)
        print(io, '}')
        return nothing
    elseif x isa UnionAll
        local body = x
        while body isa UnionAll
            body = body.body
        end
        if body isa Type
            _show_type_closed(io, body)
        else
            print(io, "UnionAll")
        end
        return nothing
    end
    return nothing
end

@quarantine pin"julia/base/show.jl:969 _show_type" "julia/base/show.jl:969 _show_type calls Base.show dynamically on Any type parameters and Vector{Any} union lists; in closed-world WasmGC use a concrete printer specialized on io::IO_T" Base._show_type @overlay METHOD_TABLE function Base._show_type(io::IO_T, @nospecialize(x::Type))::Nothing where {IO_T<:IO}
    return _show_type_closed(io, x)
end

@quarantine pin"julia/base/show.jl:1282 nonnothing_nonmissing_typeinfo" "peel Nothing and Missing from a type without calling Core.apply_type(Union, Any, Any)" Core.isa function _peel_nothing_missing(@nospecialize(T))::Any
    if T === Nothing || T === Missing
        return Union{}
    elseif T isa Union
        local a = _peel_nothing_missing(T.a)
        local b = _peel_nothing_missing(T.b)
        a === Union{} && return b
        b === Union{} && return a
        return T
    else
        return T
    end
end

@quarantine pin"julia/base/show.jl:1282 nonnothing_nonmissing_typeinfo" "julia/base/show.jl:1282 nonnothing_nonmissing_typeinfo calls typesplit, which calls Core.apply_type(Union, Any, Any); peel Nothing/Missing directly without apply_type" Base.nonnothing_nonmissing_typeinfo @overlay METHOD_TABLE function Base.nonnothing_nonmissing_typeinfo(io::IO)::Any
    return _peel_nothing_missing(get(io, :typeinfo, Any))
end

@quarantine pin"julia/base/show.jl:1324 show" "julia/base/show.jl:1324 show(::IO, ::Module) calls parentmodule/nameof (jl_module_parent/jl_module_name C foreigncalls) during dead-path error formatting; print Module in closed-world WasmGC" Base.show @overlay METHOD_TABLE function Base.show(io::IO, m::Module)::Nothing
    print(io, "Module")
    return nothing
end
