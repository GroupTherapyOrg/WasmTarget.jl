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

end # module WasmTargetDiffEqBaseExt
