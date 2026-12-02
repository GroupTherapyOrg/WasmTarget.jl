# KERNEL_TYPES' sibling for src/code_generator.jl: what pkg/dart2wasm/lib/code_generator.dart reaches that is no
# Kernel node and that Julia has no counterpart for. A file of src/ outside src/julia carries only @parity, so the
# table and its reader stand here, beside the Kernel table (src/julia/kernel.jl) whose form they share.

"""
    CODE_GENERATOR_NO_COUNTERPART

`(library, name) => (counterpart, why)`, KERNEL_TYPES' form, for what code_generator.dart reaches that is no Kernel
node and that Julia has no counterpart for: a construct dart2wasm names (a member's checked entry, a type argument
held at run time, an external member, a cast of a dart:_wasm reference), or one of code_generator.dart's own
classes. `why` names what Julia does instead, the one source of that text (D5), read by
code_generator_no_counterpart_rejection. The counterpart is the type of no value a definition takes so that no call
of it can be written: `NoCounterpart` (src/julia/kernel.jl) for a construct, its parameter's type; for a class, the
class's own struct, one of no value because a field's type is `Union{}` (its distinguishing dart field: dart's
`member` of a constructor's generator, the `caseMap` of a jump table), so every method taking the class can never be
called. Julia's own answer that the struct has no value is the layout's: has_concrete_subtype is clear for a struct
with a field of a type that has no concrete subtype (julia/src/datatype.c:688), the flag inference reads
(julia/Compiler/src/typeutils.jl:97).
"""
@quarantine pin"pkg/dart2wasm/lib/code_generator.dart:138 AstCodeGenerator.unimplemented" "dart reports a construct it has no code for at the construct (pkg/dart2wasm/lib/code_generator.dart:138 AstCodeGenerator.unimplemented); Julia differs: a construct of code_generator.dart's that Julia has no counterpart for has one row naming why and a type of no value, so a definition only it reaches cannot be called" Base.Pair const CODE_GENERATOR_NO_COUNTERPART = (
    # constructs dart2wasm names, each a parameter's NoCounterpart
    ("dart2wasm/lib/translator.dart", "Translator.needToCheckTypesFor") => ("NoCounterpart", "no counterpart: Julia's dispatch proves every argument's type before a method runs (julia/src/gf.c:4207 jl_apply_generic), so a Julia method checks no covariant parameter and has one entry, the normal one: Translator.needToCheckTypesFor is false for every MethodInstance, and no checked, unchecked or shared-body entry is made"),
    ("dart2wasm/lib/code_generator.dart", "AstCodeGenerator.typeLocals") => ("NoCounterpart", "no counterpart: a Julia method takes no type argument at run time: its static parameters are its MethodInstance's sparam_vals (julia/src/gf.c:277), constants Julia's optimizer substitutes for Expr(:static_parameter) (julia/Compiler/src/ssair/inlining.jl:1788), their bounds checked by dispatch; one left free is rejected before code by src/julia/nir.jl, Unquarantined"),
    ("kernel/lib/ast.dart", "Member.isExternal") => ("NoCounterpart", "no counterpart: every Julia method WasmTarget compiles has the body Julia inferred, its CodeInstance; a foreign function is a foreigncall in a body (julia/src/ccall.cpp:1419 emit_ccall), which WasmTarget imports or refuses at its foreign-call gap (nir_foreign_import), and an intrinsified method's call is its caller's (nir_intrinsified)"),
    ("sdk/lib/_wasm/wasm_types.dart", "WasmAnyRef") => ("NoCounterpart", "no counterpart: dart:_wasm's reference classes are dart's runtime's and no Julia value is one, every value's type being a Julia DataType read from its header (julia/src/julia.h:971 jl_to_typeof), so no call is WasmAnyRef.toObject (intrinsics.dart:704) or WasmFunction.fromFuncRef (intrinsics.dart:2013), the two casts that throw a wasm reference error"),
    ("dart2wasm/lib/code_generator.dart", "ConstructorCodeGeneratorBase") => ("NoCounterpart", "no counterpart: a Julia constructor is an ordinary method of its type (julia/src/julia-syntax.scm:875 ctor-def), compiled as a member by SynchronousProcedureCodeGenerator, its allocation the :new its new() lowers to (julia/src/julia-syntax.scm:797 new-call), so dart's Constructor member, and a constructor's type parameters held at run time, have none"),
    # code_generator.dart's own classes, each struct one of no value
    ("dart2wasm/lib/code_generator.dart", "TearOffCodeGenerator") => ("Dart2Wasm.TearOffCodeGenerator", "no counterpart: a Julia function is already a value, the singleton instance of its type (julia/src/datatype.c:351 jl_maybe_allocate_singleton_instance), so no closure is made to tear a method off"),
    ("dart2wasm/lib/code_generator.dart", "DynamicForwarderCodeGenerator") => ("Dart2Wasm.DynamicForwarderCodeGenerator", "no counterpart: a dynamic call's forwarder, and Julia's trim verifier refuses every call it cannot resolve statically (julia/Compiler/src/verifytrim.jl:361 verify_typeinf_trim), so no call is dynamic"),
    ("dart2wasm/lib/code_generator.dart", "InvocationCreationStubGenerator") => ("Dart2Wasm.InvocationCreationStubGenerator", "no counterpart: an Invocation is noSuchMethod's argument, and a Julia call with no method is a MethodError (julia/src/gf.c:4207 jl_apply_generic) the trim verifier refuses (julia/Compiler/src/verifytrim.jl:361 verify_typeinf_trim), so no call makes one"),
    ("dart2wasm/lib/code_generator.dart", "ConstructorInitializerCodeGenerator") => ("Dart2Wasm.ConstructorInitializerCodeGenerator", "no counterpart: a constructor's initializer list, and a Julia constructor is an ordinary method whose fields are its new() call's arguments (julia/src/julia-syntax.scm:797 new-call), so it has none (the ConstructorCodeGeneratorBase row)"),
    ("dart2wasm/lib/code_generator.dart", "ConstructorAllocatorCodeGenerator") => ("Dart2Wasm.ConstructorAllocatorCodeGenerator", "no counterpart: a constructor's allocator, and a Julia constructor allocates in its own body, the :new its new() lowers to (julia/src/julia-syntax.scm:797 new-call), so it has none apart (the ConstructorCodeGeneratorBase row)"),
    ("dart2wasm/lib/code_generator.dart", "ConstructorBodyCodeGenerator") => ("Dart2Wasm.ConstructorBodyCodeGenerator", "no counterpart: a constructor's body apart from its allocation, and a Julia constructor is one method (julia/src/julia-syntax.scm:875 ctor-def) compiled as a member, so it has none (the ConstructorCodeGeneratorBase row)"),
    ("dart2wasm/lib/code_generator.dart", "EagerStaticFieldInitializerCodeGenerator") => ("Dart2Wasm.EagerStaticFieldInitializerCodeGenerator", "no counterpart: dart makes it only for a field its wasm:initialize-at-startup pragma marks (globals.dart:292 _initializeAtStartup), and Julia declares no pragmas: a binding takes its value when its module's toplevel runs (julia/src/toplevel.c:754 jl_toplevel_eval_flex), so DartGlobals._initializeAtStartup answers false (src/globals.jl)"),
    ("dart2wasm/lib/code_generator.dart", "SynchronousLambdaCodeGenerator") => ("Dart2Wasm.SynchronousLambdaCodeGenerator", "no counterpart: a Julia closure is a struct of its captures with a call method of its own (julia/src/julia-syntax.scm:4383 closure-convert), compiled as a member, so Closures makes no Lambda to compile in its enclosing member's context"),
    ("dart2wasm/lib/code_generator.dart", "UnreachableCodeGenerator") => ("Dart2Wasm.UnreachableCodeGenerator", "no counterpart: a Julia method is a method of its generic function (julia/src/method.c:1191 jl_method_def), enclosed by no class, so no member is a cyclic class's (class_info.dart:242 isCyclic)"),
    ("dart2wasm/lib/code_generator.dart", "BrTableInfo") => ("Dart2Wasm.BrTableInfo", "no counterpart: a switch statement's jump table over its SwitchCases (the Kernel table's SwitchCase row), and Julia's IR has no switch statement, a case test being a GotoIfNot (julia/base/boot.jl:527) the stackifier structures; LLVM forms a switch from such a compare chain only in SimplifyCFG and lowers a dense one to br_table (llvm/lib/Target/WebAssembly/WebAssemblyISelLowering.cpp:2180 LowerBR_JT), passes past Julia's IR that WasmTarget does not run, so the br_tables it emits are FixIrreducibleControlFlow's dispatch (visit_block) and MacroAssembler.emitDenseTableBranch's"),
)

"""
    code_generator_no_counterpart_rejection(key, anchor, at)

The rejection of a code_generator.dart definition only a construct Julia has no counterpart for reaches: the row
`key` of CODE_GENERATOR_NO_COUNTERPART, or of KERNEL_TYPES for a Kernel node outside ast.dart (a visitor's default
arm), whose counterpart is a type of no value. No value reaches the definition, so reaching it is WasmTarget's own
defect, an Internal at the definition's `anchor`, naming the row and its reason, the one source of that text.
"""
@quarantine pin"pkg/dart2wasm/lib/code_generator.dart:138 AstCodeGenerator.unimplemented" "dart reports a node it has no code for at the node (pkg/dart2wasm/lib/code_generator.dart:138 AstCodeGenerator.unimplemented); Julia differs: a definition only a construct Julia has no counterpart for reaches names the construct's row, the one source of why, and no value can reach it" Base.findfirst function code_generator_no_counterpart_rejection(key::Tuple{String,String}, anchor::String, at::String)::Union{}
    for (table, name) in ((CODE_GENERATOR_NO_COUNTERPART, "code generator's"), (KERNEL_TYPES, "Kernel"))
        local i = findfirst(p -> p.first == key, table)
        i === nothing && continue
        local (counterpart, why) = table[i].second
        startswith(why, "no counterpart") ||
            reject!(Internal("src/julia/code_generator_no_counterpart.jl: the $name row for $(key[2]) is $counterpart"), at)
        reject!(Internal("$anchor: the $name table's $(key[2]) row, $why"), at)
    end
    reject!(Internal("src/julia/code_generator_no_counterpart.jl: no row for $(key[1]) $(key[2])"), at)
end
