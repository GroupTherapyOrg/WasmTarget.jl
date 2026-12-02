# Julia's getfield of a Module whose module or name only run time knows: jl_f_getglobal (julia/src/builtins.c:1331), the
# value of the binding the pair names, or UndefVarError of the name in the module where it holds none. The code
# generator switches over the pairs the operands can hold (src/julia/classes.jl module_global_pairs, the one source the
# closed world meets); an operand only run time knows rejects, located. Each case's answer is native Julia's, compared
# in both modules.
module ModuleGlobalGetTest
using Test, WasmTarget
const W = WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WTChild = Main.WTChild

module ModuleGlobalCases
# the smoke corpus's builtin_crashes/module_runtime_name: Base.pi is no nothing, Base.nothing and Core.nothing are
mg_value(x::Int64) = getfield(x > 0 ? Base : Core, x > 2 ? :pi : :nothing) === nothing ? Int64(1) : Int64(2)
# a pair whose module holds no binding: UndefVarError of its name in its module
function mg_undefined(x::Int64)::Int64
    try
        return getfield(x > 0 ? Base : Core, x > 2 ? :pi : :_mg_no_such_binding) === nothing ? Int64(1) : Int64(2)
    catch e
        return e isa UndefVarError ? (e.var === :_mg_no_such_binding ? Int64(-10) : Int64(-20)) - (e.scope === Base ? Int64(1) : Int64(2)) : Int64(-100)
    end
end
# a name only run time knows: no pair the closed world can switch over
mg_open(s::Symbol) = getfield(Base, s) === nothing
end
const MG = ModuleGlobalCases

@testset "a Module's getfield of a pair only run time names" begin
    local cases = WTChild.RunCase[]
    for x in (-1, 1, 3)
        push!(cases, WTChild.compiled_case("mg_value($x)", W.compile, MG.mg_value, (Int64(x),)))
        push!(cases, WTChild.compiled_case("mg_undefined($x)", W.compile, MG.mg_undefined, (Int64(x),)))
    end
    for r in WTChild.run_cases(cases)
        @test (r.label => r.why) == (r.label => "")
    end
    # a name only run time knows rejects, located
    local err = try W.compile(MG.mg_open, (Symbol,)); nothing catch e; sprint(showerror, e) end
    @test err !== nothing && occursin("module_global_pairs", err)
end
end
