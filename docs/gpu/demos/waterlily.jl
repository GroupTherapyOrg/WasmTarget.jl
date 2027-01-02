# WaterLily.jl: the flow past a circle that follows the mouse, its arrays on the GPU
using WaterLily, StaticArrays
using WaterLily: BC!, MultiLevelPoisson, Clock, applyV!, measure!, ones_on, quick, zeros_on
# the circle: `radius` cells, at `center` at time `t₀`, moving with `speed`
disc(radius, center, speed, t₀) = AutoBody((x, t) -> √sum(abs2, x) - radius, (x, t) -> x - center - speed * (t - t₀))
# WaterLily's simulation of n × m cells, by the constructors that take the arrays: a compiled program knows their types ahead
function flow_past(body, n, m, diameter, wake; Re = 250, U = 1f0)
    gpu, cells, inflow = WebGPUBackend(), (n + 2, m + 2), (U, 0f0)
    scalar() = zeros_on(gpu, Float32, cells); vector() = zeros_on(gpu, Float32, (cells..., 2))
    u = vector(); applyV!(wake, u); BC!(u, inflow, false, ())
    μ₀ = ones_on(gpu, Float32, (cells..., 2)); BC!(μ₀, (0f0, 0f0), false, ())
    flow = Flow(u, copyto!(vector(), u), vector(), scalar(), scalar(), vector(), μ₀, zeros_on(gpu, Float32, (cells..., 2, 2)), inflow, U * diameter / Re, nothing, false, (), quick)
    measure!(flow, body; ϵ = 1f0)
    return Simulation(U, diameter, 1f0, flow, body, MultiLevelPoisson(flow.p, flow.μ₀, flow.σ; maxlevels = 3), Clock(0.25f0))
end
function circle(n, m; Re = 250)
    radius, center = Float32(m / 20), SA[n / 4f0, m / 2f0]
    # the water starts with a wave behind the circle, so that swirls form at once
    wake(i, x) = i == 1 ? 1f0 : x[1] < center[1] ? 0f0 : 0.8f0 * sinpi((x[1] - center[1]) / 5radius) * exp(-((x[2] - center[2]) / 2radius)^2)
    return flow_past(disc(radius, center, SA[0f0, 0f0], 0f0), n, m, 2radius, wake; Re)
end
WaterLily.workgroup(::WebGPUBackend) = ()                    # (the backend picks the size of a group, as for the CPU)
# the coarser grid of the pressure solver, as WaterLily makes it but with the number of dimensions in the type, which a compiled program needs
function WaterLily.restrictML(b::WaterLily.Poisson{T,<:WebGPUArray{T,n}}) where {T,n}
    N = size(b.x); c = WaterLily.coarsen_mask(N); half = ntuple(j -> c[j] ? 1 + N[j] ÷ 2 : N[j], Val(n))
    L = WaterLily.zeros_on(WebGPUBackend(), T, (half..., n)); WaterLily.restrictL!(L, b.L, c; b.perdir)
    return WaterLily.Poisson(WaterLily.zeros_on(WebGPUBackend(), T, half), L, WaterLily.zeros_on(WebGPUBackend(), T, half); b.perdir)
end
# The pressure solver's own steps, with its sums left on the GPU: a browser takes a millisecond or more to read one number back. A solve always makes one
# cycle at least, so what is known before it and after it is read at once.
@kernel function even!(r, @Const(iD), @Const(total), @Const(rows)); I = @index(Global, Cartesian)
    @inbounds begin; s = total[1] / Float32(rows[1]); abs(s) <= 2eps(Float32) || (r[I] = iD[I] == 0 ? 0f0 : r[I] - s); end
end
@kernel function keep!(both, @Const(a), k::Int32); @inbounds both[k] = a[1]; end
norms(r) = reduced(x -> (abs(x), abs(x)), (a, b) -> (a[1] + b[1], max(a[2], b[2])), r, (0f0, 0f0))
function WaterLily.solver!(ml::MultiLevelPoisson{Float32,<:WebGPUArray}; tol = 2e-3, itmx = 32)
    p = ml.levels[1]; WaterLily.perBC!(p.x, p.perdir); small = WaterLily.l1n_tol(p, tol); ω = 1f0; n = 0
    WaterLily.@inside p.r[I] = ifelse(p.iD[I] == 0, 0f0, p.z[I] - WaterLily.mult(I, p.L, p.D, p.x))
    total = reduced(identity, +, p.r, 0f0); rows = reduced(x -> Int32(x != 0), +, p.iD, Int32(0)); cells = WaterLily.inside(p.r)
    even!(GPU_)(view(p.r, cells), view(p.iD, cells), total, rows; ndrange = size(cells))
    if itmx == 1                                             # (with one cycle there is nothing to decide, and nothing to read)
        WaterLily.Vcycle!(ml); WaterLily.smooth!(p); foreach(KI.unsafe_free!, (total, rows)); WaterLily.perBC!(p.x, p.perdir); push!(ml.n, 1); return nothing
    end
    both = WebGPUVector{Tuple{Float32,Float32}}(undef, 2); before = norms(p.r); keep!(GPU_)(both, before, Int32(1); ndrange = 1); r₁ = 0f0
    while n < itmx
        WaterLily.Vcycle!(ml; ω); WaterLily.smooth!(p; ω); after = norms(p.r); keep!(GPU_)(both, after, Int32(2); ndrange = 1)
        (first_, now) = Array(both); n == 0 && (r₁ = first_[1]); n += 1
        ω = now[1] >= r₁ ? Float32(max(0.2, 0.9ω)) : Float32(min(1.0, 1.02ω)); r₁ = now[1]; KI.unsafe_free!(after)
        r₁ < small && now[2] < tol && break
    end
    foreach(KI.unsafe_free!, (total, rows, before)); KI.unsafe_free!(both); WaterLily.perBC!(p.x, p.perdir); push!(ml.n, n); return nothing
end
# How long a step may be is read from the GPU once for each picture, a tenth shorter for the steps that go by it before the next.
const HELD = Ref(0f0); const HOLD = Ref(false)
function WaterLily.CFL(a::Flow{2,Float32,<:WebGPUArray}; Δt_max = 10)
    HOLD[] && return HELD[]
    fill!(a.σ, 0); WaterLily.@inside a.σ[I] = WaterLily.flux_out(I, a.u)
    return HELD[] = 0.9f0 * min(Float32(Δt_max), inv(maximum(a.σ) + 5a.ν))
end
# the picture: how fast the flow turns, blue one way and orange the other, and the circle
@kernel function swirls!(image, @Const(u), z::Int32, scale::Float32, center::SVector{2,Float32}, radius::Float32)
    i, j = @index(Global, NTuple); w, h = size(image); x = (i - 1) ÷ z + 2; y = (h - j) ÷ z + 2
    @inbounds begin
        c = clamp(scale * (u[x, y, 2] - u[x-1, y, 2] - u[x, y, 1] + u[x, y-1, 1]), -1f0, 1f0)
        a = abs(c)^0.8f0; far = √((i / Float32(z) - center[1])^2 + ((h - j) / Float32(z) - center[2])^2) - radius
        r, g, b = c > 0 ? (0.03f0 + a, 0.04f0 + 0.45f0 * a, 0.10f0 + 0.10f0 * a) : (0.03f0 + 0.12f0 * a, 0.04f0 + 0.55f0 * a, 0.10f0 + 0.95f0 * a)
        s = clamp(0.5f0 - far * z, 0f0, 1f0); image[i, j] = rgb(r + s * (0.81f0 - r), g + s * (0.85f0 - g), b + s * (0.89f0 - b))
    end
end
const SIM = Ref{Base.promote_op(circle, Int, Int)}(); const PICTURE = Ref{WebGPUMatrix{UInt32}}(); const Z = Ref(Int32(2))      # (pixels to a cell)
const HERE, THERE = Ref(SA[0f0, 0f0]), Ref(SA[0f0, 0f0]); const MOVING = Ref(false)
function start(w::Int32, h::Int32, n::Int32)::Nothing
    SIM[] = circle(Int(w) ÷ Int(Z[]), Int(h) ÷ Int(Z[]); Re = Int(n)); PICTURE[] = WebGPUMatrix{UInt32}(undef, Int(w), Int(h))
    HERE[] = THERE[] = SA[w / 4f0, h / 2f0] / Z[]; MOVING[] = false; HELD[] = 0f0; return nothing
end
# a step, in which the circle goes towards the pointer, at most 1.5 times as fast as the water
function step_to!(s, there)
    Δ = there - HERE[]; far = √sum(abs2, Δ); dt = s.clock.Δt
    poisson_kwargs = (; itmx = s.clock.it < 5 ? 32 : 1)        # (one cycle has always been enough, but for the first steps)
    far < 0.01f0 && !MOVING[] && return sim_step!(s; remeasure = false, poisson_kwargs)
    speed = Δ * min(1.5f0 / max(far, 1f-6), 1 / dt); s.body = disc(s.L / 2, HERE[], speed, WaterLily.time(s))
    sim_step!(s; remeasure = true, poisson_kwargs); HERE[] += speed * dt; MOVING[] = far >= 0.01f0; return nothing
end
function frame(steps::Float32, scale::Float32, c::Float32)::Nothing
    s = SIM[]; n = unsafe_trunc(Int32, steps); for k in 1:n; HOLD[] = k < n && HELD[] > 0; step_to!(s, THERE[]); end
    swirls!(GPU_, 64)(PICTURE[], s.flow.u, Z[], scale, HERE[], s.L / 2; ndrange = size(PICTURE[])); draw(PICTURE[]); return nothing
end
function touch_(x::Float32, y::Float32, dx::Float32, dy::Float32)::Nothing
    s = SIM[]; w, h = size(PICTURE[]) ./ Float32(Z[]); edge = s.L
    THERE[] = SA[clamp(x / Z[], edge, w - 2edge), clamp(h - y / Z[], edge, h - edge)]; return nothing
end
size_(z::Int32)::Nothing = (Z[] = z; nothing)
again()::Nothing = nothing
now_(k::Int32)::Float64 = k == 1 ? Float64(WaterLily.sim_time(SIM[])) : k == 2 ? Float64(length(SIM[].pois.n)) : Float64(sum(abs2, SIM[].flow.u))
