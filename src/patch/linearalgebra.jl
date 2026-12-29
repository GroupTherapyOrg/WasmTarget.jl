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
    local ma, ka = transA == 'N' ? (size(A, 1), size(A, 2)) : (size(A, 2), size(A, 1))
    local kb, nb = transB == 'N' ? (size(B, 1), size(B, 2)) : (size(B, 2), size(B, 1))
    (ka != kb || ma != size(C, 1) || nb != size(C, 2)) &&
        throw(DimensionMismatch(lazy"A has size ($ma,$ka), B has size ($kb,$nb), C has size $(size(C))"))
    LinearAlgebra.chkstride1(A)
    LinearAlgebra.chkstride1(B)
    LinearAlgebra.chkstride1(C)
    transA = _la_check_trans(transA)
    transB = _la_check_trans(transB)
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
    if trans == 'N' && (length(X) != size(A, 2) || length(Y) != size(A, 1))
        throw(DimensionMismatch(lazy"A has dimensions $(size(A)), X has length $(length(X)) and Y has length $(length(Y))"))
    elseif trans == 'C' && (length(X) != size(A, 1) || length(Y) != size(A, 2))
        throw(DimensionMismatch(lazy"the adjoint of A has dimensions $(size(A, 2)), $(size(A, 1)), X has length $(length(X)) and Y has length $(length(Y))"))
    elseif trans == 'T' && (length(X) != size(A, 1) || length(Y) != size(A, 2))
        throw(DimensionMismatch(lazy"the transpose of A has dimensions $(size(A, 2)), $(size(A, 1)), X has length $(length(X)) and Y has length $(length(Y))"))
    end
    LinearAlgebra.chkstride1(A)
    local m = size(A, 1)
    trans = _la_check_trans(trans)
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
    LinearAlgebra.BLAS.chkuplo(uplo)
    LinearAlgebra.require_one_based_indexing(A, B)
    local order = LinearAlgebra.checksquare(A)
    order != size(B, side == 'L' ? 1 : 2) &&
        throw(DimensionMismatch(lazy"size of A is ($order,$order), size of B is ($(size(B, 1)),$(size(B, 2))), side is $side, and transa='$transa'"))
    LinearAlgebra.chkstride1(A)
    LinearAlgebra.chkstride1(B)
    side = _la_check_side(side)
    transa = _la_check_trans(transa)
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
    LinearAlgebra.require_one_based_indexing(A, B)
    LinearAlgebra.LAPACK.chktrans(trans)
    LinearAlgebra.LAPACK.chkdiag(diag)
    LinearAlgebra.chkstride1(A)
    local n = LinearAlgebra.checksquare(A)
    LinearAlgebra.BLAS.chkuplo(uplo)
    n != size(B, 1) && throw(DimensionMismatch(lazy"B has first dimension $(size(B, 1)) but needs $n"))
    local nrhs = ndims(B) == 2 ? size(B, 2) : 1
    for j in 1:nrhs
        _la_trsolve_vec!(uplo, trans, diag, A, B, j, true)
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

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia cyclic Jacobi symmetric eigensolver replacing libblastrampoline dsyevr/ssyevr/dsyev/ssyev foreign calls" LinearAlgebra.checksquare function _la_syevr!(jobz::AbstractChar, range::AbstractChar, uplo::AbstractChar, A::Matrix{T}, vl::AbstractFloat, vu::AbstractFloat, il::Integer, iu::Integer)::Tuple{Vector{T}, Matrix{T}} where {T<:Union{Float32, Float64}}
    LinearAlgebra.require_one_based_indexing(A)
    LinearAlgebra.LAPACK.chkvalidparam(1, "jobz", jobz, ('N', 'V'))
    LinearAlgebra.LAPACK.chkvalidparam(2, "range", range, ('A', 'V', 'I'))
    LinearAlgebra.chkstride1(A)
    local n = LinearAlgebra.checksquare(A)
    range == 'I' && !(1 <= il <= iu <= n) &&
        throw(ArgumentError(lazy"illegal choice of eigenvalue indices (il = $il, iu = $iu), which must be between 1 and n = $n"))
    range == 'V' && vl >= vu && throw(ArgumentError(lazy"lower boundary, $vl, must be less than upper boundary, $vu"))
    LinearAlgebra.BLAS.chkuplo(uplo)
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
    local mat_norm = zero(T)
    for j in 1:n, i in 1:n
        local aij = abs(@inbounds S[i, j])
        aij > mat_norm && (mat_norm = aij)
    end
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
        local scale_norm = max(mat_norm, diag_norm)
        max_off <= tol * scale_norm && break
        for p in 1:(n - 1), q in (p + 1):n
            local spq = @inbounds S[p, q]
            abs(spq) <= tol * scale_norm && continue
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
        if nrm > sqrt(eps(T))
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
    local wscale = zero(T)
    for j in 1:n, i in 1:m
        local aw = abs(@inbounds W[i, j])
        aw > wscale && (wscale = aw)
    end
    local did_scale = wscale > zero(T) && isfinite(wscale)
    if did_scale
        local inv_wscale = inv(wscale)
        for j in 1:n, i in 1:m
            @inbounds W[i, j] *= inv_wscale
        end
    end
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
            local ab = sqrt(a) * sqrt(b)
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
        @inbounds S[j] = did_scale ? sj * wscale : sj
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
            A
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
            A
        else
            Matrix{T}(undef, n, 0)
        end
        return (U_out, S, VT_out)
    end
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

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.syevr!(Float64) overlay routing libblastrampoline dsyevr to pure-Julia cyclic Jacobi" LinearAlgebra.LAPACK.syevr! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.syevr!(jobz::AbstractChar, range::AbstractChar, uplo::AbstractChar, A::Matrix{Float64}, vl::AbstractFloat, vu::AbstractFloat, il::Integer, iu::Integer, abstol::AbstractFloat)::Tuple{Vector{Float64}, Matrix{Float64}} =
    _la_syevr!(jobz, range, uplo, A, vl, vu, il, iu)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.syevr!(Float32) overlay routing libblastrampoline ssyevr to pure-Julia cyclic Jacobi" LinearAlgebra.LAPACK.syevr! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.syevr!(jobz::AbstractChar, range::AbstractChar, uplo::AbstractChar, A::Matrix{Float32}, vl::AbstractFloat, vu::AbstractFloat, il::Integer, iu::Integer, abstol::AbstractFloat)::Tuple{Vector{Float32}, Matrix{Float32}} =
    _la_syevr!(jobz, range, uplo, A, vl, vu, il, iu)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.syev!(Float64) overlay routing libblastrampoline dsyev to pure-Julia cyclic Jacobi" LinearAlgebra.LAPACK.syev! @consistent_overlay METHOD_TABLE function LinearAlgebra.LAPACK.syev!(jobz::AbstractChar, uplo::AbstractChar, A::Matrix{Float64})::Union{Vector{Float64}, Tuple{Vector{Float64}, Matrix{Float64}}}
    local jz = jobz
    local w, Z = _la_syevr!(jz, 'A', uplo, A, 0.0, 0.0, 0, 0)
    if jz == 'V'
        copyto!(A, Z)
        return (w, A)
    end
    return w
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.syev!(Float32) overlay routing libblastrampoline ssyev to pure-Julia cyclic Jacobi" LinearAlgebra.LAPACK.syev! @consistent_overlay METHOD_TABLE function LinearAlgebra.LAPACK.syev!(jobz::AbstractChar, uplo::AbstractChar, A::Matrix{Float32})::Union{Vector{Float32}, Tuple{Vector{Float32}, Matrix{Float32}}}
    local jz = jobz
    local w, Z = _la_syevr!(jz, 'A', uplo, A, 0.0f0, 0.0f0, 0, 0)
    if jz == 'V'
        copyto!(A, Z)
        return (w, A)
    end
    return w
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gesdd!(Float64) overlay routing libblastrampoline dgesdd to pure-Julia one-sided Jacobi SVD" LinearAlgebra.LAPACK.gesdd! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gesdd!(job::AbstractChar, A::Matrix{Float64})::Tuple{Matrix{Float64}, Vector{Float64}, Matrix{Float64}} =
    (LinearAlgebra.LAPACK.chkvalidparam(1, "job", job, ('A', 'S', 'O', 'N')); LinearAlgebra.chkstride1(A); _la_gesvd!(job, job, A))

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gesdd!(Float32) overlay routing libblastrampoline sgesdd to pure-Julia one-sided Jacobi SVD" LinearAlgebra.LAPACK.gesdd! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gesdd!(job::AbstractChar, A::Matrix{Float32})::Tuple{Matrix{Float32}, Vector{Float32}, Matrix{Float32}} =
    (LinearAlgebra.LAPACK.chkvalidparam(1, "job", job, ('A', 'S', 'O', 'N')); LinearAlgebra.chkstride1(A); _la_gesvd!(job, job, A))

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gesvd!(Float64) overlay routing libblastrampoline dgesvd to pure-Julia one-sided Jacobi SVD" LinearAlgebra.LAPACK.gesvd! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gesvd!(jobu::AbstractChar, jobvt::AbstractChar, A::Matrix{Float64})::Tuple{Matrix{Float64}, Vector{Float64}, Matrix{Float64}} =
    (LinearAlgebra.LAPACK.chkvalidparam(1, "jobu", jobu, ('A', 'S', 'O', 'N')); LinearAlgebra.LAPACK.chkvalidparam(2, "jobvt", jobvt, ('A', 'S', 'O', 'N'));
     jobu == jobvt == 'O' && throw(ArgumentError("jobu and jobvt cannot both be O")); _la_gesvd!(jobu, jobvt, A))

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.gesvd!(Float32) overlay routing libblastrampoline sgesvd to pure-Julia one-sided Jacobi SVD" LinearAlgebra.LAPACK.gesvd! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.gesvd!(jobu::AbstractChar, jobvt::AbstractChar, A::Matrix{Float32})::Tuple{Matrix{Float32}, Vector{Float32}, Matrix{Float32}} =
    (LinearAlgebra.LAPACK.chkvalidparam(1, "jobu", jobu, ('A', 'S', 'O', 'N')); LinearAlgebra.LAPACK.chkvalidparam(2, "jobvt", jobvt, ('A', 'S', 'O', 'N'));
     jobu == jobvt == 'O' && throw(ArgumentError("jobu and jobvt cannot both be O")); _la_gesvd!(jobu, jobvt, A))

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
    if uplo == 'U'
        @inbounds for j in 1:n
            local ajj::T
            if !unit
                local d = A[j, j]
                iszero(d) && throw(LinearAlgebra.SingularException(j))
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
                iszero(d) && throw(LinearAlgebra.SingularException(j))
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

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK geqp3! kernel replacing libblastrampoline dgeqp3/sgeqp3/zgeqp3/cgeqp3 foreign calls" Base.size function _la_geqp3!(A::AbstractMatrix{T}, jpvt::AbstractVector{Int64}, tau::AbstractVector{T})::Tuple{AbstractMatrix{T}, AbstractVector{T}, AbstractVector{Int64}} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(A, jpvt, tau)
    LinearAlgebra.chkstride1(A, jpvt, tau)
    local m, n = size(A)
    length(tau) != min(m, n) && throw(DimensionMismatch(lazy"tau has length $(length(tau)), but needs length $(min(m, n))"))
    length(jpvt) != n && throw(DimensionMismatch(lazy"jpvt has length $(length(jpvt)), but needs length $n"))
    local k = min(m, n)
    local nfxd = 0
    @inbounds for j in 1:n
        if jpvt[j] != 0
            nfxd += 1
            if j != nfxd
                for i in 1:m
                    local tmp = A[i, j]
                    A[i, j] = A[i, nfxd]
                    A[i, nfxd] = tmp
                end
                jpvt[j] = jpvt[nfxd]
                jpvt[nfxd] = Int64(j)
            else
                jpvt[j] = Int64(j)
            end
        else
            jpvt[j] = Int64(j)
        end
    end
    local nfxd_k = min(nfxd, k)
    @inbounds for j in 1:nfxd_k
        tau[j] = _la_householder!(A, j, m, n)
    end
    local R = real(T)
    @inbounds for j in (nfxd_k + 1):k
        local pvt = j
        local maxn = R(-1)
        for c in j:n
            local cn = zero(R)
            for i in j:m
                cn += abs2(A[i, c])
            end
            if cn > maxn
                maxn = cn
                pvt = c
            end
        end
        if pvt != j
            for i in 1:m
                local tmp = A[i, j]
                A[i, j] = A[i, pvt]
                A[i, pvt] = tmp
            end
            local jt = jpvt[j]
            jpvt[j] = jpvt[pvt]
            jpvt[pvt] = jt
        end
        tau[j] = _la_householder!(A, j, m, n)
    end
    return A, tau, jpvt
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK tzrzf! kernel replacing libblastrampoline dtzrzf/stzrzf/ztzrzf/ctzrzf foreign calls" Base.similar function _la_tzrzf!(A::AbstractMatrix{T})::Tuple{AbstractMatrix{T}, Any} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(A)
    LinearAlgebra.chkstride1(A)
    local m, n = size(A)
    n < m && throw(DimensionMismatch("input matrix A has dimensions ($m,$n), but cannot have fewer columns than rows"))
    local tau = similar(A, T, m)
    if m == 0 || m == n
        @inbounds for i in 1:m
            tau[i] = zero(T)
        end
        return A, tau
    end
    local R = real(T)
    local l = n - m
    @inbounds for i in m:-1:1
        local alpha = A[i, i]
        local xscale = zero(R)
        local xssq = one(R)
        for c in 1:l
            local ax = abs(A[i, m + c])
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
        if iszero(xnorm) && iszero(imag(alpha))
            tau[i] = zero(T)
        else
            local ra = real(alpha)
            local ia = imag(alpha)
            local norm_all = hypot(abs(alpha), xnorm)
            local beta = ra >= zero(R) ? -norm_all : norm_all
            # Netlib zlatrz: Z = H(1)...H(m) with H(i) = I - tau[i] * u_i * u_i^H,
            # u_i = [1; z] where z = conj(x / (alpha - beta)) is stored in A[i, m+1:n]
            # and tau[i] = (beta - alpha) / beta, so [alpha, x^T] * H(i)^H = [beta, 0].
            local tau_i = T <: Complex ? T((beta - ra) / beta, -ia / beta) : T((beta - ra) / beta)
            local inv_diff = inv(alpha - T(beta))
            A[i, i] = T(beta)
            for c in 1:l
                A[i, m + c] = conj(A[i, m + c] * inv_diff)
            end
            tau[i] = tau_i
            local ctau = conj(tau_i)
            if !iszero(ctau)
                for r in 1:(i - 1)
                    local w = A[r, i]
                    for c in 1:l
                        w += A[r, m + c] * A[i, m + c]
                    end
                    local wt = w * ctau
                    A[r, i] -= wt
                    for c in 1:l
                        A[r, m + c] -= wt * conj(A[i, m + c])
                    end
                end
            end
        end
    end
    return A, tau
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK ormrz! kernel replacing libblastrampoline dormrz/sormrz/zunmrz/cunmrz foreign calls" Base.size function _la_ormrz!(side::AbstractChar, trans::AbstractChar, A::AbstractMatrix{T}, tau::AbstractVector{T}, C::AbstractMatrix{T})::AbstractMatrix{T} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(A, tau, C)
    LinearAlgebra.LAPACK.chktrans(trans)
    LinearAlgebra.LAPACK.chkside(side)
    LinearAlgebra.chkstride1(A, tau, C)
    local m, n = size(C)
    local k = length(tau)
    local ma, na = size(A)
    # LAPACK reads past A here; LinearAlgebra's own ormrz! does not look
    na != size(C, side == 'L' ? 1 : 2) && throw(DimensionMismatch(lazy"A has $na columns, but C has size ($m,$n) and side is $side"))
    local l = na - ma
    (m == 0 || n == 0 || k == 0 || l == 0) && return C
    local left = side == 'L'
    local notran = trans == 'N'
    local conj_tau = !notran
    # Z = H(1) * H(2) * ... * H(k), where H(i) = I - tau[i] * u_i * u_i', u_i has 1 at pos i and A[i, ma+1:na] at tail
    local istart = (left && !notran) || (!left && notran) ? 1 : k
    local iend   = (left && !notran) || (!left && notran) ? k : 1
    local istep  = istart <= iend ? 1 : -1
    if left
        local tail_off = m - l
        @inbounds for i in istart:istep:iend
            local ti = conj_tau ? conj(tau[i]) : tau[i]
            iszero(ti) && continue
            for col in 1:n
                local w = C[i, col]
                for c in 1:l
                    w += conj(A[i, ma + c]) * C[tail_off + c, col]
                end
                local wt = ti * w
                C[i, col] -= wt
                for c in 1:l
                    C[tail_off + c, col] -= A[i, ma + c] * wt
                end
            end
        end
    else
        local tail_off = n - l
        @inbounds for i in istart:istep:iend
            local ti = conj_tau ? conj(tau[i]) : tau[i]
            iszero(ti) && continue
            for row in 1:m
                local w = C[row, i]
                for c in 1:l
                    w += C[row, tail_off + c] * A[i, ma + c]
                end
                local wt = w * ti
                C[row, i] -= wt
                for c in 1:l
                    C[row, tail_off + c] -= wt * conj(A[i, ma + c])
                end
            end
        end
    end
    return C
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK laic1! kernel replacing libblastrampoline dlaic1/slaic1/zlaic1/claic1 foreign calls" Base.eps function _la_laic1!(job::Integer, x::AbstractVector{T}, sest::R, w::AbstractVector{T}, gamma::T)::Tuple{R, T, T} where {R<:Union{Float32, Float64}, T<:Union{R, Complex{R}}}
    LinearAlgebra.require_one_based_indexing(x, w)
    LinearAlgebra.LAPACK.chkvalidparam(1, "job", job, (1, 2))
    length(x) != length(w) && throw(DimensionMismatch(lazy"vectors must have same length, but length of x is $(length(x)) and length of w is $(length(w))"))
    local j = length(x)
    local alpha = zero(T)
    @inbounds for i in 1:j
        alpha += conj(x[i]) * w[i]
    end
    local absalp = abs(alpha)
    local absgam = abs(gamma)
    local absest = abs(sest)
    local epsv = eps(R)
    local sestpr::R
    local s::T
    local c::T
    if job == 1
        if iszero(sest)
            local s1 = max(absgam, absalp)
            if iszero(s1)
                return zero(R), one(T), zero(T)
            else
                local s1_ = alpha / s1
                local s2_ = gamma / s1
                local tmp = sqrt(abs2(s1_) + abs2(s2_))
                return s1 * tmp, s1_ / tmp, s2_ / tmp
            end
        elseif absgam <= epsv * absest
            return absest, one(T), zero(T)
        elseif absalp <= epsv * absest
            local s1 = absgam
            local s2 = absest
            if s1 <= s2
                return s2, one(T), zero(T)
            else
                return s1, zero(T), one(T)
            end
        elseif absest <= epsv * absalp || absest <= epsv * absgam
            local s1 = absgam
            local s2 = absalp
            if s1 <= s2
                local tmp = s1 / s2
                local scl = sqrt(one(R) + tmp * tmp)
                return s2 * scl, (alpha / s2) / scl, (gamma / s2) / scl
            else
                local tmp = s2 / s1
                local scl = sqrt(one(R) + tmp * tmp)
                return s1 * scl, (alpha / s1) / scl, (gamma / s1) / scl
            end
        else
            local zeta1 = absalp / absest
            local zeta2 = absgam / absest
            local b = (one(R) - zeta1 * zeta1 - zeta2 * zeta2) * R(0.5)
            local cc = zeta1 * zeta1
            local t = b > zero(R) ? cc / (b + sqrt(b * b + cc)) : sqrt(b * b + cc) - b
            local sine = -(alpha / absest) / t
            local cosine = -(gamma / absest) / (one(R) + t)
            local tmp = sqrt(abs2(sine) + abs2(cosine))
            return sqrt(t + one(R)) * absest, sine / tmp, cosine / tmp
        end
    else
        if iszero(sest)
            local s1 = max(absgam, absalp)
            if iszero(s1)
                return zero(R), zero(T), one(T)
            else
                local s1_ = -gamma / s1
                local s2_ = alpha / s1
                local tmp = sqrt(abs2(s1_) + abs2(s2_))
                return zero(R), s1_ / tmp, s2_ / tmp
            end
        elseif absgam <= epsv * absest
            return absgam, zero(T), one(T)
        elseif absalp <= epsv * absest
            local s1 = absgam
            local s2 = absest
            if s1 <= s2
                return s1, zero(T), one(T)
            else
                return s2, one(T), zero(T)
            end
        elseif absest <= epsv * absalp || absest <= epsv * absgam
            local s1 = absgam
            local s2 = absalp
            if s1 <= s2
                local tmp = s1 / s2
                local c_ = sqrt(one(R) + tmp * tmp)
                return absest * (tmp / c_), -(gamma / s2) / c_, (alpha / s2) / c_
            else
                local tmp = s2 / s1
                local s_ = sqrt(one(R) + tmp * tmp)
                return absest / s_, -(gamma / s1) / s_, (alpha / s1) / s_
            end
        else
            local zeta1 = absalp / absest
            local zeta2 = absgam / absest
            local normina = max(one(R) + zeta1 * zeta1 + zeta1 * zeta2, zeta1 * zeta2 + zeta2 * zeta2)
            local test = one(R) + R(2) * (zeta1 - zeta2) * (zeta1 + zeta2)
            if test >= zero(R)
                local root = (zeta1 * zeta1 + zeta2 * zeta2 + one(R) + sqrt(test * test + R(4) * zeta1 * zeta1 * zeta2 * zeta2)) * R(0.5)
                local b = (zeta2 * zeta2 + zeta1 * zeta1 - one(R)) * R(0.5)
                local cc = zeta1 * zeta1
                local t = b >= zero(R) ? -cc / (b + sqrt(b * b + cc)) : b - sqrt(b * b + cc)
                local sine = -(alpha / absest) / t
                local cosine = -(gamma / absest) / (one(R) + t)
                local tmp = sqrt(abs2(sine) + abs2(cosine))
                local sestpr_val = sqrt(max(zero(R), one(R) + t)) * absest
                return sestpr_val, sine / tmp, cosine / tmp
            else
                local b = (zeta2 * zeta2 + zeta1 * zeta1 - one(R)) * R(0.5)
                local cc = zeta2 * zeta2
                local t = b >= zero(R) ? cc / (b + sqrt(b * b + cc)) : sqrt(b * b + cc) - b
                local sine = -(alpha / absest) / (one(R) + t)
                local cosine = -(gamma / absest) / t
                local tmp = sqrt(abs2(sine) + abs2(cosine))
                local sestpr_val = sqrt(max(zero(R), t)) * absest
                return sestpr_val, sine / tmp, cosine / tmp
            end
        end
    end
end

# (`ipiv` is of any type, as in _la_gesv_inplace!)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK sytrf!/sytrf_rook!/hetrf!/hetrf_rook! Bunch-Kaufman kernel replacing libblastrampoline foreign calls" LinearAlgebra.checksquare function _la_sytrf_core!(uplo::AbstractChar, A::AbstractMatrix{T}, ipiv::Any, herm::Bool, rook::Bool)::Tuple{AbstractMatrix{T}, AbstractVector{Int64}, Int64} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(A)
    LinearAlgebra.chkstride1(A)
    local n = LinearAlgebra.checksquare(A)
    LinearAlgebra.BLAS.chkuplo(uplo)
    local info = Int64(0)
    n == 0 && return A, ipiv, info
    local R = real(T)
    local alpha = R((1.0 + sqrt(17.0)) / 8.0)
    local cabs1(z) = abs(real(z)) + abs(imag(z))
    local _tval(z) = herm ? conj(z) : z
    if uplo == 'U'
        local k = n
        @inbounds while k >= 1
            local kstep = 1
            local absakk = herm ? abs(real(A[k, k])) : cabs1(A[k, k])
            local imax = 1
            local colmax = zero(R)
            if k > 1
                for i in 1:(k - 1)
                    local v = cabs1(A[i, k])
                    if v > colmax
                        colmax = v
                        imax = i
                    end
                end
            end
            local kp = k
            if max(absakk, colmax) == zero(R)
                info == 0 && (info = Int64(k))
                kp = k
                herm && (A[k, k] = T(real(A[k, k])))
            else
                if absakk >= alpha * colmax
                    kp = k
                else
                    local rowmax = zero(R)
                    for j in (imax + 1):k
                        local v = cabs1(A[imax, j])
                        v > rowmax && (rowmax = v)
                    end
                    for i in 1:(imax - 1)
                        local v = cabs1(A[i, imax])
                        v > rowmax && (rowmax = v)
                    end
                    if absakk >= alpha * colmax * (colmax / rowmax)
                        kp = k
                    elseif (herm ? abs(real(A[imax, imax])) : cabs1(A[imax, imax])) >= alpha * rowmax
                        kp = imax
                    else
                        kp = imax
                        kstep = 2
                    end
                end
                local kk = k - kstep + 1
                if kp != kk
                    for i in 1:(kp - 1)
                        local tmp = A[i, kk]; A[i, kk] = A[i, kp]; A[i, kp] = tmp
                    end
                    for j in (kp + 1):(kk - 1)
                        local tmp = A[j, kk]
                        A[j, kk] = _tval(A[kp, j])
                        A[kp, j] = _tval(tmp)
                    end
                    herm && (A[kp, kk] = conj(A[kp, kk]))
                    local tmp = A[kk, kk]; A[kk, kk] = A[kp, kp]; A[kp, kp] = tmp
                    if kstep == 2
                        local t2 = A[k - 1, k]; A[k - 1, k] = A[kp, k]; A[kp, k] = t2
                    end
                end
                if kstep == 1
                    herm && (A[k, k] = T(real(A[k, k])))
                    local r1 = inv(A[k, k])
                    for j in 1:(k - 1)
                        local wj = _tval(A[j, k])
                        if !iszero(wj)
                            local scale = -wj * r1
                            for i in 1:j
                                A[i, j] += A[i, k] * scale
                            end
                            herm && (A[j, j] = T(real(A[j, j])))
                        end
                    end
                    for i in 1:(k - 1)
                        A[i, k] *= r1
                    end
                else
                    herm && (A[k - 1, k - 1] = T(real(A[k - 1, k - 1])); A[k, k] = T(real(A[k, k])))
                    if k > 2
                        local d12 = A[k - 1, k]
                        if herm
                            local a11 = real(A[k - 1, k - 1])
                            local a22 = real(A[k, k])
                            local det = a11 * a22 - abs2(d12)
                            local invdet = inv(det)
                            for j in (k - 2):-1:1
                                local aj1 = A[j, k - 1]
                                local aj2 = A[j, k]
                                local wkm1 = (a22 * aj1 - conj(d12) * aj2) * invdet
                                local wk   = (a11 * aj2 - d12 * aj1) * invdet
                                local cwk = conj(wk)
                                local cwkm1 = conj(wkm1)
                                for i in j:-1:1
                                    A[i, j] -= A[i, k] * cwk + A[i, k - 1] * cwkm1
                                end
                                A[j, j] = T(real(A[j, j]))
                                A[j, k] = wk
                                A[j, k - 1] = wkm1
                            end
                        else
                            local d22 = A[k - 1, k - 1] / d12
                            local d11 = A[k, k] / d12
                            local t = inv(d11 * d22 - one(T))
                            d12 = t / d12
                            for j in (k - 2):-1:1
                                local wkm1 = d12 * (d11 * A[j, k - 1] - A[j, k])
                                local wk   = d12 * (d22 * A[j, k] - A[j, k - 1])
                                for i in j:-1:1
                                    A[i, j] -= A[i, k] * wk + A[i, k - 1] * wkm1
                                end
                                A[j, k] = wk
                                A[j, k - 1] = wkm1
                            end
                        end
                    end
                end
            end
            if kstep == 1
                ipiv[k] = Int64(kp)
            else
                ipiv[k] = rook ? Int64(-k) : Int64(-kp)
                ipiv[k - 1] = Int64(-kp)
            end
            k -= kstep
        end
    else
        local k = 1
        @inbounds while k <= n
            local kstep = 1
            local absakk = herm ? abs(real(A[k, k])) : cabs1(A[k, k])
            local imax = k
            local colmax = zero(R)
            if k < n
                for i in (k + 1):n
                    local v = cabs1(A[i, k])
                    if v > colmax
                        colmax = v
                        imax = i
                    end
                end
            end
            local kp = k
            if max(absakk, colmax) == zero(R)
                info == 0 && (info = Int64(k))
                kp = k
                herm && (A[k, k] = T(real(A[k, k])))
            else
                if absakk >= alpha * colmax
                    kp = k
                else
                    local rowmax = zero(R)
                    for j in k:(imax - 1)
                        local v = cabs1(A[imax, j])
                        v > rowmax && (rowmax = v)
                    end
                    for i in (imax + 1):n
                        local v = cabs1(A[i, imax])
                        v > rowmax && (rowmax = v)
                    end
                    if absakk >= alpha * colmax * (colmax / rowmax)
                        kp = k
                    elseif (herm ? abs(real(A[imax, imax])) : cabs1(A[imax, imax])) >= alpha * rowmax
                        kp = imax
                    else
                        kp = imax
                        kstep = 2
                    end
                end
                local kk = k + kstep - 1
                if kp != kk
                    if kp < n
                        for i in (kp + 1):n
                            local tmp = A[i, kk]; A[i, kk] = A[i, kp]; A[i, kp] = tmp
                        end
                    end
                    for j in (kk + 1):(kp - 1)
                        local tmp = A[j, kk]
                        A[j, kk] = _tval(A[kp, j])
                        A[kp, j] = _tval(tmp)
                    end
                    herm && (A[kp, kk] = conj(A[kp, kk]))
                    local tmp = A[kk, kk]; A[kk, kk] = A[kp, kp]; A[kp, kp] = tmp
                    if kstep == 2
                        local t2 = A[k + 1, k]; A[k + 1, k] = A[kp, k]; A[kp, k] = t2
                    end
                end
                if kstep == 1
                    herm && (A[k, k] = T(real(A[k, k])))
                    local r1 = inv(A[k, k])
                    for j in (k + 1):n
                        local wj = _tval(A[j, k])
                        if !iszero(wj)
                            local scale = -wj * r1
                            for i in j:n
                                A[i, j] += A[i, k] * scale
                            end
                            herm && (A[j, j] = T(real(A[j, j])))
                        end
                    end
                    for i in (k + 1):n
                        A[i, k] *= r1
                    end
                else
                    herm && (A[k, k] = T(real(A[k, k])); A[k + 1, k + 1] = T(real(A[k + 1, k + 1])))
                    if k < n - 1
                        local d21 = A[k + 1, k]
                        if herm
                            local a11 = real(A[k, k])
                            local a22 = real(A[k + 1, k + 1])
                            local det = a11 * a22 - abs2(d21)
                            local invdet = inv(det)
                            for j in (k + 2):n
                                local aj1 = A[j, k]
                                local aj2 = A[j, k + 1]
                                local wk   = (a22 * aj1 - d21 * aj2) * invdet
                                local wkp1 = (a11 * aj2 - conj(d21) * aj1) * invdet
                                local cwk = conj(wk)
                                local cwkp1 = conj(wkp1)
                                for i in j:n
                                    A[i, j] -= A[i, k] * cwk + A[i, k + 1] * cwkp1
                                end
                                A[j, j] = T(real(A[j, j]))
                                A[j, k] = wk
                                A[j, k + 1] = wkp1
                            end
                        else
                            local d11 = A[k + 1, k + 1] / d21
                            local d22 = A[k, k] / d21
                            local t = inv(d11 * d22 - one(T))
                            d21 = t / d21
                            for j in (k + 2):n
                                local wk   = d21 * (d11 * A[j, k] - A[j, k + 1])
                                local wkp1 = d21 * (d22 * A[j, k + 1] - A[j, k])
                                for i in j:n
                                    A[i, j] -= A[i, k] * wk + A[i, k + 1] * wkp1
                                end
                                A[j, k] = wk
                                A[j, k + 1] = wkp1
                            end
                        end
                    end
                end
            end
            if kstep == 1
                ipiv[k] = Int64(kp)
            else
                ipiv[k] = rook ? Int64(-k) : Int64(-kp)
                ipiv[k + 1] = Int64(-kp)
            end
            k += kstep
        end
    end
    return A, ipiv, info
end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK sytrs!/sytrs_rook!/hetrs!/hetrs_rook! Bunch-Kaufman solve kernel replacing libblastrampoline foreign calls" LinearAlgebra.checksquare function _la_sytrs_core!(uplo::AbstractChar, A::AbstractMatrix{T}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{T}, herm::Bool, rook::Bool)::AbstractVecOrMat{T} where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(A, ipiv, B)
    LinearAlgebra.chkstride1(A, B, ipiv)
    local n = LinearAlgebra.checksquare(A)
    LinearAlgebra.BLAS.chkuplo(uplo)
    n != size(B, 1) && throw(DimensionMismatch(lazy"B has first dimension $(size(B, 1)), but needs $n"))
    local nrhs = B isa AbstractVector ? 1 : size(B, 2)
    (n == 0 || nrhs == 0) && return B
    local _getB(i::Int, j::Int) = B isa AbstractVector ? @inbounds(B[i]) : @inbounds(B[i, j])
    local _setB!(i::Int, j::Int, v::T) = B isa AbstractVector ? (@inbounds B[i] = v) : (@inbounds B[i, j] = v)
    local _tval(z) = herm ? conj(z) : z
    if uplo == 'U'
        # Solve U * D * X = B
        local k = n
        @inbounds while k >= 1
            if ipiv[k] > 0
                local kp = Int(ipiv[k])
                if kp != k
                    for j in 1:nrhs
                        local tmp = _getB(k, j); _setB!(k, j, _getB(kp, j)); _setB!(kp, j, tmp)
                    end
                end
                local dkk = herm ? T(real(A[k, k])) : A[k, k]
                for j in 1:nrhs
                    local bkj = _getB(k, j)
                    for i in 1:(k - 1)
                        _setB!(i, j, _getB(i, j) - A[i, k] * bkj)
                    end
                    _setB!(k, j, bkj / dkk)
                end
                k -= 1
            else
                if rook
                    local kp1 = Int(-ipiv[k])
                    if kp1 != k
                        for j in 1:nrhs
                            local tmp = _getB(k, j); _setB!(k, j, _getB(kp1, j)); _setB!(kp1, j, tmp)
                        end
                    end
                    local kp2 = Int(-ipiv[k - 1])
                    if kp2 != k - 1
                        for j in 1:nrhs
                            local tmp = _getB(k - 1, j); _setB!(k - 1, j, _getB(kp2, j)); _setB!(kp2, j, tmp)
                        end
                    end
                else
                    local kp = Int(-ipiv[k])
                    if kp != k - 1
                        for j in 1:nrhs
                            local tmp = _getB(k - 1, j); _setB!(k - 1, j, _getB(kp, j)); _setB!(kp, j, tmp)
                        end
                    end
                end
                for j in 1:nrhs
                    local bkj = _getB(k, j)
                    local bkm1j = _getB(k - 1, j)
                    for i in 1:(k - 2)
                        _setB!(i, j, _getB(i, j) - A[i, k] * bkj - A[i, k - 1] * bkm1j)
                    end
                end
                local akm1k = A[k - 1, k]
                if herm
                    local a11 = real(A[k - 1, k - 1])
                    local a22 = real(A[k, k])
                    local invdet = inv(a11 * a22 - abs2(akm1k))
                    for j in 1:nrhs
                        local b1 = _getB(k - 1, j)
                        local b2 = _getB(k, j)
                        _setB!(k - 1, j, (a22 * b1 - akm1k * b2) * invdet)
                        _setB!(k, j, (a11 * b2 - conj(akm1k) * b1) * invdet)
                    end
                else
                    local akm1 = A[k - 1, k - 1] / akm1k
                    local ak   = A[k, k] / akm1k
                    local denom = akm1 * ak - one(T)
                    for j in 1:nrhs
                        local bkm1 = _getB(k - 1, j) / akm1k
                        local bk   = _getB(k, j) / akm1k
                        _setB!(k - 1, j, (ak * bkm1 - bk) / denom)
                        _setB!(k, j, (akm1 * bk - bkm1) / denom)
                    end
                end
                k -= 2
            end
        end
        # Solve U^T * X = B (or U^H * X = B)
        k = 1
        @inbounds while k <= n
            if ipiv[k] > 0
                for j in 1:nrhs
                    local s = _getB(k, j)
                    for i in 1:(k - 1)
                        s -= _tval(A[i, k]) * _getB(i, j)
                    end
                    _setB!(k, j, s)
                end
                local kp = Int(ipiv[k])
                if kp != k
                    for j in 1:nrhs
                        local tmp = _getB(k, j); _setB!(k, j, _getB(kp, j)); _setB!(kp, j, tmp)
                    end
                end
                k += 1
            else
                for j in 1:nrhs
                    local s1 = _getB(k, j)
                    local s2 = _getB(k + 1, j)
                    for i in 1:(k - 1)
                        local bij = _getB(i, j)
                        s1 -= _tval(A[i, k]) * bij
                        s2 -= _tval(A[i, k + 1]) * bij
                    end
                    _setB!(k, j, s1)
                    _setB!(k + 1, j, s2)
                end
                if rook
                    local kp2 = Int(-ipiv[k])
                    if kp2 != k
                        for j in 1:nrhs
                            local tmp = _getB(k, j); _setB!(k, j, _getB(kp2, j)); _setB!(kp2, j, tmp)
                        end
                    end
                    local kp1 = Int(-ipiv[k + 1])
                    if kp1 != k + 1
                        for j in 1:nrhs
                            local tmp = _getB(k + 1, j); _setB!(k + 1, j, _getB(kp1, j)); _setB!(kp1, j, tmp)
                        end
                    end
                else
                    local kp = Int(-ipiv[k])
                    if kp != k
                        for j in 1:nrhs
                            local tmp = _getB(k, j); _setB!(k, j, _getB(kp, j)); _setB!(kp, j, tmp)
                        end
                    end
                end
                k += 2
            end
        end
    else
        # Solve L * D * X = B
        local k = 1
        @inbounds while k <= n
            if ipiv[k] > 0
                local kp = Int(ipiv[k])
                if kp != k
                    for j in 1:nrhs
                        local tmp = _getB(k, j); _setB!(k, j, _getB(kp, j)); _setB!(kp, j, tmp)
                    end
                end
                local dkk = herm ? T(real(A[k, k])) : A[k, k]
                for j in 1:nrhs
                    local bkj = _getB(k, j)
                    for i in (k + 1):n
                        _setB!(i, j, _getB(i, j) - A[i, k] * bkj)
                    end
                    _setB!(k, j, bkj / dkk)
                end
                k += 1
            else
                if rook
                    local kp1 = Int(-ipiv[k])
                    if kp1 != k
                        for j in 1:nrhs
                            local tmp = _getB(k, j); _setB!(k, j, _getB(kp1, j)); _setB!(kp1, j, tmp)
                        end
                    end
                    local kp2 = Int(-ipiv[k + 1])
                    if kp2 != k + 1
                        for j in 1:nrhs
                            local tmp = _getB(k + 1, j); _setB!(k + 1, j, _getB(kp2, j)); _setB!(kp2, j, tmp)
                        end
                    end
                else
                    local kp = Int(-ipiv[k])
                    if kp != k + 1
                        for j in 1:nrhs
                            local tmp = _getB(k + 1, j); _setB!(k + 1, j, _getB(kp, j)); _setB!(kp, j, tmp)
                        end
                    end
                end
                for j in 1:nrhs
                    local bkj = _getB(k, j)
                    local bkp1j = _getB(k + 1, j)
                    for i in (k + 2):n
                        _setB!(i, j, _getB(i, j) - A[i, k] * bkj - A[i, k + 1] * bkp1j)
                    end
                end
                local akp1k = A[k + 1, k]
                if herm
                    local a11 = real(A[k, k])
                    local a22 = real(A[k + 1, k + 1])
                    local invdet = inv(a11 * a22 - abs2(akp1k))
                    for j in 1:nrhs
                        local b1 = _getB(k, j)
                        local b2 = _getB(k + 1, j)
                        _setB!(k, j, (a22 * b1 - conj(akp1k) * b2) * invdet)
                        _setB!(k + 1, j, (a11 * b2 - akp1k * b1) * invdet)
                    end
                else
                    local ak   = A[k, k] / akp1k
                    local akp1 = A[k + 1, k + 1] / akp1k
                    local denom = ak * akp1 - one(T)
                    for j in 1:nrhs
                        local bk   = _getB(k, j) / akp1k
                        local bkp1 = _getB(k + 1, j) / akp1k
                        _setB!(k, j, (akp1 * bk - bkp1) / denom)
                        _setB!(k + 1, j, (ak * bkp1 - bk) / denom)
                    end
                end
                k += 2
            end
        end
        # Solve L^T * X = B (or L^H * X = B)
        k = n
        @inbounds while k >= 1
            if ipiv[k] > 0
                for j in 1:nrhs
                    local s = _getB(k, j)
                    for i in (k + 1):n
                        s -= _tval(A[i, k]) * _getB(i, j)
                    end
                    _setB!(k, j, s)
                end
                local kp = Int(ipiv[k])
                if kp != k
                    for j in 1:nrhs
                        local tmp = _getB(k, j); _setB!(k, j, _getB(kp, j)); _setB!(kp, j, tmp)
                    end
                end
                k -= 1
            else
                for j in 1:nrhs
                    local s2 = _getB(k, j)
                    local s1 = _getB(k - 1, j)
                    for i in (k + 1):n
                        local bij = _getB(i, j)
                        s2 -= _tval(A[i, k]) * bij
                        s1 -= _tval(A[i, k - 1]) * bij
                    end
                    _setB!(k, j, s2)
                    _setB!(k - 1, j, s1)
                end
                if rook
                    local kp2 = Int(-ipiv[k])
                    if kp2 != k
                        for j in 1:nrhs
                            local tmp = _getB(k, j); _setB!(k, j, _getB(kp2, j)); _setB!(kp2, j, tmp)
                        end
                    end
                    local kp1 = Int(-ipiv[k - 1])
                    if kp1 != k - 1
                        for j in 1:nrhs
                            local tmp = _getB(k - 1, j); _setB!(k - 1, j, _getB(kp1, j)); _setB!(kp1, j, tmp)
                        end
                    end
                else
                    local kp = Int(-ipiv[k])
                    if kp != k
                        for j in 1:nrhs
                            local tmp = _getB(k, j); _setB!(k, j, _getB(kp, j)); _setB!(kp, j, tmp)
                        end
                    end
                end
                k -= 2
            end
        end
    end
    return B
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
    _la_trsolve_vec!(uplo, trans, diag, A, x, 1, false)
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
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "pure-Julia LAPACK gesv! in-place kernel replacing libblastrampoline dgesv/sgesv/zgesv/cgesv foreign calls" LinearAlgebra.SingularException function _la_gesv_inplace!(A::AbstractMatrix{T}, ipiv::Any, B::AbstractVecOrMat{T})::Nothing where {T<:Union{Float32, Float64, ComplexF32, ComplexF64}}
    LinearAlgebra.require_one_based_indexing(A, B)
    LinearAlgebra.chkstride1(A, B)
    local n = LinearAlgebra.checksquare(A)
    size(B, 1) != n && throw(DimensionMismatch(lazy"B has leading dimension $(size(B, 1)), but needs $n"))
    local _, _, info = _la_getrf!(A, ipiv, true)
    info > 0 && throw(LinearAlgebra.SingularException(info))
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

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.geqp3!(Float64) overlay routing libblastrampoline dgeqp3 to pure Julia" LinearAlgebra.LAPACK.geqp3! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.geqp3!(A::AbstractMatrix{Float64}, jpvt::AbstractVector{Int64}, tau::AbstractVector{Float64})::Tuple{AbstractMatrix{Float64}, AbstractVector{Float64}, AbstractVector{Int64}} = _la_geqp3!(A, jpvt, tau)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.geqp3!(Float32) overlay routing libblastrampoline sgeqp3 to pure Julia" LinearAlgebra.LAPACK.geqp3! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.geqp3!(A::AbstractMatrix{Float32}, jpvt::AbstractVector{Int64}, tau::AbstractVector{Float32})::Tuple{AbstractMatrix{Float32}, AbstractVector{Float32}, AbstractVector{Int64}} = _la_geqp3!(A, jpvt, tau)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.geqp3!(ComplexF64) overlay routing libblastrampoline zgeqp3 to pure Julia" LinearAlgebra.LAPACK.geqp3! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.geqp3!(A::AbstractMatrix{ComplexF64}, jpvt::AbstractVector{Int64}, tau::AbstractVector{ComplexF64})::Tuple{AbstractMatrix{ComplexF64}, AbstractVector{ComplexF64}, AbstractVector{Int64}} = _la_geqp3!(A, jpvt, tau)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.geqp3!(ComplexF32) overlay routing libblastrampoline cgeqp3 to pure Julia" LinearAlgebra.LAPACK.geqp3! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.geqp3!(A::AbstractMatrix{ComplexF32}, jpvt::AbstractVector{Int64}, tau::AbstractVector{ComplexF32})::Tuple{AbstractMatrix{ComplexF32}, AbstractVector{ComplexF32}, AbstractVector{Int64}} = _la_geqp3!(A, jpvt, tau)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.tzrzf!(Float64) overlay routing libblastrampoline dtzrzf to pure Julia" LinearAlgebra.LAPACK.tzrzf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.tzrzf!(A::AbstractMatrix{Float64})::Tuple{AbstractMatrix{Float64}, Any} = _la_tzrzf!(A)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.tzrzf!(Float32) overlay routing libblastrampoline stzrzf to pure Julia" LinearAlgebra.LAPACK.tzrzf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.tzrzf!(A::AbstractMatrix{Float32})::Tuple{AbstractMatrix{Float32}, Any} = _la_tzrzf!(A)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.tzrzf!(ComplexF64) overlay routing libblastrampoline ztzrzf to pure Julia" LinearAlgebra.LAPACK.tzrzf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.tzrzf!(A::AbstractMatrix{ComplexF64})::Tuple{AbstractMatrix{ComplexF64}, Any} = _la_tzrzf!(A)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.tzrzf!(ComplexF32) overlay routing libblastrampoline ctzrzf to pure Julia" LinearAlgebra.LAPACK.tzrzf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.tzrzf!(A::AbstractMatrix{ComplexF32})::Tuple{AbstractMatrix{ComplexF32}, Any} = _la_tzrzf!(A)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.ormrz!(Float64) overlay routing libblastrampoline dormrz to pure Julia" LinearAlgebra.LAPACK.ormrz! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.ormrz!(side::AbstractChar, trans::AbstractChar, A::AbstractMatrix{Float64}, tau::AbstractVector{Float64}, C::AbstractMatrix{Float64})::AbstractMatrix{Float64} = _la_ormrz!(side, trans, A, tau, C)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.ormrz!(Float32) overlay routing libblastrampoline sormrz to pure Julia" LinearAlgebra.LAPACK.ormrz! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.ormrz!(side::AbstractChar, trans::AbstractChar, A::AbstractMatrix{Float32}, tau::AbstractVector{Float32}, C::AbstractMatrix{Float32})::AbstractMatrix{Float32} = _la_ormrz!(side, trans, A, tau, C)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.ormrz!(ComplexF64) overlay routing libblastrampoline zunmrz to pure Julia" LinearAlgebra.LAPACK.ormrz! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.ormrz!(side::AbstractChar, trans::AbstractChar, A::AbstractMatrix{ComplexF64}, tau::AbstractVector{ComplexF64}, C::AbstractMatrix{ComplexF64})::AbstractMatrix{ComplexF64} = _la_ormrz!(side, trans, A, tau, C)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.ormrz!(ComplexF32) overlay routing libblastrampoline cunmrz to pure Julia" LinearAlgebra.LAPACK.ormrz! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.ormrz!(side::AbstractChar, trans::AbstractChar, A::AbstractMatrix{ComplexF32}, tau::AbstractVector{ComplexF32}, C::AbstractMatrix{ComplexF32})::AbstractMatrix{ComplexF32} = _la_ormrz!(side, trans, A, tau, C)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.laic1!(Float64) overlay routing libblastrampoline dlaic1 to pure Julia" LinearAlgebra.LAPACK.laic1! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.laic1!(job::Integer, x::AbstractVector{Float64}, sest::Float64, w::AbstractVector{Float64}, gamma::Float64)::Tuple{Float64, Float64, Float64} = _la_laic1!(job, x, sest, w, gamma)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.laic1!(Float32) overlay routing libblastrampoline slaic1 to pure Julia" LinearAlgebra.LAPACK.laic1! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.laic1!(job::Integer, x::AbstractVector{Float32}, sest::Float32, w::AbstractVector{Float32}, gamma::Float32)::Tuple{Float32, Float32, Float32} = _la_laic1!(job, x, sest, w, gamma)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.laic1!(ComplexF64) overlay routing libblastrampoline zlaic1 to pure Julia" LinearAlgebra.LAPACK.laic1! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.laic1!(job::Integer, x::AbstractVector{ComplexF64}, sest::Float64, w::AbstractVector{ComplexF64}, gamma::ComplexF64)::Tuple{Float64, ComplexF64, ComplexF64} = _la_laic1!(job, x, sest, w, gamma)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.laic1!(ComplexF32) overlay routing libblastrampoline claic1 to pure Julia" LinearAlgebra.LAPACK.laic1! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.laic1!(job::Integer, x::AbstractVector{ComplexF32}, sest::Float32, w::AbstractVector{ComplexF32}, gamma::ComplexF32)::Tuple{Float32, ComplexF32, ComplexF32} = _la_laic1!(job, x, sest, w, gamma)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.sytrf!(Float64) overlay routing libblastrampoline dsytrf to pure Julia" LinearAlgebra.LAPACK.sytrf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.sytrf!(uplo::AbstractChar, A::AbstractMatrix{Float64}, ipiv::AbstractVector{Int64})::Tuple{AbstractMatrix{Float64}, AbstractVector{Int64}, Int64} = _la_sytrf_core!(uplo, A, ipiv, false, false)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.sytrf!(Float32) overlay routing libblastrampoline ssytrf to pure Julia" LinearAlgebra.LAPACK.sytrf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.sytrf!(uplo::AbstractChar, A::AbstractMatrix{Float32}, ipiv::AbstractVector{Int64})::Tuple{AbstractMatrix{Float32}, AbstractVector{Int64}, Int64} = _la_sytrf_core!(uplo, A, ipiv, false, false)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.sytrf!(ComplexF64) overlay routing libblastrampoline zsytrf to pure Julia" LinearAlgebra.LAPACK.sytrf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.sytrf!(uplo::AbstractChar, A::AbstractMatrix{ComplexF64}, ipiv::AbstractVector{Int64})::Tuple{AbstractMatrix{ComplexF64}, AbstractVector{Int64}, Int64} = _la_sytrf_core!(uplo, A, ipiv, false, false)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.sytrf!(ComplexF32) overlay routing libblastrampoline csytrf to pure Julia" LinearAlgebra.LAPACK.sytrf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.sytrf!(uplo::AbstractChar, A::AbstractMatrix{ComplexF32}, ipiv::AbstractVector{Int64})::Tuple{AbstractMatrix{ComplexF32}, AbstractVector{Int64}, Int64} = _la_sytrf_core!(uplo, A, ipiv, false, false)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.sytrs!(Float64) overlay routing libblastrampoline dsytrs to pure Julia" LinearAlgebra.LAPACK.sytrs! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.sytrs!(uplo::AbstractChar, A::AbstractMatrix{Float64}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{Float64})::AbstractVecOrMat{Float64} = _la_sytrs_core!(uplo, A, ipiv, B, false, false)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.sytrs!(Float32) overlay routing libblastrampoline ssytrs to pure Julia" LinearAlgebra.LAPACK.sytrs! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.sytrs!(uplo::AbstractChar, A::AbstractMatrix{Float32}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{Float32})::AbstractVecOrMat{Float32} = _la_sytrs_core!(uplo, A, ipiv, B, false, false)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.sytrs!(ComplexF64) overlay routing libblastrampoline zsytrs to pure Julia" LinearAlgebra.LAPACK.sytrs! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.sytrs!(uplo::AbstractChar, A::AbstractMatrix{ComplexF64}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{ComplexF64})::AbstractVecOrMat{ComplexF64} = _la_sytrs_core!(uplo, A, ipiv, B, false, false)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.sytrs!(ComplexF32) overlay routing libblastrampoline csytrs to pure Julia" LinearAlgebra.LAPACK.sytrs! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.sytrs!(uplo::AbstractChar, A::AbstractMatrix{ComplexF32}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{ComplexF32})::AbstractVecOrMat{ComplexF32} = _la_sytrs_core!(uplo, A, ipiv, B, false, false)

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


@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.sytrf_rook!(Float64) overlay routing libblastrampoline dsytrf_rook to pure Julia" LinearAlgebra.LAPACK.sytrf_rook! @consistent_overlay METHOD_TABLE function LinearAlgebra.LAPACK.sytrf_rook!(uplo::AbstractChar, A::AbstractMatrix{Float64})::Tuple{AbstractMatrix{Float64}, Any, Int64}; local ipiv = similar(A, Int64, LinearAlgebra.checksquare(A)); local _, _, info = _la_sytrf_core!(uplo, A, ipiv, false, true); return A, ipiv, info; end
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.sytrf_rook!(Float32) overlay routing libblastrampoline ssytrf_rook to pure Julia" LinearAlgebra.LAPACK.sytrf_rook! @consistent_overlay METHOD_TABLE function LinearAlgebra.LAPACK.sytrf_rook!(uplo::AbstractChar, A::AbstractMatrix{Float32})::Tuple{AbstractMatrix{Float32}, Any, Int64}; local ipiv = similar(A, Int64, LinearAlgebra.checksquare(A)); local _, _, info = _la_sytrf_core!(uplo, A, ipiv, false, true); return A, ipiv, info; end
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.sytrf_rook!(ComplexF64) overlay routing libblastrampoline zsytrf_rook to pure Julia" LinearAlgebra.LAPACK.sytrf_rook! @consistent_overlay METHOD_TABLE function LinearAlgebra.LAPACK.sytrf_rook!(uplo::AbstractChar, A::AbstractMatrix{ComplexF64})::Tuple{AbstractMatrix{ComplexF64}, Any, Int64}; local ipiv = similar(A, Int64, LinearAlgebra.checksquare(A)); local _, _, info = _la_sytrf_core!(uplo, A, ipiv, false, true); return A, ipiv, info; end
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.sytrf_rook!(ComplexF32) overlay routing libblastrampoline csytrf_rook to pure Julia" LinearAlgebra.LAPACK.sytrf_rook! @consistent_overlay METHOD_TABLE function LinearAlgebra.LAPACK.sytrf_rook!(uplo::AbstractChar, A::AbstractMatrix{ComplexF32})::Tuple{AbstractMatrix{ComplexF32}, Any, Int64}; local ipiv = similar(A, Int64, LinearAlgebra.checksquare(A)); local _, _, info = _la_sytrf_core!(uplo, A, ipiv, false, true); return A, ipiv, info; end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.sytrs_rook!(Float64) overlay routing libblastrampoline dsytrs_rook to pure Julia" LinearAlgebra.LAPACK.sytrs_rook! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.sytrs_rook!(uplo::AbstractChar, A::AbstractMatrix{Float64}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{Float64})::AbstractVecOrMat{Float64} = _la_sytrs_core!(uplo, A, ipiv, B, false, true)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.sytrs_rook!(Float32) overlay routing libblastrampoline ssytrs_rook to pure Julia" LinearAlgebra.LAPACK.sytrs_rook! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.sytrs_rook!(uplo::AbstractChar, A::AbstractMatrix{Float32}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{Float32})::AbstractVecOrMat{Float32} = _la_sytrs_core!(uplo, A, ipiv, B, false, true)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.sytrs_rook!(ComplexF64) overlay routing libblastrampoline zsytrs_rook to pure Julia" LinearAlgebra.LAPACK.sytrs_rook! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.sytrs_rook!(uplo::AbstractChar, A::AbstractMatrix{ComplexF64}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{ComplexF64})::AbstractVecOrMat{ComplexF64} = _la_sytrs_core!(uplo, A, ipiv, B, false, true)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.sytrs_rook!(ComplexF32) overlay routing libblastrampoline csytrs_rook to pure Julia" LinearAlgebra.LAPACK.sytrs_rook! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.sytrs_rook!(uplo::AbstractChar, A::AbstractMatrix{ComplexF32}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{ComplexF32})::AbstractVecOrMat{ComplexF32} = _la_sytrs_core!(uplo, A, ipiv, B, false, true)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.hetrf!(ComplexF64) overlay routing libblastrampoline zhetrf to pure Julia" LinearAlgebra.LAPACK.hetrf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.hetrf!(uplo::AbstractChar, A::AbstractMatrix{ComplexF64}, ipiv::AbstractVector{Int64})::Tuple{AbstractMatrix{ComplexF64}, AbstractVector{Int64}, Int64} = _la_sytrf_core!(uplo, A, ipiv, true, false)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.hetrf!(ComplexF32) overlay routing libblastrampoline chetrf to pure Julia" LinearAlgebra.LAPACK.hetrf! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.hetrf!(uplo::AbstractChar, A::AbstractMatrix{ComplexF32}, ipiv::AbstractVector{Int64})::Tuple{AbstractMatrix{ComplexF32}, AbstractVector{Int64}, Int64} = _la_sytrf_core!(uplo, A, ipiv, true, false)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.hetrs!(ComplexF64) overlay routing libblastrampoline zhetrs to pure Julia" LinearAlgebra.LAPACK.hetrs! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.hetrs!(uplo::AbstractChar, A::AbstractMatrix{ComplexF64}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{ComplexF64})::AbstractVecOrMat{ComplexF64} = _la_sytrs_core!(uplo, A, ipiv, B, true, false)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.hetrs!(ComplexF32) overlay routing libblastrampoline chetrs to pure Julia" LinearAlgebra.LAPACK.hetrs! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.hetrs!(uplo::AbstractChar, A::AbstractMatrix{ComplexF32}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{ComplexF32})::AbstractVecOrMat{ComplexF32} = _la_sytrs_core!(uplo, A, ipiv, B, true, false)

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.hetrf_rook!(ComplexF64) overlay routing libblastrampoline zhetrf_rook to pure Julia" LinearAlgebra.LAPACK.hetrf_rook! @consistent_overlay METHOD_TABLE function LinearAlgebra.LAPACK.hetrf_rook!(uplo::AbstractChar, A::AbstractMatrix{ComplexF64})::Tuple{AbstractMatrix{ComplexF64}, Any, Int64}; local ipiv = similar(A, Int64, LinearAlgebra.checksquare(A)); local _, _, info = _la_sytrf_core!(uplo, A, ipiv, true, true); return A, ipiv, info; end
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.hetrf_rook!(ComplexF32) overlay routing libblastrampoline chetrf_rook to pure Julia" LinearAlgebra.LAPACK.hetrf_rook! @consistent_overlay METHOD_TABLE function LinearAlgebra.LAPACK.hetrf_rook!(uplo::AbstractChar, A::AbstractMatrix{ComplexF32})::Tuple{AbstractMatrix{ComplexF32}, Any, Int64}; local ipiv = similar(A, Int64, LinearAlgebra.checksquare(A)); local _, _, info = _la_sytrf_core!(uplo, A, ipiv, true, true); return A, ipiv, info; end

@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.hetrs_rook!(ComplexF64) overlay routing libblastrampoline zhetrs_rook to pure Julia" LinearAlgebra.LAPACK.hetrs_rook! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.hetrs_rook!(uplo::AbstractChar, A::AbstractMatrix{ComplexF64}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{ComplexF64})::AbstractVecOrMat{ComplexF64} = _la_sytrs_core!(uplo, A, ipiv, B, true, true)
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "LAPACK.hetrs_rook!(ComplexF32) overlay routing libblastrampoline chetrs_rook to pure Julia" LinearAlgebra.LAPACK.hetrs_rook! @consistent_overlay METHOD_TABLE LinearAlgebra.LAPACK.hetrs_rook!(uplo::AbstractChar, A::AbstractMatrix{ComplexF32}, ipiv::AbstractVector{Int64}, B::AbstractVecOrMat{ComplexF32})::AbstractVecOrMat{ComplexF32} = _la_sytrs_core!(uplo, A, ipiv, B, true, true)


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
