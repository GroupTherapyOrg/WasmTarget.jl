# The functions the code generator lowers at their call: one table, the one answer to whether a call is
# lowered in place (lowered_primitive, src/julia/nir.jl), read by every recogniser of src/intrinsics.jl, by
# the closed world's NIR (nir_intrinsified) and by its inference (the WasmInterpreter's leaves, which it
# never infers a body of). Loaded after the ports, whose runtime functions it names.

"""
    LOWERED_PRIMITIVES

Every function the code generator lowers at its call, each a `LoweredPrimitive`: the function, the
intrinsifier's arm that lowers it (a method of `generate_static_intrinsic` taking the row, src/intrinsics.jl),
the operation of that arm, and the declared return type its native body's answer lies in. A function that
is no row is compiled from its body; a row's body never is, and the closed world never infers it.

precedent(julia: Compiler/src/tfuncs.jl:2759 builtin_tfunction, Julia's one table of the builtins whose calls
inference answers without a body, each by its tfunc; dart: the intrinsifier's lookup of dart:_wasm's external
members, intrinsics.dart:401 StaticIntrinsic._lookup). Julia's differs: its builtins have no Julia body, where
each row here has a native one, Julia's evaluation of it, so the row names the function.
"""
@quarantine pin"precedent(dart: pkg/dart2wasm/lib/intrinsics.dart:103 StaticIntrinsic)" "dart keeps one enum of the external members its intrinsifier lowers, and Julia one table of the builtins whose calls inference answers without a body; a function the code generator lowers at its call has a native body, so the table names it" Core.Tuple const LOWERED_PRIMITIVES::Tuple{Vararg{LoweredPrimitive}} = (
    # a String's data (src/julia/wasm_array.jl), the string_data arm
    LoweredPrimitive(wasm_string_length, :string_data, :length, Core.Int),
    LoweredPrimitive(wasm_string_codeunit, :string_data, :codeunit, Core.UInt8),
    LoweredPrimitive(wasm_string_write!, :string_data, :write, Core.Nothing),
    LoweredPrimitive(wasm_string_alloc, :string_data, :alloc, Core.String),
    LoweredPrimitive(wasm_string_copy!, :string_data, :copy, Core.Nothing),
    LoweredPrimitive(wasm_string_memory, :string_data, :memory, Core.Memory{Core.UInt8}),
    LoweredPrimitive(wasm_memory_string, :string_data, :string, Core.String),
    LoweredPrimitive(wasm_symbol_name, :string_data, :symbol_name, Core.String),
    # a Symbol's symbol-table fields, the symbol_data arm
    LoweredPrimitive(wasm_symbol_new, :symbol_data, :new, Core.Symbol),
    LoweredPrimitive(wasm_symbol_hash, :symbol_data, :hash, Core.UInt64),
    LoweredPrimitive(wasm_symbol_child, :symbol_data, :child, Union{Core.Nothing,Core.Symbol}),
    LoweredPrimitive(wasm_symbol_set_child!, :symbol_data, :set_child, Core.Nothing),
    # dart:_wasm's operations on a wasm array, the wasm_array arm
    LoweredPrimitive(wasm_array_new, :wasm_array, :new, WasmArray),
    LoweredPrimitive(wasm_array_write!, :wasm_array, :write, Core.Nothing),
    LoweredPrimitive(wasm_array_length, :wasm_array, :length, Core.Int),
    LoweredPrimitive(wasm_array_read, :wasm_array, :read, Core.Int32),
    LoweredPrimitive(wasm_array_read_unsigned, :wasm_array, :read_unsigned, Core.Int),
    # a memory's data, the memory_data arm
    LoweredPrimitive(wasm_memory_copy!, :memory_data, :copy, Core.Nothing),
    LoweredPrimitive(wasm_memory_unset!, :memory_data, :unset, Core.Nothing),
    LoweredPrimitive(wasm_memory_fill!, :memory_data, :fill, Core.Nothing),
    LoweredPrimitive(wasm_memory_overlaps, :memory_data, :overlaps, Core.Bool),
    LoweredPrimitive(wasm_memory_data_root, :memory_data, :root, Core.Any),
    # a managed pointer's parts, the pointer_query arm
    LoweredPrimitive(wasm_pointer_based, :pointer_query, :based, Core.Bool),
    LoweredPrimitive(wasm_pointer_same_base, :pointer_query, :same_base, Core.Bool),
    LoweredPrimitive(wasm_pointer_direct, :pointer_query, :direct, Core.Bool),
    LoweredPrimitive(wasm_pointer_memory, :pointer_query, :memory, Core.GenericMemory),
    LoweredPrimitive(wasm_pointer_offset, :pointer_query, :offset, Core.UInt),
    LoweredPrimitive(wasm_pointer_extent, :pointer_query, :extent, Core.Int),
    LoweredPrimitive(wasm_pointer_copy!, :pointer_query, :copy, Core.Nothing),
    LoweredPrimitive(wasm_pointer_one_storage, :pointer_query, :one_storage, Core.Bool),
    # module linear memory staging primitives (src/julia/linear_memory.jl), the linear_memory arm
    LoweredPrimitive(linear_mem_byte_length, :linear_memory, :byte_length, Core.Int32),
    LoweredPrimitive(linear_mem_ensure!, :linear_memory, :ensure, Core.Int32),
    LoweredPrimitive(linear_mem_store_f32!, :linear_memory, :store_f32, Core.Nothing),
    LoweredPrimitive(linear_mem_load_f32, :linear_memory, :load_f32, Core.Float32),
    LoweredPrimitive(linear_mem_store_f64!, :linear_memory, :store_f64, Core.Nothing),
    LoweredPrimitive(linear_mem_load_f64, :linear_memory, :load_f64, Core.Float64),
    LoweredPrimitive(linear_mem_store_i32!, :linear_memory, :store_i32, Core.Nothing),
    LoweredPrimitive(linear_mem_load_i32, :linear_memory, :load_i32, Core.Int32),
    LoweredPrimitive(linear_mem_store_i64!, :linear_memory, :store_i64, Core.Nothing),
    LoweredPrimitive(linear_mem_load_i64, :linear_memory, :load_i64, Core.Int64),
    LoweredPrimitive(linear_mem_store_u16!, :linear_memory, :store_u16, Core.Nothing),
    LoweredPrimitive(linear_mem_load_u16, :linear_memory, :load_u16, Core.UInt16),
    LoweredPrimitive(linear_mem_store_u8!, :linear_memory, :store_u8, Core.Nothing),
    LoweredPrimitive(linear_mem_load_u8, :linear_memory, :load_u8, Core.UInt8),
    LoweredPrimitive(linear_mem_fill_u8!, :linear_memory, :fill_u8, Core.Nothing),
    # Wasm SIMD128 primitives (src/julia/simd.jl), the simd arm
    LoweredPrimitive(wasm_f32x4, :simd, :f32x4, WasmV128),
    LoweredPrimitive(wasm_f32x4_splat, :simd, :f32x4_splat, WasmV128),
    LoweredPrimitive(wasm_f32x4_extract, :simd, :f32x4_extract, Core.Float32),
    LoweredPrimitive(wasm_f32x4_replace, :simd, :f32x4_replace, WasmV128),
    LoweredPrimitive(wasm_f32x4_add, :simd, :f32x4_add, WasmV128),
    LoweredPrimitive(wasm_f32x4_sub, :simd, :f32x4_sub, WasmV128),
    LoweredPrimitive(wasm_f32x4_mul, :simd, :f32x4_mul, WasmV128),
    LoweredPrimitive(wasm_f32x4_div, :simd, :f32x4_div, WasmV128),
    LoweredPrimitive(wasm_f32x4_min, :simd, :f32x4_min, WasmV128),
    LoweredPrimitive(wasm_f32x4_max, :simd, :f32x4_max, WasmV128),
    LoweredPrimitive(wasm_f32x4_abs, :simd, :f32x4_abs, WasmV128),
    LoweredPrimitive(wasm_f32x4_neg, :simd, :f32x4_neg, WasmV128),
    LoweredPrimitive(wasm_f32x4_sqrt, :simd, :f32x4_sqrt, WasmV128),
    LoweredPrimitive(wasm_f32x4_ceil, :simd, :f32x4_ceil, WasmV128),
    LoweredPrimitive(wasm_f32x4_floor, :simd, :f32x4_floor, WasmV128),
    LoweredPrimitive(wasm_f32x4_eq, :simd, :f32x4_eq, WasmV128),
    LoweredPrimitive(wasm_f32x4_ne, :simd, :f32x4_ne, WasmV128),
    LoweredPrimitive(wasm_f32x4_lt, :simd, :f32x4_lt, WasmV128),
    LoweredPrimitive(wasm_f32x4_gt, :simd, :f32x4_gt, WasmV128),
    LoweredPrimitive(wasm_f32x4_le, :simd, :f32x4_le, WasmV128),
    LoweredPrimitive(wasm_f32x4_ge, :simd, :f32x4_ge, WasmV128),
    LoweredPrimitive(wasm_f64x2, :simd, :f64x2, WasmV128),
    LoweredPrimitive(wasm_f64x2_splat, :simd, :f64x2_splat, WasmV128),
    LoweredPrimitive(wasm_f64x2_extract, :simd, :f64x2_extract, Core.Float64),
    LoweredPrimitive(wasm_f64x2_replace, :simd, :f64x2_replace, WasmV128),
    LoweredPrimitive(wasm_f64x2_add, :simd, :f64x2_add, WasmV128),
    LoweredPrimitive(wasm_f64x2_sub, :simd, :f64x2_sub, WasmV128),
    LoweredPrimitive(wasm_f64x2_mul, :simd, :f64x2_mul, WasmV128),
    LoweredPrimitive(wasm_f64x2_div, :simd, :f64x2_div, WasmV128),
    LoweredPrimitive(wasm_f64x2_min, :simd, :f64x2_min, WasmV128),
    LoweredPrimitive(wasm_f64x2_max, :simd, :f64x2_max, WasmV128),
    LoweredPrimitive(wasm_f64x2_abs, :simd, :f64x2_abs, WasmV128),
    LoweredPrimitive(wasm_f64x2_neg, :simd, :f64x2_neg, WasmV128),
    LoweredPrimitive(wasm_f64x2_sqrt, :simd, :f64x2_sqrt, WasmV128),
    LoweredPrimitive(wasm_v128_and, :simd, :v128_and, WasmV128),
    LoweredPrimitive(wasm_v128_or, :simd, :v128_or, WasmV128),
    LoweredPrimitive(wasm_v128_xor, :simd, :v128_xor, WasmV128),
    LoweredPrimitive(wasm_v128_not, :simd, :v128_not, WasmV128),
    LoweredPrimitive(wasm_v128_bitselect, :simd, :v128_bitselect, WasmV128),
    # dart's runtime getters of its type tables (src/runtime/common/type.jl), generateStaticGetterIntrinsic's
    LoweredPrimitive(Runtime._no_substitution_index, :static_getter, :no_substitution_index, Core.Int32),
    LoweredPrimitive(Runtime._type_row_displacement_offsets, :static_getter, :type_row_displacement_offsets, WasmArray{WasmI32}),
    LoweredPrimitive(Runtime._type_row_displacement_table, :static_getter, :type_row_displacement_table, WasmArray{WasmI32}),
    LoweredPrimitive(Runtime._type_row_displacement_subst_table, :static_getter, :type_row_displacement_subst_table, WasmArray{WasmI16}),
    # Julia's answers for the types those tables do not decide (src/julia/runtime/rtutils.jl OpenTypeTables)
    LoweredPrimitive(held_types, :static_getter, :held_types, Core.SimpleVector),
    LoweredPrimitive(open_type_rows, :static_getter, :open_type_rows, WasmArray{WasmI32}),
    LoweredPrimitive(open_type_bits, :static_getter, :open_type_bits, WasmArray{WasmI32}),
    LoweredPrimitive(first_open_row, :static_getter, :first_open_row, Core.Int32),
    # dart's static intrinsics whose member the runtime ports, each by dart's library, class and name (StaticIntrinsic.fromProcedure)
    LoweredPrimitive(Runtime.ClassID_get_id, :static_intrinsic, ("dart:_internal", "ClassID", "getID"), Core.Int32),
    LoweredPrimitive(Runtime._is_record_class_id, :static_intrinsic, ("dart:core", nothing, "_isRecordClassId"), Core.Bool),
    LoweredPrimitive(Runtime.unsafe_cast, :static_intrinsic, ("dart:_internal", nothing, "unsafeCast"), Core.Any),
    LoweredPrimitive(Runtime.get_identity_hash_field, :static_intrinsic, ("dart:_object_helper", nothing, "getIdentityHashField"), Core.Int64),
    LoweredPrimitive(Runtime.set_identity_hash_field, :static_intrinsic, ("dart:_object_helper", nothing, "setIdentityHashField"), Core.Nothing),
    # the runtime's other operations the intrinsifier writes, one arm each
    LoweredPrimitive(wasm_egal, :egal, nothing, Core.Bool),
    LoweredPrimitive(set_owner_identity_hash_field, :owner_identity_hash_field, nothing, Core.Nothing),
    LoweredPrimitive(Runtime._InterfaceType_class_id, :interface_type_class_id, nothing, Core.Int32),
    LoweredPrimitive(Runtime.Record__check_record_type, :check_record_type, nothing, Core.Bool),
    # dart:core's external StackTrace.current, bound to the target's patch at its call (KernelNodes.stackTraceCurrent)
    LoweredPrimitive(StackTrace_get_current, :stack_trace_current, nothing, StackTrace),
    LoweredPrimitive(jl_to_typeof, :to_typeof, nothing, Core.DataType),
    LoweredPrimitive(jl_typetagis, :typetagis, nothing, Core.Bool),
    LoweredPrimitive(jl_is_tuple_type, :is_tuple_type, nothing, Core.Bool),
    LoweredPrimitive(jl_is_type_type, :is_type_type, nothing, Core.Bool),
    LoweredPrimitive(jl_nothing_subtype_var_gap, :nothing_subtype_var_gap, nothing, Core.Bool),
    LoweredPrimitive(jl_new_unionall, :new_unionall, nothing, Core.UnionAll),
    LoweredPrimitive(jl_datatype_same_name, :datatype_same_name, nothing, Core.Bool),
    LoweredPrimitive(jl_type_text, :type_text, nothing, Core.String),
    LoweredPrimitive(jl_typename_is, :typename_is, nothing, Core.Bool),
    LoweredPrimitive(module_name_field, :module_field, :name, Core.Symbol),
    LoweredPrimitive(module_parent_field, :module_field, :parent, Union{Core.Nothing,Core.Module}),
    LoweredPrimitive(jl_typename_flags, :typename_field, :flags, Core.UInt8),
    LoweredPrimitive(jl_typename_n_uninitialized, :typename_field, :n_uninitialized, Core.Int32),
    LoweredPrimitive(jl_typename_names, :typename_field, :names, Core.SimpleVector),
    LoweredPrimitive(jl_typename_module, :typename_field, :module, Core.Module),
    LoweredPrimitive(jl_field_names, :typename_field, :field_names, Core.SimpleVector),
    LoweredPrimitive(jl_type_identity_premise, :type_identity_premise, nothing, Core.Bool),
    LoweredPrimitive(jl_datatype_hash_of, :datatype_hash_of, nothing, Core.UInt32),
    LoweredPrimitive(jl_object_id_low, :typename_field, :object_id_low, Core.UInt32),
    LoweredPrimitive(jl_object_id_high, :typename_field, :object_id_high, Core.UInt32),
    LoweredPrimitive(jl_typename_hash_low, :typename_field, :hash_low, Core.UInt32),
    LoweredPrimitive(jl_typename_hash_high, :typename_field, :hash_high, Core.UInt32),
    LoweredPrimitive(image_object_id, :image_object_id, nothing, Core.UInt64),
    LoweredPrimitive(module_binding_answers, :module_binding_answers, nothing, Core.UInt32),
    LoweredPrimitive(module_binding_object, :module_binding_object, nothing, Core.Binding),
    LoweredPrimitive(module_binding_held, :module_binding_held, nothing, Core.Bool),
    LoweredPrimitive(binding_partition_gap, :binding_partition_gap, nothing, Union{}),
)

"""
    check_lowered_primitives(table, lower) -> Int

The table's check, run when the package loads: each row's function appears once; each row's declared return
type holds what Julia's native inference gives its body at its method's signature (the answer the
WasmInterpreter gives its call, lib/WasmInterpreter typeinf_edge); each row's arm is a method of `lower`
(src/intrinsics.jl's generate_static_intrinsic) taking the row; and each such method's arm is some row's, so no
arm lowers a primitive the table lacks. Throws a `ConstructionViolation` naming every row and arm that fails.

precedent(julia: Compiler/src/tfuncs.jl:2759 builtin_tfunction, every builtin's call answered by a tfunc Julia
registers for it, a builtin with none failing Julia's build). Julia's differs: the rows are data, so the load
checks them against Julia's inference and the intrinsifier's methods.
"""
@quarantine pin"precedent(julia: Compiler/src/abstractinterpretation.jl:1966 abstract_call_builtin)" "Julia registers a tfunc for each builtin it answers without a body; the table's rows are data, so the load checks each against Julia's native inference and the intrinsifier's arms" Base.infer_return_type function check_lowered_primitives(table::Tuple{Vararg{LoweredPrimitive}}, @nospecialize(lower::Function), self_type::Type, args_type::Type)::Int
    local out = String[]
    local arm_sig(arm::Symbol) = Tuple{self_type, Val{arm}, LoweredPrimitive, Core.MethodInstance, args_type}
    for p in table
        count(q -> q.method === p.method, table) == 1 || push!(out, "$(p.f) is two rows")
        local native = Base.infer_return_type(p.f, Base.tuple_type_tail(p.method.sig))
        native <: p.returns || push!(out, "$(p.f) declares $(p.returns), where Julia's native inference of its body gives $native")
        hasmethod(lower, arm_sig(p.arm)) || push!(out, "$(p.f)'s arm $(p.arm) is no method of $lower taking the row")
    end
    for m in methods(lower)
        local sig = Base.unwrap_unionall(m.sig)
        length(sig.parameters) == 6 && sig.parameters[4] === LoweredPrimitive || continue
        local v = sig.parameters[3]
        v isa DataType && v <: Val && v.parameters[1] isa Symbol ||
            (push!(out, "the arm $(m.sig) takes a row but names no arm"); continue)
        any(p -> p.arm === v.parameters[1], table) || push!(out, "the arm $(v.parameters[1]) ($(m.file):$(m.line)) lowers no row of the table")
    end
    isempty(out) || throw(ConstructionViolation("LOWERED_PRIMITIVES", join(out, "; ")))
    return 0
end

# the table's assertion, run when the package loads, over the intrinsifier's arms
@quarantine pin"precedent(julia: Compiler/src/abstractinterpretation.jl:1966 abstract_call_builtin)" "the table of the functions lowered at their call is checked when the package loads, against Julia's native inference and the intrinsifier's arms" Base.Val construction_check(::Val{:LoweredPrimitives})::Int =
    check_lowered_primitives(LOWERED_PRIMITIVES, Dart2Wasm.generate_static_intrinsic, Dart2Wasm.Intrinsifier, Vector{NirValue})
