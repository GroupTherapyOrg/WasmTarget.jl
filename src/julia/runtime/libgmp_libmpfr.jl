# Written by dev/clib/ports.jl from Base's own foreign calls: the ports of the libgmp and libmpfr functions whose operands are
# numbers alone, each GMP's or MPFR's own compiled code over copies of its operands (src/julia/runtime/gmp.jl, mpfr.jl).

@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's __gmpfr_mpfr_get_sj, its own code over copies of its operands" Core.UInt32 @noinline __gmpfr_mpfr_get_sj(a1::Ptr{BigFloat}, a2::Int32)::Int64 =
    ccall((:__gmpfr_mpfr_get_sj, "julia_c"), Int64, (UInt32, Int32), mpfr_operand(UInt32(0), a1), a2)
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's __gmpfr_mpfr_get_uj, its own code over copies of its operands" Core.UInt32 @noinline __gmpfr_mpfr_get_uj(a1::Ptr{BigFloat}, a2::Int32)::UInt64 =
    ccall((:__gmpfr_mpfr_get_uj, "julia_c"), UInt64, (UInt32, Int32), mpfr_operand(UInt32(0), a1), a2)
@quarantine pin"julia/base/gmp.jl:923 gmpq" "libgmp's __gmpq_add, its own code over copies of its operands" Core.UInt32 @noinline function __gmpq_add(a1::Ptr{Base.GMP.MPQ._MPQ}, a2::Ptr{Base.GMP.MPQ._MPQ}, a3::Ptr{Base.GMP.MPQ._MPQ})::Nothing
    ccall((:__gmpq_add, "julia_c"), Cvoid, (UInt32, UInt32, UInt32), mpz_result(UInt32(0)), mpq_operand(UInt32(1), a2), mpq_operand(UInt32(2), a3))
    mpq_take(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:923 gmpq" "libgmp's __gmpq_cmp, its own code over copies of its operands" Core.UInt32 @noinline __gmpq_cmp(a1::Ptr{Base.GMP.MPQ._MPQ}, a2::Ptr{Base.GMP.MPQ._MPQ})::Int32 =
    ccall((:__gmpq_cmp, "julia_c"), Int32, (UInt32, UInt32), mpq_operand(UInt32(0), a1), mpq_operand(UInt32(1), a2))
@quarantine pin"julia/base/gmp.jl:923 gmpq" "libgmp's __gmpq_div, its own code over copies of its operands" Core.UInt32 @noinline function __gmpq_div(a1::Ptr{Base.GMP.MPQ._MPQ}, a2::Ptr{Base.GMP.MPQ._MPQ}, a3::Ptr{Base.GMP.MPQ._MPQ})::Nothing
    gmp_siz(gmp_num(a3)) == 0 && throw_divide_error()
    ccall((:__gmpq_div, "julia_c"), Cvoid, (UInt32, UInt32, UInt32), mpz_result(UInt32(0)), mpq_operand(UInt32(1), a2), mpq_operand(UInt32(2), a3))
    mpq_take(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:923 gmpq" "libgmp's __gmpq_mul, its own code over copies of its operands" Core.UInt32 @noinline function __gmpq_mul(a1::Ptr{Base.GMP.MPQ._MPQ}, a2::Ptr{Base.GMP.MPQ._MPQ}, a3::Ptr{Base.GMP.MPQ._MPQ})::Nothing
    ccall((:__gmpq_mul, "julia_c"), Cvoid, (UInt32, UInt32, UInt32), mpz_result(UInt32(0)), mpq_operand(UInt32(1), a2), mpq_operand(UInt32(2), a3))
    mpq_take(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:923 gmpq" "libgmp's __gmpq_set, its own code over copies of its operands" Core.UInt32 @noinline function __gmpq_set(a1::Ptr{Base.GMP.MPQ._MPQ}, a2::Ptr{Base.GMP.MPQ._MPQ})::Nothing
    ccall((:__gmpq_set, "julia_c"), Cvoid, (UInt32, UInt32), mpz_result(UInt32(0)), mpq_operand(UInt32(1), a2))
    mpq_take(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:923 gmpq" "libgmp's __gmpq_set_si, its own code over copies of its operands" Core.UInt32 @noinline function __gmpq_set_si(a1::Ptr{Base.GMP.MPQ._MPQ}, a2::Clong, a3::Culong)::Nothing
    ccall((:__gmpq_set_si, "julia_c"), Cvoid, (UInt32, Int64, UInt64), mpz_result(UInt32(0)), a2, a3)
    mpq_take(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:923 gmpq" "libgmp's __gmpq_set_ui, its own code over copies of its operands" Core.UInt32 @noinline function __gmpq_set_ui(a1::Ptr{Base.GMP.MPQ._MPQ}, a2::Culong, a3::Culong)::Nothing
    ccall((:__gmpq_set_ui, "julia_c"), Cvoid, (UInt32, UInt64, UInt64), mpz_result(UInt32(0)), a2, a3)
    mpq_take(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:923 gmpq" "libgmp's __gmpq_set_z, its own code over copies of its operands" Core.UInt32 @noinline function __gmpq_set_z(a1::Ptr{Base.GMP.MPQ._MPQ}, a2::Ptr{BigInt})::Nothing
    ccall((:__gmpq_set_z, "julia_c"), Cvoid, (UInt32, UInt32), mpz_result(UInt32(0)), mpz_operand(UInt32(1), a2))
    mpq_take(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:923 gmpq" "libgmp's __gmpq_sub, its own code over copies of its operands" Core.UInt32 @noinline function __gmpq_sub(a1::Ptr{Base.GMP.MPQ._MPQ}, a2::Ptr{Base.GMP.MPQ._MPQ}, a3::Ptr{Base.GMP.MPQ._MPQ})::Nothing
    ccall((:__gmpq_sub, "julia_c"), Cvoid, (UInt32, UInt32, UInt32), mpz_result(UInt32(0)), mpq_operand(UInt32(1), a2), mpq_operand(UInt32(2), a3))
    mpq_take(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_2fac_ui, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_2fac_ui(a1::Ptr{BigInt}, a2::Culong)::Nothing
    ccall((:__gmpz_2fac_ui, "julia_c"), Cvoid, (UInt32, UInt64), mpz_result(UInt32(0)), a2)
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_and, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_and(a1::Ptr{BigInt}, a2::Ptr{BigInt}, a3::Ptr{BigInt})::Nothing
    ccall((:__gmpz_and, "julia_c"), Cvoid, (UInt32, UInt32, UInt32), mpz_result(UInt32(0)), mpz_operand(UInt32(1), a2), mpz_operand(UInt32(2), a3))
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_bin_ui, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_bin_ui(a1::Ptr{BigInt}, a2::Ptr{BigInt}, a3::Culong)::Nothing
    ccall((:__gmpz_bin_ui, "julia_c"), Cvoid, (UInt32, UInt32, UInt64), mpz_result(UInt32(0)), mpz_operand(UInt32(1), a2), a3)
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_cdiv_q, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_cdiv_q(a1::Ptr{BigInt}, a2::Ptr{BigInt}, a3::Ptr{BigInt})::Nothing
    gmp_siz(a3) == 0 && throw_divide_error()
    ccall((:__gmpz_cdiv_q, "julia_c"), Cvoid, (UInt32, UInt32, UInt32), mpz_result(UInt32(0)), mpz_operand(UInt32(1), a2), mpz_operand(UInt32(2), a3))
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_cdiv_r, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_cdiv_r(a1::Ptr{BigInt}, a2::Ptr{BigInt}, a3::Ptr{BigInt})::Nothing
    gmp_siz(a3) == 0 && throw_divide_error()
    ccall((:__gmpz_cdiv_r, "julia_c"), Cvoid, (UInt32, UInt32, UInt32), mpz_result(UInt32(0)), mpz_operand(UInt32(1), a2), mpz_operand(UInt32(2), a3))
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_cmp_d, its own code over copies of its operands" Core.UInt32 @noinline __gmpz_cmp_d(a1::Ptr{BigInt}, a2::Float64)::Int32 =
    ccall((:__gmpz_cmp_d, "julia_c"), Int32, (UInt32, Float64), mpz_operand(UInt32(0), a1), a2)
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_com, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_com(a1::Ptr{BigInt}, a2::Ptr{BigInt})::Nothing
    ccall((:__gmpz_com, "julia_c"), Cvoid, (UInt32, UInt32), mpz_result(UInt32(0)), mpz_operand(UInt32(1), a2))
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_fdiv_q, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_fdiv_q(a1::Ptr{BigInt}, a2::Ptr{BigInt}, a3::Ptr{BigInt})::Nothing
    gmp_siz(a3) == 0 && throw_divide_error()
    ccall((:__gmpz_fdiv_q, "julia_c"), Cvoid, (UInt32, UInt32, UInt32), mpz_result(UInt32(0)), mpz_operand(UInt32(1), a2), mpz_operand(UInt32(2), a3))
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_fdiv_q_2exp, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_fdiv_q_2exp(a1::Ptr{BigInt}, a2::Ptr{BigInt}, a3::Culong)::Nothing
    ccall((:__gmpz_fdiv_q_2exp, "julia_c"), Cvoid, (UInt32, UInt32, UInt64), mpz_result(UInt32(0)), mpz_operand(UInt32(1), a2), a3)
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_fdiv_r, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_fdiv_r(a1::Ptr{BigInt}, a2::Ptr{BigInt}, a3::Ptr{BigInt})::Nothing
    gmp_siz(a3) == 0 && throw_divide_error()
    ccall((:__gmpz_fdiv_r, "julia_c"), Cvoid, (UInt32, UInt32, UInt32), mpz_result(UInt32(0)), mpz_operand(UInt32(1), a2), mpz_operand(UInt32(2), a3))
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_fib_ui, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_fib_ui(a1::Ptr{BigInt}, a2::Culong)::Nothing
    ccall((:__gmpz_fib_ui, "julia_c"), Cvoid, (UInt32, UInt64), mpz_result(UInt32(0)), a2)
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_gcd, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_gcd(a1::Ptr{BigInt}, a2::Ptr{BigInt}, a3::Ptr{BigInt})::Nothing
    ccall((:__gmpz_gcd, "julia_c"), Cvoid, (UInt32, UInt32, UInt32), mpz_result(UInt32(0)), mpz_operand(UInt32(1), a2), mpz_operand(UInt32(2), a3))
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_gcdext, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_gcdext(a1::Ptr{BigInt}, a2::Ptr{BigInt}, a3::Ptr{BigInt}, a4::Ptr{BigInt}, a5::Ptr{BigInt})::Nothing
    ccall((:__gmpz_gcdext, "julia_c"), Cvoid, (UInt32, UInt32, UInt32, UInt32, UInt32), mpz_result(UInt32(0)), mpz_result(UInt32(1)), mpz_result(UInt32(2)), mpz_operand(UInt32(3), a4), mpz_operand(UInt32(4), a5))
    mpz_take(a1, UInt32(0))
    mpz_take(a2, UInt32(1))
    mpz_take(a3, UInt32(2))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_get_d, its own code over copies of its operands" Core.UInt32 @noinline __gmpz_get_d(a1::Ptr{BigInt})::Float64 =
    ccall((:__gmpz_get_d, "julia_c"), Float64, (UInt32,), mpz_operand(UInt32(0), a1))
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_invert, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_invert(a1::Ptr{BigInt}, a2::Ptr{BigInt}, a3::Ptr{BigInt})::Int32
    local r = ccall((:__gmpz_invert, "julia_c"), Int32, (UInt32, UInt32, UInt32), mpz_result(UInt32(0)), mpz_operand(UInt32(1), a2), mpz_operand(UInt32(2), a3))
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return r
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_ior, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_ior(a1::Ptr{BigInt}, a2::Ptr{BigInt}, a3::Ptr{BigInt})::Nothing
    ccall((:__gmpz_ior, "julia_c"), Cvoid, (UInt32, UInt32, UInt32), mpz_result(UInt32(0)), mpz_operand(UInt32(1), a2), mpz_operand(UInt32(2), a3))
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_jacobi, its own code over copies of its operands" Core.UInt32 @noinline __gmpz_jacobi(a1::Ptr{BigInt}, a2::Ptr{BigInt})::Int32 =
    ccall((:__gmpz_jacobi, "julia_c"), Int32, (UInt32, UInt32), mpz_operand(UInt32(0), a1), mpz_operand(UInt32(1), a2))
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_kronecker_si, its own code over copies of its operands" Core.UInt32 @noinline __gmpz_kronecker_si(a1::Ptr{BigInt}, a2::Clong)::Int32 =
    ccall((:__gmpz_kronecker_si, "julia_c"), Int32, (UInt32, Int64), mpz_operand(UInt32(0), a1), a2)
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_lcm, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_lcm(a1::Ptr{BigInt}, a2::Ptr{BigInt}, a3::Ptr{BigInt})::Nothing
    ccall((:__gmpz_lcm, "julia_c"), Cvoid, (UInt32, UInt32, UInt32), mpz_result(UInt32(0)), mpz_operand(UInt32(1), a2), mpz_operand(UInt32(2), a3))
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_legendre, its own code over copies of its operands" Core.UInt32 @noinline __gmpz_legendre(a1::Ptr{BigInt}, a2::Ptr{BigInt})::Int32 =
    ccall((:__gmpz_legendre, "julia_c"), Int32, (UInt32, UInt32), mpz_operand(UInt32(0), a1), mpz_operand(UInt32(1), a2))
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_lucnum_ui, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_lucnum_ui(a1::Ptr{BigInt}, a2::Culong)::Nothing
    ccall((:__gmpz_lucnum_ui, "julia_c"), Cvoid, (UInt32, UInt64), mpz_result(UInt32(0)), a2)
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_mfac_uiui, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_mfac_uiui(a1::Ptr{BigInt}, a2::Culong, a3::Culong)::Nothing
    ccall((:__gmpz_mfac_uiui, "julia_c"), Cvoid, (UInt32, UInt64, UInt64), mpz_result(UInt32(0)), a2, a3)
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_perfect_power_p, its own code over copies of its operands" Core.UInt32 @noinline __gmpz_perfect_power_p(a1::Ptr{BigInt})::Int32 =
    ccall((:__gmpz_perfect_power_p, "julia_c"), Int32, (UInt32,), mpz_operand(UInt32(0), a1))
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_popcount, its own code over copies of its operands" Core.UInt32 @noinline __gmpz_popcount(a1::Ptr{BigInt})::Culong =
    ccall((:__gmpz_popcount, "julia_c"), UInt64, (UInt32,), mpz_operand(UInt32(0), a1)) % Culong
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_powm, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_powm(a1::Ptr{BigInt}, a2::Ptr{BigInt}, a3::Ptr{BigInt}, a4::Ptr{BigInt})::Nothing
    (gmp_siz(a4) == 0 || gmp_siz(a3) < 0 && ccall((:__gmpz_invert, "julia_c"), Int32, (UInt32, UInt32, UInt32), mpz_result(UInt32(0)), mpz_operand(UInt32(1), a2), mpz_operand(UInt32(2), a4)) == 0) && throw_divide_error()
    ccall((:__gmpz_powm, "julia_c"), Cvoid, (UInt32, UInt32, UInt32, UInt32), mpz_result(UInt32(0)), mpz_operand(UInt32(1), a2), mpz_operand(UInt32(2), a3), mpz_operand(UInt32(3), a4))
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_primorial_ui, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_primorial_ui(a1::Ptr{BigInt}, a2::Culong)::Nothing
    ccall((:__gmpz_primorial_ui, "julia_c"), Cvoid, (UInt32, UInt64), mpz_result(UInt32(0)), a2)
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_probab_prime_p, its own code over copies of its operands" Core.UInt32 @noinline __gmpz_probab_prime_p(a1::Ptr{BigInt}, a2::Int32)::Int32 =
    ccall((:__gmpz_probab_prime_p, "julia_c"), Int32, (UInt32, Int32), mpz_operand(UInt32(0), a1), a2)
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_root, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_root(a1::Ptr{BigInt}, a2::Ptr{BigInt}, a3::Culong)::Int32
    (a3 == 0 || gmp_siz(a2) < 0 && iseven(a3)) && throw_divide_error()
    local r = ccall((:__gmpz_root, "julia_c"), Int32, (UInt32, UInt32, UInt64), mpz_result(UInt32(0)), mpz_operand(UInt32(1), a2), a3)
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return r
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_rootrem, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_rootrem(a1::Ptr{BigInt}, a2::Ptr{BigInt}, a3::Ptr{BigInt}, a4::Culong)::Nothing
    (a4 == 0 || gmp_siz(a3) < 0 && iseven(a4)) && throw_divide_error()
    ccall((:__gmpz_rootrem, "julia_c"), Cvoid, (UInt32, UInt32, UInt32, UInt64), mpz_result(UInt32(0)), mpz_result(UInt32(1)), mpz_operand(UInt32(2), a3), a4)
    mpz_take(a1, UInt32(0))
    mpz_take(a2, UInt32(1))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_scan0, its own code over copies of its operands" Core.UInt32 @noinline __gmpz_scan0(a1::Ptr{BigInt}, a2::Culong)::Culong =
    ccall((:__gmpz_scan0, "julia_c"), UInt64, (UInt32, UInt64), mpz_operand(UInt32(0), a1), a2) % Culong
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_set_d, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_set_d(a1::Ptr{BigInt}, a2::Float64)::Nothing
    ccall((:__gmpz_set_d, "julia_c"), Cvoid, (UInt32, Float64), mpz_result(UInt32(0)), a2)
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_si_kronecker, its own code over copies of its operands" Core.UInt32 @noinline __gmpz_si_kronecker(a1::Clong, a2::Ptr{BigInt})::Int32 =
    ccall((:__gmpz_si_kronecker, "julia_c"), Int32, (Int64, UInt32), a1, mpz_operand(UInt32(1), a2))
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_sqrt, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_sqrt(a1::Ptr{BigInt}, a2::Ptr{BigInt})::Nothing
    gmp_siz(a2) < 0 && throw_divide_error()
    ccall((:__gmpz_sqrt, "julia_c"), Cvoid, (UInt32, UInt32), mpz_result(UInt32(0)), mpz_operand(UInt32(1), a2))
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_tdiv_q, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_tdiv_q(a1::Ptr{BigInt}, a2::Ptr{BigInt}, a3::Ptr{BigInt})::Nothing
    gmp_siz(a3) == 0 && throw_divide_error()
    ccall((:__gmpz_tdiv_q, "julia_c"), Cvoid, (UInt32, UInt32, UInt32), mpz_result(UInt32(0)), mpz_operand(UInt32(1), a2), mpz_operand(UInt32(2), a3))
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_tdiv_qr, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_tdiv_qr(a1::Ptr{BigInt}, a2::Ptr{BigInt}, a3::Ptr{BigInt}, a4::Ptr{BigInt})::Nothing
    gmp_siz(a4) == 0 && throw_divide_error()
    ccall((:__gmpz_tdiv_qr, "julia_c"), Cvoid, (UInt32, UInt32, UInt32, UInt32), mpz_result(UInt32(0)), mpz_result(UInt32(1)), mpz_operand(UInt32(2), a3), mpz_operand(UInt32(3), a4))
    mpz_take(a1, UInt32(0))
    mpz_take(a2, UInt32(1))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_tdiv_r, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_tdiv_r(a1::Ptr{BigInt}, a2::Ptr{BigInt}, a3::Ptr{BigInt})::Nothing
    gmp_siz(a3) == 0 && throw_divide_error()
    ccall((:__gmpz_tdiv_r, "julia_c"), Cvoid, (UInt32, UInt32, UInt32), mpz_result(UInt32(0)), mpz_operand(UInt32(1), a2), mpz_operand(UInt32(2), a3))
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_tstbit, its own code over copies of its operands" Core.UInt32 @noinline __gmpz_tstbit(a1::Ptr{BigInt}, a2::Culong)::Int32 =
    ccall((:__gmpz_tstbit, "julia_c"), Int32, (UInt32, UInt64), mpz_operand(UInt32(0), a1), a2)
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_xor, its own code over copies of its operands" Core.UInt32 @noinline function __gmpz_xor(a1::Ptr{BigInt}, a2::Ptr{BigInt}, a3::Ptr{BigInt})::Nothing
    ccall((:__gmpz_xor, "julia_c"), Cvoid, (UInt32, UInt32, UInt32), mpz_result(UInt32(0)), mpz_operand(UInt32(1), a2), mpz_operand(UInt32(2), a3))
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return nothing
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_acos, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_acos(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_acos, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_acosh, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_acosh(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_acosh, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_acosu, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_acosu(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::UInt64, a4::Int32)::Int32
    local r = ccall((:mpfr_acosu, "julia_c"), Int32, (UInt32, UInt32, UInt64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3, a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_add, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_add(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_add, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_add_d, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_add_d(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Float64, a4::Int32)::Int32
    local r = ccall((:mpfr_add_d, "julia_c"), Int32, (UInt32, UInt32, Float64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3, a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_add_si, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_add_si(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int64, a4::Int32)::Int32
    local r = ccall((:mpfr_add_si, "julia_c"), Int32, (UInt32, UInt32, Int64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3, a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_add_ui, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_add_ui(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::UInt64, a4::Int32)::Int32
    local r = ccall((:mpfr_add_ui, "julia_c"), Int32, (UInt32, UInt32, UInt64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3, a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_add_z, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_add_z(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Ptr{BigInt}, a4::Int32)::Int32
    local r = ccall((:mpfr_add_z, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), mpz_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_ai, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_ai(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_ai, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_asin, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_asin(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_asin, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_asinh, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_asinh(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_asinh, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_asinu, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_asinu(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::UInt64, a4::Int32)::Int32
    local r = ccall((:mpfr_asinu, "julia_c"), Int32, (UInt32, UInt32, UInt64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3, a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_atan, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_atan(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_atan, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_atan2, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_atan2(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_atan2, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_atan2u, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_atan2u(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Ptr{BigFloat}, a4::UInt64, a5::Int32)::Int32
    local r = ccall((:mpfr_atan2u, "julia_c"), Int32, (UInt32, UInt32, UInt32, UInt64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), mpfr_operand(UInt32(2), a3), a4, a5)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_atanh, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_atanh(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_atanh, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_atanu, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_atanu(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::UInt64, a4::Int32)::Int32
    local r = ccall((:mpfr_atanu, "julia_c"), Int32, (UInt32, UInt32, UInt64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3, a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_beta, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_beta(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_beta, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_cbrt, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_cbrt(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_cbrt, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_ceil, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_ceil(a1::Ptr{BigFloat}, a2::Ptr{BigFloat})::Int32
    local r = ccall((:mpfr_ceil, "julia_c"), Int32, (UInt32, UInt32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2))
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_clear_flags, its own code over copies of its operands" Core.Nothing @noinline mpfr_clear_flags()::Nothing =
    ccall((:mpfr_clear_flags, "julia_c"), Cvoid, ())
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_cmp_d, its own code over copies of its operands" Core.UInt32 @noinline mpfr_cmp_d(a1::Ptr{BigFloat}, a2::Float64)::Int32 =
    ccall((:mpfr_cmp_d, "julia_c"), Int32, (UInt32, Float64), mpfr_operand(UInt32(0), a1), a2)
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_cmp_si, its own code over copies of its operands" Core.UInt32 @noinline mpfr_cmp_si(a1::Ptr{BigFloat}, a2::Int64)::Int32 =
    ccall((:mpfr_cmp_si, "julia_c"), Int32, (UInt32, Int64), mpfr_operand(UInt32(0), a1), a2)
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_cmp_ui, its own code over copies of its operands" Core.UInt32 @noinline mpfr_cmp_ui(a1::Ptr{BigFloat}, a2::UInt64)::Int32 =
    ccall((:mpfr_cmp_ui, "julia_c"), Int32, (UInt32, UInt64), mpfr_operand(UInt32(0), a1), a2)
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_cmp_z, its own code over copies of its operands" Core.UInt32 @noinline mpfr_cmp_z(a1::Ptr{BigFloat}, a2::Ptr{BigInt})::Int32 =
    ccall((:mpfr_cmp_z, "julia_c"), Int32, (UInt32, UInt32), mpfr_operand(UInt32(0), a1), mpz_operand(UInt32(1), a2))
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_const_catalan, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_const_catalan(a1::Ptr{BigFloat}, a2::Int32)::Int32
    local r = ccall((:mpfr_const_catalan, "julia_c"), Int32, (UInt32, Int32), mpfr_operand(UInt32(0), a1), a2)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_const_euler, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_const_euler(a1::Ptr{BigFloat}, a2::Int32)::Int32
    local r = ccall((:mpfr_const_euler, "julia_c"), Int32, (UInt32, Int32), mpfr_operand(UInt32(0), a1), a2)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_const_log2, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_const_log2(a1::Ptr{BigFloat}, a2::Int32)::Int32
    local r = ccall((:mpfr_const_log2, "julia_c"), Int32, (UInt32, Int32), mpfr_operand(UInt32(0), a1), a2)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_const_pi, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_const_pi(a1::Ptr{BigFloat}, a2::Int32)::Int32
    local r = ccall((:mpfr_const_pi, "julia_c"), Int32, (UInt32, Int32), mpfr_operand(UInt32(0), a1), a2)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_copysign, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_copysign(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_copysign, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_cos, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_cos(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_cos, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_cosh, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_cosh(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_cosh, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_cospi, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_cospi(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_cospi, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_cosu, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_cosu(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::UInt64, a4::Int32)::Int32
    local r = ccall((:mpfr_cosu, "julia_c"), Int32, (UInt32, UInt32, UInt64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3, a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_coth, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_coth(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_coth, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_csc, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_csc(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_csc, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_csch, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_csch(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_csch, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_d_div, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_d_div(a1::Ptr{BigFloat}, a2::Float64, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_d_div, "julia_c"), Int32, (UInt32, Float64, UInt32, Int32), mpfr_operand(UInt32(0), a1), a2, mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_d_sub, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_d_sub(a1::Ptr{BigFloat}, a2::Float64, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_d_sub, "julia_c"), Int32, (UInt32, Float64, UInt32, Int32), mpfr_operand(UInt32(0), a1), a2, mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_digamma, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_digamma(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_digamma, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_div, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_div(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_div, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_div_d, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_div_d(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Float64, a4::Int32)::Int32
    local r = ccall((:mpfr_div_d, "julia_c"), Int32, (UInt32, UInt32, Float64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3, a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_div_si, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_div_si(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int64, a4::Int32)::Int32
    local r = ccall((:mpfr_div_si, "julia_c"), Int32, (UInt32, UInt32, Int64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3, a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_div_ui, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_div_ui(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::UInt64, a4::Int32)::Int32
    local r = ccall((:mpfr_div_ui, "julia_c"), Int32, (UInt32, UInt32, UInt64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3, a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_div_z, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_div_z(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Ptr{BigInt}, a4::Int32)::Int32
    local r = ccall((:mpfr_div_z, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), mpz_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_divby0_p, its own code over copies of its operands" Core.Int32 @noinline mpfr_divby0_p()::Int32 =
    ccall((:mpfr_divby0_p, "julia_c"), Int32, ())
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_eint, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_eint(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_eint, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_equal_p, its own code over copies of its operands" Core.UInt32 @noinline mpfr_equal_p(a1::Ptr{BigFloat}, a2::Ptr{BigFloat})::Int32 =
    ccall((:mpfr_equal_p, "julia_c"), Int32, (UInt32, UInt32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2))
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_erangeflag_p, its own code over copies of its operands" Core.Int32 @noinline mpfr_erangeflag_p()::Int32 =
    ccall((:mpfr_erangeflag_p, "julia_c"), Int32, ())
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_erf, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_erf(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_erf, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_erfc, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_erfc(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_erfc, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_exp, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_exp(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_exp, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_exp10, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_exp10(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_exp10, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_exp2, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_exp2(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_exp2, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_expm1, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_expm1(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_expm1, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_fac_ui, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_fac_ui(a1::Ptr{BigFloat}, a2::UInt64, a3::Int32)::Int32
    local r = ccall((:mpfr_fac_ui, "julia_c"), Int32, (UInt32, UInt64, Int32), mpfr_operand(UInt32(0), a1), a2, a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_floor, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_floor(a1::Ptr{BigFloat}, a2::Ptr{BigFloat})::Int32
    local r = ccall((:mpfr_floor, "julia_c"), Int32, (UInt32, UInt32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2))
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_fma, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_fma(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Ptr{BigFloat}, a4::Ptr{BigFloat}, a5::Int32)::Int32
    local r = ccall((:mpfr_fma, "julia_c"), Int32, (UInt32, UInt32, UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), mpfr_operand(UInt32(2), a3), mpfr_operand(UInt32(3), a4), a5)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_fmod, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_fmod(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_fmod, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_gamma, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_gamma(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_gamma, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_gamma_inc, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_gamma_inc(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_gamma_inc, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_get_emax, its own code over copies of its operands" Core.Int64 @noinline mpfr_get_emax()::Int64 =
    ccall((:mpfr_get_emax, "julia_c"), Int64, ())
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_get_emax_max, its own code over copies of its operands" Core.Int64 @noinline mpfr_get_emax_max()::Int64 =
    ccall((:mpfr_get_emax_max, "julia_c"), Int64, ())
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_get_emax_min, its own code over copies of its operands" Core.Int64 @noinline mpfr_get_emax_min()::Int64 =
    ccall((:mpfr_get_emax_min, "julia_c"), Int64, ())
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_get_emin, its own code over copies of its operands" Core.Int64 @noinline mpfr_get_emin()::Int64 =
    ccall((:mpfr_get_emin, "julia_c"), Int64, ())
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_get_emin_max, its own code over copies of its operands" Core.Int64 @noinline mpfr_get_emin_max()::Int64 =
    ccall((:mpfr_get_emin_max, "julia_c"), Int64, ())
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_get_emin_min, its own code over copies of its operands" Core.Int64 @noinline mpfr_get_emin_min()::Int64 =
    ccall((:mpfr_get_emin_min, "julia_c"), Int64, ())
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_get_exp, its own code over copies of its operands" Core.UInt32 @noinline mpfr_get_exp(a1::Ptr{BigFloat})::Int64 =
    ccall((:mpfr_get_exp, "julia_c"), Int64, (UInt32,), mpfr_operand(UInt32(0), a1))
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_get_prec, its own code over copies of its operands" Core.UInt32 @noinline mpfr_get_prec(a1::Ptr{BigFloat})::Int64 =
    ccall((:mpfr_get_prec, "julia_c"), Int64, (UInt32,), mpfr_operand(UInt32(0), a1))
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_get_z, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_get_z(a1::Ptr{BigInt}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_get_z, "julia_c"), Int32, (UInt32, UInt32, Int32), mpz_result(UInt32(0)), mpfr_operand(UInt32(1), a2), a3)
    mpz_take(a1, UInt32(0))
    mpz_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_greater_p, its own code over copies of its operands" Core.UInt32 @noinline mpfr_greater_p(a1::Ptr{BigFloat}, a2::Ptr{BigFloat})::Int32 =
    ccall((:mpfr_greater_p, "julia_c"), Int32, (UInt32, UInt32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2))
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_greaterequal_p, its own code over copies of its operands" Core.UInt32 @noinline mpfr_greaterequal_p(a1::Ptr{BigFloat}, a2::Ptr{BigFloat})::Int32 =
    ccall((:mpfr_greaterequal_p, "julia_c"), Int32, (UInt32, UInt32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2))
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_hypot, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_hypot(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_hypot, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_inexflag_p, its own code over copies of its operands" Core.Int32 @noinline mpfr_inexflag_p()::Int32 =
    ccall((:mpfr_inexflag_p, "julia_c"), Int32, ())
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_integer_p, its own code over copies of its operands" Core.UInt32 @noinline mpfr_integer_p(a1::Ptr{BigFloat})::Int32 =
    ccall((:mpfr_integer_p, "julia_c"), Int32, (UInt32,), mpfr_operand(UInt32(0), a1))
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_j0, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_j0(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_j0, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_j1, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_j1(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_j1, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_jn, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_jn(a1::Ptr{BigFloat}, a2::Int64, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_jn, "julia_c"), Int32, (UInt32, Int64, UInt32, Int32), mpfr_operand(UInt32(0), a1), a2, mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_less_p, its own code over copies of its operands" Core.UInt32 @noinline mpfr_less_p(a1::Ptr{BigFloat}, a2::Ptr{BigFloat})::Int32 =
    ccall((:mpfr_less_p, "julia_c"), Int32, (UInt32, UInt32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2))
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_lessequal_p, its own code over copies of its operands" Core.UInt32 @noinline mpfr_lessequal_p(a1::Ptr{BigFloat}, a2::Ptr{BigFloat})::Int32 =
    ccall((:mpfr_lessequal_p, "julia_c"), Int32, (UInt32, UInt32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2))
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_lgamma, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_lgamma(a1::Ptr{BigFloat}, a2::Ptr{Int32}, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_lgamma, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), c_room(UInt32(1), UInt32(4)), mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    unsafe_store!(a2, c_load32(c_room(UInt32(1), UInt32(4))) % Int32)
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_lngamma, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_lngamma(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_lngamma, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_log, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_log(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_log, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_log10, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_log10(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_log10, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_log1p, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_log1p(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_log1p, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_log2, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_log2(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_log2, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_modf, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_modf(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_modf, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_take(a2, UInt32(1))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_mul, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_mul(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_mul, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_mul_2si, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_mul_2si(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int64, a4::Int32)::Int32
    local r = ccall((:mpfr_mul_2si, "julia_c"), Int32, (UInt32, UInt32, Int64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3, a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_mul_2ui, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_mul_2ui(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::UInt64, a4::Int32)::Int32
    local r = ccall((:mpfr_mul_2ui, "julia_c"), Int32, (UInt32, UInt32, UInt64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3, a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_mul_d, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_mul_d(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Float64, a4::Int32)::Int32
    local r = ccall((:mpfr_mul_d, "julia_c"), Int32, (UInt32, UInt32, Float64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3, a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_mul_si, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_mul_si(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int64, a4::Int32)::Int32
    local r = ccall((:mpfr_mul_si, "julia_c"), Int32, (UInt32, UInt32, Int64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3, a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_mul_ui, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_mul_ui(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::UInt64, a4::Int32)::Int32
    local r = ccall((:mpfr_mul_ui, "julia_c"), Int32, (UInt32, UInt32, UInt64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3, a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_mul_z, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_mul_z(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Ptr{BigInt}, a4::Int32)::Int32
    local r = ccall((:mpfr_mul_z, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), mpz_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_nanflag_p, its own code over copies of its operands" Core.Int32 @noinline mpfr_nanflag_p()::Int32 =
    ccall((:mpfr_nanflag_p, "julia_c"), Int32, ())
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_neg, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_neg(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_neg, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_nextabove, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_nextabove(a1::Ptr{BigFloat})::Int32
    ccall((:mpfr_nextabove, "julia_c"), Cvoid, (UInt32,), mpfr_operand(UInt32(0), a1))
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return Int32(0)
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_nextbelow, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_nextbelow(a1::Ptr{BigFloat})::Int32
    ccall((:mpfr_nextbelow, "julia_c"), Cvoid, (UInt32,), mpfr_operand(UInt32(0), a1))
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return Int32(0)
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_overflow_p, its own code over copies of its operands" Core.Int32 @noinline mpfr_overflow_p()::Int32 =
    ccall((:mpfr_overflow_p, "julia_c"), Int32, ())
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_pow, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_pow(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_pow, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_pow_si, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_pow_si(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int64, a4::Int32)::Int32
    local r = ccall((:mpfr_pow_si, "julia_c"), Int32, (UInt32, UInt32, Int64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3, a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_pow_ui, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_pow_ui(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::UInt64, a4::Int32)::Int32
    local r = ccall((:mpfr_pow_ui, "julia_c"), Int32, (UInt32, UInt32, UInt64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3, a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_pow_z, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_pow_z(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Ptr{BigInt}, a4::Int32)::Int32
    local r = ccall((:mpfr_pow_z, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), mpz_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_remainder, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_remainder(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_remainder, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_round, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_round(a1::Ptr{BigFloat}, a2::Ptr{BigFloat})::Int32
    local r = ccall((:mpfr_round, "julia_c"), Int32, (UInt32, UInt32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2))
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_roundeven, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_roundeven(a1::Ptr{BigFloat}, a2::Ptr{BigFloat})::Int32
    local r = ccall((:mpfr_roundeven, "julia_c"), Int32, (UInt32, UInt32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2))
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_sec, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_sec(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_sec, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_sech, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_sech(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_sech, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_set, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_set(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_set, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_set_d, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_set_d(a1::Ptr{BigFloat}, a2::Float64, a3::Int32)::Int32
    local r = ccall((:mpfr_set_d, "julia_c"), Int32, (UInt32, Float64, Int32), mpfr_operand(UInt32(0), a1), a2, a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_set_emax, its own code over copies of its operands" Core.Int32 @noinline mpfr_set_emax(a1::Int64)::Int32 =
    ccall((:mpfr_set_emax, "julia_c"), Int32, (Int64,), a1)
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_set_emin, its own code over copies of its operands" Core.Int32 @noinline mpfr_set_emin(a1::Int64)::Int32 =
    ccall((:mpfr_set_emin, "julia_c"), Int32, (Int64,), a1)
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_set_si, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_set_si(a1::Ptr{BigFloat}, a2::Int64, a3::Int32)::Int32
    local r = ccall((:mpfr_set_si, "julia_c"), Int32, (UInt32, Int64, Int32), mpfr_operand(UInt32(0), a1), a2, a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_set_ui, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_set_ui(a1::Ptr{BigFloat}, a2::UInt64, a3::Int32)::Int32
    local r = ccall((:mpfr_set_ui, "julia_c"), Int32, (UInt32, UInt64, Int32), mpfr_operand(UInt32(0), a1), a2, a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_set_z, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_set_z(a1::Ptr{BigFloat}, a2::Ptr{BigInt}, a3::Int32)::Int32
    local r = ccall((:mpfr_set_z, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpz_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_si_div, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_si_div(a1::Ptr{BigFloat}, a2::Int64, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_si_div, "julia_c"), Int32, (UInt32, Int64, UInt32, Int32), mpfr_operand(UInt32(0), a1), a2, mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_si_sub, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_si_sub(a1::Ptr{BigFloat}, a2::Int64, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_si_sub, "julia_c"), Int32, (UInt32, Int64, UInt32, Int32), mpfr_operand(UInt32(0), a1), a2, mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_sin, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_sin(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_sin, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_sin_cos, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_sin_cos(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_sin_cos, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_take(a2, UInt32(1))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_sinh, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_sinh(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_sinh, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_sinpi, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_sinpi(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_sinpi, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_sinu, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_sinu(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::UInt64, a4::Int32)::Int32
    local r = ccall((:mpfr_sinu, "julia_c"), Int32, (UInt32, UInt32, UInt64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3, a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_sqrt, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_sqrt(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_sqrt, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_sub, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_sub(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_sub, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_sub_d, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_sub_d(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Float64, a4::Int32)::Int32
    local r = ccall((:mpfr_sub_d, "julia_c"), Int32, (UInt32, UInt32, Float64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3, a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_sub_si, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_sub_si(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int64, a4::Int32)::Int32
    local r = ccall((:mpfr_sub_si, "julia_c"), Int32, (UInt32, UInt32, Int64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3, a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_sub_ui, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_sub_ui(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::UInt64, a4::Int32)::Int32
    local r = ccall((:mpfr_sub_ui, "julia_c"), Int32, (UInt32, UInt32, UInt64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3, a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_sub_z, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_sub_z(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Ptr{BigInt}, a4::Int32)::Int32
    local r = ccall((:mpfr_sub_z, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), mpz_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_tan, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_tan(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_tan, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_tanh, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_tanh(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_tanh, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_tanpi, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_tanpi(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_tanpi, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_tanu, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_tanu(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::UInt64, a4::Int32)::Int32
    local r = ccall((:mpfr_tanu, "julia_c"), Int32, (UInt32, UInt32, UInt64, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3, a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_trunc, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_trunc(a1::Ptr{BigFloat}, a2::Ptr{BigFloat})::Int32
    local r = ccall((:mpfr_trunc, "julia_c"), Int32, (UInt32, UInt32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2))
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_ui_div, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_ui_div(a1::Ptr{BigFloat}, a2::UInt64, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_ui_div, "julia_c"), Int32, (UInt32, UInt64, UInt32, Int32), mpfr_operand(UInt32(0), a1), a2, mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_ui_sub, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_ui_sub(a1::Ptr{BigFloat}, a2::UInt64, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_ui_sub, "julia_c"), Int32, (UInt32, UInt64, UInt32, Int32), mpfr_operand(UInt32(0), a1), a2, mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_underflow_p, its own code over copies of its operands" Core.Int32 @noinline mpfr_underflow_p()::Int32 =
    ccall((:mpfr_underflow_p, "julia_c"), Int32, ())
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_y0, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_y0(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_y0, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_y1, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_y1(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_y1, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_yn, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_yn(a1::Ptr{BigFloat}, a2::Int64, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_yn, "julia_c"), Int32, (UInt32, Int64, UInt32, Int32), mpfr_operand(UInt32(0), a1), a2, mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_z_sub, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_z_sub(a1::Ptr{BigFloat}, a2::Ptr{BigInt}, a3::Ptr{BigFloat}, a4::Int32)::Int32
    local r = ccall((:mpfr_z_sub, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpz_operand(UInt32(1), a2), mpfr_operand(UInt32(2), a3), a4)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_zeta, its own code over copies of its operands" Core.UInt32 @noinline function mpfr_zeta(a1::Ptr{BigFloat}, a2::Ptr{BigFloat}, a3::Int32)::Int32
    local r = ccall((:mpfr_zeta, "julia_c"), Int32, (UInt32, UInt32, Int32), mpfr_operand(UInt32(0), a1), mpfr_operand(UInt32(1), a2), a3)
    mpfr_take(a1, UInt32(0))
    mpfr_done(a1)
    return r
end

# every port of a function of the C libraries Base calls, by its name and its library as Base names it (src/julia/subset.jl
# runtime_port_rows, whose rows these are)
@quarantine pin"julia/src/ccall.cpp:571 interpret_symbol_arg" "Julia's codegen finds a library's function by its name; a module's are the ports of the functions Base calls" Core.Symbol const C_LIBRARY_PORTS = Dict{Tuple{Symbol,String},Function}(
    (:__gmpfr_mpfr_get_sj, Base.MPFR.libmpfr) => __gmpfr_mpfr_get_sj,
    (:__gmpfr_mpfr_get_uj, Base.MPFR.libmpfr) => __gmpfr_mpfr_get_uj,
    (:__gmpn_cmp, Base.GMP.libgmp) => __gmpn_cmp,
    (:__gmpn_popcount, Base.GMP.libgmp) => __gmpn_popcount,
    (:__gmpn_set_str, Base.GMP.libgmp) => __gmpn_set_str,
    (:__gmpq_add, Base.GMP.libgmp) => __gmpq_add,
    (:__gmpq_canonicalize, Base.GMP.libgmp) => __gmpq_canonicalize,
    (:__gmpq_cmp, Base.GMP.libgmp) => __gmpq_cmp,
    (:__gmpq_div, Base.GMP.libgmp) => __gmpq_div,
    (:__gmpq_mul, Base.GMP.libgmp) => __gmpq_mul,
    (:__gmpq_set, Base.GMP.libgmp) => __gmpq_set,
    (:__gmpq_set_si, Base.GMP.libgmp) => __gmpq_set_si,
    (:__gmpq_set_ui, Base.GMP.libgmp) => __gmpq_set_ui,
    (:__gmpq_set_z, Base.GMP.libgmp) => __gmpq_set_z,
    (:__gmpq_sub, Base.GMP.libgmp) => __gmpq_sub,
    (:__gmpz_2fac_ui, Base.GMP.libgmp) => __gmpz_2fac_ui,
    (:__gmpz_add, Base.GMP.libgmp) => __gmpz_add,
    (:__gmpz_add_ui, Base.GMP.libgmp) => __gmpz_add_ui,
    (:__gmpz_and, Base.GMP.libgmp) => __gmpz_and,
    (:__gmpz_bin_ui, Base.GMP.libgmp) => __gmpz_bin_ui,
    (:__gmpz_cdiv_q, Base.GMP.libgmp) => __gmpz_cdiv_q,
    (:__gmpz_cdiv_r, Base.GMP.libgmp) => __gmpz_cdiv_r,
    (:__gmpz_clear, Base.GMP.libgmp) => __gmpz_clear,
    (:__gmpz_cmp, Base.GMP.libgmp) => __gmpz_cmp,
    (:__gmpz_cmp_d, Base.GMP.libgmp) => __gmpz_cmp_d,
    (:__gmpz_cmp_si, Base.GMP.libgmp) => __gmpz_cmp_si,
    (:__gmpz_cmp_ui, Base.GMP.libgmp) => __gmpz_cmp_ui,
    (:__gmpz_com, Base.GMP.libgmp) => __gmpz_com,
    (:__gmpz_fac_ui, Base.GMP.libgmp) => __gmpz_fac_ui,
    (:__gmpz_fdiv_q, Base.GMP.libgmp) => __gmpz_fdiv_q,
    (:__gmpz_fdiv_q_2exp, Base.GMP.libgmp) => __gmpz_fdiv_q_2exp,
    (:__gmpz_fdiv_r, Base.GMP.libgmp) => __gmpz_fdiv_r,
    (:__gmpz_fib_ui, Base.GMP.libgmp) => __gmpz_fib_ui,
    (:__gmpz_gcd, Base.GMP.libgmp) => __gmpz_gcd,
    (:__gmpz_gcdext, Base.GMP.libgmp) => __gmpz_gcdext,
    (:__gmpz_get_d, Base.GMP.libgmp) => __gmpz_get_d,
    (:__gmpz_get_str, Base.GMP.libgmp) => __gmpz_get_str,
    (:__gmpz_init, Base.GMP.libgmp) => __gmpz_init,
    (:__gmpz_init2, Base.GMP.libgmp) => __gmpz_init2,
    (:__gmpz_invert, Base.GMP.libgmp) => __gmpz_invert,
    (:__gmpz_ior, Base.GMP.libgmp) => __gmpz_ior,
    (:__gmpz_jacobi, Base.GMP.libgmp) => __gmpz_jacobi,
    (:__gmpz_kronecker_si, Base.GMP.libgmp) => __gmpz_kronecker_si,
    (:__gmpz_lcm, Base.GMP.libgmp) => __gmpz_lcm,
    (:__gmpz_legendre, Base.GMP.libgmp) => __gmpz_legendre,
    (:__gmpz_limbs_finish, Base.GMP.libgmp) => __gmpz_limbs_finish,
    (:__gmpz_limbs_write, Base.GMP.libgmp) => __gmpz_limbs_write,
    (:__gmpz_lucnum_ui, Base.GMP.libgmp) => __gmpz_lucnum_ui,
    (:__gmpz_mfac_uiui, Base.GMP.libgmp) => __gmpz_mfac_uiui,
    (:__gmpz_mul, Base.GMP.libgmp) => __gmpz_mul,
    (:__gmpz_mul_2exp, Base.GMP.libgmp) => __gmpz_mul_2exp,
    (:__gmpz_mul_si, Base.GMP.libgmp) => __gmpz_mul_si,
    (:__gmpz_mul_ui, Base.GMP.libgmp) => __gmpz_mul_ui,
    (:__gmpz_neg, Base.GMP.libgmp) => __gmpz_neg,
    (:__gmpz_perfect_power_p, Base.GMP.libgmp) => __gmpz_perfect_power_p,
    (:__gmpz_popcount, Base.GMP.libgmp) => __gmpz_popcount,
    (:__gmpz_pow_ui, Base.GMP.libgmp) => __gmpz_pow_ui,
    (:__gmpz_powm, Base.GMP.libgmp) => __gmpz_powm,
    (:__gmpz_primorial_ui, Base.GMP.libgmp) => __gmpz_primorial_ui,
    (:__gmpz_probab_prime_p, Base.GMP.libgmp) => __gmpz_probab_prime_p,
    (:__gmpz_realloc2, Base.GMP.libgmp) => __gmpz_realloc2,
    (:__gmpz_root, Base.GMP.libgmp) => __gmpz_root,
    (:__gmpz_rootrem, Base.GMP.libgmp) => __gmpz_rootrem,
    (:__gmpz_scan0, Base.GMP.libgmp) => __gmpz_scan0,
    (:__gmpz_scan1, Base.GMP.libgmp) => __gmpz_scan1,
    (:__gmpz_set, Base.GMP.libgmp) => __gmpz_set,
    (:__gmpz_set_d, Base.GMP.libgmp) => __gmpz_set_d,
    (:__gmpz_set_si, Base.GMP.libgmp) => __gmpz_set_si,
    (:__gmpz_set_str, Base.GMP.libgmp) => __gmpz_set_str,
    (:__gmpz_set_ui, Base.GMP.libgmp) => __gmpz_set_ui,
    (:__gmpz_setbit, Base.GMP.libgmp) => __gmpz_setbit,
    (:__gmpz_si_kronecker, Base.GMP.libgmp) => __gmpz_si_kronecker,
    (:__gmpz_sizeinbase, Base.GMP.libgmp) => __gmpz_sizeinbase,
    (:__gmpz_sqrt, Base.GMP.libgmp) => __gmpz_sqrt,
    (:__gmpz_sub, Base.GMP.libgmp) => __gmpz_sub,
    (:__gmpz_sub_ui, Base.GMP.libgmp) => __gmpz_sub_ui,
    (:__gmpz_tdiv_q, Base.GMP.libgmp) => __gmpz_tdiv_q,
    (:__gmpz_tdiv_qr, Base.GMP.libgmp) => __gmpz_tdiv_qr,
    (:__gmpz_tdiv_r, Base.GMP.libgmp) => __gmpz_tdiv_r,
    (:__gmpz_tstbit, Base.GMP.libgmp) => __gmpz_tstbit,
    (:__gmpz_ui_sub, Base.GMP.libgmp) => __gmpz_ui_sub,
    (:__gmpz_xor, Base.GMP.libgmp) => __gmpz_xor,
    (:mpfr_acos, Base.MPFR.libmpfr) => mpfr_acos,
    (:mpfr_acosh, Base.MPFR.libmpfr) => mpfr_acosh,
    (:mpfr_acosu, Base.MPFR.libmpfr) => mpfr_acosu,
    (:mpfr_add, Base.MPFR.libmpfr) => mpfr_add,
    (:mpfr_add_d, Base.MPFR.libmpfr) => mpfr_add_d,
    (:mpfr_add_si, Base.MPFR.libmpfr) => mpfr_add_si,
    (:mpfr_add_ui, Base.MPFR.libmpfr) => mpfr_add_ui,
    (:mpfr_add_z, Base.MPFR.libmpfr) => mpfr_add_z,
    (:mpfr_ai, Base.MPFR.libmpfr) => mpfr_ai,
    (:mpfr_asin, Base.MPFR.libmpfr) => mpfr_asin,
    (:mpfr_asinh, Base.MPFR.libmpfr) => mpfr_asinh,
    (:mpfr_asinu, Base.MPFR.libmpfr) => mpfr_asinu,
    (:mpfr_asprintf, Base.MPFR.libmpfr) => mpfr_asprintf,
    (:mpfr_atan, Base.MPFR.libmpfr) => mpfr_atan,
    (:mpfr_atan2, Base.MPFR.libmpfr) => mpfr_atan2,
    (:mpfr_atan2u, Base.MPFR.libmpfr) => mpfr_atan2u,
    (:mpfr_atanh, Base.MPFR.libmpfr) => mpfr_atanh,
    (:mpfr_atanu, Base.MPFR.libmpfr) => mpfr_atanu,
    (:mpfr_beta, Base.MPFR.libmpfr) => mpfr_beta,
    (:mpfr_cbrt, Base.MPFR.libmpfr) => mpfr_cbrt,
    (:mpfr_ceil, Base.MPFR.libmpfr) => mpfr_ceil,
    (:mpfr_clear_flags, Base.MPFR.libmpfr) => mpfr_clear_flags,
    (:mpfr_cmp_d, Base.MPFR.libmpfr) => mpfr_cmp_d,
    (:mpfr_cmp_si, Base.MPFR.libmpfr) => mpfr_cmp_si,
    (:mpfr_cmp_ui, Base.MPFR.libmpfr) => mpfr_cmp_ui,
    (:mpfr_cmp_z, Base.MPFR.libmpfr) => mpfr_cmp_z,
    (:mpfr_const_catalan, Base.MPFR.libmpfr) => mpfr_const_catalan,
    (:mpfr_const_euler, Base.MPFR.libmpfr) => mpfr_const_euler,
    (:mpfr_const_log2, Base.MPFR.libmpfr) => mpfr_const_log2,
    (:mpfr_const_pi, Base.MPFR.libmpfr) => mpfr_const_pi,
    (:mpfr_copysign, Base.MPFR.libmpfr) => mpfr_copysign,
    (:mpfr_cos, Base.MPFR.libmpfr) => mpfr_cos,
    (:mpfr_cosh, Base.MPFR.libmpfr) => mpfr_cosh,
    (:mpfr_cospi, Base.MPFR.libmpfr) => mpfr_cospi,
    (:mpfr_cosu, Base.MPFR.libmpfr) => mpfr_cosu,
    (:mpfr_coth, Base.MPFR.libmpfr) => mpfr_coth,
    (:mpfr_csc, Base.MPFR.libmpfr) => mpfr_csc,
    (:mpfr_csch, Base.MPFR.libmpfr) => mpfr_csch,
    (:mpfr_custom_get_size, Base.MPFR.libmpfr) => mpfr_custom_get_size,
    (:mpfr_d_div, Base.MPFR.libmpfr) => mpfr_d_div,
    (:mpfr_d_sub, Base.MPFR.libmpfr) => mpfr_d_sub,
    (:mpfr_digamma, Base.MPFR.libmpfr) => mpfr_digamma,
    (:mpfr_div, Base.MPFR.libmpfr) => mpfr_div,
    (:mpfr_div_d, Base.MPFR.libmpfr) => mpfr_div_d,
    (:mpfr_div_si, Base.MPFR.libmpfr) => mpfr_div_si,
    (:mpfr_div_ui, Base.MPFR.libmpfr) => mpfr_div_ui,
    (:mpfr_div_z, Base.MPFR.libmpfr) => mpfr_div_z,
    (:mpfr_divby0_p, Base.MPFR.libmpfr) => mpfr_divby0_p,
    (:mpfr_eint, Base.MPFR.libmpfr) => mpfr_eint,
    (:mpfr_equal_p, Base.MPFR.libmpfr) => mpfr_equal_p,
    (:mpfr_erangeflag_p, Base.MPFR.libmpfr) => mpfr_erangeflag_p,
    (:mpfr_erf, Base.MPFR.libmpfr) => mpfr_erf,
    (:mpfr_erfc, Base.MPFR.libmpfr) => mpfr_erfc,
    (:mpfr_exp, Base.MPFR.libmpfr) => mpfr_exp,
    (:mpfr_exp10, Base.MPFR.libmpfr) => mpfr_exp10,
    (:mpfr_exp2, Base.MPFR.libmpfr) => mpfr_exp2,
    (:mpfr_expm1, Base.MPFR.libmpfr) => mpfr_expm1,
    (:mpfr_fac_ui, Base.MPFR.libmpfr) => mpfr_fac_ui,
    (:mpfr_floor, Base.MPFR.libmpfr) => mpfr_floor,
    (:mpfr_fma, Base.MPFR.libmpfr) => mpfr_fma,
    (:mpfr_fmod, Base.MPFR.libmpfr) => mpfr_fmod,
    (:mpfr_free_str, Base.MPFR.libmpfr) => mpfr_free_str,
    (:mpfr_frexp, Base.MPFR.libmpfr) => mpfr_frexp,
    (:mpfr_gamma, Base.MPFR.libmpfr) => mpfr_gamma,
    (:mpfr_gamma_inc, Base.MPFR.libmpfr) => mpfr_gamma_inc,
    (:mpfr_get_emax, Base.MPFR.libmpfr) => mpfr_get_emax,
    (:mpfr_get_emax_max, Base.MPFR.libmpfr) => mpfr_get_emax_max,
    (:mpfr_get_emax_min, Base.MPFR.libmpfr) => mpfr_get_emax_min,
    (:mpfr_get_emin, Base.MPFR.libmpfr) => mpfr_get_emin,
    (:mpfr_get_emin_max, Base.MPFR.libmpfr) => mpfr_get_emin_max,
    (:mpfr_get_emin_min, Base.MPFR.libmpfr) => mpfr_get_emin_min,
    (:mpfr_get_exp, Base.MPFR.libmpfr) => mpfr_get_exp,
    (:mpfr_get_patches, Base.MPFR.libmpfr) => mpfr_get_patches,
    (:mpfr_get_prec, Base.MPFR.libmpfr) => mpfr_get_prec,
    (:mpfr_get_version, Base.MPFR.libmpfr) => mpfr_get_version,
    (:mpfr_get_z, Base.MPFR.libmpfr) => mpfr_get_z,
    (:mpfr_greater_p, Base.MPFR.libmpfr) => mpfr_greater_p,
    (:mpfr_greaterequal_p, Base.MPFR.libmpfr) => mpfr_greaterequal_p,
    (:mpfr_hypot, Base.MPFR.libmpfr) => mpfr_hypot,
    (:mpfr_inexflag_p, Base.MPFR.libmpfr) => mpfr_inexflag_p,
    (:mpfr_integer_p, Base.MPFR.libmpfr) => mpfr_integer_p,
    (:mpfr_j0, Base.MPFR.libmpfr) => mpfr_j0,
    (:mpfr_j1, Base.MPFR.libmpfr) => mpfr_j1,
    (:mpfr_jn, Base.MPFR.libmpfr) => mpfr_jn,
    (:mpfr_less_p, Base.MPFR.libmpfr) => mpfr_less_p,
    (:mpfr_lessequal_p, Base.MPFR.libmpfr) => mpfr_lessequal_p,
    (:mpfr_lgamma, Base.MPFR.libmpfr) => mpfr_lgamma,
    (:mpfr_lngamma, Base.MPFR.libmpfr) => mpfr_lngamma,
    (:mpfr_log, Base.MPFR.libmpfr) => mpfr_log,
    (:mpfr_log10, Base.MPFR.libmpfr) => mpfr_log10,
    (:mpfr_log1p, Base.MPFR.libmpfr) => mpfr_log1p,
    (:mpfr_log2, Base.MPFR.libmpfr) => mpfr_log2,
    (:mpfr_modf, Base.MPFR.libmpfr) => mpfr_modf,
    (:mpfr_mul, Base.MPFR.libmpfr) => mpfr_mul,
    (:mpfr_mul_2si, Base.MPFR.libmpfr) => mpfr_mul_2si,
    (:mpfr_mul_2ui, Base.MPFR.libmpfr) => mpfr_mul_2ui,
    (:mpfr_mul_d, Base.MPFR.libmpfr) => mpfr_mul_d,
    (:mpfr_mul_si, Base.MPFR.libmpfr) => mpfr_mul_si,
    (:mpfr_mul_ui, Base.MPFR.libmpfr) => mpfr_mul_ui,
    (:mpfr_mul_z, Base.MPFR.libmpfr) => mpfr_mul_z,
    (:mpfr_nanflag_p, Base.MPFR.libmpfr) => mpfr_nanflag_p,
    (:mpfr_neg, Base.MPFR.libmpfr) => mpfr_neg,
    (:mpfr_nextabove, Base.MPFR.libmpfr) => mpfr_nextabove,
    (:mpfr_nextbelow, Base.MPFR.libmpfr) => mpfr_nextbelow,
    (:mpfr_overflow_p, Base.MPFR.libmpfr) => mpfr_overflow_p,
    (:mpfr_pow, Base.MPFR.libmpfr) => mpfr_pow,
    (:mpfr_pow_si, Base.MPFR.libmpfr) => mpfr_pow_si,
    (:mpfr_pow_ui, Base.MPFR.libmpfr) => mpfr_pow_ui,
    (:mpfr_pow_z, Base.MPFR.libmpfr) => mpfr_pow_z,
    (:mpfr_remainder, Base.MPFR.libmpfr) => mpfr_remainder,
    (:mpfr_round, Base.MPFR.libmpfr) => mpfr_round,
    (:mpfr_roundeven, Base.MPFR.libmpfr) => mpfr_roundeven,
    (:mpfr_sec, Base.MPFR.libmpfr) => mpfr_sec,
    (:mpfr_sech, Base.MPFR.libmpfr) => mpfr_sech,
    (:mpfr_set, Base.MPFR.libmpfr) => mpfr_set,
    (:mpfr_set_d, Base.MPFR.libmpfr) => mpfr_set_d,
    (:mpfr_set_emax, Base.MPFR.libmpfr) => mpfr_set_emax,
    (:mpfr_set_emin, Base.MPFR.libmpfr) => mpfr_set_emin,
    (:mpfr_set_si, Base.MPFR.libmpfr) => mpfr_set_si,
    (:mpfr_set_str, Base.MPFR.libmpfr) => mpfr_set_str,
    (:mpfr_set_ui, Base.MPFR.libmpfr) => mpfr_set_ui,
    (:mpfr_set_z, Base.MPFR.libmpfr) => mpfr_set_z,
    (:mpfr_si_div, Base.MPFR.libmpfr) => mpfr_si_div,
    (:mpfr_si_sub, Base.MPFR.libmpfr) => mpfr_si_sub,
    (:mpfr_sin, Base.MPFR.libmpfr) => mpfr_sin,
    (:mpfr_sin_cos, Base.MPFR.libmpfr) => mpfr_sin_cos,
    (:mpfr_sinh, Base.MPFR.libmpfr) => mpfr_sinh,
    (:mpfr_sinpi, Base.MPFR.libmpfr) => mpfr_sinpi,
    (:mpfr_sinu, Base.MPFR.libmpfr) => mpfr_sinu,
    (:mpfr_snprintf, Base.MPFR.libmpfr) => mpfr_snprintf,
    (:mpfr_sqrt, Base.MPFR.libmpfr) => mpfr_sqrt,
    (:mpfr_strtofr, Base.MPFR.libmpfr) => mpfr_strtofr,
    (:mpfr_sub, Base.MPFR.libmpfr) => mpfr_sub,
    (:mpfr_sub_d, Base.MPFR.libmpfr) => mpfr_sub_d,
    (:mpfr_sub_si, Base.MPFR.libmpfr) => mpfr_sub_si,
    (:mpfr_sub_ui, Base.MPFR.libmpfr) => mpfr_sub_ui,
    (:mpfr_sub_z, Base.MPFR.libmpfr) => mpfr_sub_z,
    (:mpfr_tan, Base.MPFR.libmpfr) => mpfr_tan,
    (:mpfr_tanh, Base.MPFR.libmpfr) => mpfr_tanh,
    (:mpfr_tanpi, Base.MPFR.libmpfr) => mpfr_tanpi,
    (:mpfr_tanu, Base.MPFR.libmpfr) => mpfr_tanu,
    (:mpfr_trunc, Base.MPFR.libmpfr) => mpfr_trunc,
    (:mpfr_ui_div, Base.MPFR.libmpfr) => mpfr_ui_div,
    (:mpfr_ui_sub, Base.MPFR.libmpfr) => mpfr_ui_sub,
    (:mpfr_underflow_p, Base.MPFR.libmpfr) => mpfr_underflow_p,
    (:mpfr_y0, Base.MPFR.libmpfr) => mpfr_y0,
    (:mpfr_y1, Base.MPFR.libmpfr) => mpfr_y1,
    (:mpfr_yn, Base.MPFR.libmpfr) => mpfr_yn,
    (:mpfr_z_sub, Base.MPFR.libmpfr) => mpfr_z_sub,
    (:mpfr_zeta, Base.MPFR.libmpfr) => mpfr_zeta,
    (:pcre2_compile_8, Base.PCRE.PCRE_LIB) => pcre2_compile_8,
    (:pcre2_jit_compile_8, Base.PCRE.PCRE_LIB) => pcre2_jit_compile_8,
    (:pcre2_code_free_8, Base.PCRE.PCRE_LIB) => pcre2_code_free_8,
    (:pcre2_pattern_info_8, Base.PCRE.PCRE_LIB) => pcre2_pattern_info_8,
    (:pcre2_substring_number_from_name_8, Base.PCRE.PCRE_LIB) => pcre2_substring_number_from_name_8,
    (:pcre2_match_data_create_from_pattern_8, Base.PCRE.PCRE_LIB) => pcre2_match_data_create_from_pattern_8,
    (:pcre2_match_data_free_8, Base.PCRE.PCRE_LIB) => pcre2_match_data_free_8,
    (:pcre2_get_ovector_count_8, Base.PCRE.PCRE_LIB) => pcre2_get_ovector_count_8,
    (:pcre2_get_ovector_pointer_8, Base.PCRE.PCRE_LIB) => pcre2_get_ovector_pointer_8,
    (:pcre2_match_8, Base.PCRE.PCRE_LIB) => pcre2_match_8,
    (:pcre2_substring_length_bynumber_8, Base.PCRE.PCRE_LIB) => pcre2_substring_length_bynumber_8,
    (:pcre2_substring_copy_bynumber_8, Base.PCRE.PCRE_LIB) => pcre2_substring_copy_bynumber_8,
    (:pcre2_get_error_message_8, Base.PCRE.PCRE_LIB) => pcre2_get_error_message_8,
)
