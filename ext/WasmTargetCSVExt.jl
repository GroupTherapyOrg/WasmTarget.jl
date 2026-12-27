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

end # module WasmTargetCSVExt
