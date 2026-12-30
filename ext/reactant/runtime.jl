# The scalar and array routines the generated kernels call. StableHLO defines an operation's value for
# ordinary operands and leaves some cases to the implementation (integer overflow in a division, a float
# with no integer value, an oversized shift); in those the answer is XLA CPU's, so a compiled module and
# Reactant's own CPU run agree. Named sources: the StableHLO specification (docs/spec.md) and XLA's
# xla/service/elemental_ir_emitter.cc, xla/hlo/builder/lib/prng.cc and
# xla/hlo/transforms/expanders/{cholesky,triangular_solve,rng_bit_generator}_expander.cc.
#
# The text of a definition is copied into the generated module when its name occurs there
# (`_emit_runtime!`); definitions are separated by an empty line and hold none inside.

# ---- Integer arithmetic (elemental_ir_emitter.cc EmitIntegerDivide, EmitIntegerRemainder) --------

@inline function _x_div(a::T, b::T)::T where {T<:Unsigned}
    return iszero(b) ? typemax(T) : div(a, b)
end
@inline function _x_div(a::T, b::T)::T where {T<:Signed}
    iszero(b) && return T(-1)
    b == T(-1) && return -a
    return div(a, b)
end

@inline function _x_rem(a::T, b::T)::T where {T<:Unsigned}
    return iszero(b) ? a : rem(a, b)
end
@inline function _x_rem(a::T, b::T)::T where {T<:Signed}
    iszero(b) && return a
    b == T(-1) && return zero(T)
    return rem(a, b)
end
@inline function _x_rem(a::T, b::T)::T where {T<:AbstractFloat}
    (isnan(a) || isnan(b) || isinf(a) || iszero(b)) && return T(NaN)
    return rem(a, b)
end
@inline function _x_rem(a::Float16, b::Float16)::Float16
    return Float16(_x_rem(Float32(a), Float32(b)))
end

# StableHLO's `power` on integers is integer exponentiation; a negative exponent has an integer value
# only for the bases 1 and -1 (the reference interpreter answers 0 for any other)
@inline function _x_pow(a::T, b::T)::T where {T<:Integer}
    if b < zero(T)
        isone(a) && return one(T)
        a == -one(T) && return isodd(b) ? a : one(T)
        return zero(T)
    end
    local r = one(T)
    while !iszero(b)
        isodd(b) && (r *= a)
        a *= a
        b >>>= 1
    end
    return r
end
# IEEE-754 `pow` where Julia's `^` throws, a negative base with a finite exponent that is no integer:
# an invalid operation, whose value is NaN, but for the base -Inf, whose power is that of +Inf
@inline function _x_pow(a::T, b::T)::T where {T<:AbstractFloat}
    if a < zero(T) && isfinite(b) && !isinteger(b)
        return isfinite(a) ? T(NaN) : b > zero(T) ? T(Inf) : zero(T)
    end
    return a ^ b
end
@inline function _x_pow(a::Complex{T}, b::Complex{T})::Complex{T} where {T}
    return a ^ b
end

# elemental_ir_emitter.cc SaturateShiftIfNecessary: the amount is read unsigned, and one of the width
# or more shifts every bit out
@inline function _x_shl(a::T, b::T)::T where {T<:Integer}
    local n = unsigned(b)
    return n < 8 * sizeof(T) ? a << (n % UInt) : zero(T)
end

@inline function _x_shr(a::T, b::T)::T where {T<:Integer}
    local n = unsigned(b)
    return n < 8 * sizeof(T) ? a >>> (n % UInt) : zero(T)
end

@inline function _x_sar(a::T, b::T)::T where {T<:Integer}
    local n = unsigned(b)
    local s = signed(a)
    return (n < 8 * sizeof(T) ? s >> (n % UInt) : s >> (8 * sizeof(T) - 1)) % T
end

# ---- Floating point: IEEE-754's default results where Julia throws a DomainError ------------------

@inline function _x_sqrt(x::T)::T where {T<:AbstractFloat}
    return x < zero(T) ? T(NaN) : sqrt(x)
end
@inline function _x_sqrt(x::Complex{T})::Complex{T} where {T}
    return sqrt(x)
end

@inline function _x_log(x::T)::T where {T<:AbstractFloat}
    return x < zero(T) ? T(NaN) : log(x)
end
@inline function _x_log(x::Complex{T})::Complex{T} where {T}
    return log(x)
end

@inline function _x_log2(x::T)::T where {T<:AbstractFloat}
    return x < zero(T) ? T(NaN) : log2(x)
end

@inline function _x_log1p(x::T)::T where {T<:AbstractFloat}
    return x < -one(T) ? T(NaN) : log1p(x)
end
@inline function _x_log1p(x::Complex{T})::Complex{T} where {T}
    return log1p(x)
end

@inline function _x_sin(x::T)::T where {T<:AbstractFloat}
    return isinf(x) ? T(NaN) : sin(x)
end
@inline function _x_sin(x::Complex{T})::Complex{T} where {T}
    return sin(x)
end

@inline function _x_cos(x::T)::T where {T<:AbstractFloat}
    return isinf(x) ? T(NaN) : cos(x)
end
@inline function _x_cos(x::Complex{T})::Complex{T} where {T}
    return cos(x)
end

@inline function _x_tan(x::T)::T where {T<:AbstractFloat}
    return isinf(x) ? T(NaN) : tan(x)
end
@inline function _x_tan(x::Complex{T})::Complex{T} where {T}
    return tan(x)
end

# The error function as StableHLO writes it out (transforms/ChloLegalizeToStablehlo.cpp,
# materializeErfApproximationF32 and F64, after Cephes)
@inline function _x_erf(x::Float32)::Float32
    local c = min(max(x, -4.0f0), 4.0f0)
    local z = c * c
    local p = evalpoly(z, (-1.60960333262415f-02, -2.95459980854025f-03, -7.34990630326855f-04, -5.69250639462346f-05, -2.10102402082508f-06, 2.77068142495902f-08, -2.72614225801306f-10))
    local q = evalpoly(z, (-1.42647390514189f-02, -7.37332916720468f-03, -1.68282697438203f-03, -2.13374055278905f-04, -1.45660718464996f-05))
    return min(max(c * p / q, -1.0f0), 1.0f0)
end
function _x_erf(x::Float64)::Float64
    isnan(x) && return x
    local a = abs(x)
    if a < 1.0
        local z = x * x
        return x * evalpoly(z, (5.55923013010394962768e4, 7.00332514112805075473e3, 2.23200534594684319226e3, 9.00260197203842689217e1, 9.60497373987051638749e0)) /
            evalpoly(z, (4.92673942608635921086e4, 2.26290000613890934246e4, 4.59432382970980127987e3, 5.21357949780152679795e2, 3.35617141647503099647e1, 1.0))
    end
    # erf(x) is 1 to the last bit from 6 on
    a > 6.0 && return x > 0.0 ? 1.0 : -1.0
    local c = exp(-a * a) * evalpoly(a, (5.57535335369399327526e2, 1.02755188689515710272e3, 9.34528527171957607540e2, 5.26445194995477358631e2, 1.96520832956077098242e2, 4.86371970985681366614e1, 7.46321056442269912687e0, 5.64189564831068821977e-1, 2.46196981473530512524e-10)) /
        evalpoly(a, (5.57535340817727675546e2, 1.65666309194161350182e3, 2.24633760818710981792e3, 1.82390916687909736289e3, 9.75708501743205489753e2, 3.54937778887819891062e2, 8.67072140885989742329e1, 1.32281951154744992508e1, 1.0))
    return x > 0.0 ? 1.0 - c : c - 1.0
end

# ---- Conversions (elemental_ir_emitter.cc EmitFloatUnaryOp, HloOpcode::kConvert) ------------------

# float to integer: truncated, saturated at the type's ends, NaN to zero
@inline function _x_toint(::Type{T}, x::F)::T where {T<:Integer,F<:AbstractFloat}
    isnan(x) && return zero(T)
    x <= F(typemin(T)) && return typemin(T)
    x >= F(typemax(T)) && return typemax(T)
    return unsafe_trunc(T, x)
end
@inline function _x_toint(::Type{T}, x::Float16)::T where {T<:Integer}
    return _x_toint(T, Float32(x))
end

# an index operand clamped to 0:hi, any integer type
@inline function _x_clampidx(x::T, hi::Int)::Int where {T<:Integer}
    x < zero(T) && return 0
    return x > hi ? hi : x % Int
end

# an index operand as Int, one no array has kept out of every array's bounds
@inline function _x_index(x::T)::Int where {T<:Integer}
    x < -1099511627776 && return -1099511627776
    return x > 1099511627776 ? 1099511627776 : x % Int
end

# ---- Comparisons ------------------------------------------------------------------------------------

# IEEE-754 totalOrder as an integer order: a negative number's magnitude bits are flipped
# (XLA's TOTALORDER comparison, comparison_util.h ToSignMagnitude's two's complement form)
@inline function _x_total(x::Float32)::Int32
    local i = reinterpret(Int32, x)
    return xor(i, (i >> 31) & typemax(Int32))
end
@inline function _x_total(x::Float64)::Int64
    local i = reinterpret(Int64, x)
    return xor(i, (i >> 63) & typemax(Int64))
end
@inline function _x_total(x::Float16)::Int32
    local i = reinterpret(Int16, x) % Int32
    return xor(i, (i >> 31) & Int32(0x7fff))
end

# the k first (or last) of every row of n in the total order, the lower index first among equals, and
# their positions from 0 (xla/backends/cpu/runtime/topk_lib.cc): a merge sort of the positions
function _x_topk(x::Vector{T}, rows::Int, n::Int, k::Int, largest::Bool)::Tuple{Vector{T},Vector{Int32}} where {T}
    local vals = Vector{T}(undef, rows * k)
    local idx = Vector{Int32}(undef, rows * k)
    local p = Vector{Int}(undef, n)
    local q = Vector{Int}(undef, n)
    @inbounds for r in 0:(rows - 1)
        for i in 1:n
            p[i] = r * n + i
        end
        local width = 1
        while width < n
            local lo = 0
            while lo < n
                local mid = min(lo + width, n)
                local hi = min(lo + 2 * width, n)
                local a = lo
                local b = mid
                for i in (lo + 1):hi
                    local second = a >= mid
                    if a < mid && b < hi
                        local ka = _x_key(x[p[a + 1]])
                        local kb = _x_key(x[p[b + 1]])
                        second = largest ? kb > ka : kb < ka
                    end
                    if second
                        q[i] = p[b + 1]
                        b += 1
                    else
                        q[i] = p[a + 1]
                        a += 1
                    end
                end
                lo = hi
            end
            for i in 1:n
                p[i] = q[i]
            end
            width *= 2
        end
        for i in 1:k
            vals[r * k + i] = x[p[i]]
            idx[r * k + i] = (p[i] - r * n - 1) % Int32
        end
    end
    return (vals, idx)
end

@inline function _x_key(x::T) where {T<:AbstractFloat}
    return _x_total(x)
end
@inline function _x_key(x::T)::T where {T<:Integer}
    return x
end

# WEAKORDER: -0 equals +0 and every NaN is one value above +Inf
@inline function _x_weaklt(a::T, b::T)::Bool where {T<:AbstractFloat}
    return !isnan(a) && (isnan(b) || a < b)
end

@inline function _x_weakeq(a::T, b::T)::Bool where {T<:AbstractFloat}
    return a == b || (isnan(a) && isnan(b))
end

# ---- Linear algebra ---------------------------------------------------------------------------------

# StableHLO `cholesky` of `batch` row-major n x n matrices, by the Cholesky-Banachiewicz recurrence of
# cholesky_expander.cc. The other triangle is zero. A matrix that is not positive definite gives NaN
# everywhere, as XLA's expander does.
function _x_cholesky(a::Vector{T}, batch::Int, n::Int, lower::Bool)::Vector{T} where {T}
    local out = Vector{T}(undef, length(a))
    @inbounds for k in 1:length(out)
        out[k] = zero(T)
    end
    @inbounds for b in 0:(batch - 1)
        local o = b * n * n
        local ok = true
        for j in 0:(n - 1)
            local d = real(a[o + j * n + j + 1])
            for k in 0:(j - 1)
                d -= abs2(out[o + (lower ? j * n + k : k * n + j) + 1])
            end
            d > zero(d) || (ok = false; break)
            local r = _x_sqrt(d)
            out[o + j * n + j + 1] = T(r)
            for i in (j + 1):(n - 1)
                local s = lower ? a[o + i * n + j + 1] : a[o + j * n + i + 1]
                for k in 0:(j - 1)
                    s -= lower ? out[o + i * n + k + 1] * conj(out[o + j * n + k + 1]) :
                        out[o + k * n + i + 1] * conj(out[o + k * n + j + 1])
                end
                out[o + (lower ? i * n + j : j * n + i) + 1] = s / r
            end
        end
        if !ok
            for k in 1:(n * n)
                out[o + k] = T(real(T)(NaN))
            end
        end
    end
    return out
end

# StableHLO `triangular_solve` over `batch` row-major systems: `op(a) x = b` with b m x k (left), or
# `x op(a) = b` with b k x m. trans: 0 as is, 1 transpose, 2 adjoint. Forward or back substitution,
# reading only the named triangle of a.
function _x_trsm(a::Vector{T}, b::Vector{T}, batch::Int, m::Int, k::Int, left::Bool, lower::Bool, unit::Bool, trans::Int)::Vector{T} where {T}
    local x = copy(b)
    # solving x * op(a) = b is solving op(a)^T * x^T = b^T
    local tr = left ? trans != 0 : trans == 0
    local cj = trans == 2
    local forward = lower != tr
    @inbounds for q in 0:(batch - 1)
        local ao = q * m * m
        local xo = q * m * k
        for c in 0:(k - 1)
            for step in 0:(m - 1)
                local i = forward ? step : m - 1 - step
                local xi = xo + (left ? i * k + c : c * m + i) + 1
                local s = x[xi]
                for jstep in 0:(step - 1)
                    local j = forward ? jstep : m - 1 - jstep
                    local e = a[ao + (tr ? j * m + i : i * m + j) + 1]
                    s -= (cj ? conj(e) : e) * x[xo + (left ? j * k + c : c * m + j) + 1]
                end
                if !unit
                    local d = a[ao + i * m + i + 1]
                    s /= cj ? conj(d) : d
                end
                x[xi] = s
            end
        end
    end
    return x
end

# LU decomposition with partial pivoting of `batch` row-major m x n matrices, the unblocked right-looking
# algorithm of LAPACK's getf2: the factors in one matrix, the row swapped with each row, and the
# permutation, both counted from 0. A zero pivot is left as it is.
function _x_lu(a::Vector{T}, batch::Int, m::Int, n::Int)::Tuple{Vector{T},Vector{Int32},Vector{Int32}} where {T}
    local x = copy(a)
    local r = min(m, n)
    local piv = Vector{Int32}(undef, batch * r)
    local perm = Vector{Int32}(undef, batch * m)
    @inbounds for b in 0:(batch - 1)
        local o = b * m * n
        for i in 0:(m - 1)
            perm[b * m + i + 1] = i % Int32
        end
        for k in 0:(r - 1)
            local p = k
            local best = abs(x[o + k * n + k + 1])
            for i in (k + 1):(m - 1)
                local v = abs(x[o + i * n + k + 1])
                if v > best
                    best = v
                    p = i
                end
            end
            piv[b * r + k + 1] = p % Int32
            if p != k
                for j in 1:n
                    local t = x[o + k * n + j]
                    x[o + k * n + j] = x[o + p * n + j]
                    x[o + p * n + j] = t
                end
                local q = perm[b * m + k + 1]
                perm[b * m + k + 1] = perm[b * m + p + 1]
                perm[b * m + p + 1] = q
            end
            local d = x[o + k * n + k + 1]
            for i in (k + 1):(m - 1)
                iszero(d) || (x[o + i * n + k + 1] /= d)
                local l = x[o + i * n + k + 1]
                for j in (k + 1):(n - 1)
                    x[o + i * n + j + 1] -= l * x[o + k * n + j + 1]
                end
            end
        end
    end
    return (x, piv, perm)
end

# The thin singular value decomposition a = u * diagm(s) * v' of `batch` row-major m x n matrices, s in
# descending order: the one-sided Jacobi method (Golub and Van Loan, Matrix Computations, 8.6.3, the
# method of LAPACK's gesvj). A vector is determined up to its sign.
function _x_svd(a::Vector{T}, batch::Int, m::Int, n::Int)::Tuple{Vector{T},Vector{T},Vector{T}} where {T}
    local r = min(m, n)
    local big = max(m, n)
    local wide = m < n
    local us = Vector{T}(undef, batch * m * r)
    local ss = Vector{T}(undef, batch * r)
    local vs = Vector{T}(undef, batch * n * r)
    # (a matrix with no rows or no columns has no singular values)
    r == 0 && return (us, ss, vs)
    # the columns of w (big x r) are rotated until orthogonal, z (r x r) gathering the rotations
    local w = Vector{T}(undef, big * r)
    local z = Vector{T}(undef, r * r)
    local order = Vector{Int}(undef, r)
    local norms = Vector{T}(undef, r)
    @inbounds for b in 0:(batch - 1)
        local o = b * m * n
        # scaled by a power of two, exact, so that no square overflows or is lost (LAPACK's gesvj scales as well)
        local most = zero(T)
        for i in 1:(m * n)
            local e = abs(a[o + i])
            most = e > most ? e : most
        end
        local lift = iszero(most) || !isfinite(most) ? 0 : clamp(exponent(most), exponent(floatmin(T)) + 2, exponent(floatmax(T)) - 2)
        local down = ldexp(one(T), -lift)
        for j in 0:(r - 1), i in 0:(big - 1)
            w[j * big + i + 1] = down * (wide ? a[o + j * n + i + 1] : a[o + i * n + j + 1])
        end
        for j in 0:(r - 1), i in 0:(r - 1)
            z[j * r + i + 1] = i == j ? one(T) : zero(T)
        end
        for sweep in 1:60
            local rotated = false
            for p in 0:(r - 2), q in (p + 1):(r - 1)
                local al = zero(T)
                local be = zero(T)
                local ga = zero(T)
                for i in 1:big
                    al += w[p * big + i] * w[p * big + i]
                    be += w[q * big + i] * w[q * big + i]
                    ga += w[p * big + i] * w[q * big + i]
                end
                abs(ga) > eps(T) * _x_sqrt(al) * _x_sqrt(be) || continue
                rotated = true
                local ze = (be - al) / (2 * ga)
                local t = (ze < zero(T) ? -one(T) : one(T)) / (abs(ze) + _x_sqrt(one(T) + ze * ze))
                local c = one(T) / _x_sqrt(one(T) + t * t)
                local s = c * t
                for i in 1:big
                    local x = w[p * big + i]
                    local y = w[q * big + i]
                    w[p * big + i] = c * x - s * y
                    w[q * big + i] = s * x + c * y
                end
                for i in 1:r
                    local x = z[p * r + i]
                    local y = z[q * r + i]
                    z[p * r + i] = c * x - s * y
                    z[q * r + i] = s * x + c * y
                end
            end
            rotated || break
        end
        for j in 0:(r - 1)
            local s = zero(T)
            for i in 1:big
                s += w[j * big + i] * w[j * big + i]
            end
            norms[j + 1] = _x_sqrt(s)
            local k = j
            while k > 0 && norms[order[k] + 1] < norms[j + 1]
                order[k + 1] = order[k]
                k -= 1
            end
            order[k + 1] = j
        end
        # (_x_complete! makes the columns before one of length 1)
        local least = eps(T) * norms[order[1] + 1]
        for k in 0:(r - 1)
            local j = order[k + 1]
            local s = norms[j + 1]
            ss[b * r + k + 1] = ldexp(s, lift)
            if !(s > least) && !_x_apart(w, norms, order, k, big)
                # a null direction: the unit vector farthest from the columns before it, made orthogonal
                _x_complete!(w, norms, order, k, big)
                s = one(T)
            end
            for i in 0:(big - 1)
                local e = w[j * big + i + 1] / s
                if wide
                    vs[b * n * r + i * r + k + 1] = e
                else
                    us[b * m * r + i * r + k + 1] = e
                end
            end
            for i in 0:(r - 1)
                local e = z[j * r + i + 1]
                if wide
                    us[b * m * r + i * r + k + 1] = e
                else
                    vs[b * n * r + i * r + k + 1] = e
                end
            end
        end
    end
    return (us, ss, vs)
end

# Whether the k-th column (in `order`) of w is a direction of its own: not zero, and orthogonal to the k before it for its own length. A
# small column of a matrix of full rank is; what rounding leaves of a dependent one is not
function _x_apart(w::Vector{T}, norms::Vector{T}, order::Vector{Int}, k::Int, n::Int)::Bool where {T}
    local at = order[k + 1] * n
    @inbounds begin
        local s = norms[order[k + 1] + 1]
        # (a length whose square is too small to have all its digits is not known well enough)
        s * s > floatmin(T) / eps(T) || return false
        for l in 1:k
            local d = zero(T)
            for i in 1:n
                d += (w[at + i] / s) * (w[order[l] * n + i] / norms[order[l] + 1])
            end
            abs(d) <= 8 * eps(T) || return false
        end
    end
    return true
end

# Put in the k-th column (in `order`) of w a unit vector orthogonal to the k before it, by Gram-Schmidt,
# twice, on the unit vector that keeps the most of its length. Those before it get length 1.
function _x_complete!(w::Vector{T}, norms::Vector{T}, order::Vector{Int}, k::Int, n::Int)::Nothing where {T}
    local at = order[k + 1] * n
    @inbounds begin
        for l in 1:k
            local s = norms[order[l] + 1]
            for i in 1:n
                w[order[l] * n + i] /= s
            end
            norms[order[l] + 1] = one(T)
        end
        local pick = 1
        local most = -one(T)
        for i in 1:n
            local left = one(T)
            for l in 1:k
                left -= w[order[l] * n + i] * w[order[l] * n + i]
            end
            if left > most
                most = left
                pick = i
            end
        end
        for i in 1:n
            w[at + i] = i == pick ? one(T) : zero(T)
        end
        for pass in 1:2
            for l in 1:k
                local d = zero(T)
                for i in 1:n
                    d += w[at + i] * w[order[l] * n + i]
                end
                for i in 1:n
                    w[at + i] -= d * w[order[l] * n + i]
                end
            end
            local s = zero(T)
            for i in 1:n
                s += w[at + i] * w[at + i]
            end
            s = _x_sqrt(s)
            for i in 1:n
                w[at + i] /= s
            end
        end
        norms[order[k + 1] + 1] = one(T)
    end
    return nothing
end

# ---- Fourier transforms -----------------------------------------------------------------------------

# In-place transform of n points, unscaled, with cs/sn = cos/sin(2 pi k / n) for k in 0:n-1. The mixed
# radix decimation in time of FFTPACK and pocketfft, one prime factor at a time, a prime p costing p^2
# butterflies. The output goes to (yr, yi), the input being read at `stride`.
function _x_fft!(yr::Vector{T}, yi::Vector{T}, yo::Int, xr::Vector{T}, xi::Vector{T}, xo::Int, stride::Int, n::Int, cs::Vector{T}, sn::Vector{T}, N::Int, sgn::T, tr::Vector{T}, ti::Vector{T})::Nothing where {T}
    if n == 1
        @inbounds yr[yo + 1] = xr[xo + 1]
        @inbounds yi[yo + 1] = xi[xo + 1]
        return nothing
    end
    local p = 2
    while n % p != 0
        p += 1
        p * p > n && (p = n)
    end
    local m = div(n, p)
    for q in 0:(p - 1)
        _x_fft!(yr, yi, yo + q * m, xr, xi, xo + q * stride, stride * p, m, cs, sn, N, sgn, tr, ti)
    end
    local w = div(N, n)
    @inbounds for k in 0:(m - 1)
        for r in 0:(p - 1)
            local ar = zero(T)
            local ai = zero(T)
            for q in 0:(p - 1)
                local t = (q * (k + r * m) % n) * w + 1
                local c = cs[t]
                local s = sgn * sn[t]
                local br = yr[yo + q * m + k + 1]
                local bi = yi[yo + q * m + k + 1]
                ar += br * c - bi * s
                ai += br * s + bi * c
            end
            tr[r + 1] = ar
            ti[r + 1] = ai
        end
        for r in 0:(p - 1)
            yr[yo + r * m + k + 1] = tr[r + 1]
            yi[yo + r * m + k + 1] = ti[r + 1]
        end
    end
    return nothing
end

# One axis of a row-major complex array: `outer` blocks of n points `inner` apart.
function _x_fftaxis(x::Vector{Complex{T}}, outer::Int, n::Int, inner::Int, inverse::Bool, cs::Vector{T}, sn::Vector{T})::Vector{Complex{T}} where {T}
    local out = Vector{Complex{T}}(undef, length(x))
    local xr = Vector{T}(undef, n)
    local xi = Vector{T}(undef, n)
    local yr = Vector{T}(undef, n)
    local yi = Vector{T}(undef, n)
    local tr = Vector{T}(undef, n)
    local ti = Vector{T}(undef, n)
    local sgn = inverse ? one(T) : -one(T)
    @inbounds for o in 0:(outer - 1)
        for i in 0:(inner - 1)
            local base = o * n * inner + i + 1
            for k in 0:(n - 1)
                local z = x[base + k * inner]
                xr[k + 1] = real(z)
                xi[k + 1] = imag(z)
            end
            _x_fft!(yr, yi, 0, xr, xi, 0, 1, n, cs, sn, n, sgn, tr, ti)
            for k in 0:(n - 1)
                out[base + k * inner] = inverse ? Complex{T}(yr[k + 1] / T(n), yi[k + 1] / T(n)) : Complex{T}(yr[k + 1], yi[k + 1])
            end
        end
    end
    return out
end

# RFFT: the first n/2+1 coefficients of every row of n reals
function _x_rfftrows(x::Vector{T}, rows::Int, n::Int, cs::Vector{T}, sn::Vector{T})::Vector{Complex{T}} where {T}
    local h = div(n, 2) + 1
    local z = Vector{Complex{T}}(undef, rows * n)
    @inbounds for k in 1:(rows * n)
        z[k] = Complex{T}(x[k], zero(T))
    end
    local f = _x_fftaxis(z, rows, n, 1, false, cs, sn)
    local out = Vector{Complex{T}}(undef, rows * h)
    @inbounds for r in 0:(rows - 1), k in 1:h
        out[r * h + k] = f[r * n + k]
    end
    return out
end

# IRFFT: n reals from the first n/2+1 coefficients, the others their conjugates. The imaginary parts of
# the first coefficient, and of the middle one of an even n, take no part.
function _x_irfftrows(x::Vector{Complex{T}}, rows::Int, n::Int, cs::Vector{T}, sn::Vector{T})::Vector{T} where {T}
    local h = div(n, 2) + 1
    local z = Vector{Complex{T}}(undef, rows * n)
    @inbounds for r in 0:(rows - 1), k in 0:(n - 1)
        local c = k < h ? x[r * h + k + 1] : conj(x[r * h + (n - k) + 1])
        z[r * n + k + 1] = (k == 0 || 2k == n) ? Complex{T}(real(c), zero(T)) : c
    end
    local f = _x_fftaxis(z, rows, n, 1, true, cs, sn)
    local out = Vector{T}(undef, rows * n)
    @inbounds for k in 1:(rows * n)
        out[k] = real(f[k])
    end
    return out
end

# ---- Random bits (prng.cc) ----------------------------------------------------------------------------

@inline function _x_philox(c0::UInt32, c1::UInt32, c2::UInt32, c3::UInt32, k0::UInt32, k1::UInt32)::NTuple{4,UInt32}
    for _ in 1:10
        local p0 = UInt64(c0) * 0x00000000d2511f53
        local p1 = UInt64(c2) * 0x00000000cd9e8d57
        c0, c1, c2, c3 = xor((p1 >>> 32) % UInt32, c1, k0), p1 % UInt32, xor((p0 >>> 32) % UInt32, c3, k1), p0 % UInt32
        k0 += 0x9e3779b9
        k1 += 0xbb67ae85
    end
    return (c0, c1, c2, c3)
end

# n 32-bit words and the new state: Philox4x32-10, the state's first word the key, the rest the counter
# (rng_bit_generator_expander.cc: a two-word state holds the counter's high word only)
function _x_philox_words(state::Vector{UInt64}, n::Int)::Tuple{Vector{UInt64},Vector{UInt32}}
    local key = state[1]
    local wide = length(state) >= 3
    local lo = state[2]
    local hi = wide ? state[3] : state[1]
    local out = Vector{UInt32}(undef, n)
    local blocks = cld(n, 4)
    @inbounds for b in 0:(blocks - 1)
        local l = lo + (b % UInt64)
        local h = l < lo ? hi + 0x0000000000000001 : hi
        local w = _x_philox(l % UInt32, (l >>> 32) % UInt32, h % UInt32, (h >>> 32) % UInt32, key % UInt32, (key >>> 32) % UInt32)
        for j in 1:4
            local at = 4b + j
            at <= n && (out[at] = w[j])
        end
    end
    local st = copy(state)
    local nl = lo + (blocks % UInt64)
    st[2] = nl
    wide && nl < lo && (st[3] = hi + 0x0000000000000001)
    return (st, out)
end

@inline function _x_threefry(x0::UInt32, x1::UInt32, k0::UInt32, k1::UInt32)::Tuple{UInt32,UInt32}
    local ks = (k0, k1, xor(0x1bd11bda, k0, k1))
    local rot = (13, 15, 26, 6, 17, 29, 16, 24)
    x0 += ks[1]
    x1 += ks[2]
    for s in 1:5
        for r in 1:4
            local d = rot[(isodd(s) ? 0 : 4) + r]
            x0 += x1
            x1 = (x1 << d) | (x1 >>> (32 - d))
            x1 = xor(x0, x1)
        end
        x0 += ks[s % 3 + 1]
        x1 += ks[(s + 1) % 3 + 1] + (s % UInt32)
    end
    return (x0, x1)
end

# The counter of XLA's THREE_FRY for an array of the given row-major shape: its element at a row-major
# position is numbered with the last dimension fastest, which is that position.
function _x_threefry64(state::Vector{UInt64}, n::Int)::Tuple{Vector{UInt64},Vector{UInt64}}
    local k = state[1]
    local out = Vector{UInt64}(undef, n)
    @inbounds for i in 0:(n - 1)
        local c = state[2] + (i % UInt64)
        local w = _x_threefry(c % UInt32, (c >>> 32) % UInt32, k % UInt32, (k >>> 32) % UInt32)
        out[i + 1] = UInt64(w[1]) | (UInt64(w[2]) << 32)
    end
    local st = copy(state)
    st[2] = state[2] + (n % UInt64)
    return (st, out)
end

# 32-bit words: one dimension of the shape is split in two halves, the counter running over the half
# shape and its two output words being the two halves (SplitShapeIntoHalves, CombineShapePair). `inner`
# is the number of elements after the split dimension, `d` its size.
function _x_threefry32(state::Vector{UInt64}, outer::Int, d::Int, inner::Int)::Tuple{Vector{UInt64},Vector{UInt32}}
    local h = cld(d, 2)
    local half = _x_threefry64(state, outer * h * inner)
    local out = Vector{UInt32}(undef, outer * d * inner)
    @inbounds for o in 0:(outer - 1), k in 0:(d - 1), i in 0:(inner - 1)
        local w = half[2][(o * h + (k >> 1)) * inner + i + 1]
        out[(o * d + k) * inner + i + 1] = (isodd(k) ? w >>> 32 : w) % UInt32
    end
    return (half[1], out)
end
