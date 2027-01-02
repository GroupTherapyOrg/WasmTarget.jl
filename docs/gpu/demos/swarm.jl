# a million particles carried by a flow that changes, each adding its light to the picture: a million atomics a frame
@kernel function begin!(at_); i = @index(Global); u = shake(i % UInt32); @inbounds at_[i] = (unit(u), unit(shake(u)), 0f0, 0f0); end
@inline function flow(x::Float32, y::Float32, t::Float32, k::Float32)
    u = v = 0f0; a = 1f0; f = k
    for o in 1:4
        p = f * x + 1.7f0 * o + 0.31f0 * t; q = f * y - 2.3f0 * o + 0.23f0 * t
        u += a * (sin(q) + 0.6f0 * cos(q * 1.3f0 + p * 0.7f0)); v += a * (-sin(p) + 0.6f0 * sin(p * 1.3f0 - q * 0.7f0)); a *= 0.55f0; f *= 1.9f0
    end
    return u, v
end
@kernel function drift!(at_, light, w::Int32, h::Int32, t::Float32, speed::Float32, k::Float32, mx::Float32, my::Float32, pull::Float32)
    i = @index(Global); @inbounds x, y, a, b = at_[i]; u, v = flow(x, y, t, k); dx = mx - x; dy = my - y; d = dx * dx + dy * dy + 2f-3
    a = 0.94f0 * a + 0.06f0 * u + pull * dx / d; b = 0.94f0 * b + 0.06f0 * v + pull * dy / d; x += 6f-4 * speed * a; y += 6f-4 * speed * b
    if !(0f0 < x < 1f0 && 0f0 < y < 1f0) || shake((i % UInt32) + unsafe_trunc(UInt32, 997f0 * t)) < 0x00800000
        r = shake((i % UInt32) + unsafe_trunc(UInt32, 7919f0 * t)); x = unit(r); y = unit(shake(r)); a = b = 0f0
    end
    @inbounds at_[i] = (x, y, a, b); p = unsafe_trunc(Int32, x * Float32(w)); q = unsafe_trunc(Int32, y * Float32(h)); s = clamp(0.35f0 * sqrt(a * a + b * b), 0f0, 1f0); c = (clamp(p, Int32(0), w - Int32(1)) + clamp(q, Int32(0), h - Int32(1)) * w) * Int32(2)
    @inbounds @atomic light[c+1] += 0x00000040; @inbounds @atomic light[c+2] += unsafe_trunc(UInt32, 64f0 * s)
end
@kernel function glow!(image, light, gain::Float32)
    i = @index(Global); @inbounds n = Float32(light[2i-1]); @inbounds s = Float32(light[2i]) / max(n, 1f0); t = 1f0 - exp(-gain * n)
    @inbounds image[i] = rgb(0.02f0 + t * (0.15f0 + 1.25f0 * s), 0.02f0 + t * (0.55f0 - 0.1f0 * s + 0.35f0 * t), 0.06f0 + t * (1.15f0 - 0.75f0 * s)); @inbounds light[2i-1] = unsafe_trunc(UInt32, 0.8f0 * n); @inbounds light[2i] = unsafe_trunc(UInt32, 0.8f0 * Float32(light[2i]))
end
mutable struct Swarm; at_::WebGPUVector{NTuple{4,Float32}}; light::WebGPUVector{UInt32}; image::WebGPUMatrix{UInt32}; t::Float32; x::Float32; y::Float32; pull::Float32; end
const S_ = Ref{Swarm}()
start(w::Int32, h::Int32, n::Int32)::Nothing = (S_[] = Swarm(WebGPUVector{NTuple{4,Float32}}(undef, Int(n)), fill!(WebGPUVector{UInt32}(undef, 2 * Int(w) * Int(h)), 0x0), WebGPUMatrix{UInt32}(undef, Int(w), Int(h)), 0f0, 0.5f0, 0.5f0, 0f0); begin!(GPU_, 64)(S_[].at_; ndrange = Int(n)); nothing)
function frame(speed::Float32, scale::Float32, gain::Float32)::Nothing
    s = S_[]; s.t += 0.016f0; w, h = size(s.image); s.pull *= 0.93f0
    drift!(GPU_, 64)(s.at_, s.light, w % Int32, h % Int32, s.t, speed, scale, s.x, s.y, s.pull; ndrange = length(s.at_)); glow!(GPU_, 64)(s.image, s.light, gain * 3f0 / (64f0 * length(s.at_) / (w * h)) * 0.1f0; ndrange = length(s.image)); draw(s.image); return nothing
end
function touch_(x::Float32, y::Float32, dx::Float32, dy::Float32)::Nothing
    s = S_[]; w, h = size(s.image); s.x = x / w; s.y = y / h; s.pull = 0.02f0; return nothing
end
