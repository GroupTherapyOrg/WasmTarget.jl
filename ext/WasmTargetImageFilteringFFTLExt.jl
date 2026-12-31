module WasmTargetImageFilteringFFTLExt

using WasmTarget, ImageFiltering, FFTL

# With FFTL's transforms, ImageFiltering's own choice between them and a direct sum (imfilter.jl filter_algorithm), which
# WasmTargetImageFilteringExt has no transforms for
WasmTarget.@wasm_overlay function ImageFiltering.filter_algorithm(out::AbstractArray, img::AbstractArray, kernel::Union{ImageFiltering.ArrayType,Tuple{Vararg{ImageFiltering.ArrayType}}})
    kernel isa Tuple{ImageFiltering.AnyIIR,Vararg{ImageFiltering.AnyIIR}} && return ImageFiltering.IIR()      # (which has a method of its own there)
    if ImageFiltering.maxlen(kernel) > 30 && eltype(img) <: Union{Number,ImageFiltering.Colorant} && all(isfinite, img)
        return ImageFiltering.FFT()
    end
    sz = map(length, ImageFiltering.calculate_padding(kernel))
    return isa(kernel, Tuple) && length(kernel) > 1 ? ImageFiltering.FIRTiled(ImageFiltering.padded_tilesize(eltype(out), sz)) : ImageFiltering.FIR()
end

end # module WasmTargetImageFilteringFFTLExt
