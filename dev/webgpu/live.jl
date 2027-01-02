# a native Julia with a browser's WebGPU beside it (live.mjs)
using KernelAbstractions, IRStructurizer, Atomix, Adapt, GPUArrays, GPUArraysCore, Base64
import KernelInterface as KI; const KA = KernelAbstractions; const I = IRStructurizer
using GPUArrays: DataRef; using GPUArraysCore: AbstractGPUArrayStyle; using Adapt: WrappedArray
for f in ("prelude", "device", "writer", "compile", "array", "fixed"); include(f * ".jl"); end
struct Browser <: Executor; io::Base.Process; end
function ask(b::Browser, s::String)
    println(b.io, s); flush(b.io); r = readline(b.io); startswith(r, 'E') && error("WebGPU: " * r[2:end]); return r[2:end]
end
b64(w::Vector{UInt32}) = base64encode(reinterpret(UInt8, w))
resize_heap(b::Browser, n::Int) = ask(b, "{\"op\":\"resize\",\"words\":$n}")
write_heap(b::Browser, at::Int, w::Vector{UInt32}) = ask(b, "{\"op\":\"write\",\"at\":$at,\"data\":\"$(b64(w))\"}")
read_heap(b::Browser, at::Int, n::Int) = collect(reinterpret(UInt32, base64decode(ask(b, "{\"op\":\"read\",\"at\":$at,\"words\":$n}"))))
const SHADERS = Dict{Any,String}(); const SENT = Set{Any}()
function run_kernel(b::Browser, G, TT, args, items, groups)
    code = get!(() -> Base.invokelatest(shader, G, TT), SHADERS, (G, TT))
    ask(b, "{\"op\":\"run\",\"key\":\"$(hash((G, TT)))\",\"code\":$(repr_json(code)),\"args\":\"$(b64(args))\",\"items\":$(collect(items)),\"groups\":$(collect(groups))}"); nothing
end
repr_json(s) = "\"" * replace(s, "\\" => "\\\\", "\"" => "\\\"", "\n" => "\\n") * "\""
EXECUTOR[] = Browser(open(addenv(`node $(joinpath(@__DIR__, "live.mjs"))`, "PLAYWRIGHT_FROM" => get(ENV, "PLAYWRIGHT_FROM", "")), "r+")); readline(EXECUTOR[].io) == "ready" || error("no browser")
