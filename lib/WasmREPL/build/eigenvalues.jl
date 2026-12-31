# Eigenvalues, Schur form, Sylvester equations and pivoted QR for general matrices, in Julia, in place of LAPACK's.
# Each kernel is a port of the reference LAPACK routine named above it, in its unblocked form.
# Included into a module inside LinearAlgebra (see pure.jl), next to matrices.jl, whose helpers it does not use.

const _EvReal = Union{Float32, Float64}
const _EvComplex = Union{ComplexF32, ComplexF64}
const _EvFloat = Union{_EvReal, _EvComplex}

@inline _ev_abs1(x::_EvReal) = abs(x)
@inline _ev_abs1(x::_EvComplex) = abs(real(x)) + abs(imag(x))
@inline _ev_at(A, i::Int, j::Int, row::Bool) = @inbounds row ? A[j, i] : A[i, j]

function _ev_range(ilo::Int, ihi::Int, n::Int)
    (1 <= ilo <= max(1, n) && min(ilo, n) <= ihi <= n) ||
        throw(ArgumentError(lazy"ilo = $ilo and ihi = $ihi do not fit a matrix of order $n"))
    nothing
end

# ---- vectors, reflectors and rotations -------------------------------------------------------------

# dnrm2: the norm of A[lo:hi, j], or of A[j, lo:hi] when row is true; the second pass is for sums that over- or underflow
function _ev_nrm2(A::AbstractMatrix{T}, lo::Int, hi::Int, j::Int, row::Bool = false) where {T<:_EvFloat}
    R = real(T)
    s = zero(R)
    for i in lo:hi
        s += abs2(_ev_at(A, i, j, row))
    end
    floatmin(R) / eps(R) <= s < R(Inf) && return sqrt(s)
    m = zero(R)
    for i in lo:hi
        m = max(m, _ev_abs1(_ev_at(A, i, j, row)))
    end
    (iszero(m) || !isfinite(m)) && return m
    s = zero(R)
    for i in lo:hi
        s += abs2(_ev_at(A, i, j, row) / m)
    end
    return m * sqrt(s)
end

@inline _ev_tau(beta::R, a::R) where {R<:_EvReal} = (beta - a) / beta
@inline _ev_tau(beta::R, a::Complex{R}) where {R<:_EvReal} = Complex{R}((beta - real(a)) / beta, -imag(a) / beta)

# dlarfg: H = I - tau*v*v' with H'*[A[i,j]; A[lo:hi,j]] = [beta; 0]; v (its leading 1 left out) and beta replace the column
function _ev_larfg!(A::AbstractMatrix{T}, i::Int, j::Int, lo::Int, hi::Int) where {T<:_EvFloat}
    R = real(T)
    a = @inbounds A[i, j]
    x = _ev_nrm2(A, lo, hi, j)
    iszero(x) && iszero(imag(a)) && return zero(T)
    beta = -copysign(hypot(abs(a), x), real(a))
    f = one(R)
    if abs(beta) < floatmin(R) / eps(R)
        f = inv(floatmin(R))
        @inbounds for r in lo:hi
            A[r, j] *= f
        end
        a *= f
        beta = -copysign(hypot(abs(a), _ev_nrm2(A, lo, hi, j)), real(a))
    end
    c = inv(a - beta)
    @inbounds for r in lo:hi
        A[r, j] *= c
    end
    @inbounds A[i, j] = beta / f
    return _ev_tau(beta, a)
end

# dlarfg for a vector of three: (beta, v2, v3, tau)
function _ev_larfg3(a::T, x::T, y::T) where {T<:_EvFloat}
    R = real(T)
    iszero(x) && iszero(y) && iszero(imag(a)) && return a, x, y, zero(T)
    f = one(R)
    if max(_ev_abs1(a), _ev_abs1(x), _ev_abs1(y)) < floatmin(R) / eps(R)
        f = inv(floatmin(R))
        a *= f; x *= f; y *= f
    end
    beta = -copysign(hypot(abs(a), hypot(abs(x), abs(y))), real(a))
    c = inv(a - beta)
    return T(beta / f), x * c, y * c, _ev_tau(beta, a)
end

# dlarf from the left: C[r1:r2, c1:c2] = (I - tau*v*v')*C, where v = [1; V[r1+1-off:r2-off, k]]
function _ev_left!(C::AbstractMatrix{T}, r1::Int, r2::Int, c1::Int, c2::Int, V::AbstractMatrix{T}, k::Int, off::Int, tau::T) where {T<:_EvFloat}
    iszero(tau) && return nothing
    @inbounds for c in c1:c2
        s = C[r1, c]
        for r in (r1 + 1):r2
            s += conj(V[r - off, k]) * C[r, c]
        end
        s *= tau
        C[r1, c] -= s
        for r in (r1 + 1):r2
            C[r, c] -= V[r - off, k] * s
        end
    end
    nothing
end

# dlarf from the right: C[r1:r2, c1:c2] = C*(I - tau*v*v'), where v = [1; V[c1+1-off:c2-off, k]]
function _ev_right!(C::AbstractMatrix{T}, r1::Int, r2::Int, c1::Int, c2::Int, V::AbstractMatrix{T}, k::Int, off::Int, tau::T, w::Vector{T}) where {T<:_EvFloat}
    iszero(tau) && return nothing
    @inbounds begin
        for r in r1:r2
            w[r] = C[r, c1]
        end
        for c in (c1 + 1):c2
            v = V[c - off, k]
            for r in r1:r2
                w[r] += C[r, c] * v
            end
        end
        for r in r1:r2
            w[r] *= tau
            C[r, c1] -= w[r]
        end
        for c in (c1 + 1):c2
            v = conj(V[c - off, k])
            for r in r1:r2
                C[r, c] -= w[r] * v
            end
        end
    end
    nothing
end

# drot, zrot on columns i and j, rows r1:r2
function _ev_rotcols!(A::AbstractMatrix{T}, r1::Int, r2::Int, i::Int, j::Int, c::R, s::T) where {R<:_EvReal, T<:Union{R, Complex{R}}}
    @inbounds for r in r1:r2
        x, y = A[r, i], A[r, j]
        A[r, i] = c * x + s * y
        A[r, j] = c * y - conj(s) * x
    end
    nothing
end

# drot, zrot on rows i and j, columns c1:c2
function _ev_rotrows!(A::AbstractMatrix{T}, c1::Int, c2::Int, i::Int, j::Int, c::R, s::T) where {R<:_EvReal, T<:Union{R, Complex{R}}}
    @inbounds for k in c1:c2
        x, y = A[i, k], A[j, k]
        A[i, k] = c * x + s * y
        A[j, k] = c * y - conj(s) * x
    end
    nothing
end

function _ev_swapcols!(A::AbstractMatrix, r1::Int, r2::Int, i::Int, j::Int)
    @inbounds for r in r1:r2
        A[r, i], A[r, j] = A[r, j], A[r, i]
    end
    nothing
end

function _ev_swaprows!(A::AbstractMatrix, c1::Int, c2::Int, i::Int, j::Int)
    @inbounds for c in c1:c2
        A[i, c], A[j, c] = A[j, c], A[i, c]
    end
    nothing
end

function _ev_scalecol!(A::AbstractMatrix{T}, r1::Int, r2::Int, j::Int, s::S) where {T<:_EvFloat, S<:_EvFloat}
    @inbounds for r in r1:r2
        A[r, j] *= s
    end
    nothing
end

function _ev_scalerow!(A::AbstractMatrix{T}, c1::Int, c2::Int, i::Int, s::S) where {T<:_EvFloat, S<:_EvFloat}
    @inbounds for c in c1:c2
        A[i, c] *= s
    end
    nothing
end

# ---- balancing and Hessenberg form -----------------------------------------------------------------

# is row i (or column i when col is true) of A[lo:hi, lo:hi] zero off the diagonal
function _ev_isolated(A::AbstractMatrix, i::Int, lo::Int, hi::Int, col::Bool)
    for j in lo:hi
        j == i || iszero(_ev_at(A, j, i, !col)) || return false
    end
    return true
end

# dgebal
function _ev_gebal!(permute::Bool, scaling::Bool, A::AbstractMatrix{T}, scale::AbstractVector{R}) where {R<:_EvReal, T<:Union{R, Complex{R}}}
    n = size(A, 1)
    fill!(scale, one(R))
    k, l = 1, n
    n == 0 && return k, l
    again = permute
    while again                                     # rows that isolate an eigenvalue go down
        again = false
        for i in l:-1:1
            _ev_isolated(A, i, 1, l, false) || continue
            scale[l] = i
            if i != l
                _ev_swapcols!(A, 1, l, i, l)
                _ev_swaprows!(A, k, n, i, l)
            end
            l == 1 && return 1, 1
            again = true
            l -= 1
        end
    end
    again = permute
    while again                                     # columns that isolate an eigenvalue go left
        again = false
        for j in k:l
            _ev_isolated(A, j, k, l, true) || continue
            scale[k] = j
            if j != k
                _ev_swapcols!(A, 1, l, j, k)
                _ev_swaprows!(A, k, n, j, k)
            end
            again = true
            k += 1
        end
    end
    for i in k:l
        scale[i] = one(R)
    end
    two = R(2)
    small1 = floatmin(R) / eps(R)
    big1 = inv(small1)
    small2, big2 = small1 * two, inv(small1 * two)
    again = scaling
    while again
        again = false
        for i in k:l
            c = _ev_nrm2(A, k, l, i)
            r = _ev_nrm2(A, k, l, i, true)
            (iszero(c) || iszero(r)) && continue
            ca = ra = zero(R)
            @inbounds for j in 1:l
                ca = max(ca, abs(A[j, i]))
            end
            @inbounds for j in k:n
                ra = max(ra, abs(A[i, j]))
            end
            isfinite(c + ca + r + ra) || continue
            g = r / two
            f = one(R)
            s = c + r
            while c < g && max(f, c, ca) < big2 && min(r, g, ra) > small2
                f *= two; c *= two; ca *= two
                r /= two; g /= two; ra /= two
            end
            g = c / two
            while g >= r && max(r, ra) < big2 && min(f, c, g, ca) > small2
                f /= two; c /= two; g /= two; ca /= two
                r *= two; ra *= two
            end
            c + r >= R(0.95) * s && continue
            f < 1 && scale[i] < 1 && f * scale[i] <= small1 && continue
            f > 1 && scale[i] > 1 && scale[i] >= big1 / f && continue
            scale[i] *= f
            again = true
            _ev_scalerow!(A, k, n, i, inv(f))
            _ev_scalecol!(A, 1, l, i, f)
        end
    end
    return k, l
end

# dgebak
function _ev_gebak!(permute::Bool, scaling::Bool, right::Bool, ilo::Int, ihi::Int, scale::AbstractVector{R}, V::AbstractMatrix{T}) where {R<:_EvReal, T<:Union{R, Complex{R}}}
    n, m = size(V)
    if scaling && ilo != ihi
        for i in ilo:ihi
            _ev_scalerow!(V, 1, m, i, right ? scale[i] : inv(scale[i]))
        end
    end
    if permute
        for i in (ilo - 1):-1:1
            k = Int(scale[i])
            k == i || _ev_swaprows!(V, 1, m, i, k)
        end
        for i in (ihi + 1):n
            k = Int(scale[i])
            k == i || _ev_swaprows!(V, 1, m, i, k)
        end
    end
    return V
end

# dgehd2
function _ev_gehrd!(A::AbstractMatrix{T}, ilo::Int, ihi::Int, tau::AbstractVector{T}) where {T<:_EvFloat}
    n = size(A, 1)
    fill!(tau, zero(T))
    w = Vector{T}(undef, n)
    for i in ilo:(ihi - 1)
        t = _ev_larfg!(A, i + 1, i, i + 2, ihi)
        _ev_right!(A, 1, ihi, i + 1, ihi, A, i, 0, t, w)
        _ev_left!(A, i + 1, ihi, i + 1, n, A, i, 0, conj(t))
        tau[i] = t
    end
    return A
end

# dorghr with dorg2r
function _ev_orghr!(A::AbstractMatrix{T}, ilo::Int, ihi::Int, tau::AbstractVector{T}) where {T<:_EvFloat}
    n = size(A, 1)
    @inbounds for j in n:-1:1
        inside = ilo < j <= ihi
        for i in 1:n
            A[i, j] = inside && j < i <= ihi ? A[i, j - 1] : zero(T)
        end
        A[j, j] = one(T)
    end
    @inbounds for j in ihi:-1:(ilo + 1)
        t = tau[j - 1]
        _ev_left!(A, j, ihi, j + 1, ihi, A, j, 0, t)
        _ev_scalecol!(A, j + 1, ihi, j, -t)
        A[j, j] = one(T) - t
    end
    return A
end

# dormhr with dorm2r
function _ev_ormhr!(left::Bool, notran::Bool, ilo::Int, ihi::Int, A::AbstractMatrix{T}, tau::AbstractVector{T}, C::AbstractMatrix{T}) where {T<:_EvFloat}
    m, n = size(C)
    w = Vector{T}(undef, left ? 0 : m)
    for i in (left == notran ? ((ihi - 1):-1:ilo) : (ilo:1:(ihi - 1)))
        t = notran ? tau[i] : conj(tau[i])
        left ? _ev_left!(C, i + 1, ihi, 1, n, A, i, 0, t) : _ev_right!(C, 1, m, i + 1, ihi, A, i, 0, t, w)
    end
    return C
end

# ---- the QR iteration ------------------------------------------------------------------------------

# dlanv2: the Schur form of [a b; c d], as (a, b, c, d, wi, cs, sn); wi is zero for two real eigenvalues
function _ev_lanv2(a::R, b::R, c::R, d::R) where {R<:_EvReal}
    cs, sn = one(R), zero(R)
    half = R(0.5)
    if iszero(c)
    elseif iszero(b)
        cs, sn = zero(R), one(R)
        a, b, c, d = d, -c, zero(R), a
    elseif iszero(a - d) && signbit(b) != signbit(c)
    else
        t = a - d
        p = half * t
        bcmax = max(abs(b), abs(c))
        bcmis = min(abs(b), abs(c)) * copysign(one(R), b) * copysign(one(R), c)
        scale = max(abs(p), bcmax)
        z = (p / scale) * p + (bcmax / scale) * bcmis
        if z >= 4 * eps(R)                          # two real eigenvalues
            z = p + copysign(sqrt(scale) * sqrt(z), p)
            a = d + z
            d -= (bcmax / z) * bcmis
            r = hypot(c, z)
            cs, sn = z / r, c / r
            b -= c
            c = zero(R)
        else                                        # complex, or nearly equal: make the diagonal equal
            sigma = b + c
            small = ldexp(one(R), exponent(floatmin(R) / eps(R)) ÷ 2)
            big = inv(small)
            for _ in 1:20
                scale = max(abs(t), abs(sigma))
                f = scale >= big ? small : scale <= small ? big : one(R)
                isone(f) && break
                sigma *= f
                t *= f
            end
            p = half * t
            r = hypot(sigma, t)
            cs = sqrt(half * (one(R) + abs(sigma) / r))
            sn = -(p / (r * cs)) * copysign(one(R), sigma)
            aa, bb = a * cs + b * sn, -a * sn + b * cs
            cc, dd = c * cs + d * sn, -c * sn + d * cs
            a, b = aa * cs + cc * sn, bb * cs + dd * sn
            c, d = -aa * sn + cc * cs, -bb * sn + dd * cs
            t = half * (a + d)
            a = d = t
            if !iszero(c)
                if iszero(b)
                    b, c = -c, zero(R)
                    cs, sn = -sn, cs
                elseif signbit(b) == signbit(c)     # real after all
                    sab, sac = sqrt(abs(b)), sqrt(abs(c))
                    p = copysign(sab * sac, c)
                    r = inv(sqrt(abs(b + c)))
                    a, d = t + p, t - p
                    b -= c
                    c = zero(R)
                    cs1, sn1 = sab * r, sac * r
                    cs, sn = cs * cs1 - sn * sn1, cs * sn1 + sn * cs1
                end
            end
        end
    end
    wi = iszero(c) ? zero(R) : sqrt(abs(b)) * sqrt(abs(c))
    return a, b, c, d, wi, cs, sn
end

# the test of dlahqr and zlahqr for a small H[k, k-1] (Ahues and Tisseur): the first such k from i down, or l
function _ev_split(H::AbstractMatrix{T}, l::Int, i::Int, ilo::Int, ihi::Int, small::R) where {R<:_EvReal, T<:Union{R, Complex{R}}}
    ulp = eps(R)
    @inbounds for k in i:-1:(l + 1)
        sub = _ev_abs1(H[k, k - 1])
        sub <= small && return k
        tst = _ev_abs1(H[k - 1, k - 1]) + _ev_abs1(H[k, k])
        if iszero(tst)
            k - 2 >= ilo && (tst += _ev_abs1(H[k - 1, k - 2]))
            k + 1 <= ihi && (tst += _ev_abs1(H[k + 1, k]))
        end
        if sub <= ulp * tst
            sup = _ev_abs1(H[k - 1, k])
            dk, dd = _ev_abs1(H[k, k]), _ev_abs1(H[k - 1, k - 1] - H[k, k])
            ab, ba = max(sub, sup), min(sub, sup)
            aa, bb = max(dk, dd), min(dk, dd)
            s = aa + ab
            ba * (ab / s) <= max(small, ulp * (bb * (aa / s))) && return k
        end
    end
    return l
end

# dlahqr: 0, or the index of the eigenvalue that did not converge
function _ev_lahqr!(wantt::Bool, wantz::Bool, H::AbstractMatrix{R}, ilo::Int, ihi::Int, wr::AbstractVector{R}, wi::AbstractVector{R}, Z::AbstractMatrix{R}) where {R<:_EvReal}
    n = size(H, 1)
    @inbounds for i in 1:n
        wr[i], wi[i] = H[i, i], zero(R)
    end
    @inbounds for j in ilo:(ihi - 2), i in (j + 2):min(j + 3, ihi)
        H[i, j] = zero(R)
    end
    small = floatmin(R) * ((ihi - ilo + 1) / eps(R))
    limit = 30 * max(10, ihi - ilo + 1)
    i1, i2 = 1, n
    i = ihi
    @inbounds while i >= ilo
        l = ilo
        its = 0
        while true
            l = _ev_split(H, l, i, ilo, ihi, small)
            l > ilo && (H[l, l - 1] = zero(R))
            l >= i - 1 && break
            its += 1
            its > limit && return i
            wantt || ((i1, i2) = (l, i))
            if its % 10 == 0                        # exceptional shift, from the bottom and the top by turns
                q = its % 20 == 0 ? i : l
                s = q == i ? abs(H[i, i - 1]) + abs(H[i - 1, i - 2]) : abs(H[l + 1, l]) + abs(H[l + 2, l + 1])
                h11 = h22 = R(0.75) * s + H[q, q]
                h12, h21 = R(-0.4375) * s, s
            else
                h11, h12, h21, h22 = H[i - 1, i - 1], H[i - 1, i], H[i, i - 1], H[i, i]
            end
            s = abs(h11) + abs(h12) + abs(h21) + abs(h22)
            r1 = r2 = im1 = zero(R)                 # the shifts r1 + im1*i and r2 - im1*i
            if !iszero(s)
                h11 /= s; h12 /= s; h21 /= s; h22 /= s
                tr = (h11 + h22) / 2
                det = (h11 - tr) * (h22 - tr) - h12 * h21
                root = sqrt(abs(det))
                if det >= 0
                    r1 = r2 = tr * s
                    im1 = root * s
                else
                    r1, r2 = tr + root, tr - root
                    r1 = r2 = (abs(r1 - h22) <= abs(r2 - h22) ? r1 : r2) * s
                end
            end
            m = i - 2                               # two small subdiagonals in a row, where the step may start
            v1 = v2 = v3 = zero(R)
            while true
                hmm = H[m, m]
                s = abs(hmm - r2) + im1 + abs(H[m + 1, m])
                h = H[m + 1, m] / s
                v1 = h * H[m, m + 1] + (hmm - r1) * ((hmm - r2) / s) + im1 * (im1 / s)
                v2 = h * (hmm + H[m + 1, m + 1] - r1 - r2)
                v3 = h * H[m + 2, m + 1]
                s = abs(v1) + abs(v2) + abs(v3)
                v1 /= s; v2 /= s; v3 /= s
                m <= l && break
                abs(H[m, m - 1]) * (abs(v2) + abs(v3)) <=
                    eps(R) * abs(v1) * (abs(H[m - 1, m - 1]) + abs(hmm) + abs(H[m + 1, m + 1])) && break
                m -= 1
            end
            for k in m:(i - 1)                      # the double-shift step
                three = k < i - 1
                if k > m
                    v1, v2 = H[k, k - 1], H[k + 1, k - 1]
                    v3 = three ? H[k + 2, k - 1] : zero(R)
                elseif !three
                    v3 = zero(R)
                end
                beta, v2, v3, t1 = _ev_larfg3(v1, v2, v3)
                if k > m
                    H[k, k - 1] = beta
                    H[k + 1, k - 1] = zero(R)
                    three && (H[k + 2, k - 1] = zero(R))
                elseif m > l
                    H[k, k - 1] *= one(R) - t1
                end
                t2, t3 = t1 * v2, t1 * v3
                if three
                    for j in k:i2
                        s = H[k, j] + v2 * H[k + 1, j] + v3 * H[k + 2, j]
                        H[k, j] -= s * t1
                        H[k + 1, j] -= s * t2
                        H[k + 2, j] -= s * t3
                    end
                    _ev_right3!(H, i1, min(k + 3, i), k, v2, v3, t1, t2, t3)
                    wantz && _ev_right3!(Z, 1, n, k, v2, v3, t1, t2, t3)
                else
                    for j in k:i2
                        s = H[k, j] + v2 * H[k + 1, j]
                        H[k, j] -= s * t1
                        H[k + 1, j] -= s * t2
                    end
                    _ev_right2!(H, i1, i, k, v2, t1, t2)
                    wantz && _ev_right2!(Z, 1, n, k, v2, t1, t2)
                end
            end
        end
        if l == i
            wr[i], wi[i] = H[i, i], zero(R)
        else
            a, b, c, d, im1, cs, sn = _ev_lanv2(H[i - 1, i - 1], H[i - 1, i], H[i, i - 1], H[i, i])
            H[i - 1, i - 1], H[i - 1, i], H[i, i - 1], H[i, i] = a, b, c, d
            wr[i - 1], wi[i - 1], wr[i], wi[i] = a, im1, d, -im1
            if wantt
                _ev_rotrows!(H, i + 1, n, i - 1, i, cs, sn)
                _ev_rotcols!(H, 1, i - 2, i - 1, i, cs, sn)
            end
            wantz && _ev_rotcols!(Z, 1, n, i - 1, i, cs, sn)
        end
        i = l - 1
    end
    return 0
end

function _ev_right3!(H::AbstractMatrix{R}, r1::Int, r2::Int, k::Int, v2::R, v3::R, t1::R, t2::R, t3::R) where {R<:_EvReal}
    @inbounds for j in r1:r2
        s = H[j, k] + v2 * H[j, k + 1] + v3 * H[j, k + 2]
        H[j, k] -= s * t1
        H[j, k + 1] -= s * t2
        H[j, k + 2] -= s * t3
    end
    nothing
end

function _ev_right2!(H::AbstractMatrix{R}, r1::Int, r2::Int, k::Int, v2::R, t1::R, t2::R) where {R<:_EvReal}
    @inbounds for j in r1:r2
        s = H[j, k] + v2 * H[j, k + 1]
        H[j, k] -= s * t1
        H[j, k + 1] -= s * t2
    end
    nothing
end

# zlahqr; the second vector of eigenvalues is there for the real method's sake and is not used
function _ev_lahqr!(wantt::Bool, wantz::Bool, H::AbstractMatrix{T}, ilo::Int, ihi::Int, w::AbstractVector{T}, ::AbstractVector{T}, Z::AbstractMatrix{T}) where {T<:_EvComplex}
    R = real(T)
    n = size(H, 1)
    @inbounds for i in 1:n
        w[i] = H[i, i]
    end
    @inbounds for j in ilo:(ihi - 2), i in (j + 2):min(j + 3, ihi)
        H[i, j] = zero(T)
    end
    i1, i2 = wantt ? (1, n) : (ilo, ihi)
    @inbounds for i in (ilo + 1):ihi                # make the subdiagonal real
        h = H[i, i - 1]
        iszero(imag(h)) && continue
        sc = h / _ev_abs1(h)
        sc = conj(sc) / abs(sc)
        H[i, i - 1] = abs(h)
        _ev_scalerow!(H, i, i2, i, sc)
        _ev_scalecol!(H, i1, min(i2, i + 1), i, conj(sc))
        wantz && _ev_scalecol!(Z, 1, n, i, conj(sc))
    end
    small = floatmin(R) * ((ihi - ilo + 1) / eps(R))
    limit = 30 * max(10, ihi - ilo + 1)
    i = ihi
    @inbounds while i >= ilo
        l = ilo
        its = 0
        while true
            l = _ev_split(H, l, i, ilo, ihi, small)
            l > ilo && (H[l, l - 1] = zero(T))
            l >= i && break
            its += 1
            its > limit && return i
            wantt || ((i1, i2) = (l, i))
            if its % 20 == 0                        # exceptional shifts
                t = R(0.75) * abs(real(H[i, i - 1])) + H[i, i]
            elseif its % 10 == 0
                t = R(0.75) * abs(real(H[l + 1, l])) + H[l, l]
            else                                    # Wilkinson's shift
                t = H[i, i]
                u = sqrt(H[i - 1, i]) * sqrt(H[i, i - 1])
                s = _ev_abs1(u)
                if !iszero(s)
                    x = R(0.5) * (H[i - 1, i - 1] - t)
                    sx = _ev_abs1(x)
                    s = max(s, sx)
                    y = s * sqrt((x / s)^2 + (u / s)^2)
                    if sx > 0
                        q = x / sx
                        real(q) * real(y) + imag(q) * imag(y) < 0 && (y = -y)
                    end
                    t -= u * (u / (x + y))
                end
            end
            m = i - 1
            v1 = v2 = zero(T)
            while true
                h11, h22 = H[m, m], H[m + 1, m + 1]
                h21 = real(H[m + 1, m])
                v1 = h11 - t
                s = _ev_abs1(v1) + abs(h21)
                v1 /= s
                h21 /= s
                v2 = T(h21)
                m <= l && break
                abs(real(H[m, m - 1])) * abs(h21) <= eps(R) * (_ev_abs1(v1) * (_ev_abs1(h11) + _ev_abs1(h22))) && break
                m -= 1
            end
            for k in m:(i - 1)                      # the single-shift step
                if k > m
                    v1, v2 = H[k, k - 1], H[k + 1, k - 1]
                end
                beta, v2, _, t1 = _ev_larfg3(v1, v2, zero(T))
                if k > m
                    H[k, k - 1] = beta
                    H[k + 1, k - 1] = zero(T)
                end
                t2 = real(t1 * v2)
                for j in k:i2
                    s1 = conj(t1) * H[k, j] + t2 * H[k + 1, j]
                    H[k, j] -= s1
                    H[k + 1, j] -= s1 * v2
                end
                _ev_right2!(H, i1, min(k + 2, i), k, v2, t1, t2)
                wantz && _ev_right2!(Z, 1, n, k, v2, t1, t2)
                if k == m && m > l                  # keep H[m, m-1] real
                    p = one(T) - t1
                    p /= abs(p)
                    H[m + 1, m] *= conj(p)
                    m + 2 <= i && (H[m + 2, m + 1] *= p)
                    for j in m:i
                        j == m + 1 && continue
                        _ev_scalerow!(H, j + 1, i2, j, p)
                        _ev_scalecol!(H, i1, j - 1, j, conj(p))
                        wantz && _ev_scalecol!(Z, 1, n, j, conj(p))
                    end
                end
            end
            h = H[i, i - 1]                         # and H[i, i-1]
            if !iszero(imag(h))
                r = abs(h)
                H[i, i - 1] = r
                p = h / r
                _ev_scalerow!(H, i + 1, i2, i, conj(p))
                _ev_scalecol!(H, i1, i - 1, i, p)
                wantz && _ev_scalecol!(Z, 1, n, i, p)
            end
        end
        w[i] = H[i, i]
        i = l - 1
    end
    return 0
end

function _ev_right2!(H::AbstractMatrix{T}, r1::Int, r2::Int, k::Int, v2::T, t1::T, t2::R) where {R<:_EvReal, T<:Complex{R}}
    @inbounds for j in r1:r2
        s = t1 * H[j, k] + t2 * H[j, k + 1]
        H[j, k] -= s
        H[j, k + 1] -= s * conj(v2)
    end
    nothing
end

# dhseqr: job S when wantt is true; Z is multiplied from the right when wantz is true
function _ev_hseqr!(wantt::Bool, wantz::Bool, H::AbstractMatrix{T}, ilo::Int, ihi::Int, wr::AbstractVector{T}, wi::AbstractVector{T}, Z::AbstractMatrix{T}) where {T<:_EvFloat}
    info = _ev_lahqr!(wantt, wantz, H, ilo, ihi, wr, wi, Z)
    LinearAlgebra.LAPACK.chklapackerror(info)
    n = size(H, 1)
    if wantt
        @inbounds for j in 1:(n - 2), i in (j + 2):n
            H[i, j] = zero(T)
        end
    end
    nothing
end

function _ev_identity!(Z::AbstractMatrix{T}) where {T}
    fill!(Z, zero(T))
    @inbounds for i in 1:size(Z, 1)
        Z[i, i] = one(T)
    end
    return Z
end

# ---- eigenvectors of a triangular matrix -----------------------------------------------------------

# dlaln2 for one unknown: (x, scale) with d*x = scale*b, d no smaller than smin
@inline function _ev_solve1(d::S, b::S, smin::R, big::R) where {R<:_EvReal, S<:Union{R, Complex{R}}}
    dn = _ev_abs1(d)
    if dn < smin
        d, dn = S(smin), smin
    end
    bn = _ev_abs1(b)
    scale = dn < 1 && bn > 1 && bn > big * dn ? inv(bn) : one(R)
    return (b * scale) / d, scale
end

# dlaln2 for two unknowns, by elimination with complete pivoting: (x1, x2, scale) with [c11 c12; c21 c22]*x = scale*b
function _ev_solve2(c11::S, c12::S, c21::S, c22::S, b1::S, b2::S, smin::R, big::R) where {R<:_EvReal, S<:Union{R, Complex{R}}}
    scale = one(R)
    n11, n12, n21, n22 = _ev_abs1(c11), _ev_abs1(c12), _ev_abs1(c21), _ev_abs1(c22)
    cmax = max(n11, n12, n21, n22)
    if cmax < smin
        bn = max(_ev_abs1(b1), _ev_abs1(b2))
        smin < 1 && bn > 1 && bn > big * smin && (scale = inv(bn))
        t = scale / smin
        return t * b1, t * b2, scale
    end
    swapped = max(n12, n22) > max(n11, n21)         # columns
    if swapped
        c11, c12, c21, c22 = c12, c11, c22, c21
    end
    if _ev_abs1(c21) > _ev_abs1(c11)                # rows
        c11, c12, c21, c22, b1, b2 = c21, c22, c11, c12, b2, b1
    end
    p = inv(c11)
    f = p * c21
    u = c22 - c12 * f
    _ev_abs1(u) < smin && (u = S(smin))
    un = _ev_abs1(u)
    b2 -= f * b1
    bn = max(_ev_abs1(b1) * (un * _ev_abs1(p)), _ev_abs1(b2))
    bn > 1 && un < 1 && bn >= big * un && (scale = inv(bn))
    x2 = (b2 * scale) / u
    x1 = (scale * b1) * p - x2 * (p * c12)
    xn = max(_ev_abs1(x1), _ev_abs1(x2))
    if xn > 1 && cmax > 1 && xn > big / cmax
        t = cmax / big
        x1 *= t; x2 *= t; scale *= t
    end
    return swapped ? (x2, x1, scale) : (x1, x2, scale)
end

@inline function _ev_scale!(x::Vector{S}, lo::Int, hi::Int, s::R) where {R<:_EvReal, S<:Union{R, Complex{R}}}
    isone(s) && return nothing
    @inbounds for i in lo:hi
        x[i] *= s
    end
    nothing
end

# is there a 2 by 2 block of a real Schur form at rows k and k+1
@inline _ev_block(T::AbstractMatrix{<:_EvReal}, k::Int) = 1 <= k < size(T, 1) && !iszero(@inbounds T[k + 1, k])
@inline _ev_block(T::AbstractMatrix{<:_EvComplex}, k::Int) = false

# the solve of dtrevc for right vectors: (T[1:k,1:k] - w*I)*x = s*x; x[1:top] is scaled along with it
function _ev_backsolve!(T::AbstractMatrix{E}, x::Vector{S}, k::Int, top::Int, w::S, smin::R, big::R, cnorm::Vector{R}) where {R<:_EvReal, E<:Union{R, Complex{R}}, S<:Union{R, Complex{R}}}
    j = k
    @inbounds while j >= 1
        if _ev_block(T, j - 1)
            x1, x2, s = _ev_solve2(T[j - 1, j - 1] - w, S(T[j - 1, j]), S(T[j, j - 1]), T[j, j] - w, x[j - 1], x[j], smin, big)
            xn = max(_ev_abs1(x1), _ev_abs1(x2))
            if xn > 1 && max(cnorm[j - 1], cnorm[j]) > big / xn
                x1 /= xn; x2 /= xn; s /= xn
            end
            _ev_scale!(x, 1, top, s)
            x[j - 1], x[j] = x1, x2
            for i in 1:(j - 2)
                x[i] -= T[i, j - 1] * x1 + T[i, j] * x2
            end
            j -= 2
        else
            x1, s = _ev_solve1(T[j, j] - w, x[j], smin, big)
            xn = _ev_abs1(x1)
            if xn > 1 && cnorm[j] > big / xn
                x1 /= xn; s /= xn
            end
            _ev_scale!(x, 1, top, s)
            x[j] = x1
            for i in 1:(j - 1)
                x[i] -= T[i, j] * x1
            end
            j -= 1
        end
    end
    nothing
end

# the solve of dtrevc for left vectors: (T[k:n,k:n] - w*I)'*x = s*x; x[top:n] is scaled along with it
function _ev_forwardsolve!(T::AbstractMatrix{E}, x::Vector{S}, k::Int, top::Int, w::S, smin::R, big::R, cnorm::Vector{R}) where {R<:_EvReal, E<:Union{R, Complex{R}}, S<:Union{R, Complex{R}}}
    n = size(T, 1)
    vmax, vcrit = one(R), big
    j = k
    @inbounds while j <= n
        two = _ev_block(T, j)
        if (two ? max(cnorm[j], cnorm[j + 1]) : cnorm[j]) > vcrit
            _ev_scale!(x, top, n, inv(vmax))
            vmax, vcrit = one(R), big
        end
        d1 = zero(S)
        for i in k:(j - 1)
            d1 += conj(T[i, j]) * x[i]
        end
        if two
            d2 = zero(S)
            for i in k:(j - 1)
                d2 += conj(T[i, j + 1]) * x[i]
            end
            cw = conj(w)
            x1, x2, s = _ev_solve2(T[j, j] - cw, S(T[j + 1, j]), S(T[j, j + 1]), T[j + 1, j + 1] - cw, x[j] - d1, x[j + 1] - d2, smin, big)
            _ev_scale!(x, top, n, s)
            x[j], x[j + 1] = x1, x2
            vmax = max(_ev_abs1(x1), _ev_abs1(x2), vmax)
            j += 2
        else
            x1, s = _ev_solve1(conj(T[j, j] - w), x[j] - d1, smin, big)
            _ev_scale!(x, top, n, s)
            x[j] = x1
            vmax = max(_ev_abs1(x1), vmax)
            j += 1
        end
        vcrit = big / vmax
    end
    nothing
end

# put x[lo:hi], or V[:,lo:hi]*x[lo:hi] when back is true, in column c of V, or in c and c+1 as real and imaginary parts;
# the largest element gets |re| + |im| = 1
function _ev_store!(V::AbstractMatrix{E}, c::Int, x::Vector{S}, y::Vector{S}, lo::Int, hi::Int, back::Bool) where {E<:_EvFloat, S<:_EvFloat}
    n = size(V, 1)
    fill!(y, zero(S))
    if back
        @inbounds for k in lo:hi
            xk = x[k]
            iszero(xk) && continue
            for i in 1:n
                y[i] += V[i, k] * xk
            end
        end
    else
        copyto!(y, lo, x, lo, hi - lo + 1)
    end
    m = zero(real(E))
    @inbounds for i in 1:n
        m = max(m, _ev_abs1(y[i]))
    end
    s = inv(m)
    @inbounds for i in 1:n
        if E === S
            V[i, c] = y[i] * s
        else
            V[i, c] = real(y[i]) * s
            V[i, c + 1] = imag(y[i]) * s
        end
    end
    nothing
end

# dtrevc, ztrevc: all right (or left) eigenvectors of T in V, times what V holds when back is true
function _ev_trevc!(right::Bool, back::Bool, T::AbstractMatrix{E}, V::AbstractMatrix{E}) where {E<:_EvFloat}
    R = real(E)
    n = size(T, 1)
    small = floatmin(R) * (n / eps(R))
    big = (one(R) - eps(R)) / small
    cnorm = zeros(R, n)
    @inbounds for j in 1:n, i in 1:(j - 1)
        cnorm[j] += _ev_abs1(T[i, j])
    end
    x, y = Vector{E}(undef, n), Vector{E}(undef, n)
    pairs = false
    for k in 1:(n - 1)
        pairs |= _ev_block(T, k)
    end
    nc = pairs ? n : 0
    zx, zy = Vector{Complex{R}}(undef, nc), Vector{Complex{R}}(undef, nc)
    k = right ? n : 1
    @inbounds while 1 <= k <= n
        if _ev_block(T, right ? k - 1 : k)          # a complex pair at p and p+1
            p = right ? k - 1 : k
            _ev_trevc_pair!(right, back, T, V, p, small, big, cnorm, zx, zy)
            k += right ? -2 : 2
            continue
        end
        w = T[k, k]
        smin = max(eps(R) * _ev_abs1(w), small)
        x[k] = one(E)
        if right
            for i in 1:(k - 1)
                x[i] = -T[i, k]
            end
            _ev_backsolve!(T, x, k - 1, k, w, smin, big, cnorm)
            _ev_store!(V, k, x, y, 1, k, back)
            k -= 1
        else
            for i in (k + 1):n
                x[i] = -conj(T[k, i])
            end
            _ev_forwardsolve!(T, x, k + 1, k, w, smin, big, cnorm)
            _ev_store!(V, k, x, y, k, n, back)
            k += 1
        end
    end
    return V
end

function _ev_trevc_pair!(right::Bool, back::Bool, T::AbstractMatrix{R}, V::AbstractMatrix{R}, p::Int, small::R, big::R, cnorm::Vector{R}, x::Vector{Complex{R}}, y::Vector{Complex{R}}) where {R<:_EvReal}
    n = size(T, 1)
    @inbounds begin
        up, low = T[p, p + 1], T[p + 1, p]
        wi = sqrt(abs(up)) * sqrt(abs(low))
        w = Complex{R}(T[p, p], wi)
        smin = max(eps(R) * _ev_abs1(w), small)
        if right
            a, b = abs(up) >= abs(low) ? (one(R), wi / up) : (-wi / low, one(R))
        else
            a, b = abs(up) >= abs(low) ? (wi / up, one(R)) : (one(R), -wi / low)
        end
        x[p], x[p + 1] = Complex{R}(a, zero(R)), Complex{R}(zero(R), b)
        if right
            for i in 1:(p - 1)
                x[i] = Complex{R}(-a * T[i, p], -b * T[i, p + 1])
            end
            _ev_backsolve!(T, x, p - 1, p + 1, w, smin, big, cnorm)
            _ev_store!(V, p, x, y, 1, p + 1, back)
        else
            for i in (p + 2):n
                x[i] = Complex{R}(-a * T[p, i], -b * T[p + 1, i])
            end
            _ev_forwardsolve!(T, x, p + 2, p, w, smin, big, cnorm)
            _ev_store!(V, p, x, y, p, n, back)
        end
    end
    nothing
end
_ev_trevc_pair!(::Bool, ::Bool, ::AbstractMatrix{T}, ::AbstractMatrix{T}, ::Int, ::R, ::R, ::Vector{R}, ::Vector{T}, ::Vector{T}) where {R<:_EvReal, T<:Complex{R}} = nothing

# ---- the drivers -----------------------------------------------------------------------------------

# the scaling at the start of dgeev and dgees: the factor that undoes it, one for a matrix of ordinary size
function _ev_prescale!(A::AbstractMatrix{T}) where {T<:_EvFloat}
    R = real(T)
    top = zero(R)
    for a in A
        top = max(top, abs(a))
    end
    small = sqrt(floatmin(R)) / eps(R)
    (iszero(top) || small <= top <= inv(small) || !isfinite(top)) && return one(R)
    goal = top < small ? small : inv(small)
    f = goal / top
    for j in axes(A, 2)
        _ev_scalecol!(A, 1, size(A, 1), j, f)
    end
    return top / goal
end

# the end of dgeev: columns of Euclidean norm 1, the largest component of a complex one real
function _ev_normalize!(V::AbstractMatrix{R}, wi::AbstractVector{R}) where {R<:_EvReal}
    n = size(V, 1)
    j = 1
    @inbounds while j <= n
        if iszero(wi[j])
            _ev_scalecol!(V, 1, n, j, inv(_ev_nrm2(V, 1, n, j)))
            j += 1
        else
            s = inv(hypot(_ev_nrm2(V, 1, n, j), _ev_nrm2(V, 1, n, j + 1)))
            _ev_scalecol!(V, 1, n, j, s)
            _ev_scalecol!(V, 1, n, j + 1, s)
            k, top = 1, R(-1)
            for i in 1:n
                q = abs2(V[i, j]) + abs2(V[i, j + 1])
                q > top && ((k, top) = (i, q))
            end
            c, sn, _ = LinearAlgebra.givensAlgorithm(V[k, j], V[k, j + 1])
            _ev_rotcols!(V, 1, n, j, j + 1, c, sn)
            V[k, j + 1] = zero(R)
            j += 2
        end
    end
    return V
end
function _ev_normalize!(V::AbstractMatrix{T}, ::AbstractVector{T}) where {T<:_EvComplex}
    n = size(V, 1)
    @inbounds for j in 1:n
        _ev_scalecol!(V, 1, n, j, inv(_ev_nrm2(V, 1, n, j)))
        k, top = 1, real(T)(-1)
        for i in 1:n
            q = abs2(V[i, j])
            q > top && ((k, top) = (i, q))
        end
        _ev_scalecol!(V, 1, n, j, conj(V[k, j]) / sqrt(top))
        V[k, j] = real(V[k, j])
    end
    return V
end

# dgeevx without condition numbers; VL and VR are filled when they have rows
function _ev_geevx!(permute::Bool, scaling::Bool, A::AbstractMatrix{T}, wr::AbstractVector{T}, wi::AbstractVector{T}, VL::AbstractMatrix{T}, VR::AbstractMatrix{T}, scale::AbstractVector{R}) where {R<:_EvReal, T<:Union{R, Complex{R}}}
    n = size(A, 1)
    n == 0 && return 1, 0, zero(R)
    undo = _ev_prescale!(A)
    ilo, ihi = _ev_gebal!(permute, scaling, A, scale)
    abnrm = zero(R)
    @inbounds for j in 1:n
        s = zero(R)
        for i in 1:n
            s += abs(A[i, j])
        end
        abnrm = max(abnrm, s)
    end
    tau = Vector{T}(undef, n - 1)
    _ev_gehrd!(A, ilo, ihi, tau)
    left, right = size(VL, 1) > 0, size(VR, 1) > 0
    if left || right
        Z = left ? VL : VR
        copyto!(Z, A)
        _ev_orghr!(Z, ilo, ihi, tau)
        _ev_hseqr!(true, true, A, ilo, ihi, wr, wi, Z)
        left && right && copyto!(VR, VL)
        for (V, isright) in ((VL, false), (VR, true))
            size(V, 1) > 0 || continue
            _ev_trevc!(isright, true, A, V)
            _ev_gebak!(permute, scaling, isright, ilo, ihi, scale, V)
            _ev_normalize!(V, wi)
        end
    else
        _ev_hseqr!(false, false, A, ilo, ihi, wr, wi, A)
    end
    if !isone(undo)
        wr .*= undo
        wi .*= undo
        abnrm *= undo
    end
    return ilo, ihi, abnrm
end

# dgees without sorting; VS is filled when wantz is true
function _ev_gees!(wantz::Bool, A::AbstractMatrix{T}, wr::AbstractVector{T}, wi::AbstractVector{T}, VS::AbstractMatrix{T}) where {T<:_EvFloat}
    n = size(A, 1)
    n == 0 && return nothing
    R = real(T)
    undo = _ev_prescale!(A)
    scale = Vector{R}(undef, n)
    ilo, ihi = _ev_gebal!(true, false, A, scale)
    tau = Vector{T}(undef, n - 1)
    _ev_gehrd!(A, ilo, ihi, tau)
    if wantz
        copyto!(VS, A)
        _ev_orghr!(VS, ilo, ihi, tau)
    end
    _ev_hseqr!(true, wantz, A, ilo, ihi, wr, wi, wantz ? VS : A)
    wantz && _ev_gebak!(true, false, true, ilo, ihi, scale, VS)
    isone(undo) && return nothing
    for j in 1:n
        _ev_scalecol!(A, 1, min(j + 1, n), j, undo)
    end
    wi .*= undo
    @inbounds for k in 1:(n - 1)                    # a 2 by 2 block may have lost an element to underflow
        (T <: Real && !iszero(wi[k]) && wi[k] > 0) || continue
        if iszero(A[k + 1, k])
            wi[k] = wi[k + 1] = zero(T)
        elseif iszero(A[k, k + 1])
            wi[k] = wi[k + 1] = zero(T)
            _ev_swapcols!(A, 1, k - 1, k, k + 1)
            _ev_swaprows!(A, k + 2, n, k, k + 1)
            wantz && _ev_swapcols!(VS, 1, n, k, k + 1)
            A[k, k + 1], A[k + 1, k] = A[k + 1, k], zero(T)
        end
    end
    @inbounds for i in 1:n
        wr[i] = A[i, i]
    end
    nothing
end

# ---- Sylvester equations ---------------------------------------------------------------------------

# dlasy2: solve op(A1)*X + isgn*X*op(B1) = s*X0 for blocks A1 at k (n1 by n1) and B1 at l (n2 by n2), by elimination with
# complete pivoting on the system for vec(X), which b holds on the way in and out; (s, was a pivot replaced by smin)
function _ev_lasy2!(M::Matrix{T}, b::Vector{T}, perm::Vector{Int}, A::AbstractMatrix{T}, k::Int, n1::Int, nota::Bool, B::AbstractMatrix{T}, l::Int, n2::Int, notb::Bool, isgn::Int, smin::R) where {R<:_EvReal, T<:Union{R, Complex{R}}}
    n = n1 * n2
    replaced = false
    @inbounds begin
        fill!(M, zero(T))
        for j in 1:n2, i in 1:n1
            r = i + (j - 1) * n1
            for p in 1:n1
                M[r, p + (j - 1) * n1] += nota ? A[k + i - 1, k + p - 1] : conj(A[k + p - 1, k + i - 1])
            end
            for p in 1:n2
                M[r, i + (p - 1) * n1] += isgn * (notb ? B[l + p - 1, l + j - 1] : conj(B[l + j - 1, l + p - 1]))
            end
        end
        for c in 1:n
            pr, pc, top = c, c, R(-1)
            for j in c:n, i in c:n
                q = _ev_abs1(M[i, j])
                q > top && ((pr, pc, top) = (i, j, q))
            end
            perm[c] = pc
            if pr != c
                _ev_swaprows!(M, 1, n, c, pr)
                b[c], b[pr] = b[pr], b[c]
            end
            pc == c || _ev_swapcols!(M, 1, n, c, pc)
            if !(top >= smin)
                replaced = true
                M[c, c] = smin
            end
            for i in (c + 1):n
                f = M[i, c] / M[c, c]
                iszero(f) && continue
                b[i] -= f * b[c]
                for j in (c + 1):n
                    M[i, j] -= f * M[c, j]
                end
            end
        end
        s = one(R)
        small = 8 * (floatmin(R) / eps(R))
        top = zero(R)
        tight = false
        for i in 1:n
            top = max(top, _ev_abs1(b[i]))
            tight |= small * _ev_abs1(b[i]) > _ev_abs1(M[i, i])
        end
        if tight
            s = R(0.125) / top
            _ev_scale!(b, 1, n, s)
        end
        for i in n:-1:1
            for j in (i + 1):n
                b[i] -= M[i, j] * b[j]
            end
            b[i] /= M[i, i]
        end
        for c in n:-1:1
            p = perm[c]
            b[c], b[p] = b[p], b[c]
        end
    end
    return s, replaced
end

# dtrsyl, ztrsyl: op(A)*X + isgn*X*op(B) = scale*C, X in place of C; (scale, was a pivot replaced)
function _ev_trsyl!(nota::Bool, notb::Bool, A::AbstractMatrix{T}, B::AbstractMatrix{T}, C::AbstractMatrix{T}, isgn::Int) where {T<:_EvFloat}
    R = real(T)
    m, n = size(C)
    scale = one(R)
    replaced = false
    (m == 0 || n == 0) && return scale, replaced
    small = floatmin(R) * (m * n) / eps(R)
    big = inv(small)
    top = zero(R)
    for a in A
        top = max(top, abs(a))
    end
    for a in B
        top = max(top, abs(a))
    end
    smin = max(small, eps(R) * top)
    M, b, perm = Matrix{T}(undef, 4, 4), Vector{T}(undef, 4), Vector{Int}(undef, 4)
    l = notb ? 1 : n
    @inbounds while 1 <= l <= n
        l1, l2 = notb ? (l, l + _ev_block(B, l)) : (l - _ev_block(B, l - 1), l)
        k = nota ? m : 1
        while 1 <= k <= m
            k1, k2 = nota ? (k - _ev_block(A, k - 1), k) : (k, k + _ev_block(A, k))
            n1, n2 = k2 - k1 + 1, l2 - l1 + 1
            for j in l1:l2, i in k1:k2
                s = zero(T)
                if nota
                    for p in (k2 + 1):m
                        s += A[i, p] * C[p, j]
                    end
                else
                    for p in 1:(k1 - 1)
                        s += conj(A[p, i]) * C[p, j]
                    end
                end
                q = zero(T)
                if notb
                    for p in 1:(l1 - 1)
                        q += C[i, p] * B[p, j]
                    end
                else
                    for p in (l2 + 1):n
                        q += C[i, p] * conj(B[j, p])
                    end
                end
                b[i - k1 + 1 + (j - l1) * n1] = C[i, j] - (s + isgn * q)
            end
            if n1 == n2 == 1
                d = (nota ? A[k1, k1] : conj(A[k1, k1])) + isgn * (notb ? B[l1, l1] : conj(B[l1, l1]))
                replaced |= _ev_abs1(d) < smin
                b[1], f = _ev_solve1(d, b[1], smin, big)
            else
                f, bad = _ev_lasy2!(M, b, perm, A, k1, n1, nota, B, l1, n2, notb, isgn, smin)
                replaced |= bad
            end
            if !isone(f)
                for j in 1:n
                    _ev_scalecol!(C, 1, m, j, f)
                end
                scale *= f
            end
            for j in l1:l2, i in k1:k2
                C[i, j] = b[i - k1 + 1 + (j - l1) * n1]
            end
            k = nota ? k1 - 1 : k2 + 1
        end
        l = notb ? l2 + 1 : l1 - 1
    end
    return scale, replaced
end

# ---- reordering a Schur form -----------------------------------------------------------------------

# dlaexc and ztrexc for two 1 by 1 blocks at j and j+1
function _ev_swap1!(T::AbstractMatrix{E}, Q::AbstractMatrix{E}, wantq::Bool, j::Int) where {E<:_EvFloat}
    n = size(T, 1)
    t11, t22 = T[j, j], T[j + 1, j + 1]
    c, s, _ = LinearAlgebra.givensAlgorithm(T[j, j + 1], t22 - t11)
    _ev_rotrows!(T, j + 2, n, j, j + 1, c, s)
    _ev_rotcols!(T, 1, j - 1, j, j + 1, c, conj(s))
    T[j, j], T[j + 1, j + 1] = t22, t11
    wantq && _ev_rotcols!(Q, 1, n, j, j + 1, c, conj(s))
    nothing
end

# dlaexc: swap the blocks of n1 and n2 rows that start at j; false, and nothing changed, when they are too close to swap.
# The reflectors come from the QR form of [-X; s*I], where T11*X - X*T22 = s*T12 (Bai and Demmel)
function _ev_swap!(T::AbstractMatrix{R}, Q::AbstractMatrix{R}, wantq::Bool, j::Int, n1::Int, n2::Int) where {R<:_EvReal}
    if n1 == n2 == 1
        _ev_swap1!(T, Q, wantq, j)
        return true
    end
    n, nd = size(T, 1), n1 + n2
    last = j + nd - 1
    D = T[j:last, j:last]
    dnorm = zero(R)
    for d in D
        dnorm = max(dnorm, abs(d))
    end
    small = floatmin(R) / eps(R)
    b = Vector{R}(undef, 4)
    for q in 1:n2, p in 1:n1
        b[p + (q - 1) * n1] = D[p, n1 + q]
    end
    s, _ = _ev_lasy2!(Matrix{R}(undef, 4, 4), b, Vector{Int}(undef, 4), D, 1, n1, true, D, n1 + 1, n2, true, -1, max(eps(R) * dnorm, small))
    V = zeros(R, nd, n2)
    for q in 1:n2
        for p in 1:n1
            V[p, q] = -b[p + (q - 1) * n1]
        end
        V[n1 + q, q] = s
    end
    t = zeros(R, 2)
    w = Vector{R}(undef, n)
    for q in 1:n2
        t[q] = _ev_larfg!(V, q, q, q + 1, nd)
        _ev_left!(V, q, nd, q + 1, n2, V, q, 0, t[q])
    end
    for q in 1:n2
        _ev_left!(D, q, nd, 1, nd, V, q, 0, t[q])
        _ev_right!(D, 1, nd, q, nd, V, q, 0, t[q], w)
    end
    off = zero(R)
    for c in 1:n2, r in (n2 + 1):nd
        off = max(off, abs(D[r, c]))
    end
    off <= max(10 * eps(R) * dnorm, small) || return false
    for q in 1:n2
        _ev_left!(T, j + q - 1, last, j, n, V, q, j - 1, t[q])
        _ev_right!(T, 1, last, j + q - 1, last, V, q, j - 1, t[q], w)
        wantq && _ev_right!(Q, 1, n, j + q - 1, last, V, q, j - 1, t[q], w)
    end
    for c in j:(j + n2 - 1), r in (j + n2):last
        T[r, c] = zero(R)
    end
    n2 == 2 && _ev_standard!(T, Q, wantq, j)
    n1 == 2 && _ev_standard!(T, Q, wantq, j + n2)
    return true
end

# bring the 2 by 2 block at j to the standard form of dlanv2
function _ev_standard!(T::AbstractMatrix{R}, Q::AbstractMatrix{R}, wantq::Bool, j::Int) where {R<:_EvReal}
    n = size(T, 1)
    a, b, c, d, _, cs, sn = _ev_lanv2(T[j, j], T[j, j + 1], T[j + 1, j], T[j + 1, j + 1])
    T[j, j], T[j, j + 1], T[j + 1, j], T[j + 1, j + 1] = a, b, c, d
    _ev_rotrows!(T, j + 2, n, j, j + 1, cs, sn)
    _ev_rotcols!(T, 1, j - 1, j, j + 1, cs, sn)
    wantq && _ev_rotcols!(Q, 1, n, j, j + 1, cs, sn)
    nothing
end

# dtrexc: move the block at row from to row to; false when two blocks are too close to swap
function _ev_trexc!(wantq::Bool, from::Int, to::Int, T::AbstractMatrix{R}, Q::AbstractMatrix{R}) where {R<:_EvReal}
    _ev_block(T, from - 1) && (from -= 1)
    _ev_block(T, to - 1) && (to -= 1)
    from == to && return true
    nbf, nbl = 1 + _ev_block(T, from), 1 + _ev_block(T, to)
    here = from
    if from < to
        to += nbl - nbf
        while here < to
            if nbf < 3
                nb = 1 + _ev_block(T, here + nbf)
                _ev_swap!(T, Q, wantq, here, nbf, nb) || return false
                here += nb
                nbf == 2 && !_ev_block(T, here) && (nbf = 3)
            else                                    # the block has split in two, which move one by one
                nb = 1 + _ev_block(T, here + 2)
                _ev_swap!(T, Q, wantq, here + 1, 1, nb) || return false
                if nb == 2 && !_ev_block(T, here + 1)
                    _ev_swap1!(T, Q, wantq, here)
                    _ev_swap1!(T, Q, wantq, here + 1)
                else
                    _ev_swap!(T, Q, wantq, here, 1, nb) || return false
                end
                here += nb
            end
        end
    else
        while here > to
            nb = 1 + _ev_block(T, here - 2)
            if nbf < 3
                _ev_swap!(T, Q, wantq, here - nb, nb, nbf) || return false
                here -= nb
                nbf == 2 && !_ev_block(T, here) && (nbf = 3)
            else
                _ev_swap!(T, Q, wantq, here - nb, nb, 1) || return false
                if nb == 2 && !_ev_block(T, here - 1)
                    _ev_swap1!(T, Q, wantq, here)
                    _ev_swap1!(T, Q, wantq, here - 1)
                else
                    _ev_swap!(T, Q, wantq, here - nb + 1, nb, 1) || return false
                end
                here -= nb
            end
        end
    end
    return true
end

# ztrexc
function _ev_trexc!(wantq::Bool, from::Int, to::Int, T::AbstractMatrix{E}, Q::AbstractMatrix{E}) where {E<:_EvComplex}
    for k in (from < to ? (from:1:(to - 1)) : ((from - 1):-1:to))
        _ev_swap1!(T, Q, wantq, k)
    end
    return true
end

# dtrsen without condition numbers; false when two blocks are too close to swap
function _ev_trsen!(wantq::Bool, select::AbstractVector{<:Integer}, T::AbstractMatrix{E}, Q::AbstractMatrix{E}) where {E<:_EvFloat}
    n = size(T, 1)
    done = 0
    k = 1
    while k <= n
        nb = 1 + _ev_block(T, k)
        if !iszero(select[k]) || (nb == 2 && !iszero(select[k + 1]))
            k == done + 1 || _ev_trexc!(wantq, k, done + 1, T, Q) || return false
            done += nb
        end
        k += nb
    end
    return true
end

# ---- pivoted QR ------------------------------------------------------------------------------------

# dgeqp3 with dlaqp2: columns with jpvt[j] != 0 go first, the others by largest remaining norm, which is updated
# at each step and computed afresh when the update has lost too many digits
function _ev_geqp3!(A::AbstractMatrix{T}, jpvt::AbstractVector{Int}, tau::AbstractVector{T}) where {T<:_EvFloat}
    R = real(T)
    m, n = size(A)
    fixed = 0
    @inbounds for j in 1:n
        if iszero(jpvt[j])
            jpvt[j] = j
        else
            fixed += 1
            if j != fixed
                _ev_swapcols!(A, 1, m, j, fixed)
                jpvt[j] = jpvt[fixed]
            end
            jpvt[fixed] = j
        end
    end
    now, ref = zeros(R, n), zeros(R, n)
    @inbounds for i in 1:min(m, n)
        if i == fixed + 1
            for j in i:n
                now[j] = ref[j] = _ev_nrm2(A, i, m, j)
            end
        end
        if i > fixed
            p = i
            for j in (i + 1):n
                now[j] > now[p] && (p = j)
            end
            if p != i
                _ev_swapcols!(A, 1, m, i, p)
                jpvt[i], jpvt[p] = jpvt[p], jpvt[i]
                now[p], ref[p] = now[i], ref[i]
            end
        end
        t = _ev_larfg!(A, i, i, i + 1, m)
        tau[i] = t
        _ev_left!(A, i, m, i + 1, n, A, i, 0, conj(t))
        i > fixed || continue
        for j in (i + 1):n
            iszero(now[j]) && continue
            f = max(one(R) - (abs(A[i, j]) / now[j])^2, zero(R))
            if f * (now[j] / ref[j])^2 <= sqrt(eps(R) / 2)
                now[j] = ref[j] = _ev_nrm2(A, i + 1, m, j)
            else
                now[j] *= sqrt(f)
            end
        end
    end
    return A, tau, jpvt
end

# s and c divided by the norm of the two, and that norm
@inline function _ev_unit(s::T, c::T) where {T<:_EvFloat}
    r = sqrt(abs2(s) + abs2(c))
    return s / r, c / r, r
end

# dlaic1, zlaic1: from an estimate est of the largest (job 1) or smallest (job 2) singular value of a triangular matrix L,
# with vector x, that of [L 0; w' g]: (estimate, s, c), for the rank of a pivoted QR
function _ev_laic1(largest::Bool, x::AbstractVector{T}, sest::R, w::AbstractVector{T}, g::T) where {R<:_EvReal, T<:Union{R, Complex{R}}}
    ulp = eps(R) / 2
    a = zero(T)
    @inbounds for i in 1:length(x)
        a += conj(x[i]) * w[i]
    end
    na, ng, est = abs(a), abs(g), abs(sest)
    top = max(na, ng)
    if iszero(est)
        iszero(top) && return largest ? (zero(R), zero(T), one(T)) : (zero(R), one(T), zero(T))
        s, c, r = largest ? _ev_unit(T(a / top), T(g / top)) : _ev_unit(T(-conj(g) / top), T(conj(a) / top))
        return (largest ? top * r : zero(R)), s, c
    elseif ng <= ulp * est
        return largest ? (hypot(est, na), one(T), zero(T)) : (ng, zero(T), one(T))
    elseif na <= ulp * est
        return largest == (ng <= est) ? (est, one(T), zero(T)) : (ng, zero(T), one(T))
    elseif est <= ulp * top
        s, c, r = largest ? _ev_unit(T(a / top), T(g / top)) : _ev_unit(T(-conj(g) / top), T(conj(a) / top))
        return (largest ? top * r : est * ((ng / top) / r)), s, c
    end
    z1, z2 = na / est, ng / est
    a /= est
    g /= est
    if largest
        b = (one(R) - z1 * z1 - z2 * z2) / 2
        q = z1 * z1
        t = b > 0 ? q / (b + sqrt(b * b + q)) : sqrt(b * b + q) - b
        s, c, _ = _ev_unit(T(-a / t), T(-g / (one(R) + t)))
        return sqrt(t + one(R)) * est, s, c
    end
    tiny = 4 * ulp * ulp * max(one(R) + z1 * z1 + z1 * z2, z1 * z2 + z2 * z2)
    if one(R) + 2 * (z1 - z2) * (z1 + z2) >= 0      # the root is nearer to zero than to one
        b = (z1 * z1 + z2 * z2 + one(R)) / 2
        q = z2 * z2
        t = q / (b + sqrt(abs(b * b - q)))
        s, c, _ = _ev_unit(T(a / (one(R) - t)), T(-g / t))
        return sqrt(t + tiny) * est, s, c
    end
    b = (z2 * z2 + z1 * z1 - one(R)) / 2
    q = z1 * z1
    t = b >= 0 ? -q / (b + sqrt(b * b + q)) : b - sqrt(b * b + q)
    s, c, _ = _ev_unit(T(-a / t), T(-g / (one(R) + t)))
    return sqrt(one(R) + t + tiny) * est, s, c
end

# ---- in place of LAPACK's own ----------------------------------------------------------------------

for (T, R) in ((Float32, Float32), (Float64, Float64), (ComplexF32, Float32), (ComplexF64, Float64))
    @eval begin
        function LinearAlgebra.LAPACK.gebal!(job::AbstractChar, A::AbstractMatrix{$T})
            LinearAlgebra.require_one_based_indexing(A)
            LinearAlgebra.LAPACK.chkvalidparam(1, "job", job, ('N', 'P', 'S', 'B'))
            n = LinearAlgebra.checksquare(A)
            LinearAlgebra.LAPACK.chkfinite(A)
            scale = similar(A, $R, n)
            ilo, ihi = _ev_gebal!(job == 'P' || job == 'B', job == 'S' || job == 'B', A, scale)
            return ilo, ihi, scale
        end

        function LinearAlgebra.LAPACK.gebak!(job::AbstractChar, side::AbstractChar, ilo::Int, ihi::Int, scale::AbstractVector{$R}, V::AbstractMatrix{$T})
            LinearAlgebra.require_one_based_indexing(scale, V)
            LinearAlgebra.LAPACK.chkvalidparam(1, "job", job, ('N', 'P', 'S', 'B'))
            LinearAlgebra.LAPACK.chkside(side)
            LinearAlgebra.LAPACK.chkfinite(V)
            n = LinearAlgebra.checksquare(V)
            _ev_range(ilo, ihi, n)
            length(scale) >= n || throw(DimensionMismatch(lazy"scale has length $(length(scale)), but needs length $n"))
            return _ev_gebak!(job == 'P' || job == 'B', job == 'S' || job == 'B', side == 'R', ilo, ihi, scale, V)
        end

        function LinearAlgebra.LAPACK.gehrd!(ilo::Integer, ihi::Integer, A::AbstractMatrix{$T})
            LinearAlgebra.require_one_based_indexing(A)
            n = LinearAlgebra.checksquare(A)
            LinearAlgebra.LAPACK.chkfinite(A)
            _ev_range(Int(ilo), Int(ihi), n)
            tau = similar(A, $T, max(0, n - 1))
            _ev_gehrd!(A, Int(ilo), Int(ihi), tau)
            return A, tau
        end

        function LinearAlgebra.LAPACK.orghr!(ilo::Integer, ihi::Integer, A::AbstractMatrix{$T}, tau::AbstractVector{$T})
            LinearAlgebra.require_one_based_indexing(A, tau)
            n = LinearAlgebra.checksquare(A)
            !iszero(n) && n - length(tau) != 1 && throw(DimensionMismatch(lazy"tau has length $(length(tau)), needs $(n - 1)"))
            _ev_range(Int(ilo), Int(ihi), n)
            return _ev_orghr!(A, Int(ilo), Int(ihi), tau)
        end

        function LinearAlgebra.LAPACK.ormhr!(side::AbstractChar, trans::AbstractChar, ilo::Integer, ihi::Integer, A::AbstractMatrix{$T}, tau::AbstractVector{$T}, C::AbstractVecOrMat{$T})
            LinearAlgebra.require_one_based_indexing(A, tau, C)
            LinearAlgebra.LAPACK.chkside(side)
            LinearAlgebra.LAPACK.chktrans(trans)
            n = LinearAlgebra.checksquare(A)
            max(n - 1, 0) != length(tau) && throw(DimensionMismatch(lazy"tau has length $(length(tau)), needs $(n - 1)"))
            size(C, side == 'L' ? 1 : 2) != n && throw(DimensionMismatch("A and C matrices are not conformable"))
            $(T <: Complex) && trans == 'T' && LinearAlgebra.LAPACK.chklapackerror(-2)
            _ev_range(Int(ilo), Int(ihi), n)
            _ev_ormhr!(side == 'L', trans == 'N', Int(ilo), Int(ihi), A, tau, C isa AbstractVector ? reshape(C, :, 1) : C)
            return C
        end

        function LinearAlgebra.LAPACK.hseqr!(job::AbstractChar, compz::AbstractChar, ilo::Integer, ihi::Integer, H::AbstractMatrix{$T}, Z::AbstractMatrix{$T})
            LinearAlgebra.require_one_based_indexing(H, Z)
            LinearAlgebra.LAPACK.chkvalidparam(1, "job", job, ('E', 'S'))
            LinearAlgebra.LAPACK.chkvalidparam(2, "compz", compz, ('N', 'I', 'V'))
            n = LinearAlgebra.checksquare(H)
            LinearAlgebra.checksquare(Z) == n || throw(DimensionMismatch())
            _ev_range(Int(ilo), Int(ihi), n)
            compz == 'I' && _ev_identity!(Z)
            wr = similar(H, $T, n)
            wi = $(T <: Complex) ? wr : similar(H, $T, n)
            _ev_hseqr!(job == 'S', compz != 'N', H, Int(ilo), Int(ihi), wr, wi, Z)
            return H, Z, $(T <: Complex ? :wr : :(complex.(wr, wi)))
        end

        function LinearAlgebra.LAPACK.trevc!(side::AbstractChar, howmny::AbstractChar, select::AbstractVector{Int}, T::AbstractMatrix{$T},
                                             VL::AbstractMatrix{$T} = similar(T), VR::AbstractMatrix{$T} = similar(T))
            LinearAlgebra.require_one_based_indexing(select, T, VL, VR)
            side in ('L', 'R', 'B') ||
                throw(ArgumentError(lazy"side argument must be 'L' (left eigenvectors), 'R' (right eigenvectors), or 'B' (both), got $side"))
            LinearAlgebra.LAPACK.chkvalidparam(2, "howmny", howmny, ('A', 'B', 'S'))
            howmny == 'S' && throw(ArgumentError("trevc! with howmny = 'S' (selected eigenvectors) is not available without LAPACK; use 'A' or 'B'"))
            n = LinearAlgebra.checksquare(T)
            for (V, name) in ((VL, 'R'), (VR, 'L'))
                side == name || size(V) == (n, n) || throw(DimensionMismatch(lazy"eigenvectors need a matrix of size ($n, $n), got $(size(V))"))
            end
            side == 'R' || _ev_trevc!(false, howmny == 'B', T, VL)
            side == 'L' || _ev_trevc!(true, howmny == 'B', T, VR)
            return side == 'L' ? VL : side == 'R' ? VR : (VL, VR)
        end

        function LinearAlgebra.LAPACK.geev!(jobvl::AbstractChar, jobvr::AbstractChar, A::AbstractMatrix{$T})
            LinearAlgebra.require_one_based_indexing(A)
            n = LinearAlgebra.checksquare(A)
            LinearAlgebra.LAPACK.chkvalidparam(1, "jobvl", jobvl, ('N', 'V'))
            LinearAlgebra.LAPACK.chkvalidparam(2, "jobvr", jobvr, ('N', 'V'))
            LinearAlgebra.LAPACK.chkfinite(A)
            # a matrix without columns stands for vectors nobody asked for; the kernel looks at the rows
            VL, VR = similar(A, $T, (n, jobvl == 'V' ? n : 0)), similar(A, $T, (n, jobvr == 'V' ? n : 0))
            none = similar(A, $T, (0, 0))
            wr = similar(A, $T, n)
            wi = $(T <: Complex) ? similar(A, $T, 0) : similar(A, $T, n)
            _ev_geevx!(true, true, A, wr, wi, jobvl == 'V' ? VL : none, jobvr == 'V' ? VR : none, similar(A, $R, n))
            return $(T <: Complex ? :((wr, VL, VR)) : :((wr, wi, VL, VR)))
        end

        function LinearAlgebra.LAPACK.geevx!(balanc::AbstractChar, jobvl::AbstractChar, jobvr::AbstractChar, sense::AbstractChar, A::AbstractMatrix{$T})
            LinearAlgebra.require_one_based_indexing(A)
            LinearAlgebra.LAPACK.chkvalidparam(1, "balanc", balanc, ('N', 'P', 'S', 'B'))
            LinearAlgebra.LAPACK.chkvalidparam(4, "sense", sense, ('N', 'E', 'V', 'B'))
            sense == 'N' || throw(ArgumentError(lazy"geevx! with sense = '$sense' (condition numbers) is not available without LAPACK; use 'N'"))
            n = LinearAlgebra.checksquare(A)
            jobvl in ('N', 'V') || throw(ArgumentError(lazy"jobvl must be 'V' or 'N', but $jobvl was passed"))
            jobvr in ('N', 'V') || throw(ArgumentError(lazy"jobvr must be 'V' or 'N', but $jobvr was passed"))
            LinearAlgebra.LAPACK.chkfinite(A)
            VL, VR = similar(A, $T, jobvl == 'V' ? n : 0, n), similar(A, $T, jobvr == 'V' ? n : 0, n)
            wr = similar(A, $T, n)
            wi = $(T <: Complex) ? similar(A, $T, 0) : similar(A, $T, n)
            scale = similar(A, $R, n)
            rconde, rcondv = fill!(similar(A, $R, n), 0), fill!(similar(A, $R, n), 0)
            ilo, ihi, abnrm = _ev_geevx!(balanc == 'P' || balanc == 'B', balanc == 'S' || balanc == 'B', A, wr, wi, VL, VR, scale)
            return $(T <: Complex ? :((A, wr, VL, VR, ilo, ihi, scale, abnrm, rconde, rcondv)) :
                                    :((A, wr, wi, VL, VR, ilo, ihi, scale, abnrm, rconde, rcondv)))
        end

        function LinearAlgebra.LAPACK.gees!(jobvs::AbstractChar, A::AbstractMatrix{$T})
            LinearAlgebra.require_one_based_indexing(A)
            LinearAlgebra.LAPACK.chkvalidparam(1, "jobvs", jobvs, ('N', 'V'))
            n = LinearAlgebra.checksquare(A)
            vs = similar(A, $T, jobvs == 'V' ? n : $(T <: Complex ? 1 : 0), n)
            wr = similar(A, $T, n)
            wi = $(T <: Complex) ? similar(A, $T, 0) : similar(A, $T, n)
            _ev_gees!(jobvs == 'V', A, wr, wi, vs)
            return $(T <: Complex ? :((A, vs, wr)) : :(iszero(wi) ? (A, vs, wr) : (A, vs, complex.(wr, wi))))
        end

        function LinearAlgebra.LAPACK.trexc!(compq::AbstractChar, ifst::Int, ilst::Int, T::AbstractMatrix{$T}, Q::AbstractMatrix{$T})
            LinearAlgebra.require_one_based_indexing(T, Q)
            LinearAlgebra.LAPACK.chkvalidparam(1, "compq", compq, ('V', 'N'))
            n = LinearAlgebra.checksquare(T)
            compq == 'V' && size(Q) != (n, n) && throw(DimensionMismatch(lazy"Q has size $(size(Q)), but needs ($n, $n)"))
            n == 0 && return T, Q
            1 <= ifst <= n || LinearAlgebra.LAPACK.chklapackerror(-7)
            1 <= ilst <= n || LinearAlgebra.LAPACK.chklapackerror(-8)
            _ev_trexc!(compq == 'V', ifst, ilst, T, Q) || LinearAlgebra.LAPACK.chklapackerror(1)
            return T, Q
        end

        function LinearAlgebra.LAPACK.trsen!(job::AbstractChar, compq::AbstractChar, select::AbstractVector{Int}, T::AbstractMatrix{$T}, Q::AbstractMatrix{$T})
            LinearAlgebra.require_one_based_indexing(T, Q, select)
            LinearAlgebra.LAPACK.chkvalidparam(1, "job", job, ('N', 'E', 'V', 'B'))
            LinearAlgebra.LAPACK.chkvalidparam(2, "compq", compq, ('V', 'N'))
            job == 'N' || throw(ArgumentError(lazy"trsen! with job = '$job' (condition numbers) is not available without LAPACK; use 'N'"))
            n = LinearAlgebra.checksquare(T)
            length(select) == n || throw(DimensionMismatch(lazy"select has length $(length(select)), but needs length $n"))
            compq == 'V' && size(Q) != (n, n) && throw(DimensionMismatch(lazy"Q has size $(size(Q)), but needs ($n, $n)"))
            _ev_trsen!(compq == 'V', select, T, Q) || LinearAlgebra.LAPACK.chklapackerror(1)
            wr = similar(T, $T, n)
            for i in 1:n
                wr[i] = T[i, i]
            end
            $(T <: Complex) && return T, Q, wr, zero($R), zero($R)
            wi = fill!(similar(T, $R, n), 0)
            for i in 1:(n - 1)
                _ev_block(T, i) || continue
                wi[i] = sqrt(abs(T[i, i + 1])) * sqrt(abs(T[i + 1, i]))
                wi[i + 1] = -wi[i]
            end
            return iszero(wi) ? (T, Q, wr, zero($R), zero($R)) : (T, Q, complex.(wr, wi), zero($R), zero($R))
        end

        function LinearAlgebra.LAPACK.trsyl!(transa::AbstractChar, transb::AbstractChar, A::AbstractMatrix{$T}, B::AbstractMatrix{$T}, C::AbstractMatrix{$T}, isgn::Int = 1)
            LinearAlgebra.require_one_based_indexing(A, B, C)
            LinearAlgebra.LAPACK.chktrans(transa)
            LinearAlgebra.LAPACK.chktrans(transb)
            $(T <: Complex) && transa == 'T' && LinearAlgebra.LAPACK.chklapackerror(-1)
            $(T <: Complex) && transb == 'T' && LinearAlgebra.LAPACK.chklapackerror(-2)
            abs(isgn) == 1 || LinearAlgebra.LAPACK.chklapackerror(-3)
            m, n = LinearAlgebra.checksquare(A), LinearAlgebra.checksquare(B)
            size(C) == (m, n) || throw(DimensionMismatch(lazy"dimensions of A, ($m,$n), and C, $(size(C)), must match"))
            scale, replaced = _ev_trsyl!(transa == 'N', transb == 'N', A, B, C, isgn)
            replaced && LinearAlgebra.LAPACK.chklapackerror(1)
            return C, scale
        end

        function LinearAlgebra.LAPACK.geqp3!(A::AbstractMatrix{$T}, jpvt::AbstractVector{Int}, tau::AbstractVector{$T})
            LinearAlgebra.require_one_based_indexing(A, jpvt, tau)
            m, n = size(A)
            length(tau) != min(m, n) && throw(DimensionMismatch(lazy"tau has length $(length(tau)), but needs length $(min(m, n))"))
            length(jpvt) != n && throw(DimensionMismatch(lazy"jpvt has length $(length(jpvt)), but needs length $n"))
            return _ev_geqp3!(A, jpvt, tau)
        end

        function LinearAlgebra.LAPACK.laic1!(job::Integer, x::AbstractVector{$T}, sest::$R, w::AbstractVector{$T}, gamma::$T)
            LinearAlgebra.require_one_based_indexing(x, w)
            LinearAlgebra.LAPACK.chkvalidparam(1, "job", job, (1, 2))
            length(x) == length(w) || throw(DimensionMismatch(lazy"vectors must have same length, but length of x is $(length(x)) and length of w is $(length(w))"))
            return _ev_laic1(job == 1, x, sest, w, gamma)
        end
    end
end
