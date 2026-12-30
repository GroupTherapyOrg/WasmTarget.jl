# LinearAlgebra's calls of OpenBLAS and its LAPACK for which WasmTarget writes no port: the library itself, compiled for wasm32
# (dev/clib/openblas.sh), linked into the module (src/julia/wasm_link.jl), its operands copied to its memory and back. Numbers against
# native Julia's own OpenBLAS, whose kernels for this machine may round the last bits another way: so nine digits.
module LinkedLibraryTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Factors
using LinearAlgebra
r(x::Real) = string(round(x; digits = 9) + 0.0)
r(x::Complex) = string(r(real(x)), " ", r(imag(x)))
r(v::AbstractArray) = join([r(x) for x in v], ", ")
a1(n::Int64) = r(eigvals([2.0 n; 5 3]))
a2(n::Int64) = r(sort(eigvals([0.0 n 2; -1 0 3; 4 5 6]); by = x -> (real(x), imag(x))))
a3(n::Int64) = (F = eigen([9.0 1 2; 0 5 n; 1 0 2]); r(F.vectors * Diagonal(F.values) / F.vectors))
a4(n::Int64) = (F = schur([4.0 1 2; 0 3 n; 1 0 2]); r(F.Z * F.T * F.Z'))
a5(n::Int64) = r(Matrix(hessenberg([4.0 1 2; 0 3 n; 1 0 2])))
a6(n::Int64) = r(eigvals([1.0 2; 3 4], [2.0 0; 1 2 + n]))
a7(n::Int64) = r(eigvals(Float32[2 n; 5 3]) .÷ 1f-3)
a8(n::Int64) = (A = [Float64(mod(i * j + i, 6 + n)) for i in 1:40, j in 1:40]; r(sort(abs.(eigvals(A)))))
end

module Functions
using LinearAlgebra
using ..Factors: r
b1(n::Int64) = r(exp([0.0 n; -1 0]))
b2(n::Int64) = r(log([4.0 1; 1 2 + n]))
b3(n::Int64) = r(sqrt([4.0 1; 0.5 2 + n]))
b4(n::Int64) = r(sylvester([1.0 2; 3 4], [5.0 6; 7 8 + n], [1.0 0; 0 1]))
b5(n::Int64) = r(lyap([1.0 2; 3 4 + n], [1.0 0; 0 1]))
end

# complex numbers, a view of a larger matrix, two operands in one array, and a routine's refusal of an argument
module Operands
using LinearAlgebra
using ..Factors: r
c1(n::Int64) = r(eigvals([1.0+2im 3; 4im 4 + n]))
c2(n::Int64) = (A = zeros(4, 4); BLAS.syr!('U', 1.0, [1.0, n], view(A, 2:3, 2:3)); r(A))
c3(n::Int64) = (A = [1.0 2; 3 n]; BLAS.rot!(2, view(A, :, 1), 1, view(A, :, 2), 1, 0.6, 0.8); r(A))
c4(n::Int64) = (C = zeros(2, 2); BLAS.symm!('L', 'U', 1.0, [2.0 1; 5 n], [1.0 0; 2 1], 0.0, C); r(C))
# (LinearAlgebra's iamax keeps no hold on its array while OpenBLAS reads it, and natively answers wrong where nothing else does)
c5(n::Int64) = (x = [1.0, -2.0 * n, 3.0]; GC.@preserve x string(BLAS.iamax(x), " ", r(BLAS.asum(x))))
c6(n::Int64) = try LAPACK.gebal!('B', [1.0 NaN; n 2]); "taken" catch e; sprint(showerror, e) end
end

module LinearAlgebraCalls
using LinearAlgebra
asum(n::Int64)::Float64 = BLAS.asum([1.0, n])
values(n::Int64)::Float64 = abs(sum(eigvals([1.0 n; 2 3])))
end

@testset "LAPACK's factorizations answer as native Julia" begin
    texts_match(Factors; inputs = 1:3)
end

@testset "functions of a matrix answer as native Julia" begin
    texts_match(Functions; inputs = 1:3)
end

@testset "operands of a linked library" begin
    texts_match(Operands; inputs = 1:3)
end

@testset "only the functions a program calls are linked, each by its own type" begin
    local small, large = (length(W.compile(f, (Int64,))) for f in (n -> LinearAlgebraCalls.asum(n), n -> LinearAlgebraCalls.values(n)))
    @test small < large ÷ 4
    # LAPACK's ilaver gives an int, which Julia declares it does not
    @test W.LINKED_FUNCTIONS[:ilaver_] == "iii>i" && W.LINKED_FUNCTIONS[:dgemm_] == "iiiiiiiiiiiii>"
    @test W.linked_function(:dgemm_64_, "@rpath/libblastrampoline.5.dylib") === :dgemm_
    @test W.linked_function(:no_such_routine_64_, "libblastrampoline") === nothing
    @test W.linked_function(:dgemm_64_, "libother") === nothing
end

module OwnMemory
using WasmTarget: linear_mem_store_f32!, linear_mem_load_f32
b1(n::Int64) = (linear_mem_store_f32!(Int32(0), Float32(n)); m = match(r"(\d+)", string(n)); m === nothing ? -1.0f0 : linear_mem_load_f32(Int32(0)))
end
@testset "a program with a memory of its own links a library beside it" begin
    @test W.compile(OwnMemory.b1, (Int64,)) isa Vector{UInt8}
end

end # module
