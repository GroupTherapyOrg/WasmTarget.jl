include("live.jl"); using FFTL, Random, LinearAlgebra; Random.seed!(1); include("fftl.jl")
bad = 0
function try_(name, f, x)
    global bad; want = f(x)
    r = try; Array(f(WebGPUArray(x))); catch e; first(sprint(showerror, e), 700); end
    if r isa String; bad += 1; println("✗ ", name, ": ", r); return; end
    err = norm(r - want) / norm(want); err < 1e-5 || (bad += 1); println(err < 1e-5 ? "✓ " : "✗ ", name, " relative difference ", round(err, sigdigits = 2))
end
for n in (8, 1000, 1024, 2048, 4096, 8192, 97, 1009, 65536, 2^20); try_("fft $n", FFTL.fft, rand(ComplexF32, n)); end
try_("ifft 1024", FFTL.ifft, rand(ComplexF32, 1024)); try_("fft 128×96", FFTL.fft, rand(ComplexF32, 128, 96)); try_("fft 32×32×32", FFTL.fft, rand(ComplexF32, 32, 32, 32))
try_("rfft 1024", FFTL.rfft, rand(Float32, 1024)); try_("rfft 256×128", FFTL.rfft, rand(Float32, 256, 128)); try_("irfft 1024", y -> FFTL.irfft(y, 1024), rand(ComplexF32, 513) .* Float32[0; ones(511); 0])
try_("fft along 2", x -> FFTL.fft(x, 2), rand(ComplexF32, 64, 128)); r2r(k) = x -> FFTL.plan_r2r(x, k, 1) * x
for (n, k) in (("DCT-II", FFTL.REDFT10), ("DCT-III", FFTL.REDFT01)), m in (64, 100, 1024); try_("$n of $m", r2r(k), rand(Float32, m)); end
try_("DCT-II along 2 of 64×48", x -> FFTL.plan_r2r(x, FFTL.REDFT10, 2) * x, rand(Float32, 64, 48)); try_("fft 4096×16 along 1", x -> FFTL.fft(x, 1), rand(ComplexF32, 4096, 16))
println(bad, " wrong")
