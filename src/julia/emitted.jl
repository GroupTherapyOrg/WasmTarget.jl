# Every emitted value typed at its emission (dev/CHARTER.md C4, MAP K4.3 and K4.4): the type a visitor
# returns, or the type a constant was instantiated as, is the type of the value it left on the builder's
# stack. The code generator's translateExpression and the constants' instantiateConstant each pass the
# stack's height before the emission to `check_emitted_type`, which the builder's own record answers
# (`WasmBuilder.stack`, wasm_builder's InstructionsBuilder.stack), and which refuses at that emission an
# answer that is not the value's type. Loaded after the ports, whose builder it reads.

"""
    check_emitted_type(b, height, reachable, returned, void, site, at) -> Nothing

The refusal of an emission whose declared type is not its value's (C4, K4.3 and K4.4): `b` held
`height` values when the emission began, reachable or not (`reachable`), and the emission declares it
left `returned`, one value of that type, or none where `returned` is the translator's `void`. Where
the builder is reachable at both ends, its stack must be `height` plus the values declared, the top a
subtype of `returned`; anything else rejects, Internal, naming `site` (the dart definition the
emitting code ports) and the compile `at`, a String or the member whose code it is, its text made only
on the refusal's path (julia_text). Unreachable code has no stack to read, as the builder's own
checks skip it.

precedent(dart: wasm_builder's `assert(_verifyTypes(inputs, outputs))` at every instruction,
pkg/wasm_builder/lib/src/builder/instructions.dart:494 InstructionsBuilder._verifyTypes). Julia's
differs: dart checks the stack only in checked mode and its visitors' returned types not at all, where
this check runs at every emission of a value, in every compile.
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/instructions.dart:494 InstructionsBuilder._verifyTypes" "a visitor's returned type is a claim about the value it emitted, which the builder's stack records (pkg/wasm_builder/lib/src/builder/instructions.dart:494 InstructionsBuilder._verifyTypes); Julia differs: dart checks neither in production, where WasmTarget's builder always validates, so the claim is refused at its emission" WasmBuilder.is_subtype_of function check_emitted_type(b::WasmBuilder.InstructionsBuilder, height::Int, reachable::Bool,
        returned::WasmBuilder.IR.ValueType, void::WasmBuilder.IR.ValueType, site::String, @nospecialize(at))::Nothing
    (reachable && b._reachable) || return nothing
    local st = WasmBuilder.stack(b)
    local pushed = returned == void ? 0 : 1
    (length(st) == height + pushed && (pushed == 0 || WasmBuilder.is_subtype_of(st[end], returned))) ||
        reject!(Internal("$site: the emission declares $(pushed == 0 ? "no value" : string(returned)), where the builder's stack holds [$(join(st[min(height, length(st))+1:end], ", "))] above the $height values it began with"), at isa String ? at : julia_text(at))
    return nothing
end

# the refusal's assertion, run when the package loads: an i32 emitted and declared i32 passes, declared i64,
# declared none or declared over the wrong height each refuses, and unreachable code is never read
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the emitted type's assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics (pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints); Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, here over a plant builder" Base.Val construction_check(::Val{:check_emitted_type})::Int =
    check_emitted_type_plants()

# the plants: a builder of a scratch module, one i32 emitted on it
@quarantine pin"pkg/wasm_builder/lib/src/builder/instructions.dart:494 InstructionsBuilder._verifyTypes" "the emitted type's refusal is checked on a plant builder when the package loads, each declared type set against the builder's stack as dart's _verifyTypes sets inputs against it (pkg/wasm_builder/lib/src/builder/instructions.dart:494 InstructionsBuilder._verifyTypes)" WasmBuilder.i32_const function check_emitted_type_plants()::Int
    local IR = WasmBuilder.IR
    local void = IR.RefType_none(nullable = false)   # a stand-in for the translator's marker, no plant's value
    local b = WasmBuilder.InstructionsBuilder(WasmBuilder.ModuleBuilder("check_emitted_type", nothing), IR.ValueType[], IR.ValueType[])
    WasmBuilder.i32_const(b, 1)
    local refused(f) = try; f(); false; catch e; e isa RejectionError && e.rejection isa Internal; end
    local out = String[]
    refused(() -> check_emitted_type(b, 0, true, IR.NumType_i32, void, "plant", "plant")) && push!(out, "an i32 declared i32 is refused")
    refused(() -> check_emitted_type(b, 0, true, IR.NumType_i64, void, "plant", "plant")) || push!(out, "an i32 declared i64 passes")
    refused(() -> check_emitted_type(b, 0, true, void, void, "plant", "plant")) || push!(out, "an i32 declared no value passes")
    refused(() -> check_emitted_type(b, 1, true, IR.NumType_i32, void, "plant", "plant")) || push!(out, "a value declared over the wrong height passes")
    refused(() -> check_emitted_type(b, 0, false, IR.NumType_i64, void, "plant", "plant")) && push!(out, "an emission begun in unreachable code is read")
    isempty(out) || throw(ConstructionViolation("check_emitted_type", join(out, "; ")))
    return 0
end
