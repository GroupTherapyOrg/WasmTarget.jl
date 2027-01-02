include("wgsl.jl"); using Printf
poly(x::Float32) = 2x * x + 1
ker(v::Float32) = (for k in 1:64; v = v * 0.99f0 + 1.5f0; end; v)
mandel(x::Float32, y::Float32) = (a = b = 0f0; n = 0; while n < 200 && a * a + b * b < 4f0; (a, b) = (a * a - b * b + x, 2a * b + y); n += 1; end; Float32(n))
piece(x::Float32) = x > 1.5f0 ? floor(x) : x < -1f0 ? -x : muladd(x, x, 0.5f0)
newton(x::Float32) = (r = abs(x) + 1f0; for _ in Int32(1):Int32(8); r = 0.5f0 * (r + (abs(x) + 1f0) / r); end; r)
collatz(x::Int32) = (n = 0; m = abs(Int64(x)) + 1; while m != 1 && n < 50; m = isodd(m) ? 3m + 1 : m ÷ 2; n += 1; end; n)
N = 1_000_000; x = Float32.(range(-2, 2; length = N)); y = Float32.(reverse(range(-1.2, 1.1; length = N)))
isdir("out") || mkdir("out"); write("out/x.bin", x); write("out/y.bin", y); names = []
for f in (poly, ker, mandel, piece, newton); T = f === mandel ? Tuple{Float32,Float32} : Tuple{Float32}
    f1 = T === Tuple{Float32} ? map(f, x) : map(f, x, y); one = 1e3 * minimum(@elapsed(T === Tuple{Float32} ? map!(f, f1, x) : map!(f, f1, x, y)) for _ in 1:3)
    t = @elapsed (code, rt) = wgsl_map(f, T); t = @elapsed (code, rt) = wgsl_map(f, T)
    write("out/$f.wgsl", code); write("out/$f.bin", f1); push!(names, f); @printf("%s: WGSL written in %.1f ms, %d bytes; native Julia, one thread %.1f ms\n", f, 1e3t, sizeof(code), one)
end
write("out/names.json", "[" * join(("[\"$f\",$(f === mandel ? 2 : 1)]" for f in names), ",") * "]")
for f in (collatz, ); try; wgsl_map(f, Tuple{Int32}); println(f, " written"); catch e; println(f, ": ", sprint(showerror, e)[1:min(end, 160)]); end; end
