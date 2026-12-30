# dart2wasm's tests at the pin, ported with Julia as the ground truth (test/dart_tests.toml, dev/LEDGER.md
# D41): every case of test/smoke_corpus.jl's `dart_*` groups. A record holds the case's kind and nothing else: a
# test cannot hold an expected value (dev/CHARTER.md C3, the charter map's K3.1). The answer is native Julia's, computed
# afresh from the case's (name, f, args) every run (D3, never dart's value, never a value written here): the facts
# the dart test asserts as a tuple or a vector, each fact its own element so a wrong one names itself, and this file
# refuses at its load a record of any other shape. Each case's compile is judged by a property, never by a
# snapshot of where it stops today: it compiles, or it rejects located (Unported, Unquarantined or
# OutsideSubset; InvalidModule and Internal are WT's own bugs, and a raw exception fails). A case recorded :compiled must keep compiling, the ratchet that a
# port never loses ground; a case recorded :rejects may stop anywhere, so one lane's progress never turns
# another lane's landing red (the snapshot form did, 2026-10-28, the loop's oscillation), though it rejects at a
# definition not yet written, Unported or Unquarantined, located: it names its compile and the definition it
# reached stands in the pin table, where it points never pinned (A51E1); an InvalidModule or Internal there is
# WT's defect and fails. The ratchet grows
# when the corpus owner records a newly compiling case. A case whose compile gives a module runs it (the
# differential, test/runner.jl): both modules, codegen's and wasm-opt's, each fact of the answer === native
# Julia's, computed afresh; a module that answers otherwise is WT's bug, whatever the case's record. A case
# recorded :wt_bug is a known WT bug, a compile that rejects as Internal or InvalidModule, listed so the landing
# stays green while its owner fixes it, and it must stay one (A51E4): once fixed it fails until re-recorded; the
# list only shrinks, and grows only by a `Lowers-record:` line (L227). A :wt_bug never covers a module's
# answer: a module that answers otherwise than native always fails (A53E2, D9's why). A case recorded :unread
# compiles, and every fact of its answer the runner reads equals native's; a fact the runner cannot read yet (a
# type test/runner.jl does not marshal, or a reader WasmTarget rejects as Unported or Unquarantined) is the
# runner's own gap, named, never WT's; once every fact reads it fails until re-recorded :compiled. A case recorded :outside stands outside the strict subset by
# Julia's verifier (D61), and must keep rejecting as OutsideSubset. A failing case prints its outcome, the
# rejection's own text among it (A51E9). Native Julia's answer does not depend on
# WasmTarget's code, so it runs for each case whose group text or record the change adds or edits against
# CHECK_BASE (dev/check.sh's base, origin/wt2 by default; HEAD~1 under dev/ship.sh), proving a new or edited
# case runs natively to its answer when it is written. A base that holds no corpus runs every native answer, and so does the
# whole run beside the landings: a change to a definition several groups share (a helper, a struct) edits
# other groups' answers while its group text alone differs, and the whole run proves them all.
#
# Under WT_LANDING_CORE=1 (dev/check.sh sets it) the landing compiles nothing: it checks every case's record and
# proves the native answer of every case the change adds or edits, and runs no module, so the landing's cost is
# fixed whatever a commit adds (the oscillation's rule 2: a batch of 220 ported cases compiled in the landing put
# its shard at 121 s). A fixed core of first cases compiled in the landing was the check's floor, its one file 37.7
# s of a 122-s path, and split across files each shard paid WasmTarget's compile paths again (cb339987, red at
# 150 s, 2026-11-01). The whole corpus, every case compiled and every module run in node, wasm-opt's beside
# codegen's, goes beside the landings on wt2's head (without the variable, dev/corpus.sh), its red the next
# landing's first item.
using Test, WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
isdefined(Main, :_wt_instructions) || Base.include(Main, joinpath(@__DIR__, "..", "instructions.jl"))

# the corpus's `dart_*` groups, from test/DartCorpus's precompiled image (test/DartCorpus/load.jl)
include(joinpath(@__DIR__, "..", "DartCorpus", "load.jl"))
const DART_GROUPS = filter(g -> startswith(first(g), "dart_"), DartCorpus.GROUPS)

# the text the change is measured against: the file at CHECK_BASE, followed across a rename by git's own rename
# detection (a move leaves its records unchanged), or "" where the base holds none. A test reads no history (spec v17
# Z4): the process that runs it hands the base, made by its own git, as WT_BASE_TREE (the base's test/ under `tree`, and
# `renames`, git diff -M --name-status base..HEAD): dev/check.sh and the climb's src_run. With none handed, the base
# holds nothing, and every native answer runs
const _DART_BASE_TREE = get(ENV, "WT_BASE_TREE", "")
function _dart_at_base(path::String)::String
    isempty(_DART_BASE_TREE) && return ""
    local rn = joinpath(_DART_BASE_TREE, "renames")
    local m = isfile(rn) ? match(Regex("^R\\d*\\t(\\S+)\\t\\Q$(path)\\E\$", "m"), read(rn, String)) : nothing
    local was = joinpath(_DART_BASE_TREE, "tree", m === nothing ? path : String(m[1]))
    return isfile(was) ? read(was, String) : ""
end

# each dart group's text in the corpus: its definitions since the group before and its case list, every
# block of a group joined (a group may stand twice)
function _dart_group_texts(text::String)::Dict{String,String}
    local out = Dict{String,String}()
    local start = findfirst("# ---- dart2wasm's tests at the pin, tests/web/wasm", text)
    start === nothing && return out
    local block = IOBuffer()
    local group = ""
    for l in eachline(IOBuffer(SubString(text, first(start))))
        println(block, l)
        local m = match(r"^_g\(\"(dart_[^\"]+)\"", l)
        m === nothing || (group = m[1])
        if l == "])" && !isempty(group)
            out[group] = get(out, group, "") * String(take!(block))
            group = ""
        end
    end
    return out
end

# each record's line in this file's table, by its case
_dart_record_lines(text::String)::Dict{String,String} =
    Dict(String(m[1]) => String(m[2]) for m in eachmatch(r"^\s*\"(dart_[^\"]+)\" => (.*)$"m, text))

# the cases whose native run the change can affect: its group's text or its record differs from the base's
const DART_NATIVE_DUE = let base_c = _dart_group_texts(_dart_at_base("test/smoke_corpus.jl")),
                            head_c = _dart_group_texts(read(joinpath(@__DIR__, "..", "smoke_corpus.jl"), String)),
                            base_r = _dart_record_lines(_dart_at_base("test/src/dart_tests.jl")),
                            head_r = _dart_record_lines(read(joinpath(@__DIR__, "dart_tests.jl"), String))
    Set{String}(key for (key, rec) in head_r
                if get(base_r, key, nothing) != rec || get(base_c, first(split(key, '/')), nothing) != get(head_c, first(split(key, '/')), ""))
end


# a case outside the strict subset (D61): Julia's verifier's verdict, recorded by the kind of each error
# it reports (WasmTarget.TrimErrorKind), which names no line of the corpus and no printed operand type
# (those vary with what inference cached before, `n::Int64` after a native run and `n::Any` before one)
const _Outside = Tuple{Symbol,Vector{WasmTarget.TrimErrorKind}}
_outside(kinds::WasmTarget.TrimErrorKind...) = (:outside, collect(kinds))

# each case: the rejection its compile gives today, `"<group>/<case>" => :<kind>`, one line each
# a case whose compile returns a module records :compiled, its modules run against native
# The records are data: the lines below, read by _dart_record_lines into _DART_RECORDS, each case's kind read from
# its text. It stays a Dict literal so L227 and L242 read the records with Julia's parser, and @static drops it
# before lowering.
@static if false
const DART_CASES = Dict{String,Symbol}(
    # tests/web/wasm
    "dart_web_wasm/assertion_failure_message" => :rejects,
    "dart_web_wasm/boxed_value_tearoff" => :compiled,
    "dart_web_wasm/closure_hash_code" => :rejects,
    "dart_web_wasm/constructor_tearoff" => :rejects,
    "dart_web_wasm/constructor" => :rejects,
    "dart_web_wasm/flutter_regress_152029" => :rejects,
    "dart_web_wasm/inlining" => :rejects,
    "dart_web_wasm/issue_54926" => :compiled,
    "dart_web_wasm/issue_56234" => :rejects,
    "dart_web_wasm/lazy_const_record" => :rejects,
    "dart_web_wasm/lazy_static_number_initializer_regression" => :compiled,
    "dart_web_wasm/no_omit_error_details" => :rejects,
    "dart_web_wasm/regress_54794" => :compiled,
    "dart_web_wasm/regress_59782" => :rejects,
    "dart_web_wasm/regress_59840" => :compiled,
    "dart_web_wasm/regress_62273" => :rejects,
    "dart_web_wasm/regress_63454" => :rejects,
    "dart_web_wasm/regress_63747" => :rejects,
    "dart_web_wasm/static_dispatch_pragma" => :rejects,
    "dart_web_wasm/unreachable_selector_implementation" => :rejects,
    "dart_web_wasm/function_apply" => :rejects,
    # tests/language
    "dart_language/flutter_regession_151473" => :rejects,
    # runner gap: it compiles since f05b2fa8; its call takes a String, which test/runner.jl marshals once its
    # String-from-code-units port lands, and each element's reader rejects located at dart2wasm/lib/types.dart:527
    # Types.emitAsCheck (a check against Int64 needs the runtime's _asSubtype, wt3-runtime's queue)
    "dart_language/local_null_initialization" => :compiled,
    "dart_language/record_literal" => :rejects,
    "dart_language/record_type" => :rejects,
    "dart_language/regress_54994" => :compiled,
    "dart_language/regression_55741" => :compiled,
    "dart_language/if_and" => :compiled,
    "dart_language/if_dangling_else" => :rejects,
    "dart_language/if_if" => :rejects,
    "dart_language/if_nested_if" => :rejects,
    "dart_language/return_in_loop" => :compiled,
    "dart_language/return_skip_expression" => :compiled,
    "dart_language/return_this_type" => :compiled,
    "dart_language/bool_bool" => :rejects,
    "dart_language/bool_check_strong" => :rejects,
    "dart_language/bool_condition_check_strong" => :rejects,
    "dart_language/identity_closure2" => :compiled,
    "dart_language/identity_closure" => :rejects,
    "dart_language/identity_const" => :rejects,
    "dart_language/identity_identical" => :rejects,
    "dart_language/identity_mint_identical" => :compiled,
    "dart_language/identity_nan_identical" => :compiled,
    "dart_language/identity_strict_equal" => :rejects,
    "dart_language/double_literals_double_literal_coercion" => :rejects,
    "dart_language/double_literals_implicit_double_context" => :rejects,
    # the structural tests of pkg/dart2wasm/test/ir_tests and tests/web/wasm
    "dart_structural/hello" => :rejects,
    "dart_structural/always_throws" => :rejects,
    "dart_structural/constant_string_ops" => :rejects,
    "dart_structural/math_min_max" => :rejects,
    "dart_structural/globals" => :rejects,
    "dart_structural/try_blocks" => :rejects,
    "dart_structural/type_brand" => :rejects,
    "dart_structural/large_const_set" => :rejects,
    "dart_structural/long_string_import" => :rejects,
    "dart_structural/source_map_simple" => :rejects,
    # tests/language/nnbd/
    "dart_nnbd/flow_analysis_boolean_parameter" => :rejects,
    "dart_nnbd/flow_analysis_demotion_and_type_of_interest_promotion" => :rejects,
    "dart_nnbd/flow_analysis_expr_property_not_promoted" => :compiled,
    "dart_nnbd/flow_analysis_identical" => :compiled,
    "dart_nnbd/flow_analysis_issue43093" => :rejects,
    "dart_nnbd/flow_analysis_late_var_assigned_in_try" => :rejects,
    "dart_nnbd/flow_analysis_late_var_used_before_assignment_in_local_function_ok" => :compiled,
    "dart_nnbd/flow_analysis_late_var_used_before_assignment_in_loop" => :rejects,
    "dart_nnbd/flow_analysis_late_var_used_before_assignment_in_switch" => :rejects,
    "dart_nnbd/flow_analysis_local_boolean_defeated_by_assignment" => :rejects,
    "dart_nnbd/flow_analysis_local_boolean_defeated_by_capture" => :rejects,
    "dart_nnbd/flow_analysis_local_boolean_does_not_detect_aliases" => :compiled,
    "dart_nnbd/flow_analysis_local_boolean_expression_types" => :rejects,
    "dart_nnbd/flow_analysis_local_boolean_implicitly_typed_new" => :rejects,
    "dart_nnbd/flow_analysis_local_boolean_join_equivalent" => :rejects,
    "dart_nnbd/flow_analysis_local_boolean_logical_op" => :rejects,
    "dart_nnbd/flow_analysis_local_boolean_null" => :compiled,
    "dart_nnbd/flow_analysis_local_boolean_promoted_on_assignment" => :rejects,
    "dart_nnbd/flow_analysis_local_boolean_promoted" => :compiled,
    "dart_nnbd/flow_analysis_local_boolean" => :rejects,
    "dart_nnbd/flow_analysis_local_boolean_try_finally" => :rejects,
    "dart_nnbd/flow_analysis_local_boolean_undefeated_by_assignment" => :rejects,
    "dart_nnbd/flow_analysis_null_shorting_in_cascade" => :rejects,
    "dart_nnbd/flow_analysis_null_shorting_in_conditional" => :compiled,
    "dart_nnbd/flow_analysis_postfix_increment_decrement" => :compiled,
    "dart_nnbd/flow_analysis_this_not_promoted" => :compiled,
    "dart_nnbd/flow_analysis_this_property_not_promoted" => :compiled,
    "dart_nnbd/flow_analysis_unreachable_via_expr_property" => :rejects,
    "dart_nnbd/flow_analysis_unreachable_via_getter_get" => :rejects,
    "dart_nnbd/flow_analysis_unreachable_via_invocation" => :rejects,
    "dart_nnbd/flow_analysis_unreachable_via_never" => :rejects,
    "dart_nnbd/flow_analysis_unreachable_via_promotion" => :rejects,
    "dart_nnbd/flow_analysis_unreachable_via_this_property" => :rejects,
    "dart_nnbd/flow_analysis_unreachable_via_this" => :rejects,
    "dart_nnbd/flow_analysis_unreachable_via_variable_get" => :rejects,
    "dart_nnbd/flow_analysis_unreachable_via_variable_property" => :rejects,
    "dart_nnbd/flow_analysis_variable_property_not_promoted" => :compiled,
    "dart_nnbd/flow_analysis_write_promoted_value_in_loop" => :rejects,
    "dart_nnbd/flow_analysis_write_promoted_value_in_switch" => :compiled,
    "dart_nnbd/flow_analysis_write_promoted_value_in_try" => :rejects,
    "dart_nnbd/type_promotion_assignment_inference_after_null_check" => :rejects,
    "dart_nnbd/type_promotion_conditional_both" => :rejects,
    "dart_nnbd/type_promotion_do_condition_is_not_type" => :rejects,
    "dart_nnbd/type_promotion_do_outer_is_type" => :rejects,
    "dart_nnbd/type_promotion_for_outer_is_type" => :compiled,
    "dart_nnbd/type_promotion_function_expression_is_type_mutated_in_closure" => :rejects,
    "dart_nnbd/type_promotion_function_expression_is_type" => :rejects,
    "dart_nnbd/type_promotion_function_expression_outer_is_type_assigned_outside" => :rejects,
    "dart_nnbd/type_promotion_if_is_not_type" => :compiled,
    "dart_nnbd/type_promotion_if_is_type" => :compiled,
    "dart_nnbd/type_promotion_logical_or_throw" => :rejects,
    "dart_nnbd/type_promotion_promoted_lhs_used_as_assignment_context" => :compiled,
    "dart_nnbd/type_promotion_try_catch_assigned_body" => :rejects,
    "dart_nnbd/type_promotion_try_catch_catch_finally_outer_is_type" => :rejects,
    "dart_nnbd/type_promotion_try_catch_is_not_type_exit_body_catch" => :rejects,
    "dart_nnbd/type_promotion_try_catch_is_not_type_exit_body" => :compiled,
    "dart_nnbd/type_promotion_try_finally_outer_is_type_assigned_body" => :compiled,
    "dart_nnbd/type_promotion_try_finally_outer_is_type_assigned_finally" => :compiled,
    "dart_nnbd/type_promotion_while_condition_false" => :rejects,
    "dart_nnbd/type_promotion_while_condition_true" => :compiled,
    "dart_nnbd/static_errors_equals_parameter_made_nullable_at_invoke" => :rejects,
    "dart_nnbd/static_errors_implicit_downcasts" => :rejects,
    "dart_nnbd/static_errors_non_null_assertion" => :rejects,
    "dart_nnbd/static_errors_not_assigned_local_if_then_else" => :compiled,
    "dart_nnbd/static_errors_not_assigned_local_try_catch_body_catch" => :rejects,
    "dart_nnbd/static_errors_not_assigned_local_while_true_break_after" => :compiled,
    "dart_nnbd/static_errors_nullable_function_types" => :compiled,
    "dart_nnbd/static_errors_super_equals_allows_null" => :rejects,
    "dart_nnbd/static_errors_this_reference_in_late_field" => :rejects,
    "dart_nnbd/static_errors_throw_of_invalid_type" => :rejects,
    "dart_nnbd/static_errors_unchecked_use_of_nullable" => :rejects,
    "dart_nnbd/static_errors_unchecked_use_of_nullable_cascaded" => :rejects,
    "dart_nnbd/boolean_conversion_boolean_conversion_strong" => :rejects,
    "dart_nnbd/const_potentially_constant_types" => :rejects,
    "dart_nnbd/const_regress43281" => :rejects,
    "dart_nnbd/constant_null_safety_mode" => :rejects,
    "dart_nnbd/inference_variables_initialized_to_null" => :rejects,
    "dart_nnbd/is_type_test_null_is" => :rejects,
    "dart_nnbd/late_chained_assignment" => :rejects,
    "dart_nnbd/late_covariant_instance_field" => :rejects,
    "dart_nnbd/late_dynamic_instance_field" => :rejects,
    "dart_nnbd/late_generic_covariant_instance_field" => :rejects,
    "dart_nnbd/late_instance_field_initializers" => :rejects,
    "dart_nnbd/never_never_null_assignability_strong" => :rejects,
    "dart_nnbd/normalization_type_object_normalization" => :rejects,
    "dart_nnbd/required_named_parameters_missing_required_argument_dynamic" => :rejects,
    "dart_nnbd/required_named_parameters_required_named_args_strong" => :rejects,
    "dart_nnbd/required_named_parameters_required_named_args" => :rejects,
    "dart_nnbd/resolution_issue41479" => :rejects,
    "dart_nnbd/resolution_null_assertion_null_type" => :rejects,
    "dart_nnbd/subtyping_function_type_required_params" => :rejects,
    "dart_nnbd/subtyping_regress41272" => :rejects,
    "dart_nnbd/subtyping_type_casts_strong" => :rejects,
    "dart_nnbd/syntax_cascade_nullcheck" => :rejects,
    "dart_nnbd/syntax_class_member_declarations" => :compiled,
    "dart_nnbd/syntax_late_modifier_bug_39658" => :rejects,
    "dart_nnbd/syntax_late_modifier_edge_cases" => :rejects,
    "dart_nnbd/syntax_late_modifier_final_field" => :rejects,
    "dart_nnbd/syntax_late_modifier_final_local_var" => :rejects,
    "dart_nnbd/syntax_late_modifier_global_var" => :rejects,
    "dart_nnbd/syntax_late_modifier_local_var" => :rejects,
    "dart_nnbd/syntax_late_modifier_non_final_field" => :rejects,
    "dart_nnbd/syntax_late_modifier_runtime_error" => :rejects,
    "dart_nnbd/syntax_late_modifier_static_field" => :rejects,
    "dart_nnbd/syntax_late_modifier_static_final_field" => :rejects,
    "dart_nnbd/syntax_late_modifier" => :rejects,
    "dart_nnbd/syntax_non_null_assertion" => :rejects,
    "dart_nnbd/syntax_null_assertion_ambiguous" => :rejects,
    "dart_nnbd/syntax_nullable_type_ambiguous" => :rejects,
    "dart_nnbd/syntax_nullable_type" => :rejects,
    "dart_nnbd/syntax_required_modifier" => :compiled,
    "dart_nnbd/syntax_required_modifier_dynamic_error" => :rejects,
    "dart_nnbd/type_equality_function_type_equality" => :rejects,
    "dart_nnbd/type_equality_generic_function_type_equality" => :rejects,
    "dart_nnbd/type_equality_regress42246" => :rejects,
    "dart_nnbd/type_object_equality" => :rejects,
    # tests/language/patterns/
    "dart_patterns/call_tear_off" => :rejects,
    "dart_patterns/cast_from_dynamic" => :rejects,
    "dart_patterns/exhaustiveness_cast" => :rejects,
    "dart_patterns/exhaustiveness_extension_type" => :rejects,
    "dart_patterns/exhaustiveness_fallback" => :compiled,
    "dart_patterns/exhaustiveness_issue52048" => :rejects,
    "dart_patterns/exhaustiveness_list_constant" => :rejects,
    "dart_patterns/exhaustiveness_nullable_cast" => :rejects,
    "dart_patterns/exhaustiveness_restrictive_cast_pattern_3_2" => :rejects,
    "dart_patterns/exhaustiveness_restrictive_cast_pattern_error" => :rejects,
    "dart_patterns/exhaustiveness_sealed_cast_3_2" => :rejects,
    "dart_patterns/exhaustiveness_sealed_cast_error" => :rejects,
    "dart_patterns/exhaustiveness_unsound_cast_3_2" => :rejects,
    "dart_patterns/flow_analysis_boolean_condition" => :compiled,
    "dart_patterns/flow_analysis_list_pattern_with_nullable_list_scrutinee" => :rejects,
    "dart_patterns/flow_analysis_null_check_in_guard" => :rejects,
    "dart_patterns/flow_analysis_pattern_assignment_lookahead" => :rejects,
    "dart_patterns/guard_capture" => :rejects,
    "dart_patterns/guard_scope" => :rejects,
    "dart_patterns/identifier_when_not" => :rejects,
    "dart_patterns/implicit_instantiation" => :rejects,
    "dart_patterns/int_to_double" => :compiled,
    "dart_patterns/invalid_inside_unary_pattern_parentheses" => :compiled,
    "dart_patterns/issue_52439" => :rejects,
    "dart_patterns/issue52409" => :rejects,
    "dart_patterns/issue54559" => :rejects,
    "dart_patterns/non_interface_object_pattern" => :compiled,
    "dart_patterns/nullable_object_pattern" => :rejects,
    "dart_patterns/object_pattern_inference" => :rejects,
    "dart_patterns/primitive_switch" => :rejects,
    "dart_patterns/record_type_object_pattern" => :compiled,
    "dart_patterns/regress_59613" => :rejects,
    "dart_patterns/relational_pattern_expression_precedence" => :compiled,
    "dart_patterns/schema" => :rejects,
    "dart_patterns/shared_case_variable" => :rejects,
    "dart_patterns/switch_case_scope" => :rejects,
    "dart_patterns/type_question_before_when" => :rejects,
    "dart_patterns/version_2_29_changes" => :rejects,
    "dart_patterns/wildcard_in_matching_context" => :rejects,
    "dart_patterns/wildcard_in_pattern_assignment" => :rejects,
    "dart_patterns/wildcard_in_pattern_variable_declaration" => :rejects,
    # tests/language/function_type/
    "dart_function_type/function_type0" => :rejects,
    "dart_function_type/function_type1" => :rejects,
    "dart_function_type/function_type2" => :rejects,
    "dart_function_type/function_type3" => :rejects,
    "dart_function_type/function_type4" => :rejects,
    "dart_function_type/function_type5" => :rejects,
    "dart_function_type/function_type6" => :rejects,
    "dart_function_type/function_type7" => :rejects,
    "dart_function_type/function_type8" => :rejects,
    "dart_function_type/function_type9" => :rejects,
    "dart_function_type/function_type10" => :rejects,
    "dart_function_type/function_type11" => :rejects,
    "dart_function_type/function_type12" => :rejects,
    "dart_function_type/function_type13" => :rejects,
    "dart_function_type/function_type14" => :rejects,
    "dart_function_type/function_type15" => :rejects,
    "dart_function_type/function_type16" => :rejects,
    "dart_function_type/function_type17" => :rejects,
    "dart_function_type/function_type18" => :rejects,
    "dart_function_type/function_type19" => :rejects,
    "dart_function_type/function_type20" => :rejects,
    "dart_function_type/function_type21" => :rejects,
    "dart_function_type/function_type22" => :rejects,
    "dart_function_type/function_type23" => :rejects,
    "dart_function_type/function_type24" => :rejects,
    "dart_function_type/function_type25" => :rejects,
    "dart_function_type/function_type26" => :rejects,
    "dart_function_type/function_type27" => :rejects,
    "dart_function_type/function_type28" => :rejects,
    "dart_function_type/function_type29" => :rejects,
    "dart_function_type/function_type30" => :rejects,
    "dart_function_type/function_type31" => :rejects,
    "dart_function_type/function_type32" => :rejects,
    "dart_function_type/function_type33" => :rejects,
    "dart_function_type/function_type34" => :rejects,
    "dart_function_type/function_type35" => :rejects,
    "dart_function_type/function_type36" => :rejects,
    "dart_function_type/function_type37" => :rejects,
    "dart_function_type/function_type38" => :rejects,
    "dart_function_type/function_type39" => :rejects,
    "dart_function_type/function_type40" => :rejects,
    "dart_function_type/function_type41" => :rejects,
    "dart_function_type/function_type42" => :rejects,
    "dart_function_type/function_type43" => :rejects,
    "dart_function_type/function_type44" => :rejects,
    "dart_function_type/function_type45" => :rejects,
    "dart_function_type/function_type46" => :rejects,
    "dart_function_type/function_type47" => :rejects,
    "dart_function_type/function_type48" => :rejects,
    "dart_function_type/function_type49" => :rejects,
    "dart_function_type/function_type50" => :rejects,
    "dart_function_type/function_type51" => :rejects,
    "dart_function_type/function_type52" => :rejects,
    "dart_function_type/function_type53" => :rejects,
    "dart_function_type/function_type54" => :rejects,
    "dart_function_type/function_type55" => :rejects,
    "dart_function_type/function_type56" => :rejects,
    "dart_function_type/function_type57" => :rejects,
    "dart_function_type/function_type58" => :rejects,
    "dart_function_type/function_type59" => :rejects,
    "dart_function_type/function_type60" => :rejects,
    "dart_function_type/function_type61" => :rejects,
    "dart_function_type/function_type62" => :rejects,
    "dart_function_type/function_type63" => :rejects,
    "dart_function_type/function_type64" => :rejects,
    "dart_function_type/function_type65" => :rejects,
    "dart_function_type/function_type66" => :rejects,
    "dart_function_type/function_type67" => :rejects,
    "dart_function_type/function_type68" => :rejects,
    "dart_function_type/function_type69" => :rejects,
    "dart_function_type/function_type70" => :rejects,
    "dart_function_type/function_type71" => :rejects,
    "dart_function_type/function_type72" => :rejects,
    "dart_function_type/function_type73" => :rejects,
    "dart_function_type/function_type74" => :rejects,
    "dart_function_type/function_type75" => :rejects,
    "dart_function_type/function_type76" => :rejects,
    "dart_function_type/function_type77" => :rejects,
    "dart_function_type/function_type78" => :rejects,
    "dart_function_type/function_type79" => :rejects,
    "dart_function_type/function_type80" => :rejects,
    "dart_function_type/function_type81" => :rejects,
    "dart_function_type/function_type82" => :rejects,
    "dart_function_type/function_type83" => :rejects,
    "dart_function_type/function_type84" => :rejects,
    "dart_function_type/function_type85" => :rejects,
    "dart_function_type/function_type86" => :rejects,
    "dart_function_type/function_type87" => :rejects,
    "dart_function_type/function_type88" => :rejects,
    "dart_function_type/function_type89" => :rejects,
    "dart_function_type/function_type90" => :rejects,
    "dart_function_type/function_type91" => :rejects,
    "dart_function_type/function_type92" => :rejects,
    "dart_function_type/function_type93" => :rejects,
    "dart_function_type/function_type94" => :rejects,
    "dart_function_type/function_type95" => :rejects,
    "dart_function_type/function_type96" => :rejects,
    "dart_function_type/function_type97" => :rejects,
    "dart_function_type/function_type98" => :rejects,
    "dart_function_type/function_type99" => :rejects,
    # tests/language/super/
    "dart_super/abstract_method" => :rejects,
    "dart_super/all_named_constructor" => :rejects,
    "dart_super/assign_runtime" => :compiled,
    "dart_super/bound_closure" => :rejects,
    "dart_super/call" => :compiled,
    "dart_super/call2" => :rejects,
    "dart_super/call3_runtime" => :compiled,
    "dart_super/call4" => :rejects,
    "dart_super/closure" => :rejects,
    "dart_super/conditional_operator_runtime" => :rejects,
    "dart_super/field_2" => :rejects,
    "dart_super/field_access" => :compiled,
    "dart_super/field" => :rejects,
    "dart_super/from_constructor" => :rejects,
    "dart_super/implicit_closure" => :compiled,
    "dart_super/in_constructor" => :compiled,
    "dart_super/in_finally" => :rejects,
    "dart_super/inferrer" => :rejects,
    "dart_super/mixin_legacy" => :rejects,
    "dart_super/mixin" => :rejects,
    "dart_super/no_such_method1" => :rejects,
    "dart_super/no_such_method2" => :rejects,
    "dart_super/no_such_method3" => :rejects,
    "dart_super/no_such_method4_runtime_legacy" => :rejects,
    "dart_super/no_such_method4_runtime" => :rejects,
    "dart_super/no_such_method5_runtime_legacy" => :rejects,
    "dart_super/no_such_method5_runtime" => :rejects,
    "dart_super/operator_index" => :rejects,
    "dart_super/operator_index2" => :rejects,
    "dart_super/operator_index3" => :rejects,
    "dart_super/operator_index4" => :rejects,
    "dart_super/operator_index5" => :rejects,
    "dart_super/operator_index6" => :rejects,
    "dart_super/operator_index7" => :rejects,
    "dart_super/operator_index8" => :rejects,
    "dart_super/operator" => :rejects,
    "dart_super/regress47698" => :compiled,
    "dart_super/setter_interceptor" => :rejects,
    "dart_super/setter" => :rejects,
    "dart_super/super" => :rejects,
    # tests/language/switch/
    "dart_switch/aborting_switch_case" => :rejects,
    "dart_switch/backward_jump" => :rejects,
    "dart_switch/bad_case_runtime" => :rejects,
    "dart_switch/case_expression_with_assignment_runtime" => :rejects,
    "dart_switch/case_fallthrough" => :rejects,
    "dart_switch/case_runtime" => :rejects,
    "dart_switch/case_static_const" => :rejects,
    "dart_switch/enum_compare" => :rejects,
    "dart_switch/equality_side_effect" => :rejects,
    "dart_switch/infinite_switch_label" => :rejects,
    "dart_switch/issue_60375" => :rejects,
    "dart_switch/label" => :rejects,
    "dart_switch/label2" => :rejects,
    "dart_switch/label3" => :rejects,
    "dart_switch/nested_switch_label" => :rejects,
    "dart_switch/non_primitive_equality" => :rejects,
    "dart_switch/null_int_case" => :rejects,
    "dart_switch/scope" => :compiled,
    "dart_switch/switch_comparisons_1" => :rejects,
    "dart_switch/switch_comparisons_2" => :rejects,
    "dart_switch/switch_dynamic" => :rejects,
    "dart_switch/switch_legacy" => :compiled,
    "dart_switch/switch" => :compiled,
    "dart_switch/switch6" => :compiled,
    "dart_switch/switch8" => :rejects,
    "dart_switch/try_catch" => :rejects,
    "dart_switch/type_compare" => :rejects,
    # tests/language/const/
    "dart_const/cast1" => :compiled,
    "dart_const/cast2" => :compiled,
    "dart_const/cast3" => :rejects,
    "dart_const/cast4" => :rejects,
    "dart_const/conditional" => :rejects,
    "dart_const/const" => :rejects,
    "dart_const/const2" => :rejects,
    "dart_const/const3" => :rejects,
    "dart_const/const4" => :compiled,
    "dart_const/constant_dag" => :rejects,
    "dart_const/constant_type_variable" => :rejects,
    "dart_const/constructor_mixin" => :rejects,
    "dart_const/constructor_mixin3" => :rejects,
    "dart_const/constructor_super2" => :rejects,
    "dart_const/constructor" => :compiled,
    "dart_const/constructor2" => :compiled,
    "dart_const/constructor3" => :compiled,
    "dart_const/ct_const" => :rejects,
    "dart_const/double_in_int_op" => :compiled,
    "dart_const/dynamic_type_literal" => :rejects,
    "dart_const/escape_frog" => :compiled,
    "dart_const/evaluation" => :rejects,
    "dart_const/factory_member" => :rejects,
    "dart_const/factory_redirection" => :rejects,
    "dart_const/for_in_variable" => :compiled,
    "dart_const/global" => :rejects,
    "dart_const/inference" => :rejects,
    "dart_const/init" => :rejects,
    "dart_const/init2" => :compiled,
    "dart_const/instantiated_function_constant" => :compiled,
    "dart_const/list" => :rejects,
    "dart_const/local" => :rejects,
    "dart_const/locals" => :rejects,
    "dart_const/map_hashcode_override_legacy" => :rejects,
    "dart_const/map_hashcode_override" => :rejects,
    "dart_const/map_hashcode_override2_legacy" => :rejects,
    "dart_const/map_hashcode_override2" => :rejects,
    "dart_const/map_null_lookup" => :rejects,
    "dart_const/map" => :rejects,
    "dart_const/map4" => :rejects,
    "dart_const/map5" => :rejects,
    "dart_const/named" => :rejects,
    "dart_const/nested" => :rejects,
    "dart_const/objects_are_immutable" => :rejects,
    "dart_const/primitive_equality" => :rejects,
    "dart_const/qq" => :compiled,
    "dart_const/redirect_skips_supertype" => :rejects,
    "dart_const/redirecting_factory" => :compiled,
    "dart_const/set_hashcode_override2_legacy" => :rejects,
    "dart_const/set_hashcode_override2" => :rejects,
    "dart_const/set_null_lookup" => :rejects,
    "dart_const/set5" => :rejects,
    "dart_const/string" => :rejects,
    "dart_const/switch" => :rejects,
    "dart_const/syntax" => :rejects,
    "dart_const/tree" => :rejects,
    "dart_const/types" => :rejects,
    "dart_const/var" => :rejects,
    # tests/language/closure/
    "dart_closure/bound_closure_equality" => :rejects,
    "dart_closure/bound_closure_primitives" => :rejects,
    "dart_closure/break" => :compiled,
    "dart_closure/break1" => :compiled,
    "dart_closure/break2" => :compiled,
    "dart_closure/call_wrong_argument_count" => :rejects,
    "dart_closure/closure" => :compiled,
    "dart_closure/closure2" => :rejects,
    "dart_closure/closure3" => :rejects,
    "dart_closure/closure4" => :compiled,
    "dart_closure/closure5" => :compiled,
    "dart_closure/closure6" => :compiled,
    "dart_closure/closure7" => :rejects,
    "dart_closure/closure8" => :rejects,
    "dart_closure/closures_initializer" => :compiled,
    "dart_closure/closures_initializer2" => :rejects,
    "dart_closure/closures_with_complex_params" => :compiled,
    "dart_closure/dynamic_closure_param" => :compiled,
    "dart_closure/dynamic" => :rejects,
    "dart_closure/forwarding_stub_tearoff_generic" => :rejects,
    "dart_closure/forwarding_stub_tearoff" => :rejects,
    "dart_closure/identity_equality_nosuchmethod_tearoff" => :rejects,
    "dart_closure/identity_equality_tearoff" => :rejects,
    "dart_closure/identity_equality_tostring_tearoff" => :rejects,
    "dart_closure/implicit_closure" => :rejects,
    "dart_closure/implicit1" => :compiled,
    "dart_closure/implicit2" => :compiled,
    "dart_closure/in_constructor" => :compiled,
    "dart_closure/in_field_initializer" => :rejects,
    "dart_closure/in_initializer" => :compiled,
    "dart_closure/in_initializer2" => :compiled,
    "dart_closure/instantiation_closure_equality" => :rejects,
    "dart_closure/invoked_through_interface_target_field" => :rejects,
    "dart_closure/invoked_through_interface_target_getter" => :rejects,
    "dart_closure/minify_closure_variable_collision" => :rejects,
    "dart_closure/param_null_to_object" => :rejects,
    "dart_closure/parameter_default_type_inference" => :rejects,
    "dart_closure/parameter_types" => :rejects,
    "dart_closure/parse_closures_in_initializers" => :rejects,
    "dart_closure/partial_instantiation_eager_bounds_check" => :rejects,
    "dart_closure/partial_tearoff_instantiation" => :rejects,
    "dart_closure/regress46568" => :rejects,
    "dart_closure/regression_62319" => :rejects,
    "dart_closure/self_reference" => :rejects,
    "dart_closure/shared_state" => :rejects,
    "dart_closure/side_effect" => :rejects,
    "dart_closure/tearoff_dynamic" => :rejects,
    "dart_closure/tearoff_super_default" => :rejects,
    "dart_closure/type_arguments" => :rejects,
    "dart_closure/type_test" => :rejects,
    "dart_closure/type_variable" => :compiled,
    "dart_closure/type_variables" => :compiled,
    "dart_closure/unnamed_closure" => :compiled,
    "dart_closure/variable_shadow" => :compiled,
    "dart_closure/with_super_field" => :compiled,
    "dart_closure/with_super_send" => :rejects,
    # tests/language/exception/
    "dart_exception/catch_liveness" => :rejects,
    "dart_exception/code_after_try_is_executed" => :rejects,
    "dart_exception/exception" => :rejects,
    "dart_exception/finally" => :compiled,
    "dart_exception/finally1" => :rejects,
    "dart_exception/finally2" => :rejects,
    "dart_exception/finally3" => :rejects,
    "dart_exception/finally4" => :rejects,
    "dart_exception/finally5" => :rejects,
    "dart_exception/finally6" => :rejects,
    "dart_exception/finally7" => :rejects,
    "dart_exception/finally8" => :rejects,
    "dart_exception/finally9" => :rejects,
    "dart_exception/finally10" => :rejects,
    "dart_exception/finally11" => :rejects,
    "dart_exception/finally12" => :rejects,
    "dart_exception/identity" => :rejects,
    "dart_exception/in_increment" => :rejects,
    "dart_exception/multiple_breaks_crossing_finally" => :rejects,
    "dart_exception/nested_catch_rethrow" => :compiled,
    "dart_exception/rethrow" => :rejects,
    "dart_exception/throw_expr" => :rejects,
    "dart_exception/throw" => :rejects,
    "dart_exception/throw1" => :rejects,
    "dart_exception/throw2" => :rejects,
    "dart_exception/throw3" => :rejects,
    "dart_exception/throw4" => :rejects,
    "dart_exception/throw5" => :rejects,
    "dart_exception/throw6" => :rejects,
    "dart_exception/throw8" => :rejects,
    "dart_exception/try_catch_on_syntax" => :rejects,
    "dart_exception/try_catch_optimized1" => :rejects,
    "dart_exception/try_catch_optimized2" => :rejects,
    "dart_exception/try_catch_optimized3" => :rejects,
    "dart_exception/try_catch_optimized4" => :rejects,
    "dart_exception/try_catch_optimized5" => :rejects,
    "dart_exception/try_catch_osr" => :rejects,
    "dart_exception/try_catch_regress_27483" => :rejects,
    "dart_exception/try_catch" => :rejects,
    "dart_exception/try_catch2" => :compiled,
    "dart_exception/try_catch3" => :compiled,
    "dart_exception/try_catch4" => :rejects,
    "dart_exception/try_catch5" => :compiled,
    "dart_exception/try_finally_regress_25333" => :compiled,
    "dart_exception/try_finally_regress_25654" => :rejects,
    # tests/language/generic/
    "dart_generic/cascaded_forwarding_stubs_generic" => :rejects,
    "dart_generic/closure" => :compiled,
    "dart_generic/conflicting_generic_interfaces_no_conflict" => :compiled,
    "dart_generic/constructor_mixin" => :rejects,
    "dart_generic/constructor_mixin2" => :rejects,
    "dart_generic/constructor_mixin3" => :rejects,
    "dart_generic/creation" => :compiled,
    "dart_generic/deep" => :compiled,
    "dart_generic/f_bounded_equality" => :rejects,
    "dart_generic/f_bounded_quantification2" => :compiled,
    "dart_generic/f_bounded_quantification3" => :compiled,
    "dart_generic/f_bounded_quantification4" => :rejects,
    "dart_generic/f_bounded_quantification5" => :rejects,
    "dart_generic/field_mixin" => :compiled,
    "dart_generic/field_mixin2" => :compiled,
    "dart_generic/field_mixin3" => :compiled,
    "dart_generic/field_mixin4" => :rejects,
    "dart_generic/field_mixin5" => :compiled,
    "dart_generic/field_mixin6" => :rejects,
    "dart_generic/function_bounds" => :rejects,
    "dart_generic/function_dcall" => :rejects,
    "dart_generic/function_type_as_type_argument" => :rejects,
    "dart_generic/function_typedef" => :rejects,
    "dart_generic/functions" => :rejects,
    "dart_generic/generic_function_type_argument" => :rejects,
    "dart_generic/generic" => :compiled,
    "dart_generic/generic2" => :compiled,
    "dart_generic/generics" => :rejects,
    "dart_generic/generics2" => :compiled,
    "dart_generic/generics3" => :compiled,
    "dart_generic/inheritance" => :compiled,
    "dart_generic/instanceof" => :rejects,
    "dart_generic/instanceof2" => :rejects,
    "dart_generic/instanceof3" => :rejects,
    "dart_generic/instanceof4" => :compiled,
    "dart_generic/instanceof5" => :compiled,
    "dart_generic/instantiate_tearoff_after_contravariance_check" => :rejects,
    "dart_generic/instantiate_tearoff_of_call" => :rejects,
    "dart_generic/instantiate_tearoff" => :rejects,
    "dart_generic/is_check" => :compiled,
    "dart_generic/list_checked" => :rejects,
    "dart_generic/local_functions" => :rejects,
    "dart_generic/many_generic_instanceof" => :rejects,
    "dart_generic/method_types" => :rejects,
    "dart_generic/native" => :compiled,
    "dart_generic/no_such_method_dispatcher" => :rejects,
    "dart_generic/object_type" => :compiled,
    "dart_generic/parameterized_extends" => :compiled,
    "dart_generic/recursive_generic" => :rejects,
    "dart_generic/regress_45767" => :compiled,
    "dart_generic/reify_typevar_static" => :compiled,
    "dart_generic/self_reference" => :rejects,
    "dart_generic/sends" => :compiled,
    "dart_generic/sync_star" => :compiled,
    "dart_generic/syntax" => :rejects,
    "dart_generic/tearoff" => :rejects,
    "dart_generic/type_argument_in_super_type" => :rejects,
    "dart_generic/type_argument_substitution" => :compiled,
    "dart_generic/type_parameter" => :rejects,
    "dart_generic/type_parameter_literal" => :compiled,
    "dart_generic/typedef" => :rejects,
    # tests/language/operator/
    "dart_operator/and_operation_on_non_integer_operand" => :rejects,
    "dart_operator/arithmetic_canonicalization" => :rejects,
    "dart_operator/arithmetic_int64" => :rejects,
    "dart_operator/arithmetic_smi_overflow" => :rejects,
    "dart_operator/arithmetic" => :rejects,
    "dart_operator/bit_operations" => :rejects,
    "dart_operator/bit_shift" => :rejects,
    "dart_operator/comparison" => :rejects,
    "dart_operator/compound_assignment" => :rejects,
    "dart_operator/cond_expr" => :rejects,
    "dart_operator/div_by_zero" => :rejects,
    "dart_operator/div_with_power_of_two" => :rejects,
    "dart_operator/div_with_power_of_two2" => :rejects,
    "dart_operator/equality_covariant" => :rejects,
    "dart_operator/equality" => :compiled,
    "dart_operator/incr_op" => :rejects,
    "dart_operator/index_evaluation_order" => :rejects,
    "dart_operator/index" => :rejects,
    "dart_operator/integer_division_by_zero" => :rejects,
    "dart_operator/left_shift" => :rejects,
    "dart_operator/logical_expression" => :rejects,
    "dart_operator/logical_expression2" => :rejects,
    "dart_operator/logical_expression3" => :rejects,
    "dart_operator/logical_expression4" => :rejects,
    "dart_operator/logical_expression5" => :rejects,
    "dart_operator/mint_arithmetic" => :compiled,
    "dart_operator/modulo" => :rejects,
    "dart_operator/mul_recipr" => :rejects,
    "dart_operator/multi_assign" => :compiled,
    "dart_operator/negate_and_method_negate" => :compiled,
    "dart_operator/number_operator_context" => :rejects,
    "dart_operator/number_operator_typing" => :rejects,
    "dart_operator/operations_on_non_num_operand" => :rejects,
    "dart_operator/operator" => :rejects,
    "dart_operator/operator_triple_shift" => :rejects,
    "dart_operator/operator2" => :rejects,
    "dart_operator/operator3" => :compiled,
    "dart_operator/operator4" => :rejects,
    # runner gap: its "foo" fact is a String, which test/runner.jl marshals once codegen lowers ncodeunits and codeunit
    "dart_operator/operator5" => :compiled,
    "dart_operator/operator6" => :compiled,
    "dart_operator/positive_bit_operations" => :rejects,
    "dart_operator/precedence" => :rejects,
    "dart_operator/round" => :rejects,
    "dart_operator/smi_type" => :rejects,
    "dart_operator/ternary" => :compiled,
    "dart_operator/truncdiv" => :rejects,
    "dart_operator/truncdiv_uint32" => :rejects,
    "dart_operator/truncdiv_zero" => :rejects,
    "dart_operator/unary" => :compiled,
    "dart_operator/unary2" => :compiled,
    "dart_operator/unsigned_right_shift" => :rejects,
    # tests/language/string/
    "dart_string/adjacent_const_string_literals" => :rejects,
    "dart_string/adjacent_string_literals" => :rejects,
    "dart_string/bad_raw_string_runtime" => :rejects,
    "dart_string/char_escape" => :rejects,
    "dart_string/charcode" => :rejects,
    "dart_string/const_interpolation_constant_string_interpolation" => :rejects,
    "dart_string/const_interpolation2" => :rejects,
    "dart_string/escapes" => :rejects,
    "dart_string/interpolate_null" => :rejects,
    "dart_string/interpolate" => :compiled,
    "dart_string/interpolate2" => :rejects,
    "dart_string/interpolation_and_buffer" => :rejects,
    "dart_string/interpolation_newline" => :compiled,
    "dart_string/interpolation_runtime" => :compiled,
    "dart_string/interpolation" => :compiled,
    "dart_string/interpolation7" => :rejects,
    "dart_string/interpolation8" => :rejects,
    "dart_string/intrinsics" => :rejects,
    "dart_string/join" => :compiled,
    "dart_string/literals" => :compiled,
    "dart_string/multiline_newline" => :rejects,
    "dart_string/multiline_newline_runtime" => :rejects,
    "dart_string/multiline_newline_runtime_1" => :rejects,
    "dart_string/multiline_newline_runtime_2" => :rejects,
    "dart_string/multiline_newline_runtime_3" => :rejects,
    "dart_string/multiline_newline_runtime_4" => :rejects,
    "dart_string/multiline_newline_runtime_5" => :rejects,
    "dart_string/multiline_newline_runtime_6" => :rejects,
    "dart_string/multiline_strings" => :rejects,
    "dart_string/optimizations" => :rejects,
    "dart_string/raw_string" => :rejects,
    "dart_string/runtime" => :compiled,
    "dart_string/split" => :rejects,
    "dart_string/string" => :compiled,
    "dart_string/supertype_checked" => :compiled,
    "dart_string/unicode_bom_middle" => :rejects,
    "dart_string/unicode_hash" => :rejects,
    # tests/language/call/
    "dart_call/argument_inference" => :rejects,
    "dart_call/call" => :rejects,
    "dart_call/closurization" => :rejects,
    "dart_call/dynamic_call_through_getter" => :compiled,
    "dart_call/evaluation_order" => :rejects,
    "dart_call/function_apply" => :compiled,
    "dart_call/function" => :rejects,
    "dart_call/function2" => :rejects,
    "dart_call/implicit_tearoff_assignment" => :compiled,
    "dart_call/implicit_tearoff_exceptions" => :rejects,
    "dart_call/implicit_tearoff_local_assignment" => :rejects,
    "dart_call/implicit_tearoff" => :rejects,
    "dart_call/implicit_tearoff_type_variable" => :compiled,
    "dart_call/method_as_cast_legacy" => :rejects,
    "dart_call/method_as_cast" => :rejects,
    "dart_call/method_function_typed_value" => :compiled,
    "dart_call/method_implicit_invoke_instance_legacy" => :compiled,
    "dart_call/method_implicit_invoke_instance" => :compiled,
    "dart_call/method_implicit_invoke_local_legacy" => :compiled,
    "dart_call/method_implicit_invoke_local_runtime_legacy" => :compiled,
    "dart_call/method_implicit_invoke_local" => :compiled,
    "dart_call/method_implicit_invoke_static" => :compiled,
    "dart_call/method_implicit_invoke_top_level" => :compiled,
    "dart_call/method_implicit_tear_off" => :rejects,
    "dart_call/method_is_check" => :compiled,
    "dart_call/method_must_not_be_field" => :compiled,
    "dart_call/method_must_not_be_getter" => :compiled,
    "dart_call/operator" => :rejects,
    "dart_call/property" => :compiled,
    "dart_call/regress60643" => :rejects,
    "dart_call/through_getter" => :rejects,
    "dart_call/through_null_getter" => :rejects,
    "dart_call/type_literal" => :compiled,
    "dart_call/with_no_such_method" => :rejects,
    # tests/language/function/
    "dart_function/apply_generic" => :rejects,
    "dart_function/apply_generic2" => :rejects,
    "dart_function/argument" => :compiled,
    "dart_function/call_generic" => :rejects,
    "dart_function/direct_invocation" => :compiled,
    "dart_function/field" => :compiled,
    "dart_function/function" => :rejects,
    "dart_function/getter" => :compiled,
    "dart_function/literals" => :rejects,
    "dart_function/literals2" => :rejects,
    "dart_function/local_function" => :rejects,
    "dart_function/local2" => :compiled,
    "dart_function/local3" => :rejects,
    "dart_function/propagation" => :compiled,
    "dart_function/regress_45601" => :rejects,
    "dart_function/syntax" => :rejects,
    "dart_function/type_alias" => :rejects,
    "dart_function/type_alias10" => :rejects,
    "dart_function/type_alias2" => :rejects,
    "dart_function/type_alias3" => :rejects,
    "dart_function/type_alias4" => :rejects,
    "dart_function/type_alias6" => :compiled,
    "dart_function/type_alias8" => :compiled,
    "dart_function/type_call_getter" => :rejects,
    "dart_function/type_call_getter2" => :rejects,
    "dart_function/type_in_constant" => :compiled,
    "dart_function/type_parameter_bound_object" => :rejects,
    "dart_function/type_parameter" => :rejects,
    "dart_function/type_parameter2" => :rejects,
    "dart_function/type" => :rejects,
    "dart_function/type_this_parameter" => :compiled,
    "dart_function/type2" => :rejects,
    "dart_function/type3" => :rejects,
    # tests/language/parameter/
    "dart_parameter/default" => :rejects,
    "dart_parameter/initializer" => :compiled,
    "dart_parameter/initializer2" => :compiled,
    "dart_parameter/initializer5" => :compiled,
    "dart_parameter/name_conflict" => :rejects,
    "dart_parameter/named_clash" => :rejects,
    "dart_parameter/named_count" => :rejects,
    "dart_parameter/named_default_eq_runtime" => :compiled,
    "dart_parameter/named_default_eq" => :compiled,
    "dart_parameter/named_parameters" => :compiled,
    "dart_parameter/named_passing_false" => :compiled,
    "dart_parameter/named_passing_falsy" => :rejects,
    "dart_parameter/named_passing_null" => :compiled,
    "dart_parameter/named_passing_zero" => :compiled,
    "dart_parameter/named_regression" => :compiled,
    "dart_parameter/named_runtime" => :compiled,
    "dart_parameter/named_with_conversions" => :rejects,
    "dart_parameter/named_with_dollars" => :rejects,
    "dart_parameter/named_with_object_property_names" => :compiled,
    "dart_parameter/optional_named_runtime" => :compiled,
    "dart_parameter/optional_named" => :compiled,
    "dart_parameter/param" => :compiled,
    "dart_parameter/parameter1" => :compiled,
    "dart_parameter/parameter2" => :rejects,
    "dart_parameter/types_specialization" => :rejects,
    # tests/language/constructor/
    "dart_constructor/body" => :compiled,
    "dart_constructor/call_as_function" => :compiled,
    "dart_constructor/constructor11" => :rejects,
    "dart_constructor/constructor12_strong" => :compiled,
    "dart_constructor/constructor12" => :rejects,
    "dart_constructor/constructor2" => :rejects,
    "dart_constructor/constructor3" => :rejects,
    "dart_constructor/constructor4" => :rejects,
    "dart_constructor/constructor5" => :rejects,
    "dart_constructor/constructor6" => :rejects,
    "dart_constructor/constructor7" => :rejects,
    "dart_constructor/constructor8" => :rejects,
    "dart_constructor/constructor_contexts" => :rejects,
    "dart_constructor/constructor" => :compiled,
    "dart_constructor/default_class_implicit_constructor" => :compiled,
    "dart_constructor/default_factory3" => :compiled,
    "dart_constructor/default_factory_library" => :rejects,
    "dart_constructor/default_factory" => :compiled,
    "dart_constructor/default" => :rejects,
    "dart_constructor/evaluation_redirecting_constructor" => :rejects,
    "dart_constructor/example_constructor" => :rejects,
    "dart_constructor/external_constructor" => :rejects,
    "dart_constructor/forwarding_factory_constructor_default_values" => :rejects,
    "dart_constructor/implicit_super_constructor_call" => :rejects,
    "dart_constructor/implicit_super_constructor" => :compiled,
    "dart_constructor/inference_super_constructor_call" => :rejects,
    "dart_constructor/initializer" => :compiled,
    "dart_constructor/multiple_field_assignment_constructor" => :rejects,
    "dart_constructor/name_clash" => :rejects,
    "dart_constructor/named_arguments" => :rejects,
    "dart_constructor/named_constructor" => :rejects,
    "dart_constructor/non_const_constructor_without_body" => :rejects,
    "dart_constructor/non_parameterized_factory" => :compiled,
    "dart_constructor/non_parameterized_factory2" => :compiled,
    "dart_constructor/patch_tear_off" => :compiled,
    "dart_constructor/redirect" => :compiled,
    "dart_constructor/return" => :compiled,
    "dart_constructor/tear_off" => :rejects,
    "dart_constructor/unnamed_new" => :compiled,
    "dart_constructor/with_mixin" => :rejects,
    # tests/language/argument/
    "dart_argument/named_argument" => :rejects,
    "dart_argument/named_in_const_creation" => :compiled,
    "dart_argument/strangely_named_arguments" => :rejects,
    # tests/language/assign/
    "dart_assign/instance_method" => :rejects,
    "dart_assign/op" => :rejects,
    # tests/language/label/
    "dart_label/label" => :rejects,
    # tests/language/if_null/
    "dart_if_null/assignment_behavior_instance" => :rejects,
    "dart_if_null/assignment_behavior_static" => :rejects,
    "dart_if_null/assignment_behavior_receiver" => :compiled,
    "dart_if_null/assignment_static" => :rejects,
    "dart_if_null/behavior" => :rejects,
    "dart_if_null/evaluation_order" => :rejects,
    "dart_if_null/precedence" => :compiled,
    # tests/language/set_literals/
    "dart_set_literals/big_set_literal" => :rejects,
    "dart_set_literals/const_big_set_literal" => :rejects,
    "dart_set_literals/const_set_literal" => :compiled,
    "dart_set_literals/set_literal" => :compiled,
    # tests/language/cascade/
    "dart_cascade/cascade2" => :compiled,
    "dart_cascade/cascade3" => :rejects,
    "dart_cascade/cascade" => :rejects,
    "dart_cascade/in_expression_function" => :compiled,
    "dart_cascade/in_initializer_list" => :rejects,
    "dart_cascade/nested" => :compiled,
    "dart_cascade/precedence" => :rejects,
    # tests/language/this/
    "dart_this/as_covariant_call_checks" => :rejects,
    "dart_this/as_dynamic_call_checks" => :rejects,
    "dart_this/call_this" => :compiled,
    "dart_this/implicit_runtime" => :compiled,
    "dart_this/implicit_this" => :compiled,
    # tests/language/assert/
    "dart_assert/assert" => :compiled,
    "dart_assert/initializer" => :compiled,
    "dart_assert/message" => :compiled,
    "dart_assert/trailing_comma_error" => :rejects,
    "dart_assert/trailing_comma" => :rejects,
    "dart_assert/with_message" => :compiled,
    "dart_assert/with_type_test_or_cast" => :rejects,
    # tests/language/final/
    "dart_final/field_initialization_order" => :rejects,
    "dart_final/field_override" => :compiled,
    "dart_final/syntax" => :rejects,
    "dart_final/used_in_try" => :rejects,
    # tests/language/abstract/
    "dart_abstract/getter2" => :rejects,
    "dart_abstract/method" => :rejects,
    "dart_abstract/object_method" => :rejects,
    "dart_abstract/override_adds_optional_args" => :compiled,
    # tests/language/null/
    "dart_null/access_error" => :rejects,
    "dart_null/inline" => :compiled,
    "dart_null/is2" => :compiled,
    "dart_null/is" => :rejects,
    "dart_null/method" => :rejects,
    "dart_null/no_such_method" => :rejects,
    "dart_null/null2" => :compiled,
    "dart_null/null" => :compiled,
    "dart_null/to_string2" => :compiled,
    "dart_null/to_string" => :rejects,
    # tests/language/null_aware/
    "dart_null_aware/access" => :rejects,
    "dart_null_aware/assignment" => :rejects,
    "dart_null_aware/dynamic" => :compiled,
    "dart_null_aware/increment_decrement_postfix" => :rejects,
    "dart_null_aware/increment_decrement_prefix" => :rejects,
    "dart_null_aware/invocation" => :compiled,
    "dart_null_aware/null_aware_index_on_null" => :rejects,
    "dart_null_aware/null_shortening_invocation" => :rejects,
    "dart_null_aware/null_shortening" => :rejects,
    "dart_null_aware/opt" => :compiled,
    # tests/language/double/
    "dart_double/identical" => :compiled,
    "dart_double/int_addition" => :compiled,
    "dart_double/int_to_string" => :rejects,
    "dart_double/modulo" => :compiled,
    "dart_double/nan_comparison" => :compiled,
    "dart_double/to_string_as_exponential2" => :rejects,
    "dart_double/to_string_as_exponential3" => :rejects,
    "dart_double/to_string_as_exponential" => :rejects,
    "dart_double/to_string_as_fixed" => :rejects,
    "dart_double/to_string_as_precision3" => :rejects,
    "dart_double/to_string_as_precision" => :rejects,
    "dart_double/to_string" => :rejects,
    # tests/language/number/
    "dart_number/constant_folding1" => :compiled,
    "dart_number/identity2" => :compiled,
    "dart_number/identity" => :compiled,
    "dart_number/infinity" => :rejects,
    "dart_number/int2" => :compiled,
    "dart_number/int64_literal" => :rejects,
    "dart_number/int" => :rejects,
    "dart_number/numbers" => :compiled,
    "dart_number/separators" => :rejects,
    "dart_number/separators_bigint" => :compiled,
    "dart_number/syntax" => :rejects,
    # tests/language/setter/
    "dart_setter/checked2" => :compiled,
    "dart_setter/checked3" => :rejects,
    "dart_setter/checked_setter" => :compiled,
    "dart_setter/no_getter_call_runtime" => :compiled,
    "dart_setter/override2" => :compiled,
    "dart_setter/override3" => :compiled,
    "dart_setter/override" => :rejects,
    "dart_setter/setter0" => :rejects,
    "dart_setter/setter1" => :rejects,
    "dart_setter/setter2" => :rejects,
    # tests/language/is/
    "dart_is/function" => :rejects,
    "dart_is/instanceof" => :rejects,
    "dart_is/interfaces2" => :rejects,
    "dart_is/interfaces" => :rejects,
    "dart_is/is2" => :rejects,
    "dart_is/is4" => :rejects,
    "dart_is/nan" => :rejects,
    "dart_is/object" => :compiled,
    "dart_is/operator_clash" => :rejects,
    "dart_is/operator" => :compiled,
    "dart_is/optimized" => :rejects,
)
end

# each case's record line and its kind; a record of any other shape, an expected value among it, refuses this file's
# load, naming its case (K3.1: the record has no slot for a value, native Julia's run the only answer)
const _DART_RECORDS = _dart_record_lines(read(@__FILE__, String))
const _DART_RECORD_KINDS = (:compiled, :unread, :outside, :rejects, :wt_bug)
for (key, line) in _DART_RECORDS
    local m = match(r"^:(\w+),\s*$", line)
    (m !== nothing && Symbol(m[1]) in _DART_RECORD_KINDS) ||
        error("test/src/dart_tests.jl: the record of $key is not `\"$key\" => :<kind>` with a kind of $(join(_DART_RECORD_KINDS, ", ")): $(first(line, 120))")
end
_dart_kind(key::String)::Symbol = Symbol(match(r"^:(\w+),\s*$", _DART_RECORDS[key])[1])

# a case runs natively to its answer: native Julia's run of (f, args), which a module's answer is compared with
_dart_native_runs(f, args::Tuple)::Bool = (Main.WTChild.native_answer(f, args); true)

# what a compile gives: its RejectionError (an OutsideSubset by its errors' kinds), or :compiled. The landing's
# core stops at codegen, the compile this property judges: wasm-opt, an external tool, runs on every
# case in dev/corpus.sh's whole run and in test/src/compile.jl, never once per case in the landing
# The module's bytes come back beside it, so the whole run runs the case's own module without compiling it again.
# Each compile runs under the case's hard limit, and WT_PROGRESS names the case, not only its method.
_dart_outcome(f, args, key::String)::Tuple{Any,Vector{UInt8}} = _dart_limited("$key compiling $(nameof(typeof(f))) $(typeof(args))") do
    _dart_compile(f, args, key)
end
_dart_compile(f, args, key::String)::Tuple{Any,Vector{UInt8}} = try
    isdefined(Main, :wt_progress) && Main.wt_progress("dart_tests.jl: $key compiling $(nameof(typeof(f))) $(typeof(args))")
    (:compiled, WasmTarget.compile(f, Tuple(map(typeof, args)); optimize = !_DART_CORE_ONLY))
catch e
    e isa WasmTarget.RejectionError || rethrow()
    local r = e.rejection
    r isa WasmTarget.OutsideSubset || return (e, UInt8[])
    return (_outside((t.kind for t in r.errors)...), UInt8[])
end

# an outcome as a failure names it: the rejection's own text (A51E9)
_dart_said(got)::String = got === :compiled ? "compiles" : got isa _Outside ? "rejects as OutsideSubset $(got[2])" :
    first(sprint(showerror, got), 400)

# a WasmTarget defect: reject.jl's two kinds that say WT itself is wrong, the builder's or wasm-opt's refusal
# (InvalidModule, D10's alarm) and a broken invariant (Internal)
_dart_defect(got)::Bool = got isa WasmTarget.RejectionError &&
    (got.rejection isa WasmTarget.InvalidModule || got.rejection isa WasmTarget.Internal)

# why a rejection is not located, or "" (A51E1): it names its compile (`at`), and the definition it reached
# stands in the pin table: an Unported's anchor parses by parse_anchor to a file of DART_FILES or LLVM_FILES,
# an Unquarantined's row opens with a file of src/ or of DART_FILES: a file, never a directory, so a row opening
# `src/julia: …` names no definition and is unlocated until its owner names the file (A57E1), nor a plan, so a row
# opening `dev/MARCH.md` is unlocated too (self-audit (b); 84b02f8f gave the last eleven such rows their files). Where
# the anchor points is never pinned: one lane's progress moves it (the snapshot that oscillated, 2026-10-28).
const _DART_ROOT = normpath(joinpath(@__DIR__, "..", ".."))
function _dart_unlocated(e::WasmTarget.RejectionError)::String
    isempty(e.at) && return "its rejection names no compile (an empty `at`)"
    local r = e.rejection
    if r isa WasmTarget.Unported
        local a = WasmTarget.parse_anchor(r.anchor)
        a === nothing && return "its Unported anchor $(repr(r.anchor)) is no anchor"
        # dart2wasm's own files, or the wasm runtime library of the same dart-lang/sdk pin (sdk/lib/_internal/wasm/,
        # whose definitions a module calls: A52S1's ruling anchors a missing one there), or LLVM's
        (a.unit in (a.pin === :dart ? WasmTarget.DART_FILES : WasmTarget.LLVM_FILES) ||
         a.pin === :dart && startswith(a.unit, "sdk/lib/_internal/wasm/")) ||
            return "its Unported anchor names $(a.unit), in no pin table"
    elseif r isa WasmTarget.Unquarantined
        local m = match(r"^([\w./-]+?)(?::\d+)?(?::|\s|$)", r.row)
        local file = m === nothing ? "" : String(m[1])
        ((startswith(file, "src/") && isfile(joinpath(_DART_ROOT, file))) || file in WasmTarget.DART_FILES) ||
            return "its Unquarantined row $(repr(first(r.row, 120))) opens with no file of src/ or the pin " *
                   "(a directory, or a plan like dev/MARCH.md, names no definition)"
    else
        return "a $(nameof(typeof(r))) is no rejection a :rejects case admits"
    end
    return ""
end

# each compile's budget (D17): intent, a case compiles in well under a second (the core's slowest today 1.7 s,
# an Unquarantined rejection); band, past DART_COMPILE_BUDGET seconds it fails, naming its case and seconds. The
# seconds are @timed's less its compile_time (A53E3): Julia compiling WasmTarget's own methods on a path's first
# use (a process's first compile ~30 s, a new path's ~20 s) is no case's cost, and which case pays it depends
# on the corpus's order. A compile that never returns is cut by dev/check.sh's hard limit (dev/corpus.sh's in
# the whole run), which names the case _dart_outcome wrote to WT_PROGRESS.
# (an installed package's tests run on any machine: there it stops only what never ends)
const DART_COMPILE_BUDGET = get(ENV, "CI", "") == "true" ? 30.0 : ispath(joinpath(@__DIR__, "..", "..", ".git")) ? 10.0 : 300.0
_dart_secs(t::NamedTuple)::Float64 = t.time - t.compile_time

# each case's hard limit, its watchdog and its cut (test/dart_limit.jl)
isdefined(Main, :_dart_limited) || Base.include(Main, joinpath(@__DIR__, "..", "dart_limit.jl"))
# the resume state of a shard run again after a kill (dev/corpus_shard.sh): the cases killed so far, each by its
# watchdog's line `<group>/<case> <what it was doing>`, and the group blocks finished
const _DART_DONE_FILE = get(ENV, "WT_DART_DONE", "")
_dart_read_killed(path::AbstractString)::Dict{String,String} =
    isfile(path) ? Dict(String(first(split(l, ' '))) => String(l) for l in eachline(path) if !isempty(l)) : Dict{String,String}()
const _DART_KILLED = _dart_read_killed(_DART_KILLED_FILE)
const _DART_DONE_BLOCKS = isfile(_DART_DONE_FILE) ? Set{String}(eachline(_DART_DONE_FILE)) : Set{String}()
# each case's verdict as the whole run reaches it, one row `<head>\t<case>\t<verdict>\t<CPU-s>\t<why>` appended to WT_DART_CASES
# (dev/corpus.sh: the common dir's wt-corpus-cases.tsv), WT_DART_HEAD naming the head: pass (it compiled and every
# fact read is native's), fail (why: the first failure), reject (it rejects located, as its record admits) or timeout
# (past its hard limit, cut or killed). A case's last row is its verdict. Only failures print, so a run its limit cut
# gave no count of what passed; the rows count every case reached, cut or complete. A compiled case's row waits for
# its modules' facts, judged at its block's end. A row's CPU-s are its case's, compile and reading, the measure its
# 120-CPU-s limit stands beside
const _DART_CASES_FILE = get(ENV, "WT_DART_CASES", "")
const _DART_HEAD = get(ENV, "WT_DART_HEAD", "")
_dart_verdict(key::String, verdict::String, cpu::Real, why::AbstractString = "") = isempty(_DART_CASES_FILE) ||
    open(io -> println(io, _DART_HEAD, '\t', key, '\t', verdict, '\t', round(cpu; digits = 2), '\t', replace(first(why, 300), r"\s+" => ' ')),
         _DART_CASES_FILE, "a")

# why a case's outcome breaks its record's property, or "" when it holds
function _dart_breaks(today::Symbol, got)::String
    got isa _DartPastLimit && return got.why   # a hang, cut by the case's hard limit
    if today === :compiled
        # a compiling case never loses ground
        got === :compiled || return "recorded :compiled, now: $(_dart_said(got))"
    elseif today === :unread
        # compiles; its facts are judged after the runs, a runner gap admitted only here
        got === :compiled || return "recorded :unread, now: $(_dart_said(got))"
    elseif today === :outside
        # Julia's verifier's verdict (D61): the program stands outside the strict subset, a fact of the
        # program and of Julia, never of a lane's progress
        got isa _Outside || return "recorded :outside, now: $(_dart_said(got))"
    elseif today === :wt_bug
        # still WT's defect (A51E4); a module never stands under :wt_bug (A53E2)
        _dart_defect(got) || return "recorded :wt_bug, fixed: now $(_dart_said(got)); re-record it"
    elseif today === :rejects
        # compiles, outside the subset, or a rejection at a definition not yet written, located (A51E1)
        (got === :compiled || got isa _Outside) && return ""
        _dart_defect(got) && return "a WasmTarget defect: $(_dart_said(got))"
        local why = _dart_unlocated(got)
        isempty(why) || return "$why: $(_dart_said(got))"
    else
        return "no record kind $(repr(today))"
    end
    return ""
end

# the landing compiles no case: a case the change adds or edits has its native answer proven (DART_NATIVE_DUE), and
# every compile is judged by dev/corpus.sh on the head
const _DART_CORE_ONLY = get(ENV, "WT_LANDING_CORE", "") == "1"

# a compiled case's modules, each fact of its answer read by test/runner.jl against native Julia's, computed
# afresh (a stale record is not the module's fault); a reader that does not compile fails the case, named. The
# whole run reads both modules, codegen's and wasm-opt's. A reading is several whole compiles of the program, the
# plain own module and each leaf type's reader plain and wasm-opt'd (test/runner.jl's answer_cases), so it has the
# compile's budget per compile it runs: its seconds over its compiles, never their sum, which failed a reading of
# several compiles by construction (four readings at 12.5 to 42.9 s on f05b2fa8, 2026-11-01)
function _dart_read!(runs::Vector{Main.WTChild.RunCase}, unread::Vector{Pair{String,String}}, key::String, f, args::Tuple,
                     own::Vector{UInt8})
    isdefined(Main, :wt_progress) && Main.wt_progress("dart_tests.jl: reading $key's answer")
    local native = nothing
    local compiles = 0
    local counted(g, T; kw...) = (compiles += 1; WasmTarget.compile(g, T; kw...))
    local secs = _dart_secs(@timed try
        local read = first(_dart_limited("$key reading its answer") do
            (Main.WTChild.answer_cases(key, counted, f, args; own), UInt8[])
        end)
        if read isa _DartPastLimit
            push!(unread, key => read.why)
        else
            append!(runs, first(read))
            native = Some(last(read))
        end
    catch e
        e isa WasmTarget.RejectionError || rethrow()
        push!(unread, key => "the reader of its answer does not compile: $(sprint(showerror, e))")
    end)
    secs / max(1, compiles) <= DART_COMPILE_BUDGET ||
        push!(unread, key => "reading its answer took $(round(secs; digits = 1)) s over $compiles compiles, $(round(secs / max(1, compiles); digits = 1)) s each, past its $(DART_COMPILE_BUDGET) s budget per compile")
    return native   # Some(the runner's native answer, computed after the case's compiles), or nothing when none was read
end

# each group block's name in the cost table: its name, and its occurrence when a name stands twice (dart_nnbd)
const _DART_GROUP_KEYS = let seen = Dict{String,Int}()
    [(seen[g] = get(seen, g, 0) + 1) == 1 ? g : "$g#$(seen[g])" for (g, _) in DART_GROUPS]
end
# each group block's cost: its seconds in the last green whole run (WT_DART_COSTS, the common dir's
# wt-dart-costs.tsv dev/corpus.sh keeps), its compiles, its readers and its node run together; a block not yet
# measured costs its case count at the measured blocks' seconds per case, and with nothing measured its case count
# (by index, a split put 859 modules' node run in one of four shards and 337 in another, and that one hung at the
# 1200-s limit, a5e89d25, 2026-10-29)
const _DART_COST = let p = get(ENV, "WT_DART_COSTS", ""), c = Dict{String,Float64}()
    if !isempty(p) && isfile(p)
        for l in eachline(p)
            local a = split(l, '\t')
            length(a) == 2 && (local v = tryparse(Float64, a[2]); v === nothing || (c[String(a[1])] = v))
        end
    end
    local n(i) = length(last(DART_GROUPS[i]))
    local measured = [i for i in eachindex(DART_GROUPS) if haskey(c, _DART_GROUP_KEYS[i])]
    local rate = isempty(measured) ? 1.0 : sum(c[_DART_GROUP_KEYS[i]] for i in measured) / max(1, sum(n(i) for i in measured))
    [get(c, _DART_GROUP_KEYS[i], n(i) * rate) for i in eachindex(DART_GROUPS)]
end
# WT_DART_SHARD="k/n" (dev/corpus.sh runs n shards side by side on the efficiency cores) takes shard k of a
# longest-first split by cost, so the shards finish together, and checks the records of its groups alone; without
# it, every group
const _DART_SHARD = let sh = get(ENV, "WT_DART_SHARD", "")
    isempty(sh) ? (1, 1) : Tuple(parse.(Int, split(sh, '/')))
end
function _dart_split(cost::AbstractVector{<:Real}, k::Int, n::Int)::Set{Int}
    local load = zeros(n)
    local mine = Set{Int}()
    for i in sort(collect(eachindex(cost)); by = i -> (-cost[i], i))
        local j = argmin(load)
        load[j] += cost[i]
        j == k && push!(mine, i)
    end
    return mine
end
const _DART_SHARD_BLOCKS = _dart_split(_DART_COST, _DART_SHARD...)
const _DART_SHARD_GROUPS = Set{String}(first(DART_GROUPS[i]) for i in _DART_SHARD_BLOCKS)
# each block's seconds go to WT_DART_COSTS_OUT, for dev/corpus.sh to keep once the run is green; a process's first
# block is not measured, its seconds holding the process's cold start (compiling WasmTarget's code)
const _DART_COSTS_OUT = get(ENV, "WT_DART_COSTS_OUT", "")
# the whole run compiles one small function before any case's watchdog starts, as test/src_tests.jl's measured shards
# do: a process's first compile pays WasmTarget's own first compile (~270 G instructions) and the recompiling of the
# pipeline that loading DartCorpus invalidated (~174 G), over 120 s on the efficiency cores before a case's own work
# began, so on eb5655ce each relaunched shard's first case was killed in turn, 18 kills (wt3-latency measured the first
# of them, flutter_regession_151473, at 10 s warm). The warm-up's seconds and instructions are the shard's, printed,
# never a case's, and the 120-s limit judges each case's own cost; the landing compiles no case, so it pays none.
# The warm-up has its own hard limit, so a hang in the cold compile stands inside a watchdog too: intent, the cold
# compile returns in minutes; band, DART_WARMUP_LIMIT CPU seconds, over twice its measure (422 to 426 G instructions,
# 365 to 371 s of wall at 20 to 36% of a core, about 130 CPU-s, 6732d4a6, 2026-11-01). A warm-up past it fails by name as the shard attempt's warm-up, and the shard
# stops there: with its pipeline uncompiled no case's cost could be judged, and a relaunch would only repeat it
const DART_WARMUP_LIMIT = 300
const DART_WARMUP_WALL = 1500   # DART_WARMUP_LIMIT over 0.2, as DART_CASE_WALL
_DART_CORE_ONLY || let
    local what = "dart_warmup/$(_DART_SHARD[1])-of-$(_DART_SHARD[2]) the warm-up compile, attempt $(get(ENV, "WT_DART_ATTEMPT", "1"))"
    local killed = sort!([w for (k, w) in _DART_KILLED if startswith(k, "dart_warmup/")])
    local got = if isempty(killed)
        isdefined(Main, :wt_progress) && Main.wt_progress("dart_tests.jl: $what")
        local i0 = Sys.isapple() ? _wt_instructions() : nothing
        local c0 = _wt_cpu_seconds()
        local timed = @timed first(_dart_limited(() -> (WasmTarget.compile(x::Int64 -> x + Int64(1), (Int64,)); (:compiled, UInt8[])),
                                                 what; limit = DART_WARMUP_LIMIT, wall = DART_WARMUP_WALL))
        println("dart tests: $what took $(round(timed.time; digits = 1)) s, $(round(_wt_cpu_seconds() - c0; digits = 1)) CPU-s",
                i0 === nothing ? "" : ", $(round((_wt_instructions() - i0) / 1e9; digits = 1)) G instructions",
                ", the shard's before any case's limit"); flush(stdout)
        timed.value
    else
        _dart_killed(first(killed))   # an earlier attempt's warm-up, killed
    end
    @testset "the warm-up compile, the shard's before any case's limit" begin
        @test _dart_breaks(:compiled, got) == ""
    end
    got === :compiled || error("dart_tests.jl: the shard stops at its warm-up compile: $(got.why)")
end

# a group block's modules judged: every module read, a node process per block: each fact native's, in both modules,
# or the case fails naming the fact by its path and what the modules answered; `gaps` are the block's cases recorded
# :unread whose modules were read. It returns each failing case's first failure, by its key
function _dart_judge(runs::AbstractVector, unread::AbstractVector, gaps::Set{String}, results::AbstractVector)::Dict{String,String}
    local failed = Dict{String,String}()
    for (key, why) in unread
        @testset "$key runs as native Julia" begin
            @test why == ""
        end
        get!(failed, key, why)
    end
    # a case recorded :unread keeps a runner gap, a fact the runner does not marshal yet, and only that is admitted
    local runner_gap(r) = startswith(r.why, "the runner marshals no ") || startswith(r.why, "the runner does not read it yet")
    local gap_key_of = Dict(c.label => k for k in gaps for c in runs if c.label == k || startswith(c.label, k * "("))
    for k in sort!(collect(gaps))
        local held = any(r -> runner_gap(r) && get(gap_key_of, r.label, "") == k, results)
        @testset "$k, recorded :unread, still holds a fact the runner does not read" begin
            @test held
        end
        held || get!(failed, k, "recorded :unread, and every fact reads: re-record it")
    end
    # one @test per fact: its label and why it differs, "" when it equals native's in every module; a fact's case is
    # its label up to the fact's path, "(…)"
    for r in results
        haskey(gap_key_of, r.label) && runner_gap(r) && continue
        @test (r.label => r.why) == (r.label => "")
        r.ok || get!(failed, String(first(split(r.label, '('))), "$(r.label): $(r.why)")
    end
    return failed
end

@testset "dart2wasm's tests, Julia the ground truth" begin
    local seen = Set{String}()
    local runs = Main.WTChild.RunCase[]
    local unread = Pair{String,String}[]
    local nread = 0
    local results = Main.WTChild.RunResult[]
    local nblocks = 0
    for (bi, (group, cases)) in enumerate(DART_GROUPS)
        bi in _DART_SHARD_BLOCKS || continue
        # a block an earlier attempt of this shard finished was judged there, its output kept (dev/corpus_shard.sh)
        if _DART_GROUP_KEYS[bi] in _DART_DONE_BLOCKS
            foreach(c -> push!(seen, "$group/$(c[1])"), cases)
            continue
        end
        local t0 = time()
        local first_run = length(runs) + 1
        local first_unread = length(unread) + 1
        local block_gaps = Set{String}()
        local pending = Pair{String,Float64}[]   # the block's compiled cases and their CPU-s, their verdicts waiting for their facts
        for case in cases
            local key = "$group/$(case[1])"
            push!(seen, key)
            local verdict = Ref(("fail", "it has no record"))
            local c0 = _wt_cpu_seconds()
            local ts = @testset "$key" begin
                @test haskey(_DART_RECORDS, key)
                if haskey(_DART_RECORDS, key)
                    local today = _dart_kind(key)
                    local f, args = case[2], case[3:end]
                    # the landing runs a due case natively and compiles nothing; the whole run compiles every case
                    _DART_CORE_ONLY && key in DART_NATIVE_DUE && @test _dart_native_runs(f, args)
                    if haskey(_DART_KILLED, key)
                        # an earlier attempt's process was killed in it: failed by name, never compiled again
                        @test _dart_breaks(today, _dart_killed(_DART_KILLED[key])) == ""
                        verdict[] = ("timeout", _dart_killed(_DART_KILLED[key]).why)
                    elseif !_DART_CORE_ONLY
                        local timed = @timed _dart_outcome(f, args, key)
                        local (got, own), secs = timed.value, _dart_secs(timed)
                        @test secs <= DART_COMPILE_BUDGET
                        # the record's property; a failure prints why, the rejection's own text in it (A51E9)
                        local broke = _dart_breaks(today, got)
                        @test broke == ""
                        verdict[] = got isa _DartPastLimit ? ("timeout", got.why) : !isempty(broke) ? ("fail", broke) :
                                    got === :compiled ? ("pending", "") : ("reject", _dart_said(got))
                        # the modules run in the whole run, every module whatever its record, a wrong answer never
                        # admitted (A53E2)
                        # native Julia's answer is the runner's own, computed after the compiles when the modules were
                        # read (A61S4: a compile reads the session's heap as it stands), each module's fact against it
                        if got === :compiled
                            today === :unread && push!(block_gaps, key)
                            _dart_read!(runs, unread, key, f, args, own) === nothing && @test _dart_native_runs(f, args)
                            nread += 1
                        else
                            @test _dart_native_runs(f, args)
                        end
                    end
                end
            end
            flush(stdout)   # a failure printed survives a kill later in the shard
            if !_DART_CORE_ONLY
                local c = Test.get_test_counts(ts)
                local v, why = verdict[]
                # any other test of the case failed (its budget, its native answer): the case fails, its output naming it
                (c.fails + c.errors + c.cumulative_fails + c.cumulative_errors > 0 && v in ("pending", "reject")) &&
                    ((v, why) = ("fail", "a test of the case failed, named in the run's output"))
                local cpu = _wt_cpu_seconds() - c0
                v == "pending" ? push!(pending, key => cpu) : _dart_verdict(key, v, cpu, why)
            end
        end
        # the block's modules in node now, so its cost is its own and no shard's node run grows with the corpus
        local block_results = Main.WTChild.RunResult[]
        if first_run <= length(runs)
            isdefined(Main, :wt_progress) && Main.wt_progress("dart_tests.jl: running $group's $(length(runs) - first_run + 1) modules in node")
            block_results = Main.WTChild.run_cases(runs[first_run:end])
            append!(results, block_results)
        end
        # judged at the block's end, so a kill later in the shard loses no verdict of it
        local failed = _dart_judge(runs[first_run:end], unread[first_unread:end], block_gaps, block_results)
        foreach(((k, cpu),) -> haskey(failed, k) ? _dart_verdict(k, "fail", cpu, failed[k]) : _dart_verdict(k, "pass", cpu), pending)
        flush(stdout)
        isempty(_DART_DONE_FILE) || open(io -> println(io, _DART_GROUP_KEYS[bi]), _DART_DONE_FILE, "a")
        (nblocks += 1) > 1 && !isempty(_DART_COSTS_OUT) &&
            open(io -> println(io, _DART_GROUP_KEYS[bi], '\t', round(time() - t0; digits = 1)), _DART_COSTS_OUT, "a")
    end
    # every recorded case is a case of the corpus (exclude blocks of a split group assigned to other shards)
    local other_shard_keys = Set{String}("$g/$(c[1])" for (bi, (g, cs)) in enumerate(DART_GROUPS) if !(bi in _DART_SHARD_BLOCKS) for c in cs)
    @test sort!(collect(setdiff(Set(k for k in keys(_DART_RECORDS) if first(split(k, '/')) in _DART_SHARD_GROUPS && !(k in other_shard_keys)), seen))) == String[]
    # every record names a group of the corpus, checked whole in every shard and in the landing (names alone, so
    # cheap): a record of a group removed or misspelt falls in no shard's groups and would go unchecked (A57E2)
    local group_names = Set{String}(first(g) for g in DART_GROUPS)
    @test sort!([k for k in keys(_DART_RECORDS) if !(first(split(k, '/')) in group_names)]) == String[]
    global DART_RUN_COUNTS = (nread, length(results), count(r -> r.ok, results))
end
println("dart tests: $(_DART_CORE_ONLY ? "no compile (the landing)" : "$(length(_DART_RECORDS)) compiles checked"); native runs for ",
        _DART_CORE_ONLY ? "the $(length(DART_NATIVE_DUE)) the change adds or edits against $(get(ENV, "CHECK_BASE", "the base"))" : "every case", "; $(DART_RUN_COUNTS[1]) compiled cases run in node, $(DART_RUN_COUNTS[3]) of their $(DART_RUN_COUNTS[2]) facts native's")

# _dart_unlocated against its own plants (A51E1, A57E1): a located Unported and Unquarantined admitted, and each
# way a rejection can fail to locate refused
@testset "a :rejects case's rejection is located (_dart_unlocated's plants)" begin
    local E(r, at = "f(::Int64)") = WasmTarget.RejectionError(r, at)
    @test _dart_unlocated(E(WasmTarget.Unported("dart2wasm/lib/code_generator.dart:138 AstCodeGenerator.unimplemented"))) == ""
    @test _dart_unlocated(E(WasmTarget.Unported("sdk/lib/_internal/wasm/common/errors_patch.dart:19 Error._throwWithCurrentStackTrace"))) == ""
    @test _dart_unlocated(E(WasmTarget.Unquarantined("src/julia/nir.jl: the varargs method f"))) == ""
    @test _dart_unlocated(E(WasmTarget.Unquarantined("dart2wasm/lib/translator.dart:1597 convertType: boxing"))) == ""
    @test occursin("names no compile", _dart_unlocated(E(WasmTarget.Unported("dart2wasm/lib/abi.dart:1 X"), "")))
    @test occursin("is no anchor", _dart_unlocated(E(WasmTarget.Unported("somewhere"))))
    @test occursin("in no pin table", _dart_unlocated(E(WasmTarget.Unported("other/lib/x.dart:3 Y"))))
    @test occursin("names no definition", _dart_unlocated(E(WasmTarget.Unquarantined("src/julia: a foreigncall"))))
    @test occursin("names no definition", _dart_unlocated(E(WasmTarget.Unquarantined("dev/MARCH.md 1.D  Julia's loop hints"))))
    @test occursin("opens with no file", _dart_unlocated(E(WasmTarget.Unquarantined("src/julia/nosuch.jl: x"))))
    @test occursin("no rejection a :rejects case admits", _dart_unlocated(E(WasmTarget.Internal("x"))))
end

# the case's hard limit against its plants: a case that returns keeps its value and leaves no watchdog behind; one past
# its limit that takes no interrupt has its process killed, named on stderr and in the killed record, and the next
# attempt fails it by name; dev/corpus_shard.sh runs that attempt, so the shard goes on past the kill
@testset "a case past its hard limit fails by name, and the run goes on" begin
    @test _dart_limited(() -> (:compiled, UInt8[1]), "dart_plant/quick"; limit = 5) == (:compiled, UInt8[1])
    Sys.isunix() && mktempdir() do t
        # judged by CPU seconds: a sleep that burns none is cut only at its wall backstop, named. In a child of its own,
        # as every cut is: an interrupt the child does not take ends in the watchdog's kill, which in this process took
        # down a landing check's shard three times (wt3-parity's ships, 2026-11-02). Either end names the backstop, and
        # the plant asserts either, never the interrupt alone (A84S3): Julia delivers a SIGINT only where its thread 0
        # stands at a safepoint outside a deferring region, or waits on the libuv loop it owns, which is Julia's runtime,
        # not WasmTarget's. Measured on this child: the interrupt taken 5 of 5 times with Julia's default threads (one
        # interactive), 0 of 8 under JULIA_NUM_THREADS=1 (--threads=1,0, a landing check's); a loop of @eval compiles,
        # a case's shape, 0 of 3 either way; and inference defers the signal to its end (a generator of 10 s took it
        # after 10.1 s). So the guaranteed end is the kill, which dev/corpus_shard.sh's relaunch recovers
        local sleeps = """
            Base.include(Main, $(repr(joinpath(@__DIR__, "..", "dart_limit.jl"))))
            print(first(_dart_limited(() -> (sleep(60); (:compiled, UInt8[])), "dart_plant/sleeps"; limit = 100, wall = 2, grace = 1)).why)
            """
        local sout, serr = IOBuffer(), IOBuffer()
        run(pipeline(ignorestatus(`$(Base.julia_cmd()) --startup-file=no -e $sleeps`); stdout = sout, stderr = serr))
        local said = String(take!(sout)) * String(take!(serr))
        @test occursin(r"past its 2-s wall backstop, at \d+ CPU-s: dart_plant/sleeps", said) ||
              occursin("dart_plant/sleeps is past its 2-s wall backstop, at 0 CPU-s and took no interrupt in 1 s: the process is killed", said)
        # a child julia whose case's inference alone runs past its limit: the watchdog starts before the case is inferred
        # (_dart_limited does not specialize on it), and inference defers the interrupt, so the cut is the kill, named on
        # stderr and in the killed record. Specialized, the 30-CPU-s generator ran before the watchdog started, and the
        # child returned. One child serves both, the kill and the inference (the landing's G kept)
        local killed = joinpath(t, "killed")
        local infers = """
            Base.include(Main, $(repr(joinpath(@__DIR__, "..", "dart_limit.jl"))))
            @generated function slow_infer(x)
                local c = _wt_cpu_seconds()
                while _wt_cpu_seconds() - c < 30; GC.safepoint(); end
                return :(x + 1)
            end
            _dart_limited(() -> (slow_infer(1); (:compiled, UInt8[])), "dart_plant/infers compiling slow_infer Tuple{Int64}"; limit = 1, wall = 60, grace = 1)
            """
        local ierr = IOBuffer()
        local q = run(pipeline(ignorestatus(addenv(`$(Base.julia_cmd()) --startup-file=no -e $infers`, "WT_DART_KILLED" => killed)); stdout = devnull, stderr = ierr))
        @test !success(q) && occursin("dart_tests.jl: dart_plant/infers compiling slow_infer Tuple{Int64} is past its 1-CPU-s hard limit and took no interrupt in 1 s: the process is killed", String(take!(ierr)))
        # the next attempt reads the record, and the case fails by name whatever its record
        local line = "dart_plant/infers compiling slow_infer Tuple{Int64} is past its 1-CPU-s hard limit"
        @test _dart_read_killed(killed) == Dict("dart_plant/infers" => line)
        @test _dart_breaks(:rejects, _dart_killed(line)) == "took no interrupt, and its process was killed: $line"
        @test _dart_breaks(:compiled, _dart_killed(line)) == "took no interrupt, and its process was killed: $line"
        # a shard attempt's warm-up killed past its own limit fails by name as that warm-up
        write(killed, "dart_warmup/2-of-4 the warm-up compile, attempt 1 is past its $(DART_WARMUP_LIMIT)-CPU-s hard limit\n")
        local warm = _dart_read_killed(killed)
        @test collect(keys(warm)) == ["dart_warmup/2-of-4"]
        @test _dart_breaks(:compiled, _dart_killed(warm["dart_warmup/2-of-4"])) ==
              "took no interrupt, and its process was killed: dart_warmup/2-of-4 the warm-up compile, attempt 1 is past its $(DART_WARMUP_LIMIT)-CPU-s hard limit"
        # dev/corpus_shard.sh over a planted shard: each run finishes one block, and MODE says how it ends
        local fake = joinpath(t, "shard.sh")
        write(fake, raw"""
            n=$(wc -l < "$WT_DART_DONE" | tr -d ' '); echo "block$n" >> "$WT_DART_DONE"
            case "$MODE" in
              hang)   [ "$n" -eq 0 ] && { echo "dart_a/x compiling f" >> "$WT_DART_KILLED"; kill -9 $$; }; echo "ran past dart_a/x"; exit 1;;
              green)  echo "all passed"; exit 0;;
              red)    echo "dart_a/y: Test Failed"; exit 1;;
              always) echo "dart_a/z$n compiling f" >> "$WT_DART_KILLED"; kill -9 $$;;
            esac
            """)
        local shard(mode) = begin
            local out = joinpath(t, "out.$mode")
            local state = joinpath(t, "state.$mode")
            local q = run(ignorestatus(addenv(`bash $(joinpath(_DART_ROOT, "dev", "corpus_shard.sh")) $out $state bash $fake`, "MODE" => mode)))
            (q.exitcode, read(out, String), length(readlines(joinpath(state, "done"))))
        end
        local hang = shard("hang")
        @test hang[1] == 1 && hang[3] == 2
        @test occursin("corpus_shard: attempt 1's process was killed at dart_a/x compiling f; the shard runs again past it\nran past dart_a/x", hang[2])
        @test shard("green") == (0, "all passed\n", 1)
        @test shard("red") == (1, "dart_a/y: Test Failed\n", 1)
        local always = shard("always")
        @test always[1] != 0 && always[3] == 8
    end
end

# the shards' split against its plants: every block in exactly one shard, and the loads within the largest block
@testset "the shards split the group blocks longest-first by cost, each block in exactly one" begin
    local cost = [859.0, 337, 506, 40, 30, 20, 10, 5]
    local parts = [_dart_split(cost, k, 4) for k in 1:4]
    @test sort!(reduce(vcat, collect.(parts))) == collect(eachindex(cost))
    local loads = [sum(cost[i] for i in p; init = 0.0) for p in parts]
    @test maximum(loads) - minimum(loads) <= maximum(cost)
    @test parts[1] == Set([1])   # the costliest block stands alone
    @test sort!(reduce(vcat, collect.(_dart_split(_DART_COST, k, 4) for k in 1:4))) == collect(eachindex(DART_GROUPS))
end
