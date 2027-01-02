# gravity between every pair of bodies: a group reads them in tiles into its own memory, and light is added up with atomics
struct Body; x::Float32; y::Float32; z::Float32; mass::Float32; end
@kernel function gather!(body, n, seed)
    i = @index(Global); u = shake(i % UInt32 + seed)
    r = 0.06f0 + 0.9f0 * sqrt(unit(u)); t = 6.2831855f0 * unit(shake(u)); k = i % 2 == 0 ? 1f0 : -1f0
    @inbounds body[i] = Body(0.62f0 * k + 0.62f0 * r * cos(t), 0.16f0 * k + 0.62f0 * r * sin(t), 0.07f0 * (unit(shake(u + 0x1)) - 0.5f0), (0.6f0 + 0.8f0 * unit(shake(u + 0x2))) / Float32(n))
end
@kernel function spin!(speed, @Const(body))
    i = @index(Global); @inbounds b = body[i]; k = i % 2 == 0 ? 1f0 : -1f0
    x = b.x - 0.62f0 * k; y = b.y - 0.16f0 * k; r = sqrt(x * x + y * y) + 1f-3; v = sqrt(0.5f0 * min(r / 0.62f0, 1f0) / (r + 0.05f0))
    @inbounds speed[i] = (-v * y / r, v * x / r - 0.22f0 * k, 0f0)
end
@kernel function pull!(speed, @Const(body), n::Int32, dt::Float32, soft::Float32)
    I = @index(Global, Linear); l = @index(Local, Linear)
    tile = @localmem Body 64
    a = @private Float32 3
    @inbounds a[1] = a[2] = a[3] = 0f0
    for t in Int32(0):(n ÷ Int32(64) - Int32(1))
        @inbounds tile[l] = body[t * Int32(64) + l % Int32]
        @synchronize
        @inbounds me = body[I]; ax = ay = az = 0f0
        for j in 1:64
            @inbounds o = tile[j]; dx = o.x - me.x; dy = o.y - me.y; dz = o.z - me.z
            d = dx * dx + dy * dy + dz * dz + soft; f = o.mass / (d * sqrt(d)); ax += f * dx; ay += f * dy; az += f * dz
        end
        @inbounds a[1] += ax; @inbounds a[2] += ay; @inbounds a[3] += az
        @synchronize
    end
    @inbounds v = speed[I]
    @inbounds speed[I] = (v[1] + dt * a[1], v[2] + dt * a[2], v[3] + dt * a[3])
end
@kernel function move!(body, @Const(speed), dt::Float32)
    i = @index(Global); @inbounds b = body[i]; @inbounds v = speed[i]
    @inbounds body[i] = Body(b.x + dt * v[1], b.y + dt * v[2], b.z + dt * v[3], b.mass)
end
@kernel function shine!(light, @Const(body), @Const(speed), w::Int32, h::Int32, turn::Float32, tilt::Float32, zoom::Float32)
    i = @index(Global); @inbounds b = body[i]; @inbounds v = speed[i]
    x = b.x * cos(turn) - b.y * sin(turn); y0 = b.x * sin(turn) + b.y * cos(turn); y = y0 * cos(tilt) - b.z * sin(tilt); z = y0 * sin(tilt) + b.z * cos(tilt)
    s = zoom * 0.46f0 * Float32(h) / (1f0 + 0.25f0 * z); px = unsafe_trunc(Int32, 0.5f0 * Float32(w) + s * x); py = unsafe_trunc(Int32, 0.5f0 * Float32(h) + s * y)
    hot = clamp(0.55f0 * sqrt(v[1]^2 + v[2]^2 + v[3]^2), 0f0, 1f0)
    for dy in Int32(-1):Int32(1), dx in Int32(-1):Int32(1)
        X = px + dx; Y = py + dy; (0 <= X < w && 0 <= Y < h) || continue
        k = (X + Y * w) * Int32(3); e = dx == 0 && dy == 0 ? 120f0 : dx * dy == 0 ? 40f0 : 15f0
        @inbounds @atomic light[k+1] += unsafe_trunc(UInt32, e * (0.35f0 + 0.95f0 * hot))
        @inbounds @atomic light[k+2] += unsafe_trunc(UInt32, e * (0.45f0 + 0.35f0 * hot))
        @inbounds @atomic light[k+3] += unsafe_trunc(UInt32, e * (1.15f0 - 0.55f0 * hot))
    end
end
@kernel function develop!(image, light, gain::Float32)
    i = @index(Global); k = 3 * (i - 1)
    @inbounds c = (Float32(light[k+1]), Float32(light[k+2]), Float32(light[k+3])); t(x) = 1f0 - exp(-gain * x)
    @inbounds image[i] = rgb(0.012f0 + t(c[1]), 0.014f0 + t(c[2]), 0.045f0 + t(c[3]))
    for q in 1:3; @inbounds light[k+q] = unsafe_trunc(UInt32, 0.72f0 * Float32(light[k+q])); end   # (a trail)
end
mutable struct Galaxy; n::Int; body::WebGPUVector{Body}; speed::WebGPUVector{V3}; light::WebGPUVector{UInt32}; image::WebGPUMatrix{UInt32}; turn::Float32; tilt::Float32; end
const G = Ref{Galaxy}()
function start(w::Int32, h::Int32, n::Int32)::Nothing
    n = Int(n) ÷ 64 * 64
    g = G[] = Galaxy(n, WebGPUVector{Body}(undef, n), WebGPUVector{V3}(undef, n), fill!(WebGPUVector{UInt32}(undef, 3 * Int(w) * Int(h)), 0x0), WebGPUMatrix{UInt32}(undef, Int(w), Int(h)), 0f0, 0.9f0)
    gather!(GPU_, 64)(g.body, n, 0x00000007; ndrange = n); spin!(GPU_, 64)(g.speed, g.body; ndrange = n); return nothing
end
function frame(steps::Float32, speed::Float32, zoom::Float32)::Nothing
    g = G[]; w, h = size(g.image); dt = 0.004f0 * speed
    for _ in 1:unsafe_trunc(Int32, steps)
        pull!(GPU_, 64)(g.speed, g.body, g.n % Int32, dt, 6f-4; ndrange = g.n); move!(GPU_, 64)(g.body, g.speed, dt; ndrange = g.n)
    end
    shine!(GPU_, 64)(g.light, g.body, g.speed, w % Int32, h % Int32, g.turn, g.tilt, zoom; ndrange = g.n)
    develop!(GPU_, 64)(g.image, g.light, 24f0 / Float32(g.n)^0.5f0 * 0.07f0; ndrange = length(g.image)); draw(g.image); return nothing
end
touch_(x::Float32, y::Float32, dx::Float32, dy::Float32)::Nothing = (g = G[]; g.turn += 0.006f0 * dx; g.tilt = clamp(g.tilt + 0.006f0 * dy, 0f0, 1.5f0); nothing)
