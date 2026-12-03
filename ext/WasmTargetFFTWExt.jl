module WasmTargetFFTWExt

using Base.Experimental: @overlay
using AbstractFFTs
using FFTW
using LinearAlgebra
using WasmTarget

const _WasmReal = Union{Float32, Float64}
const _WasmComplex = Union{ComplexF32, ComplexF64}

# ── Pure-Julia 1D FFT (Radix-2 Cooley-Tukey + Bluestein arbitrary length) ────

function _fft1d_radix2!(buf::Vector{Complex{R}}, inv_dir::Bool)::Vector{Complex{R}} where {R<:_WasmReal}
    local n = length(buf)
    n <= 1 && return buf
    # Bit-reversal permutation
    local j = 1
    @inbounds for i in 1:(n - 1)
        if i < j
            local tmp = buf[i]
            buf[i] = buf[j]
            buf[j] = tmp
        end
        local m = n >> 1
        while m >= 1 && j > m
            j -= m
            m >>= 1
        end
        j += m
    end
    # Iterative Cooley-Tukey butterflies
    local sign = inv_dir ? one(R) : -one(R)
    local len = 2
    @inbounds while len <= n
        local half = len >> 1
        local ang = sign * R(2.0 * pi) / R(len)
        local si, co = sincos(ang)
        local wlen = Complex{R}(co, si)
        local i = 1
        while i <= n
            local w = one(Complex{R})
            for k in 0:(half - 1)
                local u = buf[i + k]
                local v = buf[i + k + half] * w
                buf[i + k] = u + v
                buf[i + k + half] = u - v
                w *= wlen
            end
            i += len
        end
        len <<= 1
    end
    return buf
end

function _fft1d!(buf::Vector{Complex{R}}, inv_dir::Bool)::Vector{Complex{R}} where {R<:_WasmReal}
    local n = length(buf)
    n <= 1 && return buf
    if (n & (n - 1)) == 0
        return _fft1d_radix2!(buf, inv_dir)
    end
    # Bluestein's chirp-z transform for arbitrary length n
    local m = 1
    local target = 2 * n - 1
    while m < target
        m <<= 1
    end
    local sign = inv_dir ? one(R) : -one(R)
    local w = Vector{Complex{R}}(undef, n)
    local two_n = 2 * n
    @inbounds for k in 0:(n - 1)
        local kk = Int64(k) * Int64(k) % Int64(two_n)
        local ang = sign * R(pi) * R(kk) / R(n)
        local si, co = sincos(ang)
        w[k + 1] = Complex{R}(co, si)
    end
    local a = zeros(Complex{R}, m)
    local b = zeros(Complex{R}, m)
    @inbounds begin
        for k in 1:n
            a[k] = buf[k] * w[k]
        end
        b[1] = one(Complex{R})
        for k in 2:n
            local wc = conj(w[k])
            b[k] = wc
            b[m - k + 2] = wc
        end
    end
    _fft1d_radix2!(a, false)
    _fft1d_radix2!(b, false)
    @inbounds for i in 1:m
        a[i] *= b[i]
    end
    _fft1d_radix2!(a, true)
    local inv_m = inv(R(m))
    @inbounds for k in 1:n
        buf[k] = (a[k] * inv_m) * w[k]
    end
    return buf
end

function _fft_along_dim!(Y::Array{Complex{R},N}, dim::Int, inv_dir::Bool)::Array{Complex{R},N} where {R<:_WasmReal, N}
    local sz = size(Y)
    local L = sz[dim]
    L <= 1 && return Y
    local stride_in = 1
    for k in 1:(dim - 1)
        stride_in *= sz[k]
    end
    local stride_out = stride_in * L
    local n_outer = length(Y) ÷ stride_out
    local buf = Vector{Complex{R}}(undef, L)
    @inbounds for outer in 0:(n_outer - 1)
        local base0 = outer * stride_out
        for inner in 1:stride_in
            local idx = base0 + inner
            for k in 1:L
                buf[k] = Y[idx + (k - 1) * stride_in]
            end
            _fft1d!(buf, inv_dir)
            for k in 1:L
                Y[idx + (k - 1) * stride_in] = buf[k]
            end
        end
    end
    return Y
end

function _rfft_dim1!(Y::Array{Complex{R},N}, X::AbstractArray{R,N}, dim::Int)::Array{Complex{R},N} where {R<:_WasmReal, N}
    local xsz = size(X)
    local ysz = size(Y)
    local Lx = xsz[dim]
    local Ly = ysz[dim]
    local stride_in = 1
    for k in 1:(dim - 1)
        stride_in *= xsz[k]
    end
    local x_stride_out = stride_in * Lx
    local y_stride_out = stride_in * Ly
    local n_outer = length(X) ÷ x_stride_out
    local buf = Vector{Complex{R}}(undef, Lx)
    @inbounds for outer in 0:(n_outer - 1)
        local xbase = outer * x_stride_out
        local ybase = outer * y_stride_out
        for inner in 1:stride_in
            local xi = xbase + inner
            local yi = ybase + inner
            for k in 1:Lx
                buf[k] = Complex{R}(X[xi + (k - 1) * stride_in], zero(R))
            end
            _fft1d!(buf, false)
            for k in 1:Ly
                Y[yi + (k - 1) * stride_in] = buf[k]
            end
        end
    end
    return Y
end

function _brfft_dim1!(Y::Array{R,N}, W::Array{Complex{R},N}, dim::Int)::Array{R,N} where {R<:_WasmReal, N}
    local wsz = size(W)
    local ysz = size(Y)
    local Lw = wsz[dim]
    local Ly = ysz[dim]
    local stride_in = 1
    for k in 1:(dim - 1)
        stride_in *= ysz[k]
    end
    local w_stride_out = stride_in * Lw
    local y_stride_out = stride_in * Ly
    local n_outer = length(Y) ÷ y_stride_out
    local buf = Vector{Complex{R}}(undef, Ly)
    @inbounds for outer in 0:(n_outer - 1)
        local wbase = outer * w_stride_out
        local ybase = outer * y_stride_out
        for inner in 1:stride_in
            local wi = wbase + inner
            local yi = ybase + inner
            for k in 1:Lw
                buf[k] = W[wi + (k - 1) * stride_in]
            end
            for k in (Lw + 1):Ly
                buf[k] = conj(buf[Ly - k + 2])
            end
            _fft1d!(buf, true)
            for k in 1:Ly
                Y[yi + (k - 1) * stride_in] = real(buf[k])
            end
        end
    end
    return Y
end

function _region_dims(region)::Vector{Int}
    local out = Int[]
    for d in region
        push!(out, Int(d))
    end
    return out
end

# ── Pure-Julia AbstractFFTs.Plan subtypes (zero C pointers, zero FFTW_jll) ──

struct WasmComplexFFTPlan{T<:_WasmComplex, K, InPlace, N, R} <: AbstractFFTs.Plan{T}
    sz::NTuple{N, Int}
    region::R
end

struct WasmRealFFTPlan{T, K, N, R} <: AbstractFFTs.Plan{T}
    sz::NTuple{N, Int}
    osz::NTuple{N, Int}
    region::R
end

Base.size(p::WasmComplexFFTPlan) = p.sz
Base.size(p::WasmRealFFTPlan) = p.sz
AbstractFFTs.output_size(p::WasmComplexFFTPlan) = p.sz
AbstractFFTs.output_size(p::WasmRealFFTPlan) = p.osz
AbstractFFTs.fftdims(p::WasmComplexFFTPlan) = p.region
AbstractFFTs.fftdims(p::WasmRealFFTPlan) = p.region

function _norm_scale(::Type{R}, sz::NTuple{N,Int}, region)::R where {R<:_WasmReal, N}
    local p = 1
    for d in region
        p *= sz[Int(d)]
    end
    return inv(R(p))
end

function AbstractFFTs.plan_inv(p::WasmComplexFFTPlan{T, K, InPlace, N, R}) where {T<:_WasmComplex, K, InPlace, N, R}
    local back = WasmComplexFFTPlan{T, -K, InPlace, N, R}(p.sz, p.region)
    return AbstractFFTs.ScaledPlan(back, _norm_scale(real(T), p.sz, p.region))
end

function AbstractFFTs.plan_inv(p::WasmRealFFTPlan{Tr, 1, N, R}) where {Tr<:_WasmReal, N, R}
    local back = WasmRealFFTPlan{Complex{Tr}, -1, N, R}(p.osz, p.sz, p.region)
    return AbstractFFTs.ScaledPlan(back, _norm_scale(Tr, p.sz, p.region))
end

function AbstractFFTs.plan_inv(p::WasmRealFFTPlan{Complex{Tr}, -1, N, R}) where {Tr<:_WasmReal, N, R}
    local fwd = WasmRealFFTPlan{Tr, 1, N, R}(p.osz, p.sz, p.region)
    return AbstractFFTs.ScaledPlan(fwd, _norm_scale(Tr, p.osz, p.region))
end

# Immutable plans: construct inverse directly without AbstractFFTs's runtime _pinv_type hack
Base.inv(p::WasmComplexFFTPlan) = AbstractFFTs.plan_inv(p)
Base.inv(p::WasmRealFFTPlan) = AbstractFFTs.plan_inv(p)

function LinearAlgebra.mul!(y::AbstractArray{T,N}, p::WasmComplexFFTPlan{T, K, InPlace, N}, x::AbstractArray{T,N}) where {T<:_WasmComplex, K, InPlace, N}
    local inv_dir = K > 0
    if y isa Array{T,N}
        if y !== x
            copyto!(y, x)
        end
        for d in _region_dims(p.region)
            _fft_along_dim!(y, d, inv_dir)
        end
        return y
    else
        local buf = Array{T,N}(undef, size(y))
        copyto!(buf, x)
        for d in _region_dims(p.region)
            _fft_along_dim!(buf, d, inv_dir)
        end
        copyto!(y, buf)
        return y
    end
end

function Base.:*(p::WasmComplexFFTPlan{T, K, false, N}, x::AbstractArray{T,N}) where {T<:_WasmComplex, K, N}
    local y = Array{T,N}(undef, p.sz)
    return LinearAlgebra.mul!(y, p, x)
end

function Base.:*(p::WasmComplexFFTPlan{T, K, true, N}, x::Array{T,N}) where {T<:_WasmComplex, K, N}
    return LinearAlgebra.mul!(x, p, x)
end

function LinearAlgebra.mul!(y::AbstractArray{Complex{Tr},N}, p::WasmRealFFTPlan{Tr, 1, N}, x::AbstractArray{Tr,N}) where {Tr<:_WasmReal, N}
    local dims = _region_dims(p.region)
    isempty(dims) && (copyto!(y, x); return y)
    local dst = y isa Array{Complex{Tr},N} ? y : Array{Complex{Tr},N}(undef, size(y))
    _rfft_dim1!(dst, x, dims[1])
    for i in 2:length(dims)
        _fft_along_dim!(dst, dims[i], false)
    end
    dst !== y && copyto!(y, dst)
    return y
end

function Base.:*(p::WasmRealFFTPlan{Tr, 1, N}, x::AbstractArray{Tr,N}) where {Tr<:_WasmReal, N}
    local y = Array{Complex{Tr},N}(undef, p.osz)
    return LinearAlgebra.mul!(y, p, x)
end

function LinearAlgebra.mul!(y::AbstractArray{Tr,N}, p::WasmRealFFTPlan{Complex{Tr}, -1, N}, x::AbstractArray{Complex{Tr},N}) where {Tr<:_WasmReal, N}
    local dims = _region_dims(p.region)
    isempty(dims) && (for i in eachindex(y, x); @inbounds y[i] = real(x[i]); end; return y)
    local W = Array{Complex{Tr},N}(undef, size(x))
    copyto!(W, x)
    for i in 2:length(dims)
        _fft_along_dim!(W, dims[i], true)
    end
    local dst = y isa Array{Tr,N} ? y : Array{Tr,N}(undef, size(y))
    _brfft_dim1!(dst, W, dims[1])
    dst !== y && copyto!(y, dst)
    return y
end

function Base.:*(p::WasmRealFFTPlan{Complex{Tr}, -1, N}, x::AbstractArray{Complex{Tr},N}) where {Tr<:_WasmReal, N}
    local y = Array{Tr,N}(undef, p.osz)
    return LinearAlgebra.mul!(y, p, x)
end

# ── EXT_METHOD_TABLE overlays redirecting FFTW planners to pure Julia ───────

@overlay WasmTarget.EXT_METHOD_TABLE function AbstractFFTs.plan_fft(
        X::StridedArray{T,N}, region;
        flags::Integer = FFTW.ESTIMATE, timelimit::Real = FFTW.NO_TIMELIMIT,
        num_threads::Union{Nothing, Integer} = nothing) where {T<:_WasmComplex, N}
    return WasmComplexFFTPlan{T, -1, false, N, typeof(region)}(size(X), region)
end

@overlay WasmTarget.EXT_METHOD_TABLE function AbstractFFTs.plan_bfft(
        X::StridedArray{T,N}, region;
        flags::Integer = FFTW.ESTIMATE, timelimit::Real = FFTW.NO_TIMELIMIT,
        num_threads::Union{Nothing, Integer} = nothing) where {T<:_WasmComplex, N}
    return WasmComplexFFTPlan{T, 1, false, N, typeof(region)}(size(X), region)
end

@overlay WasmTarget.EXT_METHOD_TABLE function AbstractFFTs.plan_fft!(
        X::StridedArray{T,N}, region;
        flags::Integer = FFTW.ESTIMATE, timelimit::Real = FFTW.NO_TIMELIMIT,
        num_threads::Union{Nothing, Integer} = nothing) where {T<:_WasmComplex, N}
    return WasmComplexFFTPlan{T, -1, true, N, typeof(region)}(size(X), region)
end

@overlay WasmTarget.EXT_METHOD_TABLE function AbstractFFTs.plan_bfft!(
        X::StridedArray{T,N}, region;
        flags::Integer = FFTW.ESTIMATE, timelimit::Real = FFTW.NO_TIMELIMIT,
        num_threads::Union{Nothing, Integer} = nothing) where {T<:_WasmComplex, N}
    return WasmComplexFFTPlan{T, 1, true, N, typeof(region)}(size(X), region)
end

for (Tr, Tc) in ((:Float32, :(Complex{Float32})), (:Float64, :(Complex{Float64})))
    @eval begin
        @overlay WasmTarget.EXT_METHOD_TABLE function AbstractFFTs.plan_rfft(
                X::StridedArray{$Tr,N}, region;
                flags::Integer = FFTW.ESTIMATE, timelimit::Real = FFTW.NO_TIMELIMIT,
                num_threads::Union{Nothing, Integer} = nothing) where {N}
            local osize = AbstractFFTs.rfft_output_size(X, region)
            return WasmRealFFTPlan{$Tr, 1, N, typeof(region)}(size(X), osize, region)
        end

        @overlay WasmTarget.EXT_METHOD_TABLE function AbstractFFTs.plan_brfft(
                X::StridedArray{$Tc,N}, d::Integer, region;
                flags::Integer = FFTW.ESTIMATE, timelimit::Real = FFTW.NO_TIMELIMIT,
                num_threads::Union{Nothing, Integer} = nothing) where {N}
            local osize = AbstractFFTs.brfft_output_size(X, d, region)
            return WasmRealFFTPlan{$Tc, -1, N, typeof(region)}(size(X), osize, region)
        end
    end
end

end # module WasmTargetFFTWExt
