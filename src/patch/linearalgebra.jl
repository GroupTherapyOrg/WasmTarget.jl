# LinearAlgebra's direct routines in Julia: Julia calls OpenBLAS for them, whose code is linked into a module where it is reached
# (src/julia/wasm_link.jl). These take its place where a textbook loop gives the same answer in a tenth of the size: BLAS' products
# and triangular solves, and LAPACK's LU, Cholesky, plain QR and tridiagonal solves. What iterates, pivots for rank or chooses signs
# (eigenvalues, singular values, pivoted QR, symmetric indefinite factorizations) is LAPACK's own code, linked.
# precedent(dart: the wasm target's @patch libraries, sdk/lib/_internal/wasm; gpucompiler: a device's
# overlays of Base in its method table).

# ---- Pure-Julia BLAS kernels -------------------------------------------------------------------------

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "case-insensitive BLAS/LAPACK transpose flag normalizer rejecting invalid chars" Base.uppercase function _la_check_trans(c::AbstractChar)::Char
    local u = uppercase(Char(c))
    (u == 'N' || u == 'T' || u == 'C') || throw(ArgumentError("invalid BLAS/LAPACK trans flag '$c'; expected 'N', 'T', or 'C'"))
    return u
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "case-insensitive BLAS/LAPACK diag flag normalizer rejecting invalid chars" Base.uppercase function _la_check_diag(c::AbstractChar)::Char
    local u = uppercase(Char(c))
    (u == 'U' || u == 'N') || throw(ArgumentError("invalid BLAS/LAPACK diag flag '$c'; expected 'U' or 'N'"))
    return u
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "case-insensitive BLAS/LAPACK side flag normalizer rejecting invalid chars" Base.uppercase function _la_check_side(c::AbstractChar)::Char
    local u = uppercase(Char(c))
    (u == 'L' || u == 'R') || throw(ArgumentError("invalid BLAS/LAPACK side flag '$c'; expected 'L' or 'R'"))
    return u
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia BLAS dot/dotu/dotc kernel replacing libblastrampoline cblas_ddot/sdot/zdotu/zdotc foreign calls using ccall pointer semantics" Base.unsafe_convert function _la_dot(n::Integer, DX::Union{Ptr{T}, AbstractArray{T}}, incx::Integer, DY::Union{Ptr{T}, AbstractArray{T}}, incy::Integer, conj_x::Bool)::T where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    local cx = DX isa Ptr{T} ? DX : Base.cconvert(Ptr{T}, DX)
    local cy = DY isa Ptr{T} ? DY : Base.cconvert(Ptr{T}, DY)
    return GC.@preserve cx cy begin
        local px = DX isa Ptr{T} ? DX : Base.unsafe_convert(Ptr{T}, cx)
        local py = DY isa Ptr{T} ? DY : Base.unsafe_convert(Ptr{T}, cy)
        local nn = Int(n)
        local s = zero(T)
        nn <= 0 && return s
        local ix_step = Int(incx)
        local iy_step = Int(incy)
        local ix = ix_step >= 0 ? 1 : 1 - (nn - 1) * ix_step
        local iy = iy_step >= 0 ? 1 : 1 - (nn - 1) * iy_step
        for _ in 1:nn
            local xv = unsafe_load(px, ix)
            local yv = unsafe_load(py, iy)
            s += (conj_x ? conj(xv) : xv) * yv
            ix += ix_step
            iy += iy_step
        end
        s
    end
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia BLAS nrm2 kernel replacing libblastrampoline cblas_dnrm2/snrm2/dznrm2/scnrm2 foreign calls using ccall pointer semantics" Base.unsafe_convert function _la_nrm2(n::Integer, X::Union{Ptr{T}, AbstractArray{T}}, incx::Integer)::real(T) where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    local cx = X isa Ptr{T} ? X : Base.cconvert(Ptr{T}, X)
    return GC.@preserve cx begin
        local px = X isa Ptr{T} ? X : Base.unsafe_convert(Ptr{T}, cx)
        local R = real(T)
        local nn = Int(n)
        local step = Int(incx)
        (nn <= 0 || step <= 0) && return zero(R)
        local scale = zero(R)
        local ssq = one(R)
        local has_inf = false
        local ix = 1
        for _ in 1:nn
            local xv = unsafe_load(px, ix)
            local ax = abs(xv)
            if isnan(ax)
                return R(NaN)
            elseif isinf(ax)
                has_inf = true
            elseif ax != zero(R)
                if scale < ax
                    local r = scale / ax
                    ssq = one(R) + ssq * (r * r)
                    scale = ax
                else
                    local r = ax / scale
                    ssq += r * r
                end
            end
            ix += step
        end
        has_inf ? R(Inf) : scale * sqrt(ssq)
    end
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia BLAS gemm! kernel replacing libblastrampoline dgemm/sgemm/zgemm/cgemm foreign calls" Base.size function _la_gemm!(transA::AbstractChar, transB::AbstractChar, alpha::Union{Bool, T}, A::AbstractVecOrMat{T}, B::AbstractVecOrMat{T}, beta::Union{Bool, T}, C::AbstractVecOrMat{T})::AbstractVecOrMat{T} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(A, B, C)
    transA = _la_check_trans(transA)
    transB = _la_check_trans(transB)
    local ma, ka = transA == 'N' ? (size(A, 1), size(A, 2)) : (size(A, 2), size(A, 1))
    local kb, nb = transB == 'N' ? (size(B, 1), size(B, 2)) : (size(B, 2), size(B, 1))
    (ka != kb || ma != size(C, 1) || nb != size(C, 2)) &&
        throw(DimensionMismatch(lazy"A has size ($ma,$ka), B has size ($kb,$nb), C has size $(size(C))"))
    LinearAlgebra.chkstride1(A)
    LinearAlgebra.chkstride1(B)
    LinearAlgebra.chkstride1(C)
    local m = size(C, 1)
    local n = size(C, 2)
    local k = transA == 'N' ? size(A, 2) : size(A, 1)
    local a_val = T(alpha)
    local b_val = T(beta)
    if b_val == zero(T)
        for j in 1:n, i in 1:m
            @inbounds C[i, j] = zero(T)
        end
    elseif b_val != one(T)
        for j in 1:n, i in 1:m
            @inbounds C[i, j] *= b_val
        end
    end
    a_val == zero(T) && return C
    local tA = transA == 'T'
    local cA = transA == 'C'
    local tB = transB == 'T'
    local cB = transB == 'C'
    for j in 1:n
        for p in 1:k
            local bpj = if cB
                conj(@inbounds B[j, p])
            elseif tB
                @inbounds B[j, p]
            else
                @inbounds B[p, j]
            end
            local temp = a_val * bpj
            if temp != zero(T)
                if cA
                    for i in 1:m
                        @inbounds C[i, j] += conj(A[p, i]) * temp
                    end
                elseif tA
                    for i in 1:m
                        @inbounds C[i, j] += A[p, i] * temp
                    end
                else
                    for i in 1:m
                        @inbounds C[i, j] += A[i, p] * temp
                    end
                end
            end
        end
    end
    return C
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia BLAS gemv! kernel replacing libblastrampoline dgemv/sgemv/zgemv/cgemv foreign calls" Base.size function _la_gemv!(trans::AbstractChar, alpha::Union{Bool, T}, A::AbstractVecOrMat{T}, X::AbstractVector{T}, beta::Union{Bool, T}, Y::AbstractVector{T})::AbstractVector{T} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(A, X, Y)
    trans = _la_check_trans(trans)
    if trans == 'N' && (length(X) != size(A, 2) || length(Y) != size(A, 1))
        throw(DimensionMismatch(lazy"A has dimensions $(size(A)), X has length $(length(X)) and Y has length $(length(Y))"))
    elseif trans == 'C' && (length(X) != size(A, 1) || length(Y) != size(A, 2))
        throw(DimensionMismatch(lazy"the adjoint of A has dimensions $(size(A, 2)), $(size(A, 1)), X has length $(length(X)) and Y has length $(length(Y))"))
    elseif trans == 'T' && (length(X) != size(A, 1) || length(Y) != size(A, 2))
        throw(DimensionMismatch(lazy"the transpose of A has dimensions $(size(A, 2)), $(size(A, 1)), X has length $(length(X)) and Y has length $(length(Y))"))
    end
    LinearAlgebra.chkstride1(A)
    local m = size(A, 1)
    local n = size(A, 2)
    local a_val = T(alpha)
    local b_val = T(beta)
    local ny = trans == 'N' ? m : n
    if b_val == zero(T)
        for i in 1:ny
            @inbounds Y[i] = zero(T)
        end
    elseif b_val != one(T)
        for i in 1:ny
            @inbounds Y[i] *= b_val
        end
    end
    a_val == zero(T) && return Y
    if trans == 'N'
        for j in 1:n
            local temp = a_val * (@inbounds X[j])
            if temp != zero(T)
                for i in 1:m
                    @inbounds Y[i] += A[i, j] * temp
                end
            end
        end
    elseif trans == 'T'
        for j in 1:n
            local s = zero(T)
            for i in 1:m
                s += (@inbounds A[i, j]) * (@inbounds X[i])
            end
            @inbounds Y[j] += a_val * s
        end
    else
        for j in 1:n
            local s = zero(T)
            for i in 1:m
                s += conj(@inbounds A[i, j]) * (@inbounds X[i])
            end
            @inbounds Y[j] += a_val * s
        end
    end
    return Y
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia triangular solve helper for BLAS trsv!/trsm! and LAPACK trtrs!" Base.size function _la_trsolve_vec!(uplo::AbstractChar, trans::AbstractChar, diag::AbstractChar, A::AbstractMatrix{T}, B::AbstractVecOrMat{T}, col::Int)::Nothing where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    trans = _la_check_trans(trans)
    diag = _la_check_diag(diag)
    local n = size(A, 1)
    local unit = diag == 'U'
    local is_upper = uplo == 'U'
    local is_trans = trans == 'T' || trans == 'C'
    local is_conj = trans == 'C'
    if !is_trans
        if is_upper
            for i in n:-1:1
                local s = @inbounds B[i, col]
                for j in (i + 1):n
                    s -= (@inbounds A[i, j]) * (@inbounds B[j, col])
                end
                if !unit
                    local d = @inbounds A[i, i]
                    s /= d
                end
                @inbounds B[i, col] = s
            end
        else
            for i in 1:n
                local s = @inbounds B[i, col]
                for j in 1:(i - 1)
                    s -= (@inbounds A[i, j]) * (@inbounds B[j, col])
                end
                if !unit
                    local d = @inbounds A[i, i]
                    s /= d
                end
                @inbounds B[i, col] = s
            end
        end
    else
        if is_upper
            for i in 1:n
                local s = @inbounds B[i, col]
                for j in 1:(i - 1)
                    local aji = @inbounds A[j, i]
                    s -= (is_conj ? conj(aji) : aji) * (@inbounds B[j, col])
                end
                if !unit
                    local d = @inbounds A[i, i]
                    local dv = is_conj ? conj(d) : d
                    s /= dv
                end
                @inbounds B[i, col] = s
            end
        else
            for i in n:-1:1
                local s = @inbounds B[i, col]
                for j in (i + 1):n
                    local aji = @inbounds A[j, i]
                    s -= (is_conj ? conj(aji) : aji) * (@inbounds B[j, col])
                end
                if !unit
                    local d = @inbounds A[i, i]
                    local dv = is_conj ? conj(d) : d
                    s /= dv
                end
                @inbounds B[i, col] = s
            end
        end
    end
    return nothing
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia BLAS trsm! kernel replacing libblastrampoline dtrsm/strsm/ztrsm/ctrsm foreign calls" Base.size function _la_trsm!(side::AbstractChar, uplo::AbstractChar, transa::AbstractChar, diag::AbstractChar, alpha::T, A::AbstractMatrix{T}, B::AbstractMatrix{T})::AbstractMatrix{T} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.BLAS.chkuplo(uplo)
    LinearAlgebra.require_one_based_indexing(A, B)
    side = _la_check_side(side)
    transa = _la_check_trans(transa)
    local order = LinearAlgebra.checksquare(A)
    order != size(B, side == 'L' ? 1 : 2) &&
        throw(DimensionMismatch(lazy"size of A is ($order,$order), size of B is ($(size(B, 1)),$(size(B, 2))), side is $side, and transa='$transa'"))
    LinearAlgebra.chkstride1(A)
    LinearAlgebra.chkstride1(B)
    diag = _la_check_diag(diag)
    local m, n = size(B)
    if alpha == zero(T)
        for j in 1:n, i in 1:m
            @inbounds B[i, j] = zero(T)
        end
        return B
    elseif alpha != one(T)
        for j in 1:n, i in 1:m
            @inbounds B[i, j] *= alpha
        end
    end
    if side == 'L'
        for col in 1:n
            _la_trsolve_vec!(uplo, transa, diag, A, B, col)
        end
    else
        local unit = diag == 'U'
        local is_upper = uplo == 'U'
        local is_trans = transa == 'T' || transa == 'C'
        local is_conj = transa == 'C'
        if !is_trans
            if is_upper
                for j in 1:n
                    for k in 1:(j - 1)
                        local akj = @inbounds A[k, j]
                        akj == zero(T) && continue
                        for i in 1:m
                            @inbounds B[i, j] -= B[i, k] * akj
                        end
                    end
                    if !unit
                        local invd = inv(@inbounds A[j, j])
                        for i in 1:m
                            @inbounds B[i, j] *= invd
                        end
                    end
                end
            else
                for j in n:-1:1
                    for k in (j + 1):n
                        local akj = @inbounds A[k, j]
                        akj == zero(T) && continue
                        for i in 1:m
                            @inbounds B[i, j] -= B[i, k] * akj
                        end
                    end
                    if !unit
                        local invd = inv(@inbounds A[j, j])
                        for i in 1:m
                            @inbounds B[i, j] *= invd
                        end
                    end
                end
            end
        else
            if is_upper
                for j in n:-1:1
                    for k in (j + 1):n
                        local ajk = @inbounds A[j, k]
                        local av = is_conj ? conj(ajk) : ajk
                        av == zero(T) && continue
                        for i in 1:m
                            @inbounds B[i, j] -= B[i, k] * av
                        end
                    end
                    if !unit
                        local d = @inbounds A[j, j]
                        local invd = inv(is_conj ? conj(d) : d)
                        for i in 1:m
                            @inbounds B[i, j] *= invd
                        end
                    end
                end
            else
                for j in 1:n
                    for k in 1:(j - 1)
                        local ajk = @inbounds A[j, k]
                        local av = is_conj ? conj(ajk) : ajk
                        av == zero(T) && continue
                        for i in 1:m
                            @inbounds B[i, j] -= B[i, k] * av
                        end
                    end
                    if !unit
                        local d = @inbounds A[j, j]
                        local invd = inv(is_conj ? conj(d) : d)
                        for i in 1:m
                            @inbounds B[i, j] *= invd
                        end
                    end
                end
            end
        end
    end
    return B
end

# ---- Pure-Julia LAPACK kernels -----------------------------------------------------------------------

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK getrf! kernel replacing libblastrampoline dgetrf/sgetrf/zgetrf/cgetrf foreign calls" Base.size function _la_getrf!(A::AbstractMatrix{T}, ipiv::AbstractVector{Int64}, check::Bool)::Tuple{AbstractMatrix{T}, AbstractVector{Int64}, Int64} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(A)
    check && LinearAlgebra.LAPACK.chkfinite(A)
    LinearAlgebra.chkstride1(A)
    local m, n = size(A)
    local minmn = min(m, n)
    local info = Int64(0)
    for k in 1:minmn
        local kp = k
        local amax = abs(real(@inbounds A[k, k])) + abs(imag(@inbounds A[k, k]))
        for i in (k + 1):m
            local v = abs(real(@inbounds A[i, k])) + abs(imag(@inbounds A[i, k]))
            if v > amax
                amax = v
                kp = i
            end
        end
        @inbounds ipiv[k] = Int64(kp)
        local piv = @inbounds A[kp, k]
        if piv != zero(T)
            if kp != k
                for j in 1:n
                    local tmp = @inbounds A[k, j]
                    @inbounds A[k, j] = A[kp, j]
                    @inbounds A[kp, j] = tmp
                end
            end
            # (dgetf2.f: a pivot whose inverse overflows divides)
            if abs(piv) >= floatmin(real(T))
                local inv_piv = inv(piv)
                for i in (k + 1):m
                    @inbounds A[i, k] *= inv_piv
                end
            else
                for i in (k + 1):m
                    @inbounds A[i, k] /= piv
                end
            end
            for j in (k + 1):n
                local akj = @inbounds A[k, j]
                akj == zero(T) && continue
                for i in (k + 1):m
                    @inbounds A[i, j] -= A[i, k] * akj
                end
            end
        elseif info == 0
            info = Int64(k)
        end
    end
    return (A, ipiv, info)
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK getrs! kernel replacing libblastrampoline dgetrs/sgetrs/zgetrs/cgetrs foreign calls" Base.size function _la_getrs!(trans::AbstractChar, A::AbstractMatrix{T}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{T})::AbstractVecOrMat{T} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(A, ipiv, B)
    LinearAlgebra.LAPACK.chktrans(trans)
    LinearAlgebra.chkstride1(A, B, ipiv)
    local n = LinearAlgebra.checksquare(A)
    n != size(B, 1) && throw(DimensionMismatch(lazy"B has leading dimension $(size(B, 1)), but needs $n"))
    n != length(ipiv) && throw(DimensionMismatch(lazy"ipiv has length $(length(ipiv)), but needs to be $n"))
    local nrhs = ndims(B) == 2 ? size(B, 2) : 1
    if trans == 'N'
        for k in 1:n
            local kp = Int(@inbounds ipiv[k])
            if kp != k
                for j in 1:nrhs
                    local tmp = @inbounds B[k, j]
                    @inbounds B[k, j] = B[kp, j]
                    @inbounds B[kp, j] = tmp
                end
            end
        end
        for j in 1:nrhs
            _la_trsolve_vec!('L', 'N', 'U', A, B, j)
            _la_trsolve_vec!('U', 'N', 'N', A, B, j)
        end
    else
        for j in 1:nrhs
            _la_trsolve_vec!('U', trans, 'N', A, B, j)
            _la_trsolve_vec!('L', trans, 'U', A, B, j)
        end
        for k in n:-1:1
            local kp = Int(@inbounds ipiv[k])
            if kp != k
                for j in 1:nrhs
                    local tmp = @inbounds B[k, j]
                    @inbounds B[k, j] = B[kp, j]
                    @inbounds B[kp, j] = tmp
                end
            end
        end
    end
    return B
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK potrf! kernel replacing libblastrampoline dpotrf/spotrf/zpotrf/cpotrf foreign calls" LinearAlgebra.checksquare function _la_potrf!(uplo::AbstractChar, A::AbstractMatrix{T})::Tuple{AbstractMatrix{T}, Int64} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(A)
    LinearAlgebra.chkstride1(A)
    local n = LinearAlgebra.checksquare(A)
    LinearAlgebra.BLAS.chkuplo(uplo)
    local R = real(T)
    if uplo == 'U'
        for j in 1:n
            local d = real(@inbounds A[j, j])
            for k in 1:(j - 1)
                d -= abs2(@inbounds A[k, j])
            end
            if !(d > zero(R))
                @inbounds A[j, j] = T(d)
                return (A, Int64(j))
            end
            local ajj = sqrt(d)
            @inbounds A[j, j] = T(ajj)
            local inv_ajj = inv(ajj)
            for i in (j + 1):n
                local s = @inbounds A[j, i]
                for k in 1:(j - 1)
                    s -= conj(@inbounds A[k, j]) * (@inbounds A[k, i])
                end
                @inbounds A[j, i] = s * inv_ajj
            end
        end
    else
        for j in 1:n
            local d = real(@inbounds A[j, j])
            for k in 1:(j - 1)
                d -= abs2(@inbounds A[j, k])
            end
            if !(d > zero(R))
                @inbounds A[j, j] = T(d)
                return (A, Int64(j))
            end
            local ajj = sqrt(d)
            @inbounds A[j, j] = T(ajj)
            local inv_ajj = inv(ajj)
            for i in (j + 1):n
                local s = @inbounds A[i, j]
                for k in 1:(j - 1)
                    s -= (@inbounds A[i, k]) * conj(@inbounds A[j, k])
                end
                @inbounds A[i, j] = s * inv_ajj
            end
        end
    end
    return (A, Int64(0))
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK potrs! kernel replacing libblastrampoline dpotrs/spotrs/zpotrs/cpotrs foreign calls" Base.size function _la_potrs!(uplo::AbstractChar, A::AbstractMatrix{T}, B::AbstractVecOrMat{T})::AbstractVecOrMat{T} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(A, B)
    LinearAlgebra.chkstride1(A, B)
    local n = LinearAlgebra.checksquare(A)
    LinearAlgebra.BLAS.chkuplo(uplo)
    size(B, 1) != n && throw(DimensionMismatch(lazy"first dimension of B, $(size(B, 1)), and size of A, ($n,$n), must match!"))
    local nrhs = ndims(B) == 2 ? size(B, 2) : 1
    if uplo == 'U'
        for j in 1:nrhs
            _la_trsolve_vec!('U', 'C', 'N', A, B, j)
            _la_trsolve_vec!('U', 'N', 'N', A, B, j)
        end
    else
        for j in 1:nrhs
            _la_trsolve_vec!('L', 'N', 'N', A, B, j)
            _la_trsolve_vec!('L', 'C', 'N', A, B, j)
        end
    end
    return B
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK trtrs! kernel replacing libblastrampoline dtrtrs/strtrs/ztrtrs/ctrtrs foreign calls" Base.size function _la_trtrs!(uplo::AbstractChar, trans::AbstractChar, diag::AbstractChar, A::AbstractMatrix{T}, B::AbstractVecOrMat{T})::AbstractVecOrMat{T} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(A, B)
    LinearAlgebra.LAPACK.chktrans(trans)
    LinearAlgebra.LAPACK.chkdiag(diag)
    LinearAlgebra.chkstride1(A)
    local n = LinearAlgebra.checksquare(A)
    LinearAlgebra.BLAS.chkuplo(uplo)
    n != size(B, 1) && throw(DimensionMismatch(lazy"B has first dimension $(size(B, 1)) but needs $n"))
    local nrhs = ndims(B) == 2 ? size(B, 2) : 1
    # LAPACK looks for a zero on the diagonal, the first of them, before it solves (dtrtrs.f, "Check for singularity")
    if diag == 'N'
        for i in 1:n; (@inbounds A[i, i]) == zero(T) && throw(LinearAlgebra.SingularException(i)); end
    end
    for j in 1:nrhs
        _la_trsolve_vec!(uplo, trans, diag, A, B, j)
    end
    return B
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia Householder reflector helper for LAPACK geqrf!/geqrt!" Base.zero function _la_householder!(A::AbstractMatrix{T}, j::Int, m::Int, n::Int)::T where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    local R = real(T)
    local xscale = zero(R)
    local xssq = one(R)
    for i in (j + 1):m
        local ax = abs(@inbounds A[i, j])
        if ax != zero(R)
            if xscale < ax
                local ratio = xscale / ax
                xssq = one(R) + xssq * (ratio * ratio)
                xscale = ax
            else
                local ratio = ax / xscale
                xssq += ratio * ratio
            end
        end
    end
    local xnorm = xscale * sqrt(xssq)
    local alpha = @inbounds A[j, j]
    if xnorm == zero(R) && imag(alpha) == zero(R)
        return zero(T)
    end
    # (dlarfg.f: a column so small that its inverse overflows is made larger first)
    local safmin = floatmin(R) / (eps(R) / 2)
    local r = hypot(abs(alpha), xnorm)
    local grown = 0
    while r < safmin && grown < 20
        grown += 1
        for i in (j + 1):m
            @inbounds A[i, j] *= inv(safmin)
        end
        alpha *= inv(safmin)
        xnorm *= inv(safmin)
        r = hypot(abs(alpha), xnorm)
    end
    local beta = real(alpha) >= zero(R) ? -r : r
    local tau = (T(beta) - alpha) / T(beta)
    local scale = inv(alpha - T(beta))
    for _ in 1:grown
        beta *= safmin
    end
    @inbounds A[j, j] = T(beta)
    for i in (j + 1):m
        @inbounds A[i, j] *= scale
    end
    local ctau = conj(tau)
    for col in (j + 1):n
        local s = @inbounds A[j, col]
        for i in (j + 1):m
            s += conj(@inbounds A[i, j]) * (@inbounds A[i, col])
        end
        local ts = ctau * s
        @inbounds A[j, col] -= ts
        for i in (j + 1):m
            @inbounds A[i, col] -= (@inbounds A[i, j]) * ts
        end
    end
    return tau
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK geqrf! kernel replacing libblastrampoline dgeqrf/sgeqrf/zgeqrf/cgeqrf foreign calls" Base.size function _la_geqrf!(A::AbstractMatrix{T}, tau::AbstractVector{T})::Tuple{AbstractMatrix{T}, AbstractVector{T}} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(A, tau)
    LinearAlgebra.chkstride1(A, tau)
    local m, n = size(A)
    length(tau) != min(m, n) && throw(DimensionMismatch(lazy"tau has length $(length(tau)), but needs length $(min(m, n))"))
    local k = min(m, n)
    for j in 1:k
        @inbounds tau[j] = _la_householder!(A, j, m, n)
    end
    return (A, tau)
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK ormqr! kernel replacing libblastrampoline dormqr/sormqr/zunmqr/cunmqr foreign calls" Base.size function _la_ormqr!(side::AbstractChar, trans::AbstractChar, A::AbstractMatrix{T}, tau::AbstractVector{T}, C::AbstractVecOrMat{T})::AbstractVecOrMat{T} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(A, tau, C)
    LinearAlgebra.LAPACK.chktrans(trans)
    LinearAlgebra.LAPACK.chkside(side)
    LinearAlgebra.chkstride1(A, C, tau)
    local m = size(C, 1)
    local n = ndims(C) == 2 ? size(C, 2) : 1
    local k = length(tau)
    side == 'L' && m != size(A, 1) && throw(DimensionMismatch(lazy"for a left-sided multiplication, the first dimension of C, $m, must equal the first dimension of A, $(size(A, 1))"))
    side == 'R' && n != size(A, 1) && throw(DimensionMismatch(lazy"for a right-sided multiplication, the second dimension of C, $n, must equal the first dimension of A, $(size(A, 1))"))
    side == 'L' && k > m && throw(DimensionMismatch(lazy"invalid number of reflectors: k = $k should be <= m = $m"))
    side == 'R' && k > n && throw(DimensionMismatch(lazy"invalid number of reflectors: k = $k should be <= n = $n"))
    local is_left = side == 'L'
    local is_adj = trans == 'T' || trans == 'C'
    local forward = (is_left && is_adj) || (!is_left && !is_adj)
    local range_j = forward ? (1:1:k) : (k:-1:1)
    for j in range_j
        local tj = @inbounds tau[j]
        tj == zero(T) && continue
        local coeff = is_adj ? conj(tj) : tj
        if is_left
            for col in 1:n
                local s = @inbounds C[j, col]
                for i in (j + 1):m
                    s += conj(@inbounds A[i, j]) * (@inbounds C[i, col])
                end
                local ts = coeff * s
                @inbounds C[j, col] -= ts
                for i in (j + 1):m
                    @inbounds C[i, col] -= (@inbounds A[i, j]) * ts
                end
            end
        else
            for row in 1:m
                local s = @inbounds C[row, j]
                for i in (j + 1):n
                    s += (@inbounds C[row, i]) * (@inbounds A[i, j])
                end
                local ts = coeff * s
                @inbounds C[row, j] -= ts
                for i in (j + 1):n
                    @inbounds C[row, i] -= ts * conj(@inbounds A[i, j])
                end
            end
        end
    end
    return C
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK geqrt! kernel replacing libblastrampoline dgeqrt/sgeqrt/zgeqrt/cgeqrt foreign calls" Base.size function _la_geqrt!(A::AbstractMatrix{T}, Tm::AbstractMatrix{T})::Tuple{AbstractMatrix{T}, AbstractMatrix{T}} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(A, Tm)
    LinearAlgebra.chkstride1(A)
    local m, n = size(A)
    local nb, k = size(Tm, 1), min(m, n, size(Tm, 2))
    nb > min(m, n) && throw(ArgumentError(lazy"block size $nb > $(min(m, n)) too large"))
    # LAPACK's own check of its third argument (dgeqrt.f: NB.LT.1)
    nb < 1 && min(m, n) > 0 && throw(ArgumentError("invalid argument #3 to LAPACK call"))
    local z = Vector{T}(undef, nb)
    local j0 = 1
    while j0 <= k
        local ib = min(nb, k - j0 + 1)
        for col in 1:ib
            local j = j0 + col - 1
            local tau = _la_householder!(A, j, m, n)
            for r in 1:nb
                @inbounds Tm[r, j] = zero(T)
            end
            @inbounds Tm[col, j] = tau
            if tau != zero(T) && col > 1
                for r in 1:(col - 1)
                    local jr = j0 + r - 1
                    local s = conj(@inbounds A[j, jr])
                    for i in (j + 1):m
                        s += conj(@inbounds A[i, jr]) * (@inbounds A[i, j])
                    end
                    @inbounds z[r] = -tau * s
                end
                for r in 1:(col - 1)
                    local acc = zero(T)
                    for c in r:(col - 1)
                        acc += (@inbounds Tm[r, j0 + c - 1]) * (@inbounds z[c])
                    end
                    @inbounds Tm[r, j] = acc
                end
            end
        end
        j0 += nb
    end
    return (A, Tm)
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK gemqrt! kernel replacing libblastrampoline dgemqrt/sgemqrt/zgemqrt/cgemqrt foreign calls" Base.size function _la_gemqrt!(side::AbstractChar, trans::AbstractChar, V::AbstractMatrix{T}, Tm::AbstractMatrix{T}, C::AbstractVecOrMat{T})::AbstractVecOrMat{T} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(V, Tm, C)
    LinearAlgebra.LAPACK.chktrans(trans)
    LinearAlgebra.LAPACK.chkside(side)
    LinearAlgebra.chkstride1(V, Tm, C)
    local m = size(C, 1)
    local n = ndims(C) == 2 ? size(C, 2) : 1
    local nb, k = size(Tm)
    k == 0 && return C
    if side == 'L'
        0 <= k <= m || throw(DimensionMismatch(lazy"wrong value for k = $k: must be between 0 and $m"))
        m != size(V, 1) && throw(DimensionMismatch(lazy"first dimensions of C, $m, and V, $(size(V, 1)) must match"))
    else
        0 <= k <= n || throw(DimensionMismatch(lazy"wrong value for k = $k: must be between 0 and $n"))
        n != size(V, 1) && throw(DimensionMismatch(lazy"second dimension of C, $n, and first dimension of V, $(size(V, 1)) must match"))
    end
    1 <= nb <= k || throw(DimensionMismatch(lazy"wrong value for nb = $nb, which must be between 1 and $k"))
    local is_left = side == 'L'
    local is_adj = trans == 'T' || trans == 'C'
    local forward = (is_left && is_adj) || (!is_left && !is_adj)
    local nblocks = cld(k, nb)
    local b_range = forward ? (1:1:nblocks) : (nblocks:-1:1)
    local w1 = Vector{T}(undef, nb)
    local w2 = Vector{T}(undef, nb)
    for blk in b_range
        local j0 = (blk - 1) * nb + 1
        local ib = min(nb, k - j0 + 1)
        if is_left
            for col in 1:n
                for r in 1:ib
                    local jr = j0 + r - 1
                    local s = @inbounds C[jr, col]
                    for i in (jr + 1):m
                        s += conj(@inbounds V[i, jr]) * (@inbounds C[i, col])
                    end
                    @inbounds w1[r] = s
                end
                if is_adj
                    for r in 1:ib
                        local s = zero(T)
                        for c in 1:r
                            s += conj(@inbounds Tm[c, j0 + r - 1]) * (@inbounds w1[c])
                        end
                        @inbounds w2[r] = s
                    end
                else
                    for r in 1:ib
                        local s = zero(T)
                        for c in r:ib
                            s += (@inbounds Tm[r, j0 + c - 1]) * (@inbounds w1[c])
                        end
                        @inbounds w2[r] = s
                    end
                end
                for r in 1:ib
                    local jr = j0 + r - 1
                    local wr = @inbounds w2[r]
                    wr == zero(T) && continue
                    @inbounds C[jr, col] -= wr
                    for i in (jr + 1):m
                        @inbounds C[i, col] -= (@inbounds V[i, jr]) * wr
                    end
                end
            end
        else
            for row in 1:m
                for r in 1:ib
                    local jr = j0 + r - 1
                    local s = @inbounds C[row, jr]
                    for i in (jr + 1):n
                        s += (@inbounds C[row, i]) * (@inbounds V[i, jr])
                    end
                    @inbounds w1[r] = s
                end
                if is_adj
                    for r in 1:ib
                        local s = zero(T)
                        for c in r:ib
                            s += (@inbounds w1[c]) * conj(@inbounds Tm[r, j0 + c - 1])
                        end
                        @inbounds w2[r] = s
                    end
                else
                    for r in 1:ib
                        local s = zero(T)
                        for c in 1:r
                            s += (@inbounds w1[c]) * (@inbounds Tm[c, j0 + r - 1])
                        end
                        @inbounds w2[r] = s
                    end
                end
                for r in 1:ib
                    local jr = j0 + r - 1
                    local wr = @inbounds w2[r]
                    wr == zero(T) && continue
                    @inbounds C[row, jr] -= wr
                    for i in (jr + 1):n
                        @inbounds C[row, i] -= wr * conj(@inbounds V[i, jr])
                    end
                end
            end
        end
    end
    return C
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia BLAS axpy! kernel replacing libblastrampoline daxpy/saxpy/zaxpy/caxpy foreign calls using ccall pointer semantics" Base.unsafe_convert function _la_axpy!(n::Integer, alpha::T, DX::Union{Ptr{T}, AbstractArray{T}}, incx::Integer, DY::Union{Ptr{T}, AbstractArray{T}}, incy::Integer)::Union{Ptr{T}, AbstractArray{T}} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    local cx = DX isa Ptr{T} ? DX : Base.cconvert(Ptr{T}, DX)
    local cy = DY isa Ptr{T} ? DY : Base.cconvert(Ptr{T}, DY)
    GC.@preserve cx cy begin
        local px = DX isa Ptr{T} ? DX : Base.unsafe_convert(Ptr{T}, cx)
        local py = DY isa Ptr{T} ? DY : Base.unsafe_convert(Ptr{T}, cy)
        local nn = Int(n)
        if nn > 0 && alpha != zero(T)
            local ix_step = Int(incx)
            local iy_step = Int(incy)
            local ix = ix_step >= 0 ? 1 : 1 - (nn - 1) * ix_step
            local iy = iy_step >= 0 ? 1 : 1 - (nn - 1) * iy_step
            for _ in 1:nn
                unsafe_store!(py, unsafe_load(py, iy) + alpha * unsafe_load(px, ix), iy)
                ix += ix_step; iy += iy_step
            end
        end
    end
    return DY
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia BLAS scal! kernel replacing libblastrampoline dscal/sscal/zscal/cscal foreign calls using ccall pointer semantics" Base.unsafe_convert function _la_scal!(n::Integer, DA::T, DX::Union{Ptr{T}, AbstractArray{T}}, incx::Integer)::Union{Ptr{T}, AbstractArray{T}} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    local cx = DX isa Ptr{T} ? DX : Base.cconvert(Ptr{T}, DX)
    GC.@preserve cx begin
        local px = DX isa Ptr{T} ? DX : Base.unsafe_convert(Ptr{T}, cx)
        local nn = Int(n)
        local step = Int(incx)
        if nn > 0 && step > 0
            local ix = 1
            for _ in 1:nn
                unsafe_store!(px, DA * unsafe_load(px, ix), ix)
                ix += step
            end
        end
    end
    return DX
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia BLAS blascopy! kernel replacing libblastrampoline dcopy/scopy/zcopy/ccopy foreign calls using ccall pointer semantics" Base.unsafe_convert function _la_blascopy!(n::Integer, DX::Union{Ptr{T}, AbstractArray{T}}, incx::Integer, DY::Union{Ptr{T}, AbstractArray{T}}, incy::Integer)::Union{Ptr{T}, AbstractArray{T}} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    local cx = DX isa Ptr{T} ? DX : Base.cconvert(Ptr{T}, DX)
    local cy = DY isa Ptr{T} ? DY : Base.cconvert(Ptr{T}, DY)
    GC.@preserve cx cy begin
        local px = DX isa Ptr{T} ? DX : Base.unsafe_convert(Ptr{T}, cx)
        local py = DY isa Ptr{T} ? DY : Base.unsafe_convert(Ptr{T}, cy)
        local nn = Int(n)
        if nn > 0
            local ix_step = Int(incx)
            local iy_step = Int(incy)
            local ix = ix_step >= 0 ? 1 : 1 - (nn - 1) * ix_step
            local iy = iy_step >= 0 ? 1 : 1 - (nn - 1) * iy_step
            for _ in 1:nn
                unsafe_store!(py, unsafe_load(px, ix), iy)
                ix += ix_step; iy += iy_step
            end
        end
    end
    return DY
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia BLAS asum kernel replacing libblastrampoline dasum/sasum/dzasum/scasum foreign calls using ccall pointer semantics" Base.unsafe_convert function _la_asum(n::Integer, X::Union{Ptr{T}, AbstractArray{T}}, incx::Integer)::real(T) where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    local cx = X isa Ptr{T} ? X : Base.cconvert(Ptr{T}, X)
    return GC.@preserve cx begin
        local px = X isa Ptr{T} ? X : Base.unsafe_convert(Ptr{T}, cx)
        local R = real(T)
        local nn = Int(n)
        local step = Int(incx)
        (nn <= 0 || step <= 0) && return zero(R)
        local s = zero(R)
        local ix = 1
        for _ in 1:nn
            local v = unsafe_load(px, ix)
            s += T <: Complex ? (abs(real(v)) + abs(imag(v))) : abs(v)
            ix += step
        end
        s
    end
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia BLAS axpby! kernel replacing libblastrampoline daxpby/saxpby/zaxpby/caxpby foreign calls using ccall pointer semantics" Base.unsafe_convert function _la_axpby!(n::Integer, alpha::T, DX::Union{Ptr{T}, AbstractArray{T}}, incx::Integer, beta::T, DY::Union{Ptr{T}, AbstractArray{T}}, incy::Integer)::Union{Ptr{T}, AbstractArray{T}} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    local cx = DX isa Ptr{T} ? DX : Base.cconvert(Ptr{T}, DX)
    local cy = DY isa Ptr{T} ? DY : Base.cconvert(Ptr{T}, DY)
    GC.@preserve cx cy begin
        local px = DX isa Ptr{T} ? DX : Base.unsafe_convert(Ptr{T}, cx)
        local py = DY isa Ptr{T} ? DY : Base.unsafe_convert(Ptr{T}, cy)
        local nn = Int(n)
        if nn > 0
            local ix_step = Int(incx)
            local iy_step = Int(incy)
            local ix = ix_step >= 0 ? 1 : 1 - (nn - 1) * ix_step
            local iy = iy_step >= 0 ? 1 : 1 - (nn - 1) * iy_step
            for _ in 1:nn
                local yv = beta == zero(T) ? zero(T) : beta * unsafe_load(py, iy)
                local xv = alpha == zero(T) ? zero(T) : alpha * unsafe_load(px, ix)
                unsafe_store!(py, xv + yv, iy)
                ix += ix_step; iy += iy_step
            end
        end
    end
    return DY
end

# ---- BLAS overlays -----------------------------------------------------------------------------------

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.dot(Float64) overlay routing libblastrampoline cblas_ddot to pure Julia" LinearAlgebra.BLAS.dot @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.dot(n::Integer, DX::Union{Ptr{Float64}, AbstractArray{Float64}}, incx::Integer, DY::Union{Ptr{Float64}, AbstractArray{Float64}}, incy::Integer)::Float64 =
    _la_dot(n, DX, incx, DY, incy, false)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.dot(Float32) overlay routing libblastrampoline cblas_sdot to pure Julia" LinearAlgebra.BLAS.dot @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.dot(n::Integer, DX::Union{Ptr{Float32}, AbstractArray{Float32}}, incx::Integer, DY::Union{Ptr{Float32}, AbstractArray{Float32}}, incy::Integer)::Float32 =
    _la_dot(n, DX, incx, DY, incy, false)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.dotu(ComplexF64) overlay routing libblastrampoline cblas_zdotu to pure Julia" LinearAlgebra.BLAS.dotu @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.dotu(n::Integer, DX::Union{Ptr{ComplexF64}, AbstractArray{ComplexF64}}, incx::Integer, DY::Union{Ptr{ComplexF64}, AbstractArray{ComplexF64}}, incy::Integer)::ComplexF64 =
    _la_dot(n, DX, incx, DY, incy, false)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.dotu(ComplexF32) overlay routing libblastrampoline cblas_cdotu to pure Julia" LinearAlgebra.BLAS.dotu @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.dotu(n::Integer, DX::Union{Ptr{ComplexF32}, AbstractArray{ComplexF32}}, incx::Integer, DY::Union{Ptr{ComplexF32}, AbstractArray{ComplexF32}}, incy::Integer)::ComplexF32 =
    _la_dot(n, DX, incx, DY, incy, false)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.dotc(ComplexF64) overlay routing libblastrampoline cblas_zdotc to pure Julia" LinearAlgebra.BLAS.dotc @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.dotc(n::Integer, DX::Union{Ptr{ComplexF64}, AbstractArray{ComplexF64}}, incx::Integer, DY::Union{Ptr{ComplexF64}, AbstractArray{ComplexF64}}, incy::Integer)::ComplexF64 =
    _la_dot(n, DX, incx, DY, incy, true)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.dotc(ComplexF32) overlay routing libblastrampoline cblas_cdotc to pure Julia" LinearAlgebra.BLAS.dotc @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.dotc(n::Integer, DX::Union{Ptr{ComplexF32}, AbstractArray{ComplexF32}}, incx::Integer, DY::Union{Ptr{ComplexF32}, AbstractArray{ComplexF32}}, incy::Integer)::ComplexF32 =
    _la_dot(n, DX, incx, DY, incy, true)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.nrm2(Float64) overlay routing libblastrampoline cblas_dnrm2 to pure Julia" LinearAlgebra.BLAS.nrm2 @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.nrm2(n::Integer, X::Union{Ptr{Float64}, AbstractArray{Float64}}, incx::Integer)::Float64 =
    _la_nrm2(n, X, incx)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.nrm2(Float32) overlay routing libblastrampoline cblas_snrm2 to pure Julia" LinearAlgebra.BLAS.nrm2 @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.nrm2(n::Integer, X::Union{Ptr{Float32}, AbstractArray{Float32}}, incx::Integer)::Float32 =
    _la_nrm2(n, X, incx)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.nrm2(ComplexF64) overlay routing libblastrampoline cblas_dznrm2 to pure Julia" LinearAlgebra.BLAS.nrm2 @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.nrm2(n::Integer, X::Union{Ptr{ComplexF64}, AbstractArray{ComplexF64}}, incx::Integer)::Float64 =
    _la_nrm2(n, X, incx)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.nrm2(ComplexF32) overlay routing libblastrampoline cblas_scnrm2 to pure Julia" LinearAlgebra.BLAS.nrm2 @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.nrm2(n::Integer, X::Union{Ptr{ComplexF32}, AbstractArray{ComplexF32}}, incx::Integer)::Float32 =
    _la_nrm2(n, X, incx)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.gemm!(Float64) overlay routing libblastrampoline dgemm to pure Julia" LinearAlgebra.BLAS.gemm! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.gemm!(transA::AbstractChar, transB::AbstractChar, alpha::Union{Bool, Float64}, A::AbstractVecOrMat{Float64}, B::AbstractVecOrMat{Float64}, beta::Union{Bool, Float64}, C::AbstractVecOrMat{Float64})::AbstractVecOrMat{Float64} =
    _la_gemm!(transA, transB, alpha, A, B, beta, C)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.gemm!(Float32) overlay routing libblastrampoline sgemm to pure Julia" LinearAlgebra.BLAS.gemm! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.gemm!(transA::AbstractChar, transB::AbstractChar, alpha::Union{Bool, Float32}, A::AbstractVecOrMat{Float32}, B::AbstractVecOrMat{Float32}, beta::Union{Bool, Float32}, C::AbstractVecOrMat{Float32})::AbstractVecOrMat{Float32} =
    _la_gemm!(transA, transB, alpha, A, B, beta, C)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.gemm!(ComplexF64) overlay routing libblastrampoline zgemm to pure Julia" LinearAlgebra.BLAS.gemm! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.gemm!(transA::AbstractChar, transB::AbstractChar, alpha::Union{Bool, ComplexF64}, A::AbstractVecOrMat{ComplexF64}, B::AbstractVecOrMat{ComplexF64}, beta::Union{Bool, ComplexF64}, C::AbstractVecOrMat{ComplexF64})::AbstractVecOrMat{ComplexF64} =
    _la_gemm!(transA, transB, alpha, A, B, beta, C)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.gemm!(ComplexF32) overlay routing libblastrampoline cgemm to pure Julia" LinearAlgebra.BLAS.gemm! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.gemm!(transA::AbstractChar, transB::AbstractChar, alpha::Union{Bool, ComplexF32}, A::AbstractVecOrMat{ComplexF32}, B::AbstractVecOrMat{ComplexF32}, beta::Union{Bool, ComplexF32}, C::AbstractVecOrMat{ComplexF32})::AbstractVecOrMat{ComplexF32} =
    _la_gemm!(transA, transB, alpha, A, B, beta, C)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.gemv!(Float64) overlay routing libblastrampoline dgemv to pure Julia" LinearAlgebra.BLAS.gemv! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.gemv!(trans::AbstractChar, alpha::Union{Bool, Float64}, A::AbstractVecOrMat{Float64}, X::AbstractVector{Float64}, beta::Union{Bool, Float64}, Y::AbstractVector{Float64})::AbstractVector{Float64} =
    _la_gemv!(trans, alpha, A, X, beta, Y)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.gemv!(Float32) overlay routing libblastrampoline sgemv to pure Julia" LinearAlgebra.BLAS.gemv! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.gemv!(trans::AbstractChar, alpha::Union{Bool, Float32}, A::AbstractVecOrMat{Float32}, X::AbstractVector{Float32}, beta::Union{Bool, Float32}, Y::AbstractVector{Float32})::AbstractVector{Float32} =
    _la_gemv!(trans, alpha, A, X, beta, Y)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.gemv!(ComplexF64) overlay routing libblastrampoline zgemv to pure Julia" LinearAlgebra.BLAS.gemv! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.gemv!(trans::AbstractChar, alpha::Union{Bool, ComplexF64}, A::AbstractVecOrMat{ComplexF64}, X::AbstractVector{ComplexF64}, beta::Union{Bool, ComplexF64}, Y::AbstractVector{ComplexF64})::AbstractVector{ComplexF64} =
    _la_gemv!(trans, alpha, A, X, beta, Y)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.gemv!(ComplexF32) overlay routing libblastrampoline cgemv to pure Julia" LinearAlgebra.BLAS.gemv! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.gemv!(trans::AbstractChar, alpha::Union{Bool, ComplexF32}, A::AbstractVecOrMat{ComplexF32}, X::AbstractVector{ComplexF32}, beta::Union{Bool, ComplexF32}, Y::AbstractVector{ComplexF32})::AbstractVector{ComplexF32} =
    _la_gemv!(trans, alpha, A, X, beta, Y)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.trsm!(Float64) overlay routing libblastrampoline dtrsm to pure Julia" LinearAlgebra.BLAS.trsm! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.trsm!(side::AbstractChar, uplo::AbstractChar, transa::AbstractChar, diag::AbstractChar, alpha::Float64, A::AbstractMatrix{Float64}, B::AbstractMatrix{Float64})::AbstractMatrix{Float64} =
    _la_trsm!(side, uplo, transa, diag, alpha, A, B)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.trsm!(Float32) overlay routing libblastrampoline strsm to pure Julia" LinearAlgebra.BLAS.trsm! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.trsm!(side::AbstractChar, uplo::AbstractChar, transa::AbstractChar, diag::AbstractChar, alpha::Float32, A::AbstractMatrix{Float32}, B::AbstractMatrix{Float32})::AbstractMatrix{Float32} =
    _la_trsm!(side, uplo, transa, diag, alpha, A, B)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.trsm!(ComplexF64) overlay routing libblastrampoline ztrsm to pure Julia" LinearAlgebra.BLAS.trsm! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.trsm!(side::AbstractChar, uplo::AbstractChar, transa::AbstractChar, diag::AbstractChar, alpha::ComplexF64, A::AbstractMatrix{ComplexF64}, B::AbstractMatrix{ComplexF64})::AbstractMatrix{ComplexF64} =
    _la_trsm!(side, uplo, transa, diag, alpha, A, B)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.trsm!(ComplexF32) overlay routing libblastrampoline ctrsm to pure Julia" LinearAlgebra.BLAS.trsm! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.trsm!(side::AbstractChar, uplo::AbstractChar, transa::AbstractChar, diag::AbstractChar, alpha::ComplexF32, A::AbstractMatrix{ComplexF32}, B::AbstractMatrix{ComplexF32})::AbstractMatrix{ComplexF32} =
    _la_trsm!(side, uplo, transa, diag, alpha, A, B)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.trsv!(Float64) overlay routing libblastrampoline dtrsv to pure Julia" LinearAlgebra.BLAS.trsv! @consistent_overlay METHOD_TABLE function LinearAlgebra.BLAS.trsv!(uplo::AbstractChar, trans::AbstractChar, diag::AbstractChar, A::AbstractMatrix{Float64}, x::AbstractVector{Float64})::AbstractVector{Float64}
    return _la_trsv!(uplo, trans, diag, A, x)
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.trsv!(Float32) overlay routing libblastrampoline strsv to pure Julia" LinearAlgebra.BLAS.trsv! @consistent_overlay METHOD_TABLE function LinearAlgebra.BLAS.trsv!(uplo::AbstractChar, trans::AbstractChar, diag::AbstractChar, A::AbstractMatrix{Float32}, x::AbstractVector{Float32})::AbstractVector{Float32}
    return _la_trsv!(uplo, trans, diag, A, x)
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.trsv!(ComplexF64) overlay routing libblastrampoline ztrsv to pure Julia" LinearAlgebra.BLAS.trsv! @consistent_overlay METHOD_TABLE function LinearAlgebra.BLAS.trsv!(uplo::AbstractChar, trans::AbstractChar, diag::AbstractChar, A::AbstractMatrix{ComplexF64}, x::AbstractVector{ComplexF64})::AbstractVector{ComplexF64}
    return _la_trsv!(uplo, trans, diag, A, x)
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.trsv!(ComplexF32) overlay routing libblastrampoline ctrsv to pure Julia" LinearAlgebra.BLAS.trsv! @consistent_overlay METHOD_TABLE function LinearAlgebra.BLAS.trsv!(uplo::AbstractChar, trans::AbstractChar, diag::AbstractChar, A::AbstractMatrix{ComplexF32}, x::AbstractVector{ComplexF32})::AbstractVector{ComplexF32}
    return _la_trsv!(uplo, trans, diag, A, x)
end

# ---- LAPACK overlays ---------------------------------------------------------------------------------

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.getrf!(Float64) overlay routing libblastrampoline dgetrf to pure Julia" LinearAlgebra.LAPACK.getrf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.getrf!(A::AbstractMatrix{Float64}, ipiv::AbstractVector{Int64})::Tuple{AbstractMatrix{Float64}, AbstractVector{Int64}, Int64} =
    _la_getrf!(A, ipiv, true)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.getrf!(Float32) overlay routing libblastrampoline sgetrf to pure Julia" LinearAlgebra.LAPACK.getrf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.getrf!(A::AbstractMatrix{Float32}, ipiv::AbstractVector{Int64})::Tuple{AbstractMatrix{Float32}, AbstractVector{Int64}, Int64} =
    _la_getrf!(A, ipiv, true)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.getrf!(ComplexF64) overlay routing libblastrampoline zgetrf to pure Julia" LinearAlgebra.LAPACK.getrf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.getrf!(A::AbstractMatrix{ComplexF64}, ipiv::AbstractVector{Int64})::Tuple{AbstractMatrix{ComplexF64}, AbstractVector{Int64}, Int64} =
    _la_getrf!(A, ipiv, true)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.getrf!(ComplexF32) overlay routing libblastrampoline cgetrf to pure Julia" LinearAlgebra.LAPACK.getrf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.getrf!(A::AbstractMatrix{ComplexF32}, ipiv::AbstractVector{Int64})::Tuple{AbstractMatrix{ComplexF32}, AbstractVector{Int64}, Int64} =
    _la_getrf!(A, ipiv, true)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "keyword-argument LAPACK.getrf!(Float64; check) overlay routing libblastrampoline dgetrf to pure Julia" Core.kwcall @consistent_overlay METHOD_TABLE function Core.kwcall(kwargs::NamedTuple, ::typeof(LinearAlgebra.LAPACK.getrf!), A::AbstractMatrix{Float64}, ipiv::AbstractVector{Int64})::Tuple{AbstractMatrix{Float64}, AbstractVector{Int64}, Int64}
    local check = haskey(kwargs, :check) ? (kwargs[:check]::Bool) : true
    return _la_getrf!(A, ipiv, check)
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "keyword-argument LAPACK.getrf!(Float32; check) overlay routing libblastrampoline sgetrf to pure Julia" Core.kwcall @consistent_overlay METHOD_TABLE function Core.kwcall(kwargs::NamedTuple, ::typeof(LinearAlgebra.LAPACK.getrf!), A::AbstractMatrix{Float32}, ipiv::AbstractVector{Int64})::Tuple{AbstractMatrix{Float32}, AbstractVector{Int64}, Int64}
    local check = haskey(kwargs, :check) ? (kwargs[:check]::Bool) : true
    return _la_getrf!(A, ipiv, check)
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "keyword-argument LAPACK.getrf!(ComplexF64; check) overlay routing libblastrampoline zgetrf to pure Julia" Core.kwcall @consistent_overlay METHOD_TABLE function Core.kwcall(kwargs::NamedTuple, ::typeof(LinearAlgebra.LAPACK.getrf!), A::AbstractMatrix{ComplexF64}, ipiv::AbstractVector{Int64})::Tuple{AbstractMatrix{ComplexF64}, AbstractVector{Int64}, Int64}
    local check = haskey(kwargs, :check) ? (kwargs[:check]::Bool) : true
    return _la_getrf!(A, ipiv, check)
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "keyword-argument LAPACK.getrf!(ComplexF32; check) overlay routing libblastrampoline cgetrf to pure Julia" Core.kwcall @consistent_overlay METHOD_TABLE function Core.kwcall(kwargs::NamedTuple, ::typeof(LinearAlgebra.LAPACK.getrf!), A::AbstractMatrix{ComplexF32}, ipiv::AbstractVector{Int64})::Tuple{AbstractMatrix{ComplexF32}, AbstractVector{Int64}, Int64}
    local check = haskey(kwargs, :check) ? (kwargs[:check]::Bool) : true
    return _la_getrf!(A, ipiv, check)
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.getrs!(Float64) overlay routing libblastrampoline dgetrs to pure Julia" LinearAlgebra.LAPACK.getrs! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.getrs!(trans::AbstractChar, A::AbstractMatrix{Float64}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{Float64})::AbstractVecOrMat{Float64} =
    _la_getrs!(trans, A, ipiv, B)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.getrs!(Float32) overlay routing libblastrampoline sgetrs to pure Julia" LinearAlgebra.LAPACK.getrs! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.getrs!(trans::AbstractChar, A::AbstractMatrix{Float32}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{Float32})::AbstractVecOrMat{Float32} =
    _la_getrs!(trans, A, ipiv, B)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.getrs!(ComplexF64) overlay routing libblastrampoline zgetrs to pure Julia" LinearAlgebra.LAPACK.getrs! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.getrs!(trans::AbstractChar, A::AbstractMatrix{ComplexF64}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{ComplexF64})::AbstractVecOrMat{ComplexF64} =
    _la_getrs!(trans, A, ipiv, B)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.getrs!(ComplexF32) overlay routing libblastrampoline cgetrs to pure Julia" LinearAlgebra.LAPACK.getrs! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.getrs!(trans::AbstractChar, A::AbstractMatrix{ComplexF32}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{ComplexF32})::AbstractVecOrMat{ComplexF32} =
    _la_getrs!(trans, A, ipiv, B)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.potrf!(Float64) overlay routing libblastrampoline dpotrf to pure Julia" LinearAlgebra.LAPACK.potrf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.potrf!(uplo::AbstractChar, A::AbstractMatrix{Float64})::Tuple{AbstractMatrix{Float64}, Int64} =
    _la_potrf!(uplo, A)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.potrf!(Float32) overlay routing libblastrampoline spotrf to pure Julia" LinearAlgebra.LAPACK.potrf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.potrf!(uplo::AbstractChar, A::AbstractMatrix{Float32})::Tuple{AbstractMatrix{Float32}, Int64} =
    _la_potrf!(uplo, A)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.potrf!(ComplexF64) overlay routing libblastrampoline zpotrf to pure Julia" LinearAlgebra.LAPACK.potrf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.potrf!(uplo::AbstractChar, A::AbstractMatrix{ComplexF64})::Tuple{AbstractMatrix{ComplexF64}, Int64} =
    _la_potrf!(uplo, A)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.potrf!(ComplexF32) overlay routing libblastrampoline cpotrf to pure Julia" LinearAlgebra.LAPACK.potrf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.potrf!(uplo::AbstractChar, A::AbstractMatrix{ComplexF32})::Tuple{AbstractMatrix{ComplexF32}, Int64} =
    _la_potrf!(uplo, A)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.potrs!(Float64) overlay routing libblastrampoline dpotrs to pure Julia" LinearAlgebra.LAPACK.potrs! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.potrs!(uplo::AbstractChar, A::AbstractMatrix{Float64}, B::AbstractVecOrMat{Float64})::AbstractVecOrMat{Float64} =
    _la_potrs!(uplo, A, B)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.potrs!(Float32) overlay routing libblastrampoline spotrs to pure Julia" LinearAlgebra.LAPACK.potrs! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.potrs!(uplo::AbstractChar, A::AbstractMatrix{Float32}, B::AbstractVecOrMat{Float32})::AbstractVecOrMat{Float32} =
    _la_potrs!(uplo, A, B)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.potrs!(ComplexF64) overlay routing libblastrampoline zpotrs to pure Julia" LinearAlgebra.LAPACK.potrs! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.potrs!(uplo::AbstractChar, A::AbstractMatrix{ComplexF64}, B::AbstractVecOrMat{ComplexF64})::AbstractVecOrMat{ComplexF64} =
    _la_potrs!(uplo, A, B)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.potrs!(ComplexF32) overlay routing libblastrampoline cpotrs to pure Julia" LinearAlgebra.LAPACK.potrs! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.potrs!(uplo::AbstractChar, A::AbstractMatrix{ComplexF32}, B::AbstractVecOrMat{ComplexF32})::AbstractVecOrMat{ComplexF32} =
    _la_potrs!(uplo, A, B)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.trtrs!(Float64) overlay routing libblastrampoline dtrtrs to pure Julia" LinearAlgebra.LAPACK.trtrs! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.trtrs!(uplo::AbstractChar, trans::AbstractChar, diag::AbstractChar, A::AbstractMatrix{Float64}, B::AbstractVecOrMat{Float64})::AbstractVecOrMat{Float64} =
    _la_trtrs!(uplo, trans, diag, A, B)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.trtrs!(Float32) overlay routing libblastrampoline strtrs to pure Julia" LinearAlgebra.LAPACK.trtrs! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.trtrs!(uplo::AbstractChar, trans::AbstractChar, diag::AbstractChar, A::AbstractMatrix{Float32}, B::AbstractVecOrMat{Float32})::AbstractVecOrMat{Float32} =
    _la_trtrs!(uplo, trans, diag, A, B)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.trtrs!(ComplexF64) overlay routing libblastrampoline ztrtrs to pure Julia" LinearAlgebra.LAPACK.trtrs! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.trtrs!(uplo::AbstractChar, trans::AbstractChar, diag::AbstractChar, A::AbstractMatrix{ComplexF64}, B::AbstractVecOrMat{ComplexF64})::AbstractVecOrMat{ComplexF64} =
    _la_trtrs!(uplo, trans, diag, A, B)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.trtrs!(ComplexF32) overlay routing libblastrampoline ctrtrs to pure Julia" LinearAlgebra.LAPACK.trtrs! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.trtrs!(uplo::AbstractChar, trans::AbstractChar, diag::AbstractChar, A::AbstractMatrix{ComplexF32}, B::AbstractVecOrMat{ComplexF32})::AbstractVecOrMat{ComplexF32} =
    _la_trtrs!(uplo, trans, diag, A, B)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.geqrt!(Float64) overlay routing libblastrampoline dgeqrt to pure Julia" LinearAlgebra.LAPACK.geqrt! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.geqrt!(A::AbstractMatrix{Float64}, T::AbstractMatrix{Float64})::Tuple{AbstractMatrix{Float64}, AbstractMatrix{Float64}} =
    _la_geqrt!(A, T)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.geqrt!(Float32) overlay routing libblastrampoline sgeqrt to pure Julia" LinearAlgebra.LAPACK.geqrt! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.geqrt!(A::AbstractMatrix{Float32}, T::AbstractMatrix{Float32})::Tuple{AbstractMatrix{Float32}, AbstractMatrix{Float32}} =
    _la_geqrt!(A, T)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.geqrt!(ComplexF64) overlay routing libblastrampoline zgeqrt to pure Julia" LinearAlgebra.LAPACK.geqrt! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.geqrt!(A::AbstractMatrix{ComplexF64}, T::AbstractMatrix{ComplexF64})::Tuple{AbstractMatrix{ComplexF64}, AbstractMatrix{ComplexF64}} =
    _la_geqrt!(A, T)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.geqrt!(ComplexF32) overlay routing libblastrampoline cgeqrt to pure Julia" LinearAlgebra.LAPACK.geqrt! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.geqrt!(A::AbstractMatrix{ComplexF32}, T::AbstractMatrix{ComplexF32})::Tuple{AbstractMatrix{ComplexF32}, AbstractMatrix{ComplexF32}} =
    _la_geqrt!(A, T)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gemqrt!(Float64) overlay routing libblastrampoline dgemqrt to pure Julia" LinearAlgebra.LAPACK.gemqrt! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gemqrt!(side::AbstractChar, trans::AbstractChar, V::AbstractMatrix{Float64}, T::AbstractMatrix{Float64}, C::AbstractVecOrMat{Float64})::AbstractVecOrMat{Float64} =
    _la_gemqrt!(side, trans, V, T, C)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gemqrt!(Float32) overlay routing libblastrampoline sgemqrt to pure Julia" LinearAlgebra.LAPACK.gemqrt! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gemqrt!(side::AbstractChar, trans::AbstractChar, V::AbstractMatrix{Float32}, T::AbstractMatrix{Float32}, C::AbstractVecOrMat{Float32})::AbstractVecOrMat{Float32} =
    _la_gemqrt!(side, trans, V, T, C)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gemqrt!(ComplexF64) overlay routing libblastrampoline zgemqrt to pure Julia" LinearAlgebra.LAPACK.gemqrt! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gemqrt!(side::AbstractChar, trans::AbstractChar, V::AbstractMatrix{ComplexF64}, T::AbstractMatrix{ComplexF64}, C::AbstractVecOrMat{ComplexF64})::AbstractVecOrMat{ComplexF64} =
    _la_gemqrt!(side, trans, V, T, C)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gemqrt!(ComplexF32) overlay routing libblastrampoline cgemqrt to pure Julia" LinearAlgebra.LAPACK.gemqrt! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gemqrt!(side::AbstractChar, trans::AbstractChar, V::AbstractMatrix{ComplexF32}, T::AbstractMatrix{ComplexF32}, C::AbstractVecOrMat{ComplexF32})::AbstractVecOrMat{ComplexF32} =
    _la_gemqrt!(side, trans, V, T, C)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.geqrf!(Float64) overlay routing libblastrampoline dgeqrf to pure Julia" LinearAlgebra.LAPACK.geqrf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.geqrf!(A::AbstractMatrix{Float64}, tau::AbstractVector{Float64})::Tuple{AbstractMatrix{Float64}, AbstractVector{Float64}} =
    _la_geqrf!(A, tau)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.geqrf!(Float32) overlay routing libblastrampoline sgeqrf to pure Julia" LinearAlgebra.LAPACK.geqrf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.geqrf!(A::AbstractMatrix{Float32}, tau::AbstractVector{Float32})::Tuple{AbstractMatrix{Float32}, AbstractVector{Float32}} =
    _la_geqrf!(A, tau)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.geqrf!(ComplexF64) overlay routing libblastrampoline zgeqrf to pure Julia" LinearAlgebra.LAPACK.geqrf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.geqrf!(A::AbstractMatrix{ComplexF64}, tau::AbstractVector{ComplexF64})::Tuple{AbstractMatrix{ComplexF64}, AbstractVector{ComplexF64}} =
    _la_geqrf!(A, tau)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.geqrf!(ComplexF32) overlay routing libblastrampoline cgeqrf to pure Julia" LinearAlgebra.LAPACK.geqrf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.geqrf!(A::AbstractMatrix{ComplexF32}, tau::AbstractVector{ComplexF32})::Tuple{AbstractMatrix{ComplexF32}, AbstractVector{ComplexF32}} =
    _la_geqrf!(A, tau)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.ormqr!(Float64) overlay routing libblastrampoline dormqr to pure Julia" LinearAlgebra.LAPACK.ormqr! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.ormqr!(side::AbstractChar, trans::AbstractChar, A::AbstractMatrix{Float64}, tau::AbstractVector{Float64}, C::AbstractVecOrMat{Float64})::AbstractVecOrMat{Float64} =
    _la_ormqr!(side, trans, A, tau, C)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.ormqr!(Float32) overlay routing libblastrampoline sormqr to pure Julia" LinearAlgebra.LAPACK.ormqr! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.ormqr!(side::AbstractChar, trans::AbstractChar, A::AbstractMatrix{Float32}, tau::AbstractVector{Float32}, C::AbstractVecOrMat{Float32})::AbstractVecOrMat{Float32} =
    _la_ormqr!(side, trans, A, tau, C)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.ormqr!(ComplexF64) overlay routing libblastrampoline zunmqr to pure Julia" LinearAlgebra.LAPACK.ormqr! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.ormqr!(side::AbstractChar, trans::AbstractChar, A::AbstractMatrix{ComplexF64}, tau::AbstractVector{ComplexF64}, C::AbstractVecOrMat{ComplexF64})::AbstractVecOrMat{ComplexF64} =
    _la_ormqr!(side, trans, A, tau, C)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.ormqr!(ComplexF32) overlay routing libblastrampoline cunmqr to pure Julia" LinearAlgebra.LAPACK.ormqr! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.ormqr!(side::AbstractChar, trans::AbstractChar, A::AbstractMatrix{ComplexF32}, tau::AbstractVector{ComplexF32}, C::AbstractVecOrMat{ComplexF32})::AbstractVecOrMat{ComplexF32} =
    _la_ormqr!(side, trans, A, tau, C)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK lacpy! kernel replacing libblastrampoline dlacpy/slacpy/zlacpy/clacpy foreign calls" Base.size function _la_lacpy!(B::AbstractMatrix{T}, A::AbstractMatrix{T}, uplo::AbstractChar)::AbstractMatrix{T} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(A, B)
    LinearAlgebra.chkstride1(A, B)
    uplo = uppercase(Char(uplo))
    local m, n = size(A)
    local m1, n1 = size(B)
    if uplo == 'U'
        LinearAlgebra.LAPACK.lacpy_size_check((m1, n1), (n < m ? n : m, n))
        @inbounds for j in 1:n
            local lim = j < m ? j : m
            for i in 1:lim
                B[i, j] = A[i, j]
            end
        end
    elseif uplo == 'L'
        LinearAlgebra.LAPACK.lacpy_size_check((m1, n1), (m, m < n ? m : n))
        @inbounds for j in 1:(m < n ? m : n)
            for i in j:m
                B[i, j] = A[i, j]
            end
        end
    else
        LinearAlgebra.LAPACK.lacpy_size_check((m1, n1), (m, n))
        @inbounds for j in 1:n, i in 1:m
            B[i, j] = A[i, j]
        end
    end
    return B
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.lacpy!(Float64) overlay routing libblastrampoline dlacpy to pure Julia" LinearAlgebra.LAPACK.lacpy! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.lacpy!(B::AbstractMatrix{Float64}, A::AbstractMatrix{Float64}, uplo::AbstractChar)::AbstractMatrix{Float64} =
    _la_lacpy!(B, A, uplo)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.lacpy!(Float32) overlay routing libblastrampoline slacpy to pure Julia" LinearAlgebra.LAPACK.lacpy! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.lacpy!(B::AbstractMatrix{Float32}, A::AbstractMatrix{Float32}, uplo::AbstractChar)::AbstractMatrix{Float32} =
    _la_lacpy!(B, A, uplo)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.lacpy!(ComplexF64) overlay routing libblastrampoline zlacpy to pure Julia" LinearAlgebra.LAPACK.lacpy! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.lacpy!(B::AbstractMatrix{ComplexF64}, A::AbstractMatrix{ComplexF64}, uplo::AbstractChar)::AbstractMatrix{ComplexF64} =
    _la_lacpy!(B, A, uplo)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.lacpy!(ComplexF32) overlay routing libblastrampoline clacpy to pure Julia" LinearAlgebra.LAPACK.lacpy! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.lacpy!(B::AbstractMatrix{ComplexF32}, A::AbstractMatrix{ComplexF32}, uplo::AbstractChar)::AbstractMatrix{ComplexF32} =
    _la_lacpy!(B, A, uplo)

# ---- Additional Pure-Julia LAPACK kernels (v0.8.0 SciML / full LinearAlgebra) ------------------------

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK trtri! kernel replacing libblastrampoline dtrtri/strtri/ztrtri/ctrtri foreign calls" LinearAlgebra.checksquare function _la_trtri!(uplo::AbstractChar, diag::AbstractChar, A::AbstractMatrix{T})::AbstractMatrix{T} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(A)
    LinearAlgebra.chkstride1(A)
    local n = LinearAlgebra.checksquare(A)
    LinearAlgebra.BLAS.chkuplo(uplo)
    LinearAlgebra.LAPACK.chkdiag(diag)
    local unit = diag == 'U'
    # LAPACK looks for a zero on the diagonal, the first of them, before it changes anything (dtrtri.f, "Check for singularity"),
    # and Julia's trtri! and getri! throw its number as LAPACK's (lapack.jl:34 chklapackerror)
    unit || for i in 1:n; iszero(@inbounds A[i, i]) && throw(LinearAlgebra.LAPACKException(i)); end
    if uplo == 'U'
        @inbounds for j in 1:n
            local ajj::T
            if !unit
                local d = A[j, j]
                local invd = inv(d)
                A[j, j] = invd
                ajj = -invd
            else
                ajj = -one(T)
            end
            for i in 1:(j - 1)
                local s = unit ? A[i, j] : A[i, i] * A[i, j]
                for k in (i + 1):(j - 1)
                    s += A[i, k] * A[k, j]
                end
                A[i, j] = s * ajj
            end
        end
    else
        @inbounds for j in n:-1:1
            local ajj::T
            if !unit
                local d = A[j, j]
                local invd = inv(d)
                A[j, j] = invd
                ajj = -invd
            else
                ajj = -one(T)
            end
            for i in n:-1:(j + 1)
                local s = unit ? A[i, j] : A[i, i] * A[i, j]
                for k in (j + 1):(i - 1)
                    s += A[i, k] * A[k, j]
                end
                A[i, j] = s * ajj
            end
        end
    end
    return A
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK getri! kernel replacing libblastrampoline dgetri/sgetri/zgetri/cgetri foreign calls" LinearAlgebra.checksquare function _la_getri!(A::AbstractMatrix{T}, ipiv::AbstractVector{Int64})::AbstractMatrix{T} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(A, ipiv)
    LinearAlgebra.chkstride1(A, ipiv)
    local n = LinearAlgebra.checksquare(A)
    n != length(ipiv) && throw(DimensionMismatch(lazy"ipiv has length $(length(ipiv)), but needs $n"))
    n == 0 && return A
    _la_trtri!('U', 'N', A)
    local work = Vector{T}(undef, n)
    @inbounds for j in n:-1:1
        for i in (j + 1):n
            work[i] = A[i, j]
            A[i, j] = zero(T)
        end
        if j < n
            for i in 1:n
                local s = A[i, j]
                for k in (j + 1):n
                    s -= A[i, k] * work[k]
                end
                A[i, j] = s
            end
        end
    end
    @inbounds for j in (n - 1):-1:1
        local jp = Int(ipiv[j])
        if jp != j
            for i in 1:n
                local tmp = A[i, j]
                A[i, j] = A[i, jp]
                A[i, jp] = tmp
            end
        end
    end
    return A
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "the sizes a tridiagonal factorization is given, checked as LinearAlgebra's own gttrf! does" Base.length function _la_check_tridiagonal(dl::AbstractVector{T}, d::AbstractVector{T}, du::AbstractVector{T})::Int where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(dl, d, du)
    LinearAlgebra.chkstride1(dl, d, du)
    local n = length(d)
    length(dl) != n - 1 && throw(DimensionMismatch(lazy"subdiagonal has length $(length(dl)), but should be $(n - 1)"))
    length(du) != n - 1 && throw(DimensionMismatch(lazy"superdiagonal has length $(length(du)), but should be $(n - 1)"))
    return n
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "the sizes a tridiagonal solve is given, checked as LinearAlgebra's own gttrs! does" Base.size function _la_check_tridiagonal(dl::AbstractVector{T}, d::AbstractVector{T}, du::AbstractVector{T}, B::AbstractVecOrMat{T})::Int where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(B)
    LinearAlgebra.chkstride1(B)
    local n = _la_check_tridiagonal(dl, d, du)
    n != size(B, 1) && throw(DimensionMismatch(lazy"B has leading dimension $(size(B, 1)), but should have $n"))
    return n
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "the sizes a triangular solve is given, checked as LinearAlgebra's own trsv! does" Base.length function _la_trsv!(uplo::AbstractChar, trans::AbstractChar, diag::AbstractChar, A::AbstractMatrix{T}, x::AbstractVector{T})::AbstractVector{T} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.BLAS.chkuplo(uplo)
    LinearAlgebra.require_one_based_indexing(A, x)
    local n = LinearAlgebra.checksquare(A)
    n != length(x) && throw(DimensionMismatch(lazy"size of A is $n != length(x) = $(length(x))"))
    LinearAlgebra.chkstride1(A)
    _la_trsolve_vec!(uplo, trans, diag, A, x, 1)
    return x
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK gttrf! tridiagonal LU kernel replacing libblastrampoline dgttrf/sgttrf/zgttrf/cgttrf foreign calls" Base.similar function _la_gttrf!(dl::AbstractVector{T}, d::AbstractVector{T}, du::AbstractVector{T})::Tuple{AbstractVector{T}, AbstractVector{T}, AbstractVector{T}, Any, Any} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    local n = length(d)
    local du2 = similar(d, max(0, n - 2))
    local ipiv = similar(d, Int64, n)
    @inbounds for i in 1:n
        ipiv[i] = Int64(i)
    end
    @inbounds for i in 1:length(du2)
        du2[i] = zero(T)
    end
    local cabs1(z) = abs(real(z)) + abs(imag(z))
    @inbounds for i in 1:(n - 1)
        if cabs1(d[i]) >= cabs1(dl[i])
            if !iszero(d[i])
                local fact = dl[i] / d[i]
                dl[i] = fact
                d[i + 1] -= fact * du[i]
            end
        else
            local fact = d[i] / dl[i]
            d[i] = dl[i]
            dl[i] = fact
            local temp = du[i]
            du[i] = d[i + 1]
            d[i + 1] = temp - fact * d[i + 1]
            if i < n - 1
                du2[i] = du[i + 1]
                du[i + 1] = -fact * du[i + 1]
            end
            ipiv[i] = Int64(i + 1)
        end
    end
    @inbounds for i in 1:n
        iszero(d[i]) && throw(LinearAlgebra.LAPACKException(i))
    end
    return dl, d, du, du2, ipiv
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK gttrs! tridiagonal solve kernel replacing libblastrampoline dgttrs/sgttrs/zgttrs/cgttrs foreign calls" Base.size function _la_gttrs!(trans::AbstractChar, dl::AbstractVector{T}, d::AbstractVector{T}, du::AbstractVector{T}, du2::AbstractVector{T}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{T})::AbstractVecOrMat{T} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.LAPACK.chktrans(trans)
    local n = length(d)
    local nrhs = B isa AbstractVector ? 1 : size(B, 2)
    (n == 0 || nrhs == 0) && return B
    local _getB(i::Int, j::Int) = B isa AbstractVector ? @inbounds(B[i]) : @inbounds(B[i, j])
    local _setB!(i::Int, j::Int, v::T) = B isa AbstractVector ? (@inbounds B[i] = v) : (@inbounds B[i, j] = v)
    if trans == 'N'
        @inbounds for j in 1:nrhs
            for i in 1:(n - 1)
                if ipiv[i] == i
                    _setB!(i + 1, j, _getB(i + 1, j) - dl[i] * _getB(i, j))
                else
                    local temp = _getB(i, j)
                    _setB!(i, j, _getB(i + 1, j))
                    _setB!(i + 1, j, temp - dl[i] * _getB(i, j))
                end
            end
            _setB!(n, j, _getB(n, j) / d[n])
            if n > 1
                _setB!(n - 1, j, (_getB(n - 1, j) - du[n - 1] * _getB(n, j)) / d[n - 1])
            end
            for i in (n - 2):-1:1
                _setB!(i, j, (_getB(i, j) - du[i] * _getB(i + 1, j) - du2[i] * _getB(i + 2, j)) / d[i])
            end
        end
    else
        local isconj = trans == 'C' || trans == 'c'
        local op(v::T) = isconj ? conj(v) : v
        @inbounds for j in 1:nrhs
            _setB!(1, j, _getB(1, j) / op(d[1]))
            if n > 1
                _setB!(2, j, (_getB(2, j) - op(du[1]) * _getB(1, j)) / op(d[2]))
            end
            for i in 3:n
                _setB!(i, j, (_getB(i, j) - op(du[i - 1]) * _getB(i - 1, j) - op(du2[i - 2]) * _getB(i - 2, j)) / op(d[i]))
            end
            for i in (n - 1):-1:1
                if ipiv[i] == i
                    _setB!(i, j, _getB(i, j) - op(dl[i]) * _getB(i + 1, j))
                else
                    local temp = _getB(i + 1, j)
                    _setB!(i + 1, j, _getB(i, j) - op(dl[i]) * temp)
                    _setB!(i, j, temp)
                end
            end
        end
    end
    return B
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK gtsv! kernel replacing libblastrampoline dgtsv/sgtsv/zgtsv/cgtsv foreign calls" Base.AbstractVector function _la_gtsv!(dl::AbstractVector{T}, d::AbstractVector{T}, du::AbstractVector{T}, B::AbstractVecOrMat{T})::AbstractVecOrMat{T} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(dl, d, du, B)
    LinearAlgebra.chkstride1(B, dl, d, du)
    local n = length(d)
    !(n >= length(dl) >= n - 1) && throw(DimensionMismatch(lazy"subdiagonal has length $(length(dl)), but should be $n or $(n - 1)"))
    !(n >= length(du) >= n - 1) && throw(DimensionMismatch(lazy"superdiagonal has length $(length(du)), but should be $n or $(n - 1)"))
    n != size(B, 1) && throw(DimensionMismatch(lazy"B has leading dimension $(size(B, 1)), but should have $n"))
    n == 0 && return B
    local dl_, d_, du_, du2, ipiv = _la_gttrf!(dl, d, du)
    return _la_gttrs!('N', dl_, d_, du_, du2, ipiv, B)
end

# (`ipiv` is of any type, as LAPACK's pointer to it is: Julia 1.14 would narrow what the caller knows of it by the type written here)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK gesv! in-place kernel replacing libblastrampoline dgesv/sgesv/zgesv/cgesv foreign calls" LinearAlgebra.LAPACKException function _la_gesv_inplace!(A::AbstractMatrix{T}, ipiv::Any, B::AbstractVecOrMat{T})::Nothing where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(A, B)
    LinearAlgebra.chkstride1(A, B)
    local n = LinearAlgebra.checksquare(A)
    size(B, 1) != n && throw(DimensionMismatch(lazy"B has leading dimension $(size(B, 1)), but needs $n"))
    # (dgesv's info is thrown as it is, and A is not looked through for a NaN, as LAPACK.gesv! has them)
    local _, _, info = _la_getrf!(A, ipiv, false)
    info > 0 && throw(LinearAlgebra.LAPACKException(info))
    _la_getrs!('N', A, ipiv, B)
    return nothing
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK posv! in-place kernel replacing libblastrampoline dposv/sposv/zposv/cposv foreign calls" LinearAlgebra.PosDefException function _la_posv_inplace!(uplo::AbstractChar, A::AbstractMatrix{T}, B::AbstractVecOrMat{T})::Nothing where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(A, B)
    LinearAlgebra.chkstride1(A, B)
    local n = LinearAlgebra.checksquare(A)
    LinearAlgebra.BLAS.chkuplo(uplo)
    size(B, 1) != n && throw(DimensionMismatch(lazy"first dimension of B, $(size(B, 1)), and size of A, ($n,$n), must match!"))
    local _, info = _la_potrf!(uplo, A)
    info > 0 && throw(LinearAlgebra.PosDefException(info))
    _la_potrs!(uplo, A, B)
    return nothing
end

# ---- Additional LAPACK overlays ----------------------------------------------------------------------

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.trtri!(Float64) overlay routing libblastrampoline dtrtri to pure Julia" LinearAlgebra.LAPACK.trtri! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.trtri!(uplo::AbstractChar, diag::AbstractChar, A::AbstractMatrix{Float64})::AbstractMatrix{Float64} = _la_trtri!(uplo, diag, A)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.trtri!(Float32) overlay routing libblastrampoline strtri to pure Julia" LinearAlgebra.LAPACK.trtri! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.trtri!(uplo::AbstractChar, diag::AbstractChar, A::AbstractMatrix{Float32})::AbstractMatrix{Float32} = _la_trtri!(uplo, diag, A)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.trtri!(ComplexF64) overlay routing libblastrampoline ztrtri to pure Julia" LinearAlgebra.LAPACK.trtri! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.trtri!(uplo::AbstractChar, diag::AbstractChar, A::AbstractMatrix{ComplexF64})::AbstractMatrix{ComplexF64} = _la_trtri!(uplo, diag, A)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.trtri!(ComplexF32) overlay routing libblastrampoline ctrtri to pure Julia" LinearAlgebra.LAPACK.trtri! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.trtri!(uplo::AbstractChar, diag::AbstractChar, A::AbstractMatrix{ComplexF32})::AbstractMatrix{ComplexF32} = _la_trtri!(uplo, diag, A)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.getri!(Float64) overlay routing libblastrampoline dgetri to pure Julia" LinearAlgebra.LAPACK.getri! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.getri!(A::AbstractMatrix{Float64}, ipiv::AbstractVector{Int64})::AbstractMatrix{Float64} = _la_getri!(A, ipiv)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.getri!(Float32) overlay routing libblastrampoline sgetri to pure Julia" LinearAlgebra.LAPACK.getri! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.getri!(A::AbstractMatrix{Float32}, ipiv::AbstractVector{Int64})::AbstractMatrix{Float32} = _la_getri!(A, ipiv)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.getri!(ComplexF64) overlay routing libblastrampoline zgetri to pure Julia" LinearAlgebra.LAPACK.getri! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.getri!(A::AbstractMatrix{ComplexF64}, ipiv::AbstractVector{Int64})::AbstractMatrix{ComplexF64} = _la_getri!(A, ipiv)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.getri!(ComplexF32) overlay routing libblastrampoline cgetri to pure Julia" LinearAlgebra.LAPACK.getri! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.getri!(A::AbstractMatrix{ComplexF32}, ipiv::AbstractVector{Int64})::AbstractMatrix{ComplexF32} = _la_getri!(A, ipiv)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gttrf!(Float64) overlay routing libblastrampoline dgttrf to pure Julia" LinearAlgebra.LAPACK.gttrf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gttrf!(dl::AbstractVector{Float64}, d::AbstractVector{Float64}, du::AbstractVector{Float64})::Tuple{AbstractVector{Float64}, AbstractVector{Float64}, AbstractVector{Float64}, Any, Any} = (_la_check_tridiagonal(dl, d, du); _la_gttrf!(dl, d, du))
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gttrf!(Float32) overlay routing libblastrampoline sgttrf to pure Julia" LinearAlgebra.LAPACK.gttrf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gttrf!(dl::AbstractVector{Float32}, d::AbstractVector{Float32}, du::AbstractVector{Float32})::Tuple{AbstractVector{Float32}, AbstractVector{Float32}, AbstractVector{Float32}, Any, Any} = (_la_check_tridiagonal(dl, d, du); _la_gttrf!(dl, d, du))
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gttrf!(ComplexF64) overlay routing libblastrampoline zgttrf to pure Julia" LinearAlgebra.LAPACK.gttrf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gttrf!(dl::AbstractVector{ComplexF64}, d::AbstractVector{ComplexF64}, du::AbstractVector{ComplexF64})::Tuple{AbstractVector{ComplexF64}, AbstractVector{ComplexF64}, AbstractVector{ComplexF64}, Any, Any} = (_la_check_tridiagonal(dl, d, du); _la_gttrf!(dl, d, du))
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gttrf!(ComplexF32) overlay routing libblastrampoline cgttrf to pure Julia" LinearAlgebra.LAPACK.gttrf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gttrf!(dl::AbstractVector{ComplexF32}, d::AbstractVector{ComplexF32}, du::AbstractVector{ComplexF32})::Tuple{AbstractVector{ComplexF32}, AbstractVector{ComplexF32}, AbstractVector{ComplexF32}, Any, Any} = (_la_check_tridiagonal(dl, d, du); _la_gttrf!(dl, d, du))

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gttrs!(Float64) overlay routing libblastrampoline dgttrs to pure Julia" LinearAlgebra.LAPACK.gttrs! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gttrs!(trans::AbstractChar, dl::AbstractVector{Float64}, d::AbstractVector{Float64}, du::AbstractVector{Float64}, du2::AbstractVector{Float64}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{Float64})::AbstractVecOrMat{Float64} = (_la_check_tridiagonal(dl, d, du, B); _la_gttrs!(trans, dl, d, du, du2, ipiv, B))
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gttrs!(Float32) overlay routing libblastrampoline sgttrs to pure Julia" LinearAlgebra.LAPACK.gttrs! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gttrs!(trans::AbstractChar, dl::AbstractVector{Float32}, d::AbstractVector{Float32}, du::AbstractVector{Float32}, du2::AbstractVector{Float32}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{Float32})::AbstractVecOrMat{Float32} = (_la_check_tridiagonal(dl, d, du, B); _la_gttrs!(trans, dl, d, du, du2, ipiv, B))
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gttrs!(ComplexF64) overlay routing libblastrampoline zgttrs to pure Julia" LinearAlgebra.LAPACK.gttrs! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gttrs!(trans::AbstractChar, dl::AbstractVector{ComplexF64}, d::AbstractVector{ComplexF64}, du::AbstractVector{ComplexF64}, du2::AbstractVector{ComplexF64}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{ComplexF64})::AbstractVecOrMat{ComplexF64} = (_la_check_tridiagonal(dl, d, du, B); _la_gttrs!(trans, dl, d, du, du2, ipiv, B))
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gttrs!(ComplexF32) overlay routing libblastrampoline cgttrs to pure Julia" LinearAlgebra.LAPACK.gttrs! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gttrs!(trans::AbstractChar, dl::AbstractVector{ComplexF32}, d::AbstractVector{ComplexF32}, du::AbstractVector{ComplexF32}, du2::AbstractVector{ComplexF32}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{ComplexF32})::AbstractVecOrMat{ComplexF32} = (_la_check_tridiagonal(dl, d, du, B); _la_gttrs!(trans, dl, d, du, du2, ipiv, B))

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gtsv!(Float64) overlay routing libblastrampoline dgtsv to pure Julia" LinearAlgebra.LAPACK.gtsv! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gtsv!(dl::AbstractVector{Float64}, d::AbstractVector{Float64}, du::AbstractVector{Float64}, B::AbstractVecOrMat{Float64})::AbstractVecOrMat{Float64} = _la_gtsv!(dl, d, du, B)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gtsv!(Float32) overlay routing libblastrampoline sgtsv to pure Julia" LinearAlgebra.LAPACK.gtsv! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gtsv!(dl::AbstractVector{Float32}, d::AbstractVector{Float32}, du::AbstractVector{Float32}, B::AbstractVecOrMat{Float32})::AbstractVecOrMat{Float32} = _la_gtsv!(dl, d, du, B)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gtsv!(ComplexF64) overlay routing libblastrampoline zgtsv to pure Julia" LinearAlgebra.LAPACK.gtsv! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gtsv!(dl::AbstractVector{ComplexF64}, d::AbstractVector{ComplexF64}, du::AbstractVector{ComplexF64}, B::AbstractVecOrMat{ComplexF64})::AbstractVecOrMat{ComplexF64} = _la_gtsv!(dl, d, du, B)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gtsv!(ComplexF32) overlay routing libblastrampoline cgtsv to pure Julia" LinearAlgebra.LAPACK.gtsv! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gtsv!(dl::AbstractVector{ComplexF32}, d::AbstractVector{ComplexF32}, du::AbstractVector{ComplexF32}, B::AbstractVecOrMat{ComplexF32})::AbstractVecOrMat{ComplexF32} = _la_gtsv!(dl, d, du, B)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gesv!(Float64) overlay routing libblastrampoline dgesv to pure Julia" LinearAlgebra.LAPACK.gesv! @consistent_overlay METHOD_TABLE function LinearAlgebra.LAPACK.gesv!(A::AbstractMatrix{Float64}, B::AbstractVecOrMat{Float64})::Tuple{AbstractVecOrMat{Float64}, AbstractMatrix{Float64}, Any}; local ipiv = similar(A, Int64, LinearAlgebra.checksquare(A)); _la_gesv_inplace!(A, ipiv, B); return B, A, ipiv; end
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gesv!(Float32) overlay routing libblastrampoline sgesv to pure Julia" LinearAlgebra.LAPACK.gesv! @consistent_overlay METHOD_TABLE function LinearAlgebra.LAPACK.gesv!(A::AbstractMatrix{Float32}, B::AbstractVecOrMat{Float32})::Tuple{AbstractVecOrMat{Float32}, AbstractMatrix{Float32}, Any}; local ipiv = similar(A, Int64, LinearAlgebra.checksquare(A)); _la_gesv_inplace!(A, ipiv, B); return B, A, ipiv; end
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gesv!(ComplexF64) overlay routing libblastrampoline zgesv to pure Julia" LinearAlgebra.LAPACK.gesv! @consistent_overlay METHOD_TABLE function LinearAlgebra.LAPACK.gesv!(A::AbstractMatrix{ComplexF64}, B::AbstractVecOrMat{ComplexF64})::Tuple{AbstractVecOrMat{ComplexF64}, AbstractMatrix{ComplexF64}, Any}; local ipiv = similar(A, Int64, LinearAlgebra.checksquare(A)); _la_gesv_inplace!(A, ipiv, B); return B, A, ipiv; end
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gesv!(ComplexF32) overlay routing libblastrampoline cgesv to pure Julia" LinearAlgebra.LAPACK.gesv! @consistent_overlay METHOD_TABLE function LinearAlgebra.LAPACK.gesv!(A::AbstractMatrix{ComplexF32}, B::AbstractVecOrMat{ComplexF32})::Tuple{AbstractVecOrMat{ComplexF32}, AbstractMatrix{ComplexF32}, Any}; local ipiv = similar(A, Int64, LinearAlgebra.checksquare(A)); _la_gesv_inplace!(A, ipiv, B); return B, A, ipiv; end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.posv!(Float64) overlay routing libblastrampoline dposv to pure Julia" LinearAlgebra.LAPACK.posv! @consistent_overlay METHOD_TABLE function LinearAlgebra.LAPACK.posv!(uplo::AbstractChar, A::AbstractMatrix{Float64}, B::AbstractVecOrMat{Float64})::Tuple{AbstractMatrix{Float64}, AbstractVecOrMat{Float64}}; _la_posv_inplace!(uplo, A, B); return A, B; end
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.posv!(Float32) overlay routing libblastrampoline sposv to pure Julia" LinearAlgebra.LAPACK.posv! @consistent_overlay METHOD_TABLE function LinearAlgebra.LAPACK.posv!(uplo::AbstractChar, A::AbstractMatrix{Float32}, B::AbstractVecOrMat{Float32})::Tuple{AbstractMatrix{Float32}, AbstractVecOrMat{Float32}}; _la_posv_inplace!(uplo, A, B); return A, B; end
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.posv!(ComplexF64) overlay routing libblastrampoline zposv to pure Julia" LinearAlgebra.LAPACK.posv! @consistent_overlay METHOD_TABLE function LinearAlgebra.LAPACK.posv!(uplo::AbstractChar, A::AbstractMatrix{ComplexF64}, B::AbstractVecOrMat{ComplexF64})::Tuple{AbstractMatrix{ComplexF64}, AbstractVecOrMat{ComplexF64}}; _la_posv_inplace!(uplo, A, B); return A, B; end
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.posv!(ComplexF32) overlay routing libblastrampoline cposv to pure Julia" LinearAlgebra.LAPACK.posv! @consistent_overlay METHOD_TABLE function LinearAlgebra.LAPACK.posv!(uplo::AbstractChar, A::AbstractMatrix{ComplexF32}, B::AbstractVecOrMat{ComplexF32})::Tuple{AbstractMatrix{ComplexF32}, AbstractVecOrMat{ComplexF32}}; _la_posv_inplace!(uplo, A, B); return A, B; end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.axpy!(Float64) overlay routing libblastrampoline daxpy to pure Julia" LinearAlgebra.BLAS.axpy! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.axpy!(n::Integer, alpha::Float64, dx::Union{Ptr{Float64}, AbstractArray{Float64}}, incx::Integer, dy::Union{Ptr{Float64}, AbstractArray{Float64}}, incy::Integer)::Union{Ptr{Float64}, AbstractArray{Float64}} =
    _la_axpy!(n, alpha, dx, incx, dy, incy)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.axpy!(Float32) overlay routing libblastrampoline saxpy to pure Julia" LinearAlgebra.BLAS.axpy! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.axpy!(n::Integer, alpha::Float32, dx::Union{Ptr{Float32}, AbstractArray{Float32}}, incx::Integer, dy::Union{Ptr{Float32}, AbstractArray{Float32}}, incy::Integer)::Union{Ptr{Float32}, AbstractArray{Float32}} =
    _la_axpy!(n, alpha, dx, incx, dy, incy)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.axpy!(ComplexF64) overlay routing libblastrampoline zaxpy to pure Julia" LinearAlgebra.BLAS.axpy! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.axpy!(n::Integer, alpha::ComplexF64, dx::Union{Ptr{ComplexF64}, AbstractArray{ComplexF64}}, incx::Integer, dy::Union{Ptr{ComplexF64}, AbstractArray{ComplexF64}}, incy::Integer)::Union{Ptr{ComplexF64}, AbstractArray{ComplexF64}} =
    _la_axpy!(n, alpha, dx, incx, dy, incy)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.axpy!(ComplexF32) overlay routing libblastrampoline caxpy to pure Julia" LinearAlgebra.BLAS.axpy! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.axpy!(n::Integer, alpha::ComplexF32, dx::Union{Ptr{ComplexF32}, AbstractArray{ComplexF32}}, incx::Integer, dy::Union{Ptr{ComplexF32}, AbstractArray{ComplexF32}}, incy::Integer)::Union{Ptr{ComplexF32}, AbstractArray{ComplexF32}} =
    _la_axpy!(n, alpha, dx, incx, dy, incy)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.scal!(Float64) overlay routing libblastrampoline dscal to pure Julia" LinearAlgebra.BLAS.scal! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.scal!(n::Integer, DA::Float64, DX::Union{Ptr{Float64}, AbstractArray{Float64}}, incx::Integer)::Union{Ptr{Float64}, AbstractArray{Float64}} =
    _la_scal!(n, DA, DX, incx)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.scal!(Float32) overlay routing libblastrampoline sscal to pure Julia" LinearAlgebra.BLAS.scal! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.scal!(n::Integer, DA::Float32, DX::Union{Ptr{Float32}, AbstractArray{Float32}}, incx::Integer)::Union{Ptr{Float32}, AbstractArray{Float32}} =
    _la_scal!(n, DA, DX, incx)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.scal!(ComplexF64) overlay routing libblastrampoline zscal to pure Julia" LinearAlgebra.BLAS.scal! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.scal!(n::Integer, DA::ComplexF64, DX::Union{Ptr{ComplexF64}, AbstractArray{ComplexF64}}, incx::Integer)::Union{Ptr{ComplexF64}, AbstractArray{ComplexF64}} =
    _la_scal!(n, DA, DX, incx)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.scal!(ComplexF32) overlay routing libblastrampoline cscal to pure Julia" LinearAlgebra.BLAS.scal! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.scal!(n::Integer, DA::ComplexF32, DX::Union{Ptr{ComplexF32}, AbstractArray{ComplexF32}}, incx::Integer)::Union{Ptr{ComplexF32}, AbstractArray{ComplexF32}} =
    _la_scal!(n, DA, DX, incx)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.blascopy!(Float64) overlay routing libblastrampoline dcopy to pure Julia" LinearAlgebra.BLAS.blascopy! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.blascopy!(n::Integer, DX::Union{Ptr{Float64}, AbstractArray{Float64}}, incx::Integer, DY::Union{Ptr{Float64}, AbstractArray{Float64}}, incy::Integer)::Union{Ptr{Float64}, AbstractArray{Float64}} =
    _la_blascopy!(n, DX, incx, DY, incy)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.blascopy!(Float32) overlay routing libblastrampoline scopy to pure Julia" LinearAlgebra.BLAS.blascopy! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.blascopy!(n::Integer, DX::Union{Ptr{Float32}, AbstractArray{Float32}}, incx::Integer, DY::Union{Ptr{Float32}, AbstractArray{Float32}}, incy::Integer)::Union{Ptr{Float32}, AbstractArray{Float32}} =
    _la_blascopy!(n, DX, incx, DY, incy)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.blascopy!(ComplexF64) overlay routing libblastrampoline zcopy to pure Julia" LinearAlgebra.BLAS.blascopy! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.blascopy!(n::Integer, DX::Union{Ptr{ComplexF64}, AbstractArray{ComplexF64}}, incx::Integer, DY::Union{Ptr{ComplexF64}, AbstractArray{ComplexF64}}, incy::Integer)::Union{Ptr{ComplexF64}, AbstractArray{ComplexF64}} =
    _la_blascopy!(n, DX, incx, DY, incy)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.blascopy!(ComplexF32) overlay routing libblastrampoline ccopy to pure Julia" LinearAlgebra.BLAS.blascopy! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.blascopy!(n::Integer, DX::Union{Ptr{ComplexF32}, AbstractArray{ComplexF32}}, incx::Integer, DY::Union{Ptr{ComplexF32}, AbstractArray{ComplexF32}}, incy::Integer)::Union{Ptr{ComplexF32}, AbstractArray{ComplexF32}} =
    _la_blascopy!(n, DX, incx, DY, incy)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.asum(Float64) overlay routing libblastrampoline dasum to pure Julia" LinearAlgebra.BLAS.asum @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.asum(n::Integer, X::Union{Ptr{Float64}, AbstractArray{Float64}}, incx::Integer)::Float64 =
    _la_asum(n, X, incx)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.asum(Float32) overlay routing libblastrampoline sasum to pure Julia" LinearAlgebra.BLAS.asum @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.asum(n::Integer, X::Union{Ptr{Float32}, AbstractArray{Float32}}, incx::Integer)::Float32 =
    _la_asum(n, X, incx)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.asum(ComplexF64) overlay routing libblastrampoline dzasum to pure Julia" LinearAlgebra.BLAS.asum @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.asum(n::Integer, X::Union{Ptr{ComplexF64}, AbstractArray{ComplexF64}}, incx::Integer)::Float64 =
    _la_asum(n, X, incx)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.asum(ComplexF32) overlay routing libblastrampoline scasum to pure Julia" LinearAlgebra.BLAS.asum @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.asum(n::Integer, X::Union{Ptr{ComplexF32}, AbstractArray{ComplexF32}}, incx::Integer)::Float32 =
    _la_asum(n, X, incx)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.axpby!(Float64) overlay routing libblastrampoline daxpby_64_ to pure Julia" LinearAlgebra.BLAS.axpby! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.axpby!(n::Integer, alpha::Float64, DX::Union{Ptr{Float64}, AbstractArray{Float64}}, incx::Integer, beta::Float64, DY::Union{Ptr{Float64}, AbstractArray{Float64}}, incy::Integer)::Union{Ptr{Float64}, AbstractArray{Float64}} =
    _la_axpby!(n, alpha, DX, incx, beta, DY, incy)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.axpby!(Float32) overlay routing libblastrampoline saxpby_64_ to pure Julia" LinearAlgebra.BLAS.axpby! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.axpby!(n::Integer, alpha::Float32, DX::Union{Ptr{Float32}, AbstractArray{Float32}}, incx::Integer, beta::Float32, DY::Union{Ptr{Float32}, AbstractArray{Float32}}, incy::Integer)::Union{Ptr{Float32}, AbstractArray{Float32}} =
    _la_axpby!(n, alpha, DX, incx, beta, DY, incy)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.axpby!(ComplexF64) overlay routing libblastrampoline zaxpby_64_ to pure Julia" LinearAlgebra.BLAS.axpby! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.axpby!(n::Integer, alpha::ComplexF64, DX::Union{Ptr{ComplexF64}, AbstractArray{ComplexF64}}, incx::Integer, beta::ComplexF64, DY::Union{Ptr{ComplexF64}, AbstractArray{ComplexF64}}, incy::Integer)::Union{Ptr{ComplexF64}, AbstractArray{ComplexF64}} =
    _la_axpby!(n, alpha, DX, incx, beta, DY, incy)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.axpby!(ComplexF32) overlay routing libblastrampoline caxpby_64_ to pure Julia" LinearAlgebra.BLAS.axpby! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.axpby!(n::Integer, alpha::ComplexF32, DX::Union{Ptr{ComplexF32}, AbstractArray{ComplexF32}}, incx::Integer, beta::ComplexF32, DY::Union{Ptr{ComplexF32}, AbstractArray{ComplexF32}}, incy::Integer)::Union{Ptr{ComplexF32}, AbstractArray{ComplexF32}} =
    _la_axpby!(n, alpha, DX, incx, beta, DY, incy)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "Pure-Julia BLAS Level-3 syrk! replacing libblastrampoline dsyrk/ssyrk/zsyrk/csyrk for WasmGC" LinearAlgebra.BlasFloat function _la_syrk!(
        uplo::AbstractChar, trans::AbstractChar,
        alpha::Union{T, Bool}, A::AbstractVecOrMat{T},
        beta::Union{T, Bool}, C::AbstractMatrix{T},
    )::AbstractMatrix{T} where {T<:LinearAlgebra.BlasFloat}
    LinearAlgebra.BLAS.chkuplo(uplo)
    Base.require_one_based_indexing(A, C)
    local n::Int = LinearAlgebra.checksquare(C)
    local is_n::Bool = (trans == 'N' || trans == 'n')
    local is_t::Bool = (trans == 'T' || trans == 't' || trans == 'C' || trans == 'c')
    is_n || is_t || throw(ArgumentError("trans must be 'N', 'T', or 'C'"))
    local nn::Int = size(A, is_n ? 1 : 2)
    nn == n || throw(DimensionMismatch("C has size ($n,$n), corresponding dimension of A is $nn"))
    local k::Int = size(A, is_n ? 2 : 1)
    LinearAlgebra.chkstride1(A)
    LinearAlgebra.chkstride1(C)
    local a::T = convert(T, alpha)
    local b::T = convert(T, beta)
    local upper::Bool = (uplo == 'U' || uplo == 'u')
    local z::T = zero(T)
    @inbounds for j in 1:n
        local ilo::Int = upper ? 1 : j
        local ihi::Int = upper ? j : n
        if b == z
            for i in ilo:ihi
                C[i, j] = z
            end
        elseif b != one(T)
            for i in ilo:ihi
                C[i, j] = b * C[i, j]
            end
        end
        if a != z && k > 0
            if is_n
                for l in 1:k
                    local temp::T = a * A[j, l]
                    if temp != z
                        for i in ilo:ihi
                            C[i, j] = C[i, j] + temp * A[i, l]
                        end
                    end
                end
            else
                for i in ilo:ihi
                    local acc::T = z
                    for l in 1:k
                        acc = acc + A[l, i] * A[l, j]
                    end
                    C[i, j] = C[i, j] + a * acc
                end
            end
        end
    end
    return C
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.syrk!(Float64) overlay routing libblastrampoline dsyrk_64_ to pure Julia" LinearAlgebra.BLAS.syrk! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.syrk!(uplo::AbstractChar, trans::AbstractChar, alpha::Union{Float64, Bool}, A::AbstractVecOrMat{Float64}, beta::Union{Float64, Bool}, C::AbstractMatrix{Float64})::AbstractMatrix{Float64} =
    _la_syrk!(uplo, trans, alpha, A, beta, C)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.syrk!(Float32) overlay routing libblastrampoline ssyrk_64_ to pure Julia" LinearAlgebra.BLAS.syrk! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.syrk!(uplo::AbstractChar, trans::AbstractChar, alpha::Union{Float32, Bool}, A::AbstractVecOrMat{Float32}, beta::Union{Float32, Bool}, C::AbstractMatrix{Float32})::AbstractMatrix{Float32} =
    _la_syrk!(uplo, trans, alpha, A, beta, C)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.syrk!(ComplexF64) overlay routing libblastrampoline zsyrk_64_ to pure Julia" LinearAlgebra.BLAS.syrk! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.syrk!(uplo::AbstractChar, trans::AbstractChar, alpha::Union{ComplexF64, Bool}, A::AbstractVecOrMat{ComplexF64}, beta::Union{ComplexF64, Bool}, C::AbstractMatrix{ComplexF64})::AbstractMatrix{ComplexF64} =
    _la_syrk!(uplo, trans, alpha, A, beta, C)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.syrk!(ComplexF32) overlay routing libblastrampoline csyrk_64_ to pure Julia" LinearAlgebra.BLAS.syrk! @consistent_overlay METHOD_TABLE LinearAlgebra.BLAS.syrk!(uplo::AbstractChar, trans::AbstractChar, alpha::Union{ComplexF32, Bool}, A::AbstractVecOrMat{ComplexF32}, beta::Union{ComplexF32, Bool}, C::AbstractMatrix{ComplexF32})::AbstractMatrix{ComplexF32} =
    _la_syrk!(uplo, trans, alpha, A, beta, C)
