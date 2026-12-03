module WasmTargetFFTWFFTLExt

using Base.Experimental: @overlay
using AbstractFFTs
using FFTW
using FFTL
using WasmTarget

const _FFTWComplex = Union{ComplexF32, ComplexF64}

# When both FFTW (e.g. via ImageFiltering) and FFTL are loaded, redirect FFTW's
# StridedArray{Float32/Float64} plan methods in EXT_METHOD_TABLE to FFTL (which
# WasmTargetFFTLExt routes to FFTL's pure-Julia generic.jl backend, zero FFTW_jll).
@overlay WasmTarget.EXT_METHOD_TABLE function AbstractFFTs.plan_fft(
        X::StridedArray{T,N}, region;
        flags::Integer = FFTW.ESTIMATE, timelimit::Real = FFTW.NO_TIMELIMIT,
        num_threads::Union{Nothing, Integer} = nothing) where {T<:_FFTWComplex, N}
    return FFTL.plan_fft(X, region)
end

@overlay WasmTarget.EXT_METHOD_TABLE function AbstractFFTs.plan_bfft(
        X::StridedArray{T,N}, region;
        flags::Integer = FFTW.ESTIMATE, timelimit::Real = FFTW.NO_TIMELIMIT,
        num_threads::Union{Nothing, Integer} = nothing) where {T<:_FFTWComplex, N}
    return FFTL.plan_bfft(X, region)
end

@overlay WasmTarget.EXT_METHOD_TABLE function AbstractFFTs.plan_fft!(
        X::StridedArray{T,N}, region;
        flags::Integer = FFTW.ESTIMATE, timelimit::Real = FFTW.NO_TIMELIMIT,
        num_threads::Union{Nothing, Integer} = nothing) where {T<:_FFTWComplex, N}
    return FFTL.plan_fft!(X, region)
end

@overlay WasmTarget.EXT_METHOD_TABLE function AbstractFFTs.plan_bfft!(
        X::StridedArray{T,N}, region;
        flags::Integer = FFTW.ESTIMATE, timelimit::Real = FFTW.NO_TIMELIMIT,
        num_threads::Union{Nothing, Integer} = nothing) where {T<:_FFTWComplex, N}
    return FFTL.plan_bfft!(X, region)
end

for (Tr, Tc) in ((:Float32, :(Complex{Float32})), (:Float64, :(Complex{Float64})))
    @eval begin
        @overlay WasmTarget.EXT_METHOD_TABLE function AbstractFFTs.plan_rfft(
                X::StridedArray{$Tr,N}, region;
                flags::Integer = FFTW.ESTIMATE, timelimit::Real = FFTW.NO_TIMELIMIT,
                num_threads::Union{Nothing, Integer} = nothing) where {N}
            return FFTL.plan_rfft(X, region)
        end

        @overlay WasmTarget.EXT_METHOD_TABLE function AbstractFFTs.plan_brfft(
                X::StridedArray{$Tc,N}, d::Integer, region;
                flags::Integer = FFTW.ESTIMATE, timelimit::Real = FFTW.NO_TIMELIMIT,
                num_threads::Union{Nothing, Integer} = nothing) where {N}
            return FFTL.plan_brfft(X, d, region)
        end
    end
end

for (fftw_f, fftl_f) in (
    (:plan_dct, :plan_dct),
    (:plan_dct!, :plan_dct!),
    (:plan_idct, :plan_idct),
    (:plan_idct!, :plan_idct!),
)
    @eval @overlay WasmTarget.EXT_METHOD_TABLE function FFTW.$fftw_f(
            X::StridedArray{T}, region; kws...) where {T<:FFTW.fftwNumber}
        return FFTL.$fftl_f(X, region)
    end
end

end # module WasmTargetFFTWFFTLExt
