# a neural network that learns a picture while you watch: given where a point is, it says which color is there. The network, its gradient and
# Adam are written with arrays (`.`, `mul!`), as on the processor; `*` of two matrices is GPUArrays' or the kernel here, whichever the types allow
using LinearAlgebra
const HIDDEN = 64; const WAVES = 48; const BATCH = 2048
const Mat = WebGPUMatrix{Float32}
@kernel function times!(c, @Const(a), @Const(b)); i, j = @index(Global, NTuple); s = 0f0; @inbounds for k in 1:size(a, 2); s += a[i, k] * b[k, j]; end; @inbounds c[i, j] = s; end
@kernel function times_t!(c, @Const(a), @Const(b)); i, j = @index(Global, NTuple); s = 0f0; @inbounds for k in 1:size(a, 2); s += a[i, k] * b[j, k]; end; @inbounds c[i, j] = s; end   # a * b'
@kernel function t_times!(c, @Const(a), @Const(b)); i, j = @index(Global, NTuple); s = 0f0; @inbounds for k in 1:size(a, 1); s += a[k, i] * b[k, j]; end; @inbounds c[i, j] = s; end   # a' * b
@inline sigmoid(x::Float32) = 1f0 / (1f0 + exp(-x))
# where a point is, as waves of many lengths and a one (the bias)
@inline function wave(k::Int, x::Float32, y::Float32)
    k == 2WAVES + 1 && return 1f0
    u = shake((k <= WAVES ? k : k - WAVES) % UInt32); long = 1.5f0 + 11f0 * unit(shake(u + 0x7))^2; a = 6.2831855f0 * unit(u); p = long * (cos(a) * x + sin(a) * y)
    return k <= WAVES ? sin(p) : cos(p)
end
@kernel function look!(waves, want, @Const(goal), seed::UInt32)          # a batch of points anywhere, and the colors there
    n = @index(Global); u = shake(shake(n % UInt32) + seed); x = unit(u); y = unit(shake(u + 0x3)); w, h = size(goal)
    for k in 1:size(waves, 1); @inbounds waves[k, n] = wave(k, x, y); end
    i = unsafe_trunc(Int32, x * w) + 1; j = unsafe_trunc(Int32, y * h) + 1; @inbounds c = goal[min(i, w), min(j, h)]
    for k in 1:3; @inbounds want[k, n] = Float32((c >> (8 * (k - 1))) & 0xff) / 255f0; end
end
@kernel function everywhere!(waves, w::Int32); n = @index(Global); h = size(waves, 2) ÷ w; x = (Float32((n - 1) % w) + 0.5f0) / w; y = (Float32((n - 1) ÷ w) + 0.5f0) / h; for k in 1:size(waves, 1); @inbounds waves[k, n] = wave(k, x, y); end; end
mutable struct Layer; w::Mat; grad::Mat; m::Mat; v::Mat; end
@kernel function weights!(w, seed::UInt32, scale::Float32); i = @index(Global); u = shake(shake(i % UInt32) + seed); @inbounds w[i] = scale * sqrt(-2f0 * log(max(unit(u), 1f-7))) * cos(6.2831855f0 * unit(shake(u + 0x5))); end
function Layer(from::Int, to::Int, seed::Integer)
    w = Mat(undef, to, from); weights!(GPU_, 64)(w, seed % UInt32, sqrt(2f0 / from); ndrange = length(w)); z() = fill!(Mat(undef, to, from), 0f0); return Layer(w, z(), z(), z())
end
struct Pass; waves::Mat; h1::Mat; h2::Mat; out::Mat; end
Pass(n::Int) = Pass(Mat(undef, 2WAVES + 1, n), Mat(undef, HIDDEN, n), Mat(undef, HIDDEN, n), Mat(undef, 3, n))
mutable struct Student; l1::Layer; l2::Layer; l3::Layer; batch::Pass; whole::Pass; want::Mat; d1::Mat; d2::Mat; d3::Mat; goal::WebGPUMatrix{UInt32}; image::WebGPUMatrix{UInt32}; w::Int; h::Int; step::Int; end
const N_ = Ref{Student}()
function guess!(s::Student, p::Pass)
    n = size(p.out, 2); times!(GPU_, (8, 8))(p.h1, s.l1.w, p.waves; ndrange = (HIDDEN, n)); p.h1 .= max.(p.h1, 0f0)
    times!(GPU_, (8, 8))(p.h2, s.l2.w, p.h1; ndrange = (HIDDEN, n)); p.h2 .= max.(p.h2, 0f0)
    times!(GPU_, (8, 8))(p.out, s.l3.w, p.h2; ndrange = (3, n)); p.out .= sigmoid.(p.out); return nothing
end
function adam!(l::Layer, rate::Float32, t::Int)
    l.m .= 0.9f0 .* l.m .+ 0.1f0 .* l.grad; l.v .= 0.99f0 .* l.v .+ 0.01f0 .* l.grad .* l.grad
    r = rate * sqrt(1f0 - 0.99f0^t) / (1f0 - 0.9f0^t); l.w .-= r .* l.m ./ (sqrt.(l.v) .+ 1f-7); return nothing
end
function learn!(s::Student, rate::Float32)
    s.step += 1; b = s.batch; look!(GPU_, 64)(b.waves, s.want, s.goal, shake(s.step % UInt32); ndrange = BATCH); guess!(s, b)
    s.d3 .= (b.out .- s.want) .* b.out .* (1f0 .- b.out) .* (2f0 / BATCH)                       # what the colors missed by, carried back through each layer
    t_times!(GPU_, (8, 8))(s.d2, s.l3.w, s.d3; ndrange = size(s.d2)); s.d2 .*= b.h2 .> 0f0
    t_times!(GPU_, (8, 8))(s.d1, s.l2.w, s.d2; ndrange = size(s.d1)); s.d1 .*= b.h1 .> 0f0
    times_t!(GPU_, (8, 8))(s.l3.grad, s.d3, b.h2; ndrange = size(s.l3.grad)); times_t!(GPU_, (8, 8))(s.l2.grad, s.d2, b.h1; ndrange = size(s.l2.grad)); times_t!(GPU_, (8, 8))(s.l1.grad, s.d1, b.waves; ndrange = size(s.l1.grad))
    adam!(s.l1, rate, s.step); adam!(s.l2, rate, s.step); adam!(s.l3, rate, s.step); return nothing
end
# the picture to learn: Julia's three circles, on a sky
@kernel function paint!(goal, t::Float32)
    i, j = @index(Global, NTuple); w, h = size(goal); x = (i - 0.5f0) / w; y = (j - 0.5f0) / h; k = Float32(w) / h
    c = (0.07f0 + 0.10f0 * y, 0.09f0 + 0.16f0 * y, 0.20f0 + 0.25f0 * y)
    for (a, b, color) in ((0.5f0, 0.30f0, (0.22f0, 0.60f0, 0.15f0)), (0.34f0, 0.68f0, (0.80f0, 0.24f0, 0.20f0)), (0.66f0, 0.68f0, (0.58f0, 0.35f0, 0.70f0)))
        d = sqrt((k * (x - a))^2 + (y - b)^2); e = clamp((0.19f0 - d) * h, 0f0, 1f0); c = map((p, q) -> p + e * (q - p), c, color)
    end
    @inbounds goal[i, j] = rgb(c...)
end
@kernel function dab!(goal, x::Float32, y::Float32, c::UInt32); i, j = @index(Global, NTuple); (i - x)^2 + (j - y)^2 < 300f0 && (@inbounds goal[i, j] = c); end
# left, the picture; right, what the network makes of it, each of its points as large as needed
@kernel function beside!(image, @Const(goal), @Const(out), w::Int32, h::Int32)
    i, j = @index(Global, NTuple); W, H = size(image); half = W ÷ 2
    if i <= half; @inbounds image[i, j] = goal[i, j]
    else
        a = Int32(((i - half - 1) * w) ÷ half); b = Int32(((j - 1) * h) ÷ H); n = a + b * w + 1; @inbounds image[i, j] = rgb(out[1, n], out[2, n], out[3, n])
    end
end
function start(w::Int32, h::Int32, n::Int32)::Nothing
    half = Int(w) ÷ 2; a = Int(n); b = a * Int(h) ÷ half; d(k) = Mat(undef, k, BATCH)
    s = Student(Layer(2WAVES + 1, HIDDEN, 11), Layer(HIDDEN, HIDDEN, 22), Layer(HIDDEN, 3, 33), Pass(BATCH), Pass(a * b), d(3), d(HIDDEN), d(HIDDEN), d(3), WebGPUMatrix{UInt32}(undef, half, Int(h)), WebGPUMatrix{UInt32}(undef, Int(w), Int(h)), a, b, 0)
    everywhere!(GPU_, 64)(s.whole.waves, a % Int32; ndrange = a * b); paint!(GPU_, (8, 8))(s.goal, 0f0; ndrange = size(s.goal)); N_[] = s; return nothing
end
function frame(steps::Float32, rate::Float32, brush::Float32)::Nothing
    s = N_[]; for _ in 1:unsafe_trunc(Int32, steps); learn!(s, 1f-3 * rate); end
    guess!(s, s.whole); beside!(GPU_, (8, 8))(s.image, s.goal, s.whole.out, s.w % Int32, s.h % Int32; ndrange = size(s.image)); draw(s.image); return nothing
end
function touch_(x::Float32, y::Float32, dx::Float32, dy::Float32)::Nothing
    s = N_[]; x > size(s.goal, 1) && (x -= size(s.goal, 1)); dab!(GPU_, (8, 8))(s.goal, x, y, 0xff3fd0ff; ndrange = size(s.goal)); return nothing
end
function again()::Nothing                                  # forget all of it, and the paint
    s = N_[]; n(l, k) = (weights!(GPU_, 64)(l.w, k % UInt32, sqrt(2f0 / size(l.w, 2)); ndrange = length(l.w)); fill!(l.m, 0f0); fill!(l.v, 0f0)); n(s.l1, 11 + s.step); n(s.l2, 22 + s.step); n(s.l3, 33 + s.step); s.step = 0
    paint!(GPU_, (8, 8))(s.goal, 0f0; ndrange = size(s.goal)); return nothing
end
