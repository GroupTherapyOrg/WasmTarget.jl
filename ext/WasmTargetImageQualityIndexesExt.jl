module WasmTargetImageQualityIndexesExt

using WasmTarget, ImageQualityIndexes

# Upstream ImageQualityIndexes._ssim_statistics captures `window` inside `map(axes(x)) do a ... end`
# and then reassigns `window = ImageFiltering.kernelfactors(...)` on line 181, forcing Julia to
# box `window` in a `Core.Box` (`contents::Any`) and collapsing the entire SSIM pipeline to `Any`.
# Using a distinct local `kwindow` and `ntuple(_ -> window, Val(ndims(ref)))` eliminates both the
# Core.Box and the runtime-length Tuple(repeated(...)) while preserving exact SSIM semantics.
WasmTarget.@wasm_overlay function ImageQualityIndexes._ssim_statistics(
    x::ImageQualityIndexes.GenericImage,
    ref::ImageQualityIndexes.GenericImage,
    window;
    crop,
)
    local wlen = length(window)
    local o = wlen ÷ 2
    local region = map(axes(x)) do a
        length(a) > wlen ? (first(a) + o : last(a) - o) : UnitRange{Int}(first(a):last(a))
    end
    local full = map(a -> UnitRange{Int}(first(a):last(a)), axes(x))
    local R = crop ? CartesianIndices(region) : CartesianIndices(full)
    local kwindow = ImageQualityIndexes.ImageFiltering.kernelfactors(ntuple(_ -> window, Val(ndims(ref))))
    local μx = view(ImageQualityIndexes.ImageFiltering.imfilter(x, kwindow, "symmetric"), R)
    local μy = view(ImageQualityIndexes.ImageFiltering.imfilter(ref, kwindow, "symmetric"), R)
    local μx² = ImageQualityIndexes._mul.(μx, μx)
    local μy² = ImageQualityIndexes._mul.(μy, μy)
    local μxy = ImageQualityIndexes._mul.(μx, μy)
    local σx² = view(ImageQualityIndexes.ImageFiltering.imfilter(ImageQualityIndexes._mul.(x, x), kwindow, "symmetric"), R) .- μx²
    local σy² = view(ImageQualityIndexes.ImageFiltering.imfilter(ImageQualityIndexes._mul.(ref, ref), kwindow, "symmetric"), R) .- μy²
    local σxy = view(ImageQualityIndexes.ImageFiltering.imfilter(ImageQualityIndexes._mul.(x, ref), kwindow, "symmetric"), R) .- μxy
    return ImageQualityIndexes.channelview.((μx², μxy, μy², σx², σxy, σy²))
end

end # module WasmTargetImageQualityIndexesExt
