# compile Oceananigans' model: julia wtocean.jl <cells across>
using WasmTarget, KernelAbstractions, IRStructurizer, Atomix, Adapt, GPUArrays, GPUArraysCore
import KernelInterface as KI; const KA = KernelAbstractions; const I = IRStructurizer
using GPUArrays: DataRef; using GPUArraysCore: AbstractGPUArrayStyle; using Adapt: WrappedArray
for f in ("prelude", "device", "writer", "compile"); include(f * ".jl"); end
s = read(joinpath(@__DIR__, "array.jl"), String); s = replace(s, r"const EXECUTOR.*\nexecutor\(\) = EXECUTOR\[\]\n" => ""); include_string(Main, s, "array.jl"); include("fixed.jl")
include("rebuild.jl"); include("ocean_ext.jl"); include("demos/common.jl"); include("demos/oceananigans.jl")
const N = parse(Int, ARGS[1]); const M = N * 2 ÷ 3
executor() = NoGPU(); const HOST = jets(Oceananigans.CPU(), N, M); LOOKED_AT = jets(OnGPU(WebGPUBackend()), N, M); const CODE = rebuild(LOOKED_AT, HOST)
include("host.jl"); include("draw.jl")
@eval sea() = $CODE
@eval const SEA = Ref{$(typeof(LOOKED_AT))}()
const PICTURE = Ref{WebGPUMatrix{UInt32}}()
const FIRST = Ref{Vector{typeof(LOOKED_AT.solution.uh.data.parent)}}()          # the sea as it was, to begin again from
waters(m) = [f.data.parent for f in (m.solution.uh, m.solution.vh, m.solution.h)]
start(w::Int32, h::Int32, n::Int32)::Nothing = (SEA[] = sea(); FIRST[] = map(copy, waters(SEA[])); PICTURE[] = WebGPUMatrix{UInt32}(undef, Int(w), Int(h)); nothing)
again()::Nothing = (foreach(copyto!, waters(SEA[]), FIRST[]); nothing)
function frame(dt::Float32, steps::Float32, scale::Float32)::Nothing
    m = SEA[]; for _ in 1:unsafe_trunc(Int32, steps); time_step!(m, dt); end
    uh, vh, h = map(f -> f.data, m.solution); z = (size(PICTURE[], 1) ÷ N) % Int32
    turning!(GPU_, 64)(PICTURE[], uh, vh, h, z, scale; ndrange = size(PICTURE[])); draw(PICTURE[]); return nothing
end
function touch_(x::Float32, y::Float32, dx::Float32, dy::Float32)::Nothing
    m = SEA[]; W, H = size(PICTURE[]); z = Float32(W ÷ N); q = 2f0 / max(hypot(dx, dy), 12f0)            # (at most twice as fast as the jets)
    uh, vh, h = map(f -> f.data, m.solution); stir!(GPU_, 64)(uh, vh, h, x / z, (H - y) / z, q * dx, -q * dy; ndrange = (N, M)); return nothing
end
now_(k::Int32)::Float64 = k == 1 ? Float64(SEA[].clock.time) : Float64(sum(abs2, SEA[].solution.uh.data.parent))
# The program starts with nothing on its GPU. (Arrays of the setup above that are no longer used give their place back when they are collected.)
LOOKED_AT = nothing; GC.gc(); GC.gc(); empty!(HEAP.free); HEAP.words = 0
const E = WasmTarget.Entry; const F = Float32
try; t = @elapsed b = WasmTarget.compile([E(start, (Int32, Int32, Int32)), E(frame, (F, F, F)), E(touch_, (F, F, F, F)), E(now_, (Int32,)), E(again, ())]; config = WasmTarget.Config(host_modules = ["webgpu"], show_errors = haskey(ENV, "SHOW"))); write("out/oceananigans.wasm", b); println("oceananigans: ", length(b), " bytes, ", round(t, digits = 1), " s")
catch e; println("refused: ", first(sprint(showerror, e), 7000)); end
