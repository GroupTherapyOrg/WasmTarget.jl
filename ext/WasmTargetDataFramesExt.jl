module WasmTargetDataFramesExt

using Base.Experimental: @overlay
using DataFrames
using WasmTarget: EXT_METHOD_TABLE

# Grouping the rows of a table. DataFrames' own code (src/groupeddataframe/utils.jl) is compiled for the type of the tuple of a table's columns, and a
# table does not say its columns' types: a body for every way to choose them. This is the same work with one body for each column's type.

# whether two rows are equal, a column at a time (isequal_row, which calls itself for the rest of the tuple)
same_value(c::AbstractVector, i::Int, d::AbstractVector, j::Int)::Bool = isequal(c[i], d[j])
@overlay EXT_METHOD_TABLE function DataFrames.isequal_row(cols::Tuple{Vararg{AbstractVector}}, r1::Int, r2::Int)::Bool
    for c in cols
        same_value(c, r1, c, r2) || return false
    end
    return true
end

# a column of few values as numbers, by its pool of them (DataFrames.refpool_and_array): in the pool's order, or sorted
struct ColumnCodes
    codes::Vector{Int}   # each row's place in the pool, from 0; -1 for a missing value left out
    count::Int
end

function column_codes(x::AbstractVector, skipmissing::Bool, sort::Bool)::Union{Nothing,ColumnCodes}
    pool, refs = DataFrames.refpool_and_array(x)
    (pool === nothing || refs === nothing) && return nothing
    place = collect(0:(length(pool) - 1))
    kept = skipmissing ? Int[k for (k, v) in enumerate(pool) if !ismissing(v)] : collect(1:length(pool))
    fill!(place, -1)
    order = sort ? sortperm([pool[firstindex(pool) + k - 1] for k in kept]) : collect(1:length(kept))
    for (rank, k) in enumerate(order)
        place[kept[k]] = rank - 1
    end
    first_ref = firstindex(pool)
    return ColumnCodes(Int[place[Int(r) - first_ref + 1] for r in refs], length(kept))
end

# the group of each row: by the numbers where the ways to combine them are few (row_group_slots!'s method for pools), and by hashes otherwise
@overlay EXT_METHOD_TABLE function DataFrames.row_group_slots!(cols::Tuple{Vararg{AbstractVector}}, hash::Val, groups::Union{Vector{Int},Nothing},
                                                              skipmissing::Bool, sort::Union{Bool,Nothing}, compress::Bool)::Tuple{Int,Vector{UInt},Vector{Int},Bool}
    coded = ColumnCodes[]
    if groups !== nothing && hash === Val(false) && sort !== false
        for c in cols
            held = column_codes(c, skipmissing, sort === true)
            held === nothing && break
            push!(coded, held)
        end
    end
    rows = length(cols[1])
    ngroups, few = 1, length(coded) == length(cols)
    if few
        for c in coded
            ngroups, over = Base.mul_with_overflow(ngroups, c.count)
            few &= !over
        end
        few &= ngroups <= 2 * rows
    end
    few || return DataFrames.row_group_slots!(cols, nothing, nothing, hash, groups, skipmissing, sort === true, compress)
    seen = fill(false, ngroups)
    for i in 1:rows
        j = 0
        for c in coded
            code = c.codes[i]
            code < 0 && (j = -1; break)
            j = j * c.count + code
        end
        groups[i] = j + 1
        j < 0 || (seen[j + 1] = true)
    end
    if compress && !all(seen)
        remap = cumsum(seen)
        for i in 1:rows
            groups[i] = groups[i] > 0 ? remap[groups[i]] : 0
        end
        ngroups = sum(seen)
    end
    return ngroups, UInt[], Int[], sort === true
end

end # module WasmTargetDataFramesExt
