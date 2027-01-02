# What the WaterLily demos share: a simulation whose arrays are on the GPU
using WaterLily, StaticArrays
using WaterLily: BC!, MultiLevelPoisson, Clock, applyV!, measure!, ones_on, quick, zeros_on
# WaterLily's simulation of `cells` in 2 or 3 dimensions, by the constructors that take the arrays: a compiled program knows their types ahead
function flow_past(body, cells::NTuple{n,Int}, diameter, wake; Re = 250, U = 1f0, inflow = U, maxlevels = 3) where {n}
    gpu, all_, into = WebGPUBackend(), cells .+ 2, ntuple(i -> i == 1 ? inflow : 0f0, Val(n))
    scalar() = zeros_on(gpu, Float32, all_); vector() = zeros_on(gpu, Float32, (all_..., n))
    u = vector(); applyV!(wake, u); BC!(u, into, false, ())
    μ₀ = ones_on(gpu, Float32, (all_..., n)); BC!(μ₀, ntuple(i -> 0f0, Val(n)), false, ())
    flow = Flow(u, copyto!(vector(), u), vector(), scalar(), scalar(), vector(), μ₀, zeros_on(gpu, Float32, (all_..., n, n)), into, U * diameter / Re, nothing, false, (), quick)
    measure!(flow, body; ϵ = 1f0)
    return Simulation(U, diameter, 1f0, flow, body, MultiLevelPoisson(flow.p, flow.μ₀, flow.σ; maxlevels), Clock(0.25f0))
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
function WaterLily.CFL(a::Flow{n,Float32,<:WebGPUArray}; Δt_max = 10) where {n}
    HOLD[] && return HELD[]
    fill!(a.σ, 0); WaterLily.@inside a.σ[I] = WaterLily.flux_out(I, a.u)
    return HELD[] = 0.9f0 * min(Float32(Δt_max), inv(maximum(a.σ) + 5a.ν))
end
