# WasmInterpreter: the interpreter WasmTarget infers a program's closed world with, kept in an
# internal submodule of its own so its namespace holds exactly the interpreter, its method table
# and the closed-world walk (test/src/interpreter.jl reads its names); every overlay lives in
# WasmTarget's src/patch/, and WasmTarget's src/julia/subset.jl, which runs the walk, is the one
# place that calls it.
#
# precedent(julia: GPUCompiler.jl, the module holding GPUInterpreter, its method table and its
# Compiler hooks; dart: the wasm target's @patch libraries, sdk/lib/_internal/wasm, which the
# overlay table is the counterpart of).

@quarantine pin"julia/Compiler/src/types.jl:380 NativeInterpreter" "host module isolating the WasmInterpreter submodule so its module name stays :WasmInterpreter without colliding with WasmTarget.WasmInterpreter, the struct binding declared in src/julia/interpreter.jl" Core.Module module _WasmInterpreterHost
import ..@quarantine, ..@pin_str

@quarantine pin"julia/Compiler/src/types.jl:380 NativeInterpreter" "the interpreter submodule holding WasmInterpreter, its overlay method table, cache owner, method table view and closed-world walk, each definition declared in src/julia/interpreter.jl and verified by check_package_declared" Core.Module module WasmInterpreter
import ..@quarantine, ..@pin_str

"""
    METHOD_TABLE

WasmTarget's overlay method table: the methods that replace a Base method for a wasm program, each
an `Base.Experimental.@overlay METHOD_TABLE` definition in src/patch/. Inference of a program
(`WasmInterpreter`) finds a method here before Base's; the host's Base is never changed.

precedent(julia: GPUCompiler.jl's GLOBAL_METHOD_TABLE, CUDA.jl's method_table; dart: the wasm target's
patch libraries, sdk/lib/libraries.yaml). Julia's differs: dart merges a patch into its library before
compiling, where Julia keeps the overlay in a table of its own, which only an interpreter that asks
for it consults.
"""
@quarantine pin"julia/src/datatype.c:54 jl_new_method_table" "Julia replaces a Base method for one compiler by an overlay method table, its own @MethodTable" Base.Experimental.var"@MethodTable" Base.Experimental.@MethodTable METHOD_TABLE

"""
    WasmCacheOwner

The owner of every `CodeInstance` WasmTarget's inference makes: Julia's integrated cache keeps the
code inferred over `METHOD_TABLE` apart from the native code inferred over Base's alone (owner
`nothing`), so neither is ever taken for the other.

precedent(julia: GPUCompiler.jl's GPUCompilerCacheToken, the cache_owner of its interpreter).
"""
@quarantine pin"julia/Compiler/src/types.jl:380 NativeInterpreter" "Julia's integrated code cache is partitioned by an interpreter's cache owner (NativeInterpreter uses owner nothing; WasmInterpreter uses WasmCacheOwner)" Core.DataType struct WasmCacheOwner end

"""
    WasmMethodTable(world)

The method table inference reads: `METHOD_TABLE` overlaid on Base's at `world`, Julia's
`OverlayMethodTable`, each query answered by it. It answers `isoverlayed` false, which Julia's
interface asks of a view so that it may evaluate a call natively at compile time (concrete and
semi-concrete evaluation run the native method): every overlay is a consistent one, its answers and
its errors the native method's (`Base.Experimental.@consistent_overlay`, each checked against native
Julia), so a call evaluated natively folds to the value the overlay computes, and the closed world of
a program no overlay reaches is the native one.

precedent(julia: Core.Compiler's MethodTableView interface, its `isoverlayed`, and
`:consistent_overlay`, under which Julia folds an overlaid call by the native method). Julia's
differs: it reads the consistency of one overlay where the call resolves to it, and treats a call it
cannot resolve as possibly reaching an overlay that is not consistent, so an OverlayMethodTable folds
less than the native table even when empty; here every overlay is consistent by construction.
"""
@quarantine pin"julia/Compiler/src/methodtable.jl:37 OverlayMethodTable" "Julia folds a call natively only through a method table view that answers isoverlayed false" Core.Compiler.MethodTableView struct WasmMethodTable <: Core.Compiler.MethodTableView
    overlay::Core.Compiler.OverlayMethodTable
    WasmMethodTable(world::UInt) = new(Core.Compiler.OverlayMethodTable(world, METHOD_TABLE))
end

@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "a method table view answers its matches, here the overlay's" Core.Compiler.findall Core.Compiler.findall(@nospecialize(sig::Type), table::WasmMethodTable; limit::Int = -1)::Union{Nothing,Core.Compiler.MethodLookupResult} = Core.Compiler.findall(sig, table.overlay; limit)

@quarantine pin"julia/Compiler/src/methodtable.jl:144 findsup" "a method table view answers its unique match, here the overlay's" Core.Compiler.findsup Core.Compiler.findsup(@nospecialize(sig::Type), table::WasmMethodTable)::Tuple{Union{Nothing,Core.MethodMatch},Core.Compiler.WorldRange} = Core.Compiler.findsup(sig, table.overlay)

@quarantine pin"julia/Compiler/src/inferencestate.jl:432 isoverlayed" "a method table view answers whether Julia may fold its calls natively; every overlay is consistent" Core.Compiler.isoverlayed Core.Compiler.isoverlayed(::WasmMethodTable)::Bool = false

"""
    WasmInterpreter(world; inf_params, leaves)

Julia's `NativeInterpreter` with GPUCompiler's `GPUInterpreter`'s two changes: its method table is
`METHOD_TABLE` overlaid on Base's at `world` (`WasmMethodTable`, cached as the native one's is),
and its cache owner is `WasmCacheOwner()`; and one of its own: `leaves`, the methods WasmTarget's
code generator lowers at their call (WasmTarget's table of them, src/julia/lowered.jl), each a leaf
of the closed world, whose body this interpreter never infers (the leaf hooks below). Every other
answer, its parameters, its inference cache, its codegen cache of inferred sources
(`Compiler.compile!` reads the field `codegen`) and its compilation signatures, is the native
interpreter's.

precedent(julia: GPUCompiler.jl's GPUInterpreter, Core.Compiler.NativeInterpreter).
"""
@quarantine pin"julia/Compiler/src/types.jl:380 NativeInterpreter" "Julia's inference runs over an overlay method table only through an AbstractInterpreter of its own" Core.Compiler.AbstractInterpreter struct WasmInterpreter <: Core.Compiler.AbstractInterpreter
    world::UInt
    method_table::Core.Compiler.CachedMethodTable{WasmMethodTable}
    inf_cache::Vector{Core.Compiler.InferenceResult}
    codegen::IdDict{Core.CodeInstance,Core.CodeInfo}
    inf_params::Core.Compiler.InferenceParams
    opt_params::Core.Compiler.OptimizationParams
    leaves::Vector{Method}
    WasmInterpreter(world::UInt; inf_params::Core.Compiler.InferenceParams, leaves::Vector{Method} = Method[]) =
        new(world, Core.Compiler.CachedMethodTable(WasmMethodTable(world)),
            Core.Compiler.InferenceResult[], IdDict{Core.CodeInstance,Core.CodeInfo}(), inf_params,
            Core.Compiler.OptimizationParams(), leaves)
end

# the AbstractInterpreter interface, each answer NativeInterpreter's but the method table and the owner
@quarantine pin"julia/Compiler/src/types.jl:415 InferenceParams" "an AbstractInterpreter answers its inference parameters, NativeInterpreter's" Core.Compiler.InferenceParams Core.Compiler.InferenceParams(interp::WasmInterpreter)::Core.Compiler.InferenceParams = interp.inf_params
@quarantine pin"julia/Compiler/src/types.jl:416 OptimizationParams" "an AbstractInterpreter answers its optimization parameters, NativeInterpreter's" Core.Compiler.OptimizationParams Core.Compiler.OptimizationParams(interp::WasmInterpreter)::Core.Compiler.OptimizationParams = interp.opt_params
@quarantine pin"julia/Compiler/src/types.jl:417 get_inference_world" "an AbstractInterpreter answers the world it infers in" Core.Compiler.get_inference_world Core.Compiler.get_inference_world(interp::WasmInterpreter)::UInt = interp.world
@quarantine pin"julia/Compiler/src/types.jl:418 get_inference_cache" "an AbstractInterpreter keeps its local inference cache" Core.Compiler.get_inference_cache Core.Compiler.get_inference_cache(interp::WasmInterpreter)::Vector{Core.Compiler.InferenceResult} = interp.inf_cache
@quarantine pin"julia/Compiler/src/types.jl:464 codegen_cache" "an AbstractInterpreter keeps the sources it infers for codegen; Compiler.compile! reads them" Core.Compiler.codegen_cache Core.Compiler.codegen_cache(interp::WasmInterpreter)::IdDict{Core.CodeInstance,Core.CodeInfo} = interp.codegen
@quarantine pin"julia/Compiler/src/types.jl:451 method_table" "the overlay is applied by the interpreter's method table, GPUInterpreter's method_table" Core.Compiler.method_table Core.Compiler.method_table(interp::WasmInterpreter)::Core.Compiler.CachedMethodTable{WasmMethodTable} = interp.method_table
@quarantine pin"julia/Compiler/src/types.jl:419 cache_owner" "the overlaid code is cached under its own owner, GPUInterpreter's cache_owner" Core.Compiler.cache_owner Core.Compiler.cache_owner(::WasmInterpreter)::WasmCacheOwner = WasmCacheOwner()
@quarantine pin"julia/Compiler/src/types.jl:489 infer_compilation_signature" "NativeInterpreter infers each call's compilation signature too, as the closed world needs" Core.Compiler.infer_compilation_signature Core.Compiler.infer_compilation_signature(::WasmInterpreter)::Bool = true

# Julia 1.13 keeps a NativeInterpreter's trees when the runtime asks it to (its flag); 1.12 discards them
@quarantine pin"julia/Compiler/src/types.jl:441 may_discard_trees" "NativeInterpreter keeps its trees on the runtime's flag from Julia 1.13" Core.Compiler.may_discard_trees function Core.Compiler.may_discard_trees(::WasmInterpreter)::Bool
    @static if VERSION >= v"1.13-"
        return ccall(:jl_get_type_infer_preserve_ir, Int8, ()) == 0
    else
        return true   # 1.12's NativeInterpreter takes AbstractInterpreter's answer
    end
end

# A cached CodeInstance has source when Julia's codegen cache or its stored inferred code holds it:
# Julia's own ci_has_source, its branch for a native CodeInstance (owner nothing) taken for
# WasmTarget's owner, whose code is kept as the native code is. Julia's branch for another owner
# assumes the owner keeps its sources itself, which would leave Compiler.compile! with none.
@quarantine pin"julia/Compiler/src/typeinfer.jl:1180 ci_has_source" "Julia's ci_has_source reads a stored source into the codegen cache for the native owner alone" Core.Compiler.ci_has_source function Core.Compiler.ci_has_source(interp::WasmInterpreter, code::Core.CodeInstance)::Bool
    local codegen = Core.Compiler.codegen_cache(interp)
    Core.Compiler.use_const_api(code) && return true
    haskey(codegen, code) && return true
    local inf = @atomic :monotonic code.inferred
    inf isa String && (inf = Core.Compiler._uncompressed_ir(code, inf))
    inf isa Core.CodeInfo || return false
    codegen[code] = inf
    return true
end

# A leaf of the closed world: a method WasmTarget's code generator lowers at its call, so no body of it is
# compiled into wasm and nothing its native body reaches belongs in the closed world. This interpreter
# treats its call as Julia's inference treats a call it does not walk into, a builtin (abstract_call_builtin,
# its tfunc's answer, no callee inferred) or a foreigncall (abstract_eval_foreigncall, its declared type):
# the call's answer is the one Julia's native inference gives the native body, its return type and effects
# (typeinf_edge's own cached-result path, return_cached_result over the NativeInterpreter's CodeInstance),
# never this interpreter's inference of the body over the overlay table. The call stays a call (the leaf is
# never inlined, @noinline), an :invoke the code generator lowers; Julia may still fold it natively, by
# concrete evaluation, where the native effects allow, as it folds a call through a consistent overlay
# (concrete_eval_eligible's is_consistent_overlay: the native method runs).
@quarantine pin"julia/Compiler/src/typeinfer.jl:897 typeinf_edge" "an edge to a leaf is answered by the native inference of its body, Julia's cached-result path; any other is Julia's own" Core.Compiler.typeinf_edge function Core.Compiler.typeinf_edge(interp::WasmInterpreter, method::Method, @nospecialize(atype), sparams::Core.SimpleVector,
                                    caller::Core.Compiler.AbsIntState, edgecycle::Bool, edgelimited::Bool)::Core.Compiler.Future{Core.Compiler.MethodCallResult}
    any(m -> m === method, interp.leaves) ||
        return @invoke Core.Compiler.typeinf_edge(interp::Core.Compiler.AbstractInterpreter, method::Method, atype::Any, sparams::Core.SimpleVector,
                                                  caller::Core.Compiler.AbsIntState, edgecycle::Bool, edgelimited::Bool)
    # the native interpreter's answer for the leaf's specialization, its CodeInstance
    local native = Core.Compiler.typeinf_ext(Core.Compiler.NativeInterpreter(interp.world), Core.Compiler.specialize_method(method, atype, sparams),
                                             Core.Compiler.SOURCE_MODE_NOT_REQUIRED)
    # Julia's answer where the native inference gives none: typeinfer.jl's own, a call it knows nothing of
    native isa Core.CodeInstance ||
        return Core.Compiler.Future(Core.Compiler.MethodCallResult(interp, caller, method, Any, Any, Core.Compiler.Effects(), nothing, edgecycle, edgelimited))
    return Core.Compiler.return_cached_result(interp, method, native, caller, edgecycle, edgelimited)
end

# a leaf's call is never constant-propagated into its body (const-prop and semi-concrete evaluation would infer
# the body over this interpreter); concrete evaluation, the native method run, comes first and stays Julia's
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:1036 maybe_get_const_prop_profitable" "a leaf's call is never constant-propagated into its body over this interpreter" Core.Compiler.maybe_get_const_prop_profitable function Core.Compiler.maybe_get_const_prop_profitable(interp::WasmInterpreter, result::Core.Compiler.MethodCallResult, @nospecialize(f),
                                                       arginfo::Core.Compiler.ArgInfo, si::Core.Compiler.StmtInfo,
                                                       match::Core.MethodMatch, sv::Core.Compiler.AbsIntState)::Union{Nothing,Core.MethodInstance}
    any(m -> m === match.method, interp.leaves) && return nothing
    return @invoke Core.Compiler.maybe_get_const_prop_profitable(interp::Core.Compiler.AbstractInterpreter, result::Core.Compiler.MethodCallResult, f::Any,
                                                                 arginfo::Core.Compiler.ArgInfo, si::Core.Compiler.StmtInfo,
                                                                 match::Core.MethodMatch, sv::Core.Compiler.AbsIntState)
end

# Julia's closed-world inference for trimming at `world`, of its queue: the entry's MethodInstance and
# each @ccallable as `svec(rettype, signature)`, the item juliac queues for one
# (juliac-buildscript.jl's jl_add_ccallable_entrypoints), whose specialization the inference compiles
# and whose record it keeps for the verifier. It is typeinf_ext_toplevel's trim entry with its
# NativeInterpreters WasmInterpreters, so the closed world is inferred over
# WasmTarget's overlays, walked by Julia's own Compiler.compile!: the queue, then the queue of calls
# made at the latest world (a finalizer, a ccallable's adapter), aliased as Julia aliases it. Julia
# 1.13 adds external_linkage: false, so every body the queue reaches is inferred and none is taken as
# already compiled into a package image (WasmTarget compiles every body to wasm). A call the optimizer
# left to a bare MethodInstance (`_resolve_invokes!`) is inferred and walked too, until none is left;
# a call of a leaf (`leaves`, WasmInterpreter's) is resolved and never walked.
@quarantine pin"julia/Compiler/src/typeinfer.jl:1534 typeinf_ext_toplevel" "the closed world is inferred by Julia's trim entry over WasmTarget's interpreter; the entry builds a NativeInterpreter" Core.Compiler.compile! function infer_closed_world(queue::Vector{Any}, world::UInt; leaves::Vector{Method} = Method[])::Vector{Any}
    local inf_params = Core.Compiler.InferenceParams(; force_enable_inference = true)
    local invokelatest_queue = Core.Compiler.CompilationQueue(; interp = WasmInterpreter(Base.get_world_counter(); inf_params, leaves))
    local workqueue = Core.Compiler.CompilationQueue(; interp = WasmInterpreter(world; inf_params, leaves))
    local codeinfos = Any[]
    foreach(item -> push!(workqueue, item), queue)
    local walked = 0
    while !isempty(workqueue)
        @static if VERSION >= v"1.13-"
            Core.Compiler.compile!(codeinfos, workqueue; invokelatest_queue, external_linkage = false)
            Core.Compiler.compile!(codeinfos, invokelatest_queue; invokelatest_queue, external_linkage = false)
        else
            Core.Compiler.compile!(codeinfos, workqueue; invokelatest_queue)
            Core.Compiler.compile!(codeinfos, invokelatest_queue; invokelatest_queue)
        end
        local from = walked + 1
        walked = length(codeinfos)
        _resolve_invokes!(codeinfos, from, workqueue)
    end
    return codeinfos
end

# CompilerCaching.jl's resolve_invoke_targets (GPUCompiler's closed-world walk): Julia's inliner leaves
# a call as an :invoke of a bare MethodInstance where the compileable specialization had no
# CodeInstance cached when its caller was optimized, so whether a body holds one depends on what an
# earlier inference happened to cache. Each such call whose specialization a native ABI can call (a
# dispatch tuple, its static parameters resolved) is inferred by the queue's interpreter, the statement
# rewritten in a copy of the body to invoke the CodeInstance, and the CodeInstance queued to be walked.
# A call of a leaf (the interpreter's `leaves`, never inferred over it, typeinf_edge above) is rewritten to
# invoke the native CodeInstance its answer came from, and never queued: the leaf has no body in the
# closed world. A body is never mutated in Julia's cache.
@quarantine pin"julia/Compiler/src/typeinfer.jl:1212 typeinf_ext" "Julia's inliner leaves a call uncached at optimization as a bare MethodInstance invoke, which CompilerCaching.jl resolves" Core.Compiler.typeinf_ext function _resolve_invokes!(codeinfos::Vector{Any}, from::Int, workqueue::Core.Compiler.CompilationQueue)::Nothing
    local interp = workqueue.interp
    # the walked entries, each a CodeInstance followed by its CodeInfo or a ccallable's svec alone
    local i = from
    while i <= length(codeinfos)
        local item = codeinfos[i]
        if !(item isa Core.CodeInstance)
            i += 1
            continue
        end
        local src = codeinfos[i + 1]
        if !(src isa Core.CodeInfo)
            i += 2
            continue
        end
        local resolved = src
        for pc in eachindex(resolved.code)
            local stmt = resolved.code[pc]
            local rhs = Meta.isexpr(stmt, :(=)) ? stmt.args[2] : stmt
            (Meta.isexpr(rhs, :invoke) || Meta.isexpr(rhs, :invoke_modify)) && rhs.args[1] isa Core.MethodInstance || continue
            local callee = rhs.args[1]::Core.MethodInstance
            local leaf = any(m -> m === callee.def, interp.leaves)
            leaf || callee.def isa Method && Base.isdispatchtuple(callee.specTypes) &&
                !any(sp -> sp isa TypeVar || sp isa Core.SimpleVector || Core.Compiler.isvarargtype(sp), callee.sparam_vals) || continue
            local ci = leaf ? Core.Compiler.typeinf_ext(Core.Compiler.NativeInterpreter(interp.world), callee, Core.Compiler.SOURCE_MODE_NOT_REQUIRED) :
                              Core.Compiler.typeinf_ext(interp, callee, Core.Compiler.SOURCE_MODE_GET_SOURCE)
            ci isa Core.CodeInstance || continue
            resolved === src && (resolved = copy(src))
            local call = Expr(rhs.head, ci, rhs.args[2:end]...)
            resolved.code[pc] = stmt === rhs ? call : Expr(:(=), stmt.args[1], call)
            leaf || push!(workqueue, ci)
        end
        codeinfos[i + 1] = resolved
        i += 2
    end
    return nothing
end

end # module WasmInterpreter
end # module _WasmInterpreterHost

@quarantine pin"julia/Compiler/src/types.jl:380 NativeInterpreter" "the interpreter submodule bound as WasmInterpreterPackage, the one module src/julia/interpreter.jl and check_package_declared read its definitions through" WasmTarget._WasmInterpreterHost const WasmInterpreterPackage = _WasmInterpreterHost.WasmInterpreter
