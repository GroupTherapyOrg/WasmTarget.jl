module WasmTargetMarkdownExt

using Base.Experimental: @overlay
using Markdown
using WasmTarget: EXT_METHOD_TABLE

# a header's type holds its level, a number counted in the text: the six levels Markdown has, each a type the program names
@overlay EXT_METHOD_TABLE function Markdown.Header(s, level::Int)
    level == 1 && return Markdown.Header{1}(s)
    level == 2 && return Markdown.Header{2}(s)
    level == 3 && return Markdown.Header{3}(s)
    level == 4 && return Markdown.Header{4}(s)
    level == 5 && return Markdown.Header{5}(s)
    level == 6 && return Markdown.Header{6}(s)
    throw(ArgumentError("a header's level is 1 to 6, got $level"))
end

# the best of the four formats a value can be written in, each a type the program names, where Markdown makes it of its text
@overlay EXT_METHOD_TABLE function Markdown.bestmime(val::T) where {T}
    showable(MIME"text/html"(), val) && return MIME"text/html"()
    showable(MIME"image/svg+xml"(), val) && return MIME"image/svg+xml"()
    showable(MIME"image/png"(), val) && return MIME"image/png"()
    showable(MIME"text/plain"(), val) && return MIME"text/plain"()
    error("Cannot render $val to Markdown.")
end

# a table's column widths, as Markdown makes them: the least width and each row's widths, taken together two at a time. Markdown
# puts the least width and the rows in one array of any values; here each keeps its type
@overlay EXT_METHOD_TABLE function Markdown.colwidths(rows; len = length, min = 0)
    local each = convert(Vector{Vector{Int}}, Markdown.mapmap(len, rows))
    isempty(each) && return min
    local widths = max.(min, each[1])
    for k in 2:length(each)
        widths = max.(widths, each[k])
    end
    return widths
end

end
