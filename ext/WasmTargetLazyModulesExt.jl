module WasmTargetLazyModulesExt

using WasmTarget, LazyModules

# In closed-world AOT compilation, LazyModules cannot dynamically call Base.require or invokelatest
# at runtime. Constant-fold const property lookups and LazyFunction calls on already-loaded
# LazyModules directly to their concrete const bindings via `@assume_effects :foldable` without
# mutating world age. Non-const module bindings and mutable LazyModule fields are never folded.
function _wt_resolve_lazy_const(pid::Base.PkgId, s::Symbol)
    Base.root_module_exists(pid) || error("WasmTarget: LazyModule $(pid.name) must be loaded before compiling to WasmGC")
    mod = Base.root_module(pid)
    Base.isconst(mod, s) || error("WasmTarget: non-const LazyModule binding $(pid.name).$(s) cannot be constant-folded")
    return getfield(mod, s)
end

Base.Experimental.@consistent_overlay WasmTarget.EXT_METHOD_TABLE Base.@assume_effects :foldable @noinline function _wt_resolve_lazy_const(pid::Base.PkgId, s::Symbol)
    Base.root_module_exists(pid) || error("WasmTarget: LazyModule $(pid.name) must be loaded before compiling to WasmGC")
    mod = Base.root_module(pid)
    Base.isconst(mod, s) || error("WasmTarget: non-const LazyModule binding $(pid.name).$(s) cannot be constant-folded")
    return getfield(mod, s)
end

function _wt_resolve_lazy_module_const(m::LazyModules.LazyModule, s::Symbol)
    return _wt_resolve_lazy_const(getfield(m, :_lazy_pkgid), s)
end

Base.Experimental.@consistent_overlay WasmTarget.EXT_METHOD_TABLE Base.@assume_effects :foldable @noinline function _wt_resolve_lazy_module_const(m::LazyModules.LazyModule, s::Symbol)
    return _wt_resolve_lazy_const(getfield(m, :_lazy_pkgid), s)
end

@inline function _wt_resolve_lazy_binding(m::LazyModules.LazyModule, s::Symbol)
    if s === :_lazy_pkgid || s === :_lazy_loaded
        return getfield(m, s)
    end
    return _wt_resolve_lazy_module_const(m, s)
end

@inline _wt_resolve_lazy_fn(f::LazyModules.LazyFunction) = _wt_resolve_lazy_const(f.pkgid, f.s)

# Note: returning the resolved const binding directly (rather than wrapping functions in LazyFunction)
# preserves concrete function types across broadcast/map/higher-order calls in closed-world WasmGC.
WasmTarget.@wasm_overlay Base.@constprop :aggressive @inline Base.getproperty(m::LazyModules.LazyModule, s::Symbol) = _wt_resolve_lazy_binding(m, s)
WasmTarget.@wasm_overlay function LazyModules.checked_import(m::LazyModules.LazyModule)
    pid = getfield(m, :_lazy_pkgid)
    Base.root_module_exists(pid) || error("WasmTarget: LazyModule $(pid.name) must be loaded before compiling to WasmGC")
    return m
end
WasmTarget.@wasm_overlay Base.@assume_effects :foldable function LazyModules.checked_import(pid::Base.PkgId)
    Base.root_module_exists(pid) || error("WasmTarget: LazyModule $(pid.name) must be loaded before compiling to WasmGC")
    return Base.root_module(pid)
end
WasmTarget.@wasm_overlay Base.@constprop :aggressive @inline function (f::LazyModules.LazyFunction)(args::Vararg{Any,N}; kwargs...) where {N}
    return _wt_resolve_lazy_fn(f)(args...; kwargs...)
end

end # module WasmTargetLazyModulesExt
