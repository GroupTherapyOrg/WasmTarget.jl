# What the 3-D WaterLily demos share: a picture of the swirls in a box of water, by a ray for each pixel. The mouse turns the view
include("lily.jl")
# where the water turns more than it stretches (the Q criterion), at the middle of a cell
@kernel function swirl!(q, @Const(u), center::SVector{3,Float32}, radius::Float32, size_::Float32)
    I = @index(Global, Cartesian) + CartesianIndex(1, 1, 1); near = radius > 0 && sum(abs2, SVector(Float32.(Tuple(I))) - center) < (radius + 2)^2
    J = SMatrix{3,3,Float32}(ntuple(k -> WaterLily.∂((k - 1) % 3 + 1, (k - 1) ÷ 3 + 1, I, u), Val(9)))
    @inbounds q[I] = near ? 0f0 : -0.5f0 * sum(J .* J') * size_^2
end
# a number between the cells' middles
@inline function between(a, x::SVector{3,Float32})
    lo = clamp.(floor.(x), 1f0, Float32.(SVector(size(a))) .- 1f0); f = x - lo; i, j, k = unsafe_trunc.(Int32, lo)
    at(di, dj, dk) = @inbounds a[i+di, j+dj, k+dk]
    along(dj, dk) = at(0, dj, dk) + f[1] * (at(1, dj, dk) - at(0, dj, dk))
    low = along(0, 0) + f[2] * (along(1, 0) - along(0, 0)); high = along(0, 1) + f[2] * (along(1, 1) - along(0, 1))
    return low + f[3] * (high - low)
end
# each pixel sends a ray through the box, to the first place where the water turns faster than `level`, or to the sphere
@kernel function look!(image, @Const(q), eye::SVector{3,Float32}, ahead::SVector{3,Float32}, right::SVector{3,Float32}, up::SVector{3,Float32}, level::Float32, center::SVector{3,Float32}, radius::Float32)
    i, j = @index(Global, NTuple); w, h = size(image); box = Float32.(SVector(size(q)))
    d = ahead + ((i - 0.5f0) / w - 0.5f0) * 1.5f0 * right + (0.5f0 - (j - 0.5f0) / h) * up; d = d / √sum(abs2, d)
    a = (2.5f0 .- eye) ./ d; b = (box .- 1.5f0 .- eye) ./ d; near = max(maximum(min.(a, b)), 0f0); far = minimum(max.(a, b))
    c = eye - center; half = sum(c .* d); inside = half^2 - sum(abs2, c) + radius^2; ball = radius > 0 && inside > 0 ? -half - √inside : Inf32; solid = near < ball < far
    solid && (far = ball)
    t = near; was = 0f0; found = false
    for _ in 1:400
        t < far || break
        now = between(q, eye + t * d)
        if now > level; t -= (now - level) / max(now - was, 1f-9); found = true; break; end
        was = now; t += 1f0
    end
    fog = 0.03f0 + 0.05f0 * (0.5f0 - (j - 0.5f0) / h); r, g, bl = fog, fog + 0.01f0, fog + 0.07f0
    if found || solid
        p = eye + (found ? t : far) * d; light = SA[0.35f0, 0.8f0, -0.48f0]
        if found
            e = 0.7f0; x, y, z = SA[e, 0f0, 0f0], SA[0f0, e, 0f0], SA[0f0, 0f0, e]
            n = -SA[between(q, p + x) - between(q, p - x), between(q, p + y) - between(q, p - y), between(q, p + z) - between(q, p - z)]
        else; n = p - center; end
        n = n / max(√sum(abs2, n), 1f-9); lit = 0.25f0 + 0.75f0 * max(sum(n .* light), 0f0); rim = (1f0 - abs(sum(n .* d)))^3; shine = max(sum((light - d) .* n) / 1.8f0, 0f0)^40
        s = clamp((p[1] - center[1]) / (box[1] - center[1]), 0f0, 1f0)          # (orange to blue along the box)
        cr, cg, cb = found ? (1f0 - 0.85f0 * s, 0.45f0 + 0.15f0 * s, 0.12f0 + 0.88f0 * s) : (0.81f0, 0.85f0, 0.89f0)
        r, g, bl = lit * cr + 0.35f0 * rim + 0.5f0 * shine, lit * cg + 0.35f0 * rim + 0.5f0 * shine, lit * cb + 0.4f0 * rim + 0.5f0 * shine
    end
    @inbounds image[i, j] = rgb(r, g, bl)
end
const PICTURE = Ref{WebGPUMatrix{UInt32}}(); const TURN = Ref(SA[0.55f0, 0.35f0])
"Draw the swirls of `s` that are stronger than `level` (speed / size)², seen from `far` heights of the box away, and a sphere if `radius` is not 0."
function look_at!(s, level::Float32, far::Float32, center, radius)
    q = s.flow.σ; inner = size(q) .- 2; swirl!(GPU_, 64)(q, s.flow.u, center, radius, Float32(s.L / s.U); ndrange = inner)
    a, b = TURN[]; box = Float32.(SVector(inner)); ahead = SA[sin(a) * cos(b), -sin(b), cos(a) * cos(b)]; right = SA[cos(a), 0f0, -sin(a)]; up = SA[sin(a) * sin(b), cos(b), cos(a) * sin(b)]
    look!(GPU_, 64)(PICTURE[], q, box / 2 .+ 1.5f0 - far * box[2] * ahead, ahead, right, up, level, center, radius; ndrange = size(PICTURE[])); draw(PICTURE[]); return nothing
end
touch_(x::Float32, y::Float32, dx::Float32, dy::Float32)::Nothing = ((a, b) = TURN[]; TURN[] = SA[a - dx / 200, clamp(b + dy / 200, -1.4f0, 1.4f0)]; nothing)
now_(k::Int32)::Float64 = k == 1 ? Float64(WaterLily.sim_time(SIM[])) : k == 2 ? Float64(length(SIM[].pois.n)) : Float64(sum(abs2, SIM[].flow.u))
steps!(s, n::Int32) = for k in 1:n; HOLD[] = k < n && HELD[] > 0; sim_step!(s; remeasure = false, poisson_kwargs = (; itmx = s.clock.it < 5 ? 32 : 1)); end
