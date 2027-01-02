module WasmTargetSparseArraysExt

using Base.Experimental: @consistent_overlay
using SparseArrays
using WasmTarget

# what SparseArrays does before the first call of SuiteSparse: it checks the version of the library this process loaded and gives it Julia's
# allocator. A module's library is the one it was linked with, and has a memory and an allocator of its own
@static if isdefined(SparseArrays, :LibSuiteSparse) && isdefined(SparseArrays.LibSuiteSparse, :init_suitesparse)
    @consistent_overlay WasmTarget.EXT_METHOD_TABLE (::typeof(SparseArrays.LibSuiteSparse.init_suitesparse))() = nothing
end

# SparseArrays.sparse and sparse! leave `combine` untyped, causing Julia's specialization heuristic to widen
# `combine` (e.g. `+`) to `::Function` and fail trim verification. Specializing `combine::F` in
# WasmTarget.EXT_METHOD_TABLE keeps CSC assembly 100% concrete without mutating SparseArrays.
@consistent_overlay WasmTarget.EXT_METHOD_TABLE function SparseArrays.sparse(
        I::AbstractVector{Ti}, J::AbstractVector{Ti}, V::AbstractVector{Tv},
        m::Integer, n::Integer, combine::F) where {Tv, Ti<:Integer, F}
    Base.require_one_based_indexing(I, J, V)
    coolen = length(I)
    if length(J) != coolen || length(V) != coolen
        throw(ArgumentError(string("the first three arguments' lengths must match, ",
              "length(I) (=$(length(I))) == length(J) (= $(length(J))) == length(V) (= ",
              "$(length(V)))")))
    end
    if Base.hastypemax(Ti) && coolen >= typemax(Ti)
        throw(ArgumentError("the index type $(Ti.name.name) cannot hold $coolen elements; use a larger index type"))
    end
    if m == 0 || n == 0 || coolen == 0
        if coolen != 0
            if n == 0
                throw(ArgumentError("column indices J[k] must satisfy 1 <= J[k] <= n"))
            elseif m == 0
                throw(ArgumentError("row indices I[k] must satisfy 1 <= I[k] <= m"))
            end
        end
        return SparseArrays.SparseMatrixCSC(m, n, fill(one(Ti), n + 1), Vector{Ti}(), Vector{Tv}())
    else
        csrrowptr = Vector{Ti}(undef, m + 1)
        csrcolval = Vector{Ti}(undef, coolen)
        csrnzval = Vector{Tv}(undef, coolen)
        csccolptr = Vector{Ti}(undef, n + 1)
        klasttouch = Vector{Ti}(undef, n)
        cscrowval = Vector{Ti}()
        cscnzval = Vector{Tv}()
        return SparseArrays.sparse!(I, J, V, m, n, combine, klasttouch,
                                    csrrowptr, csrcolval, csrnzval,
                                    csccolptr, cscrowval, cscnzval)
    end
end

@consistent_overlay WasmTarget.EXT_METHOD_TABLE function SparseArrays.sparse!(
        I::AbstractVector{Ti}, J::AbstractVector{Ti}, V::AbstractVector{Tv},
        m::Integer, n::Integer, combine::F, klasttouch::Vector{Tj},
        csrrowptr::Vector{Tj}, csrcolval::Vector{Ti}, csrnzval::Vector{Tv},
        csccolptr::Vector{Ti}, cscrowval::Vector{Ti}, cscnzval::Vector{Tv}) where {Tv, Ti<:Integer, Tj<:Integer, F}
    Base.require_one_based_indexing(I, J, V)
    SparseArrays.sparse_check_Ti(m, n, Ti)
    SparseArrays.sparse_check_length("I", I, 0, Tj)
    only_sparsity_pattern = combine === nothing
    fill!(csrrowptr, Tj(0))
    coolen = length(I)
    length(J) >= coolen || throw(ArgumentError("J need length >= length(I) = $coolen"))
    only_sparsity_pattern || length(V) >= coolen || throw(ArgumentError("V need length >= length(I) = $coolen"))
    @inbounds for k in 1:coolen
        Ik = I[k]
        if 1 > Ik || m < Ik
            throw(ArgumentError("row indices I[k] must satisfy 1 <= I[k] <= m"))
        end
        csrrowptr[Ik + 1] += Tj(1)
    end
    countsum = Tj(1)
    csrrowptr[1] = Tj(1)
    @inbounds for i in 2:(m + 1)
        overwritten = csrrowptr[i]
        csrrowptr[i] = countsum
        countsum += overwritten
    end
    @inbounds for k in 1:coolen
        Ik, Jk = I[k], J[k]
        if Ti(1) > Jk || Ti(n) < Jk
            throw(ArgumentError("column indices J[k] must satisfy 1 <= J[k] <= n"))
        end
        csrk = csrrowptr[Ik + 1]
        @assert csrk >= Tj(1) "index into csrcolval exceeds typemax(Ti)"
        csrrowptr[Ik + 1] = csrk + Tj(1)
        csrcolval[csrk] = Jk
        if !only_sparsity_pattern
            csrnzval[csrk] = V[k]
        end
    end
    resize!(csccolptr, n + 1)
    fill!(csccolptr, Ti(0))
    fill!(klasttouch, Tj(0))
    writek = Tj(1)
    newcsrrowptri = Ti(1)
    origcsrrowptri = Tj(1)
    origcsrrowptrip1 = csrrowptr[2]
    @inbounds for i in 1:m
        for readk in origcsrrowptri:(origcsrrowptrip1 - Tj(1))
            j = csrcolval[readk]
            if klasttouch[j] < newcsrrowptri
                klasttouch[j] = writek
                if writek != readk
                    csrcolval[writek] = j
                    if !only_sparsity_pattern
                        csrnzval[writek] = csrnzval[readk]
                    end
                end
                writek += Tj(1)
                csccolptr[j + 1] += Ti(1)
            elseif !only_sparsity_pattern
                klt = klasttouch[j]
                csrnzval[klt] = combine(csrnzval[klt], csrnzval[readk])
            end
        end
        newcsrrowptri = writek
        origcsrrowptri = origcsrrowptrip1
        origcsrrowptrip1 != writek && (csrrowptr[i + 1] = writek)
        i < m && (origcsrrowptrip1 = csrrowptr[i + 2])
    end
    countsum = Tj(1)
    csccolptr[1] = Ti(1)
    @inbounds for j in 2:(n + 1)
        overwritten = csccolptr[j]
        csccolptr[j] = countsum
        countsum += overwritten
        Base.hastypemax(Ti) && (countsum <= typemax(Ti) || throw(ArgumentError("more than typemax(Ti)-1 == $(typemax(Ti)-1) entries")))
    end
    cscnnz = countsum - Tj(1)
    resize!(cscrowval, cscnnz)
    resize!(cscnzval, cscnnz)
    @inbounds for i in 1:m
        for csrk in csrrowptr[i]:(csrrowptr[i + 1] - Tj(1))
            j = csrcolval[csrk]
            csck = csccolptr[j + 1]
            csccolptr[j + 1] = csck + Ti(1)
            cscrowval[csck] = i
            cscnzval[csck] = only_sparsity_pattern ? zero(Tv) : csrnzval[csrk]
        end
    end
    return SparseArrays.SparseMatrixCSC(m, n, csccolptr, cscrowval, cscnzval)
end


@consistent_overlay WasmTarget.EXT_METHOD_TABLE function SparseArrays.sparse_check_Ti(m::Integer, n::Integer, ::Type{Ti}) where {Ti}
    tname = Ti isa DataType ? string(Ti.name.name) : "Type"
    0 ≤ m && (!isbitstype(Ti) || m ≤ typemax(Ti)) ||
        throw(ArgumentError("number of rows (m = $m) does not fit in Ti = $tname"))
    0 ≤ n && (!isbitstype(Ti) || n ≤ typemax(Ti)) ||
        throw(ArgumentError("number of columns (n = $n) does not fit in Ti = $tname"))
    return nothing
end

end # module WasmTargetSparseArraysExt
