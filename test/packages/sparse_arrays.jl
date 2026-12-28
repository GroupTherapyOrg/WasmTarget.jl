# SparseArrays: matrices held by their nonzero entries, their arithmetic and products
module SparseArraysPrograms
using SparseArrays, LinearAlgebra
chain(n) = spdiagm(-1 => fill(-1.0, n), 0 => fill(2.0, n + 1), 1 => fill(-1.0, n))
b1(n::Int64) = (A = sparse([1, 2, 3, 1], [1, 2, 3, 3], [1.0, 2, 3, n]); string(nnz(A), " ", A[1, 3], " ", Matrix(A), " ", findnz(A)))
b2(n::Int64) = (A = chain(n + 2); x = collect(1.0:n+3); string(A * x, " ", A' * x, " ", dot(x, A * x)))
b3(n::Int64) = (A = chain(n + 1); B = A * A + 2A - I; string(Matrix(B), " ", nnz(B), " ", issymmetric(B)))
b4(n::Int64) = (v = sparsevec([1, 4], [1.5, n], 5); string(v[4], " ", nnz(v), " ", collect(v .* 2), " ", dot(v, v)))
b5(n::Int64) = (A = chain(3); A[2, 3] = n; A[4, 1] = 5; string(nnz(A), " ", collect(rowvals(A)), " ", collect(nonzeros(A)), " ", sum(A; dims = 1)))
b6(n::Int64) = (A = chain(4); B = A[2:4, 1:3]; string(Matrix(B), " ", Matrix(kron(sparse(1.0I, 2, 2), B[1:2, 1:2])), " ", Matrix(transpose(A))))
b7(n::Int64) = (A = dropzeros(sparse([1.0 0 n; 0 0 2])); string(repr("text/plain", A)))
b8(n::Int64) = string(LowerTriangular(chain(n + 1)) \ ones(n + 2))
end
