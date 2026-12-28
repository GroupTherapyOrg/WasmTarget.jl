# LinearAlgebra, by OpenBLAS compiled to WebAssembly.
using LinearAlgebra

function main(n::Int64)
    A = [i == j ? 4.0 : 1 / (i + j) for i in 1:n, j in 1:n]
    b = ones(n)
    x = A \ b
    println("x = ", round.(x; digits = 4))
    println("residual ", norm(A * x - b) < 1e-12 ? "below 1e-12" : "too large")
    println("eigenvalues ", round.(eigvals(Symmetric(A)); digits = 4))
    show(stdout, MIME("text/plain"), round.(inv(A); digits = 3))
    println()
end
