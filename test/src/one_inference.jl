# One inference path (dev/CHARTER.md C1, MAP K1.1): a program's inference runs in ClosedWorld's one constructor
# alone, its closed world (_infer_verified, _trim_infer) and its runtime initializers' (runtime_init_analysis!,
# init_world_bindings, _infer_initializer); runtime_init_bindings reads what that constructor made and infers
# nothing. construction_check(::Val{:one_inference}) reads every WasmTarget method's lowered code for its calls of
# Julia's inference against the one table (one_inference()), exact both ways.

module OneInferenceTest

using Test
using WasmTarget

const W = WasmTarget

module Prog
add1(x::Int) = x + 1
end

# planted callers of Julia's inference, each a module of its own, read as the check reads WasmTarget's
module Plants
second_path(mi::Core.MethodInstance, w::UInt) = Core.Compiler.typeinf_ext_toplevel(Any[mi], [w], Core.Compiler.TRIM_NO)
typed(f, tt) = Base.code_typed(f, tt; optimize = false)
quiet(x::Int) = x + 1
end

module ExtraInferencePlants
bad_typeinf(interp, frame) = Core.Compiler.typeinf(interp, frame)
bad_native(w::UInt) = Core.Compiler.NativeInterpreter(w)
bad_comp_spec(interp, sig) = Core.Compiler.compileable_specialization_for_call(interp, sig)
end

module EscapeInferencePlants
@generated bad_gen(x) = :(x)
bad_eval(ex) = Core.eval(EscapeInferencePlants, ex)
bad_dyn(n::Symbol) = getfield(Core, n)
end

@testset "one inference path: ClosedWorld's constructor alone infers a program (K1.1)" begin
    @test W.construction_check(Val(:one_inference)) == 0
    @test isempty(W.one_inference_faults(W, W.one_inference()))

    # the ClosedWorld at a world made the initializers' analysis there, and runtime_init_bindings reads it
    local w = W.check_subset(Prog.add1, (Int,), "test", Base.get_world_counter())
    local a = W._RUNTIME_INIT_AT[w.world]
    @test W.runtime_init_bindings(w.world) === a.result
    @test a in W._RUNTIME_INIT_ANALYSES
    @test haskey(a.result.touched, GlobalRef(Base, :stdout))
    # the initializers are never queued into the program's closed world (no __init__ is compiled)
    @test !any(x -> x isa Core.CodeInstance && x.def isa Core.MethodInstance && x.def.def.name === :__init__, w.codeinfos)
    # a world no ClosedWorld was made at has no analysis: runtime_init_bindings infers nothing, an Internal rejection
    local none = typemax(UInt) - 1
    @test !haskey(W._RUNTIME_INIT_AT, none)
    local e = try; W.runtime_init_bindings(none); nothing; catch x; x; end
    @test e isa W.RejectionError && e.rejection isa W.Internal && occursin("no ClosedWorld was made at world", e.rejection.site)
    @test !haskey(W._RUNTIME_INIT_AT, none)

    # a second path is refused: a caller of Julia's inference no row names, through a keyword call too
    local faults = W.one_inference_faults(Plants, (Core.Compiler.typeinf_ext_toplevel => (), Base.code_typed => ()))
    @test any(f -> occursin("calls typeinf_ext_toplevel", f) && occursin("no registered definition", f), faults)
    @test any(f -> occursin("calls code_typed", f), faults)
    # a row naming a caller that does not call it is stale, refused: the table is exact, never a floor
    local stale = W.one_inference_faults(Plants, (Base.return_types => (:quiet,),))
    @test any(f -> occursin("return_types's row names quiet, which does not call it", f), stale)
    # the program's providers each have their row, and the table names every caller WasmTarget has
    local table = W.one_inference()
    @test any(r -> first(r) === Core.Compiler.typeinf_ext_toplevel && last(r) == (:_infer_initializer,), table)
    @test any(r -> first(r) === W.runtime_init_analysis! && last(r) == (:ClosedWorld,), table)
    @test any(r -> first(r) === W._infer_verified && last(r) == (:ClosedWorld,), table)

    # HIGH-4: typeinf / NativeInterpreter / compileable_specialization_for_call are guarded
    local extra_faults = W.one_inference_faults(ExtraInferencePlants, (
        Core.Compiler.typeinf => (),
        Core.Compiler.NativeInterpreter => (),
        Core.Compiler.compileable_specialization_for_call => (),
    ))
    @test any(f -> occursin("bad_typeinf", f) && occursin("calls typeinf", f), extra_faults)
    @test any(f -> occursin("bad_native", f) && occursin("calls NativeInterpreter", f), extra_faults)
    @test any(f -> occursin("bad_comp_spec", f) && occursin("calls compileable_specialization_for_call", f), extra_faults)

    # HIGH-4: @generated, eval, and dynamic getfield(Module, var) escapes are refused
    local esc_faults = W.one_inference_faults(EscapeInferencePlants, ())
    @test any(f -> occursin("@generated", f) && occursin("bad_gen", f), esc_faults)
    @test any(f -> occursin("bad_eval", f) && occursin("escapes lowered inspection", f), esc_faults)
    @test any(f -> occursin("bad_dyn", f) && occursin("escapes lowered inspection", f), esc_faults)
end

end
