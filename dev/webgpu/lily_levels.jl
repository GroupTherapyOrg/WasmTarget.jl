# fewer grids, and one cycle a solve: how well is the flow kept free of divergence, and does the wake stay the same? julia --project=kaenv6 levels.jl
using WaterLily, StaticArrays
function go(levels, itmx, lag; n = 384, m = 256, Re = 250, N = 900)
    r = Float32(m / 20); D = 2r; c = SA[n / 4f0, m / 2f0]
    wake(i, x) = i == 1 ? 1f0 : x[1] < c[1] ? 0f0 : 0.8f0 * sinpi((x[1] - c[1]) / 5r) * exp(-((x[2] - c[2]) / 2r)^2)
    s = Simulation((n, m), (1, 0), D; U = 1, ν = D / Re, body = AutoBody((x, t) -> √sum(abs2, x .- c) - r), T = Float32, u0 = wake,
        pois_ctor = f -> MultiLevelPoisson(f.p, f.μ₀, f.σ; maxlevels = levels))
    worst = 0f0; swing = Float32[]; held = 0f0
    for k in 1:N
        sim_step!(s; remeasure = false, poisson_kwargs = (; itmx))
        if lag > 1                                             # (the time step held for `lag` steps, a tenth shorter)
            k % lag == 1 && (held = 0.9f0 * s.clock.Δt); s.clock = WaterLily.Clock(s.clock.t, s.clock.it, held, s.clock.Δt⁰)
        end
        k > 20 && (worst = max(worst, maximum(abs, s.pois.levels[1].r))); push!(swing, s.flow.u[round(Int, c[1] + 6r), round(Int, c[2]), 2])
    end
    println("grids ", length(s.pois.levels), ", itmx ", itmx, ", step held ", lag, ": cycles a solve ", round(sum(s.pois.n) / length(s.pois.n), digits = 3), " (most ", maximum(s.pois.n), "), worst residual ", round(worst, sigdigits = 3),
        ", largest speed ", round(maximum(s.flow.u), digits = 3), ", swing ", round.(extrema(swing[end-300:end]), digits = 3), ", time ", round(WaterLily.sim_time(s), digits = 2))
end
for a in ((10, 32, 1), (10, 1, 1), (4, 32, 1), (3, 32, 1), (3, 1, 1), (2, 1, 1), (3, 1, 6)); go(a...); end
