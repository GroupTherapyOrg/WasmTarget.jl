# In a page this takes the place of KernelAbstractions' backend for the processor, which compiles kernels with LLVM and runs them with POCL. A page
# has neither, so `CPU()` runs no kernels here. The rest is as in the package's own src/pocl/backend.jl (MIT license): `CPU()` is the backend of
# Julia's own arrays, makes them, fills them and copies them.
module POCL
import Adapt
import KernelAbstractions as KA
import KernelInterface as KI

struct POCLBackend <: KI.Backend end

KI.get_backend(::Array) = POCLBackend()
KI.get_backend(::Memory) = POCLBackend()
KI.allocate(::POCLBackend, ::Type{T}, dims::Tuple; unified::Bool = false) where {T} = Array{T}(undef, dims)
KI.zeros(backend::POCLBackend, ::Type{T}, dims::Tuple; kwargs...) where {T} = fill!(KI.allocate(backend, T, dims; kwargs...), zero(T))
KI.ones(backend::POCLBackend, ::Type{T}, dims::Tuple; kwargs...) where {T} = fill!(KI.allocate(backend, T, dims; kwargs...), one(T))
Adapt.adapt_storage(::POCLBackend, x::AbstractArray) = isbits(x) ? x : Adapt.adapt(Array, x)
function KI.copyto!(::POCLBackend, A, B)
    length(A) == length(B) || throw(ArgumentError("Arrays must match in length, got $(length(A)) and $(length(B))"))
    Base.copyto!(A, B)
    return A
end
KA.pagelock!(::POCLBackend, x) = nothing
KI.synchronize(::POCLBackend) = nothing
KI.supports_float64(::POCLBackend) = true
KI.supports_unified(::POCLBackend) = true

# what a package asks before it runs a kernel, and what one that does not ask is told
KI.functional(::POCLBackend) = false
KI.supports_atomics(::POCLBackend) = false
KI.supports_subgroups(::POCLBackend) = false
no_kernels() = error("KernelAbstractions' `CPU()` compiles kernels with LLVM, which a page does not have. ",
    "`using WasmGPU` gives a page `WebGPUBackend()`, which runs them on the GPU: move the arrays there with `WebGPUArray(x)`.")
KI.kernel_function(::POCLBackend, f::F, tt::TT = Tuple{}; kwargs...) where {F,TT} = no_kernels()
KI.versioninfo(io::IO, ::POCLBackend) = println(io, "KernelAbstractions.jl version $(pkgversion(KA)) in a page: no kernels on the processor")
end
