# one step of a cell, for both: `a` and `b` are ordinary Arrays, or arrays on the GPU
@inline function react(a, b, i, j, feed, kill)
    w, h = size(a)
    l = i == 1 ? w : i - 1; r = i == w ? 1 : i + 1
    d = j == 1 ? h : j - 1; u = j == h ? 1 : j + 1
    @inbounds begin
        x, y = a[i, j], b[i, j]
        dx = 0.2f0 * (a[l, j] + a[r, j] + a[i, d] + a[i, u]) + 0.05f0 * (a[l, d] + a[r, d] + a[l, u] + a[r, u]) - x
        dy = 0.2f0 * (b[l, j] + b[r, j] + b[i, d] + b[i, u]) + 0.05f0 * (b[l, d] + b[r, d] + b[l, u] + b[r, u]) - y
    end
    return x + dx - x * y * y + feed * (1 - x), y + 0.5f0 * dy + x * y * y - (kill + feed) * y
end
@inline function shade(y::Float32)
    t = clamp(y * 2.6f0, 0f0, 1f0); c(x) = unsafe_trunc(UInt32, 255f0 * clamp(x, 0f0, 1f0))
    return c(0.04f0 + 1.1f0 * t * t) | c(0.05f0 + 0.9f0 * t) << 8 | c(0.12f0 + 1.3f0 * sqrt(t) * (1.15f0 - 0.45f0 * t)) << 16 | 0xff000000
end
@inline seeded(i, j, w, h) = any(k -> (i - (k * 97 + 60) % w)^2 + (j - (k * 151 + 80) % h)^2 <= 36, 0:11)
