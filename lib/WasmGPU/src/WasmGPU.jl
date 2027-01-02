"""
    WasmGPU

KernelAbstractions.jl kernels and arrays on the GPU of a browser, in WasmREPL's page. The page's own Julia compiles a kernel, and this package
writes the result as a WebGPU shader.

    using KernelAbstractions, WasmGPU

    @kernel function double!(a)
        i = @index(Global)
        @inbounds a[i] *= 2
    end

    a = WebGPUArray(Float32[1, 2, 3])
    double!(WebGPUBackend())(a; ndrange = length(a))
    Array(a)

Early: it has no release, and its name may change.
"""
module WasmGPU
using KernelAbstractions, IRStructurizer, Atomix, Adapt, GPUArrays, GPUArraysCore
import KernelInterface as KI
const KA = KernelAbstractions
const I = IRStructurizer
using GPUArrays: DataRef
using GPUArraysCore: AbstractGPUArrayStyle
using Adapt: WrappedArray
export WebGPUBackend, WebGPUArray, WebGPUVector, WebGPUMatrix, show_image, animate, rgb

include("prelude.jl")
include("device.jl")
include("writer.jl")
include("compile.jl")
include("array.jl")
include("page.jl")

# what a session has on its GPU begins with it, whatever this package's file was made with
__init__() = (empty!(HEAP.free); HEAP.words = 0; empty!(SHADERS); empty!(PIPELINES); nothing)
include("workload.jl")
end
