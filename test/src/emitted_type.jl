# CRIT-2 (C4, K4.3, K4.4): check_emitted_type load-time caller verification.
module EmittedTypeTest

using Test
using WasmTarget

const W = WasmTarget

module EmittedCallersPlant
using WasmTarget: check_emitted_type
# positional and keyword functions missing check_emitted_type
translate_missing_pos(x::Int)::Int = x + 1
translate_missing_kw(x::Int; expected::Int = 0)::Int = x + expected
# keyword function invoking check_emitted_type (like Dart2Wasm.translate_expression)
function translate_good_kw(b, h::Int, r::Bool, t, v; flag::Bool = true)::Nothing
    flag && check_emitted_type(b, h, r, t, v, "plant", "plant")
    return nothing
end
end

@testset "K4.3/K4.4: check_emitted_type verifies lowered callers of emission sites" begin
    @test W.construction_check(Val(:check_emitted_type)) == 0

    # package's real callers pass
    local te_ms = collect(methods(W.Dart2Wasm.translate_expression))
    local ic_ms = Method[m for m in methods(W.Dart2Wasm.instantiate_constant)
                         if length(Base.unwrap_unionall(m.sig).parameters) >= 2 &&
                            Base.unwrap_unionall(m.sig).parameters[2] === W.Dart2Wasm.Constants]
    @test !isempty(te_ms) && !isempty(ic_ms)
    @test isempty(W.emitted_type_caller_faults((
        ("Dart2Wasm.translate_expression", te_ms),
        ("Dart2Wasm.instantiate_constant(::Constants, ...)", ic_ms),
    )))

    # synthetic keyword caller invoking check_emitted_type passes
    @test isempty(W.emitted_type_caller_faults((
        ("translate_good_kw", collect(methods(EmittedCallersPlant.translate_good_kw))),
    )))

    # synthetic positional function missing check_emitted_type is refused
    local f_pos = W.emitted_type_caller_faults((
        ("translate_missing_pos", collect(methods(EmittedCallersPlant.translate_missing_pos))),
    ))
    @test length(f_pos) == 1 && occursin("translate_missing_pos", f_pos[1]) && occursin("does not call check_emitted_type", f_pos[1])

    # synthetic keyword function (whose body lives in Base.bodyfunction) missing check_emitted_type is refused
    local f_kw = W.emitted_type_caller_faults((
        ("translate_missing_kw", collect(methods(EmittedCallersPlant.translate_missing_kw))),
    ))
    @test length(f_kw) == 1 && occursin("translate_missing_kw", f_kw[1]) && occursin("does not call check_emitted_type", f_kw[1])

    # empty method list is refused
    local f_empty = W.emitted_type_caller_faults((("missing_fn", Method[]),))
    @test length(f_empty) == 1 && occursin("has no method", f_empty[1])
end

end # module
