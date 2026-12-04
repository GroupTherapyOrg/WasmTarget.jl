module WasmTargetFFTLExt

using Base.Experimental: @overlay
using FFTL
using FFTL: AbstractFFTs
using LinearAlgebra
using WasmTarget

# Type-stable directional wrapper over FFTL's pure-Julia generic.jl real FFT engine
# (FFTL.GLine + FFTL.GPlan) while FFTL.GRPlan stores `σ` as a runtime field.
# `E` is `T` for forward rfft (`S == -1`) and `Complex{T}` for backward brfft (`S == 1`).
struct WasmFFTLRealPlan{E, T<:AbstractFloat, N, S, R} <: AbstractFFTs.Plan{E}
    sz::NTuple{N, Int}
    d::Int
    region::R
    line::FFTL.GLine{T}
    rest::Union{Nothing, FFTL.GPlan{T, N}}
end

function _canon_real_region(region::Integer, N::Int)::NTuple{1, Int}
    local r = Int(region)
    (1 <= r <= N) || throw(ArgumentError("dimension $r out of range 1:$N"))
    return (r,)
end

function _canon_real_region(region::NTuple{K, Integer}, N::Int)::NTuple{K, Int} where {K}
    K == 0 && throw(ArgumentError("a real transform needs at least one dimension"))
    local reg = map(Int, region)
    for i in 1:K
        local ri = reg[i]
        (1 <= ri <= N) || throw(ArgumentError("dimension $ri out of range 1:$N"))
        for j in 1:(i - 1)
            reg[j] == ri && throw(ArgumentError("duplicate dimension $ri in transform region"))
        end
    end
    return reg
end

function _canon_real_region(region, N::Int)::Vector{Int}
    local reg = FFTL.realregion(region, N)
    isempty(reg) && throw(ArgumentError("a real transform needs at least one dimension"))
    return reg
end

function _make_real_plan(::Type{T}, sz::NTuple{N,Int}, d::Union{Nothing, Int}, region, ::Val{S}) where {T<:AbstractFloat, N, S}
    local reg = _canon_real_region(region, N)
    local d_val::Int = d === nothing ? sz[reg[1]] : d
    d_val < 0 && throw(ArgumentError("real transform length must be non-negative, got $d_val"))
    local hsz = S < 0 ? Base.setindex(sz, FFTL.nhalf(sz[reg[1]]), reg[1]) : sz
    S > 0 && FFTL.nhalf(d_val) != sz[reg[1]] &&
        throw(DimensionMismatch("half spectrum of length $(sz[reg[1]]) does not fit length $d_val"))
    local rest = if reg isa Tuple
        length(reg) > 1 ? FFTL.GPlan{T}(hsz, Base.tail(reg), S) : nothing
    else
        length(reg) > 1 ? FFTL.GPlan{T}(hsz, reg[2:end], S) : nothing
    end
    local E = S < 0 ? T : Complex{T}
    return WasmFFTLRealPlan{E, T, N, S, typeof(reg)}(sz, d_val, reg, FFTL.GLine{T}(d_val, S), rest)
end

Base.size(p::WasmFFTLRealPlan) = p.sz
Base.ndims(::WasmFFTLRealPlan{E, T, N}) where {E, T, N} = N
AbstractFFTs.fftdims(p::WasmFFTLRealPlan) = p.region
AbstractFFTs.output_size(p::WasmFFTLRealPlan{E, T, N, S}) where {E, T, N, S} =
    Base.setindex(p.sz, S < 0 ? FFTL.nhalf(p.sz[p.region[1]]) : p.d, p.region[1])

function Base.:*(p::WasmFFTLRealPlan{T, T, N, -1}, x::AbstractArray{<:Real, N})::Array{Complex{T}, N} where {T, N}
    size(x) == p.sz || throw(DimensionMismatch("plan for size $(p.sz)"))
    local d1 = p.region[1]
    local n = p.d
    local h = FFTL.nhalf(n)
    local L = p.line
    local out = Vector{Complex{T}}(undef, n)
    local A = Array{Complex{T}, N}(x)
    if n > 0
        FFTL.each_generic_line!(A, d1) do line
            FFTL.dft!(out, line, L)
            copyto!(line, out)
        end
    end
    local Y = A[ntuple(i -> i == d1 ? (1:h) : (:), N)...]
    local r = p.rest
    return r === nothing ? Y : FFTL.apply_generic!(Y, r)
end

function Base.:*(p::WasmFFTLRealPlan{Complex{T}, T, N, 1}, x::AbstractArray{<:Complex, N})::Array{T, N} where {T, N}
    size(x) == p.sz || throw(DimensionMismatch("plan for size $(p.sz)"))
    local d1 = p.region[1]
    local n = p.d
    local osz = AbstractFFTs.output_size(p)
    n == 0 && return Array{T, N}(undef, osz)
    local h = FFTL.nhalf(n)
    local L = p.line
    local out = Vector{Complex{T}}(undef, n)
    local full = Vector{Complex{T}}(undef, n)
    local Y = Array{Complex{T}, N}(x)
    local r = p.rest
    r === nothing || FFTL.apply_generic!(Y, r)
    local Rc = zeros(Complex{T}, osz)
    Rc[ntuple(i -> i == d1 ? (1:h) : (:), N)...] = Y
    FFTL.each_generic_line!(Rc, d1) do line
        full[1] = Complex{T}(real(line[1]))
        for k in 1:(n - 1)
            full[k + 1] = k < h ? line[k + 1] : conj(line[n - k + 1])
        end
        iseven(n) && (full[n ÷ 2 + 1] = Complex{T}(real(line[n ÷ 2 + 1])))
        FFTL.dft!(out, full, L)
        copyto!(line, out)
    end
    return real.(Rc)
end

function LinearAlgebra.mul!(y::AbstractArray, p::WasmFFTLRealPlan, x::AbstractArray)
    local osz = AbstractFFTs.output_size(p)
    size(y) == osz || throw(DimensionMismatch("output array has size $(size(y)), expected $osz"))
    return copyto!(y, p * x)
end

function AbstractFFTs.plan_inv(p::WasmFFTLRealPlan{T, T, N, -1}) where {T, N}
    local back = _make_real_plan(T, AbstractFFTs.output_size(p), p.d, p.region, Val(1))
    return AbstractFFTs.ScaledPlan(back, AbstractFFTs.normalization(T, p.sz, p.region))
end

function AbstractFFTs.plan_inv(p::WasmFFTLRealPlan{Complex{T}, T, N, 1}) where {T, N}
    local osz = AbstractFFTs.output_size(p)
    local fwd = _make_real_plan(T, osz, p.d, p.region, Val(-1))
    return AbstractFFTs.ScaledPlan(fwd, AbstractFFTs.normalization(T, osz, p.region))
end

Base.inv(p::WasmFFTLRealPlan) = AbstractFFTs.plan_inv(p)

# Route FFTL's five plan constructors to its pure-Julia generic.jl engine in WasmGC
# (zero SIMD.jl / llvmcall / Ptr / Threads) and bypass AbstractFFTs._pinv_type on inv.
# Avoid allocating a dynamic Tuple{Vararg{Int}} slice `sz[1:d-1]` / `sz[d+1:end]` inside
# `FFTL.each_generic_line!`, which produces an unresolved `prod(::Tuple{Vararg{Int}}; init=1)` call.
@overlay WasmTarget.EXT_METHOD_TABLE function FFTL.each_generic_line!(f!::F, A::AbstractArray, d::Int) where {F}
    local sz = size(A)
    local n = sz[d]
    local S = 1
    for k in 1:(d - 1)
        S *= sz[k]
    end
    local outer = 1
    for k in (d + 1):length(sz)
        outer *= sz[k]
    end
    local line = Vector{eltype(A)}(undef, n)
    local v = vec(A)
    for o in 0:(outer - 1), i in 0:(S - 1)
        local base = i + S * n * o
        for j in 0:(n - 1)
            line[j + 1] = v[base + S * j + 1]
        end
        f!(line)
        for j in 0:(n - 1)
            v[base + S * j + 1] = line[j + 1]
        end
    end
    return A
end

@overlay WasmTarget.EXT_METHOD_TABLE Base.inv(p::FFTL.GPlan) = AbstractFFTs.plan_inv(p)
@overlay WasmTarget.EXT_METHOD_TABLE Base.inv(p::FFTL.GR2RPlan) = AbstractFFTs.plan_inv(p)
@overlay WasmTarget.EXT_METHOD_TABLE Base.inv(p::FFTL.InplacePlan) = AbstractFFTs.plan_inv(p)
@overlay WasmTarget.EXT_METHOD_TABLE Base.inv(p::FFTL.ComplexR2RPlan) = AbstractFFTs.plan_inv(p)
@overlay WasmTarget.EXT_METHOD_TABLE Base.inv(p::FFTL.OrthoDCTPlan) = AbstractFFTs.plan_inv(p)

@overlay WasmTarget.EXT_METHOD_TABLE function FFTL.complex_r2r_plan(x::AbstractArray, kinds, region; kw...)
    local T = FFTL.generic_float(FFTL.elreal(x)) ? FFTL.elreal(x) : FFTL.realtype(x)
    return FFTL.ComplexR2RPlan(FFTL.GR2RPlan{T}(size(x), kinds, region), size(x), region, false)
end

@overlay WasmTarget.EXT_METHOD_TABLE function FFTL.plan_fft(
        x::AbstractArray, region = 1:ndims(x);
        threads = nothing, num_threads = nothing, flags = nothing, timelimit = nothing, kw...)
    local T = FFTL.generic_float(FFTL.elreal(x)) ? FFTL.elreal(x) : FFTL.plan_type(x)
    return FFTL.GPlan{T}(size(x), region, -1)
end

@overlay WasmTarget.EXT_METHOD_TABLE function FFTL.plan_bfft(
        x::AbstractArray, region = 1:ndims(x);
        threads = nothing, num_threads = nothing, flags = nothing, timelimit = nothing, kw...)
    local T = FFTL.generic_float(FFTL.elreal(x)) ? FFTL.elreal(x) : FFTL.plan_type(x)
    return FFTL.GPlan{T}(size(x), region, 1)
end

@overlay WasmTarget.EXT_METHOD_TABLE function FFTL.plan_rfft(
        x::AbstractArray, region = ntuple(identity, Val(ndims(x)));
        threads = nothing, num_threads = nothing, flags = nothing, timelimit = nothing, kw...)
    local T = FFTL.generic_float(FFTL.elreal(x)) ? FFTL.elreal(x) : FFTL.realtype(x)
    return _make_real_plan(T, size(x), nothing, region, Val(-1))
end

@overlay WasmTarget.EXT_METHOD_TABLE function FFTL.plan_brfft(
        X::AbstractArray, d::Integer, region = ntuple(identity, Val(ndims(X)));
        threads = nothing, num_threads = nothing, flags = nothing, timelimit = nothing, kw...)
    local T = FFTL.generic_float(FFTL.elreal(X)) ? FFTL.elreal(X) : FFTL.realtype(X)
    return _make_real_plan(T, size(X), Int(d), region, Val(1))
end

@overlay WasmTarget.EXT_METHOD_TABLE function FFTL.plan_r2r(
        x::AbstractArray, kinds, region = 1:ndims(x);
        threads = nothing, num_threads = nothing, flags = nothing, timelimit = nothing, kw...)
    eltype(x) <: Complex && return FFTL.complex_r2r_plan(x, kinds, region; threads = 1, kw...)
    local T = FFTL.generic_float(FFTL.elreal(x)) ? FFTL.elreal(x) : FFTL.realtype(x)
    return FFTL.GR2RPlan{T}(size(x), kinds, region)
end

function _wt_scale_first_slice!(y::AbstractArray{T,N}, d::Int, factor::R, divide::Bool) where {T,N,R}
    1 <= d <= N || throw(ArgumentError("dimension d = $d out of range 1:$N"))
    ax = axes(y)
    isempty(ax[d]) && throw(BoundsError(y, ntuple(k -> k == d ? first(ax[d]) : Colon(), N)))
    if y isa Array
        sz = size(y)
        inner = 1
        for k in 1:(d - 1)
            inner *= sz[k]
        end
        outer = 1
        for k in (d + 1):N
            outer *= sz[k]
        end
        step = inner * sz[d]
        for o in 0:(outer - 1)
            base = o * step
            for i in 1:inner
                @inbounds y[base + i] = divide ? (y[base + i] / factor) : (y[base + i] * factor)
            end
        end
    else
        first_d = first(ax[d])
        slice_axes = ntuple(k -> k == d ? (first_d:first_d) : ax[k], N)
        for I in CartesianIndices(slice_axes)
            @inbounds y[I] = divide ? (y[I] / factor) : (y[I] * factor)
        end
    end
    return y
end

@overlay WasmTarget.EXT_METHOD_TABLE function Base.:*(q::FFTL.OrthoDCTPlan{T}, x::AbstractArray) where {T}
    R = real(T)
    s2 = sqrt(R(2))
    if q.inverse
        y = copyto!(similar(x, T), x)
        for d in q.region
            _wt_scale_first_slice!(y, Int(d), s2, false)
            y ./= sqrt(R(2 * size(y, d)))
        end
        return q.p * y
    else
        y = q.p * x
        for d in q.region
            y ./= sqrt(R(2 * size(y, d)))
            _wt_scale_first_slice!(y, Int(d), s2, true)
        end
        return y
    end
end

end # module WasmTargetFFTLExt
