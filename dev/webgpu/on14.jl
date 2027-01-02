t0 = time(); include("live.jl"); println(VERSION, " loaded ", round(time() - t0, digits = 1))
@kernel function saxpy!(y, a, @Const(x)); i = @index(Global); @inbounds y[i] = a * x[i] + y[i]; end
x = WebGPUArray(Float32.(1:1000)); y = WebGPUArray(ones(Float32, 1000)); saxpy!(WebGPUBackend())(y, 2f0, x; ndrange = 1000)
println(Array(y)[1:4], " ", @elapsed sum(y)); println(Array(y .* 2f0 .+ sin.(x))[1:3]); println(sum(y), " ", sum(2f0 .* (1:1000) .+ 1))
