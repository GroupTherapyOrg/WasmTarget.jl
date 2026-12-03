# The interpreter the closed world is inferred with (lib/WasmInterpreter): Julia's trim inference over
# WasmTarget's overlay method table, each CodeInstance under WasmTarget's own cache owner, so the native
# cache never holds an overlaid body nor the closed world a native one; and the package holds exactly
# the interpreter, its method table and the walk.
module InterpreterTest

using Test
using WasmTarget

const W = WasmTarget
const WI = WasmTarget.WasmInterpreterPackage

f_sum(n::Int64) = (s = 0; for i in 1:n; s += i * i; end; s)

@testset "interpreter.jl" begin
    @test WI.METHOD_TABLE isa Core.MethodTable
    local interp = WI.WasmInterpreter(Base.get_world_counter(); inf_params = Core.Compiler.InferenceParams(), leaves = Method[])
    @test Core.Compiler.cache_owner(interp) === WI.WasmCacheOwner() && !Core.Compiler.isoverlayed(Core.Compiler.method_table(interp).table)
    # every body of a closed world is WasmTarget's, inferred over the overlay table
    local world = W.check_subset(f_sum, (Int64,), "interpreter", Base.get_world_counter())
    local cis = [x for x in world.codeinfos if x isa Core.CodeInstance]
    @test !isempty(cis) && all(ci -> ci.owner === WI.WasmCacheOwner(), cis)
    # the package holds the interpreter, its method table and the walk, and nothing else
    @test sort!(filter(n -> !startswith(string(n), '#'), names(WI; all = true))) ==
          sort!([:WasmInterpreter, :METHOD_TABLE, :TRIM_METHOD_TABLE, :EXT_METHOD_TABLE, :WasmCacheOwner, :WasmMethodTable, :infer_closed_world, :_resolve_invokes!, :eval, :include])
end

# PR #125 regression: WasmInterpreter preserves concrete types through Base.typeintersect,
# Base._fieldindex_nothrow / hasfield, and partially specified parametric tuple constructors
# (such as StaticArrays' `SVector{2}(x, 2x)`), without losing concrete inference to Any.
struct _SVec{N,T}
    data::NTuple{N,T}
end
_infer_eltype(::Type{S}, ::Type{T}) where {S,T} = Base.typeintersect(S, T)
_SVec{N}(x::A, y::B) where {N,A,B} = _SVec{N,promote_type(A, B)}((promote(x, y)...,))
f_svec_partial(x::Float64) = (v = _SVec{2}(x, 2x); v.data[1] + v.data[2])
f_svec_promote(x::Int32, y::Float64) = (v = _SVec{2}(x, y); v.data[1] + v.data[2])
f_typeintersect_field(x::Float64) = _infer_eltype(Float64, Real) === Float64 && hasfield(_SVec{2,Float64}, :data) && !hasfield(_SVec{2,Float64}, :missing_field) ? x + 1.0 : 0.0

@testset "PR #125: WasmInterpreter concrete-eval preserves parametric constructor & field-lookup types" begin
    local world = Base.get_world_counter()
    for (fn, sig) in ((f_svec_partial, (Float64,)), (f_svec_promote, (Int32, Float64)), (f_typeintersect_field, (Float64,)))
        local cw = W.check_subset(fn, sig, "interpreter_pr125", world)
        local entry_ci = first(x for x in cw.codeinfos if x isa Core.CodeInstance && x.def.def.name === nameof(fn))
        @test entry_ci.rettype === Float64
    end
end

end
