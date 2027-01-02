# a fluid after Stam (1999): carried along, pushed, and made free of divergence by 30 rounds of a pressure solve. 37 kernels a frame
const Two = NTuple{2,Float32}
@inline near(a, i, j) = (@inbounds a[clamp(i, 1, size(a, 1)), clamp(j, 1, size(a, 2))])
@inline mix(a::NTuple{N,Float32}, b::NTuple{N,Float32}, t::Float32) where {N} = map((p, q) -> p + t * (q - p), a, b)
@inline function between(a, x::Float32, y::Float32)
    i = unsafe_trunc(Int, floor(x)); j = unsafe_trunc(Int, floor(y)); s = x - floor(x); t = y - floor(y)
    return mix(mix(near(a, i, j), near(a, i + 1, j), s), mix(near(a, i, j + 1), near(a, i + 1, j + 1), s), t)
end
@kernel function carry!(out, @Const(a), @Const(v), dt::Float32, keep::Float32)
    i, j = @index(Global, NTuple); k = size(v, 1) / Float32(size(a, 1))
    u = between(v, (i - 0.5f0) * k + 0.5f0, (j - 0.5f0) * k + 0.5f0)
    @inbounds out[i, j] = map(c -> keep * c, between(a, i - dt * u[1] / k, j - dt * u[2] / k))
end
@kernel function swirl!(out, @Const(v), amount::Float32, dt::Float32)
    i, j = @index(Global, NTuple)
    curl(a, b) = 0.5f0 * (near(v, a + 1, b)[2] - near(v, a - 1, b)[2] - near(v, a, b + 1)[1] + near(v, a, b - 1)[1])
    gx = abs(curl(i, j - 1)) - abs(curl(i, j + 1)); gy = abs(curl(i + 1, j)) - abs(curl(i - 1, j)); l = sqrt(gx * gx + gy * gy) + 1f-4; c = amount * dt * curl(i, j)
    u = near(v, i, j); @inbounds out[i, j] = (u[1] + c * gx / l, u[2] + c * gy / l)
end
@kernel function spread!(d, @Const(v)); i, j = @index(Global, NTuple); @inbounds d[i, j] = 0.5f0 * (near(v, i + 1, j)[1] - near(v, i - 1, j)[1] + near(v, i, j + 1)[2] - near(v, i, j - 1)[2]); end
@kernel function press!(q, @Const(p), @Const(d)); i, j = @index(Global, NTuple); @inbounds q[i, j] = 0.25f0 * (near(p, i - 1, j) + near(p, i + 1, j) + near(p, i, j - 1) + near(p, i, j + 1) - d[i, j]); end
@kernel function free!(v, @Const(p))
    i, j = @index(Global, NTuple); @inbounds u = v[i, j]
    w = i == 1 || j == 1 || i == size(v, 1) || j == size(v, 2) ? 0f0 : 1f0
    @inbounds v[i, j] = (w * (u[1] - 0.5f0 * (near(p, i + 1, j) - near(p, i - 1, j))), w * (u[2] - 0.5f0 * (near(p, i, j + 1) - near(p, i, j - 1))))
end
@kernel function splat!(a, x::Float32, y::Float32, r::Float32, add)
    i, j = @index(Global, NTuple); g = exp(-((i - x)^2 + (j - y)^2) / (r * r)); @inbounds a[i, j] = map((p, q) -> p + g * q, a[i, j], add)
end
@kernel function paint!(image, @Const(dye))
    i, j = @index(Global, NTuple); @inbounds c = dye[i, j]
    r, g, b = map(x -> x / (1f0 + 0.45f0 * x), c); @inbounds image[i, j] = rgb(0.02f0 + r, 0.025f0 + g, 0.06f0 + b)
end
mutable struct Fluid; v::WebGPUMatrix{Two}; v2::WebGPUMatrix{Two}; p::WebGPUMatrix{Float32}; p2::WebGPUMatrix{Float32}; d::WebGPUMatrix{Float32}; dye::WebGPUMatrix{V3}; dye2::WebGPUMatrix{V3}; image::WebGPUMatrix{UInt32}; t::Float32; end
const F_ = Ref{Fluid}()
function start(w::Int32, h::Int32, n::Int32)::Nothing
    W, H = Int(w), Int(h); a, b = W ÷ 2, H ÷ 2
    F_[] = Fluid(fill!(WebGPUMatrix{Two}(undef, a, b), (0f0, 0f0)), WebGPUMatrix{Two}(undef, a, b), fill!(WebGPUMatrix{Float32}(undef, a, b), 0f0), WebGPUMatrix{Float32}(undef, a, b), WebGPUMatrix{Float32}(undef, a, b),
                 fill!(WebGPUMatrix{V3}(undef, W, H), (0f0, 0f0, 0f0)), WebGPUMatrix{V3}(undef, W, H), WebGPUMatrix{UInt32}(undef, W, H), 0f0); return nothing
end
hue(t::Float32) = (0.5f0 + 0.5f0 * cos(t), 0.5f0 + 0.5f0 * cos(t - 2.1f0), 0.5f0 + 0.5f0 * cos(t + 2.1f0))
function push_(f::Fluid, x::Float32, y::Float32, dx::Float32, dy::Float32, c::V3)::Nothing
    splat!(GPU_, 64)(f.v, 0.5f0 * x, 0.5f0 * y, 9f0, (dx, dy); ndrange = size(f.v)); splat!(GPU_, 64)(f.dye, x, y, 16f0, c; ndrange = size(f.dye)); return nothing
end
function frame(rounds::Float32, curl::Float32, keep::Float32)::Nothing
    f = F_[]; f.t += 0.016f0; W, H = size(f.dye); n = size(f.v); dt = 0.9f0
    for k in 0:2                                             # three jets that wander
        q = 2.094f0 * k + 0.35f0 * f.t; c = map(x -> 0.16f0 * x, hue(2.1f0 * k + 0.3f0 * f.t)); s = sin(1.7f0 * f.t + k)
        push_(f, W * (0.5f0 + 0.3f0 * cos(q)), H * (0.5f0 + 0.3f0 * sin(q)), 0.55f0 * (-cos(q) + 0.9f0 * s * sin(q)), 0.55f0 * (-sin(q) - 0.9f0 * s * cos(q)), c)
    end
    swirl!(GPU_, 64)(f.v2, f.v, curl, dt; ndrange = n); f.v, f.v2 = f.v2, f.v
    spread!(GPU_, 64)(f.d, f.v; ndrange = n)
    for _ in 1:unsafe_trunc(Int32, rounds); press!(GPU_, 64)(f.p2, f.p, f.d; ndrange = n); f.p, f.p2 = f.p2, f.p; end
    free!(GPU_, 64)(f.v, f.p; ndrange = n)
    carry!(GPU_, 64)(f.dye2, f.dye, f.v, dt, keep; ndrange = (W, H)); f.dye, f.dye2 = f.dye2, f.dye
    carry!(GPU_, 64)(f.v2, f.v, f.v, dt, 0.999f0; ndrange = n); f.v, f.v2 = f.v2, f.v
    paint!(GPU_, 64)(f.image, f.dye; ndrange = (W, H)); draw(f.image); return nothing
end
touch_(x::Float32, y::Float32, dx::Float32, dy::Float32)::Nothing = (f = F_[]; push_(f, x, y, 0.5f0 * dx, 0.5f0 * dy, map(c -> 1.1f0 * c, hue(1.3f0 * f.t))))
