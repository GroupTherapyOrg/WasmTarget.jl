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

# ---- no Any outside a named heterogeneous seam (dev/CHARTER.md C4, MAP K4.2) ------------------------------------------
# L215 (check_typed_fields) reads every ported struct; a struct of src/julia carries a Julia API's own types, and an Any
# there is admitted only where the value is heterogeneous by its source, each such field one row below.

"""
    HETEROGENEOUS_SEAMS

Every field of a src/julia struct whose type mentions `Any`, each `(struct, field, reason, pin)`: the struct (its
UnionAll where it is parametric), the field's name, why the value it holds has no one type, and the pinned source that
makes it so, a citation that names its precedent. Checked when the package loads
(`construction_check(::Val{:heterogeneous_seams})`): a field holding Any with no row, and a row whose struct is not a
src/julia struct, whose field no longer exists or no longer holds Any, refuse the load, so the table is exact (D20).
"""
@quarantine pin"pkg/linter/lib/src/rules/type_annotate_public_apis.dart:62 _Visitor.visitFieldDeclaration" "the heterogeneous seams, each Any a struct of src/julia holds named with the source that makes its value heterogeneous, as dart's type_annotate_public_apis lint reports a field written without its type (pkg/linter/lib/src/rules/type_annotate_public_apis.dart:62 _Visitor.visitFieldDeclaration) and typescript's noImplicitAny admits only an `unknown` written at a boundary (precedent(typescript: noImplicitAny with an explicit unknown at the boundary)); Julia differs: a field's Any is written by its declared type alone, so the table names each and the load reads every field" Core.Type const HETEROGENEOUS_SEAMS::Tuple{Vararg{Tuple{Type,Symbol,String,String}}} = (
    (ClosedWorld, :codeinfos,
     "Julia's trim inference returns the closed world as an untyped list, CodeInstances, the CodeInfos inferred for them and the entries' signatures",
     "julia/Compiler/src/typeinfer.jl:1534 typeinf_ext_toplevel"),
    (NirBinding, :value,
     "a binding's value at the program's world is any Julia value, the restriction of its partition",
     "precedent(julia: src/julia.h:775 jl_binding_partition_t)"),
    (KindFieldTable, :values,
     "the values of one of a DataType's own fields across the closed world's classes, each the value Julia's layout holds there (an instance, a name, a parameter list)",
     "julia/src/julia.h:626 jl_datatype_t"),
    (Late, :value,
     "a late field's cell holds its value untyped, as dart's cell does, so one compiled read serves every field type",
     "precedent(dart: sdk/lib/_internal/js_runtime/lib/late_helper.dart:99 _InitializedCell)"),
    (LinkedHashMap, :_slots,
     "the positions' keys are held untyped, as dart's _Map holds its keys and values in one untyped list, so one compiled Dict serves every key type",
     "sdk/lib/_internal/vm_shared/lib/compact_hash.dart:336 _Map"),
    (jl_excstack_t, :raw,
     "Julia's exception stack holds each entry's backtrace and its exception, any value, in one buffer",
     "julia/src/julia_internal.h:1534 _jl_excstack_t"),
)

# the structs of src/julia: every binding a @quarantine definition of a file of src/julia declares that is a struct
# (its UnionAll where parametric), in REGISTRY's order; a binding naming a struct declared elsewhere (an alias) is not one
@quarantine pin"julia/base/runtime_internals.jl:119 unsorted_names" "every struct of src/julia found by reflection over the definitions recorded there, as Julia's names lists a module's bindings; Julia differs: the record of each definition names its file, so a struct is one of src/julia by its record" Base.unwrap_unionall function src_julia_structs(mod::Module, registry::AbstractVector = REGISTRY)::Vector{Type}
    local out = Type[]
    local julia = joinpath(SRC, "julia")
    for e in registry
        e isa QuarantineEntry && _within(e.mod, mod) && _inside(string(e.file), julia) || continue
        for n in e.names
            isdefined(e.mod, n) || continue
            local b = getglobal(e.mod, n)
            b isa Type || continue
            local T = Base.unwrap_unionall(b)
            T isa DataType && isstructtype(T) && !isabstracttype(T) && nameof(T) === n && parentmodule(T) === e.mod || continue
            any(x -> x === b, out) || push!(out, b)
        end
    end
    return out
end

"""
    heterogeneous_seam_faults(structs, seams) -> Vector{String}

The faults of `seams` (`HETEROGENEOUS_SEAMS`'s form) over `structs`: a field of one of `structs` whose type mentions Any
(`_mentions_any`, as check_typed_fields reads a ported struct's) that no row names; a row whose struct is none of
`structs`, whose field the struct does not have or whose field holds no Any (a stale row); two rows of one field; and a
row whose reason is empty or whose pin names no precedent.
"""
@quarantine pin"pkg/linter/lib/src/rules/type_annotate_public_apis.dart:62 _Visitor.visitFieldDeclaration" "every struct of src/julia's field typed but at a named seam, as dart's type_annotate_public_apis lint reports an untyped field; Julia differs: Julia's field types may hold Any, so the load reads every field and admits Any only at a seam the table names" Base.fieldcount function heterogeneous_seam_faults(structs::AbstractVector, seams::Tuple)::Vector{String}
    local out = String[]
    local named(S, f::Symbol) = count(r -> r[1] === S && r[2] === f, seams)
    for S in structs
        local T = Base.unwrap_unionall(S)
        # by index, one loop for every struct, as check_typed_fields reads them
        for i in 1:fieldcount(T)
            local f = fieldname(T, i)::Symbol
            _mentions_any(fieldtype(T, i)) && named(S, f) == 0 &&
                push!(out, "$(nameof(T)).$f holds Any ($(fieldtype(T, i))), a field no row of HETEROGENEOUS_SEAMS names")
        end
    end
    for (S, f, reason, pin) in seams
        local T = S isa Type ? Base.unwrap_unionall(S) : nothing
        local name = T isa DataType ? "$(nameof(T)).$f" : "$S.$f"
        if !any(x -> x === S, structs)
            push!(out, "the row $name names no struct of src/julia")
        elseif !hasfield(T, f)
            push!(out, "the row $name names a field $(nameof(T)) does not have")
        elseif !_mentions_any(fieldtype(T, f))
            push!(out, "the row $name names a field that holds no Any ($(fieldtype(T, f)))")
        end
        named(S, f) > 1 && push!(out, "$name has $(named(S, f)) rows")
        isempty(strip(reason)) && push!(out, "the row $name gives no reason")
        _cited_precedent(pin) === nothing && push!(out, "the row $name's pin $(repr(pin)) names no precedent(<ecosystem>: <mechanism>)")
    end
    return unique!(out)
end

# the named seams' assertion, run when the package loads (src/WasmTarget.jl calls it once every definition exists)
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the named seams' assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics; Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, and the load stops at the first check that fails" Base.Val function construction_check(::Val{:heterogeneous_seams})::Int
    local out = heterogeneous_seam_faults(src_julia_structs(@__MODULE__), HETEROGENEOUS_SEAMS)
    isempty(out) || throw(ConstructionViolation("heterogeneous_seams", join(out, "; ")))
    return 0
end
