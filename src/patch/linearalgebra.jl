# Pure-Julia LinearAlgebra BLAS/LAPACK overlays for standalone WasmGC:
# Julia's LinearAlgebra dispatches dense Float32/Float64/ComplexF32/ComplexF64 operations through
# libblastrampoline C foreign calls (BLAS.dot, dotu, dotc, nrm2, gemm!, gemv!, trsm!, trsv!;
# LAPACK.getrf!, getrs!, potrf!, potrs!, trtrs!, geqrt!, gemqrt!, geqrf!, ormqr!, syevr!, syev!,
# gesdd!, gesvd!), which no WasmGC host supplies. Replacing those leaf BLAS/LAPACK entrypoints in
# WasmTarget's overlay method table with pure-Julia algorithms keeps every high-level LinearAlgebra
# return type (LU, QRCompactWY, Cholesky, Eigen, SVD, Matrix, Vector) identical to native Julia.
# precedent(dart: the wasm target's @patch libraries, sdk/lib/_internal/wasm; gpucompiler: a device's
# overlays of Base in its method table).

# ---- Pure-Julia BLAS kernels -------------------------------------------------------------------------

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia BLAS dot/dotu/dotc kernel replacing libblastrampoline cblas_ddot/sdot/zdotu/zdotc foreign calls" Base.zero function _la_dot(n::Integer, DX::Union{Ptr{T}, AbstractArray{T}}, incx::Integer, DY::Union{Ptr{T}, AbstractArray{T}}, incy::Integer, conj_x::Bool)::T where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    local nn = Int(n)
    local s = zero(T)
    nn <= 0 && return s
    local ix_step = Int(incx)
    local iy_step = Int(incy)
    local ix = ix_step >= 0 ? 1 : 1 - (nn - 1) * ix_step
    local iy = iy_step >= 0 ? 1 : 1 - (nn - 1) * iy_step
    if DX isa Ptr && DY isa Ptr
        for _ in 1:nn
            local xv = unsafe_load(DX, ix)
            local yv = unsafe_load(DY, iy)
            s += (conj_x ? conj(xv) : xv) * yv
            ix += ix_step
            iy += iy_step
        end
    elseif DX isa Ptr
        for _ in 1:nn
            local xv = unsafe_load(DX, ix)
            local yv = @inbounds DY[iy]
            s += (conj_x ? conj(xv) : xv) * yv
            ix += ix_step
            iy += iy_step
        end
    elseif DY isa Ptr
        for _ in 1:nn
            local xv = @inbounds DX[ix]
            local yv = unsafe_load(DY, iy)
            s += (conj_x ? conj(xv) : xv) * yv
            ix += ix_step
            iy += iy_step
        end
    else
        for _ in 1:nn
            local xv = @inbounds DX[ix]
            local yv = @inbounds DY[iy]
            s += (conj_x ? conj(xv) : xv) * yv
            ix += ix_step
            iy += iy_step
        end
    end
    return s
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia BLAS nrm2 kernel replacing libblastrampoline cblas_dnrm2/snrm2/dznrm2/scnrm2 foreign calls" Base.zero function _la_nrm2(n::Integer, X::Union{Ptr{T}, AbstractArray{T}}, incx::Integer)::real(T) where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    local R = real(T)
    local nn = Int(n)
    local step = Int(incx)
    (nn <= 0 || step <= 0) && return zero(R)
    local scale = zero(R)
    local ssq = one(R)
    local ix = 1
    for _ in 1:nn
        local xv = X isa Ptr ? unsafe_load(X, ix) : (@inbounds X[ix])
        local ax = abs(xv)
        if ax != zero(R)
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
    return scale * sqrt(ssq)
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia BLAS gemm! kernel replacing libblastrampoline dgemm/sgemm/zgemm/cgemm foreign calls" Base.size function _la_gemm!(transA::AbstractChar, transB::AbstractChar, alpha::Union{Bool, T}, A::AbstractVecOrMat{T}, B::AbstractVecOrMat{T}, beta::Union{Bool, T}, C::AbstractVecOrMat{T})::AbstractVecOrMat{T} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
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

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia triangular solve helper for BLAS trsv!/trsm! and LAPACK trtrs!" Base.size function _la_trsolve_vec!(uplo::AbstractChar, trans::AbstractChar, diag::AbstractChar, A::AbstractMatrix{T}, B::AbstractVecOrMat{T}, col::Int, check_singular::Bool)::Nothing where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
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
                    check_singular && d == zero(T) && throw(LinearAlgebra.SingularException(i))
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
                    check_singular && d == zero(T) && throw(LinearAlgebra.SingularException(i))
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
                    check_singular && dv == zero(T) && throw(LinearAlgebra.SingularException(i))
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
                    check_singular && dv == zero(T) && throw(LinearAlgebra.SingularException(i))
                    s /= dv
                end
                @inbounds B[i, col] = s
            end
        end
    end
    return nothing
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia BLAS trsm! kernel replacing libblastrampoline dtrsm/strsm/ztrsm/ctrsm foreign calls" Base.size function _la_trsm!(side::AbstractChar, uplo::AbstractChar, transa::AbstractChar, diag::AbstractChar, alpha::T, A::AbstractMatrix{T}, B::AbstractMatrix{T})::AbstractMatrix{T} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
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
            _la_trsolve_vec!(uplo, transa, diag, A, B, col, false)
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
    check && LinearAlgebra.LAPACK.chkfinite(A)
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
            local inv_piv = inv(@inbounds A[k, k])
            for i in (k + 1):m
                @inbounds A[i, k] *= inv_piv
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
    local n = size(A, 1)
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
            _la_trsolve_vec!('L', 'N', 'U', A, B, j, false)
            _la_trsolve_vec!('U', 'N', 'N', A, B, j, false)
        end
    else
        for j in 1:nrhs
            _la_trsolve_vec!('U', trans, 'N', A, B, j, false)
            _la_trsolve_vec!('L', trans, 'U', A, B, j, false)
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

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK potrf! kernel replacing libblastrampoline dpotrf/spotrf/zpotrf/cpotrf foreign calls" Base.size function _la_potrf!(uplo::AbstractChar, A::AbstractMatrix{T})::Tuple{AbstractMatrix{T}, Int64} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    local n = size(A, 1)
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
    local nrhs = ndims(B) == 2 ? size(B, 2) : 1
    if uplo == 'U'
        for j in 1:nrhs
            _la_trsolve_vec!('U', 'C', 'N', A, B, j, false)
            _la_trsolve_vec!('U', 'N', 'N', A, B, j, false)
        end
    else
        for j in 1:nrhs
            _la_trsolve_vec!('L', 'N', 'N', A, B, j, false)
            _la_trsolve_vec!('L', 'C', 'N', A, B, j, false)
        end
    end
    return B
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK trtrs! kernel replacing libblastrampoline dtrtrs/strtrs/ztrtrs/ctrtrs foreign calls" Base.size function _la_trtrs!(uplo::AbstractChar, trans::AbstractChar, diag::AbstractChar, A::AbstractMatrix{T}, B::AbstractVecOrMat{T})::AbstractVecOrMat{T} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    local nrhs = ndims(B) == 2 ? size(B, 2) : 1
    for j in 1:nrhs
        _la_trsolve_vec!(uplo, trans, diag, A, B, j, true)
    end
    return B
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia Householder reflector helper for LAPACK geqrf!/geqrt!" Base.zero function _la_householder!(A::AbstractMatrix{T}, j::Int, m::Int, n::Int)::T where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    local R = real(T)
    local xnorm_sq = zero(R)
    for i in (j + 1):m
        xnorm_sq += abs2(@inbounds A[i, j])
    end
    local alpha = @inbounds A[j, j]
    if xnorm_sq == zero(R) && imag(alpha) == zero(R)
        return zero(T)
    end
    local xnorm = sqrt(xnorm_sq)
    local r = hypot(abs(alpha), xnorm)
    local beta = real(alpha) >= zero(R) ? -r : r
    local tau = (T(beta) - alpha) / T(beta)
    local scale = inv(alpha - T(beta))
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
    local m, n = size(A)
    local k = min(m, n)
    for j in 1:k
        @inbounds tau[j] = _la_householder!(A, j, m, n)
    end
    return (A, tau)
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK ormqr! kernel replacing libblastrampoline dormqr/sormqr/zunmqr/cunmqr foreign calls" Base.size function _la_ormqr!(side::AbstractChar, trans::AbstractChar, A::AbstractMatrix{T}, tau::AbstractVector{T}, C::AbstractVecOrMat{T})::AbstractVecOrMat{T} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    local m = size(C, 1)
    local n = ndims(C) == 2 ? size(C, 2) : 1
    local k = length(tau)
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
    local m, n = size(A)
    local nb, k = size(Tm)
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
    local m = size(C, 1)
    local n = ndims(C) == 2 ? size(C, 2) : 1
    local nb, k = size(Tm)
    k == 0 && return C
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

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia cyclic Jacobi symmetric eigensolver replacing libblastrampoline dsyevr/ssyevr/dsyev/ssyev foreign calls" Base.size function _la_syevr!(jobz::AbstractChar, range::AbstractChar, uplo::AbstractChar, A::Matrix{T}, vl::AbstractFloat, vu::AbstractFloat, il::Integer, iu::Integer)::Tuple{Vector{T}, Matrix{T}} where {T<:Union{Float32, Float64}}
    local n = size(A, 1)
    local S = Matrix{T}(undef, n, n)
    if uplo == 'U'
        for j in 1:n
            @inbounds S[j, j] = A[j, j]
            for i in 1:(j - 1)
                local v = @inbounds A[i, j]
                @inbounds S[i, j] = v
                @inbounds S[j, i] = v
            end
        end
    else
        for j in 1:n
            @inbounds S[j, j] = A[j, j]
            for i in (j + 1):n
                local v = @inbounds A[i, j]
                @inbounds S[i, j] = v
                @inbounds S[j, i] = v
            end
        end
    end
    local wantz = jobz == 'V'
    local Z = wantz ? Matrix{T}(undef, n, n) : Matrix{T}(undef, n, 0)
    if wantz
        for j in 1:n, i in 1:n
            @inbounds Z[i, j] = i == j ? one(T) : zero(T)
        end
    end
    local tol = eps(T)
    for _ in 1:100
        local max_off = zero(T)
        local diag_norm = zero(T)
        for i in 1:n
            local ad = abs(@inbounds S[i, i])
            ad > diag_norm && (diag_norm = ad)
        end
        for q in 2:n, p in 1:(q - 1)
            local apq = abs(@inbounds S[p, q])
            apq > max_off && (max_off = apq)
        end
        max_off <= tol * max(one(T), diag_norm) && break
        for p in 1:(n - 1), q in (p + 1):n
            local spq = @inbounds S[p, q]
            abs(spq) <= tol * max(one(T), diag_norm) && continue
            local spp = @inbounds S[p, p]
            local sqq = @inbounds S[q, q]
            local tau = (sqq - spp) / (T(2) * spq)
            local t = (tau >= zero(T) ? one(T) : -one(T)) / (abs(tau) + hypot(one(T), tau))
            local c = inv(hypot(one(T), t))
            local s = t * c
            @inbounds S[p, p] = spp - t * spq
            @inbounds S[q, q] = sqq + t * spq
            @inbounds S[p, q] = zero(T)
            @inbounds S[q, p] = zero(T)
            for k in 1:n
                (k == p || k == q) && continue
                local skp = @inbounds S[k, p]
                local skq = @inbounds S[k, q]
                local nkp = c * skp - s * skq
                local nkq = s * skp + c * skq
                @inbounds S[k, p] = nkp
                @inbounds S[p, k] = nkp
                @inbounds S[k, q] = nkq
                @inbounds S[q, k] = nkq
            end
            if wantz
                for k in 1:n
                    local zkp = @inbounds Z[k, p]
                    local zkq = @inbounds Z[k, q]
                    @inbounds Z[k, p] = c * zkp - s * zkq
                    @inbounds Z[k, q] = s * zkp + c * zkq
                end
            end
        end
    end
    local w = Vector{T}(undef, n)
    for i in 1:n
        @inbounds w[i] = S[i, i]
    end
    # insertion sort ascending (matching LAPACK)
    for i in 2:n
        local key = @inbounds w[i]
        local j = i - 1
        while j >= 1 && (@inbounds w[j]) > key
            @inbounds w[j + 1] = w[j]
            if wantz
                for r in 1:n
                    local tmp = @inbounds Z[r, j + 1]
                    @inbounds Z[r, j + 1] = Z[r, j]
                    @inbounds Z[r, j] = tmp
                end
            end
            j -= 1
        end
        @inbounds w[j + 1] = key
    end
    if range == 'I'
        local i1 = Int(il)
        local i2 = Int(iu)
        local cnt = max(0, i2 - i1 + 1)
        local wsub = Vector{T}(undef, cnt)
        local zsub = wantz ? Matrix{T}(undef, n, cnt) : Matrix{T}(undef, n, 0)
        for k in 1:cnt
            @inbounds wsub[k] = w[i1 + k - 1]
            if wantz
                for r in 1:n
                    @inbounds zsub[r, k] = Z[r, i1 + k - 1]
                end
            end
        end
        return (wsub, zsub)
    elseif range == 'V'
        local v1 = T(vl)
        local v2 = T(vu)
        local cnt = 0
        for i in 1:n
            local wi = @inbounds w[i]
            if v1 < wi <= v2
                cnt += 1
            end
        end
        local wsub = Vector{T}(undef, cnt)
        local zsub = wantz ? Matrix{T}(undef, n, cnt) : Matrix{T}(undef, n, 0)
        local idx = 0
        for i in 1:n
            local wi = @inbounds w[i]
            if v1 < wi <= v2
                idx += 1
                @inbounds wsub[idx] = wi
                if wantz
                    for r in 1:n
                        @inbounds zsub[r, idx] = Z[r, i]
                    end
                end
            end
        end
        return (wsub, zsub)
    end
    return (w, Z)
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "orthonormal column completion helper for pure-Julia Jacobi SVD" Base.size function _la_complete_orthonormal!(U::Matrix{T}, filled::Int)::Nothing where {T<:Union{Float32, Float64}}
    local m, cols = size(U)
    local cur = filled
    for e in 1:m
        cur >= cols && break
        local next_col = cur + 1
        for i in 1:m
            @inbounds U[i, next_col] = i == e ? one(T) : zero(T)
        end
        for _ in 1:2
            for k in 1:cur
                local dot_ek = zero(T)
                for i in 1:m
                    dot_ek += (@inbounds U[i, k]) * (@inbounds U[i, next_col])
                end
                for i in 1:m
                    @inbounds U[i, next_col] -= dot_ek * (@inbounds U[i, k])
                end
            end
        end
        local nrm_sq = zero(T)
        for i in 1:m
            nrm_sq += abs2(@inbounds U[i, next_col])
        end
        local nrm = sqrt(nrm_sq)
        if nrm > T(0.1)
            local inv_n = inv(nrm)
            for i in 1:m
                @inbounds U[i, next_col] *= inv_n
            end
            cur = next_col
        end
    end
    return nothing
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia one-sided Jacobi SVD kernel (m >= n) supporting LAPACK gesdd!/gesvd!" Base.size function _la_svd_tall(W_in::Matrix{T})::Tuple{Matrix{T}, Vector{T}, Matrix{T}} where {T<:Union{Float32, Float64}}
    local m, n = size(W_in)
    local W = copy(W_in)
    local V = Matrix{T}(undef, n, n)
    for j in 1:n, i in 1:n
        @inbounds V[i, j] = i == j ? one(T) : zero(T)
    end
    local tol = eps(T)
    for _ in 1:100
        local converged = true
        for p in 1:(n - 1), q in (p + 1):n
            local a = zero(T)
            local b = zero(T)
            local cpq = zero(T)
            for i in 1:m
                local wp = @inbounds W[i, p]
                local wq = @inbounds W[i, q]
                a += wp * wp
                b += wq * wq
                cpq += wp * wq
            end
            local ab = sqrt(a * b)
            if abs(cpq) <= tol * ab
                continue
            end
            converged = false
            local zeta = (b - a) / (T(2) * cpq)
            local t = (zeta >= zero(T) ? one(T) : -one(T)) / (abs(zeta) + hypot(one(T), zeta))
            local cs = inv(hypot(one(T), t))
            local sn = t * cs
            for i in 1:m
                local wp = @inbounds W[i, p]
                local wq = @inbounds W[i, q]
                @inbounds W[i, p] = cs * wp - sn * wq
                @inbounds W[i, q] = sn * wp + cs * wq
            end
            for i in 1:n
                local vp = @inbounds V[i, p]
                local vq = @inbounds V[i, q]
                @inbounds V[i, p] = cs * vp - sn * vq
                @inbounds V[i, q] = sn * vp + cs * vq
            end
        end
        converged && break
    end
    local S = Vector{T}(undef, n)
    local U = Matrix{T}(undef, m, n)
    local nonzero_cols = 0
    for j in 1:n
        local nrm_sq = zero(T)
        for i in 1:m
            nrm_sq += abs2(@inbounds W[i, j])
        end
        local sj = sqrt(nrm_sq)
        @inbounds S[j] = sj
        if sj > zero(T)
            local inv_s = inv(sj)
            for i in 1:m
                @inbounds U[i, j] = (@inbounds W[i, j]) * inv_s
            end
        else
            for i in 1:m
                @inbounds U[i, j] = zero(T)
            end
        end
    end
    # sort descending by singular value
    for i in 2:n
        local key = @inbounds S[i]
        local j = i - 1
        while j >= 1 && (@inbounds S[j]) < key
            @inbounds S[j + 1] = S[j]
            for r in 1:m
                local tmp = @inbounds U[r, j + 1]
                @inbounds U[r, j + 1] = U[r, j]
                @inbounds U[r, j] = tmp
            end
            for r in 1:n
                local tmp = @inbounds V[r, j + 1]
                @inbounds V[r, j + 1] = V[r, j]
                @inbounds V[r, j] = tmp
            end
            j -= 1
        end
        @inbounds S[j + 1] = key
    end
    for j in 1:n
        if (@inbounds S[j]) > zero(T)
            nonzero_cols = j
        end
    end
    if nonzero_cols < n
        _la_complete_orthonormal!(U, nonzero_cols)
    end
    return (U, S, V)
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK gesdd!/gesvd! dispatcher replacing libblastrampoline dgesdd/sgesdd/dgesvd/sgesvd foreign calls" Base.size function _la_gesvd!(jobu::AbstractChar, jobvt::AbstractChar, A::Matrix{T})::Tuple{Matrix{T}, Vector{T}, Matrix{T}} where {T<:Union{Float32, Float64}}
    local m, n = size(A)
    local minmn = min(m, n)
    if m >= n
        local U_thin, S, V_thin = _la_svd_tall(A)
        local U_out = if jobu == 'A'
            local Uf = Matrix{T}(undef, m, m)
            for j in 1:n, i in 1:m
                @inbounds Uf[i, j] = U_thin[i, j]
            end
            _la_complete_orthonormal!(Uf, n)
            Uf
        elseif jobu == 'S'
            U_thin
        elseif jobu == 'O'
            for j in 1:n, i in 1:m
                @inbounds A[i, j] = U_thin[i, j]
            end
            Matrix{T}(undef, m, 0)
        else
            Matrix{T}(undef, m, 0)
        end
        local VT_out = if jobvt == 'N'
            Matrix{T}(undef, n, 0)
        else
            local Vt = Matrix{T}(undef, n, n)
            for j in 1:n, i in 1:n
                @inbounds Vt[i, j] = V_thin[j, i]
            end
            Vt
        end
        return (U_out, S, VT_out)
    else
        local At = Matrix{T}(undef, n, m)
        for j in 1:n, i in 1:m
            @inbounds At[j, i] = A[i, j]
        end
        local V_thin, S, U_thin = _la_svd_tall(At)
        local U_out = if jobu == 'N'
            Matrix{T}(undef, m, 0)
        else
            U_thin
        end
        local VT_out = if jobvt == 'A'
            local Vf = Matrix{T}(undef, n, n)
            for j in 1:m, i in 1:n
                @inbounds Vf[i, j] = V_thin[i, j]
            end
            _la_complete_orthonormal!(Vf, m)
            local Vt = Matrix{T}(undef, n, n)
            for j in 1:n, i in 1:n
                @inbounds Vt[i, j] = Vf[j, i]
            end
            Vt
        elseif jobvt == 'S'
            local Vt = Matrix{T}(undef, m, n)
            for j in 1:n, i in 1:m
                @inbounds Vt[i, j] = V_thin[j, i]
            end
            Vt
        elseif jobvt == 'O'
            for j in 1:n, i in 1:m
                @inbounds A[i, j] = V_thin[j, i]
            end
            Matrix{T}(undef, n, 0)
        else
            Matrix{T}(undef, n, 0)
        end
        return (U_out, S, VT_out)
    end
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
    _la_trsolve_vec!(uplo, trans, diag, A, x, 1, false)
    return x
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.trsv!(Float32) overlay routing libblastrampoline strsv to pure Julia" LinearAlgebra.BLAS.trsv! @consistent_overlay METHOD_TABLE function LinearAlgebra.BLAS.trsv!(uplo::AbstractChar, trans::AbstractChar, diag::AbstractChar, A::AbstractMatrix{Float32}, x::AbstractVector{Float32})::AbstractVector{Float32}
    _la_trsolve_vec!(uplo, trans, diag, A, x, 1, false)
    return x
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.trsv!(ComplexF64) overlay routing libblastrampoline ztrsv to pure Julia" LinearAlgebra.BLAS.trsv! @consistent_overlay METHOD_TABLE function LinearAlgebra.BLAS.trsv!(uplo::AbstractChar, trans::AbstractChar, diag::AbstractChar, A::AbstractMatrix{ComplexF64}, x::AbstractVector{ComplexF64})::AbstractVector{ComplexF64}
    _la_trsolve_vec!(uplo, trans, diag, A, x, 1, false)
    return x
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "BLAS.trsv!(ComplexF32) overlay routing libblastrampoline ctrsv to pure Julia" LinearAlgebra.BLAS.trsv! @consistent_overlay METHOD_TABLE function LinearAlgebra.BLAS.trsv!(uplo::AbstractChar, trans::AbstractChar, diag::AbstractChar, A::AbstractMatrix{ComplexF32}, x::AbstractVector{ComplexF32})::AbstractVector{ComplexF32}
    _la_trsolve_vec!(uplo, trans, diag, A, x, 1, false)
    return x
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

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.syevr!(Float64) overlay routing libblastrampoline dsyevr to pure-Julia cyclic Jacobi" LinearAlgebra.LAPACK.syevr! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.syevr!(jobz::AbstractChar, range::AbstractChar, uplo::AbstractChar, A::Matrix{Float64}, vl::AbstractFloat, vu::AbstractFloat, il::Integer, iu::Integer, abstol::AbstractFloat)::Tuple{Vector{Float64}, Matrix{Float64}} =
    _la_syevr!(jobz, range, uplo, A, vl, vu, il, iu)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.syevr!(Float32) overlay routing libblastrampoline ssyevr to pure-Julia cyclic Jacobi" LinearAlgebra.LAPACK.syevr! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.syevr!(jobz::AbstractChar, range::AbstractChar, uplo::AbstractChar, A::Matrix{Float32}, vl::AbstractFloat, vu::AbstractFloat, il::Integer, iu::Integer, abstol::AbstractFloat)::Tuple{Vector{Float32}, Matrix{Float32}} =
    _la_syevr!(jobz, range, uplo, A, vl, vu, il, iu)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.syev!(Float64) overlay routing libblastrampoline dsyev to pure-Julia cyclic Jacobi" LinearAlgebra.LAPACK.syev! @consistent_overlay METHOD_TABLE function LinearAlgebra.LAPACK.syev!(jobz::AbstractChar, uplo::AbstractChar, A::Matrix{Float64})::Union{Vector{Float64}, Tuple{Vector{Float64}, Matrix{Float64}}}
    local w, Z = _la_syevr!(jobz, 'A', uplo, A, 0.0, 0.0, 0, 0)
    if jobz == 'V'
        copyto!(A, Z)
        return (w, A)
    end
    return w
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.syev!(Float32) overlay routing libblastrampoline ssyev to pure-Julia cyclic Jacobi" LinearAlgebra.LAPACK.syev! @consistent_overlay METHOD_TABLE function LinearAlgebra.LAPACK.syev!(jobz::AbstractChar, uplo::AbstractChar, A::Matrix{Float32})::Union{Vector{Float32}, Tuple{Vector{Float32}, Matrix{Float32}}}
    local w, Z = _la_syevr!(jobz, 'A', uplo, A, 0.0f0, 0.0f0, 0, 0)
    if jobz == 'V'
        copyto!(A, Z)
        return (w, A)
    end
    return w
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gesdd!(Float64) overlay routing libblastrampoline dgesdd to pure-Julia one-sided Jacobi SVD" LinearAlgebra.LAPACK.gesdd! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gesdd!(job::AbstractChar, A::Matrix{Float64})::Tuple{Matrix{Float64}, Vector{Float64}, Matrix{Float64}} =
    _la_gesvd!(job, job, A)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gesdd!(Float32) overlay routing libblastrampoline sgesdd to pure-Julia one-sided Jacobi SVD" LinearAlgebra.LAPACK.gesdd! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gesdd!(job::AbstractChar, A::Matrix{Float32})::Tuple{Matrix{Float32}, Vector{Float32}, Matrix{Float32}} =
    _la_gesvd!(job, job, A)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gesvd!(Float64) overlay routing libblastrampoline dgesvd to pure-Julia one-sided Jacobi SVD" LinearAlgebra.LAPACK.gesvd! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gesvd!(jobu::AbstractChar, jobvt::AbstractChar, A::Matrix{Float64})::Tuple{Matrix{Float64}, Vector{Float64}, Matrix{Float64}} =
    _la_gesvd!(jobu, jobvt, A)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gesvd!(Float32) overlay routing libblastrampoline sgesvd to pure-Julia one-sided Jacobi SVD" LinearAlgebra.LAPACK.gesvd! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gesvd!(jobu::AbstractChar, jobvt::AbstractChar, A::Matrix{Float32})::Tuple{Matrix{Float32}, Vector{Float32}, Matrix{Float32}} =
    _la_gesvd!(jobu, jobvt, A)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK lacpy! kernel replacing libblastrampoline dlacpy/slacpy/zlacpy/clacpy foreign calls" Base.size function _la_lacpy!(B::AbstractMatrix{T}, A::AbstractMatrix{T}, uplo::AbstractChar)::AbstractMatrix{T} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(A, B)
    LinearAlgebra.chkstride1(A, B)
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
