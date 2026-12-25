# The constructs dart2wasm/lib/translator.dart reaches that Julia has no counterpart for, the sibling of the Kernel
# table's NoCounterpart rows (src/julia/kernel.jl) for constructs that are no Kernel node. Each is a type no value
# inhabits, so a definition of src/translator.jl taking one cannot be called (D6), and each has one row of
# TRANSLATOR_NO_COUNTERPART naming what Julia does instead, the one source of that text (D5), which
# translator_no_counterpart_rejection reads. A class of translator.dart's that Julia never makes (NodeCounter,
# PartialInstantiator, the closure generators, SingleClosureTarget) is its own row's type, its struct (in
# src/translator.jl, a port, which holds @parity definitions alone) holding `_never::Union{}`; the others are dart
# inputs, each a struct below.

"""
    ConstructorPartReference

A reference to a part of a dart generative constructor: its initializer or its body function
(dart2wasm/lib/reference_extensions.dart:102 isConstructorBodyReference), which dart compiles apart from its
allocator and weighs for inlining (translator.dart:2284 _shouldInlineConstructorCall). No value of it exists
(its one field has type `Union{}`, the type of no value), so a definition taking one cannot be called;
TRANSLATOR_NO_COUNTERPART's ConstructorPartReference row says why.
"""
@quarantine pin"pkg/dart2wasm/lib/translator.dart:96 Translator" "dart weighs a reference to a constructor's initializer or body for inlining (pkg/dart2wasm/lib/translator.dart:2284 Translator._shouldInlineConstructorCall); Julia differs: a type of no value stands for it, Union{} being refused as a parameter's type" Core.Union struct ConstructorPartReference
    _never::Union{}
    # Julia writes no default constructor for a field of type Union{}; this one makes no value
    ConstructorPartReference(args...) = translator_no_counterpart_rejection("ConstructorPartReference", "src/julia/translator_no_counterpart.jl ConstructorPartReference", "ConstructorPartReference")
end

"""
    DeferredLoad

A deferred split's loading map: a load id, the modules it loads (dart2wasm/lib/modules.dart:245
DeferredModuleLoadingMap) and the getters dart patches to return them (translator.dart:649
_patchLoadingMapGetter, :748 _patchLoadingMapNamesGetter). No value of it exists (its one field has type
`Union{}`, the type of no value), so a definition taking one cannot be called; TRANSLATOR_NO_COUNTERPART's
DeferredLoad row says why.
"""
@quarantine pin"pkg/dart2wasm/lib/translator.dart:96 Translator" "dart's deferred loading reads its loading map (pkg/dart2wasm/lib/translator.dart:442 Translator.modulesForLoadId); Julia differs: a type of no value stands for it, Union{} being refused as a parameter's type" Core.Union struct DeferredLoad
    _never::Union{}
    # Julia writes no default constructor for a field of type Union{}; this one makes no value
    DeferredLoad(args...) = translator_no_counterpart_rejection("DeferredLoad", "src/julia/translator_no_counterpart.jl DeferredLoad", "DeferredLoad")
end

"""
    InternalizedJSString

A string dart imports from the JS runtime as a global (translator.dart:2487 getInternalizedStringGlobal), for
a string constant outside standalone mode (constants.dart:895) and the loading map's names. No value of it
exists (its one field has type `Union{}`, the type of no value), so a definition taking one cannot be called;
TRANSLATOR_NO_COUNTERPART's InternalizedJSString row says why.
"""
@quarantine pin"pkg/dart2wasm/lib/translator.dart:96 Translator" "dart imports a string constant from the JS runtime as a global (pkg/dart2wasm/lib/translator.dart:2487 Translator.getInternalizedStringGlobal); Julia differs: a type of no value stands for it, Union{} being refused as a parameter's type" Core.Union struct InternalizedJSString
    _never::Union{}
    # Julia writes no default constructor for a field of type Union{}; this one makes no value
    InternalizedJSString(args...) = translator_no_counterpart_rejection("InternalizedJSString", "src/julia/translator_no_counterpart.jl InternalizedJSString", "InternalizedJSString")
end

"""
    DartFfiMemory

A module's use of dart:ffi's linear memory, which dart imports as `ffi.memory` (translator.dart:214
ffiMemory). No value of it exists (its one field has type `Union{}`, the type of no value), so a definition
taking one cannot be called; TRANSLATOR_NO_COUNTERPART's DartFfiMemory row says why.
"""
@quarantine pin"pkg/dart2wasm/lib/translator.dart:96 Translator" "dart imports dart:ffi's memory into a module that uses it (pkg/dart2wasm/lib/translator.dart:214 Translator.ffiMemory); Julia differs: a type of no value stands for it, Union{} being refused as a parameter's type" Core.Union struct DartFfiMemory
    _never::Union{}
    # Julia writes no default constructor for a field of type Union{}; this one makes no value
    DartFfiMemory(args...) = translator_no_counterpart_rejection("DartFfiMemory", "src/julia/translator_no_counterpart.jl DartFfiMemory", "DartFfiMemory")
end

"""
    ExternalMemoryGetter

A top-level external getter dart:_wasm's `wasm:memory-type` pragma declares a wasm memory
(translator.dart:2575 findMemory, its limits MemoryLimits.readAnnotation). No value of it exists (its one
field has type `Union{}`, the type of no value), so a definition taking one cannot be called;
TRANSLATOR_NO_COUNTERPART's ExternalMemoryGetter row says why.
"""
@quarantine pin"pkg/dart2wasm/lib/translator.dart:96 Translator" "dart reads a wasm memory from an external getter's pragma (pkg/dart2wasm/lib/translator.dart:2587 Translator._findMemoryForMainModule); Julia differs: a type of no value stands for it, Union{} being refused as a parameter's type" Core.Union struct ExternalMemoryGetter
    _never::Union{}
    # Julia writes no default constructor for a field of type Union{}; this one makes no value
    ExternalMemoryGetter(args...) = translator_no_counterpart_rejection("ExternalMemoryGetter", "src/julia/translator_no_counterpart.jl ExternalMemoryGetter", "ExternalMemoryGetter")
end

"""
    TypeFlowMetadata

An entry of dart's type flow analysis metadata (vm/lib/metadata/inferred_type.dart:11 InferredType, read from inferredTypeMetadata): a concrete class and a nullability TFA proved for a node, which translator.dart:2148 _filterInferredType narrows a declared type by. No value of it exists (its one field has type `Union{}`, the type of no value), so a definition
taking one cannot be called; TRANSLATOR_NO_COUNTERPART's TypeFlowMetadata row says why.
"""
@quarantine pin"pkg/dart2wasm/lib/translator.dart:96 Translator" "dart narrows a declared type by its type flow analysis' metadata (pkg/dart2wasm/lib/translator.dart:2148 Translator._filterInferredType); Julia differs: a type of no value stands for it, Union{} being refused as a parameter's type" Core.Union struct TypeFlowMetadata
    _never::Union{}
    # Julia writes no default constructor for a field of type Union{}; this one makes no value
    TypeFlowMetadata(args...) = translator_no_counterpart_rejection("TypeFlowMetadata", "src/julia/translator_no_counterpart.jl TypeFlowMetadata", "TypeFlowMetadata")
end

"""
    DartListBase

A dart:_list WasmListBase on the stack (sdk/lib/_internal/wasm/common/list.dart WasmListBase), whose `_data`
array and `_length` translator.dart:2462 indexList, :2472 getListLength and :2479 getListBaseArray read. No
value of it exists (its one field has type `Union{}`, the type of no value), so a definition taking one cannot
be called; TRANSLATOR_NO_COUNTERPART's DartListBase row says why.
"""
@quarantine pin"pkg/dart2wasm/lib/translator.dart:96 Translator" "dart reads a WasmListBase's fields on the stack (pkg/dart2wasm/lib/translator.dart:2479 Translator.getListBaseArray); Julia differs: a type of no value stands for it, Union{} being refused as a parameter's type" Core.Union struct DartListBase
    _never::Union{}
    # Julia writes no default constructor for a field of type Union{}; this one makes no value
    DartListBase(args...) = translator_no_counterpart_rejection("DartListBase", "src/julia/translator_no_counterpart.jl DartListBase", "DartListBase")
end

"""
    TRANSLATOR_NO_COUNTERPART

`(dart file, name) => (type, why)`: a construct translator.dart reaches that Julia has no counterpart for, the
type no value inhabits that stands for it, by its spelling in WasmTarget (a class of translator.dart's own,
`Dart2Wasm.<name>`, its struct holding `_never::Union{}`, the ports loading after this file; or a struct above),
and why, naming what Julia does instead at its file. The sibling of the
Kernel table's NoCounterpart rows (src/julia/kernel.jl KERNEL_TYPES) for constructs that are no Kernel node:
each definition only the construct reaches takes its type, so no call of it can be written, and rejects
through translator_no_counterpart_rejection, which reads the row, the one source of the reason.
"""
@quarantine pin"pkg/dart2wasm/lib/translator.dart:96 Translator" "dart's translator reaches constructs Julia has no counterpart for, its inliner's node count, deferred loading, dart:ffi, TFA's metadata, a closure object's code; each row names what Julia does instead (pkg/dart2wasm/lib/translator.dart:96 Translator); Julia differs: a type of no value stands for each, so the definitions only it reaches cannot be called" Base.Pair const TRANSLATOR_NO_COUNTERPART::Tuple{Vararg{Pair{Tuple{String,String},Tuple{String,String}}}} = (
    ("dart2wasm/lib/translator.dart", "NodeCounter") => ("Dart2Wasm.NodeCounter", "no counterpart: dart's node count of a body for its inlining decision; Julia's own inliner decides what is inlined before the closed world reaches WasmTarget (julia/Compiler/src/ssair/inlining.jl:73 ssa_inlining_pass!, each callee weighed by julia/Compiler/src/optimize.jl:1448 inline_cost against inline_cost_threshold), so no body is counted, and a call left in the NIR is one Julia chose not to inline"),
    ("dart2wasm/lib/reference_extensions.dart", "ConstructorPartReference") => ("ConstructorPartReference", "no counterpart: dart compiles a generative constructor as an allocator, an initializer and a body function and weighs the latter two for inlining; a Julia constructor is one method, its allocation the builtin new (NirNew), inlined or not by Julia's own inliner (julia/Compiler/src/ssair/inlining.jl:73 ssa_inlining_pass!)"),
    ("dart2wasm/lib/modules.dart", "DeferredLoad") => ("DeferredLoad", "no counterpart: deferred loading is out of scope (dev/PARITY_MASTER.md): Julia has no deferred import, a closed world is one main module, so no loading map, load id or patched getter exists"),
    ("dart2wasm/lib/translator.dart", "InternalizedJSString") => ("InternalizedJSString", "no counterpart: a String constant is its UTF-8 bytes in both builds, a host string made only at the interop boundary (constants.jl visitStringConstant), and deferred loading's names are out of scope (dev/PARITY_MASTER.md), so no string is internalized"),
    ("sdk/lib/ffi/ffi.dart", "DartFfiMemory") => ("DartFfiMemory", "no counterpart: Julia has no dart:ffi; a foreign call is ccall, a quarantined host import (src/julia/runtime/rtutils.jl nir_foreign_import), and a Julia pointer reads no wasm linear memory"),
    ("sdk/lib/_wasm/memory.dart", "ExternalMemoryGetter") => ("ExternalMemoryGetter", "no counterpart: a Julia binding declares no pragma, a method's declarations being its source's @inline and @noinline (src/util.jl get_pragma), so no member names a wasm memory and its limits"),
    ("vm/lib/metadata/inferred_type.dart", "TypeFlowMetadata") => ("TypeFlowMetadata", "no counterpart: Julia's inference types the closed world itself, a parameter's type the one its MethodInstance is specialized on (_inferredTypeOfParameterVariable), a return value's its CodeInstance's rettype (_inferredTypeOfReturnValue), a local's its SSA statement's type (nir_value_type), and a field's its declared type, which Julia's inference never narrows (typeOfField), so no metadata is read and no inferred type is filtered"),
    ("sdk/lib/_internal/wasm/common/list.dart", "DartListBase") => ("DartListBase", "no counterpart: dart:_list's WasmListBase is Julia's Array{T,1}, one class per element type laid out by its own fields over its Memory (src/julia/classes.jl _memory_instance_fields), its indexing and length Base's methods compiled as they are; dart2wasm at the pin calls indexList and getListLength nowhere and getListBaseArray only from the Function.apply intrinsic (intrinsics.dart:3381), which no Julia call is"),
    ("dart2wasm/lib/translator.dart", "PartialInstantiator") => ("Dart2Wasm.PartialInstantiator", "no counterpart: a partial instantiation's forwarders; Julia instantiates no generic function value, a specialization being a MethodInstance (the Kernel table's InstantiationConstant row)"),
    ("dart2wasm/lib/translator.dart", "_ClosureTrampolineGenerator") => ("Dart2Wasm._ClosureTrampolineGenerator", "no counterpart: a closure object's code; a Julia closure is an instance of its own struct type (Julia lowering's closure conversion: its captures the struct's fields) and every call of one Julia's inference resolved to an invoke of its method (src/closures.jl), and a Julia function is already a value, the singleton instance of its type, so no closure object, tear-off, trampoline or vtable entry is made"),
    ("dart2wasm/lib/translator.dart", "_ClosureDynamicEntryGenerator") => ("Dart2Wasm._ClosureDynamicEntryGenerator", "no counterpart: a closure's dynamic call entry, which dart makes only where the program calls Function.apply with named arguments (translator.dart:1550 closureLayouter.usesFunctionApplyWithNamedArguments). Julia's counterpart, a call of a value whose type only run time knows, keyword (Core.kwcall) or positional, is resolved to its methods by the program's type flow, and Julia's trim verifier refuses any left (D61), so no program WasmTarget compiles reaches it (test/src/closure_dynamic_call.jl); every closure call it compiles is an invoke of its method (src/closures.jl)"),
    ("dart2wasm/lib/translator.dart", "_ClosureArgumentsToVtableEntryDispatcherGenerator") => ("Dart2Wasm._ClosureArgumentsToVtableEntryDispatcherGenerator", "no counterpart: dead at the pin: dart2wasm at 898a1e4b never calls dart2wasm/lib/translator.dart:1330 Translator.getClosureArgumentsDispatcher, whose body (its line 1353) is the one place this generator is constructed, so no program reaches it; the dynamic closure calls dart does make read the context through closureBaseStruct at FieldIndex.closureContext (in dart2wasm/lib/dynamic_dispatchers.dart:687 generateDynamicClosureCallViaPositionalArgs, at its line 727), ported as src/dynamic_dispatchers.jl generate_dynamic_closure_call_via_positional_args"),
    ("dart2wasm/lib/translator.dart", "SingleClosureTarget") => ("Dart2Wasm.SingleClosureTarget", "no counterpart: TFA's direct closure call's target; Julia's inference resolved each call of a closure to an invoke of its method (singleTarget), so none is made"),
)

"""
    translator_no_counterpart_rejection(name, anchor, at)

The rejection of a definition of translator.dart's that only the construct `name` of TRANSLATOR_NO_COUNTERPART
reaches: its parameter of the row's type has no value, so reaching it is WasmTarget's own defect, an Internal
at the definition's `anchor`, naming the row and its reason, the one source of that text.
"""
@quarantine pin"pkg/dart2wasm/lib/code_generator.dart:138 AstCodeGenerator.unimplemented" "a definition only a construct Julia has no counterpart for reaches rejects naming it, as dart reports a construct it has no code for at the construct (pkg/dart2wasm/lib/code_generator.dart:138 AstCodeGenerator.unimplemented); Julia differs: the construct's row holds why, the one source of that text" Base.findall function translator_no_counterpart_rejection(name::String, anchor::String, at::String)::Union{}
    local rows = findall(p -> p.first[2] == name, TRANSLATOR_NO_COUNTERPART)
    length(rows) == 1 || reject!(Internal("src/translator.jl translator_no_counterpart_rejection: $(length(rows)) rows for $name, where one is its"), at)
    reject!(Internal("$anchor: the translator's $name row, $(TRANSLATOR_NO_COUNTERPART[only(rows)].second[2])"), at)
end

