# compile KernelAbstractions programs with WasmTarget
using WasmTarget, KernelAbstractions, IRStructurizer, Atomix, Adapt, GPUArrays, GPUArraysCore
import KernelInterface as KI; const KA = KernelAbstractions; const I = IRStructurizer
using GPUArrays: DataRef; using GPUArraysCore: AbstractGPUArrayStyle; using Adapt: WrappedArray
for f in ("prelude", "device", "writer", "compile"); include(f * ".jl"); end
abstract type Executor end
s = read(joinpath(@__DIR__, "array.jl"), String); s = replace(s, r"abstract type Executor end\nconst EXECUTOR.*\nexecutor\(\) = EXECUTOR\[\]\n" => "")
include("host.jl"); include_string(Main, s, "array.jl"); include("fixed.jl"); include("draw.jl")
include("demos/common.jl")
name = ARGS[1]; include("demos/$name.jl"); const E = WasmTarget.Entry; const F = Float32
entries = [E(start, (Int32, Int32, Int32)), E(frame, (F, F, F)), E(touch_, (F, F, F, F))]; isdefined(Main, :again) && push!(entries, E(again, ())); isdefined(Main, :size_) && push!(entries, E(size_, (Int32,))); isdefined(Main, :now_) && push!(entries, E(now_, (Int32,))); isdefined(Main, :total) && push!(entries, E(total, (Int32,)))
try; t = @elapsed b = WasmTarget.compile(entries; config = WasmTarget.Config(host_modules = ["webgpu"], show_errors = haskey(ENV, "SHOW"))); write("out/$name$(haskey(ENV, "SHOW") ? "_says" : "").wasm", b); println(name, ": ", length(b), " bytes, ", round(t, digits = 1), " s")
catch e; println(name, " -- ", first(sprint(showerror, e), 1800)); end
