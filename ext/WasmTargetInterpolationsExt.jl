module WasmTargetInterpolationsExt

using Base.Experimental: @overlay
using Interpolations
using WasmTarget: EXT_METHOD_TABLE

# A spline's coefficients are solved for along one dimension of an array, over the indices before it and after it. Interpolations takes
# those from the array's size by a range (`size(dest)[1:dim-1]`), so how many there are only run time knows. This is its own method
# (filter1d.jl) with a branch for each dimension the array has, where both are known
@overlay EXT_METHOD_TABLE function Interpolations.A_ldiv_B_md!(dest::AbstractArray{<:Any,N}, F, src, dim::Integer, b::AbstractVector) where {N}
    1 <= dim <= max(ndims(dest), ndims(src)) || throw(DimensionMismatch("The chosen dimension $dim is larger than $(ndims(src)) and $(ndims(dest))"))
    n = size(F, 1)
    n == size(src, dim) && n == size(dest, dim) || throw(DimensionMismatch("Sizes $n, $(size(src, dim)), and $(size(dest, dim)) do not match"))
    size(dest) == size(src) || throw(DimensionMismatch("Sizes $(size(dest)), $(size(src)) do not match"))
    Interpolations.check_matrix(F)
    length(b) == size(src, dim) || throw(DimensionMismatch("length(b) = $(length(b)), which does not match $(size(src, dim))"))
    return solve_along!(Val(1), dest, F, src, Int(dim), b)
end
@inline function solve_along!(::Val{D}, dest::AbstractArray{<:Any,N}, F, src, dim::Int, b) where {D,N}
    if D == dim
        before = CartesianIndices(ntuple(k -> size(dest, k), Val(D - 1)))
        after = CartesianIndices(ntuple(k -> size(dest, D + k), Val(N - D)))
        return Interpolations._A_ldiv_B_md!(dest, F, src, before, after, b)
    end
    return D < N ? solve_along!(Val(D + 1), dest, F, src, dim, b) : nothing
end

end # module WasmTargetInterpolationsExt
