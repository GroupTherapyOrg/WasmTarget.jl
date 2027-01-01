# FFTW's functions, which FFTL does in Wasm once it is loaded too, the filters that go through them, and FFTL's own functions.
# (FFTL has functions of its own under FFTW's names, so a program that has both takes one of them by `import`)
module FourierPrograms
using FFTW, ImageFiltering
import FFTL
r(x) = round(x; digits = 8) + 0.0
r(z::Complex) = complex(r(real(z)), r(imag(z)))
list(a) = string(size(a), " ", join(r.(vec(collect(a))), ","))
wave(n::Int64, k = 12) = [sin(0.7i * n) + 0.2i for i in 1:k]
field(n::Int64) = [sin(0.7i * n) * cos(0.5j) for i in 1:6, j in 1:5]
f1(n::Int64) = list(fft(complex(wave(n))))
f2(n::Int64) = list(rfft(wave(n, 11 + n)))
f3(n::Int64) = list(irfft(rfft(wave(n)), 12))
f4(n::Int64) = list(ifft(fft(field(n))))
f5(n::Int64) = list(fft(field(n), 1 + n % 2))
f6(n::Int64) = list(rfft(field(n)))
f7(n::Int64) = list(fftshift(fft(complex(wave(n, 7)))))
f8(n::Int64) = list(dct(wave(n)))
f9(n::Int64) = list(idct(dct(field(n))))
f0(n::Int64) = (p = plan_fft(complex(wave(n))); list(p * complex(wave(n + 1))))
h1(n::Int64) = list(FFTL.fft(complex(wave(n))))
h2(n::Int64) = list(FFTL.rfft(field(n)))
h3(n::Int64) = list(FFTL.irfft(FFTL.rfft(wave(n, 9)), 9))
h4(n::Int64) = list(FFTL.ifft(FFTL.fft(field(n), 1), 1))
g1(n::Int64) = list(imfilter([0.5 + 0.4sin(0.7i * n) * cos(0.5j) for i in 1:24, j in 1:20], centered(ones(7, 7) ./ 49), "replicate", Algorithm.FFT()))
end
