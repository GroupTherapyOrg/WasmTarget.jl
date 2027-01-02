# WaterLily.jl: the Taylor-Green vortex, large swirls that break into small ones. The mouse turns the view
include("volume.jl")
"A closed box of n × n × n cells, whose water starts with a few large swirls."
function vortex(n::Int; Re = 1600)
    κ = Float32(π) / n
    swirls(i, x) = i == 1 ? -sin(κ * x[1]) * cos(κ * x[2]) * cos(κ * x[3]) : i == 2 ? cos(κ * x[1]) * sin(κ * x[2]) * cos(κ * x[3]) : 0f0
    return flow_past(WaterLily.NoBody(), (n, n, n), n / Float32(π), swirls; Re, inflow = 0f0)
end
const SIM = Ref{Base.promote_op(vortex, Int)}()
function start(w::Int32, h::Int32, n::Int32)::Nothing
    SIM[] = vortex(Int(n)); PICTURE[] = WebGPUMatrix{UInt32}(undef, Int(w), Int(h)); HELD[] = 0f0; return nothing
end
function frame(steps::Float32, level::Float32, far::Float32)::Nothing
    s = SIM[]; steps!(s, unsafe_trunc(Int32, steps)); look_at!(s, level, far, SA[1.5f0, 1.5f0, 1.5f0], 0f0); return nothing
end
