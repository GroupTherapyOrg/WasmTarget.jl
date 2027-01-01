# ImageTransformations, ImageMorphology, ImageSegmentation: what moves, grows and joins pixels
module ImageShapePrograms
using ImageTransformations, ImageMorphology, ImageSegmentation, CoordinateTransformations, Rotations, OffsetArrays
r(x) = round(x; sigdigits = 8)
list(a) = string(size(a), " ", join(r.(vec(collect(a))), ","))
picture(n::Int64, h = 9, w = 10) = [0.5 + 0.4sin(0.7i * n) * cos(0.5j) for i in 1:h, j in 1:w]
blobs(n::Int64) = [mod(i * j + n * i, 7) < 3 for i in 1:9, j in 1:10]
f1(n::Int64) = list(imresize(picture(n), (6, 5 + n)))
f2(n::Int64) = list(imresize(picture(n); ratio = 1 + n / 2))
f3(n::Int64) = list(imrotate(picture(n), n * π / 7; fillvalue = 0.0))
f4(n::Int64) = list(warp(picture(n), recenter(RotMatrix(0.2n), (5.0, 5.5)); fillvalue = 0.0))
f5(n::Int64) = list(restrict(picture(n)))
g1(n::Int64) = string(Int.(erode(blobs(n))), Int.(dilate(blobs(n))))
g2(n::Int64) = string(Int.(opening(blobs(n))), Int.(closing(blobs(n))))
g3(n::Int64) = string(label_components(blobs(n)))
g4(n::Int64) = list(distance_transform(feature_transform(blobs(n))))
g5(n::Int64) = list(tophat(picture(n)))
g6(n::Int64) = string(Int.(thinning(blobs(n))))
g7(n::Int64) = (l = label_components(blobs(n)); string(component_lengths(l), component_boxes(l), component_boxes(UInt64.(l))))
h1(n::Int64) = (s = seeded_region_growing(picture(n), [(CartesianIndex(2, 2), 1), (CartesianIndex(8, 8), 2)]); string(labels_map(s)))
h2(n::Int64) = (s = felzenszwalb(picture(n), 0.5, 3); string(labels_map(s)))
h3(n::Int64) = (p = picture(n); m = label_components(p .< 0.3); string(labels_map(watershed(p, m))))
end
