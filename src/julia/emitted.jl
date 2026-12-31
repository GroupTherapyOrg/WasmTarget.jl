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

# whether `m`'s lowered code (or its keyword body function's, where `m` takes keywords) calls `target`
@quarantine pin"precedent(julia: base/reflection.jl:1062 bodyfunction)" "a method's lowered body and its keyword body function are read for calls of check_emitted_type, as Julia's reflection finds a keyword method's body (precedent(julia: base/reflection.jl:1062 bodyfunction))" Base.bodyfunction function _method_calls(m::Method, @nospecialize(target::Function))::Bool
    local check_one(meth::Method)::Bool = begin
        isdefined(meth, :source) || return false
        local code = Base.uncompressed_ast(meth).code
        local found = false
        local walk(x) = if !found && x isa Expr
            if x.head === :call && !isempty(x.args)
                local f = _binding(code, x.args[1])
                f === Core.kwcall && length(x.args) >= 3 && (f = _binding(code, x.args[3]))
                f === target && (found = true; return)
            end
            foreach(walk, x.args)
        end
        foreach(walk, code)
        return found
    end
    check_one(m) && return true
    isempty(Base.kwarg_decl(m)) && return false
    local bf = Base.bodyfunction(m)
    bf === nothing && return false
    return any(check_one, methods(bf))
end

"""
    emitted_type_caller_faults(required, target = check_emitted_type) -> Vector{String}

The faults of the emission sites `required` (each `(label, methods)`): a site with no method, or a method whose
lowered code (including its keyword body function) does not invoke `target`.
"""
@quarantine pin"precedent(julia: base/reflection.jl:1062 bodyfunction)" "verifies that each required emission site invokes check_emitted_type in its lowered code, following spec_check_callers and Base.bodyfunction" Core.Function function emitted_type_caller_faults(required::Tuple, @nospecialize(target::Function) = check_emitted_type)::Vector{String}
    local out = String[]
    for (label, ms) in required
        if isempty(ms)
            push!(out, "$label: has no method to verify for calls to $(nameof(target))")
            continue
        end
        for m in ms
            _method_calls(m, target) || push!(out, "$label ($(m.file):$(m.line)) does not call $(nameof(target))")
        end
    end
    return out
end

# the plants and caller verification: a builder of a scratch module with one i32 emitted on it, plus lowered-code
# verification that Dart2Wasm.translate_expression and Dart2Wasm.instantiate_constant(::Constants, ...) invoke check_emitted_type
@quarantine pin"pkg/wasm_builder/lib/src/builder/instructions.dart:494 InstructionsBuilder._verifyTypes" "the emitted type's refusal is checked on a plant builder and verified at its emission callers when the package loads, each declared type set against the builder's stack as dart's _verifyTypes sets inputs against it (pkg/wasm_builder/lib/src/builder/instructions.dart:494 InstructionsBuilder._verifyTypes)" WasmBuilder.i32_const function check_emitted_type_plants()::Int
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
    local te_ms = collect(methods(Dart2Wasm.translate_expression))
    local ic_ms = Method[m for m in methods(Dart2Wasm.instantiate_constant)
                         if length(Base.unwrap_unionall(m.sig).parameters) >= 2 &&
                            Base.unwrap_unionall(m.sig).parameters[2] === Dart2Wasm.Constants]
    append!(out, emitted_type_caller_faults((
        ("Dart2Wasm.translate_expression", te_ms),
        ("Dart2Wasm.instantiate_constant(::Constants, ...)", ic_ms),
    )))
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
    (TypeFlow, :scanned,
     "the objects of the program's constants already read into their slots, each any Julia value, compared by identity",
     "pkg/vm/lib/transformations/type_flow/summary_collector.dart:3156 ConstantAllocationCollector"),
    (TypeFlow, :named,
     "the types whose parameters' values were read into their slot, and those parameters, each a type, a variable or any value, compared by identity",
     "julia/src/julia.h:626 jl_datatype_t"),
    (jl_weak_t, :target, "a weak reference is to any object", "julia/base/boot.jl:504 WeakRef"),
    (jl_finalizer_t, :finalizer, "a finalizer is any function", "julia/src/builtins.c:2078 jl_f_finalizer"),
    (jl_task_state_t, :events,
     "the event loop once a program has one, untyped so that type flow finds none in a program that makes none, which then holds no code of it",
     "julia/src/jl_uv.c:557 jl_global_event_loop"),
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
    (jl_excstack_slot_t, :value,
     "Julia's exception stack holds each entry's backtrace and its exception, any value, in one buffer",
     "julia/src/julia_internal.h:1534 _jl_excstack_t"),
    (CompileStatics, :live_memories,
     "a compile records live constant Memory{T} objects of arbitrary element types T keyed by identity",
     "julia/src/julia.h:626 jl_datatype_t"),
    (CompileStatics, :whole_memories,
     "a compile records constant Memory{T} objects of arbitrary element types T whose whole buffer is emitted",
     "julia/src/julia.h:626 jl_datatype_t"),
    (WasmArrayLiteral, :owner,
     "a constant wasm array's ConstantOwner{T} wraps whichever mutable Julia object T owns that storage by identity",
     "precedent(julia: src/staticdata.c:1105 jl_queue_for_serialization_)"),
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
        local tvars = _struct_tvars(S)
        local T = Base.unwrap_unionall(S)
        # by index, one loop for every struct, as check_typed_fields reads them
        for i in 1:fieldcount(T)
            local f = fieldname(T, i)::Symbol
            _mentions_any(fieldtype(T, i), tvars) && named(S, f) == 0 &&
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
        elseif !_mentions_any(fieldtype(T, f), _struct_tvars(S))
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

# ---- no ::Any return outside a named heterogeneous return seam (dev/CHARTER.md C4, MAP K4.1) -------------------------
# check_typed_returns (L255) refuses any method declaring `::Any` (or `::Core.Any`) unless it is a `@quarantine` method
# listed in `HETEROGENEOUS_RETURNS` below; `@parity` methods may never declare `::Any`.

"""
    HETEROGENEOUS_RETURNS

Every `@quarantine` method in `src/julia` or `src/patch` that genuinely returns an arbitrary Julia value (`::Any`),
each `(relpath, call_name, first_param_name, reason, pin)`. Checked exactly when the package loads by
`check_typed_returns` (`construction_check(::Val{:check_typed_returns})`): any unlisted `::Any` return, any `@parity`
method declaring `::Any`, and any stale, duplicate, unreasoned, or unpinned row refuses the load (D20).
"""
@quarantine pin"julia/src/julia-syntax.scm:1175 expand-function-def-" "the exact table of @quarantine methods that genuinely return arbitrary Julia values (Any), enforced at package load by check_typed_returns so no unlisted ::Any return bypasses K4.1 (precedent(typescript: noImplicitAny with an explicit unknown at the boundary))" Core.String const HETEROGENEOUS_RETURNS::Tuple{Vararg{Tuple{String,String,String,String,String}}} = (
    ("julia/classes.jl", "image_field", "v",
     "reads a field of a constant of any type, as getfield does",
     "julia/src/staticdata.c:2937 jl_set_precompile_field_replace"),
    ("julia/construction.jl", "_binding", "code",
     "resolves a lowered operand to the binding value (module, function, type, or constant) it names",
     "julia/Compiler/src/abstractinterpretation.jl:3736 abstract_eval_globalref"),
    ("julia/late.jl", "_late_get", "c",
     "reads one generic late cell whose stored value may have any Julia type T",
     "pkg/front_end/lib/src/kernel/late_lowering.dart:22 createGetterWithInitializer"),
    ("julia/nir.jl", "nir_callee", "node",
     "extracts the runtime callee value (function, callable struct, type, or constant) of a NIR call",
     "precedent(julia: Compiler/src/abstractinterpretation.jl:3736 abstract_eval_globalref)"),
    ("julia/show.jl", "_jt_julia", "f",
     "invokelatest bridge calling arbitrary host Julia reflection functions returning any value",
     "precedent(julia: base/reflection.jl:1289 invokelatest_gr)"),
    ("julia/wasm_interpreter.jl", "field_at", "x",
     "answers a field of a value of any type, as the builtin getfield it stands for",
     "julia/src/codegen.cpp:4064 emit_builtin_call"),
    ("julia/wasm_interpreter.jl", "invoke_within", "f",
     "it answers what the method the signature names does, each call's inferred type the method's own",
     "julia/src/builtins.c:1606 jl_f_invoke"),
    ("julia/wasm_interpreter.jl", "type_of_one", "head",
     "it answers what the type is applied to, which for a Union of one parameter is that parameter, a type or a type variable",
     "julia/src/jltypes.c:1475 jl_apply_type1"),
    ("julia/wasm_interpreter.jl", "type_of_two", "head",
     "it answers what the type is applied to, a type or a Vararg",
     "julia/src/jltypes.c:1480 jl_apply_type2"),
    ("julia/wasm_interpreter.jl", "property_at", "x",
     "answers a property of a value of any type, as the getproperty it stands for",
     "julia/base/Base_compiler.jl:54 getproperty"),
    ("julia/wasm_interpreter.jl", "set_property_at", "x",
     "answers what the setproperty! it stands for answers, a value of any type",
     "julia/base/Base_compiler.jl:55 setproperty!"),
    ("julia/wasm_interpreter.jl", "ordered_field", "x",
     "answers a field of a value of any type, as the builtin getfield it stands for",
     "julia/src/builtins.c:1023 jl_f_getfield"),
    ("julia/wasm_interpreter.jl", "checked_field", "x",
     "answers a field of a value of any type, as the builtin getfield it stands for",
     "julia/src/builtins.c:1023 jl_f_getfield"),
    ("julia/wasm_interpreter.jl", "load_field", "x",
     "reads a field of any type for an exchange of it",
     "julia/src/datatype.c:1808 jl_get_nth_field"),
    ("julia/wasm_interpreter.jl", "swap_field", "x",
     "answers the value a field held, of its type",
     "julia/src/builtins.c:1081 jl_f_swapfield"),
    ("julia/wasm_interpreter.jl", "replace_field", "x",
     "answers the named tuple of what a field held, its type the field's",
     "julia/src/builtins.c:1119 jl_f_replacefield"),
    ("julia/wasm_interpreter.jl", "modify_field", "x",
     "answers the pair of values an operation changed, their type the field's",
     "julia/src/builtins.c:1100 jl_f_modifyfield"),
    ("julia/wasm_interpreter.jl", "swap_element", "r",
     "answers the value an element held, of its type",
     "julia/src/builtins.c:1858 jl_f_memoryrefswap"),
    ("julia/wasm_interpreter.jl", "replace_element", "r",
     "answers the named tuple of what an element held, its type the element's",
     "julia/src/builtins.c:1908 jl_f_memoryrefreplace"),
    ("julia/wasm_interpreter.jl", "modify_element", "r",
     "answers the pair of values an operation changed, their type the element's",
     "julia/src/builtins.c:1883 jl_f_memoryrefmodify"),
    ("julia/apply_iterate.jl", "apply_segments", "s",
     "answers what the function a splat calls answers",
     "julia/src/builtins.c:661 jl_f__apply_iterate"),
    ("patch/logging.jl", "Base.CoreLogging.handle_message_nothrow", "logger",
     "the value a logger's own handle_message answers, which no caller reads",
     "precedent(julia: base/logging/logging.jl:431 handle_message_nothrow)"),
    ("patch/env.jl", "Base.access_env", "onError",
     "returns what the program's own function returns where the variable is not set",
     "julia/base/env.jl:179 getindex"),
    ("julia/entry.jl", "entry::ShowErrors{F}", "args",
     "answers what the program's own function answers",
     "julia/base/client.jl:116 display_error"),
    (VERSION < v"1.13-" ? () : (("patch/runtime_internals.jl", "Base.wait", "",
     "answers the value the task is woken with",
     "julia/base/task.jl:1222 wait"),))...,
    ("patch/multimedia.jl", "Base.istextmime", "m",
     "returns what the MIME type's own method returns, which Base declares no type of",
     "julia/base/multimedia.jl:196 istextmime"),
    ("patch/multimedia.jl", "Base.displayable", "d",
     "returns what the program's own displayable method returns",
     "julia/base/multimedia.jl:239 displayable"),
    ("patch/multimedia.jl", "Base.display", "m",
     "returns what the program's own display method returns",
     "julia/base/multimedia.jl:229 display"),
    ("patch/multimedia.jl", "Base.display", "d",
     "returns what the program's own display method returns",
     "julia/base/multimedia.jl:228 display"),
    ("patch/multimedia.jl", "Base.show", "io",
     "returns what the program's own show method returns",
     "julia/base/multimedia.jl:123 show"),
    ("patch/multimedia.jl", "Base.repr", "m",
     "returns the text or bytes of a MIME type, or the value itself where it is one",
     "julia/base/multimedia.jl:160 repr"),
    ("patch/show_errors.jl", "Base.show", "io",
     "answers what the writer it ends in answers",
     "julia/base/show.jl:41 show"),
    ("patch/show_errors.jl", "Base.show_delim_array", "io",
     "answers what the writer it ends in answers",
     "julia/base/show.jl:1438 show_delim_array"),
    ("patch/show_errors.jl", "Base.show_function", "io",
     "answers what the writer it ends in answers",
     "julia/base/show.jl:537 show_function"),
    ("julia/apply_iterate.jl", "as_segment", "kind",
     "answers the segment it is given, of any type",
     "julia/Compiler/src/ssair/inlining.jl:691 rewrite_apply_exprargs!"),
    ("julia/apply_iterate.jl", "apply_listed", "layout",
     "returns what the function called with the splat's values returns",
     "julia/src/builtins.c:661 jl_f__apply_iterate"),
    ("julia/apply_iterate.jl", "apply_open", "kinds",
     "answers what the function a splat calls answers",
     "julia/src/builtins.c:661 jl_f__apply_iterate"),
    ("julia/apply_iterate.jl", "static_parameter", "at",
     "a static parameter of a method is any type, or any value a type may have as a parameter",
     "julia/src/builtins.c:2087 jl_f__compute_sparams"),
    ("julia/runtime/broadcast.jl", "Base.Broadcast._broadcast_getindex", "t",
     "a tuple's element, of any type",
     "julia/base/tuple.jl:33 getindex"),
    ("julia/runtime/broadcast.jl", "open_broadcasted", "f",
     "answers what broadcasted answers, by the style of its arguments",
     "julia/base/broadcast.jl:1336 broadcasted"),
    ("julia/runtime/broadcast.jl", "sized_broadcasted", "f",
     "answers what broadcasted answers, by the style of its arguments",
     "julia/base/broadcast.jl:1336 broadcasted"),
    ("julia/apply_iterate.jl", "sized_call", "at",
     "answers what the function it calls answers",
     "julia/src/gf.c:4207 jl_apply_generic"),
    ("julia/apply_iterate.jl", "apply_args", "s",
     "answers what the function a splat calls answers",
     "julia/src/gf.c:4207 jl_apply_generic"),
    ("julia/apply_iterate.jl", "enter_varargs", "s",
     "answers what the varargs method entered answers",
     "julia/src/gf.c:3586 jl_fptr_args"),
    ("patch/ntuple.jl", "Base.getindex", "t",
     "answers a tuple; inferred Any over an open tuple, as Base's method is",
     "julia/base/tuple.jl:36 getindex"),
    ("patch/reduce.jl", "Base.mapfoldl_impl", "f",
     "answers what the program's own reducing function answers",
     "julia/base/reduce.jl:34 mapfoldl_impl"),
    ("patch/reduce.jl", "Base._foldl_impl", "op",
     "answers what the program's own reducing function answers",
     "julia/base/reduce.jl:59 _foldl_impl"),
    ("julia/wasm_interpreter.jl", "Core.Compiler.builtin_tfunction", "interp",
     "answers a builtin's result in Julia's inference lattice, a type or a constant or partial value, whose elements share no supertype but Any",
     "julia/Compiler/src/tfuncs.jl:2759 builtin_tfunction"),
    ("julia/type_flow.jl", "flow_rhs", "st",
     "reads a statement of a CodeInfo, which may be an expression, an IR node or any literal value",
     "precedent(julia: base/expr.jl:38 isexpr)"),
    ("julia/wasm_array.jl", "wasm_memory_data_root", "m",
     "returns the GC root object owning a Memory's backing storage, which may be any Julia object",
     "julia/src/cgutils.cpp:3371 emit_genericmemoryowner"),
    ("julia/runtime/bindings.jl", "jl_bpart_get_restriction_value", "p",
     "reads a binding partition's stored value, which may be any Julia value",
     "julia/src/module.c:1015 jl_bpart_get_restriction_value"),
    ("julia/runtime/iddict.jl", "jl_eqtable_get", "h",
     "looks up a value (or caller's default) in an untyped IdDict backing Memory{Any}",
     "julia/src/iddict.c:155 jl_eqtable_get"),
    ("julia/runtime/iddict.jl", "jl_eqtable_pop", "h",
     "pops and returns a value (or caller's default) from an untyped IdDict backing Memory{Any}",
     "julia/src/iddict.c:168 jl_eqtable_pop"),
    ("julia/runtime/jltypes.jl", "jl_type_unionall", "v",
     "mirrors Julia's C runtime jl_type_unionall, returning body unchanged when it is not a Type or wrapped UnionAll",
     "julia/src/jltypes.c:907 jl_type_unionall"),
    ("julia/runtime/rtutils.jl", "jl_excstack_exception", "s",
     "reads the thrown exception object (any Julia value) from an exception stack slot",
     "julia/src/julia_internal.h:1549 jl_excstack_exception"),
    ("julia/runtime/rtutils.jl", "jl_excstack_bt_data", "",
     "reads the backtrace object stored below the exception on the untyped exception stack",
     "julia/src/julia_internal.h:1558 jl_excstack_bt_data"),
    ("julia/runtime/rtutils.jl", "jl_escaped_bt_data", "",
     "reads the backtrace object of the exception that left an export, or nothing",
     "julia/src/julia_internal.h:1558 jl_excstack_bt_data"),
    ("julia/runtime/gc.jl", "host_weak_ref_get", "ref", "the object of a weak reference, of any type",
     "sdk/lib/_internal/wasm/standalone/embedder.dart:168 weakRefGet"),
    ("julia/runtime/gc.jl", "host_expando_get", "table", "what the host's table keeps for an object, of any type",
     "sdk/lib/_internal/wasm/standalone/embedder.dart:178 expandoGet"),
    ("julia/runtime/gc.jl", "jl_weakref_set!", "w",
     "a write answers the object written, of any type",
     "julia/src/gc-stock.c:360 jl_gc_new_weakref_th"),
    ("julia/runtime/gc.jl", "jl_weakref_value", "w", "the object of a weak reference, of any type",
     "julia/base/boot.jl:504 WeakRef"),
    (VERSION < v"1.13-" ? (("patch/meta.jl", "Base.JuliaSyntax._internal_node_to_Expr", "source", "a program's text is an Expr, a literal of any type, a Symbol or a QuoteNode, as JuliaSyntax's own answers",
     "julia/base/meta.jl:195 _parse_string"),) : ())...,
    ("patch/gcutils.jl", "Base.getproperty", "w", "a WeakRef's value is an object of any type",
     "julia/base/boot.jl:504 WeakRef"),
    ("patch/gcutils.jl", "Base.setproperty!", "w", "the object a WeakRef is turned to, of any type, as Base's setproperty! answers",
     "julia/base/boot.jl:504 WeakRef"),
    ("julia/runtime/task.jl", "jl_f_current_scope", "",
     "answers the task's scope, a ScopedValues.Scope or nothing, or any value a program's own @with-like region gives",
     "julia/src/builtins.c:619 jl_f_current_scope"),
    ("julia/runtime/task.jl", "jl_enter_scope", "scope",
     "answers the task's scope before the region, of any type a region's scope may be",
     "julia/src/builtins.c:619 jl_f_current_scope"),
    ("julia/runtime/rtutils.jl", "jl_current_exception", "",
     "returns the current task's thrown exception object (any Julia value) or nothing",
     "julia/src/jlapi.c:193 jl_current_exception"),
    ("julia/runtime/rtutils.jl", "jl_rethrow", "",
     "returns the current task's thrown exception object (any Julia value) for the caller's throw instruction",
     "julia/src/task.c:801 jl_rethrow"),
    ("julia/runtime/rtutils.jl", "jl_rethrow_other", "e",
     "stores and returns the replacement exception object (any Julia value) for the caller's throw instruction",
     "julia/src/task.c:810 jl_rethrow_other"),
    ("patch/iddict.jl", "Base.get", "d",
     "overlay for Base.get(::IdDict, key, default) returning either the stored V or caller's default of arbitrary type",
     "julia/base/iddict.jl:91 get"),
    ("patch/iddict.jl", "Base.pop!", "d",
     "overlay for Base.pop!(::IdDict, key, default) returning either the popped V or caller's default of arbitrary type",
     "julia/base/iddict.jl:102 pop!"),
    ("patch/iddict.jl", "Base.get", "default",
     "overlay for Base.get(default::Callable, ::IdDict, key) returning either the stored V or default() of arbitrary type",
     "julia/base/iddict.jl:159 get"),
    (VERSION < v"1.14-" ? () : (("patch/reduce.jl", "Base.reduce_empty_iter", "op",
     "what a reduction of nothing answers is the operator's own value for the element type, of any type",
     "julia/base/reduce.jl:374 reduce_empty_iter"),))...,
    ("patch/reduce.jl", "Base.mapreduce_empty_iter", "f",
     "returns the empty-collection identity value computed by reduce_empty_iter for arbitrary f, op, and iterator element type",
     "julia/base/reduce.jl:370 mapreduce_empty_iter"),
    ("patch/reduce.jl", "Base.mapreduce_empty", "f",
     "returns the empty-collection identity value computed by reduce_empty for arbitrary op and element type T",
     "julia/base/reduce.jl:362 mapreduce_empty"),
    ("patch/show_errors.jl", "_with_output_color", "f",
     "forwards the return value of arbitrary callback f(IOContext(buf, io), args...) as Base.with_output_color does",
     "julia/base/util.jl:73 with_output_color"),
    ("patch/show_errors.jl", "Base.with_output_color", "f",
     "forwards the return value of arbitrary callback f(IOContext(buf, io), args...) as Base.with_output_color does",
     "julia/base/util.jl:73 with_output_color"),
    ("patch/show_errors.jl", "Core.kwcall", "kwargs",
     "forwards the return value of arbitrary callback f(IOContext(buf, io), args...) for keyword calls to Base.with_output_color",
     "julia/base/util.jl:73 with_output_color"),
    ("patch/show_errors.jl", "_peel_nothing_missing", "T",
     "returns the peeled type from an arbitrary IOContext :typeinfo value",
     "julia/base/show.jl:1282 nonnothing_nonmissing_typeinfo"),
    (VERSION < v"1.14-" ? () : (("julia/wasm_interpreter.jl", "with_names", "x",
     "a statement or an operand of Julia's optimized code, or a constant one holds, a value of any type",
     "julia/src/codegen.cpp:3247 emit_globalref"),))...,
    # Julia 1.14's answers a Type
    (VERSION < v"1.14-" ? (("patch/show_errors.jl", "Base.nonnothing_nonmissing_typeinfo", "io",
     "returns the peeled :typeinfo value from IOContext as Base.nonnothing_nonmissing_typeinfo does",
     "julia/base/show.jl:1282 nonnothing_nonmissing_typeinfo"),) : ())...,
)
