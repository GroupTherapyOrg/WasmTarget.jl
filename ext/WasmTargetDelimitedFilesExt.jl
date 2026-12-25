module WasmTargetDelimitedFilesExt

using Base.Experimental: @overlay
using DelimitedFiles
using DelimitedFiles: DLMOffsets, DLMStore, dlm_parse, invalid_dlm, offs_chunk_size, result, store_cell
using WasmTarget: EXT_METHOD_TABLE

# readdlm holds its options in a Dict and the elements' type in a variable, which a TypeError caught along the way changes to `Any`, the
# one type it is ever changed to. Here the options are fields and the element type a type parameter, as is whether the table has a
# header, which makes the answer a pair; the parser and the cells are DelimitedFiles' own.
struct Options
    header::Bool
    quotes::Bool
    comments::Bool
    comment_char::Char
    dims::Union{Nothing,NTuple{2,Int}}
    skipstart::Int
    skipblanks::Bool
end
@inline function options(; header::Bool = false, has_header::Bool = header, use_mmap::Bool = false, quotes::Bool = true, comments::Bool = false,
                 comment_char::Char = '#', dims::Union{Nothing,NTuple{2,Integer}} = nothing, skipstart::Integer = 0, skipblanks::Bool = true)
    skipstart >= 0 || throw(ArgumentError("skipstart must be ≥ 0, got $skipstart"))
    return Options(header | has_header, quotes, comments, comment_char, dims === nothing ? nothing : (Int(dims[1]), Int(dims[2])), Int(skipstart), skipblanks)
end

is_retry(ex)::Bool = ex isa TypeError && ex.func === :store_cell

# what stopped the parser or a cell, as DelimitedFiles words it; an error of another kind than these goes on as it is
function stopped(ex, row::Int, col::Int, after::String)
    ex isa ErrorException && error("at row $row, column $col : ", ex, after)
    ex isa ArgumentError && error("at row $row, column $col : ", ex, after)
    ex isa BoundsError && error("at row $row, column $col : BoundsError", after)
    rethrow()
end

# DelimitedFiles' own dlm_parse but for its last lines, which print whatever error stopped it
@overlay EXT_METHOD_TABLE function DelimitedFiles.dlm_parse(dbuff::String, eol::D, dlm::D, qchar::D, cchar::D,
                   ign_adj_dlm::Bool, allow_quote::Bool, allow_comments::Bool,
                   skipstart::Int, skipblanks::Bool, dh::DelimitedFiles.DLMHandler) where D
    ncols = nrows = col = 0
    is_default_dlm = (dlm == invalid_dlm(D))
    error_str = ""
    # 0: begin field, 1: quoted field, 2: unquoted field,
    # 3: second quote (could either be end of field or escape character),
    # 4: comment, 5: skipstart
    state = (skipstart > 0) ? 5 : 0
    is_eol = is_dlm = is_cr = is_quote = is_comment = expct_col = false
    idx = 1
    try
        slen = sizeof(dbuff)
        col_start_idx = 1
        was_cr = false
        while idx <= slen
            val,idx = iterate(dbuff, idx)
            if (is_eol = (Char(val) == Char(eol)))
                is_dlm = is_comment = is_cr = is_quote = false
            elseif (is_dlm = (is_default_dlm ? isspace(Char(val)) : (Char(val) == Char(dlm))))
                is_comment = is_cr = is_quote = false
            elseif (is_quote = (Char(val) == Char(qchar)))
                is_comment = is_cr = false
            elseif (is_comment = (Char(val) == Char(cchar)))
                is_cr = false
            else
                is_cr = (Char(eol) == '\n') && (Char(val) == '\r')
            end

            if 2 == state   # unquoted field
                if is_dlm
                    state = 0
                    col += 1
                    store_cell(dh, nrows+1, col, false, col_start_idx, idx-2)
                    col_start_idx = idx
                    !ign_adj_dlm && (expct_col = true)
                elseif is_eol
                    nrows += 1
                    col += 1
                    store_cell(dh, nrows, col, false, col_start_idx, idx - (was_cr ? 3 : 2))
                    col_start_idx = idx
                    ncols = max(ncols, col)
                    col = 0
                    state = 0
                elseif (is_comment && allow_comments)
                    nrows += 1
                    col += 1
                    store_cell(dh, nrows, col, false, col_start_idx, idx - 2)
                    ncols = max(ncols, col)
                    col = 0
                    state = 4
                end
            elseif 1 == state   # quoted field
                is_quote && (state = 3)
            elseif 4 == state   # comment line
                if is_eol
                    col_start_idx = idx
                    state = 0
                end
            elseif 0 == state   # begin field
                if is_quote
                    state = (allow_quote && !was_cr) ? 1 : 2
                    expct_col = false
                elseif is_dlm
                    if !ign_adj_dlm
                        expct_col = true
                        col += 1
                        store_cell(dh, nrows+1, col, false, col_start_idx, idx-2)
                    end
                    col_start_idx = idx
                elseif is_eol
                    if (col > 0) || !skipblanks
                        nrows += 1
                        if expct_col
                            col += 1
                            store_cell(dh, nrows, col, false, col_start_idx, idx - (was_cr ? 3 : 2))
                        end
                        ncols = max(ncols, col)
                        col = 0
                    end
                    col_start_idx = idx
                    expct_col = false
                elseif is_comment && allow_comments
                    if col > 0
                        nrows += 1
                        if expct_col
                            col += 1
                            store_cell(dh, nrows, col, false, col_start_idx, idx - 2)
                        end
                        ncols = max(ncols, col)
                        col = 0
                    end
                    expct_col = false
                    state = 4
                elseif !is_cr
                    state = 2
                    expct_col = false
                end
            elseif 3 == state   # second quote
                if is_quote && !was_cr
                    state = 1
                elseif is_dlm && !was_cr
                    state = 0
                    col += 1
                    store_cell(dh, nrows+1, col, true, col_start_idx, idx-2)
                    col_start_idx = idx
                    !ign_adj_dlm && (expct_col = true)
                elseif is_eol
                    nrows += 1
                    col += 1
                    store_cell(dh, nrows, col, true, col_start_idx, idx - (was_cr ? 3 : 2))
                    col_start_idx = idx
                    ncols = max(ncols, col)
                    col = 0
                    state = 0
                elseif is_comment && allow_comments && !was_cr
                    nrows += 1
                    col += 1
                    store_cell(dh, nrows, col, true, col_start_idx, idx - 2)
                    ncols = max(ncols, col)
                    col = 0
                    state = 4
                elseif (is_cr && was_cr) || !is_cr
                    error_str = escape_string("unexpected character '$(Char(val))' after quoted field at row $(nrows+1) column $(col+1)")
                    break
                end
            elseif 5 == state # skip start
                if is_eol
                    col_start_idx = idx
                    skipstart -= 1
                    (0 == skipstart) && (state = 0)
                end
            end
            was_cr = is_cr
        end

        if isempty(error_str)
            if 1 == state       # quoted field
                error_str = "truncated column at row $(nrows+1) column $(col+1)"
            elseif (2 == state) || (3 == state) || ((0 == state) && is_dlm)   # unquoted field, second quote, or begin field with last character as delimiter
                col += 1
                nrows += 1
                store_cell(dh, nrows, col, (3 == state), col_start_idx, idx-1)
                ncols = max(ncols, col)
            end
        end
    catch ex
        is_retry(ex) && rethrow()
        stopped(ex, nrows + 1, col, ")")
    end
    !isempty(error_str) && error(error_str)

    return (nrows, ncols)
end

function parsed(sbuff::String, dlm::Char, eol::Char, o::Options, handler)::NTuple{2,Int}
    return dlm_parse(sbuff, eol, dlm, '"', o.comment_char, dlm == invalid_dlm(Char), o.quotes, o.comments, o.skipstart, o.skipblanks, handler)
end

# the cells, and the header's beside them where the table has one
answer(::Val{false}, store::DLMStore{T}) where {T} = (result(store); store.data)
answer(::Val{true}, store::DLMStore{T}) where {T} = (result(store); (store.data, store.hdr))

# DelimitedFiles' dlm_fill, its cells read from the places the parser found
function filled(::Type{T}, h::Val{H}, places::Vector{Vector{Int}}, dims::NTuple{2,Int}, o::Options, sbuff::String, auto::Bool, eol::Char) where {T,H}
    row = col = 0
    try
        store = DLMStore(T, dims, H, sbuff, auto, eol)
        for offsets in places, k in 1:5:length(offsets)
            row, col = offsets[k], offsets[k+1]
            store_cell(store, row, col, offsets[k+2] != 0, offsets[k+3], offsets[k+4])
        end
        return answer(h, store)
    catch ex
        is_retry(ex) && return nothing
        stopped(ex, row, col, "")
    end
end

# the table by one pass of the parser, its size known
function placed(::Type{T}, h::Val{H}, sbuff::String, dlm::Char, eol::Char, auto::Bool, dims::NTuple{2,Int}, o::Options) where {T,H}
    store = DLMStore(T, dims, H, sbuff, auto, eol)
    try
        parsed(sbuff, dlm, eol, o, store)
        return answer(h, store)
    catch ex
        is_retry(ex) || rethrow()
        return nothing
    end
end

function table(::Type{T}, h::Val, sbuff::String, dlm::Char, eol::Char, auto::Bool, o::Options) where {T}
    dims = o.dims
    if dims === nothing
        offsets = DLMOffsets(sbuff)
        dims = parsed(sbuff, dlm, eol, o, offsets)
        places = result(offsets)
        if !isempty(places)
            found = filled(T, h, places, dims, o, sbuff, auto, eol)
            found === nothing || return found
            return something(filled(Any, h, places, dims, o, sbuff, auto, eol))
        end
    end
    found = placed(T, h, sbuff, dlm, eol, auto, dims, o)
    found === nothing || return found
    return something(placed(Any, h, sbuff, dlm, eol, auto, dims, o))
end

@inline function read_table(::Type{T}, text::String, dlm::Char, eol::Char, auto::Bool, o::Options) where {T}
    return o.header ? table(T, Val(true), text, dlm, eol, auto, o) : table(T, Val(false), text, dlm, eol, auto, o)
end
@overlay EXT_METHOD_TABLE @inline function DelimitedFiles.readdlm_auto(input::IO, dlm::AbstractChar, ::Type{T}, eol::AbstractChar, auto::Bool; opts...) where {T}
    return read_table(T, read(input, String), Char(dlm), Char(eol), auto, options(; opts...))
end
@overlay EXT_METHOD_TABLE @inline function DelimitedFiles.readdlm_auto(input::Vector{UInt8}, dlm::AbstractChar, ::Type{T}, eol::AbstractChar, auto::Bool; opts...) where {T}
    return read_table(T, String(copy(input)), Char(dlm), Char(eol), auto, options(; opts...))
end

# the two foreign calls of a cell: memchr's search of its text for a byte, and libjulia's reading of a number, which
# tryparse_internal of a Float64 is
@overlay EXT_METHOD_TABLE DelimitedFiles._chrinstr(text::String, c::UInt8, from::Int, to::Int)::Bool = any(i -> codeunit(text, i) == c, from:to)
@overlay EXT_METHOD_TABLE function DelimitedFiles.colval(text::String, from::Int, to::Int, cells::Matrix{Any}, row::Int, col::Int)::Bool
    if to >= from
        whole = Base.tryparse_internal(Int, text, from, to, 0, false)
        whole === nothing || (cells[row, col] = whole; return false)
        truth = Base.tryparse_internal(Bool, text, from, to, 0, false)
        truth === nothing || (cells[row, col] = truth; return false)
        number = Base.tryparse_internal(Float64, text, from, to, false)
        number === nothing || (cells[row, col] = number; return false)
    end
    cells[row, col] = SubString(text, from, to)
    return false
end

# the element type a type parameter from the first call on
@overlay EXT_METHOD_TABLE @inline function DelimitedFiles.readdlm(input, dlm::AbstractChar, ::Type{T}, eol::AbstractChar; opts...) where {T}
    return DelimitedFiles.readdlm_auto(input, dlm, T, eol, false; opts...)
end
@overlay EXT_METHOD_TABLE @inline DelimitedFiles.readdlm(input, dlm::AbstractChar, ::Type{T}; opts...) where {T} = readdlm(input, dlm, T, '\n'; opts...)
@overlay EXT_METHOD_TABLE @inline DelimitedFiles.readdlm(input, ::Type{T}; opts...) where {T} = readdlm(input, invalid_dlm(Char), T, '\n'; opts...)

# DLMOffsets asks how much memory there is, to stop noting places before they fill it: a module's memory is 4 GiB at most
@overlay EXT_METHOD_TABLE Base.Sys.total_memory()::UInt64 = 0x0000000100000000

end # module
