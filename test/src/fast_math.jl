# `@fastmath`: whole powers, which Julia gives to LLVM's powi (src/patch/floatfuncs.jl), with known and run-time exponents, below zero, of every
# size; and signs and comparisons (src/intrinsics.jl)
module FastMathTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Powers
a1(n::Int64) = (x = 1.1 + n / 7; string(@fastmath(x^2), " ", @fastmath(x^3), " ", @fastmath(x^7), " ", @fastmath(x^-2)))
a2(n::Int64) = string([@fastmath((0.3k + 1.0)^(k - 2n)) for k in 1:9])
a3(n::Int64) = (x = 1.1f0 + n; string(@fastmath(x^2), " ", @fastmath(x^5), " ", @fastmath(x^Int32(-n))))
# the same, short of the last digits, which each system's own powi decides
c2(n::Int64) = string([round(@fastmath((0.3k + 1.0)^(k - 2n)); sigdigits = 12) for k in 1:9])
c3(n::Int64) = (x = 1.1f0 + n; string([round(Float64(y); sigdigits = 5) for y in (@fastmath(x^2), @fastmath(x^5), @fastmath(x^Int32(-n)))]))
a4(n::Int64) = string(@fastmath((-1.5)^n), " ", @fastmath(0.0^-n), " ", @fastmath(Inf^n), " ", @fastmath(2.0^(1020 + n)), " ", @fastmath(2.5^0))
a5(n::Int64) = (x = Float16(1.5) + Float16(n); string(@fastmath(x^2), " ", @fastmath(x^3)))
signs(x, y) = @fastmath string(-x, " ", x < y, " ", x <= y, " ", x == y, " ", x != y, " ", x > y, " ", abs(x - y), " ", max(x, y), " ", min(x, y))
b1(n::Int64) = string(signs(1.5, Float64(n)), " | ", signs(-0.0, 0.0), " | ", signs(2.0f0, Float32(n)))
b2(n::Int64) = @fastmath string(-Float16(n), " ", Float16(n) < Float16(2), " ", Float16(n) == Float16(2))
b3(n::Int64) = (s = 0.0; @fastmath for i in 1:20; x = sin(i / n); s += x < 0 ? -x : x; end; string(s))
@fastmath a6(n::Int64) = string(sum(abs(i - n / 3)^3 for i in 1:20))
end

@testset "@fastmath answers as native Julia" begin
    # (native Julia on Windows takes llvm.powi to other last digits than on Linux and macOS, whose answers the module gives)
    texts_match(Powers; inputs = 1:3, except = Sys.iswindows() ? (:a2, :a3) : ())
end

end # module
