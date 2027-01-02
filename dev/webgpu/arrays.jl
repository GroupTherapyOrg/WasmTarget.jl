include("live.jl"); using LinearAlgebra, Random, Statistics
Random.seed!(2); tried = 0
macro same(ex); quote; try; (a, b) = $(esc(ex)); ok = a isa AbstractArray ? size(a) == size(b) && all(isapprox.(a, b; rtol = 1f-4, atol = 1f-5)) : isapprox(a, b; rtol = 1f-4); ok || println("      ", first(repr(a isa AbstractArray ? a[1:min(end,6)] : a), 150), " not ", first(repr(b isa AbstractArray ? b[1:min(end,6)] : b), 150)); println(ok ? "ok    " : "WRONG ", $(string(ex))); catch e; println("FAIL  ", $(string(ex)), "\n      ", first(sprint(showerror, e), 300)); end; end; end
x = rand(Float32, 1000); y = rand(Float32, 1000); A = rand(Float32, 40, 30); B = rand(Float32, 30, 20); gx, gy, gA, gB = WebGPUArray.((x, y, A, B)); n = rand(-50:50, 333); gn = WebGPUArray(n)
@same Array(gx), x
@same Array(gx .+ 2f0 .* sin.(gy) .^ 2), x .+ 2f0 .* sin.(y) .^ 2
@same sum(gx), sum(x)
@same Array(gA * gB), A * B
@same Array(gA .> 0.5f0), A .> 0.5f0
@same count(gx .> 0.25f0), count(x .> 0.25f0)
@same Array(sum(gA; dims = 1)), sum(A; dims = 1)
@same maximum(gA), maximum(A)
@same Array(gA'), Array(A')
@same Array(gA[3:10, 2:2:20]), A[3:10, 2:2:20]
@same Array(view(gA, :, 3) .* 2f0), A[:, 3] .* 2f0
@same Array(gn .* 3 .- gn .÷ 4), n .* 3 .- n .÷ 4
@same Array(cumsum(gn)), cumsum(n)
@same Array(sort(gn)), sort(n)
@same Array(sort(gx)), sort(x)
@same dot(gx, gy), dot(x, y)
@same norm(gx), norm(x)
@same mean(gx), mean(x)
@same Array(findall(gx .> 0.9f0)), findall(x .> 0.9f0)
@same Array(reshape(gx, 20, 50)[:, 7]), reshape(x, 20, 50)[:, 7]
@same Array(map((a, b) -> a > b ? (a, 1f0) : (b, 2f0), gx, gy) .|> first), max.(x, y)
@same Array(fill!(similar(gx), 3f0)), fill(3f0, 1000)
@same Array(vcat(gx, gy)), vcat(x, y)
@same Array(permutedims(gA)), permutedims(A)
@same mapreduce(abs2, +, gA), mapreduce(abs2, +, A)
@same Array(repeat(gB, 2, 3)), repeat(B, 2, 3)
