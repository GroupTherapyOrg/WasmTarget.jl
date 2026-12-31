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

# (its own method for pixels that are never NaN, which the one above would take the calls of)
WasmTarget.@wasm_overlay function ImageFiltering._imfilter_na!(
    r::ImageFiltering.AbstractResource,
    out::AbstractArray{S,N},
    img::AbstractArray{T,N},
    kernel::ImageFiltering.ProcessedKernel,
    na::typeof(isnan),
) where {T<:Union{Integer,ImageFiltering.FixedColorant},S,N}
    if ImageFiltering.isseparable(kernel)
        ImageFiltering.imfilter_na_separable!(r, out, img, kernel)
    else
        ImageFiltering.imfilter_na_inseparable!(r, out, img, fill(false, axes(img)), kernel)
    end
    return out
end

# A kernel of more than 30 elements goes through Fourier transforms, which are FFTW's, a C library no module has. A program that also has FFTL takes
# them from there (WasmTargetImageFilteringFFTLExt). Without it such a kernel is applied as a smaller one is: the same sums, to rounding, in more time
WasmTarget.@wasm_overlay function ImageFiltering.filter_algorithm(out, img, kernel::Union{ImageFiltering.ArrayType,Tuple{Vararg{ImageFiltering.ArrayType}}})
    kernel isa Tuple{ImageFiltering.AnyIIR,Vararg{ImageFiltering.AnyIIR}} && return ImageFiltering.IIR()      # (which has a method of its own there)
    sz = map(length, ImageFiltering.calculate_padding(kernel))
    return isa(kernel, Tuple) && length(kernel) > 1 ? ImageFiltering.FIRTiled(ImageFiltering.padded_tilesize(eltype(out), sz)) : ImageFiltering.FIR()
end

end # module WasmTargetImageFilteringExt
