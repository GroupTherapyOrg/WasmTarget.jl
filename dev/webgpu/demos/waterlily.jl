# WaterLily.jl, as it is: the flow past a circle, its arrays on the GPU
using WaterLily, StaticArrays
const GPUFlow = Flow{2,Float32,WebGPUArray{Float32,2},WebGPUArray{Float32,3},WebGPUArray{Float32,4},typeof(WaterLily.quick),Tuple{},NTuple{2,Float32},Nothing}
function circle(n, m; Re = 250, U = 1f0)
    radius, center = Float32(m / 8), Float32(m / 2 - 1)
    body = AutoBody((x, t) -> √sum(abs2, x .- center) - radius)
    flow_ctor(dims, u; options...) = Flow(dims, u; options...)::GPUFlow
    return Simulation((n, m), (U, 0f0), 2radius; U, ν = U * 2radius / Re, body, flow_ctor, T = Float32, mem = WebGPUArray)
end
# the picture: how fast the flow turns, blue one way and red the other, and the circle
@kernel function swirls!(image, @Const(u), @Const(d), z::Int32, scale::Float32)
    i, j = @index(Global, NTuple); w, h = size(image); x = (i - 1) ÷ z + 2; y = (h - j) ÷ z + 2
    @inbounds begin
        c = clamp(scale * (u[x, y, 2] - u[x-1, y, 2] - u[x, y, 1] + u[x, y-1, 1]), -1f0, 1f0); s = d[x, y]
        a = abs(c)^0.8f0
        r, g, b = c > 0 ? (0.03f0 + a, 0.04f0 + 0.45f0 * a, 0.10f0 + 0.10f0 * a) : (0.03f0 + 0.12f0 * a, 0.04f0 + 0.55f0 * a, 0.10f0 + 0.95f0 * a)
        image[i, j] = s < 0.5f0 ? 0xffd8cfc6 : rgb(r, g, b)
    end
end
const L_ = Ref{Base.promote_op(circle, Int, Int)}(); const P_ = Ref{WebGPUMatrix{UInt32}}()
function start(w::Int32, h::Int32, n::Int32)::Nothing
    L_[] = circle(Int(w) ÷ 2, Int(h) ÷ 2; Re = Int(n)); P_[] = WebGPUMatrix{UInt32}(undef, Int(w), Int(h)); return nothing
end
function frame(steps::Float32, scale::Float32, c::Float32)::Nothing
    s = L_[]; for _ in 1:unsafe_trunc(Int32, steps); sim_step!(s; remeasure = false); end
    swirls!(GPU_, 64)(P_[], s.flow.u, s.flow.μ₀, Int32(2), scale; ndrange = size(P_[])); draw(P_[]); return nothing
end
touch_(x::Float32, y::Float32, dx::Float32, dy::Float32)::Nothing = nothing
again()::Nothing = nothing
now_(k::Int32)::Float64 = k == 1 ? Float64(WaterLily.sim_time(L_[])) : Float64(length(L_[].pois.n))
