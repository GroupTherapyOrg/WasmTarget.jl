# ms a step of the same model on the processor, in Julia itself
using Oceananigans, KernelAbstractions; using Oceananigans: time_step!
text = read("demos/oceananigans.jl", String); include_string(Main, text[1:first(findfirst("@kernel function stir!", text))-1])
m = jets(Oceananigans.CPU(), 384, 256); for _ in 1:20; time_step!(m, 0.015f0); end
println("after 20 steps: ", Float64(sum(abs2, m.solution.uh.data.parent)))
for r in 1:3; t = @elapsed for _ in 1:20; time_step!(m, 0.015f0); end; println(Threads.nthreads(), " thread(s): ", round(1000t / 20, digits = 2), " ms a step"); end
