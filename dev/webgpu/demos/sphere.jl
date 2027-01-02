# WaterLily.jl in three dimensions: the swirls behind a sphere, drawn by a ray for each pixel. The mouse turns the view
include("volume.jl")
"Water flows past a sphere in a box of `n` cells, and starts with a wave behind it, so that the swirls form at once."
function sphere(n::NTuple{3,Int}; Re = 500)
    radius = n[2] / 7f0; center = SA[n[1] / 5f0, n[2] / 2f0, n[3] / 2f0]
    body = AutoBody((x, t) -> √sum(abs2, x - center) - radius)
    function wake(i, x)
        y = x - center; i == 1 && return 1f0
        return y[1] < 0 ? 0f0 : 0.5f0 * (i == 2 ? sinpi(y[1] / 4radius) : 0.3f0 * cospi(y[1] / 4radius)) * exp(-(y[2]^2 + y[3]^2) / 3radius^2)
    end
    return flow_past(body, n, 2radius, wake; Re)
end
const SIM = Ref{Base.promote_op(sphere, NTuple{3,Int})}()
function start(w::Int32, h::Int32, n::Int32)::Nothing
    SIM[] = sphere((2Int(n), Int(n), Int(n))); PICTURE[] = WebGPUMatrix{UInt32}(undef, Int(w), Int(h)); HELD[] = 0f0; return nothing
end
function frame(steps::Float32, level::Float32, far::Float32)::Nothing
    s = SIM[]; steps!(s, unsafe_trunc(Int32, steps)); L = Float32(size(s.flow.p, 2) - 2)
    look_at!(s, level, far, SA[2L / 5, L / 2, L / 2] .+ 1.5f0, L / 7); return nothing
end
