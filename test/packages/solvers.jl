# LinearSolve and NonlinearSolve, and an explicit solver of high order
module SolverPrograms
using LinearSolve, NonlinearSolve, OrdinaryDiffEqVerner, LinearAlgebra
r(x) = round(x; sigdigits = 7) + 0.0
matrix(n::Int64) = [4.0 1 0; 1 3 + n 1; 0 1 5]
a1(n::Int64) = string(r.(solve(LinearProblem(matrix(n), [1.0, 2, 3])).u))
a2(n::Int64) = string(r.(solve(LinearProblem(matrix(n), [1.0, 2, 3]), LUFactorization()).u))
a3(n::Int64) = string(r.(solve(LinearProblem(matrix(n), [1.0, 2, 3]), QRFactorization()).u))
a4(n::Int64) = string(r.(solve(LinearProblem(matrix(n), [1.0, 2, 3]), KrylovJL_GMRES()).u))
a5(n::Int64) = (A = [Float64(i == j ? 30 + n : mod(i * j, 7)) for i in 1:25, j in 1:25]; string(r.(solve(LinearProblem(A, collect(1.0:25))).u)))
square(u, p) = u .* u .- p
b1(n::Int64) = string(r.(solve(NonlinearProblem(square, [1.0, 1.5], 1.0 + n), NewtonRaphson(autodiff = AutoForwardDiff(chunksize = 2))).u))
b2(n::Int64) = string(r.(solve(NonlinearProblem(square, [1.0, 1.5], 1.0 + n), TrustRegion()).u))
b3(n::Int64) = string(r.(solve(NonlinearProblem(square, [1.0, 1.5], 1.0 + n), NewtonRaphson(autodiff = AutoFiniteDiff())).u))
# how many derivatives a pass carries is picked by the length, as the program runs
b4(n::Int64) = string(r.(solve(NonlinearProblem(square, [1.0, 1.5], 1.0 + n), NewtonRaphson()).u))
c1(n::Int64) = (s = solve(ODEProblem((u, p, t) -> -p * u, 1.0, (0.0, 1.0), 0.5n), Vern7(); reltol = 1e-9, abstol = 1e-9); string(r(s.u[end]), " ", length(s.t)))
end
