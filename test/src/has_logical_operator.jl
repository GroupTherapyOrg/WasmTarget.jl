# dart's _hasLogicalOperator (src/code_generator.jl, code_generator.dart:1201): its one dart caller, _conditional, is its
# Kernel row's rejection in the port, and Julia lowers `!`, `&&` and `||` to calls and jumps before its IR, so no NIR
# condition is Kernel's Not or LogicalExpression. A call is WasmTarget's own defect: an Internal located at the pin,
# naming why, never a plausible `false` a caller would read as "no logical operator" (A127E2, D9).
module HasLogicalOperatorTest
using Test, WasmTarget
include(joinpath(@__DIR__, "..", "codegen_helpers.jl"))

@testset "_hasLogicalOperator rejects Internal at its pin, never answers false" begin
    local g = ready_codegen_of(CodegenCases.f_add, (Int32,), [IR.NumType_i32], [IR.NumType_i32])
    local e = rejection(() -> D._has_logical_operator(g, W.NirArgument(2)))
    @test e isa W.RejectionError && e.rejection isa W.Internal
    local text = sprint(showerror, e)
    @test occursin("dart2wasm/lib/code_generator.dart:1201 AstCodeGenerator._hasLogicalOperator", text)
    @test occursin("Julia lowers `!`, `&&` and `||` to calls and jumps before its IR", text)
    # its dart caller is its Kernel row's rejection too
    @test rejection(() -> D._conditional(g, W.NirArgument(2), () -> nothing, nothing, IR.ValueType[])) isa W.RejectionError
end

end # module
