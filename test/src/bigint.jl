# BigInt over libgmp's ported mpz functions (src/julia/runtime/gmp.jl, GMP 6.3.0's mpz_init2, mpz_mul_si, mpz_cmp_si,
# mpz_scan1 through a Ptr{BigInt}, its limbs a Memory{Limb}), BigInt's finalizer registration (cglobal((:__gmpz_clear,
# libgmp)) the port's address, jl_get_ptls_states and jl_gc_add_ptr_finalizer, src/julia/runtime/rtutils.jl), and a BigInt
# constant as Julia's image writer writes it (src/julia/classes.jl bigint_constant_field, julia/src/staticdata.c:1728:
# nw = max(1, |size|) limbs copied into constant data, `d` relocated to them). Each function against native Julia, whose
# answers native libgmp gives: products past one limb and past Float64's range, zero and negative factors, Float64's
# round-to-nearest-even at a tie and just past it, trailing zeros, scan1 from every kind of starting bit on positive and
# negative values, a product written into its own factor (mpz_mul_si's prod == mult, its reallocation keeping the limbs),
# and the corpus's dart_number/separators_bigint itself.
module BigIntTest

using Test
using WasmTarget

include(joinpath(@__DIR__, "..", "codegen_helpers.jl"))

module BigIntCases
# the largest finite Float64 written as an integer literal, a BigInt constant of 16 limbs (the corpus's separators_bigint)
const MAXF = 179769313486231570814527423731704356798070567525844996598917476803157260780028538760589558632766878171540458953514382464234321326889464182768467546703537516986049910576551282076245490090389328944075868508455133942304583236903222948165808559332123348274797826204144723168738177180919299881250404026184124858368
max_double(n::Int64) = Float64(MAXF * n)
# two limbs: 2^117 + 2^64 is a tie between two Float64s (their spacing at 2^117 is 2^65), rounded to the even one;
# one more is past the tie and rounds up
tie(n::Int64) = Float64(big"166153499473114502559719956244594688" * n)
past_tie(n::Int64) = Float64(big"166153499473114502559719956244594689" * n)
# a negative constant, and zero, each times n
negative(n::Int64) = Float64(big"-123456789012345678901234567890123456789" * n)
zero_product(n::Int64) = Float64(big"0" * n)
# a constant read directly, no product: its relocated limbs
direct(n::Int64) = n > 0 ? Float64(big"340282366920938463463374607431768211457") : Float64(big"-18446744073709551617")
# the limbs Base reads through d: the second limb of a constant and of a product
second_limb(n::Int64) = Int64(unsafe_load((big"36893488147419103233" * n).d, 2) % Int64)
# mpz_cmp_si: each sign of the product against small values
compare(n::Int64) = cmp(big"18446744073709551616" * n, 0) * 100 + cmp(big"7" * n, 21) * 10 + Int64(big"5" * n == -10)
# mpz_scan1 from bit 0 (trailing_zeros) and from bits inside, at and past the limbs, on both signs
trailing(n::Int64) = trailing_zeros(big"1180591620717411303424" * n)
function scan(n::Int64)::Int64
    local x = big"340282366920938463463374607431768211456" * n   # 2^128 * n
    local y = big"340282366920938463481821351505477763072" * n   # (2^128 + 2^64) * n
    local s = 0
    for b in (0, 3, 64, 65, 127, 128, 129, 191, 192, 300)
        s = 31 * s + Base.GMP.MPZ.scan1(x, b) + 7 * Base.GMP.MPZ.scan1(y, b)
    end
    return s
end
# mpz_mul_si into its own factor: prod == mult, grown past its limbs by the reallocation
function in_place(n::Int64)::Float64
    local y = big"18446744073709551615" * n
    Base.GMP.MPZ.mul_si!(y, n)
    Base.GMP.MPZ.mul_si!(y, -3)
    return Float64(y)
end
function llp64_mpz(n::Int64)
    a = Base.GMP.MPZ.set_si(n % Clong)
    b = Base.GMP.MPZ.realloc2(128)
    Base.GMP.MPZ.set_si!(b, (n * 3 + 7) % Clong)
    c = Base.GMP.MPZ.mul(big"18446744073709551617", a)
    d = Base.GMP.MPZ.mul(c, big"340282366920938463463374607431768211457")
    e = Base.GMP.MPZ.set_si(n % Clong)
    Base.GMP.MPZ.mul!(e, e, e)
    return Int64(cmp(c, d)) * 100 + Int64(cmp(a, b)) * 10 + Int64(cmp(e, Base.GMP.MPZ.set_si((n * n) % Clong))) + Int64(Float64(d) > 0)
end
end

const B = BigIntCases

if Clong === Int64
@testset "BigInt over the ported mpz functions and BigInt constants, against native" begin
    for (name, f, xs) in (("max_double", B.max_double, [1, -1, 0, 2]), ("tie", B.tie, [1, -1, 3]),
                          ("past_tie", B.past_tie, [1, -1, 5]), ("negative", B.negative, [1, -7, 0, 1 << 40]),
                          ("zero_product", B.zero_product, [1, -5]), ("direct", B.direct, [1, -1]),
                          ("second_limb", B.second_limb, [1, 3, -2]), ("compare", B.compare, [1, -1, 0, 3, -2]),
                          ("trailing", B.trailing, [1, -1, 6, -40, typemin(Int64)]), ("scan", B.scan, [1, -1, 3, -6]),
                          ("in_place", B.in_place, [1, -1, 1 << 62, typemin(Int64)]))
        queue_native!(name, W.compile(f, (Int64,)), f, [(x,) for x in xs])
    end
end
end

@testset "BigInt mpz_mul, mpz_cmp, mpz_set_si, mpz_realloc2 (portable across LP64 and LLP64)" begin
    queue_native!("llp64_mpz", W.compile(B.llp64_mpz, (Int64,)), B.llp64_mpz, [(x,) for x in Int64[-100, -1, 0, 1, 7, 10000]])
end

@testset "the third oracle: every module queued above answers as native Julia" begin
    for r in WTChild.run_cases(NATIVE_RUNS)
        r.ok || println(r.label, ": ", r.why)
        @test r.ok
    end
end

end
