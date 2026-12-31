module WasmTargetStyledStringsExt

using Base.Experimental: @overlay
using StyledStrings
using WasmTarget
using StyledStrings: Face, SimpleColor
using StyledStrings.StyledMarkup: State, styerr!, isnextchar, skipwhitespace!, read_while!, AnnotatedString,
    VALID_WEIGHTS, VALID_SLANTS, VALID_UNDERLINE_STYLES, VALID_FACE_ATTRS, LIKELY_FUTURE_FACE_ATTRS

# StyledStrings reads the user's own faces from a file of the depot before the first styled text. A module has no
# files, so its faces are those the package and the program define, and the colors the program's ENV names.
@static if VERSION < v"1.14-"
@overlay WasmTarget.EXT_METHOD_TABLE function StyledStrings.load_customisations!(; force::Bool = false)
    !force && StyledStrings.HAVE_LOADED_CUSTOMISATIONS[] && return nothing
    StyledStrings.Legacy.load_env_colors!()
    StyledStrings.HAVE_LOADED_CUSTOMISATIONS[] = true
    return nothing
end
else
# (whether they were read is a global of its own there)
@overlay WasmTarget.EXT_METHOD_TABLE function StyledStrings.load_customisations!(; force::Bool = false)
    !force && StyledStrings.HAVE_LOADED_CUSTOMISATIONS && return nothing
    StyledStrings.Legacy.load_env_colors!()
    setglobal!(StyledStrings, :HAVE_LOADED_CUSTOMISATIONS, true)
    return nothing
end
end

# A reader at the start of a text (styledmarkup.jl:100), the type of its errors named here, where StyledStrings writes it in the
# call: a type with a `<:` of its own is made as Julia's code runs, and nothing made of it has a type inference knows
const Fault = NamedTuple{(:message, :position, :hint), Tuple{AnnotatedString{String}, <:Union{Int, Nothing}, String}}
const Style = Union{Symbol, Expr, Tuple{Symbol, Any}}
@overlay WasmTarget.EXT_METHOD_TABLE State(content::AbstractString, mod::Union{Module, Nothing} = nothing) =
    State(content, Vector{UInt8}(content), Iterators.Stateful(pairs(content)), mod, Any[], Vector{Tuple{Int, Int, Style}}[],
          Tuple{UnitRange{Int}, Style}[], 0, 1, false, 0, Fault[])

# Whether a text is being read by the macro, `styled"..."`, which runs as the program compiles: a module never does, and without this its
# program would hold Julia's parser, for the expressions a macro's text may hold
@overlay WasmTarget.EXT_METHOD_TABLE StyledStrings.StyledMarkup.ismacro(state::State) = false

# The face a styled text writes in its own parentheses, `{(foreground=red, weight=bold):text}`. StyledStrings gathers its
# attributes as pairs and splats them as keywords, so their names are data and the keywords' type is one only the text knows.
# Here each attribute is held by its name, and the Face made of them as its keyword constructor makes it (faces.jl:138). The rest is
# StyledStrings' own reader (styledmarkup.jl:486), without its branches for the macro, which runs as the program compiles. It reads a
# quoted font name and a height with Julia's whole parser; here each is read as the literal it is, and anything else there is an error.
readword!(state::State, lastchar::Char) = read_while!(c -> 'a' <= c <= 'z', state.s, lastchar)
readsymbol!(state::State, lastchar::Char) = read_while!(∉((' ', '\t', '\n', '\r', ',', ')')), state.s, lastchar)

function parsecolor(color::String)::Union{Nothing,SimpleColor}
    color == "nothing" && return nothing
    startswith(color, '#') && length(color) == 7 && return tryparse(SimpleColor, color)
    startswith(color, "0x") && length(color) == 8 && return tryparse(SimpleColor, '#' * color[3:end])
    return SimpleColor(Symbol(color))
end

function nextnonwhitespace!(state::State, lastchar::Char)::Char
    lastchar in (' ', '\t', '\n', '\r') || return lastchar
    skipwhitespace!(state)
    return last(popfirst!(state.s))
end

const Underline = Union{Nothing,Bool,SimpleColor,Tuple{Nothing,Symbol},Tuple{SimpleColor,Symbol}}

function read_underline!(state::State, lastchar::Char)::Tuple{Underline,Char}
    if !isnextchar(state, '(')
        local word, after = readsymbol!(state, lastchar)
        word in ("", "nothing") && return nothing, after
        word == "true" && return true, after
        word == "false" && return false, after
        word in VALID_UNDERLINE_STYLES && return (nothing, Symbol(word)), after
        return parsecolor(word), after
    end
    local ustart = first(popfirst!(state.s))
    skipwhitespace!(state)
    local ucolor::Union{Nothing,SimpleColor} = nothing
    if isnextchar(state, ',')
        lastchar = last(popfirst!(state.s))
    else
        local color, after_color = readsymbol!(state, lastchar)
        lastchar = after_color
        ucolor = parsecolor(color)
    end
    lastchar = nextnonwhitespace!(state, lastchar)
    local ustyle = :straight
    local malformed() = styerr!(state, "Malformed underline value, should be (<color>, <style>)",
                                -first(something(peek(state.s), (ustart + 2, '.'))) + ustart - 1)
    if !isempty(state.s) && lastchar == ','
        skipwhitespace!(state)
        local style, after_style = readword!(state, lastchar)
        lastchar = after_style
        if style ∉ VALID_UNDERLINE_STYLES
            local valid_options = join(VALID_UNDERLINE_STYLES, ", ", ", or ")
            styerr!(state, AnnotatedString("Invalid underline style '$style' (should be $valid_options)",
                                           [(26:25+ncodeunits(style), :face, :warning)
                                            (28+ncodeunits(style):39+ncodeunits(style)+ncodeunits(valid_options), :face, :light)]),
                    -length(style) - 3)
        end
        ustyle = Symbol(style)
        lastchar = nextnonwhitespace!(state, lastchar)
        if lastchar == ')'
            lastchar = last(popfirst!(state.s))
        else
            malformed()
        end
    else
        malformed()
    end
    return ucolor === nothing ? (nothing, ustyle) : (ucolor, ustyle), lastchar
end

function read_inherit!(state::State, lastchar::Char)::Tuple{Vector{Symbol},Char}
    local inherit = Symbol[]
    if isnextchar(state, ':')
        popfirst!(state.s)
        local facename, after = readsymbol!(state, lastchar)
        push!(inherit, Symbol(facename))
        return inherit, after
    elseif !isnextchar(state, '[')
        local facename, after = read_while!(∉((',', ']', ')')), state.s, lastchar)
        push!(inherit, Symbol(rstrip(facename)))
        return inherit, after
    end
    popfirst!(state.s)
    while true
        skipwhitespace!(state)
        local nextchar = last(peek(state.s))
        if nextchar == ':'
            popfirst!(state.s)
        elseif nextchar == ']'
            popfirst!(state.s)
            return inherit, last(popfirst!(state.s))
        end
        local facename, after = read_while!(∉((',', ']', ')')), state.s, lastchar)
        lastchar = after
        push!(inherit, Symbol(rstrip(facename)))
        lastchar == ',' || return inherit, lastchar
    end
end

function read_quoted!(state::State)::String
    popfirst!(state.s)
    local held = Char[]
    while !isempty(state.s)
        local c = last(popfirst!(state.s))
        c == '"' && return unescape_string(String(held))
        c == '$' && throw(ArgumentError("a font's name in a styled text read as the program runs holds no interpolation"))
        push!(held, c)
        c == '\\' && !isempty(state.s) && push!(held, last(popfirst!(state.s)))
    end
    throw(ArgumentError("a font's name in a styled text has no closing quote"))
end

function read_height!(state::State)::Union{Int,Float64}
    local held = Char[]
    while !isempty(state.s)
        local c = last(peek(state.s))
        isletter(c) || isdigit(c) || c in ('.', '_') || c in ('+', '-') && !isempty(held) && last(held) in ('e', 'E') || break
        push!(held, last(popfirst!(state.s)))
    end
    local digits = replace(String(held), '_' => "")
    all(isdigit, digits) && return parse(Int, digits)
    local height = startswith(digits, "0x") ? nothing : tryparse(Float64, digits)
    height === nothing && throw(ArgumentError("a height in a styled text is an Int or a Float64, got $digits"))
    return height
end

function invalid_option!(state::State, what::String, at::Int, given::String, valid)
    local valid_options = join(valid, ", ", ", or ")
    styerr!(state, AnnotatedString("Invalid $what '$given' (should be $valid_options)",
                                   [(at:at-1+ncodeunits(given), :face, :warning),
                                    (at+2+ncodeunits(given):at+13+ncodeunits(given)+ncodeunits(valid_options), :face, :light)]), -3)
end

@overlay WasmTarget.EXT_METHOD_TABLE function StyledStrings.StyledMarkup.read_inlineface!(state::State, i::Int, char::Char, newstyles)
    popfirst!(state.s)
    local lastchar = '('
    skipwhitespace!(state)
    if isnextchar(state, ')')
        popfirst!(state.s)
        return
    end
    local keys = Symbol[]
    local font::Union{Nothing,String} = nothing
    local height::Union{Nothing,Int,Float64} = nothing
    local weight::Union{Nothing,Symbol} = nothing
    local slant::Union{Nothing,Symbol} = nothing
    local foreground::Union{Nothing,SimpleColor} = nothing
    local background::Union{Nothing,SimpleColor} = nothing
    local underline::Underline = nothing
    local strikethrough::Union{Nothing,Bool} = nothing
    local inverse::Union{Nothing,Bool} = nothing
    local inherit = Symbol[]
    while !isempty(state.s) && lastchar != ')'
        skipwhitespace!(state)
        local str_key, after = readword!(state, lastchar)
        lastchar = after
        isempty(str_key) && lastchar == ')' && break
        local key = Symbol(str_key)
        if lastchar != '='
            skipwhitespace!(state)
            if isempty(state.s) || last(peek(state.s)) != '='
                styerr!(state, "Keyword argument has no value", -3)
                break
            end
            popfirst!(state.s)
        end
        skipwhitespace!(state)
        isempty(state.s) && break
        key == :fg && (key = :foreground)
        key == :bg && (key = :background)
        # the first of a repeated attribute is the one kept
        local fresh = key ∉ keys
        if key == :font
            if isnextchar(state, '"')
                local quoted = read_quoted!(state)
                fresh && (font = quoted)
            else
                local name, after_name = read_while!(∉((',', ')')), state.s, lastchar)
                lastchar = after_name
                fresh && (font = name)
            end
        elseif key == :height
            if isnextchar(state, ('.', '0':'9'...))
                local num = read_height!(state)
                lastchar = last(popfirst!(state.s))
                fresh && (height = num)
            else
                local invalid, after_height = readsymbol!(state, lastchar)
                lastchar = after_height
                styerr!(state, AnnotatedString("Invalid height '$invalid', should be a natural number or positive float",
                                               [(17:16+ncodeunits(invalid), :face, :warning)]), -3)
            end
        elseif key == :weight || key == :slant
            local option, after_option = readword!(state, lastchar)
            lastchar = after_option
            if key == :weight
                option in VALID_WEIGHTS || invalid_option!(state, "weight", 17, option, VALID_WEIGHTS)
                fresh && (weight = Symbol(option))
            else
                option in VALID_SLANTS || invalid_option!(state, "slant", 16, option, VALID_SLANTS)
                fresh && (slant = Symbol(option))
            end
        elseif key == :foreground || key == :background
            local color, after_color = readsymbol!(state, lastchar)
            lastchar = after_color
            fresh && (key == :foreground ? (foreground = parsecolor(color)) : (background = parsecolor(color)))
        elseif key == :strikethrough || key == :inverse
            local word, after_flag = readword!(state, lastchar)
            lastchar = after_flag
            local flag = word == "true" ? true : word == "false" ? false : nothing
            fresh && (key == :strikethrough ? (strikethrough = flag) : (inverse = flag))
        elseif key == :underline
            local line, after_line = read_underline!(state, lastchar)
            lastchar = after_line
            fresh && (underline = line)
        elseif key == :inherit
            local names, after_names = read_inherit!(state, lastchar)
            lastchar = after_names
            fresh && (inherit = names)
        elseif key ∉ LIKELY_FUTURE_FACE_ATTRS
            styerr!(state, AnnotatedString("Uses unrecognised face key '$key'. Recognised keys are: $(join(VALID_FACE_ATTRS, ", ", ", and "))",
                                           [(29:28+ncodeunits(String(key)), :face, :warning)]), -length(str_key) - 2)
        end
        if fresh
            push!(keys, key)
        else
            styerr!(state, AnnotatedString("Contains repeated face key '$key'", [(29:28+ncodeunits(String(key)), :face, :warning)]),
                    -length(str_key) - 2)
        end
        isempty(state.s) && styerr!(state, "Incomplete inline face declaration", -1)
        skipwhitespace!(state)
        if lastchar ∉ (',', ')')
            isnextchar(state, (',', ')')) || break
            lastchar = last(popfirst!(state.s))
        end
    end
    push!(newstyles, (i, i + state.offset + 1,
                      (:face, Face(font, height, weight, slant, foreground, background, underline, strikethrough, inverse, inherit))))
end

end
