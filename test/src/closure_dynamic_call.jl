# dart2wasm makes a closure's dynamic call entry (_ClosureDynamicEntryGenerator, translator.dart:2864) only where the
# program calls Function.apply with named arguments (translator.dart:1550 usesFunctionApplyWithNamedArguments). Julia's
# counterpart, a call of a closure whose type only run time knows, keyword (Core.kwcall) or positional, is resolved by
# type flow (src/julia/type_flow.jl): one direct call per closure that can reach it, so no program reaches the entry,
# whose port stays a located rejection naming that (src/translator.jl).
module ClosureDynamicCallTest
using Test, WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))

module DynCases
const FS = Any[(x; k = 1) -> x + k, (x; k = 2) -> x * k]
@noinline pick(n::Int64) = FS[n]
kw_dyn(n::Int64)::Int64 = (pick(n)(3; k = 5))::Int64
pos_dyn(n::Int64)::Int64 = (pick(n)(3))::Int64
end

@testset "a closure called by a type only run time knows answers as native, keyword or positional" begin
    @test DynCases.kw_dyn(1) == 8 && DynCases.kw_dyn(2) == 15 && DynCases.pos_dyn(2) == 6
    local cases = Main.WTChild.RunCase[]
    for f in (DynCases.kw_dyn, DynCases.pos_dyn)
        local (p, o) = Main.WTVerdict._modules(WasmTarget.compile, f, (Int64(1),))
        for x in (1, 2, 3)   # 3 is past the end of the table: a BoundsError
            push!(cases, Main.WTChild.RunCase("$(nameof(f))($x)", p, (Int64(x),), Main.WTChild.native_answer(f, (Int64(x),)); optimized = o))
        end
    end
    for r in Main.WTChild.run_cases(cases)
        @test r.ok || (@info r.label r.why; false)
    end
end

end # module
