# Dead-path error and type formatting overlays for closed-world WasmGC:
# - Base._typeinfo_implicit (julia/base/arrayshow.jl:553) uses Core.invoke_in_world to avoid Dates invalidation;
#   in closed-world WasmGC call Base.typeinfo_implicit directly.
# - Base.with_output_color (julia/base/util.jl:73) marks f::Function @nospecialize, producing an unresolved call
#   inside show_circular -> printstyled; specializing f::F keeps the callback static.
# - Base.throw_eachindex_mismatch_indices (julia/base/abstractarray.jl:324, :327) calls Base.join, which pulls in
#   AnnotatedString and Core.invoke_in_world; emit a plain ASCII DimensionMismatch without AnnotatedString.
# - Base._show_type (julia/base/show.jl:969) finds a type's alias by reading every name of every module it mentions,
#   which a module does not carry; it writes the text Julia's own show gave when the module was compiled.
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

# what a stream says of `:compact`, jl_type_text's mode, and that it names no module to print from: show leaves a
# type's module out where it is visible from `:module`, Main where the stream has none, and the texts are Main's
@quarantine pin"julia/base/show.jl:969 _show_type" "julia/base/show.jl:969 _show_type and :1071 show_type_name read :compact and :module of the stream" Base.get @inline function _type_text_mode(io::IO)::Int64
    haskey(io, :module) && throw(ArgumentError("WasmTarget prints a type as seen from Main, not from the IOContext's :module"))
    local c = get(io, :compact, nothing)
    return c === nothing ? 0 : c::Bool ? 1 : 2
end

# Julia's own text of the type (src/julia/runtime/jltypes.jl jl_type_text), inlined so a type inference knows stays known
@quarantine pin"julia/base/show.jl:969 _show_type" "julia/base/show.jl:969 _show_type searches every module's names for an alias of the type; a module writes the text Julia's show wrote when it was compiled" Base._show_type @overlay METHOD_TABLE @inline function Base._show_type(io::IO, @nospecialize(x::Type))::Nothing
    local mode = _type_text_mode(io)
    write(io, x isa DataType ? jl_type_text(x, mode) : x === Union{} ? "Union{}" : jl_type_text(x, mode))
    return nothing
end

# the same for a type's name alone, which an array's text starts with (`Main.M.P[…]`)
@quarantine pin"julia/base/show.jl:1071 show_type_name" "julia/base/show.jl:1071 show_type_name asks the modules whether the name is visible from the stream's; a module writes the text Julia's show_type_name wrote when it was compiled" Base.show_type_name @overlay METHOD_TABLE function Base.show_type_name(io::IO, tn::Core.TypeName)::Nothing
    write(io, _type_text_mode(io) == 1 ? jl_type_text(tn, 8) : jl_type_text(tn, 7))
    return nothing
end

# Base asks typeinfo_eltype what elements the stream's `:typeinfo` tells of, a method for each kind of collection, and
# compares it with X's. The stream's type is one only run time knows, X's is known: so X's side asks. The type is X's own,
# or one X belongs to, which tells of X's elements when it is an array, a set or a dictionary of them
@quarantine pin"julia/base/arrayshow.jl:544 typeinfo_eltype" "whether an array type tells of X's elements" Base.AbstractArray function _tells_elements(T::Type, ::AbstractArray{E})::Bool where {E}
    return T <: AbstractArray{E}
end
@quarantine pin"julia/base/arrayshow.jl:546 typeinfo_eltype" "whether a set type tells of X's elements" Base.AbstractSet function _tells_elements(T::Type, ::AbstractSet{E})::Bool where {E}
    return T <: AbstractSet{E}
end
@quarantine pin"julia/base/arrayshow.jl:545 typeinfo_eltype" "whether a dictionary type tells of X's elements" Base.AbstractDict function _tells_elements(T::Type, ::AbstractDict{K,V})::Bool where {K,V}
    return T <: AbstractDict{K,V}
end
@quarantine pin"julia/base/arrayshow.jl:542 typeinfo_eltype" "no other type tells of its elements" Core.Bool _tells_elements(::Type, ::Any)::Bool = Bool(0)
@quarantine pin"julia/base/arrayshow.jl:568 typeinfo_prefix" "julia/base/arrayshow.jl:576 typeinfo_prefix chooses typeinfo_eltype's method by a type only the stream knows; asked from X's type, which is known" Base.typeinfo_prefix @overlay METHOD_TABLE function Base.typeinfo_prefix(io::IO, X)::Tuple{String,Bool}
    local typeinfo = get(io, :typeinfo, Any)::Type
    local E = eltype(X)
    local known = typeinfo === typeof(X) ? Base.typeinfo_eltype(typeof(X)) == E : X isa typeinfo && _tells_elements(typeinfo, X)
    if X isa AbstractDict
        if known
            sprint(Base.show_type_name, typeof(X).name; context = io), false
        elseif !isempty(X) && Base._typeinfo_implicit(keytype(X)) && Base._typeinfo_implicit(valtype(X))
            sprint(Base.show_type_name, typeof(X).name; context = io), true
        else
            sprint(print, typeof(X); context = io), false
        end
    elseif known
        "", false
    elseif !isempty(X) && Base._typeinfo_implicit(E)
        "", true
    else
        # a type with no parameters to write prints as its name alone (base/show.jl:969 _show_type), which Base asks for apart
        sprint(print, E; context = io), false
    end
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

@static if VERSION < v"1.14-"
@quarantine pin"julia/base/show.jl:1282 nonnothing_nonmissing_typeinfo" "julia/base/show.jl:1282 nonnothing_nonmissing_typeinfo calls typesplit, which calls Core.apply_type(Union, Any, Any); peel Nothing/Missing directly without apply_type" Base.nonnothing_nonmissing_typeinfo @overlay METHOD_TABLE function Base.nonnothing_nonmissing_typeinfo(io::IO)::Any
    return _peel_nothing_missing(get(io, :typeinfo, Any))
end
else
@quarantine pin"julia/base/show.jl:1282 nonnothing_nonmissing_typeinfo" "julia/base/show.jl:1282 nonnothing_nonmissing_typeinfo calls typesplit, which calls Core.apply_type(Union, Any, Any); peel Nothing/Missing directly without apply_type" Base.nonnothing_nonmissing_typeinfo @overlay METHOD_TABLE function Base.nonnothing_nonmissing_typeinfo(io::IO)::Type
    return _peel_nothing_missing(get(io, :typeinfo, Any))::Type
end
end

# Base's default show of a value, which writes it by its type's name and its fields. Base keeps it to one body for every
# type, reading the type at run time (its inferencebarrier saves compiling one each); a module's has one for each type
# shown, whose fields inference knows
@quarantine pin"julia/base/show.jl:487 show_default" "the value's type is kept, Base's inferencebarrier saves only compile time" Base.show_default @overlay METHOD_TABLE Base.show_default(io::IO, x)::Nothing = Base._show_default(io, x)

@quarantine pin"julia/base/show.jl:489 _show_default" "one body for each type shown, whose fields and bytes inference knows, for Base's one that reads them from the run-time type" Base._show_default @overlay METHOD_TABLE function Base._show_default(io::IO, x::T)::Nothing where {T}
    show(io, T)
    print(io, '(')
    local nf = fieldcount(T)
    if isprimitivetype(T)
        print(io, "0x")
        local bits = Core.bitcast(sizeof(T) == 1 ? UInt8 : sizeof(T) == 2 ? UInt16 : sizeof(T) == 4 ? UInt32 : sizeof(T) == 8 ? UInt64 : UInt128, x)
        for i in (sizeof(T) - 1):-1:0
            print(io, string((bits >> (8i)) % UInt8, base = 16, pad = 2))
        end
    elseif !Base.show_circular(io, x)
        local recur_io = IOContext(io, Pair{Symbol,Any}(:SHOWN_SET, x), Pair{Symbol,Any}(:typeinfo, Any))
        for i in 1:nf
            isdefined(x, i) ? show(recur_io, getfield(x, i)) : print(io, Base.undef_ref_str)
            i < nf && print(io, ", ")
        end
    end
    print(io, ')')
    return nothing
end

# a function by its name, Base's text of it as seen from Main (function_text, src/julia/apply_iterate.jl)
@quarantine pin"julia/base/show.jl:537 show_function" "Base asks the session's modules where the function's name is visible; a module holds the answer from when it was compiled" Base.show_function @overlay METHOD_TABLE function Base.show_function(io::IO, f::F, compact::Bool, fallback::FB)::Any where {F<:Function,FB}
    local name = F.name
    if name.name === name.singletonname
        fallback(io, f)
    elseif compact
        print(io, name.singletonname)
    else
        local text = function_text(f)
        if text === nothing
            fallback(io, f)
        else
            haskey(io, :module) && throw(ArgumentError("WasmTarget prints a function as seen from Main, not from the IOContext's :module"))
            write(io, text)
        end
    end
end

# Base's body, its `:SHOWN_SET => itr` and `:typeinfo => T` pairs made of the type the stream's dictionary keeps them as:
# the pair of a tuple whose length only run time knows is of a type only run time knows
@quarantine pin"julia/base/show.jl:1438 show_delim_array" "Base pairs what it shows with a key, a Pair of the shown value's own type, which a tuple of open length leaves to run time; IOContext keeps the pair's value as Any" Base.show_delim_array @overlay METHOD_TABLE function Base.show_delim_array(io::IO, itr::Tuple, op, delim, cl, delim_one, i1=1, n=typemax(Int))::Any
    print(io, op)
    if !Base.show_circular(io, itr)
        local recur_io = IOContext(io, Pair{Symbol,Any}(:SHOWN_SET, itr))
        local y = iterate(itr)
        local first = true
        local i0 = i1 - 1
        while i1 > 1 && y !== nothing
            y = iterate(itr, y[2])
            i1 -= 1
        end
        if y !== nothing
            local typeinfo = get(io, :typeinfo, Any)
            while true
                local x = y[1]
                y = iterate(itr, y[2])
                show(IOContext(recur_io, Pair{Symbol,Any}(:typeinfo, itr isa typeinfo <: Tuple ? fieldtype(typeinfo, i1 + i0) : typeinfo)), x)
                i1 += 1
                if y === nothing || i1 > n
                    delim_one && first && print(io, delim)
                    break
                end
                first = false
                print(io, delim)
                print(io, ' ')
            end
        end
    end
    return print(io, cl)
end

# a Symbol as an expression shows it, Base's first branch as a method of its own: the other prints any expression
@static if VERSION < v"1.14-"
@quarantine pin"julia/base/show.jl:1875 show_unquoted_quote_expr" "Base tests a value of any type for a Symbol, so inference meets the printer of every expression" Base.show_unquoted_quote_expr @overlay METHOD_TABLE function Base.show_unquoted_quote_expr(io::IO, sym::Symbol, indent::Int, prec::Int, quote_level::Int)::Nothing
    if sym in Base.quoted_syms
        print(io, ":(", sym, ")")
    elseif Base.isidentifier(sym) || (Base._isoperator(sym) && sym !== Symbol("'"))
        print(io, ":", sym)
    else
        print(io, "Symbol(", repr(String(sym)), ")")
    end
    return nothing
end
else
@quarantine pin"julia/base/show.jl:1875 show_unquoted_quote_expr" "Base tests a value of any type for a Symbol, so inference meets the printer of every expression" Base.show_unquoted_quote_expr @overlay METHOD_TABLE function Base.show_unquoted_quote_expr(io::IO, sym::Symbol, indent::Int, quote_level::Int)::Nothing
    if sym in Base.quoted_syms
        print(io, ":(", sym, ")")
    elseif Base.isidentifier(sym) || (Base._isoperator(sym) && sym !== Symbol("'"))
        print(io, ":", sym)
    else
        print(io, "Symbol(", repr(String(sym)), ")")
    end
    return nothing
end
end

@quarantine pin"julia/base/errorshow.jl:192 showerror" "Base slices the arguments, a tuple whose length only run time knows, to walk them; the same walk by position" Base.showerror @overlay METHOD_TABLE function Base.showerror(io::IO, ex::InexactError)::Nothing
    print(io, "InexactError: ", ex.func, '(')
    local args = ex.args::Tuple
    local T = args[1]
    nameof(T) === ex.func || print(io, T, ", ")
    for i in 2:nfields(args)
        show(io, getfield(args, i))
        i < nfields(args) && print(io, ", ")
    end
    print(io, ")")
    return nothing
end

# an intrinsic's name by its number, jl_intrinsic_name's table
@quarantine pin"julia/base/reflection.jl:954 nameof" "Julia's runtime names an intrinsic by its number (jl_intrinsic_name); the same names in the same order" Base.unsafe_string const INTRINSIC_NAMES = Symbol[Symbol(n) for n in Iterators.takewhile(!=("invalid"),
    (Base.unsafe_string(ccall(:jl_intrinsic_name, Ptr{UInt8}, (Int32,), i)) for i in Int32(0):Int32(1000)))]

@quarantine pin"julia/base/reflection.jl:954 nameof" "nameof of an intrinsic reads its name through a C string (jl_intrinsic_name); a module reads the same table" Base.nameof @overlay METHOD_TABLE Base.nameof(f::Core.IntrinsicFunction)::Symbol = INTRINSIC_NAMES[Core.bitcast(Int32, f)+1]

# a function at the REPL's display: its name and how many methods it has, both known when the program is compiled
@quarantine pin"julia/base/show.jl:41 show" "Base counts the methods in the session's method tables and looks the name up in its modules; a module holds both answers" Base.show @overlay METHOD_TABLE function Base.show(io::IO, ::MIME"text/plain", f::F)::Any where {F<:Function}
    get(io, :compact, false)::Bool && return show(io, f)
    local name = F.name.singletonname
    if f isa Core.IntrinsicFunction
        print(io, f)
        print(io, " (intrinsic function #", Core.bitcast(Int32, f), ")")
    elseif f isa Core.Builtin
        print(io, name, " (built-in function)")
    else
        local n = method_count(f)
        local sname = string(name)
        local ns = (function_text(f) !== nothing || '#' in sname) ? sname : string("(::", F, ")")
        print(io, ns, startswith(ns, '@') ? " (macro with " : " (generic function with ", n, n == 1 ? " method)" : " methods)")
    end
    return nothing
end

# functions Base displays as values: the method above stands before Base's own for each of these, so they are here too
@quarantine pin"julia/base/show.jl:61 show" "Base's own method, which the one for any function would hide" Base.show @overlay METHOD_TABLE Base.show(io::IO, ::MIME"text/plain", f::ComposedFunction)::Any = show(io, f)
@quarantine pin"julia/base/show.jl:62 show" "Base's own method, which the one for any function would hide" Base.show @overlay METHOD_TABLE Base.show(io::IO, ::MIME"text/plain", f::Returns)::Nothing = show(io, f)
@quarantine pin"julia/base/show.jl:63 show" "Base's own method, which the one for any function would hide" Base.show @overlay METHOD_TABLE Base.show(io::IO, ::MIME"text/plain", f::Base.Splat)::Nothing = show(io, f)
@quarantine pin"julia/base/broadcast.jl:1395 show" "Base's own method, which the one for any function would hide" Base.show @overlay METHOD_TABLE Base.show(io::IO, ::MIME"text/plain", f::Base.Broadcast.BroadcastFunction)::Nothing = show(io, f)

# a module records no Julia stack frames (its own are the host's, in the host's error): a catch's trace is empty, and an
# error's text has none
@quarantine pin"julia/base/error.jl:133 catch_backtrace" "a module holds no record of Julia's frames" Base.catch_backtrace @overlay METHOD_TABLE Base.catch_backtrace()::Vector{Union{Ptr{Nothing},Base.InterpreterIP}} = Union{Ptr{Nothing},Base.InterpreterIP}[]
@quarantine pin"julia/base/error.jl:119 backtrace" "a module holds no record of Julia's frames" Base.backtrace @overlay METHOD_TABLE Base.backtrace()::Vector{Union{Ptr{Nothing},Base.InterpreterIP}} = Union{Ptr{Nothing},Base.InterpreterIP}[]
# Base reads the exceptions and their backtraces out of one array of any values, the array it then makes the answer in: two, so what the
# type flow finds in the one is not in the other
@quarantine pin"julia/base/error.jl:160 current_exceptions" "the exceptions being handled, read from the task's own stack, each backtrace empty" Base.current_exceptions @overlay METHOD_TABLE function Base.current_exceptions(task::Task = current_task(); backtrace::Bool = true)::Base.ExceptionStack
    local formatted = Any[]
    for slot in Iterators.reverse(jl_get_excstack(task))
        push!(formatted, (exception = slot.value, backtrace = backtrace ? Union{Ptr{Nothing},Base.InterpreterIP}[] : nothing))
    end
    return Base.ExceptionStack(formatted)
end

@quarantine pin"julia/base/errorshow.jl:815 show_backtrace" "a module holds no record of Julia's frames to print" Base.show_backtrace @overlay METHOD_TABLE Base.show_backtrace(io::IO, t::Vector)::Nothing = nothing

# the hints a session's packages register for its errors (register_error_hint) read its modules and method tables, to
# advise on what to write instead; a module's message is the error's own text
@quarantine pin"julia/base/experimental.jl:317 show_error_hints" "hints read the session's modules and method tables, which a compiled module does not hold" Base.Experimental.show_error_hints @overlay METHOD_TABLE Base.Experimental.show_error_hints(io, ex, args...)::Nothing = nothing

# show_convert_error (julia/base/errorshow.jl:241) of the type asked for and the value's own
@quarantine pin"julia/base/errorshow.jl:241 show_convert_error" "Base compares the two types parameter by parameter to color what differs; the text is each type's own" Base.printstyled function _show_convert(io::IO, @nospecialize(T::Type), @nospecialize(given::Type), named::Bool)::Nothing
    local one_line = T isa DataType && (named || given isa DataType && jl_type_text(T, 6) != jl_type_text(given, 6))
    print(io, "Cannot `convert` an object of type ", one_line ? "" : "\n  ")
    printstyled(io, named ? "Type{" : "", given, named ? "}" : ""; color = :light_green)
    print(io, " to an object of type ", one_line ? "" : "\n  ")
    printstyled(io, T; color = :light_red)
    return nothing
end

# Base prints an IdDict's refused key itself; here a key of a plain type is, and any other by its type, since every value a
# failed check may hold would otherwise be given a printer
@quarantine pin"julia/base/errorshow.jl:78 showerror" "the values a failed check may hold are any the program has, whose types alone Base's message names; its one branch that prints the value is an IdDict's refused key" Base.showerror @overlay METHOD_TABLE function Base.showerror(io::IO, ex::TypeError)::Nothing
    print(io, "TypeError: ")
    local got = ex.got
    if ex.expected === Bool
        print(io, "non-boolean (", typeof(got), ") used in boolean context")
    elseif ex.func === :var"dict key"
        got isa Union{Base.BitInteger,Bool,Float64,Float32,Float16,Char,String,Symbol,Nothing,Missing} ? print(io, Base.limitrepr(got)) : print(io, "a value of type ", typeof(got))
        print(io, " is not a valid key for type ", ex.expected)
    else
        print(io, "in ", ex.func)
        local context = ex.context
        if context isa GlobalRef
            print(io, " of global binding `", context.mod, ".", context.name, "`")
        elseif context != ""
            print(io, ex.func === :var"keyword argument" ? " " : ", in ", context isa Symbol ? context : string(context::AbstractString))
        end
        print(io, ", expected ", ex.expected, ", got ")
        if got isa Core.TypeofVararg
            print(io, "Vararg")
        elseif got isa Type
            print(io, "Type{", got, "}")
        else
            print(io, "a value of type ", typeof(got))
        end
    end
    return nothing
end

# the arrays a sum with a number is asked for elementwise
@quarantine pin"julia/base/errorshow.jl:258 showerror" "Base makes this type in the message's body, where a module makes no type" Core.AbstractArray const NumberArray = AbstractArray{<:Number}

# the names and types of a call's keywords, by the arguments' own type
@quarantine pin"julia/base/errorshow.jl:258 showerror" "Base reads the keywords from the parameters of their type, which only run time knows" Base.fieldname function _keyword_types(given::NT)::Vector{Tuple{Symbol,Type}} where {NT<:NamedTuple}
    return Tuple{Symbol,Type}[(fieldname(NT, i), fieldtype(NT, i)) for i in 1:fieldcount(NT)]
end

# the call a MethodError names, as Base writes one of a value and its arguments' types: show_signature_function
# (julia/base/show.jl:2552) of the function, then show_tuple_as_call (:2585) of the types and the keywords
@quarantine pin"julia/base/show.jl:2585 show_tuple_as_call" "Base writes a call from its signature type, whose parameters only run time knows; a module has the function and each argument's type" Base.show_sym function _show_call(io::IO, f, params::Vector{Type}, named::Vector{Bool}, first_arg::Int, kwargs::Vector{Tuple{Symbol,Type}})::Nothing
    if f isa Function && function_text(f) !== nothing
        Base.show_sym(io, ((typeof(f)::DataType).name::Core.TypeName).singletonname::Symbol)
    elseif f isa Type
        print(io, jl_type_text(f, 5))
    else
        print(io, "(::", typeof(f), ")")
    end
    print(io, "(")
    for i in first_arg:length(params)
        print(io, i == first_arg ? "::" : ", ::", named[i] ? "Type{" : "", params[i], named[i] ? "}" : "")
    end
    for (i, (key, T)) in enumerate(kwargs)
        print(io, i == 1 ? "; " : ", ", key, "::", T)
    end
    print(io, ")")
    return nothing
end

# whether nothing can call a value that is no function and no type, Base's test there: by dispatch, so the question is one only of a value
# whose type names it, never of a type value known to be some type and no more
@quarantine pin"julia/base/errorshow.jl:258 showerror" "Base's isempty(methods(f)) of a value, asked of the types that can have none" Base.Function uncallable(::Union{Function,Type})::Bool = false
@quarantine pin"julia/base/runtime_internals.jl:1363 methods" "how many methods a value has, which the program's own table of them says" Core.:(===) function uncallable(f::F)::Bool where {F}
    return method_count(f) === 0
end

# A MethodError's message, Base's up to where it reads the session's method tables. A module holds the methods its program
# calls and no table of them, so the message ends before the closest candidates and the hints, which are advice on
# writing the call, and an ambiguous call reads as one with no method. Whether anything can call the object at all is
# asked when the message is compiled (method_count, src/julia/apply_iterate.jl)
@quarantine pin"julia/base/errorshow.jl:258 showerror" "Base's message reads the session's method tables for its advice, which a compiled module does not hold" Base.showerror @overlay METHOD_TABLE function Base.showerror(io::IO, ex::MethodError)::Nothing
    local is_arg_types = !isa(ex.args, Tuple)
    # each argument's type, typesof's parameters (julia/base/reflection.jl:964) without the tuple type of them
    # (`named`: a type given as the argument, whose parameter is its Type{T})
    local params, named = Type[], Bool[]
    if is_arg_types
        local given = (Base.unwrap_unionall(ex.args::Type)::DataType).parameters
        for i in 1:length(given)
            local p = given[i]
            # `invoke`'s signature may end in a Vararg, which is no type
            push!(params, p isa Type ? p : Any)
            push!(named, false)
        end
    else
        for i in 1:nfields(ex.args::Tuple)
            local x = getfield(ex.args::Tuple, i)
            push!(params, x isa Type ? x : typeof(x))
            push!(named, x isa Type)
        end
    end
    local f = ex.f
    print(io, "MethodError: ")
    local kwargs = Tuple{Symbol,Type}[]
    local first_arg = 1
    if f === Core.kwcall && length(params) >= 2 && !is_arg_types && (ex.args::Tuple)[1] isa NamedTuple
        # a call with keywords, as it was written
        local args = ex.args::Tuple
        f = args[2]
        first_arg = 3
        kwargs = _keyword_types(args[1]::NamedTuple)::Vector{Tuple{Symbol,Type}}
    end
    if f === Base.convert && length(params) == first_arg + 1 && !is_arg_types
        local asked = (ex.args::Tuple)[first_arg]
        if asked isa Type
            _show_convert(io, asked, params[first_arg+1], named[first_arg+1])
        else
            # Base prints the value itself, which would compile a printer for whatever any call was given first
            print(io, "First argument to `convert` must be a Type, got a value of type ", params[first_arg])
        end
    elseif uncallable(f)
        print(io, "objects of type ", typeof(f), " are not callable")
        # the sentences Julia 1.13 adds or words otherwise, here and below
        VERSION < v"1.13-" || print(io, ".\nIn case you did not try calling it explicitly, check if a ", typeof(f),
                                    " has been passed as an argument to a method that expects a callable instead.")
    else
        print(io, is_arg_types ? "no method matching invoke " : "no method matching ")
        print(io, Base.type_limited_string_from_context(io, sprint(_show_call, f, params, named, first_arg, kwargs; context = io)))
    end
    if (f === Base.:+ || f === Base.:-) && length(params) == first_arg + 1 && !is_arg_types
        local left, right = getfield(ex.args::Tuple, first_arg), getfield(ex.args::Tuple, first_arg + 1)
        if (left isa NumberArray && right isa Number) || (left isa Number && right isa NumberArray)
            print(io, "\nFor element-wise ", f === Base.:+ ? "addition" : "subtraction", ", use broadcasting with dot syntax: ",
                  left isa Number ? "scalar" : "array", " .", f === Base.:+ ? "+" : "-", " ", left isa Number ? "array" : "scalar")
        end
    end
    f isa AbstractArray && print(io, VERSION < v"1.13-" ? "\nUse square brackets [] for indexing an Array." :
                                     "\nIn case you're trying to index into the array, use square brackets [] instead of parentheses ().")
    if ex.world == typemax(UInt)
        isempty(kwargs) || print(io, "\nThis method does not support all of the given keyword arguments (and may not support any).")
        print(io, "\nThis error has been manually thrown, explicitly, so the method may exist but be intentionally marked as unimplemented.")
    elseif f isa Function
        local anonymous = VERSION >= v"1.13-" && occursin('#', String(((typeof(f)::DataType).name::Core.TypeName).singletonname::Symbol))
        print(io, anonymous ? "\nThe anonymous function `" : "\nThe function `", f, "` exists, but no method is defined for this combination of argument types.")
    elseif f isa Type
        print(io, "\nThe type `", f, "` exists, but no method is defined for this combination of argument types when trying to construct it.")
    else
        print(io, "\nThe object of type `", typeof(f), "` exists, but no method is defined for this combination of argument types when trying to treat it as a callable object.")
    end
    return nothing
end

# A FieldError's message with the hints Base registers for it, but for the properties a type's own propertynames may add, which
# Base asks its inference for
@quarantine pin"julia/base/errorshow.jl:382 showerror" "Base reads the type's name and fields from the type itself; a module holds their text" Base.showerror @overlay METHOD_TABLE function Base.showerror(io::IO, exc::FieldError)::Nothing
    local (type, field) = (exc.type, exc.field)
    print(io, "FieldError: type ", jl_type_text(type, 9), " has no field `", field, "`")
    if type <: AbstractDict
        print(io, "\nDid you mean to access dict values using key: `:", field, "` ? Consider using indexing syntax ")
        printstyled(io, "dict[:", field, "]"; color = :cyan)
        println(io)
    end
    print(io, jl_type_text(type, 10))
    return nothing
end

# what the terminal can do, Julia's answer where it finds no description of it: a module has no files, so none of the terminal's
@quarantine pin"julia/base/terminfo.jl:289 load_terminfo" "a module has no terminal database, whose absence Base answers so" Base.load_terminfo @consistent_overlay METHOD_TABLE Base.load_terminfo(term::String)::Base.TermInfo = Base.TermInfo()
@quarantine pin"julia/base/terminfo.jl:379 get_have_color" "Base keeps the answer in a global of the session, which a module works out from its own ENV" Base.get_have_color @overlay METHOD_TABLE Base.get_have_color()::Bool = Base.ttyhascolor()
@quarantine pin"julia/base/terminfo.jl:385 get_have_truecolor" "Base keeps the answer in a global of the session, which a module works out from its own ENV" Base.get_have_truecolor @overlay METHOD_TABLE Base.get_have_truecolor()::Bool = Base.ttyhastruecolor()
