include("race.jl")
mutable struct Sim; a::Matrix{Float32}; b::Matrix{Float32}; a2::Matrix{Float32}; b2::Matrix{Float32}; end
const SIM = Ref{Sim}()
function start(w::Int32, h::Int32, n::Int32)::Nothing
    W, H = Int(w), Int(h); SIM[] = Sim(Float32[seeded(i, j, W, H) ? 0.5f0 : 1f0 for i in 1:W, j in 1:H], Float32[seeded(i, j, W, H) ? 0.5f0 : 0f0 for i in 1:W, j in 1:H], zeros(Float32, W, H), zeros(Float32, W, H)); return nothing
end
function step!(a2, b2, a, b, feed, kill)
    for j in axes(a, 2), i in axes(a, 1)
        @inbounds a2[i, j], b2[i, j] = react(a, b, i, j, feed, kill)
    end
end
function frame(steps::Float32, feed::Float32, kill::Float32)::Nothing
    s = SIM[]
    for _ in 1:unsafe_trunc(Int32, steps); step!(s.a2, s.b2, s.a, s.b, feed, kill); s.a, s.a2, s.b, s.b2 = s.a2, s.a, s.b2, s.b; end
    return nothing
end
function show_()::Nothing
    b = SIM[].b
    for i in 0:4:length(b)-4; @inbounds ccall((:four, "screen"), Cvoid, (Int32, UInt32, UInt32, UInt32, UInt32), i % Int32, shade(b[i+1]), shade(b[i+2]), shade(b[i+3]), shade(b[i+4])); end
    return nothing
end
touch_(x::Float32, y::Float32, dx::Float32, dy::Float32)::Nothing = (b = SIM[].b; for j in axes(b, 2), i in axes(b, 1); (i - x)^2 + (j - y)^2 <= 64f0 && (b[i, j] = 1f0); end; nothing)
total(k::Int32)::Float64 = Float64(sum(k == 1 ? SIM[].a : SIM[].b))
