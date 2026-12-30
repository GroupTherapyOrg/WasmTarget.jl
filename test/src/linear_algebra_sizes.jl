# What LinearAlgebra's BLAS and LAPACK functions say of arguments that do not fit together: sizes that do not agree, a matrix
# that is not square, a flag that is none of theirs. The ports in src/patch/linearalgebra.jl check them as LinearAlgebra's own
# wrappers do before they call the library: the same exception, with the same message, which a program can catch.
module LinearAlgebraSizesTest
using Test, WasmTarget
const W = WasmTarget

include(joinpath(@__DIR__, "..", "programs.jl"))

module Sizes
using LinearAlgebra
using LinearAlgebra: BLAS, LAPACK
# what a call throws, in words, or what it answers
said(f::F) where {F} = try; string("ok ", f()); catch e; e isa DimensionMismatch ? string("DM ", e.msg) : e isa ArgumentError ? string("AE ", e.msg) : e isa BoundsError ? "BE" : e isa LinearAlgebra.LAPACKException ? "LE" : e isa LinearAlgebra.SingularException ? "SE" : "other"; end
m(r, c) = Float64[i + 2j + (i == j ? 9 : 0) for i in 1:r, j in 1:c]
v(n) = Float64[i for i in 1:n]
function a1(n::Int64)
    io = IOBuffer()
    println(io, "gemm1 ", said(() -> sum(BLAS.gemm!('N', 'N', 1.0, m(n, n), m(n + 1, n), 0.0, m(n, n)))))
    println(io, "gemm2 ", said(() -> sum(BLAS.gemm!('N', 'N', 1.0, m(n, n), m(n, n), 0.0, m(n + 1, n)))))
    println(io, "gemm3 ", said(() -> sum(BLAS.gemm!('T', 'N', 1.0, m(n, n), m(n, n), 0.0, m(n, n - 1)))))
    println(io, "gemm4 ", said(() -> sum(BLAS.gemm('N', 'N', 1.0, m(n, n), m(n + 1, n)))))
    println(io, "gemv1 ", said(() -> sum(BLAS.gemv!('N', 1.0, m(n, n), v(n + 1), 0.0, v(n)))))
    println(io, "gemv2 ", said(() -> sum(BLAS.gemv!('T', 1.0, m(n, n + 1), v(n), 0.0, v(n + 2)))))
    println(io, "gemv3 ", said(() -> sum(BLAS.gemv!('C', 1.0, m(n, n + 1), v(n - 1), 0.0, v(n + 1)))))
    println(io, "gemv4 ", said(() -> sum(BLAS.gemv!('N', 1.0, m(n, n), v(n), 0.0, v(n + 1)))))
    println(io, "trsv ", said(() -> sum(BLAS.trsv!('U', 'N', 'N', m(n, n), v(n + 1)))))
    println(io, "trsv2 ", said(() -> sum(BLAS.trsv!('U', 'N', 'N', m(n, n + 1), v(n)))))
    println(io, "trsm ", said(() -> sum(BLAS.trsm!('L', 'U', 'N', 'N', 1.0, m(n, n), m(n + 1, 2)))))
    println(io, "trsm2 ", said(() -> sum(BLAS.trsm!('R', 'U', 'N', 'N', 1.0, m(n, n), m(2, n + 1)))))
    println(io, "trsm3 ", said(() -> sum(BLAS.trsm!('L', 'X', 'N', 'N', 1.0, m(n, n), m(n, 2)))))
    println(io, "syrk ", said(() -> sum(BLAS.syrk!('U', 'N', 1.0, m(n, n), 0.0, m(n + 1, n + 1)))))
    println(io, "syrk2 ", said(() -> sum(BLAS.syrk!('U', 'N', 1.0, m(n, n), 0.0, m(n, n + 1)))))
    println(io, "axpy ", said(() -> sum(BLAS.axpy!(2.0, v(n), v(n + 1)))))
    println(io, "axpby ", said(() -> sum(BLAS.axpby!(2.0, v(n), 3.0, v(n + 1)))))
    println(io, "dot ", said(() -> BLAS.dot(v(n), v(n + 1))))
    # and sizes that agree
    println(io, "good1 ", said(() -> sum(BLAS.gemm!('T', 'N', 1.0, m(n, n), m(n, n + 1), 0.0, m(n, n + 1)))))
    println(io, "good2 ", said(() -> sum(BLAS.gemv!('T', 1.0, m(n, n + 1), v(n), 0.0, v(n + 1)))))
    println(io, "good3 ", said(() -> round(sum(BLAS.trsm!('R', 'U', 'N', 'N', 1.0, m(n, n), m(2, n))); digits = 8)))
    println(io, "good4 ", said(() -> round(sum(BLAS.trsv!('L', 'T', 'U', m(n, n), v(n))); digits = 8)))
    return String(take!(io))
end
function a2(n::Int64)
    io = IOBuffer()
    p = collect(Int64, 1:n)
    println(io, "getrs ", said(() -> sum(LAPACK.getrs!('N', m(n, n), p, m(n + 1, 2)))))
    println(io, "getrs2 ", said(() -> sum(LAPACK.getrs!('N', m(n, n), p[1:n-1], m(n, 2)))))
    println(io, "getrs3 ", said(() -> sum(LAPACK.getrs!('N', m(n, n + 1), p, m(n, 2)))))
    println(io, "gesv ", said(() -> sum(LAPACK.gesv!(m(n, n), m(n + 1, 1))[1])))
    println(io, "potrf ", said(() -> sum(LAPACK.potrf!('U', m(n, n + 1))[1])))
    println(io, "potrs ", said(() -> sum(LAPACK.potrs!('U', m(n, n), m(n + 1, 1)))))
    println(io, "posv ", said(() -> sum(LAPACK.posv!('U', m(n, n), m(n + 1, 1))[2])))
    println(io, "getri ", said(() -> sum(LAPACK.getri!(m(n, n + 1), p))))
    println(io, "getri2 ", said(() -> sum(LAPACK.getri!(m(n, n), p[1:n-1]))))
    println(io, "trtri ", said(() -> sum(LAPACK.trtri!('U', 'N', m(n, n + 1)))))
    println(io, "trtrs ", said(() -> sum(LAPACK.trtrs!('U', 'N', 'N', m(n, n), m(n + 1, 1)))))
    println(io, "sytrs ", said(() -> sum(LAPACK.sytrs!('U', m(n, n), p, m(n + 1, 1)))))
    println(io, "sytrf ", said(() -> sum(LAPACK.sytrf!('U', m(n, n + 1))[1])))
    println(io, "syev ", said(() -> length(LAPACK.syev!('N', 'U', m(n, n + 1)))))
    println(io, "ormqr ", said(() -> sum(LAPACK.ormqr!('L', 'N', m(n, n), v(n), m(n + 1, 2)))))
    println(io, "ormqr2 ", said(() -> sum(LAPACK.ormqr!('R', 'N', m(n, n), v(n), m(2, n + 1)))))
    println(io, "ormqr3 ", said(() -> sum(LAPACK.ormqr!('L', 'N', m(n, n), v(n + 1), m(n, 2)))))
    println(io, "gemqrt ", said(() -> sum(LAPACK.gemqrt!('L', 'N', m(n, n), m(n, n), m(n + 1, 2)))))
    println(io, "geqrt ", said(() -> sum(LAPACK.geqrt!(m(n, n), m(n + 1, n - 1))[1])))
    println(io, "geqrf ", said(() -> sum(LAPACK.geqrf!(m(n, n), v(n + 1))[2])))
    println(io, "geqp3 ", said(() -> sum(LAPACK.geqp3!(m(n, n), p[1:n-1], v(n))[1])))
    println(io, "gtsv ", said(() -> sum(LAPACK.gtsv!(v(n), v(n), v(n - 1), m(n, 1)))))
    println(io, "gtsv2 ", said(() -> sum(LAPACK.gtsv!(v(n - 1), v(n), v(n - 1), m(n + 1, 1)))))
    println(io, "gttrf ", said(() -> sum(LAPACK.gttrf!(v(n), v(n), v(n - 1))[2])))
    println(io, "tzrzf ", said(() -> sum(LAPACK.tzrzf!(m(n + 1, n))[1])))
    println(io, "getrs4 ", said(() -> sum(LAPACK.getrs!('n', m(n, n), p, m(n, 2)))))
    println(io, "trtrs2 ", said(() -> sum(LAPACK.trtrs!('U', 'N', 'X', m(n, n), m(n, 1)))))
    println(io, "ormqr4 ", said(() -> sum(LAPACK.ormqr!('X', 'N', m(n, n), v(n), m(n, 2)))))
    println(io, "syev2 ", said(() -> length(LAPACK.syev!('X', 'U', m(n, n)))))
    println(io, "syevr ", said(() -> length(LAPACK.syevr!('N', 'I', 'U', m(n, n), 0.0, 0.0, 2, n + 1, -1.0)[1])))
    println(io, "gesdd ", said(() -> length(LAPACK.gesdd!('X', m(n, n))[2])))
    println(io, "gesvd ", said(() -> length(LAPACK.gesvd!('O', 'O', m(n, n))[2])))
    println(io, "gttrs ", said(() -> sum(LAPACK.gttrs!('N', v(n - 1), v(n), v(n - 1), v(n - 2), p, m(n + 1, 1)))))
    println(io, "good5 ", said(() -> round(sum(LAPACK.gtsv!(v(n - 1), v(n) .+ 4, v(n - 1), m(n, 1))); digits = 8)))
    println(io, "good6 ", said(() -> round(sum(LAPACK.gesv!(m(n, n), m(n, 2))[1]); digits = 8)))
    println(io, "good7 ", said(() -> round(sum(LAPACK.gesdd!('S', m(n, n))[2]); digits = 8)))
    # a zero on the diagonal is found before anything is solved, the first of them, with no column to solve for too
    println(io, "trtrs3 ", said(() -> sum(UpperTriangular([0.0 1.0; 0.0 n]) \ zeros(2, 0))))
    println(io, "trtrs4 ", said(() -> sum(UpperTriangular([0.0 1.0; 0.0 0.0]) \ Float64[n, 2.0])))
    println(io, "trtrs5 ", said(() -> sum(LowerTriangular([0.0 0.0; 1.0 0.0])' \ Float64[n, 2.0])))
    println(io, "trtrs6 ", (local b = Float64[n, 2.0]; said(() -> LAPACK.trtrs!('U', 'N', 'N', [0.0 1.0; 0.0 2.0], b)); b))
    println(io, "trtri3 ", (local a = [2.0 1.0; 0.0 0.0]; said(() -> LAPACK.trtri!('U', 'N', a)); a), (local b = [0.0 0.0; Float64(n) 0.0]; try; LAPACK.trtri!('L', 'N', b); catch e; e isa LinearAlgebra.LAPACKException ? e.info : 0; end), b)
    println(io, "getri3 ", said(() -> LAPACK.getri!([2.0 1.0; 0.0 0.0], [1, 2])), said(() -> sum(inv(LowerTriangular([0.0 0.0; Float64(n) 0.0])))))
    println(io, "gesv3 ", said(() -> LAPACK.gesv!(Float64[n 2n; 2n 4n], [1.0, 2.0])), said(() -> (LAPACK.gesv!([NaN 1.0; 1.0 n], [1.0, 2.0]); "a NaN is let through")), said(() -> LAPACK.posv!('U', Float64[n 2n; 2n n], [1.0, 2.0])))
    println(io, "geqrt0 ", said(() -> LAPACK.geqrt!(m(n, n), zeros(0, n))), said(() -> size(LAPACK.geqrt!(zeros(0, n), zeros(0, n))[1])))
    println(io, "trtri2 ", said(() -> sum(LAPACK.trtri!('X', 'N', m(n, n)))))
    return String(take!(io))
end
end
# numbers whose inverse overflows: finite answers, right to the six digits such numbers have (OpenBLAS's `lu` of such numbers has fewer, so what is known is asked)
module Tiny
using LinearAlgebra
near(a, b) = abs(a - b) <= 1e-6 * abs(b)
l1(n::Int64) = (x = n * 1e-315; near(([x x; x 3x] \ [x, x])[1], 1.0) && near(abs(Matrix(qr([x x; x 2x]).R)[2, 2]) / x, sqrt(0.5)) ? "right" : "wrong")
l2(n::Int64) = (x = n * 1f-40; F = lu([x 2x; 3x x]); abs(F.L[2, 1] - 1f0 / 3) < 1f-4 && abs(abs(Matrix(qr([x x; x 2x]).Q)[2, 1]) - sqrt(0.5f0)) < 1f-4 ? "right" : "wrong")
l3(n::Int64) = (x = n * 1e-315; near(abs(Matrix(qr(ComplexF64[x x*im; x 2x]).R)[1, 1]) / x, sqrt(2.0)) ? "right" : "wrong")
end
@testset "matrices of the smallest numbers" begin
    for f in (Tiny.l1, Tiny.l2, Tiny.l3)
        local r = only(Main.WTChild.run_cases([Main.WTChild.RunCase(string(f), WasmTarget.compile(n -> Int64(f(n) == "right"), (Int64,)), (Int64(1),), Int64(1))]))
        @test r.ok || (@info r.why; false)
    end
end
@testset "BLAS and LAPACK check their arguments as native Julia" begin
    texts_match(Sizes; inputs = 2:4)
end
end
