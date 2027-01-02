# The dart packages and the libraries dart imports under a prefix at the pin, each a Julia module, as
# DART_MODULES (src/julia/parity.jl) maps every dart file to one: WasmBuilder for wasm_builder, with
# IR for the ir library builder/ and serialize/ import `as ir`; Dart2Wasm for dart2wasm, with Util
# and JS for `util.dart as util` and `js/runtime_generator.dart as js`. A name dart spells `p.X` is
# `P.X` where P is bound: each module binds its package and the package modules it uses. Each module's
# imports are written by `julia dev/skeleton.jl write` between its markers, all of them: the src/julia
# names, Base's and Core's unexported names and the package modules its files use as globals, so no lane
# edits an import by hand (L210 refuses a block that differs and an import outside every block).

# dart's runtime library, the @patch libraries a program is compiled with (RUNTIME_FILES), its ports
# Julia methods compiled into every closed world (RUNTIME_ROOTS, below)
@quarantine pin"pkg/dart2wasm/lib/target.dart:156 WasmTarget.extraRequiredLibraries" "Julia has no per-file namespace; dart's patch libraries, the program's runtime (pkg/dart2wasm/lib/target.dart:156 WasmTarget.extraRequiredLibraries), are a module" Core.Module module Runtime
# ---- Runtime's imports, written by dev/skeleton.jl write ----
import ..@parity, ..JlStEnv, ..StackTrace, ..StackTrace_get_current, ..WasmArray, ..WasmExternRef,
       ..WasmI16, ..WasmI32, ..WasmI8, .._wasm_only, ..jl_is_tuple_type, ..jl_is_type_type,
       ..jl_to_typeof, ..jl_typetagis, ..obviously_in_union, ..open_isa, ..open_subtype,
       ..open_type_answer, ..open_type_row, ..pick_union_element, ..set_owner_identity_hash_field,
       ..wasm_array_length, ..wasm_array_new, ..wasm_array_read, ..wasm_array_read_unsigned,
       ..wasm_array_write!, ..wasm_string_codeunit
# ---- end of Runtime's imports ----
end
# ---- the runtime's roots, written by dev/skeleton.jl write ----
@quarantine pin"pkg/vm/lib/transformations/type_flow/native_code.dart:144 PragmaEntryPointsVisitor.visitProcedure" "dart roots every procedure carrying @pragma('wasm:entry-point') in every program (pkg/vm/lib/transformations/type_flow/native_code.dart:144 PragmaEntryPointsVisitor.visitProcedure), each Runtime port whose anchored dart declaration carries it, and Julia's runtime functions the code generator calls (julia/src/rtutils.c:189 jl_bounds_error), which every Julia process links whole, where Julia differs: libjulia has no demand to keep one out, so every one is a root" Core.Symbol const RUNTIME_ROOTS::Tuple{Vararg{Tuple{Tuple{Vararg{Symbol}},Symbol}}} = (
    ((:Runtime,), :Error__throw_with_current_stack_trace),
    ((:Runtime,), :_InterfaceType_class_id),
    ((:Runtime,), :_TypeError__throw_as_check_error),
    ((:Runtime,), :_as_interface_subtype0),
    ((:Runtime,), :_as_subtype),
    ((:Runtime,), :_is_interface_subtype0),
    ((:Runtime,), :_is_nullability_check),
    ((:Runtime,), :_is_subtype),
    ((:Runtime,), :_is_type_subtype),
    ((:Runtime,), :_no_substitution_index),
    ((:Runtime,), :_type_row_displacement_offsets),
    ((:Runtime,), :_type_row_displacement_subst_table),
    ((:Runtime,), :_type_row_displacement_table),
    ((:Runtime,), :_verify_optimized_type_check),
    ((), :_jl_symbol),
    ((), :divti3),
    ((), :jl_copy_excstack),
    ((), :jl_current_exception),
    ((), :jl_egal),
    ((), :jl_egal_host_references),
    ((), :jl_error),
    ((), :jl_escape_excstack),
    ((), :jl_escaped_bt_data),
    ((), :jl_excstack_bt_data),
    ((), :jl_excstack_exception),
    ((), :jl_excstack_state),
    ((), :jl_land_excstack),
    ((), :jl_push_excstack),
    ((), :jl_reserve_excstack),
    ((), :jl_restore_excstack),
    ((), :jl_rethrow),
    ((), :jl_rethrow_other),
    ((), :jl_subtype_typeof),
    ((), :jl_to_typeof),
    ((), :jl_type_error),
    ((), :jl_typechk_type),
    ((), :jl_undefined_var_error),
    ((), :modti3),
    ((), :throw_atomic_error),
    ((), :throw_bounds_error),
    ((), :throw_divide_error),
    ((), :throw_field_error),
    ((), :throw_field_name_error),
    ((), :throw_invalid_memory_size),
    ((), :throw_method_error),
    ((), :throw_out_of_memory),
    ((), :throw_undef_ref_error),
    ((), :udiv128by64to64),
    ((), :udiv128by64to64default),
    ((), :udivmodti4),
    ((), :udivti3),
    ((), :umodti3),
    ((), :wasm_egal),
)
@quarantine pin"pkg/dart2wasm/lib/target.dart:156 WasmTarget.extraRequiredLibraries" "dart compiles the standalone target's patch libraries only for a standalone build (pkg/dart2wasm/lib/target.dart:156 WasmTarget.extraRequiredLibraries: dart:_embedder only where the mode is standalone), rooting their entry points there alone, and its translator compiles a member its code generator calls on demand, where Julia differs: both targets' patches load into one module and the closed world is fixed before codegen, so each standalone-patch entry point and each standalone-patch port a KernelNodes accessor resolves to in its is_standalone branch (dart2wasm/lib/kernel_nodes.dart:845 KernelNodes.printToConsole) is a root of a standalone build alone, never of a JS-target program" Core.Symbol const STANDALONE_ROOTS::Tuple{Vararg{Tuple{Tuple{Vararg{Symbol}},Symbol}}} = (
    ((:Runtime,), :StackTrace_current),
    ((:Runtime,), :printToConsole),
    ((:Runtime,), :string_from_ascii_bytes),
    ((:Runtime,), :string_from_char_code_array),
)
@quarantine pin"pkg/dart2wasm/lib/target.dart:156 WasmTarget.extraRequiredLibraries" "dart compiles the JS target's patch libraries only for a JS-target program (pkg/dart2wasm/lib/target.dart:156 WasmTarget.extraRequiredLibraries: dart:_embedder only where the mode is standalone, the JS libraries otherwise), rooting their entry points there alone, where Julia differs: both targets' patches load into one module, so each JS-patch entry point is a root of a JS-target program alone, never of a standalone build" Core.Symbol const JS_ROOTS::Tuple{Vararg{Tuple{Tuple{Vararg{Symbol}},Symbol}}} = (
    ((:Runtime,), :current),
)
# ---- end of the runtime's roots ----

@quarantine pin"pkg/wasm_builder/lib/wasm_builder.dart:5 export" "Julia has no per-file namespace; dart's wasm_builder package is a module" Core.Module module WasmBuilder
# ---- WasmBuilder's imports, written by dev/skeleton.jl write ----
import ..@dart_export, ..@late_str, ..@parity, ..@quarantine, ..AbstractInstructionsBuilder,
       ..AbstractModule, ..AbstractModuleBuilder, ..Internal, ..InvalidModule, ..Late,
       ..LinkedHashMap, ..LinkedHashSet, ..reject!, ..spec_aggregate_write_valid,
       ..spec_array_copy_storage_valid, ..spec_br_table_arities_valid,
       ..spec_call_indirect_table_valid, ..spec_constant_global_get_valid, ..spec_data_segment_own,
       ..spec_element_expression_constant, ..spec_expression_ended, ..spec_lane_valid,
       ..spec_memarg_offset_valid, ..spec_memory_limits_valid, ..spec_name_valid,
       ..spec_ref_func_declared, ..spec_shuffle_lanes_valid, ..spec_table_element_defaultable,
       ..spec_table_limits_valid, ..spec_tag_results_valid, ..spec_throw_ref_operand,
       ..strongly_connected_components
import Base: @nospecializeinfer
# ---- end of WasmBuilder's imports ----
@quarantine pin"pkg/wasm_builder/lib/src/builder/builder.dart:5 ir" "dart's builder and serializer import ir under the prefix ir; a prefix is a module in Julia" Core.Module module IR
# ---- IR's imports, written by dev/skeleton.jl write ----
import ...@closed, ...@dart_export, ...@late_str, ...@parity, ...AbstractInstructionsBuilder,
       ...AbstractModule, ...Internal, ...InvalidModule, ...Late, ...LinkedHashMap,
       ...NoCounterpart, ...no_counterpart_rejection, ...reject!, ...spec_name_valid
import ..WasmBuilder
# ---- end of IR's imports ----
end
end

@quarantine pin"precedent(julia: base/ryu/Ryu.jl:1 Ryu)" "Julia has no per-file namespace; the ports of LLVM's WebAssembly backend, the second oracle (dev/LEDGER.md D42), and of the compiler-rt builtins its libcalls name are one module, as Julia keeps its port of the Ryu algorithm, an external code base (Ulf Adams' reference C implementation), in one module of its own (precedent(julia: base/ryu/Ryu.jl:1 Ryu))" Core.Module module LLVM
# ---- LLVM's imports, written by dev/skeleton.jl write ----
import ..@parity, ..BLOCK, ..BLOCK_TYPE_CATCH, ..BLOCK_TYPE_EXNREF, ..BLOCK_TYPE_RESULTS,
       ..BLOCK_TYPE_VOID, ..BR, ..BR_IF, ..BR_TABLE, ..BR_UNLESS, ..CATCH, ..CATCH_ALL_REF,
       ..CONST_I32, ..COPY, ..END_BLOCK, ..END_LOOP, ..END_TRY_TABLE, ..IMPLICIT_DEF, ..Internal,
       ..LOOP, ..LinkedHashMap, ..LinkedHashSet, ..MOBlock, ..MOImm, ..MachineFunction,
       ..MachineInstr, ..MachineOperand, ..NirHandlers, ..NirPhi, ..NirStmt, ..PriorityQueue,
       ..STMTS, ..THROW_REF, ..TRY_TABLE, ..UNREACHABLE, ..WASM_OPCODE_CATCH,
       ..WASM_OPCODE_CATCH_ALL_REF, ..create_label_register!, ..create_machine_basic_block!,
       ..get_block_numbered, ..get_prev_node, ..is_barrier, ..is_terminator,
       ..layout_insert_after!, ..layout_insert_before!, ..layout_move_after!, ..layout_push!,
       ..layout_sync!, ..machine_function, ..nir_valid_phiblock_stmt, ..post_order, ..pq_empty,
       ..pq_pop!, ..pq_push!, ..recompute_domtree!, ..reg_operands, ..reject!, ..renumber_blocks!,
       ..sd_get, ..stmt_form, ..strongly_connected_components, ..terminators
import ..WasmBuilder
# ---- end of LLVM's imports ----
end

@quarantine pin"pkg/dart2wasm/lib/dart2wasm.dart:298 main" "Julia has no per-file namespace; dart's dart2wasm package, its library entered at pkg/dart2wasm/lib/dart2wasm.dart:298 main, is a module" Core.Module module Dart2Wasm
# ---- Dart2Wasm's imports, written by dev/skeleton.jl write ----
import ..@closed, ..@exhaustive, ..@late_str, ..@parity, ..@quarantine, ..AbstractClosures,
       ..AbstractDispatchTable, ..AbstractLambda, ..BINDING_ENTRY, ..BINDING_EXISTS, ..BLOCK,
       ..BLOCK_TYPE_CATCH, ..BLOCK_TYPE_EXNREF, ..BLOCK_TYPE_RESULTS, ..BLOCK_TYPE_VOID, ..BR,
       ..BR_IF, ..BR_TABLE, ..BR_UNLESS, ..CATCH, ..CATCH_ALL_REF, ..CONST_I32, ..COPY,
       ..ClassField, ..ClosedWorld, ..CompileStatics, ..ConstDataPointer, ..ConstantOwner,
       ..ConstructorPartReference, ..DartFfiMemory, ..DartListBase, ..DeferredLoad, ..END_BLOCK,
       ..END_LOOP, ..END_TRY_TABLE, ..EXCEPTION_TAG_EXPORT, ..ExternalMemoryGetter,
       ..FieldAccessSite, ..FieldReference, ..FieldReferenceKind_getter,
       ..FieldReferenceKind_initializer, ..FieldReferenceKind_setter, ..FixedArity,
       ..FunctionTarget, ..HeldStrings, ..IMPLICIT_DEF, ..ImmutableWasmArray, ..InstanceConstant,
       ..Internal, ..InternalizedJSString, ..InvalidModule, ..JS_INTEROP_LIBRARY, ..KIND_ENTRY_GAP,
       ..KIND_ENTRY_UNDEF, ..KindFieldTable, ..LOOP, ..Late, ..LinkedHashMap, ..LinkedHashSet,
       ..LoweredPrimitive, ..MOImm, ..MachineInstr, ..ModuleBytes, ..NirArgument, ..NirBinding,
       ..NirBody, ..NirBoundscheck, ..NirCFunction, ..NirCall, ..NirConst, ..NirEnter,
       ..NirForeignCall, ..NirForeignImport, ..NirGCPreserveBegin, ..NirGCPreserveEnd, ..NirGlobal,
       ..NirGlobalRead, ..NirGoto, ..NirGotoIfNot, ..NirInvoke, ..NirInvokeModify, ..NirLeave,
       ..NirLoopInfo, ..NirNew, ..NirNothing, ..NirPhi, ..NirPhiC, ..NirPi, ..NirPopException,
       ..NirReturn, ..NirSSA, ..NirStmt, ..NirTheException, ..NirThrowUndefIfNot, ..NirUnreachable,
       ..NirUpsilon, ..NirValue, ..NirWorld, ..NoCounterpart, ..OpenTypeTables, ..ProgramError,
       ..REMADE_POINTER_FIELDS, ..RecordArity, ..RecordCheckRecordType, ..RecordConstructor,
       ..RecordEquals, ..RecordHashCode, ..RecordMasqueradedRuntimeType, ..RecordMember,
       ..RecordMemberReference, ..RecordRuntimeType, ..RecordToString, ..Reference, ..Rejection,
       ..RejectionError, ..RunTimeArity, ..SKIPPED, ..STANDALONE_EMBEDDER_MODULE, ..STMTS,
       ..SelectorReference, ..SetfieldMessage, ..SetfieldNoField, ..SetfieldRaise, ..StringObject,
       ..THROW_REF, ..TRIM_RESET_FIELDS, ..TRY_TABLE, ..TYPENAME_CACHES, ..TreeNode_no_offset,
       ..TupleRecordArray, ..TypeFlowMetadata, ..UNREACHABLE, ..UnionFind, ..Unquarantined,
       ..WASM_LIBRARY, ..WASM_OPCODE_CATCH, ..WASM_OPCODE_CATCH_ALL_REF, ..WASM_STORAGE_TYPES,
       ..WasmArray, ..WasmArrayLiteral, ..WasmEqRef, ..WasmExternRef, ..WasmF32, ..WasmF64,
       ..WasmI16, ..WasmI32, ..WasmI64, ..WasmI8, ..WasmV128, .._holds_back, .._jl_symbol,
       .._jt_show, .._runtime_written_holder, .._unowned_memory, ..applicable_cache,
       ..applies_tuple, ..apply_type_cache, ..apply_type_folds, ..apply_type_operands,
       ..atomic_access_plain, ..bigfloat_constant_limbs, ..bigint_constant_field,
       ..boxed_record_class, ..build_nir, ..c_abi_type, ..cached_stackify, ..cfunction_pointer,
       ..check_emitted_type, ..class_field_type, ..class_implemented_types,
       ..class_instance_fields, ..class_is_abstract, ..class_is_set_field, ..class_superclass,
       ..class_supertypes, ..classes_by_text, ..classes_without_field, ..closed_world_classes,
       ..code_generator_no_counterpart_rejection, ..concrete_class_ids, ..concrete_classes,
       ..constant_provenance, ..constant_unmade, ..covering_tuple, ..datatype_hash,
       ..declared_type_unheld, ..define_cyclic_scc_in_module, ..divti3, ..egal_by_identity,
       ..emit_phi_incoming!, ..ensure_cyclic_scc_constant, ..fatal_stop, ..field_may_be_null,
       ..field_receiver_classes, ..field_selector_calls, ..flat_element, ..format_foreign_call,
       ..generic_memory_elsize, ..global_reference_provenance, ..holds_reference,
       ..identity_hash_field_holder, ..image_field, ..image_slot!, ..is_interface_class_type,
       ..jl_current_exception, ..jl_egal, ..jl_egal_host_references, ..jl_egal_unionall,
       ..jl_enter_scope, ..jl_error, ..jl_escape_excstack, ..jl_escaped_bt_data,
       ..jl_excstack_bt_data, ..jl_excstack_slot_t, ..jl_excstack_state, ..jl_f_current_scope,
       ..jl_field_names, ..jl_genericmemory_owner_arm, ..jl_get_atomic_order, ..jl_land_excstack,
       ..jl_object_id_high, ..jl_object_id_identity_arm, ..jl_object_id_low, ..jl_push_excstack,
       ..jl_restore_excstack, ..jl_rethrow, ..jl_rethrow_other, ..jl_set_scope,
       ..jl_subtype_typeof, ..jl_type_error, ..jl_type_text, ..jl_typename_hash_high,
       ..jl_typename_hash_low, ..jl_undefined_var_error, ..julia_text, ..kind_field_table,
       ..kind_table_fields, ..late_assigned, ..libjulia_func, ..libjulia_ports, ..locate_rejection,
       ..lowered_primitive, ..managed_pointer, ..memory_constant_object, ..memory_kind_known, ..memory_slots, ..memory_stride,
       ..memory_owner, ..memoryref_union_classes, ..modti3, ..module_binding_object_table,
       ..module_binding_table, ..module_global_pairs, ..module_parent_field, ..new_struct_classes,
       ..nir_argument_type, ..nir_binding, ..nir_binding_initializer, ..nir_binding_is_constant,
       ..nir_binding_value, ..nir_body_of, ..nir_callee, ..nir_carries_data, ..nir_const_type,
       ..nir_enters_scope, ..nir_foreign_import, ..nir_foreign_operands, ..nir_intrinsified,
       ..nir_invoke_target, ..nir_known_callee, ..nir_libjulia_func, ..nir_method_nargs,
       ..nir_bytes_read, ..nir_operands, ..nir_parameter_types, ..nir_reads_exception_stack, ..nir_return_type,
       ..nir_runtime_member, ..nir_runtime_port_key, ..nir_setglobal_ref, ..nir_statement_frames,
       ..nir_tuple_type, ..nir_used_statements, ..nir_value_type, ..nir_vararg_call_tuple,
       ..nir_vararg_packing, ..no_counterpart_rejection, ..object_pointer_base, ..open_tuple_holds,
       ..open_type_tables, ..open_type_value_kinds, ..own_tuple_class, ..primitive_register,
       ..reads_undefined, ..record_arities, ..record_member_tests, ..record_typeof,
       ..record_typeof_message, ..record_typeof_unmade, ..register_constant_class, ..reject!,
       ..run_time_type_value!, ..sd_get, ..setfield_order, ..setfield_raise, ..spec_name_valid,
       ..stored_inline, ..tested_type, ..throw_atomic_error, ..throw_bounds_error,
       ..throw_divide_error, ..throw_field_error, ..throw_field_name_error,
       ..throw_invalid_memory_size, ..throw_method_error, ..throw_out_of_memory,
       ..throw_undef_ref_error, ..told_by_class, ..top_held_classes,
       ..translator_no_counterpart_rejection, ..tuple_record_arity, ..tuple_record_class,
       ..tuple_type_rows, ..type_expand_integer, ..type_operand_values, ..type_promote_integer,
       ..type_value_class, ..type_value_entries, ..type_value_unmade, ..typename_cache_pruned,
       ..types_equal_cache, ..types_equal_identity_premise, ..udivti3, ..uf_add!, ..uf_find!,
       ..uf_union!, ..umodti3, ..unionall_class, ..verify_nir_foreign_calls, ..wasm_opt_level_flag,
       ..zero_bits
import Base: @nospecializeinfer
import Core: MethodInstance
import ..LLVM
import ..Runtime
import ..WasmBuilder
# ---- end of Dart2Wasm's imports ----
@quarantine pin"pkg/dart2wasm/lib/translator.dart:44 util" "dart2wasm imports util.dart under the prefix util; a prefix is a module in Julia" Core.Module module Util
# ---- Util's imports, written by dev/skeleton.jl write ----
import ...@parity, ...ClassField, ...Internal, ...NirConst, ...NirWorld, ...NoCounterpart,
       ...nir_body_of, ...no_counterpart_rejection, ...program_export_name, ...reject!
import ..Dart2Wasm
# ---- end of Util's imports ----
end
@quarantine pin"pkg/dart2wasm/lib/compile.dart:45 js" "dart2wasm's compile imports js/runtime_generator.dart under the prefix js; a prefix is a module in Julia" Core.Module module JS
# ---- JS's imports, written by dev/skeleton.jl write ----
import ...@parity, ...Internal, ...JS_STRING_BUILTINS_MODULE, ...nir_js_sites, ...reject!
import ..Dart2Wasm
# ---- end of JS's imports ----
end
end

