# LoopVectorization, which the packages of images are written with
module TurboPrograms
using LoopVectorization
r(x) = round(x; sigdigits = 10) + 0.0
function dot_turbo(a, b); s = zero(eltype(a)); @turbo for i in eachindex(a, b); s += a[i] * b[i]; end; return s; end
function mul_turbo!(C, A, B); @turbo for i in axes(A, 1), j in axes(B, 2); c = zero(eltype(C)); for k in axes(A, 2); c += A[i, k] * B[k, j]; end; C[i, j] = c; end; return C; end
a1(n::Int64) = (v = [k / n for k in 1:37]; string(r(dot_turbo(v, reverse(v)))))
a2(n::Int64) = (A = [Float64(i * j % (n + 3)) for i in 1:5, j in 1:4]; string(mul_turbo!(zeros(5, 5), A, permutedims(A))))
a3(n::Int64) = (v = collect(1:20) .* n; w = similar(v); @turbo for i in eachindex(v); w[i] = ifelse(v[i] > 12, v[i], -v[i]); end; string(w))
a4(n::Int64) = (v = [k / n for k in 1:19]; string(r.(vmap(x -> x * x + 1, v)), " ", r(vmapreduce(abs2, +, v))))
a5(n::Int64) = (v = Float32[k + n for k in 1:23]; w = similar(v); @turbo w .= 2 .* v .+ 1; string(w))
end
