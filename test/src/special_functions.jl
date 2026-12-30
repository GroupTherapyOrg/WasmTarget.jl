# The special functions SpecialFunctions.jl calls: openlibm and openspecfun compiled for wasm32 (dev/clib/special.sh), and MPFR's own
# for a BigFloat. openlibm and MPFR against native Julia's; Julia ships no openspecfun, so its functions against MPFR's.
module SpecialFunctionsTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Openlibm
r(x) = string(round(x; sigdigits = 12))
m1(n::Int64) = r(ccall((:erf, "libopenlibm"), Float64, (Float64,), n / 4))
m2(n::Int64) = r(ccall((:erfc, "libopenlibm"), Float64, (Float64,), n / 4))
m3(n::Int64) = r(ccall((:tgamma, "libopenlibm"), Float64, (Float64,), n + 0.5))
m4(n::Int64) = r(ccall((:j0, "libopenlibm"), Float64, (Float64,), n + 0.5))
m5(n::Int64) = r(ccall((:erff, "libopenlibm"), Float32, (Float32,), n / 4f0) ÷ 1f-5)
m6(n::Int64) = (s = Ref{Int32}(0); y = ccall((:lgamma_r, "libopenlibm"), Float64, (Float64, Ref{Int32}), -n - 0.5, s); string(r(y), " ", s[]))
end

module Mpfr
using Base.MPFR: libmpfr, MPFRRoundingMode, ROUNDING_MODE
g1(n::Int64) = (z = BigFloat(); ccall((:mpfr_gamma, libmpfr), Int32, (Ref{BigFloat}, Ref{BigFloat}, MPFRRoundingMode), z, big(n) + 0.25, ROUNDING_MODE[]); string(z))
g2(n::Int64) = (z = BigFloat(); ccall((:mpfr_zeta, libmpfr), Int32, (Ref{BigFloat}, Ref{BigFloat}, MPFRRoundingMode), z, big(n) + 0.25, ROUNDING_MODE[]); string(z))
g3(n::Int64) = (z = BigFloat(); ccall((:mpfr_jn, libmpfr), Int32, (Ref{BigFloat}, Clong, Ref{BigFloat}, MPFRRoundingMode), z, n, big"1.25", ROUNDING_MODE[]); string(z))
g4(n::Int64) = (z = BigFloat(); s = Ref{Int32}(0); ccall((:mpfr_lgamma, libmpfr), Int32, (Ref{BigFloat}, Ref{Int32}, Ref{BigFloat}, MPFRRoundingMode), z, s, -big(n) - 0.25, ROUNDING_MODE[]); string(z, " ", s[]))
end

# whether each answer is within a trillionth of MPFR's, in the module alone
module Openspecfun
using Base.MPFR: libmpfr, MPFRRoundingMode, ROUNDING_MODE
near(x, y) = abs(x - Float64(y)) <= 1e-12 * abs(Float64(y))
s1(n::Int64) = (z = BigFloat(); ccall((:mpfr_erfc, libmpfr), Int32, (Ref{BigFloat}, Ref{BigFloat}, MPFRRoundingMode), z, big(n) / 4, ROUNDING_MODE[]);
    near(ccall((:Faddeeva_erfcx_re, "libopenspecfun"), Float64, (Float64,), n / 4), z * exp(big(n)^2 / 16)))
# a complex number is passed and given back
s2(n::Int64) = (z = ccall((:Faddeeva_erfcx, "libopenspecfun"), ComplexF64, (ComplexF64, Float64), complex(n / 4, 0.0), 0.0);
    imag(z) == 0 && near(real(z), ccall((:Faddeeva_erfcx_re, "libopenspecfun"), Float64, (Float64,), n / 4)))
# AMOS, Fortran's: every operand by its address
function s3(n::Int64)
    re, im, nz, err = Ref(0.0), Ref(0.0), Ref{Int32}(0), Ref{Int32}(0)
    ccall((:zbesj_, "libopenspecfun"), Cvoid, (Ref{Float64}, Ref{Float64}, Ref{Float64}, Ref{Int32}, Ref{Int32}, Ref{Float64}, Ref{Float64}, Ref{Int32}, Ref{Int32}),
        1.25, 0.0, Float64(n), 1, 1, re, im, nz, err)
    z = BigFloat()
    ccall((:mpfr_jn, libmpfr), Int32, (Ref{BigFloat}, Clong, Ref{BigFloat}, MPFRRoundingMode), z, n, big"1.25", ROUNDING_MODE[])
    return err[] == 0 && near(re[], z)
end
end

@testset "openlibm's special functions, as native Julia" begin
    texts_match(Openlibm)
end
# a BigFloat is refused on Windows (test/src/big_numbers.jl)
Sys.iswindows() || @testset "MPFR's special functions, as native Julia" begin
    texts_match(Mpfr)
end
Sys.iswindows() || @testset "openspecfun's functions, as MPFR's" begin
    local cases = Main.WTChild.RunCase[]
    for name in (:s1, :s2, :s3)
        local (plain, optimized) = Main.WTVerdict._modules(W.compile, getfield(Openspecfun, name), (Int64(1),))
        for n in (1, 3)
            push!(cases, Main.WTChild.RunCase("$name($n)", plain, (Int64(n),), Main.WTChild.native_answer(Returns(true), (Int64(n),)); optimized))
        end
    end
    for r in Main.WTChild.run_cases(cases)
        @test r.ok || (@info r.label r.why; false)
    end
end

end # module
