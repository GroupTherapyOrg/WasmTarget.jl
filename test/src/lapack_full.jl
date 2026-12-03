# Differential tests for pure-Julia LAPACK kernels (dev/MARCH.md 2.3):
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

@noinline function bad_ccall_noinline(x::Float64)::Float64
    return ccall((:nonexistent_symbol_for_provenance_test, "libnonexistent_test"), Float64, (Float64,), x)
end
bad_ccall_entry(x::Float64)::Float64 = bad_ccall_noinline(x)
@inline bad_ccall_inline_leaf(x::Float64)::Float64 = ccall((:nonexistent_inlined_sym, "libnonexistent_test"), Float64, (Float64,), x)
bad_ccall_inlined_entry(x::Float64)::Float64 = bad_ccall_inline_leaf(x)

end # module LapackCases

@testset "Pure-Julia LAPACK kernels (WasmGC differential)" begin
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
