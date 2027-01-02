# compile KernelAbstractions programs with WasmTarget
using WasmTarget, KernelAbstractions, IRStructurizer, Atomix, Adapt, GPUArrays, GPUArraysCore
import KernelInterface as KI; const KA = KernelAbstractions; const I = IRStructurizer
using GPUArrays: DataRef; using GPUArraysCore: AbstractGPUArrayStyle; using Adapt: WrappedArray
for f in ("prelude", "device", "writer", "compile"); include(f * ".jl"); end
abstract type Executor end
s = read(joinpath(@__DIR__, "array.jl"), String); s = replace(s, r"abstract type Executor end\nconst EXECUTOR.*\nexecutor\(\) = EXECUTOR\[\]\n" => "")
include("host.jl"); include_string(Main, s, "array.jl"); include("fixed.jl"); include("draw.jl")
@kernel function saxpy!(y, a, @Const(x)); i = @index(Global); @inbounds y[i] = a * x[i] + y[i]; end
function p1(n::Int32)::Float64                               # one kernel of our own
    x = WebGPUArray(Float32[i for i in 1:n]); y = WebGPUArray(fill(1f0, Int(n)))
    saxpy!(WebGPUBackend(), 64)(y, 2f0, x; ndrange = Int(n)); KernelAbstractions.synchronize(WebGPUBackend())
    return Float64(sum(Array(y)))
end
p2(n::Int32)::Float64 = (x = WebGPUArray(Float32[i for i in 1:n]); Float64(sum(Array(x .* 2f0 .+ 1f0))))
p3(n::Int32)::Float64 = Float64(sum(WebGPUArray(Float32[i for i in 1:n])))
if ARGS == ["demo"]
    include("demo.jl"); const E = WasmTarget.Entry
    try; t = @elapsed b = WasmTarget.compile([E(start, (Int32, Int32)), E(frame, (Int32, Float32, Float32)), E(touch_, (Int32, Int32)), E(total, (Int32,))]; config = WasmTarget.Config(host_modules = ["webgpu"])); write("demo.wasm", b); println("demo: ", length(b), " bytes, ", round(t, digits = 1), " s"); catch e; println("FAILED: ", first(sprint(showerror, e), 3000)); end; empty!(ARGS)
end
for f in ARGS
    g = getfield(Main, Symbol(f))
    try; t = @elapsed b = WasmTarget.compile(g, (Int32,); host_modules = ["webgpu"]); write(f * ".wasm", b); println(f, ": ", length(b), " bytes, ", round(t, digits = 1), " s"); catch e; m = sprint(showerror, e); println(f, " FAILED: ", first(m, 500)); seen = Set(); for x in eachmatch(r"Verifier error #\d+: (.*)\nStacktrace:\n((?: .*\n?){1,6})"m, m); k = first(x[2], 300); k in seen && continue; push!(seen, k); println("* ", first(x[1], 420), "\n", first(x[2], 420)); length(seen) > 11 && break; end; end
end
