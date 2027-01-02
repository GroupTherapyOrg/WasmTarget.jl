# SparseArrays' own solvers, Julia's wrappers of SuiteSparse unchanged, with SuiteSparse given: the archive dev/clib/suitesparse.sh builds, which
# WASMTARGET_SUITESPARSE names (WasmTarget ships none)
module SparseSolverPrograms
using LinearAlgebra, SparseArrays
const LIBRARIES = ["libumfpack" => ENV["WASMTARGET_SUITESPARSE"]]
# a grid of k by k with wind across it: k^2 unknowns, not symmetric
function wind(k::Int, s::T) where {T}
    local I, J, V = Int[], Int[], T[]
    at(i, j) = (j - 1) * k + i
    for j in 1:k, i in 1:k
        push!(I, at(i, j)); push!(J, at(i, j)); push!(V, 4 + s)
        for (a, b, w) in ((i - 1, j, -1.5), (i + 1, j, -0.5), (i, j - 1, -1.2), (i, j + 1, -0.8))
            1 <= a <= k && 1 <= b <= k && (push!(I, at(i, j)); push!(J, at(a, b)); push!(V, T(w)))
        end
    end
    return sparse(I, J, V, k^2, k^2)
end
# a solution to eight digits, where it solves the system (its last digits are the processor's, which may add and multiply in one step)
digits(x::Real) = string(round(x; sigdigits = 8))
digits(x::Complex) = string(digits(real(x)), " ", digits(imag(x)))
solved(A, x, b) = norm(A * x - b) <= 1e-10 * norm(b) ? join((digits(x[i]) for i in 1:3:length(x)), ",") : "not solved"
l1(n::Int64) = (A = wind(10 + n, 0.1); b = [sin(i) for i in 1:size(A, 1)]; solved(A, lu(A) \ b, b))
l2(n::Int64) = (A = wind(5 + n, 0.1 + 0.5im); b = [cis(i) for i in 1:size(A, 1)]; solved(A, lu(A) \ b, b))
l3(n::Int64) = (A = wind(6, 0.1n); B = [sin(i + j) for i in 1:36, j in 1:3]; F = lu(A); string(solved(A, F \ B, B), " ", digits(det(F)), " ", size(F), " ", issuccess(F)))
l4(n::Int64) = (A = wind(6, 0.1n); F = lu(A); nonzeros(A) .*= 2; lu!(F, A); b = ones(36); string(solved(A, F \ b, b), " ", solved(A', F' \ b, b)))
l5(n::Int64) = (A = wind(5, 0.1n); F = lu(A); string(F.p, F.q, nnz(F.L), " ", nnz(F.U), " ", norm(F.L * F.U - (F.Rs .* A)[F.p, F.q]) < 1e-12))
l6(n::Int64) = (A = sparse([1, 2], [1, 1], [1.0, Float64(n)], 2, 2); try; string(lu(A).p); catch e; sprint(showerror, e); end)
l7(n::Int64) = (A = sparse(Int32[1, 2, 2], Int32[1, 1, 2], [2.0, 1.0, Float64(n)], 2, 2); string(lu(A) \ [1.0, 2.0]))
end
