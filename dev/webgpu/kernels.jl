# kernels as people write them with KernelAbstractions, each checked against the same kernel on the CPU
@kernel function saxpy!(y, a, @Const(x)); i = @index(Global); @inbounds y[i] = a * x[i] + y[i]; end
@kernel function blur!(o, @Const(a)); i, j = @index(Global, NTuple); n, m = size(a); @inbounds o[i, j] = (a[max(i - 1, 1), j] + a[min(i + 1, n), j] + a[i, max(j - 1, 1)] + a[i, min(j + 1, m)]) / 4; end
@kernel function mandel!(o, w, h)
    i, j = @index(Global, NTuple); cx = 3f0 * i / w - 2f0; cy = 2f0 * j / h - 1f0; a = b = 0f0; n = 0
    while n < 100 && a * a + b * b < 4f0; (a, b) = (a * a - b * b + cx, 2a * b + cy); n += 1; end
    @inbounds o[i, j] = n
end
@kernel function matmul!(c, @Const(a), @Const(b)); i, j = @index(Global, NTuple); s = 0f0; for k in axes(a, 2); @inbounds s += a[i, k] * b[k, j]; end; @inbounds c[i, j] = s; end
struct Body; p::NTuple{3,Float32}; m::Float32; end
@kernel function gravity!(f, @Const(bodies)); i = @index(Global); @inbounds me = bodies[i]; ax = ay = az = 0f0
    for j in eachindex(bodies); @inbounds o = bodies[j]; d = o.p .- me.p; r2 = sum(abs2, d) + 0.01f0; w = o.m / (r2 * sqrt(r2)); ax += w * d[1]; ay += w * d[2]; az += w * d[3]; end
    @inbounds f[i] = (ax, ay, az); end
@kernel function groupsum!(o, @Const(x)); g = @index(Group); l = @index(Local); t = @localmem Float32 (64,); @inbounds t[l] = x[(g - 1) * 64 + l]; @synchronize
    if l == 1; s = 0f0; for k in 1:64; @inbounds s += t[k]; end; @inbounds o[g] = s; end; end
@kernel function histogram!(h, @Const(x)); i = @index(Global); @inbounds b = clamp(floor(Int, x[i] * 16) + 1, 1, 16); Atomix.@atomic h[b] += Int32(1); end
@kernel function floatsum!(s, @Const(x)); i = @index(Global); @inbounds v = round(x[i] * 64f0); Atomix.@atomic s[1] += v; end
@kernel function bits!(o, @Const(x)); i = @index(Global); @inbounds v = x[i]; @inbounds o[i] = (v << 7) ⊻ (v >>> 3) + v ÷ 7 - v % 11 + count_ones(v) * (v >> 5) + leading_zeros(v) - trailing_zeros(v | 1); end
@kernel function private!(o, @Const(x)); i = @index(Global); p = @private Float32 (4,); @inbounds for k in 1:4; p[k] = x[i] * k; end; @inbounds o[i] = p[1] + p[4] - p[mod1(i, 4)]; end
@kernel function outside!(o, @Const(x)); i = @index(Global); o[i] = x[i+1]; end
@kernel function double!(o, @Const(x)); i = @index(Global); @inbounds o[i] = 0.5 * x[i]; end
