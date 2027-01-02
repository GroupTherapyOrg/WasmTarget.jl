using KernelAbstractions, Oceananigans; using Oceananigans: FPlane, RectilinearGrid, ShallowWaterModel, WENO, set!, time_step!, Periodic, Bounded, Flat
text = read("demos/oceananigans.jl", String); include_string(Main, text[1:findfirst("@kernel function stir!", text)[1]-1])
N, n, dt = parse(Int, ARGS[1]), parse(Int, ARGS[2]), parse(Float32, ARGS[3]); m = jets(Oceananigans.CPU(), N, N * 2 ÷ 3); time_step!(m, dt)
t = @elapsed for _ in 2:n; time_step!(m, dt); end
println("native CPU ", sum(abs2, m.solution.uh.data.parent), " at t = ", m.clock.time, ", ", round(1000t / (n - 1), digits = 2), " ms a step, ", Threads.nthreads(), " thread")
