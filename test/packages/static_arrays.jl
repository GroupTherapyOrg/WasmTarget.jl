# StaticArrays: small arrays held as tuples, their algebra, and the mutable ones
module StaticArraysPrograms
using StaticArrays, LinearAlgebra
rd(x) = round.(x; digits = 9)
a1(n::Int64) = string(SVector(1.0, 2, n) .* 2, " ", sum(SVector(1, 2, n)))
a2(n::Int64) = (A = @SMatrix [1.0 2; 3 4.0+n]; v = SVector(1.0, n); string(A * v, " ", A', " ", tr(A), " ", det(A)))
a3(n::Int64) = (A = @SMatrix [4.0 1 0; 1 3.0+n 1; 0 1 2]; string(rd(inv(A)), " ", rd(A \ SVector(1.0, 2, 3))))
a4(n::Int64) = (v = MVector(1, 2, 3); v[2] += n; push = map(x -> x^2, v); string(v, " ", push, " ", maximum(v), " ", norm(SVector(3.0, 4.0n))))
a5(n::Int64) = (a = SVector(1.0, 0, 0); b = SVector(0.0, 1, n); string(cross(a, b), " ", dot(a, b), " ", normalize(b)))
function a6(n::Int64)
    p, v = SVector(0.0, 1.0), SVector(1.0, 0.0)
    for _ in 1:10n
        v = v - 0.01 * p
        p = p + 0.01 * v
    end
    return string(rd(p), " ", rd(v))
end
struct Body <: FieldVector{2,Float64}
    x::Float64
    y::Float64
end
a7(n::Int64) = (b = Body(1.0, n) + Body(2.0, 3); string(b.x, " ", b.y, " ", typeof(b) === Body))
a8(n::Int64) = (A = MMatrix{2,2,Float64}(undef); fill!(A, n); A[1, 2] = 7; string(SMatrix(A), " ", size(A), " ", SVector{2}(A[:, 1]), " ", vcat(SVector(1, 2), SVector(n))))
a9(n::Int64) = (vs = [SVector(i, i^2) for i in 1:n+1]; string(sum(vs), " ", reduce(hcat, vs), " ", reinterpret(reshape, Int, vs)))
end
