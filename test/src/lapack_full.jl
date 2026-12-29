# LAPACK's routines, those in Julia and those linked, against native (dev/MARCH.md 2.3):
# trtri!, getri!, geqp3!, tzrzf!, ormrz!, laic1!, sytrf!, sytrs!, gttrf!, gttrs!, gtsv!, gesv!, posv!
# plus upgraded code provenance diagnostics (at func@file:line | stmt %k (Kind) | via ...).
module LapackFullTest
using Test, WasmTarget, LinearAlgebra
const W = WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WTChild = Main.WTChild

module LapackCases
using LinearAlgebra

function solve_square_f64()::Int64
    A = Float64[4.0 1.0 2.0; 1.0 3.0 0.5; 2.0 0.5 5.0]
    b = Float64[1.0, 2.0, 3.0]
    x = A \ b
    err = norm(A * x - b)
    return err < 1e-11 ? round(Int64, (x[1] + 2.0 * x[2] + 3.0 * x[3]) * 1e6) : Int64(-1)
end

function solve_square_c64()::Int64
    A = ComplexF64[4.0+1.0im 1.0-0.5im; 0.5+0.2im 3.0-1.0im]
    b = ComplexF64[1.0+2.0im, 3.0-1.0im]
    x = A \ b
    err = norm(A * x - b)
    return err < 1e-11 ? round(Int64, (real(x[1]) + imag(x[2])) * 1e6) : Int64(-1)
end

function solve_overdetermined_f64()::Int64
    A = Float64[1.0 2.0; 3.0 4.0; 5.0 6.5; 7.0 8.0]
    b = Float64[1.0, 2.0, 3.0, 4.5]
    x = A \ b
    # Normal equations residual A'*(A*x - b) == 0
    err = norm(A' * (A * x - b))
    return err < 1e-10 ? round(Int64, (x[1] + x[2]) * 1e6) : Int64(-1)
end

function solve_underdetermined_f64()::Int64
    A = Float64[1.0 2.0 3.0 4.0; 2.0 1.0 0.5 3.0]
    b = Float64[5.0, 6.0]
    x = A \ b
    err = norm(A * x - b)
    return err < 1e-10 ? round(Int64, sum(x) * 1e6) : Int64(-1)
end

function solve_underdetermined_c64()::Int64
    A = ComplexF64[1.0+1.0im 2.0-0.5im 3.0+0.2im 4.0-1.0im; 2.0-0.3im 1.0+1.5im 0.5-0.2im 3.0+0.7im]
    b = ComplexF64[5.0+1.0im, 6.0-2.0im]
    x = A \ b
    err = norm(A * x - b)
    return err < 1e-10 ? round(Int64, real(sum(x)) * 1e6) : Int64(-1)
end

to_six(x) = round(Int64, 1e6x)
# (badly scaled: a small block beside a large number; nearly dependent columns; a rank estimate and a complex trapezoid by hand)
scaled32(n::Int64)::Int64 = to_six(eigvals(Symmetric(Float32[1f7 0 0; 0 2 -n; 0 -n 2]))[1])
scaled64(n::Int64)::Int64 = to_six((e = eigen(Symmetric(Float64[1e16 0 0; 0 2 -n/2; 0 -n/2 2])); e.values[1] + 10e.values[2] + 100abs(e.vectors[2, 1])))
dependent(n::Int64)::Int64 = to_six((A = [1.0 2 3; 4 5 6; 7 8 9 + 10.0^-(2n); 1 1 1]; F = qr(A, ColumnNorm()); x = A \ [1.0, 2, 3, 4]; norm(A * x - [1.0, 2, 3, 4]) + sum(F.p .* (1:3)) + rank(A)))
estimate(n::Int64)::Int64 = to_six((r = LAPACK.laic1!(1 + n % 2, [1.0], 1.0, [0.4], 0.3n); r[1] + 10r[2] + 100r[3]))
trapezoid(n::Int64)::Int64 = to_six((A = ComplexF64[n+1.0im 1.0 2.0im; 0 2.0-n*im 1.0+1im]; (R, tau) = LAPACK.tzrzf!(copy(A)); C = [UpperTriangular(R[:, 1:2]) \ ComplexF64[1, 2im]; 0.0im;;]; LAPACK.ormrz!('L', 'C', R, tau, C); norm(A * C - ComplexF64[1, 2im]) + real(sum(C))))
unset(n::Int64)::Int64 = (x = Ref{ComplexF64}(); y = x[]; x[] = n; (y isa ComplexF64) + to_six(real(x[])))
signs(n::Int64)::Int64 = to_six((F = svd([1.0 2; 3 n; 5 6]); e = eigen(Symmetric([2.0 1; 1 n])); F.U[1, 1] + 10F.Vt[2, 1] + 100e.vectors[1, 1] + 1000e.vectors[2, 2]))

function inv_general_f64()::Int64
    A = Float64[4.0 1.0 2.0; 1.0 3.0 0.5; 2.0 0.5 5.0]
    Ai = inv(A)
    err = norm(A * Ai - Matrix{Float64}(I, 3, 3))
    return err < 1e-11 ? round(Int64, tr(Ai) * 1e6) : Int64(-1)
end

function inv_triangular_f64()::Int64
    U = UpperTriangular(Float64[2.0 1.0 3.0; 0.0 4.0 1.5; 0.0 0.0 5.0])
    Ui = inv(U)
    err = norm(Matrix(U) * Matrix(Ui) - Matrix{Float64}(I, 3, 3))
    return err < 1e-11 ? round(Int64, sum(Ui) * 1e6) : Int64(-1)
end

function solve_symmetric_bk_f64()::Int64
    # Indefinite symmetric matrix requiring 2x2 Bunch-Kaufman pivot
    A = Symmetric(Float64[0.0 2.0 1.0; 2.0 0.0 3.0; 1.0 3.0 0.5])
    b = Float64[1.0, -2.0, 4.0]
    F = bunchkaufman(A)
    x = F \ b
    err = norm(Matrix(A) * x - b)
    return err < 1e-10 ? round(Int64, sum(x) * 1e6) : Int64(-1)
end

function solve_tridiagonal_f64()::Int64
    dl = Float64[1.0, 2.0, 1.5]
    d  = Float64[4.0, 5.0, 6.0, 4.5]
    du = Float64[0.5, 1.0, 2.0]
    T = Tridiagonal(dl, d, du)
    b = Float64[1.0, 2.0, 3.0, 4.0]
    x = T \ b
    err = norm(Matrix(T) * x - b)
    return err < 1e-11 ? round(Int64, sum(x) * 1e6) : Int64(-1)
end

function qr_pivoted_f64()::Int64
    A = Float64[1.0 2.0 3.0; 4.0 5.0 6.5; 7.0 8.0 9.0; 2.0 1.0 4.0]
    F = qr(A, ColumnNorm())
    b = Float64[1.0, 2.0, 3.0, 4.0]
    x = F \ b
    err = norm(A' * (A * x - b))
    return err < 1e-10 ? round(Int64, sum(x) * 1e6) : Int64(-1)
end

function lapack_gesv_posv_f64()::Int64
    A = Float64[4.0 1.0; 1.0 3.0]
    b = Float64[1.0, 2.0]
    x1, _, _ = LAPACK.gesv!(copy(A), copy(b))
    _, x2 = LAPACK.posv!('U', copy(A), copy(b))
    err = norm(x1 - x2) + norm(A * x1 - b)
    return err < 1e-11 ? round(Int64, (x1[1] + x2[2]) * 1e6) : Int64(-1)
end

function lapack_gtsv_f64()::Int64
    dl = Float64[1.0, 2.0]
    d  = Float64[4.0, 5.0, 6.0]
    du = Float64[0.5, 1.0]
    b  = Float64[1.0, 2.0, 3.0]
    A  = Matrix(Tridiagonal(copy(dl), copy(d), copy(du)))
    x  = LAPACK.gtsv!(dl, d, du, copy(b))
    err = norm(A * x - b)
    return err < 1e-11 ? round(Int64, sum(x) * 1e6) : Int64(-1)
end

function solve_hermitian_bk_c64()::Int64
    A = Hermitian(ComplexF64[0.0+0.0im 2.0+1.0im 1.0-0.5im; 2.0-1.0im 0.0+0.0im 3.0+0.2im; 1.0+0.5im 3.0-0.2im 0.5+0.0im])
    b = ComplexF64[1.0+0.5im, -2.0+1.0im, 4.0-0.5im]
    F = bunchkaufman(A)
    x = F \ b
    err = norm(Matrix(A) * x - b)
    return err < 1e-10 ? round(Int64, (real(sum(x)) + imag(sum(x))) * 1e6) : Int64(-1)
end

function lapack_soundness_edge_cases()::Int64
    local score = Int64(0)
    # C8: norm/BLAS.nrm2 with Inf / NaN (note OpenBLAS nrm2([Inf,Inf]) returns NaN on macOS; norm returns Inf)
    isinf(LinearAlgebra.norm([Inf, Inf])) && (score += Int64(1))
    isnan(LinearAlgebra.BLAS.nrm2([Inf, NaN])) && (score += Int64(2))
    # C9: small-scale Symmetric eigen
    local ev = LinearAlgebra.eigen(LinearAlgebra.Symmetric([1e-12 2e-13; 2e-13 3e-12]))
    (abs(ev.values[1] + ev.values[2] - 4e-12) < 1e-16) && (score += Int64(4))
    # H4: Float32 large-scale tall SVD without overflow
    local F = LinearAlgebra.svd(Float32[1f20 2f20; 3f20 4f20; 5f20 6f20])
    (isfinite(F.S[1]) && F.S[1] > 8f20) && (score += Int64(8))
    # H6: gesvd!('O', 'S', A) returns non-empty U (A overwritten)
    local U, S, Vt = LinearAlgebra.LAPACK.gesvd!('O', 'S', copy([1.0 2.0; 3.0 4.0; 5.0 6.0]))
    (size(U) == (3, 2) && S[1] > 8.0) && (score += Int64(16))
    # H7: singular gttrf! throws LAPACKException
    try
        LinearAlgebra.LAPACK.gttrf!([0.0], [0.0, 1.0], [0.0])
    catch e
        (e isa LinearAlgebra.LAPACKException) && (score += Int64(32))
    end
    # C7: lowercase char flag accepted & invalid char flag throws ArgumentError
    local y = zeros(2)
    LinearAlgebra.BLAS.gemv!('n', 1.0, [1.0 2.0; 3.0 4.0], [1.0, 1.0], 0.0, y)
    (y[1] == 3.0 && y[2] == 7.0) && (score += Int64(64))
    try
        LinearAlgebra.LAPACK.potrf!('Z', [1.0 0.0; 0.0 1.0])
    catch e
        (e isa ArgumentError) && (score += Int64(128))
    end
    return score
end

@noinline function bad_ccall_noinline(x::Float64)::Float64
    return ccall((:nonexistent_symbol_for_provenance_test, "libnonexistent_test"), Float64, (Float64,), x)
end
bad_ccall_entry(x::Float64)::Float64 = bad_ccall_noinline(x)
@inline bad_ccall_inline_leaf(x::Float64)::Float64 = ccall((:nonexistent_inlined_sym, "libnonexistent_test"), Float64, (Float64,), x)
bad_ccall_inlined_entry(x::Float64)::Float64 = bad_ccall_inline_leaf(x)

end # module LapackCases

@testset "LAPACK's routines answer as native Julia's" begin
    local cases = WTChild.RunCase[]
    function add_case(label::String, fn, sig)
        local raw = W.compile(Entry(fn, sig); config = Config(; optimize = false))
        local opt = W.compile(Entry(fn, sig); config = Config(; optimize = true))
        push!(cases, WTChild.RunCase(label, raw, opt, (), fn(), String(nameof(fn))))
    end

    add_case("solve_square_f64", LapackCases.solve_square_f64, ())
    add_case("solve_square_c64", LapackCases.solve_square_c64, ())
    add_case("solve_overdetermined_f64", LapackCases.solve_overdetermined_f64, ())
    add_case("solve_underdetermined_f64", LapackCases.solve_underdetermined_f64, ())
    add_case("solve_underdetermined_c64", LapackCases.solve_underdetermined_c64, ())
    add_case("inv_general_f64", LapackCases.inv_general_f64, ())
    add_case("inv_triangular_f64", LapackCases.inv_triangular_f64, ())
    add_case("solve_symmetric_bk_f64", LapackCases.solve_symmetric_bk_f64, ())
    add_case("solve_hermitian_bk_c64", LapackCases.solve_hermitian_bk_c64, ())
    add_case("solve_tridiagonal_f64", LapackCases.solve_tridiagonal_f64, ())
    add_case("qr_pivoted_f64", LapackCases.qr_pivoted_f64, ())
    add_case("lapack_gesv_posv_f64", LapackCases.lapack_gesv_posv_f64, ())
    add_case("lapack_gtsv_f64", LapackCases.lapack_gtsv_f64, ())
    add_case("lapack_soundness_edge_cases", LapackCases.lapack_soundness_edge_cases, ())

    for f in (LapackCases.scaled32, LapackCases.scaled64, LapackCases.dependent, LapackCases.estimate, LapackCases.trapezoid, LapackCases.signs, LapackCases.unset)
        local plain, optimized = W.compile(f, (Int64,); optimize = false), W.compile(f, (Int64,))
        for n in 1:3; push!(cases, WTChild.RunCase("$f($n)", plain, (n,), WTChild.native_answer(f, (n,)); optimized)); end
    end

    for r in WTChild.run_cases(cases)
        @test (r.label => r.why) == (r.label => "")
    end
end

@testset "Code provenance diagnostics (source + stmt + call chain)" begin
    err_msg = try
        W.compile(Entry(LapackCases.bad_ccall_entry, (Float64,)))
        ""
    catch e
        sprint(showerror, e)
    end
    @test occursin("at bad_ccall_noinline@", err_msg)
    @test occursin("stmt %", err_msg)
    @test occursin("NirForeignCall", err_msg)
    @test occursin("via bad_ccall_entry -> bad_ccall_noinline", err_msg)
    @test occursin(":nonexistent_symbol_for_provenance_test in libnonexistent_test", err_msg)

    err_inl = try
        W.compile(Entry(LapackCases.bad_ccall_inlined_entry, (Float64,)))
        ""
    catch e
        sprint(showerror, e)
    end
    @test occursin("at bad_ccall_inline_leaf@", err_inl)
    @test occursin("[inlined] <- bad_ccall_inlined_entry@", err_inl)
    @test occursin(":nonexistent_inlined_sym in libnonexistent_test", err_inl)
end

end # module LapackFullTest
