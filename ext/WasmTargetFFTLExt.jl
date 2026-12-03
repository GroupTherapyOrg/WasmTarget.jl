module WasmTargetFFTLExt

using Base.Experimental: @overlay
using FFTL
using FFTL: AbstractFFTs
using LinearAlgebra
using WasmTarget

# Type-stable directional wrapper over FFTL's pure-Julia generic.jl real FFT engine
# (FFTL.GLine + FFTL.GPlan) while FFTL.GRPlan stores `σ` as a runtime field.
struct WasmFFTLRealPlan{T<:AbstractFloat, N, S} <: AbstractFFTs.Plan{T}
    sz::NTuple{N, Int}
    d::Int
    region::Vector{Int}
    line::FFTL.GLine{T}
    rest::Union{Nothing, FFTL.GPlan{T, N}}
end

function _make_real_plan(::Type{T}, sz::NTuple{N,Int}, d::Int, region, ::Val{S}) where {T<:AbstractFloat, N, S}
    local reg = FFTL.realregion(region, N)
    isempty(reg) && throw(ArgumentError("a real transform needs at least one dimension"))
    local hsz = S < 0 ? Base.setindex(sz, FFTL.nhalf(sz[reg[1]]), reg[1]) : sz
    S > 0 && FFTL.nhalf(d) != sz[reg[1]] &&
        throw(DimensionMismatch("half spectrum of length $(sz[reg[1]]) does not fit length $d"))
    local rest = length(reg) > 1 ? FFTL.GPlan{T}(hsz, reg[2:end], S) : nothing
    return WasmFFTLRealPlan{T, N, S}(sz, d, reg, FFTL.GLine{T}(d, S), rest)
end

Base.size(p::WasmFFTLRealPlan) = p.sz
Base.ndims(::WasmFFTLRealPlan{T, N}) where {T, N} = N
AbstractFFTs.fftdims(p::WasmFFTLRealPlan) = Tuple(p.region)
AbstractFFTs.output_size(p::WasmFFTLRealPlan{T, N, S}) where {T, N, S} =
    Base.setindex(p.sz, S < 0 ? FFTL.nhalf(p.sz[p.region[1]]) : p.d, p.region[1])

function Base.:*(p::WasmFFTLRealPlan{T, N, -1}, x::AbstractArray{<:Real, N})::Array{Complex{T}, N} where {T, N}
    size(x) == p.sz || throw(DimensionMismatch("plan for size $(p.sz)"))
    local d1 = p.region[1]
    local n = p.d
    local h = FFTL.nhalf(n)
    local L = p.line
    local out = Vector{Complex{T}}(undef, n)
    local A = Array{Complex{T}, N}(x)
    FFTL.each_generic_line!(A, d1) do line
        FFTL.dft!(out, line, L)
        copyto!(line, out)
    end
    local Y = A[ntuple(i -> i == d1 ? (1:h) : (:), N)...]
    local r = p.rest
    return r === nothing ? Y : FFTL.apply_generic!(Y, r)
end

function Base.:*(p::WasmFFTLRealPlan{T, N, 1}, x::AbstractArray{<:Complex, N})::Array{T, N} where {T, N}
    size(x) == p.sz || throw(DimensionMismatch("plan for size $(p.sz)"))
    local d1 = p.region[1]
    local n = p.d
    local h = FFTL.nhalf(n)
    local L = p.line
    local out = Vector{Complex{T}}(undef, n)
    local full = Vector{Complex{T}}(undef, n)
    local Y = Array{Complex{T}, N}(x)
    local r = p.rest
    r === nothing || FFTL.apply_generic!(Y, r)
    local Rc = zeros(Complex{T}, AbstractFFTs.output_size(p))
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

LinearAlgebra.mul!(y::AbstractArray, p::WasmFFTLRealPlan, x::AbstractArray) = copyto!(y, p * x)

function AbstractFFTs.plan_inv(p::WasmFFTLRealPlan{T, N, -1}) where {T, N}
    local back = _make_real_plan(T, AbstractFFTs.output_size(p), p.d, p.region, Val(1))
    return AbstractFFTs.ScaledPlan(back, AbstractFFTs.normalization(T, p.sz, p.region))
end

function AbstractFFTs.plan_inv(p::WasmFFTLRealPlan{T, N, 1}) where {T, N}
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
        x::AbstractArray, region = 1:ndims(x);
        threads = nothing, num_threads = nothing, flags = nothing, timelimit = nothing, kw...)
    local T = FFTL.generic_float(FFTL.elreal(x)) ? FFTL.elreal(x) : FFTL.realtype(x)
    return _make_real_plan(T, size(x), size(x, first(region)), region, Val(-1))
end

@overlay WasmTarget.EXT_METHOD_TABLE function FFTL.plan_brfft(
        X::AbstractArray, d::Integer, region = 1:ndims(X);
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

end # module WasmTargetFFTLExt
