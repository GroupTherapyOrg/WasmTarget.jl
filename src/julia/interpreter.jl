# The interpreter the closed world is inferred with, WasmTarget's internal submodule
# (src/julia/wasm_interpreter.jl). Each of the submodule's definitions WasmTarget takes is declared here,
# one binding each, so the registry covers it as any src/julia definition; check_package_declared
# finds the package's definitions exactly these when WasmTarget loads.
# precedent(gpucompiler: CUDA.jl takes its interpreter, method table and cache owner from
# GPUCompiler.jl, a package of their own).

@quarantine pin"julia/src/datatype.c:54 jl_new_method_table" "the overlay method table, a method table of its own that Base.Experimental.@MethodTable makes, as Julia's runtime makes one; Julia differs: WasmTarget's overlays (src/patch) are written into it with @consistent_overlay, and the table lives in the WasmInterpreter package so it is the one table every overlay names" WasmInterpreterPackage.METHOD_TABLE const METHOD_TABLE = WasmInterpreterPackage.METHOD_TABLE

@quarantine pin"julia/src/datatype.c:54 jl_new_method_table" "the layered trim overlay method table (src/julia/trim/), active when Config.trim_patches == true so zero Base methods are mutated (D58)" WasmInterpreterPackage.TRIM_METHOD_TABLE const TRIM_METHOD_TABLE = WasmInterpreterPackage.TRIM_METHOD_TABLE

@quarantine pin"julia/src/datatype.c:54 jl_new_method_table" "the layered overlay method table of muladd rounded once (src/julia/exact/), active when Config.exact_muladd == true" WasmInterpreterPackage.EXACT_METHOD_TABLE const EXACT_METHOD_TABLE = WasmInterpreterPackage.EXACT_METHOD_TABLE

@quarantine pin"julia/Compiler/src/methodtable.jl:37 OverlayMethodTable" "which optional overlay tables a program is compiled over, from its Config" WasmInterpreterPackage.OverlayLayers const OverlayLayers = WasmInterpreterPackage.OverlayLayers

@quarantine pin"julia/Compiler/src/methodtable.jl:37 OverlayMethodTable" "the overlay tables of those layers, in their order" WasmInterpreterPackage.overlay_tables const overlay_tables = WasmInterpreterPackage.overlay_tables

"""
    EXT_METHOD_TABLE

The method table [`@wasm_overlay`](@ref) and the package extensions write to: its methods replace Base's in WebAssembly only.
"""
@quarantine pin"julia/src/datatype.c:54 jl_new_method_table" "the layered extension and user @wasm_overlay method table (ext/ and user packages), keeping METHOD_TABLE strictly src/patch/ (D57)" WasmInterpreterPackage.EXT_METHOD_TABLE const EXT_METHOD_TABLE = WasmInterpreterPackage.EXT_METHOD_TABLE

@quarantine pin"julia/Compiler/src/types.jl:419 cache_owner" "the cache owner WasmTarget's inferred code is kept under, as the compiler keys each interpreter's cache by its cache_owner; Julia differs: the native interpreter's owner is nothing, and WasmTarget's is a type of its own so the native cache never holds an overlaid body" WasmInterpreterPackage.WasmCacheOwner const WasmCacheOwner = WasmInterpreterPackage.WasmCacheOwner

@quarantine pin"pkg/vm/lib/transformations/type_flow/transformer.dart:564 AnnotateKernel._setInferredType" "the types a program's type flow found, which its second inference reads" WasmInterpreterPackage.FlowAnswers const FlowAnswers = WasmInterpreterPackage.FlowAnswers

@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:110 abstract_call_gf_by_type" "the type found for a call by its signature, as the second inference reads it" WasmInterpreterPackage.answer_call const answer_call = WasmInterpreterPackage.answer_call

@quarantine pin"julia/Compiler/src/inferencestate.jl:911 frame_instance" "whether a call's answer holds in the body under inference" WasmInterpreterPackage.answers_calls const answers_calls = WasmInterpreterPackage.answers_calls

@quarantine pin"julia/Compiler/src/typeinfer.jl:1579 return_type" "a body that asks for a signature's return type" WasmInterpreterPackage.asked_return_type const asked_return_type = WasmInterpreterPackage.asked_return_type

@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1251 _FieldValue.setValue" "a store checked against the type a field was found to hold" WasmInterpreterPackage.note_store! const note_store! = WasmInterpreterPackage.note_store!
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1251 _FieldValue.setValue" "what the fields of a constant hold, checked as a store" WasmInterpreterPackage.note_object! const note_object! = WasmInterpreterPackage.note_object!
@quarantine pin"julia/Compiler/src/cicache.jl:70 get" "the stores of code inferred before the assumptions are checked against them" WasmInterpreterPackage.note_shared_stores! const note_shared_stores! = WasmInterpreterPackage.note_shared_stores!
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:110 abstract_call_gf_by_type" "a call's inferred result, or what the program's type flow found" WasmInterpreterPackage.answered_call const answered_call = WasmInterpreterPackage.answered_call
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:110 abstract_call_gf_by_type" "a constructor's call left to run time where the type it makes is known only then" WasmInterpreterPackage.opened_constructor const opened_constructor = WasmInterpreterPackage.opened_constructor
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1251 _FieldValue.setValue" "a call's answer checked against what one caller's constants give it" WasmInterpreterPackage.note_answer! const note_answer! = WasmInterpreterPackage.note_answer!
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:3736 abstract_eval_globalref" "the binding a read of the compiling session's stream or display stack reads in a module" WasmInterpreterPackage.nir_stream_ref const nir_stream_ref = WasmInterpreterPackage.nir_stream_ref
@quarantine pin"julia/Compiler/src/inferencestate.jl:911 frame_instance" "whether a call is answered, by the body it is in and its statement" WasmInterpreterPackage.answers_at const answers_at = WasmInterpreterPackage.answers_at
@quarantine pin"julia/Compiler/src/cicache.jl:10 InternalCodeCache" "the code an inference under assumptions reads: its own, then the shared code they cannot change" WasmInterpreterPackage.LayeredCodeCache const LayeredCodeCache = WasmInterpreterPackage.LayeredCodeCache

@quarantine pin"julia/Compiler/src/effects.jl:180 EFFECTS_UNKNOWN" "whether a shared body may differ under an assumption" WasmInterpreterPackage.answers_may_change const answers_may_change = WasmInterpreterPackage.answers_may_change

@quarantine pin"julia/Compiler/src/types.jl:199 InferenceParams" "the number of types a found union may hold" WasmInterpreterPackage.MAX_ANSWER_TYPES const MAX_ANSWER_TYPES = WasmInterpreterPackage.MAX_ANSWER_TYPES

@quarantine pin"julia/src/codegen.cpp:4064 emit_builtin_call" "a field read by its position from a value of unknown type" WasmInterpreterPackage.field_at const field_at = WasmInterpreterPackage.field_at
@quarantine pin"julia/src/codegen.cpp:4064 emit_builtin_call" "how many fields a value of unknown type has" WasmInterpreterPackage.field_count const field_count = WasmInterpreterPackage.field_count
@quarantine pin"julia/base/Base_compiler.jl:54 getproperty" "x.f is getproperty(x, :f), of a value of unknown type" WasmInterpreterPackage.property_at const property_at = WasmInterpreterPackage.property_at
@quarantine pin"julia/base/Base_compiler.jl:55 setproperty!" "x.f = v is setproperty!(x, :f, v), of a value of unknown type" WasmInterpreterPackage.set_property_at const set_property_at = WasmInterpreterPackage.set_property_at
@quarantine pin"julia/base/Base_compiler.jl:133 convert" "a value converted to its own type is itself" WasmInterpreterPackage.to_own_type const to_own_type = WasmInterpreterPackage.to_own_type
@quarantine pin"julia/src/datatype.c:1627 jl_new_structv" "a named tuple of the values given" WasmInterpreterPackage.named_tuple_of const named_tuple_of = WasmInterpreterPackage.named_tuple_of
@quarantine pin"julia/src/datatype.c:1627 jl_new_structv" "a named tuple of a tuple's values" WasmInterpreterPackage.named_tuple_from const named_tuple_from = WasmInterpreterPackage.named_tuple_from
@quarantine pin"julia/src/builtins.c:1547 jl_f_apply_type" "the constant names a NamedTuple type is applied to" WasmInterpreterPackage.names_of_named_tuple const names_of_named_tuple = WasmInterpreterPackage.names_of_named_tuple
@quarantine pin"julia/base/boot.jl:352 _typeof_captured_variable" "a captured variable of a type only run time knows is held in one field of one closure type" WasmInterpreterPackage.captured_type const captured_type = WasmInterpreterPackage.captured_type
@quarantine pin"julia/Compiler/src/tfuncs.jl:3171 _hasmethod_tfunc" "the method a call of constant types would run" WasmInterpreterPackage.which_answer const which_answer = WasmInterpreterPackage.which_answer
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "whether a call is made for each length of a tuple it is given" WasmInterpreterPackage.is_counted const is_counted = WasmInterpreterPackage.is_counted
@quarantine pin"julia/base/essentials.jl:533 rewrap_unionall" "the variables of a UnionAll, outermost first" WasmInterpreterPackage.unionall_variable const unionall_variable = WasmInterpreterPackage.unionall_variable
@quarantine pin"julia/base/essentials.jl:533 rewrap_unionall" "a parameter asked of the arguments whose types have a variable" WasmInterpreterPackage.parameter_of_told const parameter_of_told = WasmInterpreterPackage.parameter_of_told
@quarantine pin"julia/Compiler/src/inferencestate.jl:689 sptypes_from_meth_instance" "a parameter of a method that the types of its arguments give, some of them not known" WasmInterpreterPackage.settled_parameter const settled_parameter = WasmInterpreterPackage.settled_parameter
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:1036 maybe_get_const_prop_profitable" "a method inferred for the constants a call gives it" WasmInterpreterPackage.constant_call const constant_call = WasmInterpreterPackage.constant_call
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:1036 maybe_get_const_prop_profitable" "the body of a call given constants" WasmInterpreterPackage.constant_call_of const constant_call_of = WasmInterpreterPackage.constant_call_of
@quarantine pin"julia/src/builtins.c:1547 jl_f_apply_type" "the error of a type application that always raises" WasmInterpreterPackage.error_of_applied const error_of_applied = WasmInterpreterPackage.error_of_applied
@quarantine pin"julia/src/intrinsics.cpp:742 emit_pointerref" "a load through a pointer, once for each type loaded" WasmInterpreterPackage.load_element const load_element = WasmInterpreterPackage.load_element
@quarantine pin"julia/src/intrinsics.cpp:817 emit_pointerset" "a store through a pointer, once for each type stored" WasmInterpreterPackage.store_element const store_element = WasmInterpreterPackage.store_element
@quarantine pin"julia/src/intrinsics.cpp:742 emit_pointerref" "whether an access is one of a known plain type at an Int index" WasmInterpreterPackage.accessed_by_call const accessed_by_call = WasmInterpreterPackage.accessed_by_call
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "the names of the standard library, whose methods an overlay stands for" WasmInterpreterPackage.STDLIB_NAMES const STDLIB_NAMES = WasmInterpreterPackage.STDLIB_NAMES
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "whether a method is a program's or a package's" WasmInterpreterPackage.of_program const of_program = WasmInterpreterPackage.of_program
@quarantine pin"julia/base/loading.jl:147 uuid5" "whether a method is a package's own or its extension's" WasmInterpreterPackage.of_package const of_package = WasmInterpreterPackage.of_package
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "the package whose function a signature is of" WasmInterpreterPackage.function_owner const function_owner = WasmInterpreterPackage.function_owner
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "a session's last answer of hidden_methods" WasmInterpreterPackage.HIDDEN_METHODS const HIDDEN_METHODS = WasmInterpreterPackage.HIDDEN_METHODS
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "the methods of a program that stand before an overlay" WasmInterpreterPackage.hidden_methods const hidden_methods = WasmInterpreterPackage.hidden_methods
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "the program's own methods that take some of a call's values" WasmInterpreterPackage.own_methods const own_methods = WasmInterpreterPackage.own_methods
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "whether a method is one of some" WasmInterpreterPackage.holds_method const holds_method = WasmInterpreterPackage.holds_method
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "the program's own methods and the overlays in order" WasmInterpreterPackage.own_first const own_first = WasmInterpreterPackage.own_first
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "whose an overlay is" WasmInterpreterPackage.of_wasmtarget const of_wasmtarget = WasmInterpreterPackage.of_wasmtarget
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "whether a method is an overlay a program or a package adds" WasmInterpreterPackage.of_others const of_others = WasmInterpreterPackage.of_others
@quarantine pin"julia/src/gf.c:2054 jl_invalidate_code_instance" "the world last looked at for replacements" WasmInterpreterPackage.REPLACEMENTS const REPLACEMENTS = WasmInterpreterPackage.REPLACEMENTS
@quarantine pin"julia/src/gf.c:2054 jl_invalidate_code_instance" "drops the code that called what a replacement now stands for" WasmInterpreterPackage.drop_replaced! const drop_replaced! = WasmInterpreterPackage.drop_replaced!
@quarantine pin"julia/src/gf.c:2054 jl_invalidate_code_instance" "the code that called a method with arguments another takes" WasmInterpreterPackage.drop_callers! const drop_callers! = WasmInterpreterPackage.drop_callers!
@quarantine pin"julia/src/gf.c:2317 jl_method_table_add_backedge" "the code with a call no method took" WasmInterpreterPackage.drop_unanswered! const drop_unanswered! = WasmInterpreterPackage.drop_unanswered!
@quarantine pin"julia/src/gf.c:2054 jl_invalidate_code_instance" "drops a caller of WasmTarget's" WasmInterpreterPackage.drop_caller! const drop_caller! = WasmInterpreterPackage.drop_caller!
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "the methods of a table that take some of a method's calls" WasmInterpreterPackage.matches_of const matches_of = WasmInterpreterPackage.matches_of
@quarantine pin"julia/Compiler/src/types.jl:419 cache_owner" "whether code is WasmTarget's and good in the newest world" WasmInterpreterPackage.cached_by_wasmtarget const cached_by_wasmtarget = WasmInterpreterPackage.cached_by_wasmtarget
@quarantine pin"julia/src/runtime_intrinsics.c:967 jl_iintrinsic_1" "an intrinsic of one number, by the type it has as it runs" WasmInterpreterPackage.intrinsic_of const intrinsic_of = WasmInterpreterPackage.intrinsic_of
@quarantine pin"julia/src/runtime_intrinsics.c:967 jl_iintrinsic_1" "an intrinsic's operand of several number types" WasmInterpreterPackage.one_of_numbers const one_of_numbers = WasmInterpreterPackage.one_of_numbers
@quarantine pin"julia/base/Base_compiler.jl:54 getproperty" "whether inference knows a property's name" WasmInterpreterPackage.names_property const names_property = WasmInterpreterPackage.names_property

@quarantine pin"julia/src/codegen.cpp:4064 emit_builtin_call" "whether a value's static type leaves the field at a position open" WasmInterpreterPackage.reads_open_field const reads_open_field = WasmInterpreterPackage.reads_open_field

@quarantine pin"julia/src/codegen.cpp:4064 emit_builtin_call" "whether a value's static type is that of a field's position or its name" WasmInterpreterPackage.names_field const names_field = WasmInterpreterPackage.names_field
@quarantine pin"julia/src/codegen.cpp:4064 emit_builtin_call" "whether a value of a static type may be a WeakRef or an object of another type" WasmInterpreterPackage.may_be_weak const may_be_weak = WasmInterpreterPackage.may_be_weak
@quarantine pin"julia/src/gc-stock.c:360 jl_gc_new_weakref_th" "the runtime functions that hold what a WeakRef holds" WasmInterpreterPackage.WEAK_REFERENCE_PORTS const WEAK_REFERENCE_PORTS = WasmInterpreterPackage.WEAK_REFERENCE_PORTS
@quarantine pin"julia/src/gc-stock.c:360 jl_gc_new_weakref_th" "whether a method is one of the runtime functions that hold what a WeakRef holds" WasmInterpreterPackage.reads_weak_references const reads_weak_references = WasmInterpreterPackage.reads_weak_references
@quarantine pin"julia/src/codegen.cpp:4064 emit_builtin_call" "a read or a write of a WeakRef's object" WasmInterpreterPackage.weak_access const weak_access = WasmInterpreterPackage.weak_access

@quarantine pin"julia/Compiler/src/methodtable.jl:37 OverlayMethodTable" "the method table view inference reads, the overlay table over Base's at a world, as the compiler's OverlayMethodTable is; Julia differs: WasmTarget's view answers isoverlayed false, so a call folds natively through it" WasmInterpreterPackage.WasmMethodTable const WasmMethodTable = WasmInterpreterPackage.WasmMethodTable

@quarantine pin"julia/Compiler/src/types.jl:380 NativeInterpreter" "the AbstractInterpreter WasmTarget infers with, as Julia's NativeInterpreter is the one its compiler infers with; Julia differs: WasmTarget's reads the overlay method table under its own cache owner and keeps the methods it must not inline into" WasmInterpreterPackage.WasmInterpreter const WasmInterpreter = WasmInterpreterPackage.WasmInterpreter

@quarantine pin"julia/Compiler/src/typeinfer.jl:1534 typeinf_ext_toplevel" "the trim entry, inference of a closed world from a queue of roots, as Julia's typeinf_ext_toplevel infers one for juliac's trim; Julia differs: WasmTarget's runs the queue over its own interpreter and returns the code instances inferred" WasmInterpreterPackage.infer_closed_world const infer_closed_world = WasmInterpreterPackage.infer_closed_world
@quarantine pin"julia/src/builtins.c:967 jl_get_atomic_order" "the ordering of Julia's memory orders, which a failure order must not exceed" WasmInterpreterPackage.atomic_rank const atomic_rank = WasmInterpreterPackage.atomic_rank
@quarantine pin"julia/src/rtutils.c:181 jl_atomic_error" "an access whose memory order does not fit raises Julia's error" WasmInterpreterPackage.check_exchange_orders const check_exchange_orders = WasmInterpreterPackage.check_exchange_orders
@quarantine pin"julia/src/builtins.c:986 jl_get_atomic_order_checked" "an order that is none of an access's, or a failure order past the success order, is refused first" WasmInterpreterPackage.check_exchange_valid const check_exchange_valid = WasmInterpreterPackage.check_exchange_valid
@quarantine pin"julia/src/builtins.c:994 get_checked_fieldindex" "the field an exchange writes: one its type has, mutable and of the value's type" WasmInterpreterPackage.check_exchange_field const check_exchange_field = WasmInterpreterPackage.check_exchange_field
@quarantine pin"julia/src/datatype.c:1864 set_nth_field" "the plain write an exchange ends with, in the order its field takes" WasmInterpreterPackage.store_field const store_field = WasmInterpreterPackage.store_field
@quarantine pin"julia/src/datatype.c:1808 jl_get_nth_field" "the plain read an exchange starts with, in the order its field takes" WasmInterpreterPackage.load_field const load_field = WasmInterpreterPackage.load_field
@quarantine pin"julia/src/builtins.c:1023 jl_f_getfield" "whether a read's memory order is one its field takes" WasmInterpreterPackage.check_read_order const check_read_order = WasmInterpreterPackage.check_read_order
@quarantine pin"julia/src/builtins.c:1023 jl_f_getfield" "a read of a field in a memory order" WasmInterpreterPackage.ordered_field const ordered_field = WasmInterpreterPackage.ordered_field
@quarantine pin"julia/src/builtins.c:1023 jl_f_getfield" "a read whose order or name may be of a type that is none" WasmInterpreterPackage.checked_field const checked_field = WasmInterpreterPackage.checked_field
@quarantine pin"julia/src/builtins.c:1023 jl_f_getfield" "the call for a read given a memory order" WasmInterpreterPackage.ordered_read const ordered_read = WasmInterpreterPackage.ordered_read
@quarantine pin"julia/src/builtins.c:1081 jl_f_swapfield" "a field's exchange, its value written and the one before it returned" WasmInterpreterPackage.swap_field const swap_field = WasmInterpreterPackage.swap_field
@quarantine pin"julia/src/builtins.c:1119 jl_f_replacefield" "a field written where it holds what was expected, and what it held" WasmInterpreterPackage.replace_field const replace_field = WasmInterpreterPackage.replace_field
@quarantine pin"julia/src/builtins.c:1149 jl_f_setfieldonce" "a field written where it holds nothing yet" WasmInterpreterPackage.set_field_once const set_field_once = WasmInterpreterPackage.set_field_once
@quarantine pin"julia/src/builtins.c:1100 jl_f_modifyfield" "a field rewritten by an operation on what it holds, both values returned" WasmInterpreterPackage.modify_field const modify_field = WasmInterpreterPackage.modify_field
@quarantine pin"julia/src/codegen.cpp:3876 emit_f_opmemory" "the checks of an element's exchange: its memory's kind and its element type" WasmInterpreterPackage.check_exchange_element const check_exchange_element = WasmInterpreterPackage.check_exchange_element
@quarantine pin"julia/src/builtins.c:1858 jl_f_memoryrefswap" "an element's exchange, its value written and the one before it returned" WasmInterpreterPackage.swap_element const swap_element = WasmInterpreterPackage.swap_element
@quarantine pin"julia/src/builtins.c:1908 jl_f_memoryrefreplace" "an element written where it holds what was expected, and what it held" WasmInterpreterPackage.replace_element const replace_element = WasmInterpreterPackage.replace_element
@quarantine pin"julia/src/builtins.c:1942 jl_f_memoryrefsetonce" "an element written where it holds nothing yet" WasmInterpreterPackage.set_element_once const set_element_once = WasmInterpreterPackage.set_element_once
@quarantine pin"julia/src/builtins.c:1883 jl_f_memoryrefmodify" "an element rewritten by an operation on what it holds, both values returned" WasmInterpreterPackage.modify_element const modify_element = WasmInterpreterPackage.modify_element
@quarantine pin"julia/src/codegen.cpp:3728 emit_f_opfield" "the modifies of a field emitted in place, the others the calls of their port" WasmInterpreterPackage.stored_in_place const stored_in_place = WasmInterpreterPackage.stored_in_place
@quarantine pin"julia/src/codegen.cpp:3728 emit_f_opfield" "an exchange of a field or an element is the call of its port" WasmInterpreterPackage.exchange_call const exchange_call = WasmInterpreterPackage.exchange_call
@quarantine pin"julia/src/builtins.c:1606 jl_f_invoke" "a call of a method named by its signature" WasmInterpreterPackage.invoke_call const invoke_call = WasmInterpreterPackage.invoke_call
@quarantine pin"julia/src/builtins.c:1606 jl_f_invoke" "a call of a method named by its signature, its arguments checked" WasmInterpreterPackage.invoke_within const invoke_within = WasmInterpreterPackage.invoke_within
@quarantine pin"julia/src/subtype.c:2464 jl_tuple_isa" "whether each argument is of its own parameter's type" WasmInterpreterPackage.each_isa const each_isa = WasmInterpreterPackage.each_isa
@quarantine pin"julia/src/subtype.c:2464 jl_tuple_isa" "the arguments, each known to be of its parameter's type" WasmInterpreterPackage.each_of const each_of = WasmInterpreterPackage.each_of
@quarantine pin"julia/base/broadcast.jl:1336 broadcasted" "the function the call of a broadcast enters by its arguments' static types" WasmInterpreterPackage.broadcast_entry const broadcast_entry = WasmInterpreterPackage.broadcast_entry
@quarantine pin"julia/src/builtins.c:2493 jl_init_primitives" "the builtins that exchange a field or an element, and how many arguments each takes at least" WasmInterpreterPackage.EXCHANGES const EXCHANGES = WasmInterpreterPackage.EXCHANGES
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "a segment whose elements are read in place, or every value an iterator gives, in order" WasmInterpreterPackage.gather_segment const gather_segment = WasmInterpreterPackage.gather_segment
@quarantine pin"julia/base/array.jl:783 collect" "the type of an iterator's values" WasmInterpreterPackage.segment_eltype const segment_eltype = WasmInterpreterPackage.segment_eltype
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "each segment's values after those before it, in the argument array" WasmInterpreterPackage.fill_segments! const fill_segments! = WasmInterpreterPackage.fill_segments!
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "a splat of run-time length gathers its arguments, then calls" WasmInterpreterPackage.apply_segments const apply_segments = WasmInterpreterPackage.apply_segments
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the signature of a call of a known number of arguments" WasmInterpreterPackage.signature_of_count const signature_of_count = WasmInterpreterPackage.signature_of_count
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "how a call's method turns on the number of its arguments" WasmInterpreterPackage.arity_cases const arity_cases = WasmInterpreterPackage.arity_cases
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the method of the calls of some number of arguments or more" WasmInterpreterPackage.varargs_match const varargs_match = WasmInterpreterPackage.varargs_match
@quarantine pin"julia/src/subtype.c:2511 jl_isa" "whether gathered arguments are of the type a varargs method takes" WasmInterpreterPackage.arguments_isa const arguments_isa = WasmInterpreterPackage.arguments_isa
@quarantine pin"julia/base/meta.jl:325 partially_inline!" "a static parameter with no value yet, which the lowered code names by its position" WasmInterpreterPackage.reads_open_parameter const reads_open_parameter = WasmInterpreterPackage.reads_open_parameter
@quarantine pin"julia/src/jltypes.c:109 has_free_typevars" "whether a type holds a tuple of a length only run time knows" WasmInterpreterPackage.unsized const unsized = WasmInterpreterPackage.unsized
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the values of a tuple of a known length" WasmInterpreterPackage.sized_tuple const sized_tuple = WasmInterpreterPackage.sized_tuple
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the call Julia dispatches on a tuple's own type, its length among it" WasmInterpreterPackage.sized_call const sized_call = WasmInterpreterPackage.sized_call
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the argument a call's method turns on the length of" WasmInterpreterPackage.sized_operand const sized_operand = WasmInterpreterPackage.sized_operand
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "an open call as the calls of each length" WasmInterpreterPackage.sized_call_of const sized_call_of = WasmInterpreterPackage.sized_call_of
@quarantine pin"julia/base/ntuple.jl:17 ntuple" "the number of arguments a call is written out for" WasmInterpreterPackage.COUNTED_ARGUMENTS const COUNTED_ARGUMENTS = WasmInterpreterPackage.COUNTED_ARGUMENTS
@quarantine pin"julia/src/task.c:727 jl_no_exc_handler" "a splat of more arguments than the module has code for ends the program" WasmInterpreterPackage.past_counted_arguments const past_counted_arguments = WasmInterpreterPackage.past_counted_arguments
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the body that calls by how many arguments there are, each number its own call" WasmInterpreterPackage.counted_args_source const counted_args_source = WasmInterpreterPackage.counted_args_source
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the body that calls by how many arguments there are" WasmInterpreterPackage.apply_args_source const apply_args_source = WasmInterpreterPackage.apply_args_source
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the call of the gathered arguments, by how many they are" WasmInterpreterPackage.apply_args const apply_args = WasmInterpreterPackage.apply_args
@quarantine pin"julia/src/builtins.c:946 jl_f_tuple" "a varargs method's trailing arguments, one tuple" WasmInterpreterPackage.trailing_arguments const trailing_arguments = WasmInterpreterPackage.trailing_arguments
@quarantine pin"julia/base/meta.jl:325 partially_inline!" "a varargs method entered with its arguments in an array" WasmInterpreterPackage.enter_varargs_source const enter_varargs_source = WasmInterpreterPackage.enter_varargs_source
@quarantine pin"julia/src/gf.c:3586 jl_fptr_args" "a varargs method entered with its arguments in an array" WasmInterpreterPackage.enter_varargs const enter_varargs = WasmInterpreterPackage.enter_varargs
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:1497 precise_container_type" "the types of the arguments a segment gives" WasmInterpreterPackage.segment_parameters const segment_parameters = WasmInterpreterPackage.segment_parameters
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "a splat Julia's runtime makes of values of unknown type" WasmInterpreterPackage.apply_open const apply_open = WasmInterpreterPackage.apply_open
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "a splat of known lengths is the call of its arguments" WasmInterpreterPackage.apply_listed const apply_listed = WasmInterpreterPackage.apply_listed
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "the arguments of a splat of known lengths, each segment's values in its place" WasmInterpreterPackage.listed_arguments const listed_arguments = WasmInterpreterPackage.listed_arguments
@quarantine pin"julia/Compiler/src/ssair/inlining.jl:691 rewrite_apply_exprargs!" "the inverse of the inliner's gathering of the plain arguments beside a splat" WasmInterpreterPackage.as_segment const as_segment = WasmInterpreterPackage.as_segment
@quarantine pin"julia/Compiler/src/ssair/inlining.jl:691 rewrite_apply_exprargs!" "the inverse of the inliner's gathering of the plain arguments beside a splat" WasmInterpreterPackage.tuple_segment const tuple_segment = WasmInterpreterPackage.tuple_segment
@quarantine pin"julia/base/runtime_internals.jl:21 parentmodule" "the package, whose runtime functions are defined after this module" WasmInterpreterPackage.PACKAGE const PACKAGE = WasmInterpreterPackage.PACKAGE
@quarantine pin"julia/base/runtime_internals.jl:386 nameof" "a type's name read from the table of the types' texts, a module holding no TypeName" WasmInterpreterPackage.type_symbol const type_symbol = WasmInterpreterPackage.type_symbol
@quarantine pin"julia/base/runtime_internals.jl:386 nameof" "a read of a name through the TypeName of a type only run time knows, and that type" WasmInterpreterPackage.type_name_call const type_name_call = WasmInterpreterPackage.type_name_call
@quarantine pin"julia/base/runtime_internals.jl:386 nameof" "a read of a name through the TypeName of a type only run time knows, and that type" WasmInterpreterPackage.type_of_name const type_of_name = WasmInterpreterPackage.type_of_name
@quarantine pin"julia/base/runtime_internals.jl:386 nameof" "a read of a name through the TypeName of a type only run time knows, and that type" WasmInterpreterPackage.same_name_call const same_name_call = WasmInterpreterPackage.same_name_call
@quarantine pin"julia/src/julia.h:547 jl_typename_t" "the fields of a TypeName a program reads of a type only run time knows" WasmInterpreterPackage.typename_read const typename_read = WasmInterpreterPackage.typename_read
@quarantine pin"julia/base/Base_compiler.jl:54 getproperty" "x.f is getproperty(x, :f), a type's or a TypeName's its getfield" WasmInterpreterPackage.reads_property const reads_property = WasmInterpreterPackage.reads_property
@quarantine pin"julia/Compiler/src/ssair/ir.jl:643 userefs" "the statements that use a value" WasmInterpreterPackage.record_reads const record_reads = WasmInterpreterPackage.record_reads
@quarantine pin"julia/base/essentials.jl:1040 Val" "a signature as a value a method is specialized on" WasmInterpreterPackage.signature_mark const signature_mark = WasmInterpreterPackage.signature_mark
@quarantine pin"julia/base/essentials.jl:1040 Val" "the signature a mark holds" WasmInterpreterPackage.marked_signature const marked_signature = WasmInterpreterPackage.marked_signature
@quarantine pin"julia/base/runtime_internals.jl:1363 methods" "how many methods an object has, which the session's method tables say when the program is compiled" WasmInterpreterPackage.method_count const method_count = WasmInterpreterPackage.method_count
@quarantine pin"julia/src/datatype.c:2313 jl_get_field_offset" "the offsets of a type's fields, which its layout says when the program is compiled" WasmInterpreterPackage.field_offsets const field_offsets = WasmInterpreterPackage.field_offsets
@quarantine pin"julia/src/builtins.c:530 jl_f_sizeof" "the size of a type with a parameter left open, which its layout says when the program is compiled" WasmInterpreterPackage.open_size const open_size = WasmInterpreterPackage.open_size
@quarantine pin"julia/src/datatype.c:1627 jl_new_structv" "an object of a type a Bool of the running program chooses" WasmInterpreterPackage.new_of_flag const new_of_flag = WasmInterpreterPackage.new_of_flag
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a C library a program was given to link" WasmInterpreterPackage.CLibrary const CLibrary = WasmInterpreterPackage.CLibrary
@quarantine pin"julia/src/ccall.cpp:571 interpret_symbol_arg" "a library's name, whatever its file's is" WasmInterpreterPackage.library_stem const library_stem = WasmInterpreterPackage.library_stem
@quarantine pin"julia/base/linking.jl:43 lld_path" "the functions a wasm object defines and asks for" WasmInterpreterPackage.wasm_functions! const wasm_functions! = WasmInterpreterPackage.wasm_functions!
@quarantine pin"julia/base/linking.jl:43 lld_path" "the functions an archive of wasm objects defines" WasmInterpreterPackage.object_functions! const object_functions! = WasmInterpreterPackage.object_functions!
@quarantine pin"julia/base/linking.jl:43 lld_path" "the functions of an object's symbol table" WasmInterpreterPackage.symbol_functions! const symbol_functions! = WasmInterpreterPackage.symbol_functions!
@quarantine pin"julia/base/linking.jl:43 lld_path" "a number of a wasm object" WasmInterpreterPackage.leb_u const leb_u = WasmInterpreterPackage.leb_u
@quarantine pin"julia/base/linking.jl:43 lld_path" "a name of a wasm object" WasmInterpreterPackage.leb_name const leb_name = WasmInterpreterPackage.leb_name
@quarantine pin"julia/base/linking.jl:43 lld_path" "the types a function of a wasm object takes or gives" WasmInterpreterPackage.wasm_letters const wasm_letters = WasmInterpreterPackage.wasm_letters
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a function of a library the program was given" WasmInterpreterPackage.given_function const given_function = WasmInterpreterPackage.given_function
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "what a pointer given to a library may be to" WasmInterpreterPackage.check_crosses const check_crosses = WasmInterpreterPackage.check_crosses
@quarantine pin"julia/Compiler/src/types.jl:419 cache_owner" "what the code of a program is cached under" WasmInterpreterPackage.program_key const program_key = WasmInterpreterPackage.program_key
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a call of a linked library's function" WasmInterpreterPackage.linked_call const linked_call = WasmInterpreterPackage.linked_call
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the functions of a linked library, and the wasm type of each" WasmInterpreterPackage.LINKED_FUNCTIONS const LINKED_FUNCTIONS = WasmInterpreterPackage.LINKED_FUNCTIONS
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a linked library's function by the name Julia calls it" WasmInterpreterPackage.linked_function const linked_function = WasmInterpreterPackage.linked_function
@quarantine pin"julia/src/ccall.cpp:571 interpret_symbol_arg" "the library of a foreign call Julia computes when the call is first made" WasmInterpreterPackage.named_library const named_library = WasmInterpreterPackage.named_library
@quarantine pin"julia/src/ccall.cpp:571 interpret_symbol_arg" "a foreign call names its function in two forms, by Julia's version" WasmInterpreterPackage.foreign_target const foreign_target = WasmInterpreterPackage.foreign_target
@quarantine pin"julia/src/ccall.cpp:571 interpret_symbol_arg" "the name of a foreign call of Julia's own runtime" WasmInterpreterPackage.foreign_name const foreign_name = WasmInterpreterPackage.foreign_name
@quarantine pin"julia/src/ccall.cpp:571 interpret_symbol_arg" "the library of a foreign call Julia computes when the call is first made" WasmInterpreterPackage.library_operand const library_operand = WasmInterpreterPackage.library_operand
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a function of Julia's that a foreign call is given, found where the code shows it" WasmInterpreterPackage.is_cfunction const is_cfunction = WasmInterpreterPackage.is_cfunction
@quarantine pin"julia/src/method.c:695 jl_code_for_staged" "an expression as the body of a call of a linked library's function" WasmInterpreterPackage.linked_body const linked_body = WasmInterpreterPackage.linked_body
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the body of a call of a linked library's function" WasmInterpreterPackage.linked_call_source const linked_call_source = WasmInterpreterPackage.linked_call_source
@quarantine pin"julia/src/datatype.c:1627 jl_new_structv" "one `new` of each of two types" WasmInterpreterPackage.new_of_flag_source const new_of_flag_source = WasmInterpreterPackage.new_of_flag_source
@quarantine pin"julia/base/array.jl:372 similar" "a body Julia shares among the types it is given, called for each of them" WasmInterpreterPackage.called_by_types const called_by_types = WasmInterpreterPackage.called_by_types
@quarantine pin"julia/base/abstractarray.jl:1772 reduce" "whether a splat's call is one Base also makes of an array of arrays" WasmInterpreterPackage.joined_as_array const joined_as_array = WasmInterpreterPackage.joined_as_array
@quarantine pin"julia/base/abstractarray.jl:1772 reduce" "Base's join of an array of arrays" WasmInterpreterPackage.join_arrays const join_arrays = WasmInterpreterPackage.join_arrays
@quarantine pin"julia/base/array.jl:420 getindex" "whether a splat's call is a list of elements of any type" WasmInterpreterPackage.listed_as_any const listed_as_any = WasmInterpreterPackage.listed_as_any
@quarantine pin"julia/base/array.jl:420 getindex" "a list of elements of any type, from the arguments gathered for it" WasmInterpreterPackage.list_arguments const list_arguments = WasmInterpreterPackage.list_arguments
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:1497 precise_container_type" "the types of the arguments a segment gives" WasmInterpreterPackage.segment_types const segment_types = WasmInterpreterPackage.segment_types
@quarantine pin"julia/src/builtins.c:1670 jl_f__expr" "whether a splat's call makes an Expr" WasmInterpreterPackage.listed_in_expr const listed_in_expr = WasmInterpreterPackage.listed_in_expr
@quarantine pin"julia/src/builtins.c:1670 jl_f__expr" "an Expr, its arguments gathered for it" WasmInterpreterPackage.expr_of_arguments const expr_of_arguments = WasmInterpreterPackage.expr_of_arguments
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "the arguments before the first segment, a tuple" WasmInterpreterPackage.kept_arguments const kept_arguments = WasmInterpreterPackage.kept_arguments
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "the segments of a splat's call" WasmInterpreterPackage.gathered_segments const gathered_segments = WasmInterpreterPackage.gathered_segments
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "an argument of the call, among the first or the gathered" WasmInterpreterPackage.argument_at const argument_at = WasmInterpreterPackage.argument_at
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "the MethodError of a call by its arguments" WasmInterpreterPackage.no_method_call const no_method_call = WasmInterpreterPackage.no_method_call
@quarantine pin"julia/src/jltypes.c:907 jl_type_unionall" "a UnionAll of constants, made when the program is compiled" WasmInterpreterPackage.whole_type const whole_type = WasmInterpreterPackage.whole_type
@quarantine pin"julia/Compiler/src/verifytrim.jl:169 verify_codeinstance!" "a call with no body to run" WasmInterpreterPackage.stands_in const stands_in = WasmInterpreterPackage.stands_in
@quarantine pin"julia/base/promotion.jl:24 typejoin" "Julia's joins of types, pure functions of them" WasmInterpreterPackage.joins_types const joins_types = WasmInterpreterPackage.joins_types
@quarantine pin"julia/src/builtins.c:2087 jl_f__compute_sparams" "a static parameter of a method, by the types of a call's arguments" WasmInterpreterPackage.static_parameter const static_parameter = WasmInterpreterPackage.static_parameter
@quarantine pin"julia/src/builtins.c:2087 jl_f__compute_sparams" "the environment of a method's signature met with the arguments' types" WasmInterpreterPackage.static_parameter_of const static_parameter_of = WasmInterpreterPackage.static_parameter_of
@quarantine pin"julia/base/runtime_internals.jl:918 isdispatchelem" "whether a tuple type leaves the type of an element open" WasmInterpreterPackage.open_elements const open_elements = WasmInterpreterPackage.open_elements
@quarantine pin"julia/src/builtins.c:1547 jl_f_apply_type" "a type of a parameter that is true or false" WasmInterpreterPackage.flag_type_call const flag_type_call = WasmInterpreterPackage.flag_type_call
@quarantine pin"julia/Compiler/src/ssair/inlining.jl:321 ir_prepare_inlining!" "the inliner's read of a static parameter, as a call" WasmInterpreterPackage.parameter_call const parameter_call = WasmInterpreterPackage.parameter_call
@quarantine pin"julia/base/runtime_internals.jl:1363 methods" "a constant's body, or one of its type alone" WasmInterpreterPackage.constant_source const constant_source = WasmInterpreterPackage.constant_source
@quarantine pin"julia/base/show.jl:537 show_function" "a function's name and where it is visible, which the session's modules say when the program is compiled" WasmInterpreterPackage.function_text const function_text = WasmInterpreterPackage.function_text
@quarantine pin"julia/base/show.jl:537 show_function" "Base's own text of a function, where it writes one by its name" WasmInterpreterPackage.function_text_of const function_text_of = WasmInterpreterPackage.function_text_of
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "a splat of run-time length is the call of its port" WasmInterpreterPackage.splat_call const splat_call = WasmInterpreterPackage.splat_call
@quarantine pin"julia/Compiler/src/ssair/passes.jl:402 lift_leaves" "the elements a loop carries, written as their fields for Julia's pass to carry" WasmInterpreterPackage.elements_apart! const elements_apart! = WasmInterpreterPackage.elements_apart!
@quarantine pin"julia/Compiler/src/ssair/passes.jl:402 lift_leaves" "the elements written so: of at most 16 numbers" WasmInterpreterPackage.few_bits const few_bits = WasmInterpreterPackage.few_bits
