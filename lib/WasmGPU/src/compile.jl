# Julia's compiler over the GPU's method table, and the shader of a kernel as a constant of the code that launches it
const CC = Core.Compiler
const InferenceCache = isdefined(CC, :InferenceCache) ? CC.InferenceCache : Vector{CC.InferenceResult}      # (Julia 1.14 has a type for it)
struct GPUInterpreter <: CC.AbstractInterpreter; world::UInt; cache::InferenceCache; end
GPUInterpreter(world::UInt) = GPUInterpreter(world, InferenceCache())
CC.InferenceParams(::GPUInterpreter) = CC.InferenceParams(; aggressive_constant_propagation = true)
CC.OptimizationParams(::GPUInterpreter) = CC.OptimizationParams(; inline_cost_threshold = 100_000, inline_nonleaf_penalty = 0)
CC.get_inference_world(i::GPUInterpreter) = i.world; CC.get_inference_cache(i::GPUInterpreter) = i.cache
CC.cache_owner(::GPUInterpreter) = :WasmTargetGPU
CC.method_table(i::GPUInterpreter) = CC.OverlayMethodTable(i.world, GPU)
"The structured code of `f` on arguments of `types`, with the GPU's methods."
function structured(@nospecialize(F::Type), @nospecialize(types::Type{<:Tuple}), world::UInt)
    sig = Tuple{F,types.parameters...}; m = CC.findsup(sig, CC.OverlayMethodTable(world, GPU))[1]
    m === nothing && refuse("there is no method ", sig)
    ir, rt = CC.typeinf_ircode(GPUInterpreter(world), m.method, m.spec_types, m.sparams, nothing)
    ir === nothing && refuse("Julia's compiler gave no code for it")
    return I.StructuredIRCode(ir), m.method.isva ? Int(m.method.nargs) : 0
end
shader(@nospecialize(F::Type), @nospecialize(types::Type{<:Tuple}), world::UInt = Base.get_world_counter()) = wgsl(structured(F, types, world)..., Tuple{F,types.parameters...})
