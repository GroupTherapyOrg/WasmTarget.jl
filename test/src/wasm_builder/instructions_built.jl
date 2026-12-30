# The builder's validity by construction (dev/CHARTER.md C7, K7.1; src/julia/validation.jl): an
# IR.Instructions is made by its InstructionsBuilder alone, from the instructions its `_add` recorded after
# verifying them, and each concrete instruction type is paired with the member of dart's InstructionsBuilder
# that adds it, read at the pin, whose port makes it. Each refusal is planted here: a list that is not the
# builder's emission, an instruction type no builder member adds, a member with no port, a port that makes
# another instruction.

module InstructionsBuiltTest

using Test
using WasmTarget

const W = WasmTarget.WasmBuilder
const I = W.IR

refusal(f) = try
    f()
    nothing
catch e
    e isa WasmTarget.RejectionError || rethrow()
    e.rejection
end
violation(f) = try
    f()
    ""
catch e
    e isa WasmTarget.ConstructionViolation || rethrow()
    e.what
end

# a scratch hierarchy for the pairing: an instruction a port makes, one a member's missing port leaves
# unmade, one a port names nothing of, one dart only reads back, one no dart member adds
module Scratch
    abstract type Instr end
    struct Added <: Instr end
    struct Unported <: Instr end
    struct Unmade <: Instr end
    struct ReadBack <: Instr end
    struct Invented <: Instr end
    const ADDED_CONST = Added()
    emit_added() = Added()
    emit_const() = ADDED_CONST
    emit_nothing() = nothing
end

@testset "an Instructions is its builder's emission" begin
    local i32 = I.NumType_i32
    @testset "the one constructor takes the builder" begin
        local ms = collect(methods(I.Instructions))
        @test length(ms) == 1
        @test Base.unwrap_unionall(only(ms).sig).parameters[2] === WasmTarget.AbstractInstructionsBuilder
    end
    @testset "the builder's own list is accepted, any other list refused" begin
        local b = W.InstructionsBuilder(W.ModuleBuilder("m", nothing), I.ValueType[], I.ValueType[i32])
        W.i32_const(b, 1)
        W.var"end"(b)
        local built = W.build(b)
        @test built.instructions === b._instructions
        @test built.locals === b.locals
        # the same instructions in another vector, an instruction the builder never verified, an empty list
        @test refusal(() -> I.Instructions(b, copy(b._instructions), nothing)) isa WasmTarget.Internal
        @test refusal(() -> I.Instructions(b, I.Instruction[I.I32Const(1), I.End()], nothing)) isa WasmTarget.Internal
        @test refusal(() -> I.Instructions(b, I.Instruction[], nothing)) isa WasmTarget.Internal
        # an instruction its verifying member refuses is never recorded: the emitting call rejects (D10)
        local c = W.InstructionsBuilder(W.ModuleBuilder("m", nothing), I.ValueType[], I.ValueType[])
        @test refusal(() -> W.i32_add(c)) isa WasmTarget.InvalidModule
        @test isempty(c._instructions)
        # HIGH-5: calling IR.Instructions directly on an unterminated builder (is_complete == false) is refused
        local d = W.InstructionsBuilder(W.ModuleBuilder("m", nothing), I.ValueType[], I.ValueType[i32])
        W.i32_const(d, 1)
        @test !W.is_complete(d)
        @test refusal(() -> I.Instructions(d, d._instructions, nothing)) isa WasmTarget.InvalidModule
    end
    @testset "a patch region's instructions are spliced in, and only they" begin
        local b = W.InstructionsBuilder(W.ModuleBuilder("m", nothing), I.ValueType[], I.ValueType[i32])
        local p = W.create_patchable_region(b, I.ValueType[], I.ValueType[i32])
        W.i32_const(p, 7)
        W.var"end"(b)
        local built = W.build(b)
        @test length(built.instructions) == 2 && built.instructions[1] === p._instructions[1] &&
              built.instructions[2] === b._instructions[1]
        # the builder's list without the region, or the region twice, is refused
        @test refusal(() -> I.Instructions(b, I.Instruction[b._instructions...], nothing)) isa WasmTarget.Internal
        @test refusal(() -> I.Instructions(b, I.Instruction[p._instructions..., p._instructions..., b._instructions...], nothing)) isa WasmTarget.Internal
    end
end

@testset "each instruction type is paired with its ported builder member" begin
    local sdk = WasmTarget._pin_sdk()
    @testset "dart's builder read at the pin" begin
        # a member's construction, a tear-off and a static const instance are each read; a type is no instruction
        local lines = ["class InstructionsBuilder with Builder<ir.Instructions> {",
                       "  void foo() {", "    _add(const ir.Foo());", "  }",
                       "  Label bar([", "    List<ir.ValueType> inputs = const [],", "  ]) {",
                       "    return _beginBlock(ir.Bar.new, ir.Baz.qux);", "  }", "}",
                       "class Other {", "  void x() { ir.Outside(); }", "}"]
        local adds = WasmTarget._dart_builder_adds(lines)
        @test adds["Foo"] == [("foo", 2)]
        @test adds["Bar"] == [("bar", 5)] && adds["Baz"] == [("bar", 5)]
        @test !haskey(adds, "Outside") && !haskey(adds, "Instructions")
        @test violation(() -> WasmTarget._dart_builder_adds(["class Other {", "}"])) != ""
        @test sdk !== nothing skip = sdk === nothing && !(haskey(ENV, "CI") && ispath(joinpath(@__DIR__, "..", "..", "..", ".git")))   # (an installed package has no checkout of the SDK)
        if sdk !== nothing
            local path(f) = joinpath(sdk, "pkg", "wasm_builder", "lib", "src", f)
            local pinned = WasmTarget._dart_builder_adds(readlines(path("builder/instructions.dart")))
            @test [m for (m, _) in pinned["I32Add"]] == ["i32_add"]
            @test [m for (m, _) in pinned["BeginNoEffectBlock"]] == ["block"]
            @test "i8x16_splat" in [m for (m, _) in pinned["V128Instruction"]]
            # dart's builder adds no catch_all of the legacy proposal: dart only reads one back
            @test !haskey(pinned, "CatchAllLegacy")
            @test "CatchAllLegacy" in WasmTarget._dart_deserialized(readlines(path("ir/instruction.dart")))
        end
    end
    @testset "the pairing refuses each unpaired type" begin
        local adds = Dict("Added" => [("added", 1)], "Unported" => [("unported", 2)], "Unmade" => [("unmade", 3)])
        local ports = Dict("added" => collect(methods(Scratch.emit_added)), "unmade" => collect(methods(Scratch.emit_nothing)))
        local faults = WasmTarget.instruction_pairing_faults(Scratch, Scratch.Instr, adds, Set(["ReadBack"]), ports)
        @test length(faults) == 3
        @test any(f -> occursin("Scratch.Unported: no ported body of its builder member InstructionsBuilder.unported", f), faults)
        @test any(f -> occursin("Scratch.Unmade: no ported body of its builder member InstructionsBuilder.unmade", f), faults)
        @test any(f -> occursin("Scratch.Invented: no member of dart's InstructionsBuilder adds ir.Invented", f), faults)
        @test !any(f -> occursin("Added", f) || occursin("ReadBack", f), faults)
        # a port that reads a const instance of the type makes it as a construction does
        local by_const = Dict("added" => collect(methods(Scratch.emit_const)))
        @test isempty(WasmTarget.instruction_pairing_faults(Scratch, Scratch.Instr, Dict("Added" => [("added", 1)]),
                                                            Set(["Unported", "Unmade", "ReadBack", "Invented"]), by_const))
    end
    if sdk !== nothing
        @testset "WasmTarget's builder pairs every instruction type" begin
            @test WasmTarget.construction_check(Val(:InstructionsBuilder)) == 0
            # i32.add's port removed: I32Add is no longer paired, and the load would refuse
            local ports = WasmTarget.instruction_builder_ports(WasmTarget)
            @test haskey(ports, "i32_add") && haskey(ports, "block")
            delete!(ports, "i32_add")
            local path(f) = joinpath(sdk, "pkg", "wasm_builder", "lib", "src", f)
            local faults = WasmTarget.instruction_pairing_faults(I, I.Instruction,
                WasmTarget._dart_builder_adds(readlines(path("builder/instructions.dart"))),
                WasmTarget._dart_deserialized(readlines(path("ir/instruction.dart"))), ports)
            @test faults == ["$I.I32Add: no ported body of its builder member InstructionsBuilder.i32_add (builder/instructions.dart:$(only(WasmTarget._dart_builder_adds(readlines(path("builder/instructions.dart")))["I32Add"])[2])) makes it"]
        end
    end
end

end # module InstructionsBuiltTest
