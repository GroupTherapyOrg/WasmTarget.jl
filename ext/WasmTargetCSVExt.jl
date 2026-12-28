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

end # module WasmTargetCSVExt
