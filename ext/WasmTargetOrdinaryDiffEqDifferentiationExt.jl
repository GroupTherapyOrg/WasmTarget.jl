module WasmTargetOrdinaryDiffEqDifferentiationExt

using Base.Experimental: @overlay
using OrdinaryDiffEqDifferentiation
using OrdinaryDiffEqDifferentiation: ADTypes, AutoForwardDiff, DI, ForwardDiff, SciMLBase
using WasmTarget: EXT_METHOD_TABLE

const Differentiation = OrdinaryDiffEqDifferentiation

# How many derivatives one pass over the equations carries is part of a stiff solver's type. Julia's solver carries one for a problem
# made the usual way, whose function it wraps, and picks the number from the problem's length for others, compiling a solver for it as
# the program runs. A module's function is not wrapped (WasmTargetDiffEqBaseExt), and a module holds the code of each solver it may
# need, so it carries one for every problem, as Julia's does for its wrapped and its unspecialized ones. A number the program names stays
@overlay EXT_METHOD_TABLE Differentiation._is_nospecialize(f::SciMLBase.AbstractSciMLFunction) = true

# The package's own method (derivative_wrappers.jl:200). Where the unknowns are fewer than the pass carries, it makes a pass of their
# number, a type made as the program runs; here there is a branch for each number they can be, none for a pass that carries one
@static if isdefined(Differentiation, :jacobian_preparation)
    @overlay EXT_METHOD_TABLE function Differentiation._jacobian!(alg, integrator, J, f, x, fx, jac_config)
        isempty(x) && return nothing
        backend = Differentiation.gpu_safe_autodiff(Differentiation.alg_autodiff(alg), x)
        cached_config = jac_config[1]
        config = Differentiation.jacobian_preparation(cached_config, backend, J, f, x, fx)
        dense = ADTypes.dense_ad(Differentiation.alg_autodiff(alg))
        if dense isa AutoForwardDiff
            if Differentiation.alg_autodiff(alg) isa Differentiation.AutoSparse
                integrator.stats.nf += maximum(Differentiation.ncolors(config))
            else
                _, colorvec = Differentiation.sparsity_colorvec(integrator.f, x)
                maxcolor = maximum(colorvec)
                carried = Differentiation.get_chunksize(alg)
                size = carried == Val(0) || carried == Val(nothing) ? ForwardDiff.pickchunksize(maxcolor) : Differentiation._unwrap_val(carried)
                integrator.stats.nf += Int(ceil(maxcolor / size))
            end
        elseif dense isa Differentiation.AutoFiniteDiff
            _, colorvec = Differentiation.sparsity_colorvec(integrator.f, x)
            if dense.fdtype == Val(:forward)
                integrator.stats.nf += maximum(colorvec) + 1
            elseif dense.fdtype == Val(:central)
                integrator.stats.nf += 2 * maximum(colorvec)
            elseif dense.fdtype == Val(:complex)
                integrator.stats.nf += maximum(colorvec)
            end
        else
            integrator.stats.nf += 1
        end
        if backend isa AutoForwardDiff && x isa Vector && isdefined(config, :config) && config.config isa ForwardDiff.JacobianConfig
            carried = Differentiation._unwrap_val(Differentiation.get_chunksize(config.config))
            if length(x) < carried
                wrapped = f isa Differentiation.UJacobianWrapper ? (SciMLBase.@set f.f = SciMLBase.unwrapped_f(f.f)) : f
                return jacobian_of_length!(Val(carried - 1), wrapped, fx, J, backend, x, integrator.iter)
            end
        end
        result = Differentiation.evaluate_jacobian!(f, fx, J, config, backend, x, integrator.iter)
        if cached_config isa Differentiation.SparseJacobianConfig && cached_config.resize_pending
            cached_config.resize_pending = false
        end
        return result
    end
    @inline function jacobian_of_length!(::Val{N}, f, fx, J, backend, x, iter) where {N}
        N < 1 && return nothing
        length(x) == N || return jacobian_of_length!(Val(N - 1), f, fx, J, backend, x, iter)
        smaller = AutoForwardDiff{N}(backend.tag)
        resized = DI.prepare_jacobian(f, fx, smaller, x; strict = Val(false))
        return Differentiation.evaluate_jacobian!(f, fx, J, resized, smaller, x, iter)
    end
end

end # module WasmTargetOrdinaryDiffEqDifferentiationExt
