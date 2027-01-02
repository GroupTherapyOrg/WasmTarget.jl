# FFTL.jl's transforms are kernels of KernelAbstractions. It asks a backend for the memory of a group, in bytes, and the most work-items in one: these
# are what every WebGPU has.
const FFTL_KERNELS = Base.get_extension(FFTL, :FFTLKernelAbstractionsExt)
FFTL_KERNELS.device_info(::WebGPUBackend) = (16384, 0, 256, 0)
