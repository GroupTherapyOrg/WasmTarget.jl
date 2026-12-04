module WasmTargetImageFilteringExt

using WasmTarget, ImageFiltering

# Specialize the untyped `na` predicate parameter in ImageFiltering._imfilter_na! (e.g. `isnan`),
# which Julia otherwise widens to `::Function`, causing dynamic broadcast dispatch in Canny/imfilter.
WasmTarget.@wasm_overlay function ImageFiltering._imfilter_na!(
    r::ImageFiltering.AbstractResource,
    out::AbstractArray{S,N},
    img::AbstractArray{T,N},
    kernel::ImageFiltering.ProcessedKernel,
    na::F,
) where {T,S,N,F}
    naflag = na.(img)
    hasna = any(naflag)
    if ImageFiltering.isseparable(kernel) && !hasna
        ImageFiltering.imfilter_na_separable!(r, out, img, kernel)
    else
        ImageFiltering.imfilter_na_inseparable!(r, out, img, naflag, kernel)
    end
    return out
end

end # module WasmTargetImageFilteringExt
