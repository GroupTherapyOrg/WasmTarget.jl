include("live.jl"); include("ocean_ext.jl")
function jet(arch, nx, ny)
    grid = RectilinearGrid(arch, Float32; size = (nx, ny), x = (0, 2π), y = (-10, 10), topology = (Periodic, Bounded, Flat))
    model = ShallowWaterModel(grid; coriolis = FPlane(Float32; f = 1), gravitational_acceleration = 1f0, timestepper = :RungeKutta3, momentum_advection = WENO(Float32))
    h(x, y) = 10 - tanh(y); u(x, y) = sech(y)^2 + 1f-2 * exp(-y^2) * sin(3x)
    set!(model, uh = (x, y) -> u(x, y) * h(x, y), h = h); return model
end
step!(m, n) = for _ in 1:n; time_step!(m, 1f-2); end
answer(m) = Array(interior(m.solution.uh))
@time c = jet(Oceananigans.CPU(), 48, 128); @time step!(c, 20); a = answer(c); println("CPU ", sum(abs2, a))
try
    @time g = jet(OnGPU(WebGPUBackend()), 48, 128); @time step!(g, 20); b = answer(g); println("GPU ", sum(abs2, b), ", largest difference ", maximum(abs, a - b), ", ", length(SHADERS), " shaders")
catch e; println(first(sprint(showerror, e, catch_backtrace()), 6000)); end
