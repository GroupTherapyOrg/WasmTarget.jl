# Oceananigans.jl on WebGPU, as its extension for Metal does it (ext/OceananigansMetalExt.jl): which array it uses, and Float32 for every number
using Oceananigans: Oceananigans, FPlane, RectilinearGrid, ShallowWaterModel, WENO, set!, interior, time_step!, Periodic, Bounded, Flat; const OnGPU = Oceananigans.GPU; using Oceananigans.Architectures: Architectures
using Base: TwicePrecision
const WebGPU_ = OnGPU{WebGPUBackend}
Base.summary(::WebGPU_) = "WebGPU"
Architectures.architecture(::WebGPUArray) = OnGPU(WebGPUBackend()); Architectures.architecture(::Type{WebGPUArray}) = OnGPU(WebGPUBackend())
Architectures.array_type(::WebGPU_) = WebGPUArray
Architectures.convert_to_device(::WebGPU_, args) = Adapt.adapt(Architectures.Float32Adaptor(), args)
Architectures.on_architecture(::WebGPU_, a::Number) = a
Architectures.on_architecture(::WebGPU_, a::Array) = WebGPUArray(a)
Architectures.on_architecture(::WebGPU_, a::Array{Float64}) = WebGPUArray(convert(Array{Float32}, a))
Architectures.on_architecture(::WebGPU_, a::BitArray) = WebGPUArray(a)
Architectures.on_architecture(::Oceananigans.CPU, a::WebGPUArray) = Array(a)
Architectures.on_architecture(::WebGPU_, a::WebGPUArray) = a
function Architectures.on_architecture(::WebGPU_, s::StepRangeLen{FT,Float64,Float64}) where {FT}
    return StepRangeLen{FT}(convert(TwicePrecision{Float32}, s.ref), convert(TwicePrecision{Float32}, s.step), s.len, s.offset)
end
# (a constant that the model writes as a Float64)
using Oceananigans.Models: ShallowWaterModels as SW
Base.Experimental.@overlay GPU @inline SW.half_g_h²(i, j, k, grid, h, g) = @inbounds 0.5f0 * g * h[i, j, k]^2
