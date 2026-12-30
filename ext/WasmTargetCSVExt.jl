module WasmTargetCSVExt

using Base.Experimental: @consistent_overlay, @overlay
using CSV
using WasmTarget: EXT_METHOD_TABLE

# Whether a column's type has a parser of its own is a question to the session's method tables (`hasmethod`, `which`), which a module does
# not hold. The answers are CSV's own, asked for each type the program may give a column as it is compiled.
custom_parseable(::Type{T}) where {T} = CSV._customparseable(T)::Bool
@consistent_overlay EXT_METHOD_TABLE Base.@assume_effects :foldable @noinline custom_parseable(::Type{T}) where {T} = CSV._customparseable(T)::Bool
@overlay EXT_METHOD_TABLE CSV._customparseable(::Type{T}) where {T} = custom_parseable(T)

has_span_parser(::Type{T}) where {T} = CSV._hasspanparser(T)::Bool
@consistent_overlay EXT_METHOD_TABLE Base.@assume_effects :foldable @noinline has_span_parser(::Type{T}) where {T} = CSV._hasspanparser(T)::Bool
@overlay EXT_METHOD_TABLE CSV._hasspanparser(::Type{T}) where {T} = has_span_parser(T)

# CSV finds the marks among 64 bytes by code written for a desktop processor (`llvmcall`, and the instruction pmull). It has the same
# answers for a word of 8 bytes, or by shifts alone, which are these: eqmarks, movemask and prefix_xor64_shift
marked(p::Ptr{UInt8}, marks::F) where {F} = (m = UInt64(0); for k in 0:7
    m |= CSV.movemask(marks(unsafe_load(Ptr{UInt64}(p), k + 1))) << 8k
end; m)
@overlay EXT_METHOD_TABLE CSV.byte_mask_vec(p::Ptr{UInt8}, b::UInt8)::UInt64 = marked(p, w -> CSV.eqmarks(w, b))
@overlay EXT_METHOD_TABLE CSV.threebyte_mask_vec(p::Ptr{UInt8}, a::UInt8, b::UInt8, c::UInt8)::UInt64 =
    marked(p, w -> CSV.eqmarks(w, a) | CSV.eqmarks(w, b) | CSV.eqmarks(w, c))
@overlay EXT_METHOD_TABLE CSV.prefix_xor64(m::UInt64)::UInt64 = CSV.prefix_xor64_shift(m)

# The columns a table is written from. Those CSV has no form of its own for go in a tuple, whose type names each, and the type of the whole names the
# tuple's: a type made as the program runs. Here the tuple is one of any number of them, which is one type; the rest is CSV's own (src/write.jl:929)
@overlay EXT_METHOD_TABLE function CSV._preparewritecolumns(cols::Vector{AbstractVector}, nrows::Int, o::CSV.WriteOpts)
    n = length(cols)
    direct = Vector{CSV._WriteColumn}(undef, n)
    original = Vector{AbstractVector}(undef, n)
    rowbound = length(o.newline) + max(n - 1, 0)
    for i in 1:n
        rowbound = CSV._accumulatebound(rowbound, CSV._setdescriptor!(direct, original, i, cols[i], nrows, o), o.bufsize)
    end
    fallback = CSV._fallbackindices(direct)
    stagers = Tuple(CSV._Stager[CSV._Stager(cols[j]) for j in fallback])
    return CSV._WriterColumns{Tuple{Vararg{CSV._Stager}}}(original, direct, fallback, stagers), rowbound
end

# CSV copies a short text it read from the two words that hold it, by a pointer to them; a module has no address inside an object. Its
# bytes one by one are the same text (src/write.jl:273)
@overlay EXT_METHOD_TABLE CSV._appendstring!(out::CSV._WriteOutput, s::CSV.DataString, o::CSV.WriteOpts) = CSV._appendbytes!(out, codeunits(s), o, true)

end # module WasmTargetCSVExt
