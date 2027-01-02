# Oceananigans.jl: its shallow water, two jets that break into eddies on a turning planet. The mouse stirs it
"Water 10 deep with a jet each way: the model of its example `shallow_water_Bickley_jet.jl`, on a wider piece of sea."
function jets(arch, n, m)
    grid = RectilinearGrid(arch, Float32; size = (n, m), x = (0, 30), y = (-10, 10), topology = (Periodic, Bounded, Flat))
    model = ShallowWaterModel(grid; coriolis = FPlane(Float32; f = 1), gravitational_acceleration = 1, timestepper = :RungeKutta3, momentum_advection = WENO(Float32))
    h(x, y) = 10 - tanh(y + 5) + tanh(y - 5)                  # (the slope that holds each jet in place)
    wave(x, a) = 0.1 * sum(sin(2π * k * x / 30 + a * k^2) for k in 3:8)
    u(x, y) = sech(y + 5)^2 * (1 + wave(x, 1)) - sech(y - 5)^2 * (1 + wave(x, 2))
    set!(model, uh = (x, y) -> u(x, y) * h(x, y), h = h); return model
end
# the mouse drags the water along: near it, the water takes on part of the speed (u, v), so it is never faster than what drags it
@kernel function stir!(uh, vh, @Const(h), x::Float32, y::Float32, u::Float32, v::Float32)
    i, j = @index(Global, NTuple); g = 0.4f0 * exp(-((i - x)^2 + (j - y)^2) / 60f0)
    @inbounds uh[i, j, 1] += g * (u * h[i, j, 1] - uh[i, j, 1]); @inbounds vh[i, j, 1] += g * (v * h[i, j, 1] - vh[i, j, 1])
end
# how fast the water turns, blue one way and orange the other
@kernel function turning!(image, @Const(uh), @Const(vh), @Const(h), z::Int32, scale::Float32)
    i, j = @index(Global, NTuple); H = size(image, 2); a = (i - 1) ÷ z + 1; b = (H - j) ÷ z + 1
    u(p, q) = @inbounds uh[p, q, 1] / h[p, q, 1]; v(p, q) = @inbounds vh[p, q, 1] / h[p, q, 1]
    c = clamp(scale * (v(a, b) - v(a - 1, b) - u(a, b) + u(a, b - 1)), -1f0, 1f0); s = abs(c)^0.7f0
    @inbounds image[i, j] = c > 0 ? rgb(0.03f0 + s, 0.04f0 + 0.45f0 * s, 0.10f0 + 0.10f0 * s) : rgb(0.03f0 + 0.12f0 * s, 0.04f0 + 0.55f0 * s, 0.10f0 + 0.95f0 * s)
end
