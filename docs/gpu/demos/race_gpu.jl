include("race.jl")
@kernel function step!(a2, b2, @Const(a), @Const(b), feed, kill)
    i, j = @index(Global, NTuple)
    @inbounds a2[i, j], b2[i, j] = react(a, b, i, j, feed, kill)
end
@kernel function colour!(image, @Const(b)); i = @index(Global); @inbounds image[i] = shade(b[i]); end
@kernel function seed!(a, b); i, j = @index(Global, NTuple); w, h = size(b); @inbounds a[i, j], b[i, j] = seeded(i, j, w, h) ? (0.5f0, 0.5f0) : (1f0, 0f0); end
@kernel function drop!(b, x, y, r); i, j = @index(Global, NTuple); @inbounds (i - x)^2 + (j - y)^2 <= r^2 && (b[i, j] = 1f0); end
mutable struct Sim; a::WebGPUMatrix{Float32}; b::WebGPUMatrix{Float32}; a2::WebGPUMatrix{Float32}; b2::WebGPUMatrix{Float32}; image::WebGPUMatrix{UInt32}; end
const SIM = Ref{Sim}()
function start(w::Int32, h::Int32, n::Int32)::Nothing
    new() = WebGPUMatrix{Float32}(undef, Int(w), Int(h)); s = SIM[] = Sim(new(), new(), new(), new(), WebGPUMatrix{UInt32}(undef, Int(w), Int(h)))
    seed!(GPU_)(s.a, s.b; ndrange = size(s.b)); return nothing
end
function frame(steps::Float32, feed::Float32, kill::Float32)::Nothing
    s = SIM[]
    for _ in 1:unsafe_trunc(Int32, steps); step!(GPU_, 64)(s.a2, s.b2, s.a, s.b, feed, kill; ndrange = size(s.a)); s.a, s.a2, s.b, s.b2 = s.a2, s.a, s.b2, s.b; end
    colour!(GPU_, 64)(s.image, s.b; ndrange = length(s.b)); draw(s.image); return nothing
end
touch_(x::Float32, y::Float32, dx::Float32, dy::Float32)::Nothing = (b = SIM[].b; drop!(GPU_)(b, x, y, 8f0; ndrange = size(b)); nothing)
total(k::Int32)::Float64 = Float64(sum(k == 1 ? SIM[].a : SIM[].b))
