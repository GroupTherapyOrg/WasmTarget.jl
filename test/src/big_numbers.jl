# BigInt, Rational{BigInt} and BigFloat answer as native Julia: Base's own methods over GMP and MPFR themselves, or Julia ports of
# GMP's one-pass functions (src/julia/runtime/gmp.jl, mpfr.jl, libgmp_libmpfr.jl).
module BigNumbersTest
using Test, WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Texts
using Printf
function b1(n::Int)
    a = big(n); s = string(a + 1, " ", a - 100, " ", a * a, " ", -a, " ", a * 3, " ", 5 - a); s
end
function b2(n::Int)
    f = factorial(big(n)); string(f, " ", ndigits(f), " ", f ÷ 12345, " ", f % 1000003, " ", mod(-f, 97), " ", fld(-f, 7), " ", cld(f + 1, 7))
end
function b3(n::Int)
    a, b = big(1), big(1); for _ in 1:n; a, b = b, a + b; end; string(a, " ", gcd(a, b), " ", lcm(a, big(360)), " ", isqrt(a))
end
function b4(n::Int)
    x = big(3)^(n * 40); y = big(7)^(n * 30); z = x * y; string(z == y * x, " ", hash(z) == hash(y * x), " ", sizeof(z) > 0, " ", divrem(z, x)[1] == y, " ", z >> 1000, " ", (big(1) << 200) + n)
end
function b5(n::Int)
    x = big(n)^3 - 5; string(x & 255, " ", x | 1024, " ", xor(x, big(77)), " ", ~x, " ", count_ones(x), " ", trailing_zeros(x), " ", iseven(x), " ", powermod(x, 65537, big(10)^30), " ", gcdx(x, big(1234567)), " ", invmod(big(3), big(n * 3 + 1)))
end
function b6(n::Int)
    r = big(n) // 6 + big(1) // 3; string(r, " ", r^5, " ", numerator(r * 7 // 9), " ", inv(r), " ", r < 100, " ", r == big(n) // 6, " ", Float64(r), " ", sum(1 // big(k) for k in 1:20))
end
b7(n::Int) = string(parse(BigInt, "123456789012345678901234567890") * n, " ", big"999999999999999999999999" + n, " ", tryparse(BigInt, "12x"), " ", string(big(n)^20, base = 16), " ", digits(big(n)^4)[1:3], " ", BigInt(2.0^80), " ", Float64(big(n)^30), " ", Int(big(n)), " ", big(n) < 3.5, " ", big(n) == n)
b8(n::Int) = string(try Int(big(2)^70) catch e; sprint(showerror, e) end, " | ", try div(big(1), big(0)) catch e; sprint(showerror, e) end, " | ", try big(2)^(big(2)^70) catch e; sprint(showerror, e) end, " | ", try parse(BigInt, "") catch e; sprint(showerror, e) end, " | ", repr([big(1), big(n)]), " ", prod(big.(1:n)), " ", binomial(big(n + 60), 30), " ", minimum([big(5), big(n)]))
function f1(n::Int)
    x = big(n) / 3.0; string(BigFloat(n) / 3, " ", x, " ", sqrt(BigFloat(n)), " ", BigFloat(2)^100, " ", BigFloat("0.1"), " ", big"1.5" * n)
end
f2(n::Int) = string(BigFloat(pi), " ", exp(BigFloat(1)), " ", log(BigFloat(n)), " ", sin(BigFloat(n)), " ", cos(BigFloat(n)), " ", atan(BigFloat(1), BigFloat(n)), " ", sinh(BigFloat(1)), " ", cbrt(BigFloat(n)))
f3(n::Int) = setprecision(BigFloat, 512) do; x = BigFloat(n); string(precision(x), " ", sqrt(x), " ", hypot(x, x), " ", eps(BigFloat), " ", nextfloat(x), " ", prevfloat(x)); end
function f4(n::Int)
    x = BigFloat(n) / 7; string(floor(x), " ", round(x; digits = 5), " ", trunc(Int, x), " ", ceil(BigInt, x), " ", modf(x), " ", frexp(x), " ", x < 3, " ", x == x, " ", isnan(x), " ", Float64(x), " ", Float32(x), " ", rem(x, 1), " ", BigInt(floor(x * 10^20)), " ", exponent(x), " ", significand(x), " ", ldexp(x, 5))
end
function f5(n::Int)
    x = BigFloat(n); s = zero(x); for k in 1:50; s += 1 / x^k; end; string(s, " ", sincos(x), " ", sum([x, x / 3, 1 / x]), " ", x - 1.5, " ", 2 - x, " ", 3 * x, " ", x / 4, " ", big(3) * x, " ", fma(x, x, x), " ", max(x, 2), " ", BigFloat(1 // 3), " ", typemax(BigFloat), " ", -BigFloat(0), " ", BigFloat(NaN))
end
f6(n::Int) = string(parse(BigFloat, "1e-400"), " ", tryparse(BigFloat, "zz"), " ", repr(BigFloat(n) / 3), " ", [BigFloat(1) / n, BigFloat(2)], " ", hash(BigFloat(n)) == hash(n), " ", rationalize(BigInt, BigFloat(n) / 8), " ", BigFloat(n)^big(3), " ", BigFloat(n)^0.5, " ", log2(BigFloat(8)), " ", sind(BigFloat(30)), " ", setrounding(() -> string(BigFloat(1) / 3), BigFloat, RoundUp), " ", complex(BigFloat(n), 1)^2)
f7(n::Int) = string(BigFloat(2.1), " ", convert(BigFloat, 1 // n), " ", factorial(big(20)) / BigFloat(3), " ", try sqrt(BigFloat(-n)) catch e; sprint(showerror, e) end, " ", try Int(BigFloat(1.5)) catch e; sprint(showerror, e) end, " ", BigFloat(n) in 1:10, " ", collect(BigFloat(0):BigFloat(1) / 4:1), " ", big(2.0)^-3, " ", BigFloat(n) ÷ 3)
f8(n::Int) = string(@sprintf("%.40f", BigFloat(n) / 3), " ", @sprintf("%10.3e|%g", BigFloat(n)^50, BigFloat(n) / 7), " ", @sprintf("%d", big(n)^30))
b10(n::Int) = try string(isqrt(big(-n))) catch e; sprint(showerror, e) end
b9(n::Int) = (e(f) = try string(f()) catch x; sprint(showerror, x) end; join(String[e(() -> powermod(big(2), -1, big(n - 1))), e(() -> powermod(big(3), -1, big(n * 7))), e(() -> invmod(big(2), big(n - 5))), e(() -> powermod(big(2), 3, big(n - 5))), e(() -> mod(big(3), big(n - 5))), e(() -> fld(big(3), big(n - 5))), e(() -> cld(big(-3), big(n - 5))), e(() -> divrem(big(-3), big(n - 5))), e(() -> rem(big(-3), big(n - 5))), e(() -> big(n) // 0), e(() -> (big(3) // 2) / (n - 5)), e(() -> big(0) // big(n - 5)), e(() -> divrem(big(-17), big(n))), e(() -> fldmod(big(-17), big(n)))], " | "))
# the C functions a package's reader of numbers calls beside those Base does (Parsers.jl's, JSON.jl's)
function c1(n::Int)
    x, text, stop = BigFloat(), "$n.25e3 rest", Ref{Ptr{UInt8}}()
    GC.@preserve text begin
        way = ccall((:mpfr_strtofr, Base.MPFR.libmpfr), Int32, (Ref{BigFloat}, Cstring, Ptr{Ptr{UInt8}}, Int32, Base.MPFR.MPFRRoundingMode), x, text, stop, 10, Base.MPFR.MPFRRoundNearest)
        return string(x, " ", way, " ", stop[] - pointer(text))
    end
end
function c4(n::Int)     # one of one limb that no power makes longer
    big(-1)^UInt64(10_000_000_000 + n) == big(-1)^n && big(1)^typemax(UInt64) == 1 ? string(big(-n)^UInt64(3), big(-1)^UInt64(0)) : "wrong"
end
function c2(n::Int)
    digits, limbs = UInt8[mod(k * n, 10) for k in 1:60], zeros(Base.GMP.Limb, 5)
    held = ccall((:__gmpn_set_str, Base.GMP.libgmp), Clong, (Ptr{Base.GMP.Limb}, Ptr{UInt8}, Csize_t, Cint), limbs, digits, length(digits), 10)
    return string(held, " ", limbs)
end
function c3(n::Int)
    bytes = Memory{UInt8}(undef, n); bytes .= 0x61:(0x60 + n % UInt8)
    return string(ccall(:jl_genericmemory_to_string, Ref{String}, (Any, Int), bytes, n - 1), ccall(:jl_genericmemory_to_string, Ref{String}, (Any, Int), bytes, 0))
end
# the exponents Julia gives MPFR when it starts, the widest it has
function f10(n::Int)
    x = ldexp(BigFloat(n), 1 << 40)
    return string(Base.MPFR.get_emin(), " ", Base.MPFR.get_emax(), " ", exponent(floatmin(BigFloat)), " ", exponent(floatmax(BigFloat)), " ", exponent(x), " ", isfinite(x * x), " ",
        exponent(exp(BigFloat(10)^9 * n)), " ", ldexp(x, -(1 << 40)), " ", ldexp(big"1.0", typemax(Int)), " ", iszero(ldexp(big"1.0", typemin(Int))))
end
# numbers of so many bits that the C libraries' memory for them is freed after each call, once both results are read
f9(n::Int64) = setprecision(BigFloat, 4_300_000) do
    x = BigFloat(n) + 0.5
    f, i = modf(x)
    s, c = sincos(BigFloat(0))
    return string(Float64(f), " ", Float64(i), " ", Float64(s), " ", Float64(c), " ", Float64(parse(BigFloat, "1.25")))
end
end

@testset "big numbers answer as native Julia" begin
    # Julia on Windows holds a BigFloat's exponent in 32 bits, the module's MPFR in 64: a program with one is refused there
    # (b10: GMP raises SIGFPE for the root of a negative number, which Julia on Windows calls "Unexpected FPE Error 0x8C", signals-win.c:73)
    local floats = Sys.iswindows() ? (:b6, :f1, :f2, :f3, :f4, :f5, :f6, :f7, :f8, :f9, :f10, :c1) : ()
    texts_match(Texts; inputs = (5, 7), except = Sys.iswindows() ? (:b10, floats...) : ())
    for name in floats
        @test_throws "BigFloat cannot be compiled by Julia on Windows" WasmTarget.compile(getfield(Texts, name), (Int64,))
    end
end

end # module
