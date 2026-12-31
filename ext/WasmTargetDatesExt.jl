module WasmTargetDatesExt

using Base.Experimental: @consistent_overlay, @overlay
using Dates
using Dates: AbstractDateToken, CONVERSION_SPECIFIERS, DateFormat, DateLocale, DatePart, Delim, ENGLISH, LOCALES, Locale
using WasmTarget
using WasmTarget: EXT_METHOD_TABLE, bitmix, datatype_hash, immut_field_id, immut_id_, known_constant

# A DateFormat's type holds its text and its tokens' types, and Dates generates code for each. A format whose text is a constant is read
# as the program is compiled, as `dateformat"..."` is read as Julia parses it, and a module holds the code for that format alone.
# What was read is a type, which inference folds whatever its size: the text's name and each token, a letter's
# `Val{(letter, width, fixed)}`, a character's `Val{c}`, a longer text's `Val{(name, length)}`
Base.@assume_effects :foldable function format_read(f::String)::Type
    df = DateFormat(f, ENGLISH)
    read(t::DatePart{c}) where {c} = Val{(c, t.width, t.fixed)}
    read(t::Delim{Char}) = Val{t.d}
    read(t::Delim{String}) = Val{(Symbol(t.d), length(t.d))}
    return Tuple{Val{Symbol(f)},map(read, df.tokens)...}
end
# (it runs in the compiling process alone, over Dates' own DateFormat: a module that came to call it would stop here)
@consistent_overlay EXT_METHOD_TABLE Base.@assume_effects :foldable format_read(f::String)::Type = Base.inferencebarrier(nothing)::Type
@inline function token_read(::Type{Val{X}})::AbstractDateToken where {X}
    X isa Char && return Delim{Char,1}(X)
    return length(X) == 3 ? DatePart{X[1]}(X[2], X[3]) : Delim{String,X[2]}(String(X[1]))
end
@inline function format_made(::Type{T}, locale::DateLocale)::DateFormat where {S,T<:Tuple{Val{S},Vararg{Any}}}
    tokens = ntuple(i -> token_read(fieldtype(T, i + 1)), Val(fieldcount(T) - 1))
    return DateFormat{S,typeof(tokens)}(tokens, locale)
end
@overlay EXT_METHOD_TABLE Base.@constprop :aggressive @inline function Dates.DateFormat(f::AbstractString, locale::DateLocale)
    f isa String && known_constant(f) && return format_made(format_read(f), locale)
    return Base.inferencebarrier(run_time_format(f, locale))::DateFormat
end
@overlay EXT_METHOD_TABLE Base.@constprop :aggressive @inline Dates.DateFormat(f::AbstractString) = DateFormat(f, ENGLISH)
@overlay EXT_METHOD_TABLE Base.@constprop :aggressive @inline Dates.DateFormat(f::AbstractString, locale::AbstractString) = DateFormat(f, LOCALES[locale])

# One token of a format only run time knows: a letter with its width, or the text between two (its letter '\0').
struct Token <: AbstractDateToken
    letter::Char
    width::Int
    fixed::Bool
    text::String
end
# such a format: a type of Dates' own, its tokens in one vector, then its text
const RunTimeFormat = DateFormat{Symbol("a format made at run time"),Tuple{Vector{Token},String}}

const LETTERS = ('y', 'Y', 'm', 'u', 'U', 'e', 'E', 'd', 'H', 'I', 'M', 'S', 's', 'p')
is_letter(c::Char)::Bool = c in LETTERS

# the text between two letters, with the backslash of each escaped character taken off (DateFormat's `replace(…, r"\\(.)" => s"\1")`)
function unescaped(s::String, from::Int, to::Int)::String
    out = IOBuffer()
    i = from
    while i <= to
        c = s[i]
        i = nextind(s, i)
        if c == '\\' && i <= to && s[i] != '\n'
            c = s[i]
            i = nextind(s, i)
        end
        write(out, c)
    end
    return String(take!(out))
end

# Dates.DateFormat's loop over the matches of its regular expression `(?<!\\)([letters])\1*`, without the expression
function run_time_format(f::AbstractString, locale::DateLocale)::RunTimeFormat
    length(CONVERSION_SPECIFIERS) == length(LETTERS) || throw(ArgumentError("a date format made at run time knows Dates' own letters alone"))
    s = String(f)
    tokens = Token[]
    letter, width, from, i = '\0', 0, 1, 1
    while i <= ncodeunits(s)
        c = s[i]
        if is_letter(c) && (i == 1 || codeunit(s, i - 1) != UInt8('\\'))
            text = unescaped(s, from, i - 1)
            letter == '\0' || push!(tokens, Token(letter, width, isempty(text), ""))
            isempty(text) || push!(tokens, Token('\0', length(text), false, text))
            letter, width, from = c, 0, i
            while from <= ncodeunits(s) && s[from] == c
                width += 1
                from += 1
            end
            i = from
        else
            i = nextind(s, i)
        end
    end
    text = unescaped(s, from, ncodeunits(s))
    letter == '\0' || push!(tokens, Token(letter, width, false, ""))
    isempty(text) || push!(tokens, Token('\0', length(text), false, text))
    return RunTimeFormat((tokens, s), locale)
end

# A format's text is in its type, which `show` writes and `==` compares. One made at run time is told from any other by the text it holds
text_of(df::RunTimeFormat)::String = df.tokens[2]
text_of(::DateFormat{S}) where {S} = String(S)
same_format(a::DateFormat, b::DateFormat)::Bool = text_of(a) == text_of(b) && a.locale === b.locale
@overlay EXT_METHOD_TABLE Base.:(==)(a::RunTimeFormat, b::RunTimeFormat) = same_format(a, b)
@overlay EXT_METHOD_TABLE Base.:(==)(a::RunTimeFormat, b::DateFormat) = same_format(a, b)
@overlay EXT_METHOD_TABLE Base.:(==)(a::DateFormat, b::RunTimeFormat) = same_format(a, b)
# Equal ones have one hash, which Base makes from `objectid`: of a format made at run time it is that of the format Dates would have made,
# whose type holds its text and its tokens' types. A constant Dict of formats was laid out by it as the program was compiled.
@overlay EXT_METHOD_TABLE Base.objectid(df::RunTimeFormat) = format_id(df)
const NAMES = map(T -> Base.unwrap_unionall(T).name.hash % UInt64, (DateFormat, Tuple, Delim))      # (a signed word, negative on some machines)
# a type's hash from its name's and its parameters' (julia/src/jltypes.c typekey_hash): from 3, each parameter mixed in, then the name
with_parameter(h::UInt32, p::UInt32)::UInt32 = bitmix(UInt64(p), UInt64(h)) % UInt32
type_hash(name::Int, h::UInt32)::UInt32 = (t = bitmix(~NAMES[name], UInt64(h)) % UInt32; t == 0 ? UInt32(1) : t)
function format_id(df::RunTimeFormat)::UInt64
    tokens = df.tokens[1]
    types, id = UInt32(3), UInt64(0)                         # the tuple of the tokens: its type's parameters, its fields' ids in turn (builtins.c immut_id_)
    for t in tokens
        type, own = token_id(t)
        types, id = with_parameter(types, type), bitmix(id, own)
    end
    isempty(tokens) && (id = ~UInt64(0))
    length(tokens) == 1 && is_character(tokens[1]) && (id = token_id(tokens[1])[2])      # (a tuple without a gap: its bytes)
    type = type_hash(1, with_parameter(with_parameter(UInt32(3), objectid(Symbol(text_of(df))) % UInt32), type_hash(2, types)))
    return bitmix(bitmix(UInt64(type), id), immut_field_id(df, Val(2)))
end
is_character(t::Token)::Bool = t.letter == '\0' && t.width == 1
function token_id(t::Token)::Tuple{UInt32,UInt64}
    if t.letter == '\0'
        t.width == 1 && return datatype_hash(Delim{Char,1}) % UInt32, immut_id_(Delim{Char,1}(first(t.text)), UInt64(0))
        type = type_hash(3, with_parameter(with_parameter(UInt32(3), datatype_hash(String) % UInt32), objectid(t.width) % UInt32))
        return type, immut_id_(Delim{String,2}(t.text), UInt64(0))
    end
    ids(p) = (datatype_hash(typeof(p)) % UInt32, immut_id_(p, UInt64(0)))
    return t.letter == 'p' ? ids(DatePart{'p'}(t.width, t.fixed)) : with_part(ids, t)
end
@overlay EXT_METHOD_TABLE Base.show(io::IO, df::RunTimeFormat) = print(io, "dateformat\"", text_of(df), '"')

# `with(part)` for the token Dates has for a letter
@inline function with_part(with::W, t::Token) where {W}
    c, w, x = t.letter, t.width, t.fixed
    c == 'y' && return with(DatePart{'y'}(w, x))
    c == 'Y' && return with(DatePart{'Y'}(w, x))
    c == 'm' && return with(DatePart{'m'}(w, x))
    c == 'u' && return with(DatePart{'u'}(w, x))
    c == 'U' && return with(DatePart{'U'}(w, x))
    c == 'e' && return with(DatePart{'e'}(w, x))
    c == 'E' && return with(DatePart{'E'}(w, x))
    c == 'd' && return with(DatePart{'d'}(w, x))
    c == 'H' && return with(DatePart{'H'}(w, x))
    c == 'I' && return with(DatePart{'I'}(w, x))
    c == 'M' && return with(DatePart{'M'}(w, x))
    c == 'S' && return with(DatePart{'S'}(w, x))
    return with(DatePart{'s'}(w, x))
end

@overlay EXT_METHOD_TABLE function Dates.format(io::IO, dt::TimeType, fmt::RunTimeFormat)
    for t in fmt.tokens[1]
        if t.letter == '\0'
            print(io, t.text)
        elseif t.letter == 'p'
            Dates.format(io, DatePart{'p'}(t.width, t.fixed), dt, fmt.locale)
        else
            with_part(part -> (Dates.format(io, part, dt, fmt.locale); nothing), t)
        end
    end
    return nothing
end

@overlay EXT_METHOD_TABLE function Base.show(io::IO, t::Token)
    print(io, t.letter == '\0' ? "Delim(" : "DatePart(")
    if t.letter == '\0'
        for c in t.text
            is_letter(c) && print(io, '\\')
            print(io, c)
        end
    else
        for _ in 1:t.width
            print(io, t.letter)
        end
    end
    return print(io, ")")
end

# the values a text gives a format's letters, each letter's in its period's place (Dates.tryparsenext_core), the rest their defaults
# (`met` is called with each letter and its value, in the text's order)
function run_time_values(str::AbstractString, pos::Int, len::Int, df::RunTimeFormat, raise::Bool, met::F = (c, v) -> nothing)::Union{Nothing,Tuple{NTuple{7,Int64},Dates.AMPM,Int}} where {F}
    year, month, day, hour, minute, second, milli = Int64(1), Int64(1), Int64(1), Int64(0), Int64(0), Int64(0), Int64(0)
    half = Dates.TWENTYFOURHOUR
    tokens = df.tokens[1]
    for t in tokens
        pos > len && break
        c = t.letter
        if c == '\0' || c == 'p'
            next = c == 'p' ? Dates.tryparsenext(DatePart{'p'}(t.width, t.fixed), str, pos, len) : text_here(t.text, str, pos, len)
            if next === nothing
                raise && throw(ArgumentError("Unable to parse date time. Expected directive $t at char $pos"))
                return nothing
            end
            if c == 'p'
                half = next[1]::Dates.AMPM
                met(c, half)
            end
            pos = next[2]
            continue
        end
        found = with_part(part -> number(Dates.tryparsenext(part, str, pos, len, df.locale)), t)
        if found === nothing
            raise && throw(ArgumentError("Unable to parse date time. Expected directive $t at char $pos"))
            return nothing
        end
        v, pos = found
        met(c, v)
        c in ('y', 'Y') ? (year = v) : c in ('m', 'u', 'U') ? (month = v) : c == 'd' ? (day = v) : c in ('H', 'I') ? (hour = v) :
            c == 'M' ? (minute = v) : c == 'S' ? (second = v) : c == 's' ? (milli = v) : nothing
    end
    if pos <= len
        raise && throw(ArgumentError("Found extra characters at the end of date time string"))
        return nothing
    end
    return (year, month, day, hour, minute, second, milli), half, pos
end
@overlay EXT_METHOD_TABLE function Dates.parse_components(str::AbstractString, df::RunTimeFormat)
    parts = Any[]
    run_time_values(str, firstindex(str), lastindex(str), df, true, (c, v) -> (push!(parts, part_of(c, v)); nothing))
    return parts
end
part_of(::Char, half::Dates.AMPM) = half
part_of(c::Char, v::Int64) = c in ('y', 'Y') ? Year(v) : c in ('m', 'u', 'U') ? Month(v) : c == 'd' ? Day(v) : c in ('H', 'I') ? Hour(v) : c == 'M' ? Minute(v) :
    c == 'S' ? Second(v) : c == 's' ? Millisecond(v) : throw(MethodError(Dates.DayOfWeekToken, (v,)))
number(::Nothing)::Nothing = nothing
number(x::Tuple{Integer,Int})::Tuple{Int64,Int} = (Int64(x[1]), x[2])
function text_here(text::String, str::AbstractString, pos::Int, len::Int)::Union{Nothing,Tuple{Bool,Int}}
    for c in text
        pos > len && return nothing
        d, pos = iterate(str, pos)::Tuple{Char,Int}
        c == d || return nothing
    end
    return true, pos
end
# `parse` of a DateTime in the ISO format is a reader of its own, which takes no more digits than the format has: Julia chooses it by the
# format's type, which one made at run time has not
@overlay EXT_METHOD_TABLE function Base.parse(::Type{DateTime}, s::AbstractString, df::RunTimeFormat)
    text_of(df) == "yyyy-mm-dd\\THH:MM:SS.s" && return parse(DateTime, s, ISODateTimeFormat)
    return invoke(parse, Tuple{Type{DateTime},AbstractString,DateFormat}, DateTime, s, df)
end
@overlay EXT_METHOD_TABLE function Dates.tryparsenext_internal(::Type{Date}, str::AbstractString, pos::Int, len::Int, df::RunTimeFormat, raise::Bool)
    got = run_time_values(str, pos, len, df, raise)
    got === nothing && return nothing
    v, _, pos = got
    return (v[1], v[2], v[3]), pos
end
@overlay EXT_METHOD_TABLE function Dates.tryparsenext_internal(::Type{DateTime}, str::AbstractString, pos::Int, len::Int, df::RunTimeFormat, raise::Bool)
    got = run_time_values(str, pos, len, df, raise)
    got === nothing && return nothing
    v, half, pos = got
    return (v[1], v[2], v[3], v[4], v[5], v[6], v[7], half), pos
end
@overlay EXT_METHOD_TABLE function Dates.tryparsenext_internal(::Type{Time}, str::AbstractString, pos::Int, len::Int, df::RunTimeFormat, raise::Bool)
    got = run_time_values(str, pos, len, df, raise)
    got === nothing && return nothing
    v, half, pos = got
    return (v[4], v[5], v[6], v[7], Int64(0), Int64(0), half), pos
end

# the calls that take a format's text
the_locale(locale::DateLocale)::DateLocale = locale
the_locale(locale::AbstractString)::DateLocale = LOCALES[locale]
@overlay EXT_METHOD_TABLE Base.@constprop :aggressive function Dates.format(dt::TimeType, f::AbstractString; locale::Locale = ENGLISH)
    known_constant(f) && return Dates.format(dt, DateFormat(f, the_locale(locale)))
    return Dates.format(dt, run_time_format(f, the_locale(locale)))
end
for T in (:DateTime, :Date, :Time)
    @eval @overlay EXT_METHOD_TABLE Base.@constprop :aggressive function Dates.$T(d::AbstractString, format::AbstractString; locale::Locale = ENGLISH)
        known_constant(format) && return parse($T, d, DateFormat(format, the_locale(locale)))
        return parse($T, d, run_time_format(format, the_locale(locale)))
    end
end

end # module
