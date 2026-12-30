include("interp.jl"); using .PageCompiler: Interp, optimized
Base.Experimental.@overlay W.EXT_METHOD_TABLE CC.verify_ir(ir::CC.IRCode, print::Bool, allow_frontend_forms::Bool, 𝕃ₒ::CC.AbstractLattice, mi::Union{Nothing,Core.MethodInstance}) = nothing
Base.Experimental.@overlay W.EXT_METHOD_TABLE CC.finish!(interp::CC.AbstractInterpreter, mi::Core.MethodInstance, ci::Core.CodeInstance, src::Core.CodeInfo) = throw(ArgumentError("code with no inference"))
h(x::Int64) = x + 1
const MI = Base.method_instance(h, (Int64,)); const NOW = Base.get_world_counter()
infer()::Int64 = (ci = optimized(Interp(NOW), MI); ci isa Core.CodeInstance ? 1 : 0)
println("native ", infer())
root() = infer()
