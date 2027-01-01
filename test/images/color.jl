# ImageCore, Colors, ImageBinarization, ImageContrastAdjustment: pixels as colours, and as bytes
module ImageColorPrograms
using ImageCore, Colors, ImageBinarization, ImageContrastAdjustment, ImageFiltering
r(x) = round(x; sigdigits = 8)
list(a) = string(size(a), " ", join(r.(vec(collect(a))), ","))
picture(n::Int64, h = 12, w = 11) = [0.5 + 0.4sin(0.7i * n) * cos(0.5j) for i in 1:h, j in 1:w]
photo(n::Int64) = [RGB{N0f8}(mod(i * n, 10) / 10, j / 10, 0.3) for i in 1:6, j in 1:5]
f1(n::Int64) = list(Float64.(channelview(Gray.(photo(n)))))
f2(n::Int64) = list(Float64.(channelview(imfilter(RGB{Float64}.(photo(n)), Kernel.gaussian(1)))))
f3(n::Int64) = (c = HSV(RGB(0.1n, 0.5, 0.9)); string(r(c.h), " ", r(c.s), " ", r(c.v), " ", hex(RGB(0.1n, 0.5, 0.9))))
f4(n::Int64) = (c = Lab(RGB(0.1n, 0.5, 0.9)); string(r(c.l), " ", r(c.a), " ", r(c.b), " ", r(colordiff(colorant"red", RGB(0.1n, 0, 0)))))
f5(n::Int64) = string(collect(rawview(channelview(photo(n))))[:, 1:2, n], reinterpret(UInt8, N0f8(0.1n)))
f6(n::Int64) = string(colorview(RGB, picture(n, 3, 2))[n > 2 ? 1 : n])
f7(n::Int64) = string(photo(n)[1, 1], " ", Gray{N0f8}(0.1n), " ", parse(Colorant, "steelblue"))
g1(n::Int64) = string(Int.(binarize(picture(n), Otsu()) .> 0.5))
g2(n::Int64) = string(Int.(binarize(picture(n), AdaptiveThreshold(window_size = 5)) .> 0.5), Int.(binarize(picture(n), Niblack()) .> 0.5))
g3(n::Int64) = string(r(find_threshold(picture(n), Otsu())), " ", r(find_threshold(picture(n), Yen())))
g4(n::Int64) = list(adjust_histogram(picture(n), Equalization(nbins = 16)))
g5(n::Int64) = list(adjust_histogram(picture(n), GammaCorrection(gamma = 1 + n / 2)))
g6(n::Int64) = list(adjust_histogram(picture(n), LinearStretching(dst_minval = 0.1n, dst_maxval = 1.0)))
g7(n::Int64) = list(adjust_histogram(picture(n, 16, 16), AdaptiveEqualization(nbins = 16, rblocks = 2, cblocks = 2, clip = 0.2)))
end
