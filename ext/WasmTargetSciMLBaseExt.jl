module WasmTargetSciMLBaseExt

using WasmTarget, SciMLBase

# SciMLBase.isinplace / SciMLBase.numargs inspect runtime `Base.methods(f)` reflection
# to infer in-place vs out-of-place problem conventions. In closed-world WasmGC compilation
# `Base.methods` is a host runtime foreign call, whereas the callable's concrete type `F`
# is statically known at compile time. Resolve method arities via a `:foldable :nothrow`
# `@consistent_overlay` helper on `Type{F}` (using `Base.tls_world_age()`, which works in
# `Core._call_in_world_total` and for both singletons and capturing closures) so Julia's
# compiler folds `isinplace` to a literal Bool and dead-code-eliminates all reflection paths.
function _wt_numargs_tuple_impl(::Type{F}) where {F}
    if isdefined(SciMLBase, :RuntimeGeneratedFunctions) &&
       F <: SciMLBase.RuntimeGeneratedFunctions.RuntimeGeneratedFunction
        return (length(F.parameters[1]),)
    end
    ms = Base._methods_by_ftype(Tuple{F, Vararg{Any}}, -1, Base.tls_world_age())
    (ms === nothing || isempty(ms)) && return ()
    return ntuple(length(ms)) do i
        sig = ms[i].method.sig
        u = sig isa UnionAll ? Base.unwrap_unionall(sig) : sig
        length(u.parameters) - 1
    end
end

function _wt_isinplace_code_impl(
        ::Type{F},
        inplace_param_number::Int,
        iip_preferred::Bool,
        has_two_dispatches::Bool,
        isoptimization::Bool,
        outofplace_param_number::Int,
    )::Int8 where {F}
    if isdefined(SciMLBase, :RuntimeGeneratedFunctions) &&
       F <: SciMLBase.RuntimeGeneratedFunctions.RuntimeGeneratedFunction
        n = length(F.parameters[1])
        iip_dispatch = (n == inplace_param_number)
        oop_dispatch = (n == outofplace_param_number)
        if !iip_dispatch && !oop_dispatch && !isoptimization
            n > inplace_param_number && return Int8(-2)
            n < outofplace_param_number && has_two_dispatches && return Int8(-3)
            return Int8(-4)
        elseif oop_dispatch && !iip_dispatch && !has_two_dispatches
            return Int8(-3)
        end
        return iip_preferred ? Int8(iip_dispatch) : Int8(!oop_dispatch)
    end
    ms = Base._methods_by_ftype(Tuple{F, Vararg{Any}}, -1, Base.tls_world_age())
    (ms === nothing || isempty(ms)) && return Int8(-1)
    nargs = Int[]
    for m in ms
        sig = m.method.sig
        u = sig isa UnionAll ? Base.unwrap_unionall(sig) : sig
        push!(nargs, length(u.parameters) - 1)
    end
    iip_dispatch = any(x -> x == inplace_param_number, nargs)
    oop_dispatch = any(x -> x == outofplace_param_number, nargs)
    if !iip_dispatch && !oop_dispatch && !isoptimization
        if all(>(inplace_param_number), nargs)
            return Int8(-2)
        elseif all(<(outofplace_param_number), nargs) && has_two_dispatches
            sig1 = ms[1].method.sig
            params1 = (sig1 isa UnionAll ? Base.unwrap_unionall(sig1) : sig1).parameters
            for n in nargs
                if n < inplace_param_number && any(isequal(Vararg{Any}), params1)
                    return Int8(iip_preferred)
                end
            end
            return Int8(-3)
        else
            return Int8(-4)
        end
    elseif oop_dispatch && !iip_dispatch && !has_two_dispatches
        sig1 = ms[1].method.sig
        params1 = (sig1 isa UnionAll ? Base.unwrap_unionall(sig1) : sig1).parameters
        for n in nargs
            if n < inplace_param_number && any(isequal(Vararg{Any}), params1)
                return Int8(iip_preferred)
            end
        end
        return Int8(-3)
    else
        return iip_preferred ? Int8(iip_dispatch) : Int8(!oop_dispatch)
    end
end

Base.@assume_effects :foldable :nothrow @noinline _wt_numargs_tuple(::Type{F}) where {F} = _wt_numargs_tuple_impl(F)
Base.Experimental.@consistent_overlay WasmTarget.EXT_METHOD_TABLE Base.@assume_effects :foldable :nothrow @noinline _wt_numargs_tuple(::Type{F}) where {F} = _wt_numargs_tuple_impl(F)

Base.@assume_effects :foldable :nothrow @noinline function _wt_isinplace_code(
        ::Type{F}, inplace_param_number::Int, iip_preferred::Bool,
        has_two_dispatches::Bool, isoptimization::Bool, outofplace_param_number::Int
    )::Int8 where {F}
    return _wt_isinplace_code_impl(F, inplace_param_number, iip_preferred, has_two_dispatches, isoptimization, outofplace_param_number)
end

Base.Experimental.@consistent_overlay WasmTarget.EXT_METHOD_TABLE Base.@assume_effects :foldable :nothrow @noinline function _wt_isinplace_code(
        ::Type{F}, inplace_param_number::Int, iip_preferred::Bool,
        has_two_dispatches::Bool, isoptimization::Bool, outofplace_param_number::Int
    )::Int8 where {F}
    return _wt_isinplace_code_impl(F, inplace_param_number, iip_preferred, has_two_dispatches, isoptimization, outofplace_param_number)
end

if isdefined(SciMLBase, :numargs)
    WasmTarget.@wasm_overlay Base.@constprop :aggressive function SciMLBase.numargs(f::F) where {F<:Function}
        f isa ComposedFunction && return SciMLBase.numargs(f.inner)
        return _wt_numargs_tuple(F)
    end
end

if isdefined(SciMLBase, :isinplace)
    WasmTarget.@wasm_overlay Base.@constprop :aggressive function SciMLBase.isinplace(
            f::F, inplace_param_number, fname = "f", iip_preferred = true;
            has_two_dispatches = true, isoptimization = false,
            outofplace_param_number = inplace_param_number - 1,
        ) where {F}
        if f isa SciMLBase.AbstractSciMLFunction
            return SciMLBase.isinplace(f)
        end
        if f isa ComposedFunction
            return SciMLBase.isinplace(
                f.inner, inplace_param_number, fname, iip_preferred;
                has_two_dispatches, isoptimization, outofplace_param_number,
            )
        end
        if isdefined(SciMLBase, :FunctionWrappersWrappers) &&
           f isa SciMLBase.FunctionWrappersWrappers.FunctionWrappersWrapper
            return all(T -> T.parameters[1] === Nothing, F.parameters[1].parameters)
        end
        code = _wt_isinplace_code(
            F,
            Int(inplace_param_number),
            Bool(iip_preferred),
            Bool(has_two_dispatches),
            Bool(isoptimization),
            Int(outofplace_param_number),
        )
        code == Int8(1) && return true
        code == Int8(0) && return false
        code == Int8(-1) && throw(SciMLBase.NoMethodsError(fname))
        code == Int8(-2) && throw(SciMLBase.TooManyArgumentsError(fname, f))
        code == Int8(-3) && throw(SciMLBase.TooFewArgumentsError(fname, f, isoptimization))
        throw(SciMLBase.FunctionArgumentsError(fname, f))
    end
end

# SciMLBase keyword-argument problem/function constructors accept untyped `f` (and `g`),
# causing Julia's Function nospecialize heuristic to widen `f` to `::Function` before
# `isinplace(f, ...)` or concrete `ODEFunction`/`SDEFunction`/`NonlinearFunction` creation.
# Specialize on `f::F` (and `g::G`) so idiomatic `ODEProblem(f!, u0, tspan)`,
# `SDEProblem(f, g, u0, tspan)`, and `NonlinearProblem(f, u0, p)` stay 100% concrete.
WasmTarget.@wasm_overlay Base.@constprop :aggressive function SciMLBase.ODEProblem(
        f::F, u0, tspan, p = SciMLBase.NullParameters(); kwargs...
    ) where {F<:Function}
    iip = SciMLBase.isinplace(f, 4)
    _u0 = SciMLBase.prepare_initial_state(u0)
    _tspan = SciMLBase.promote_tspan(tspan)
    _f = SciMLBase.ODEFunction{iip, SciMLBase.DEFAULT_SPECIALIZATION}(f)
    return SciMLBase.ODEProblem(_f, _u0, _tspan, p; kwargs...)
end

WasmTarget.@wasm_overlay Base.@constprop :aggressive function SciMLBase.ODEProblem{iip}(
        f::F, u0, tspan, p = SciMLBase.NullParameters(); kwargs...
    ) where {iip, F<:Function}
    _u0 = SciMLBase.prepare_initial_state(u0)
    _tspan = SciMLBase.promote_tspan(tspan)
    _f = SciMLBase.ODEFunction{iip, SciMLBase.DEFAULT_SPECIALIZATION}(f)
    return SciMLBase.ODEProblem(_f, _u0, _tspan, p; kwargs...)
end

WasmTarget.@wasm_overlay Base.@constprop :aggressive function SciMLBase.SDEProblem(
        f::F, g::G, u0, tspan, p = SciMLBase.NullParameters(); kwargs...
    ) where {F<:Function, G<:Function}
    iip = SciMLBase.isinplace(f, 4)
    return SciMLBase.SDEProblem{iip}(SciMLBase.SDEFunction{iip}(f, g), u0, tspan, p; kwargs...)
end

WasmTarget.@wasm_overlay Base.@constprop :aggressive function SciMLBase.SDEFunction{iip}(
        f::F, g::G; kwargs...
    ) where {iip, F<:Function, G<:Function}
    return SciMLBase.SDEFunction{iip, SciMLBase.DEFAULT_SPECIALIZATION}(f, g; kwargs...)
end

WasmTarget.@wasm_overlay Base.@constprop :aggressive function SciMLBase.SDEFunction(
        f::F, g::G; kwargs...
    ) where {F<:Function, G<:Function}
    return SciMLBase.SDEFunction{SciMLBase.isinplace(f, 4), SciMLBase.DEFAULT_SPECIALIZATION}(f, g; kwargs...)
end

WasmTarget.@wasm_overlay Base.@constprop :aggressive function SciMLBase.NonlinearProblem(
        f::F, u0, p = SciMLBase.NullParameters(); kwargs...
    ) where {F<:Function}
    return SciMLBase.NonlinearProblem(SciMLBase.NonlinearFunction(f), u0, p; kwargs...)
end

WasmTarget.@wasm_overlay Base.@constprop :aggressive function SciMLBase.NonlinearFunction(
        f::F; lambda_extended = false, kwargs...
    ) where {F<:Function}
    iip = SciMLBase.isinplace(f, lambda_extended ? 4 : 3)
    return SciMLBase.NonlinearFunction{iip, SciMLBase.DEFAULT_SPECIALIZATION}(f; lambda_extended, kwargs...)
end

# SciMLBaseForwardDiffExt.__anyeltypedual iterates `T.parameters` via `mapreduce`
# inside `@assume_effects :foldable`, whose dynamic call taints `nonoverlayed` under
# `isoverlayed(::WasmMethodTable) = true` and prevents concrete-eval folding.
# Forward type-level `SciMLBase.anyeltypedual(::Type{T}, ::Type{Val{counter}})` through
# a `@consistent_overlay` helper so native Julia evaluates the exact Dual-type promotion
# at compile time with zero runtime reflection.
function _wt_anyeltypedual_type(::Type{T}, ::Type{Val{counter}}) where {T, counter}
    return SciMLBase.anyeltypedual(T, Val{counter})
end

Base.Experimental.@consistent_overlay WasmTarget.EXT_METHOD_TABLE Base.@assume_effects :foldable @noinline function _wt_anyeltypedual_type(::Type{T}, ::Type{Val{counter}}) where {T, counter}
    return Core._call_in_world_total(Base.tls_world_age(), SciMLBase.anyeltypedual, T, Val{counter})
end

if isdefined(SciMLBase, :anyeltypedual)
    WasmTarget.@wasm_overlay Base.@constprop :aggressive function SciMLBase.anyeltypedual(
            ::Type{T}, ::Type{Val{counter}} = Val{0}
        ) where {T, counter}
        return _wt_anyeltypedual_type(T, Val{counter})
    end
end

end # module WasmTargetSciMLBaseExt
