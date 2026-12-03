module WasmTargetTOMLExt

using Base.Experimental: @overlay
using TOML
using WasmTarget

# Base.TOML.parse_array checks `T <: Vector` at run time, introducing the UnionAll `Vector`
# as a runtime type value alongside `typeof(el) != T` (jl_types_equal). Because `parse_array`
# only ever returns one of the six concrete Vector element types below, checking them directly
# with `===` eliminates the UnionAll runtime type value with identical semantics.
@overlay WasmTarget.EXT_METHOD_TABLE function Base.TOML.parse_array(l::Base.TOML.Parser{Dates})::Base.TOML.Err{Vector} where {Dates}
    Base.TOML.skip_ws_nl(l)
    array = Vector{Any}()
    empty_array = Base.TOML.accept(l, ']')
    while !empty_array
        v = Base.TOML.parse_value(l)
        v isa Base.TOML.ParserError && return v
        array = push!(array, v)
        Base.TOML.skip_ws_nl(l)
        comma = Base.TOML.accept(l, ',')
        Base.TOML.skip_ws_nl(l)
        Base.TOML.accept(l, ']') && break
        if !comma
            return Base.TOML.ParserError(Base.TOML.ErrExpectedCommaBetweenItemsArray)
        end
    end
    T = !isempty(array) ? typeof(array[1]) : Union{}
    for el in array
        if typeof(el) !== T
            T = Any
            break
        end
    end
    if T === Any
        new = array
    elseif T === String
        new = Array{String}(undef, length(array))
        Base.TOML.copyto_typed!(new, array)
    elseif T === Bool
        new = Array{Bool}(undef, length(array))
        Base.TOML.copyto_typed!(new, array)
    elseif T === Int64
        new = Array{Int64}(undef, length(array))
        Base.TOML.copyto_typed!(new, array)
    elseif T === UInt64
        new = Array{UInt64}(undef, length(array))
        Base.TOML.copyto_typed!(new, array)
    elseif T === Float64
        new = Array{Float64}(undef, length(array))
        Base.TOML.copyto_typed!(new, array)
    elseif T === Union{}
        new = Any[]
    elseif (T === Base.TOML.TOMLDict) || (T === BigInt) || (T === UInt128) || (T === Int128) ||
        (T === Vector{Any}) || (T === Vector{String}) || (T === Vector{Bool}) ||
        (T === Vector{Int64}) || (T === Vector{UInt64}) || (T === Vector{Float64}) ||
        (Dates !== nothing && ((T === Dates.Date) || (T === Dates.Time) || (T === Dates.DateTime)))
        new = array
    else
        @assert false "unexpected type"
    end
    push!(l.static_arrays, new)
    return new
end

end # module WasmTargetTOMLExt
