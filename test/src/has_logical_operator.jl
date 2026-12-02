# dart's _hasLogicalOperator (src/code_generator.jl, code_generator.dart:1201): its one dart caller, _conditional, takes
# the Kernel table's NoCounterpart, and Julia lowers `!`, `&&` and `||` to calls and jumps before its IR, so no NIR
# condition is Kernel's Not or LogicalExpression: the condition it inspects is the LogicalExpression row's NoCounterpart,
# so no call of it can be written, never a plausible `false` a caller would read as "no logical operator" (A127E2, D9).
module HasLogicalOperatorTest
using Test, WasmTarget
include(joinpath(@__DIR__, "..", "codegen_helpers.jl"))

@testset "_hasLogicalOperator takes NoCounterpart, never answers false" begin
    local g = ready_codegen_of(CodegenCases.f_add, (Int32,), [IR.NumType_i32], [IR.NumType_i32])
    # a NIR value cannot be passed: the condition is the LogicalExpression row's type of no value
    @test !hasmethod(D._has_logical_operator, Tuple{typeof(g), W.NirArgument})
    @test hasmethod(D._has_logical_operator, Tuple{typeof(g), W.NoCounterpart})
    @test W.KERNEL_TYPES[findfirst(p -> p.first == ("kernel/lib/ast.dart", "LogicalExpression"), W.KERNEL_TYPES)].second[1] == "NoCounterpart"
    # its dart caller takes the IfStatement row's NoCounterpart too
    @test !hasmethod(D._conditional, Tuple{typeof(g), W.NirArgument, Function, Nothing, Vector{IR.ValueType}})
    @test hasmethod(D._conditional, Tuple{typeof(g), W.NoCounterpart, Function, Nothing, Vector{IR.ValueType}})
end

end # module
