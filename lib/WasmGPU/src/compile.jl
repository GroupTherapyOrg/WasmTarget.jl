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
# Each global a statement reads as what it is in `world`, a `BindingPartition`, as Julia 1.14's optimizer leaves it. Read by its name as the shader is
# written, it would be what it was in another world: a generated function runs in the one it was defined in.
function globals_at!(ir::CC.IRCode, world::UInt)
    there(g::GlobalRef) = (b = convert(Core.Binding, g); CC.walk_binding_partition(b, Base.lookup_binding_partition(world, b), world)[2][2])
    for k in 1:length(ir.stmts)
        s = ir[Core.SSAValue(k)][:stmt]
        if s isa GlobalRef; ir[Core.SSAValue(k)][:stmt] = there(s); continue; end
        called = Meta.isexpr(s, :call) ? s.args[1] : Meta.isexpr(s, :invoke) ? s.args[2] : nothing
        uses = CC.userefs(s); for u in uses; x = u[]; x isa GlobalRef && x !== called && (u[] = there(x)); end
        ir[Core.SSAValue(k)][:stmt] = uses[]
    end
end
"The structured code of `f` on arguments of `types`, with the GPU's methods."
function structured(@nospecialize(F::Type), @nospecialize(types::Type{<:Tuple}), world::UInt)
    sig = Tuple{F,types.parameters...}; m = CC.findsup(sig, CC.OverlayMethodTable(world, GPU))[1]
    m === nothing && refuse("there is no method ", sig)
    ir, rt = CC.typeinf_ircode(GPUInterpreter(world), m.method, m.spec_types, m.sparams, nothing)
    ir === nothing && refuse("Julia's compiler gave no code for it")
    VERSION < v"1.14-" && globals_at!(ir, world)
    return I.StructuredIRCode(ir), m.method.isva ? Int(m.method.nargs) : 0
end
shader(@nospecialize(F::Type), @nospecialize(types::Type{<:Tuple}), world::UInt = Base.get_world_counter()) = wgsl(structured(F, types, world)..., Tuple{F,types.parameters...})
"What Julia's compiler keeps for the kernel, which it ends when anything the kernel uses changes."
function kept_code(@nospecialize(F::Type), @nospecialize(types::Type{<:Tuple}), world::UInt)
    m = CC.findsup(Tuple{F,types.parameters...}, CC.OverlayMethodTable(world, GPU))[1]
    return CC.typeinf_ext(GPUInterpreter(world), CC.specialize_method(m), CC.SOURCE_MODE_ABI)::Core.CodeInstance
end
