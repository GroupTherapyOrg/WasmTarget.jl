# What a first program does, so that the code for it is in this package's file (PrecompileTools.jl). A page's file is made with a GPU that runs nothing
# (WasmREPL's build/null_gpu.mjs). Elsewhere there is none, and nothing is run.
using PrecompileTools: @setup_workload, @compile_workload

@kernel function warm!(a, @Const(b), t::Float32)
    i, j = @index(Global, NTuple)
    x = t
    for _ in 1:3; x = sin(x) + sqrt(abs(b[i, j])) * 0.5f0; end
    @inbounds a[i, j] = i > j ? rgb(x, cos(t), 0.5f0) : rgb(0f0, clamp(x, 0f0, 1f0), 1f0)
end
const HAS_GPU = try; resize_heap(Page(), 1 << 18); true; catch; false; end
@setup_workload begin
    x = Float32[1, 2, 3, 4]; m = Float32[1 2; 3 4]
    HAS_GPU && @compile_workload begin
        a = WebGPUArray(x); b = WebGPUArray(m)
        Array(a .* 2 .+ 1); a .= sqrt.(a); sum(a); sum(a .^ 2 .+ 1); maximum(a); Array(b * b); fill!(a, 1f0)
        picture = WebGPUArray{UInt32}(undef, 2, 2)
        warm!(WebGPUBackend(), 64)(picture, b, 1f0; ndrange = size(picture)); show_image(picture)
        animate((x, y, t) -> warm!(WebGPUBackend())(picture, b, x + t; ndrange = size(picture)), picture); next_frame(0.1f0, 0.2f0, 0.3f0); animate()
    end
end
