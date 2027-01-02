# light followed through a room of spheres, bounce by bounce, and averaged while nothing moves: structs, random numbers, loops that end early
struct Ball; x::Float32; y::Float32; z::Float32; r::Float32; c::V3; kind::Int32; end      # kind: 0 matt, 1 metal, 2 glass, 3 light
@inline plus(a::V3, b::V3) = map(+, a, b); @inline minus(a::V3, b::V3) = map(-, a, b); @inline times(a::V3, b::V3) = map(*, a, b); @inline scale(s::Float32, a::V3) = map(x -> s * x, a)
@inline dot3(a::V3, b::V3) = a[1] * b[1] + a[2] * b[2] + a[3] * b[3]; @inline unit3(a::V3) = scale(1f0 / sqrt(dot3(a, a)), a)
@inline function meet(b::Ball, o::V3, d::V3)::Float32
    p = (o[1] - b.x, o[2] - b.y, o[3] - b.z); k = dot3(p, d); q = k * k - dot3(p, p) + b.r * b.r
    q > 0f0 || return 1f9
    s = sqrt(q); -k - s > 1f-3 && return -k - s
    return -k + s > 1f-3 ? -k + s : 1f9
end
@inline function around(u::UInt32)                          # a direction, any as likely as another
    z = 2f0 * unit(u) - 1f0; t = 6.2831855f0 * unit(shake(u)); r = sqrt(max(0f0, 1f0 - z * z)); return (r * cos(t), r * sin(t), z)
end
@kernel function trace!(sum_, @Const(balls), count::Int32, eye::V3, turn::Float32, tilt::Float32, seed::UInt32, bounces::Int32)
    i, j = @index(Global, NTuple); w, h = size(sum_)
    u = shake((i % UInt32) * 0x1f123bb5 + shake((j % UInt32) + shake(seed)))
    X = (i - 0.5f0 * w + unit(u) - 0.5f0) / h; u = shake(u + 0x1); Y = (0.5f0 * h - j + unit(u) - 0.5f0) / h; u = shake(u + 0x1)
    a = unit3((1.05f0 * X, 1.05f0 * Y, 1f0)); b = (a[1], a[2] * cos(tilt) - a[3] * sin(tilt), a[2] * sin(tilt) + a[3] * cos(tilt))
    d = (b[1] * cos(turn) + b[3] * sin(turn), b[2], -b[1] * sin(turn) + b[3] * cos(turn)); o = eye; through = (1f0, 1f0, 1f0); got = (0f0, 0f0, 0f0)
    for _ in Int32(1):bounces
        near_ = 1f9; hit = Int32(0)
        for k in Int32(1):count; @inbounds t = meet(balls[k], o, d); t < near_ && (near_ = t; hit = k); end
        floor_ = d[2] < -1f-4 ? -o[2] / d[2] : 1f9
        if floor_ < near_ && floor_ < 60f0
            p = plus(o, scale(floor_, d)); k = (unsafe_trunc(Int32, floor(p[1])) + unsafe_trunc(Int32, floor(p[3]))) & Int32(1); c = k == 0 ? 0.72f0 : 0.28f0
            through = scale(c, through); u = shake(u + 0x1); d = unit3(plus((0f0, 1.0001f0, 0f0), around(u))); u = shake(shake(u)); o = plus(p, (0f0, 1f-3, 0f0)); continue
        end
        if hit == 0
            s = 0.5f0 * (d[2] + 1f0); got = plus(got, times(through, (0.09f0 + 0.10f0 * s, 0.10f0 + 0.16f0 * s, 0.17f0 + 0.30f0 * s))); break
        end
        @inbounds ball = balls[hit]
        ball.kind == 3 && (got = plus(got, times(through, ball.c)); break)
        p = plus(o, scale(near_, d)); n = scale(1f0 / ball.r, (p[1] - ball.x, p[2] - ball.y, p[3] - ball.z)); u = shake(u + 0x1); r = around(u); u = shake(shake(u))
        through = times(through, ball.c)
        if ball.kind == 0; d = unit3(plus(scale(1.0001f0, n), r)); o = plus(p, scale(1f-3, n))
        elseif ball.kind == 1; d = unit3(plus(minus(d, scale(2f0 * dot3(d, n), n)), scale(0.06f0, r))); o = plus(p, scale(1f-3, n))
        else
            inside = dot3(d, n) > 0f0; m = inside ? scale(-1f0, n) : n; e = inside ? 1.5f0 : 1f0 / 1.5f0; c = -dot3(d, m); k = 1f0 - e * e * (1f0 - c * c)
            f = 0.04f0 + 0.96f0 * (1f0 - c)^5; u = shake(u + 0x1)
            if k < 0f0 || unit(u) < f; d = unit3(plus(d, scale(2f0 * c, m))); o = plus(p, scale(1f-3, m))
            else; d = unit3(plus(scale(e, d), scale(e * c - sqrt(k), m))); o = plus(p, scale(-1f-3, m)); end
        end
    end
    @inbounds s = sum_[i, j]; @inbounds sum_[i, j] = (s[1] + got[1], s[2] + got[2], s[3] + got[3], s[4] + 1f0)
end
@kernel function print!(image, @Const(sum_)); i = @index(Global); @inbounds s = sum_[i]; t(x) = (y = 1.25f0 * x / s[4]; sqrt(y / (1f0 + 0.6f0 * y))); @inbounds image[i] = rgb(t(s[1]), t(s[2]), t(s[3])); end
mutable struct Room; balls::WebGPUVector{Ball}; sum_::WebGPUMatrix{NTuple{4,Float32}}; image::WebGPUMatrix{UInt32}; turn::Float32; tilt::Float32; n::UInt32; end
const R_ = Ref{Room}()
function start(w::Int32, h::Int32, n::Int32)::Nothing
    b = [Ball(0f0, 1f0, 0f0, 1f0, (0.98f0, 0.98f0, 0.99f0), Int32(2)), Ball(-2.3f0, 1f0, 0.9f0, 1f0, (0.92f0, 0.66f0, 0.38f0), Int32(1)), Ball(2.3f0, 1f0, 0.6f0, 1f0, (0.28f0, 0.42f0, 0.95f0), Int32(0)), Ball(0.5f0, 6.4f0, -1.5f0, 1.5f0, (9f0, 8.2f0, 7f0), Int32(3))]
    for k in 5:max(5, min(Int(n), 64))
        u = shake(k % UInt32); t = 2.39996f0 * k; r = 1.7f0 + 0.42f0 * sqrt(Float32(k)); s = 0.16f0 + 0.2f0 * unit(u); c = map(x -> 0.25f0 + 0.7f0 * x, (unit(shake(u + 0x1)), unit(shake(u + 0x2)), unit(shake(u + 0x3)))); kind = k % 9 == 0 ? 3 : k % 4 == 0 ? 2 : k % 3 == 0 ? 1 : 0
        push!(b, Ball(r * cos(t), s, r * sin(t), s, kind == 3 ? map(x -> 5f0 * x, c) : kind == 2 ? (0.97f0, 0.97f0, 0.97f0) : c, Int32(kind)))
    end
    R_[] = Room(WebGPUArray(b), fill!(WebGPUMatrix{NTuple{4,Float32}}(undef, Int(w), Int(h)), (0f0, 0f0, 0f0, 0f0)), WebGPUMatrix{UInt32}(undef, Int(w), Int(h)), 0f0, 0.23f0, 0x0); return nothing
end
function frame(rays::Float32, bounces::Float32, away::Float32)::Nothing
    r = R_[]; eye = (-away * sin(r.turn) * cos(r.tilt), 0.8f0 + away * sin(r.tilt), -away * cos(r.turn) * cos(r.tilt))
    for _ in 1:unsafe_trunc(Int32, rays); r.n += 0x1; trace!(GPU_, (8, 8))(r.sum_, r.balls, length(r.balls) % Int32, eye, r.turn, r.tilt, r.n, unsafe_trunc(Int32, bounces); ndrange = size(r.sum_)); end
    print!(GPU_, 64)(r.image, r.sum_; ndrange = length(r.image)); draw(r.image); return nothing
end
touch_(x::Float32, y::Float32, dx::Float32, dy::Float32)::Nothing = (r = R_[]; r.turn += 0.006f0 * dx; r.tilt = clamp(r.tilt + 0.005f0 * dy, 0.02f0, 1.4f0); again())
again()::Nothing = (fill!(R_[].sum_, (0f0, 0f0, 0f0, 0f0)); nothing)
