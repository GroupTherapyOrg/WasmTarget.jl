# dart2wasm's compiler_options.dart, ported (src/compiler_options.jl): a phase parsed by its dart name;
# the command line's validation, which WasmTarget has no caller of, rejects.

module CompilerOptionsTest

using Test
using WasmTarget

const D = WasmTarget.Dart2Wasm

# the ArgumentError's message `f()` throws, or nothing
refusal(f) = try; f(); nothing; catch e; e isa ArgumentError ? e.msg : rethrow(); end

@testset "compiler_options.dart: CompilerPhase.parse and validate" begin
    @test [D.CompilerPhase_parse(n) for n in ("cfe", "tfa", "codegen", "opt")] == collect(instances(D.CompilerPhase))
    @test refusal(() -> D.CompilerPhase_parse("link")) == "Invalid compiler phase name: link"

    # WasmTarget takes a Julia function, no command line or input file: validation's one caller is dart's
    # driver, a NoCounterpart, so each method takes one and no call is written; the row says why
    for f in (D.validate, D._validate_phases)
        @test all(m -> WasmTarget.NoCounterpart in m.sig.parameters, methods(f))
    end
    local e = try; WasmTarget.no_counterpart_rejection("generateWasm", "compiler_options.dart:141 WasmCompilerOptions.validate", "validate"); nothing; catch x; x; end
    @test e isa WasmTarget.RejectionError && e.rejection isa WasmTarget.Internal && occursin("the no-counterpart table's generateWasm row", e.rejection.site) &&
          occursin("Julia function", e.rejection.site)
    # NoCounterpart has no value: its one constructor rejects
    @test (try; WasmTarget.NoCounterpart(); nothing; catch x; x; end).rejection isa WasmTarget.Internal
end

end
