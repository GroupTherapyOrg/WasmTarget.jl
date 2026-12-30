# An interpreter of Julia's compiler for the page: its code is kept in a table of its own, and nothing of Julia's runtime is told of it.
# The interface is Compiler/src/types.jl's AbstractInterpreter; the precedent for a table of one's own is Compiler/test/newinterp.jl
module PageCompiler
const CC = Core.Compiler
using Core: MethodInstance, CodeInstance, CodeInfo, SimpleVector

struct Codes
    of::IdDict{MethodInstance,CodeInstance}
end
Base.haskey(c::Codes, mi::MethodInstance) = haskey(c.of, mi)
Base.get(c::Codes, mi::MethodInstance, default) = get(c.of, mi, default)
Base.getindex(c::Codes, mi::MethodInstance) = c.of[mi]
Base.setindex!(c::Codes, ci::CodeInstance, mi::MethodInstance) = (c.of[mi] = ci; c)

struct Owner end
struct Interp <: CC.AbstractInterpreter
    world::UInt
    inf_params::CC.InferenceParams
    opt_params::CC.OptimizationParams
    inf_cache::CC.InferenceCache
    codes::Codes
end
Interp(world::UInt = Base.get_world_counter()) = Interp(world, CC.InferenceParams(), CC.OptimizationParams(), CC.InferenceCache(), Codes(IdDict{MethodInstance,CodeInstance}()))
CC.InferenceParams(i::Interp) = i.inf_params
CC.OptimizationParams(i::Interp) = i.opt_params
CC.get_inference_world(i::Interp) = i.world
CC.get_inference_cache(i::Interp) = i.inf_cache
CC.cache_owner(::Interp) = Owner()
CC.code_cache(i::Interp) = i.codes
CC.code_cache(i::Interp, ::CC.WorldRange) = i.codes
CC.may_compress(::Interp) = false
CC.may_discard_trees(::Interp) = false
CC.engine_reserve(::Interp, mi::MethodInstance) = ccall(:jl_new_codeinst_uninit, Any, (Any, Any), mi, Owner())::CodeInstance
CC.engine_reject(::Interp, ::CodeInstance) = nothing

# the optimized code of a method for argument types, and its result's type
function optimized(i::Interp, mi::MethodInstance)
    ci = CC.typeinf_ext(i, mi, CC.SOURCE_MODE_GET_SOURCE)
    return ci::CodeInstance
end
end
