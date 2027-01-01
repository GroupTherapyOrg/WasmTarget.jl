using ImageFiltering, ImageBinarization

# a disk and a square on a grey slope, with a little noise
function picture(n)
    img = [0.25 + 0.3 * i / n for i in 1:n, j in 1:n]
    for i in 1:n, j in 1:n
        x, y = i / n, j / n
        (x - 0.35)^2 + (y - 0.62)^2 < 0.05 && (img[i, j] = 0.95)
        0.55 < x < 0.85 && 0.15 < y < 0.45 && (img[i, j] = 0.05)
        img[i, j] += 0.12 * sin(91.7 * i + 47.3 * j * j)
    end
    return clamp.(img, 0.0, 1.0)
end

blurred(img, width) = imfilter(img, Kernel.gaussian(width))

function edges(img, width)
    down, across = imgradients(blurred(img, width), KernelFactors.sobel)
    strength = hypot.(down, across)
    return strength ./ maximum(strength)
end

two_tones(img, width) = Float64.(binarize(blurred(img, width), Otsu()))
