module WasmTargetLazyModulesExt

using WasmTarget, LazyModules

# In closed-world AOT compilation, LazyModules cannot dynamically call Base.require or invokelatest
# at runtime. Constant-fold property lookups and LazyFunction calls on already-loaded LazyModules
# directly to their concrete bindings via `@assume_effects :foldable` without mutating world age.
Base.@assume_effects :foldable @noinline function _wt_resolve_lazy_binding(m::LazyModules.LazyModule, s::Symbol)
    if s === :_lazy_pkgid || s === :_lazy_loaded
        return getfield(m, s)
    end
    pid = getfield(m, :_lazy_pkgid)
    Base.root_module_exists(pid) || error("WasmTarget: LazyModule $(pid.name) must be loaded before compiling to WasmGC")
    return getfield(Base.root_module(pid), s)
end

Base.@assume_effects :foldable @noinline function _wt_resolve_lazy_fn(f::LazyModules.LazyFunction)
    Base.root_module_exists(f.pkgid) || error("WasmTarget: LazyModule $(f.pkgid.name) must be loaded before compiling to WasmGC")
    return getfield(Base.root_module(f.pkgid), f.s)
end

WasmTarget.@wasm_overlay Base.@constprop :aggressive @inline Base.getproperty(m::LazyModules.LazyModule, s::Symbol) = _wt_resolve_lazy_binding(m, s)
WasmTarget.@wasm_overlay LazyModules.checked_import(m::LazyModules.LazyModule) = m
WasmTarget.@wasm_overlay Base.@assume_effects :foldable function LazyModules.checked_import(pid::Base.PkgId)
    Base.root_module_exists(pid) || error("WasmTarget: LazyModule $(pid.name) must be loaded before compiling to WasmGC")
    return Base.root_module(pid)
end
WasmTarget.@wasm_overlay Base.@constprop :aggressive @inline function (f::LazyModules.LazyFunction)(args::Vararg{Any,N}; kwargs...) where {N}
    return _wt_resolve_lazy_fn(f)(args...; kwargs...)
end

end # module WasmTargetLazyModulesExt
