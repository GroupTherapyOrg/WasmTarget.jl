module WasmTargetDiffEqBaseExt

using WasmTarget, DiffEqBase

# On Julia >= 1.12, DiffEqBase._erases_callback_types erases CallbackSet{Tuple{}, Tuple{}}
# into CallbackSet{Vector{Any}, Vector{Any}} to reduce interactive JIT latency.
# In closed-world WasmGC compilation, that introduces Vector{Any} dynamic dispatch across
# every ODE/SDE/DAE solve; preserve concrete Tuple CallbackSet types instead.
if isdefined(DiffEqBase, :_erases_callback_types)
    WasmTarget.@wasm_overlay DiffEqBase._erases_callback_types(prob) = false
end
if isdefined(DiffEqBase, :_erase_callback_types)
    WasmTarget.@wasm_overlay DiffEqBase._erase_callback_types(cb::DiffEqBase.CallbackSet) = cb
    WasmTarget.@wasm_overlay DiffEqBase._erase_callback_types(cb) = DiffEqBase.CallbackSet(cb)
end

# Under AutoSpecialize / AutoDespecialize / FunctionWrapperSpecialize, DiffEqBase.promote_f
# wraps in-place ODE/SDE/DAE RHS functions in FunctionWrappersWrapper (`@cfunction` C pointers)
# or DespecializedParameters to trade runtime indirection for lower interactive JIT latency.
# Closed-world WasmGC cannot execute host `@cfunction` pointers and benefits from keeping
# concrete RHS and parameter types (equivalent to FullSpecialize).
if isdefined(DiffEqBase, :promote_f)
    WasmTarget.@wasm_overlay function DiffEqBase.promote_f(
            f::F, ::Val{specialize}, u0, p, t, ::Val{use_dual},
            ::Val{CS} = Val(1), noise_rate_prototype = nothing
        ) where {F, specialize, use_dual, CS}
        if isdefined(DiffEqBase, :SplitFunction) && f isa DiffEqBase.SplitFunction
            f_out = isnothing(f._func_cache) ? f : DiffEqBase.remake(f, _func_cache = copy(f._func_cache))
            return (f_out, p)
        end
        uElType = u0 === nothing ? Float64 : eltype(u0)
        if isdefined(f, :jac_prototype) && f.jac_prototype isa AbstractArray
            f = DiffEqBase.@set f.jac_prototype = similar(f.jac_prototype, uElType)
        end
        return (f, p)
    end
end

end # module WasmTargetDiffEqBaseExt
