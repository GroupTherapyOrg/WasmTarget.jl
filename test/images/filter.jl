# ImageFiltering, ImageEdgeDetection, ImageQualityIndexes: what reads a pixel's neighbours
module ImageFilterPrograms
using ImageFiltering, ImageEdgeDetection, ImageQualityIndexes, OffsetArrays
r(x) = round(x; sigdigits = 8)
list(a) = string(size(a), " ", join(r.(vec(collect(a))), ","))
picture(n::Int64, h = 12, w = 11) = [0.5 + 0.4sin(0.7i * n) * cos(0.5j) + (i > 5 && j > 4 ? 0.1 : 0.0) for i in 1:h, j in 1:w]
f1(n::Int64) = list(imfilter(picture(n), Kernel.gaussian(1.0)))
f2(n::Int64) = list(imfilter(picture(n), KernelFactors.gaussian((1.0, 0.5 + n)), "reflect"))
f3(n::Int64) = (g = imgradients(picture(n), KernelFactors.sobel); string(list(g[1]), list(g[2])))
f4(n::Int64) = list(imfilter(picture(n), Kernel.Laplacian()))
f5(n::Int64) = list(imfilter(picture(n), centered([0.0 1 0; 1 -n 1; 0 1 0]), Fill(0.25)))
f6(n::Int64) = list(imfilter(picture(n), Kernel.DoG(1.0), "circular"))
f7(n::Int64) = list(imfilter(picture(n, 24, 20), centered(ones(9, 9) ./ 81), "replicate", Algorithm.FIR()))
f8(n::Int64) = list(mapwindow(maximum, picture(n), (3, 3)))
f9(n::Int64) = list(padarray(picture(n, 4, 3), Pad(:symmetric, 2, n)))
f0(n::Int64) = string(findall(canny(picture(n, 20, 20), (Percentile(80), Percentile(20)), 1.4)))
g1(n::Int64) = string(r(assess_ssim(picture(n, 16, 16), picture(n + 1, 16, 16))))
g2(n::Int64) = string(r(assess_psnr(picture(n), picture(n + 1))))
canny(img, (high, low), σ) = detect_edges(img, Canny(spatial_scale = σ, high = high, low = low)) .> 0
end
