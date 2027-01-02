# the docs' live demo: Gray and Scott's reaction and diffusion of two substances, many steps a frame, drawn from the GPU's memory
@kernel function react!(a2, b2, @Const(a), @Const(b), feed, kill)
    i, j = @index(Global, NTuple)
    w, h = size(a)
    l, r, d, u = mod1(i - 1, w), mod1(i + 1, w), mod1(j - 1, h), mod1(j + 1, h)
    @inbounds begin
        x, y = a[i, j], b[i, j]
        dx = 0.2f0 * (a[l, j] + a[r, j] + a[i, d] + a[i, u]) + 0.05f0 * (a[l, d] + a[r, d] + a[l, u] + a[r, u]) - x
        dy = 0.2f0 * (b[l, j] + b[r, j] + b[i, d] + b[i, u]) + 0.05f0 * (b[l, d] + b[r, d] + b[l, u] + b[r, u]) - y
        a2[i, j] = x + dx - x * y * y + feed * (1 - x)
        b2[i, j] = y + 0.5f0 * dy + x * y * y - (kill + feed) * y
    end
end
@kernel function colour!(image, @Const(b))
    i = @index(Global)
    @inbounds t = clamp(b[i] * 2.6f0, 0f0, 1f0)
    c(x) = round(UInt32, 255f0 * clamp(x, 0f0, 1f0))
    @inbounds image[i] = c(0.04f0 + 1.1f0 * t * t) | c(0.05f0 + 0.9f0 * t) << 8 | c(0.12f0 + 1.3f0 * sqrt(t) * (1.15f0 - 0.45f0 * t)) << 16 | 0xff000000
end
@kernel function drop!(b, x, y, r)
    i, j = @index(Global, NTuple)
    @inbounds (i - x)^2 + (j - y)^2 <= r^2 && (b[i, j] = 1f0)
end
mutable struct Sim; a::WebGPUArray{Float32,2}; b::WebGPUArray{Float32,2}; a2::WebGPUArray{Float32,2}; b2::WebGPUArray{Float32,2}; image::WebGPUArray{UInt32,2}; end
const SIM = Ref{Sim}()
const GPU_ = WebGPUBackend()
function start(w::Int32, h::Int32)::Nothing
    new() = WebGPUArray{Float32,2}(undef, Int(w), Int(h))
    s = SIM[] = Sim(new(), new(), new(), new(), WebGPUArray{UInt32,2}(undef, Int(w), Int(h)))
    fill!(s.a, 1f0); fill!(s.b, 0f0)
    for k in 0:11; drop!(GPU_)(s.b, (k * 97 + 60) % Int(w), (k * 151 + 80) % Int(h), 6; ndrange = size(s.b)); end
    return nothing
end
function frame(steps::Int32, feed::Float32, kill::Float32)::Nothing
    s = SIM[]; step! = react!(GPU_, 64)
    for _ in 1:steps
        step!(s.a2, s.b2, s.a, s.b, feed, kill; ndrange = size(s.a))
        s.a, s.a2, s.b, s.b2 = s.a2, s.a, s.b2, s.b
    end
    colour!(GPU_, 64)(s.image, s.b; ndrange = length(s.b)); draw(s.image)
    return nothing
end
touch_(x::Int32, y::Int32)::Nothing = (b = SIM[].b; drop!(GPU_)(b, Int(x), Int(y), 8; ndrange = size(b)); nothing)
total(k::Int32)::Float64 = Float64(sum(k == 1 ? SIM[].a : SIM[].b))
