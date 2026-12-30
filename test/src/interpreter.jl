# The interpreter the closed world is inferred with (lib/WasmInterpreter): Julia's trim inference over
# WasmTarget's overlay method table, each CodeInstance under WasmTarget's own cache owner, so the native
# cache never holds an overlaid body nor the closed world a native one; and the package holds exactly
# the interpreter, its method table and the walk.
module InterpreterTest

using Test
using WasmTarget

const W = WasmTarget
const WI = WasmTarget.WasmInterpreterPackage

f_sum(n::Int64) = (s = 0; for i in 1:n; s += i * i; end; s)

@testset "interpreter.jl" begin
    @test WI.METHOD_TABLE isa Core.MethodTable
    local interp = WI.WasmInterpreter(Base.get_world_counter(); inf_params = Core.Compiler.InferenceParams(), leaves = Method[])
    # (0, the plain cache's, unless the session holds methods that stand before an overlay, as the whole suite's does)
    local owner = WI.WasmCacheOwner(true, nothing, WI.hidden_key(Base.get_world_counter(), true))
    @test Core.Compiler.cache_owner(interp) === owner && Core.Compiler.isoverlayed(Core.Compiler.method_table(interp).table)
    # every body of a closed world is WasmTarget's, inferred over the overlay table
    local world = W.check_subset(f_sum, (Int64,), "interpreter", Base.get_world_counter())
    local cis = [x for x in world.codeinfos if x isa Core.CodeInstance]
    @test !isempty(cis) && all(ci -> ci.owner === owner, cis)
    # the package holds the interpreter, its method table and the walk, and nothing else
    @test sort!(filter(n -> !startswith(string(n), '#'), names(WI; all = true))) ==
          sort!([:WasmInterpreterPackage, :WasmInterpreter, :METHOD_TABLE, :TRIM_METHOD_TABLE, :EXT_METHOD_TABLE, :WasmCacheOwner, :WasmMethodTable, :infer_closed_world, :_resolve_invokes!, :eval, :include,
                 # a run-time call's types, fed back into inference (src/julia/type_flow.jl)
                 :STDLIB_NAMES, :each_isa, :each_of, :check_read_order, :ordered_field, :checked_field, :ordered_read, :of_program, :of_package, :function_owner, :HIDDEN_METHODS, :hidden_methods, :hidden_key, :own_methods, :holds_method, :own_first, :of_wasmtarget, :of_others, :intrinsic_of, :one_of_numbers, :stored_in_place, :may_be_weak, :WEAK_REFERENCE_PORTS, :reads_weak_references, :weak_access, :nir_stream_ref, :library_text, :CALLER_VARIABLES, :EDGE_RECURSED, :WITH_AMBIGUOUS, :APPLY_LIMIT, :argument_names, :InferenceResults, :lowered_body, :open_parameter, :exact_type, :one_type, :known_signature, :FlowAnswers, :answered_call, :opened_constructor, :note_answer!, :short_reads!, :answers_at, :open_elements, :listed_as_any, :list_arguments, :segment_types, :listed_in_expr, :expr_of_arguments, :kept_arguments, :gathered_segments, :argument_at, :no_method_call, :linked_call, :foreign_target, :foreign_name, :linked_function, :named_library, :library_operand, :LINKED_FUNCTIONS, :linked_body, :linked_call_source, :unsized, :sized_tuple, :sized_call, :sized_operand, :sized_call_of, :COUNTED_ARGUMENTS, :past_counted_arguments, :counted_args_source, :LayeredCodeCache, :MAX_ANSWER_TYPES, :answer_call, :answers_calls, :asked_return_type, :answers_may_change, :field_at, :field_count, :type_of_one, :type_of_two, :property_at, :error_of_applied, :captured_type, :set_property_at, :to_own_type, :load_element, :store_element, :accessed_by_call, :named_tuple_of, :named_tuple_from, :names_of_named_tuple, :names_property, :names_field, :note_store!, :atomic_rank, :check_exchange_orders, :check_exchange_valid, :check_exchange_field, :store_field, :load_field, :swap_field, :replace_field, :set_field_once, :modify_field, :check_exchange_element, :swap_element, :replace_element, :set_element_once, :modify_element, :exchange_call, :invoke_call, :invoke_within, :broadcast_entry, :EXCHANGES, :gather_segment, :segment_eltype, :fill_segments!, :apply_segments, :signature_of_count, :arity_cases, :varargs_match, :arguments_isa, :reads_open_parameter, :apply_args_source, :apply_args, :trailing_arguments, :enter_varargs_source, :enter_varargs, :segment_parameters, :apply_open, :apply_listed, :listed_arguments, :as_segment, :tuple_segment, :PACKAGE, :type_symbol, :type_name_call, :type_of_name, :same_name_call, :typename_read, :reads_property, :record_reads, :signature_mark, :marked_signature, :method_count, :field_offsets, :constant_source, :static_parameter, :static_parameter_of, :parameter_call, :unionall_variable, :parameter_of_told, :settled_parameter, :constant_call, :constant_call_of, :which_answer, :is_counted, :stands_in, :whole_type, :joined_as_array, :join_arrays, :called_by_types, :new_of_flag, :new_of_flag_source, :joins_types, :flag_type_call, :function_text, :function_text_of, :splat_call, :reads_open_field,
                 :_type_arguments!, :_open_builtins!, (VERSION < v"1.14-" ? () : (:open_parameter_bodies!, :has_one_form, :PARTITION_BUILTINS, :with_names, :name_globals!, :name_asserted!))...])
end

# A replacement stands before every method of Base's its own signature covers, more specific ones too (Core.Compiler.findall of an
# OverlayMethodTable). One for any function once hid Base's for `sin ∘ cos`, whose display was then wrong. Each method hidden is
# replaced beside it, or its replacement is here with the reason it answers for both
const ANSWERS_FOR_BOTH = Any[
    Tuple{Any,Base.Threads.Atomic,Vararg},                          # Base's one method for each number type
    Tuple{typeof(repeat),Union{String,Char},Integer},               # the machine integers' and every integer's
    Tuple{typeof(Base.with_output_color),Function,Union{Int,Symbol},IO,Vararg}, # the same signature, its function specialized
    Tuple{typeof(Core.kwcall),NamedTuple,typeof(Base.with_output_color),Function,Union{Int,Symbol},IO,Vararg},
    Tuple{typeof(Base.show_function),IO,Function,Bool,Function},    # the same signature, its functions specialized
    Tuple{typeof(Base.Unicode.utf8proc_decompose),Any,Any,Any,Any,typeof(identity)}, # tests for identity itself
    Tuple{typeof(Base.tail),Tuple{}},                               # raises Base's error itself
    Tuple{typeof(show),IO,Core.TypeofBottom},                       # _show_type writes Union{}
    Tuple{typeof(show),IO,MIME"text/plain",Core.OpaqueClosure},     # no module holds one
    Tuple{typeof(eltype),Type{<:Base.Iterators.Zip}},               # the same signature, which counts its iterators in Julia 1.14
]
@testset "no replacement hides a method of Base's" begin
    for table in (WI.METHOD_TABLE, WI.TRIM_METHOD_TABLE, WI.EXT_METHOD_TABLE)
        local own = Method[]
        Base.visit(m -> push!(own, m), table)
        @test !isempty(own) || table === WI.EXT_METHOD_TABLE
        for m in own, found in something(Base._methods_by_ftype(m.sig, -1, Base.get_world_counter()), [])
            local base = found.method.sig
            base <: m.sig && !(m.sig <: base) || continue
            Base.moduleroot(found.method.module) === Main && continue           # another test file's
            any(o -> o !== m && base <: o.sig && o.sig <: m.sig, own) && continue
            any(known -> base <: known, ANSWERS_FOR_BOTH) && continue
            @test (m.name, base) === "hidden"
        end
    end
end

# PR #125 regression: WasmInterpreter preserves concrete types through Base.typeintersect,
# Base._fieldindex_nothrow / hasfield, and partially specified parametric tuple constructors
# (such as StaticArrays' `SVector{2}(x, 2x)`), without losing concrete inference to Any.
struct _SVec{N,T}
    data::NTuple{N,T}
end
_infer_eltype(::Type{S}, ::Type{T}) where {S,T} = Base.typeintersect(S, T)
_SVec{N}(x::A, y::B) where {N,A,B} = _SVec{N,promote_type(A, B)}((promote(x, y)...,))
f_svec_partial(x::Float64) = (v = _SVec{2}(x, 2x); v.data[1] + v.data[2])
f_svec_promote(x::Int32, y::Float64) = (v = _SVec{2}(x, y); v.data[1] + v.data[2])
f_typeintersect_field(x::Float64) = _infer_eltype(Float64, Real) === Float64 && hasfield(_SVec{2,Float64}, :data) && !hasfield(_SVec{2,Float64}, :missing_field) ? x + 1.0 : 0.0

@testset "PR #125: WasmInterpreter concrete-eval preserves parametric constructor & field-lookup types" begin
    local world = Base.get_world_counter()
    for (fn, sig) in ((f_svec_partial, (Float64,)), (f_svec_promote, (Int32, Float64)), (f_typeintersect_field, (Float64,)))
        local cw = W.check_subset(fn, sig, "interpreter_pr125", world)
        local entry_ci = first(x for x in cw.codeinfos if x isa Core.CodeInstance && x.def.def.name === nameof(fn))
        @test entry_ci.rettype === Float64
    end
end


# Soundness regression (Audit v3 C1): non-consistent overlays must NEVER be bypassed by
# native concrete evaluation along either throwing callers (Path A) or semi-concrete
# irinterp (Path B).
@noinline _c1_ov_target(x::Int64)::Int64 = x + 100
Base.Experimental.@overlay WI.EXT_METHOD_TABLE @noinline _c1_ov_target(x::Int64)::Int64 = x + 200
@noinline function _c1_wrapper_with_throw(x::Int64)::Int64
    x < 0 && throw(ArgumentError("neg"))
    return _c1_ov_target(x)
end
_c1_entry_throw()::Int64 = _c1_wrapper_with_throw(5)

@noinline Base.@assume_effects :terminates_locally function _c1_ov_loop(n::Int64)::Int64
    local s = 0
    for _ in 1:n
        s += 10
    end
    return s
end
Base.Experimental.@overlay WI.EXT_METHOD_TABLE @noinline Base.@assume_effects :terminates_locally function _c1_ov_loop(n::Int64)::Int64
    local s = 0
    for _ in 1:n
        s += 100
    end
    return s
end
function _c1_mid_semi_div(x::Int64, y::Int64)::Int64
    local z = div(1, y)
    local a = _c1_ov_loop(x)
    return ifelse(z > 0, a, a)
end
_c1_entry_semi(y::Int64)::Bool = _c1_mid_semi_div(5, y) == 50

@testset "Audit v3 C1: non-consistent overlays are never bypassed by native concrete eval" begin
    local world = Base.get_world_counter()
    local interp = WI.WasmInterpreter(world; inf_params = Core.Compiler.InferenceParams(), leaves = Method[])
    local ir_a = first(Core.Compiler.typeinf_ircode(interp, only(Base._methods_by_ftype(Tuple{typeof(_c1_entry_throw)}, -1, world)), nothing))
    # Must NOT fold to native 105 (either returns overlay 205 or retains invoke to overlay)
    @test !(length(ir_a.stmts.stmt) == 1 && ir_a.stmts.stmt[1] === Core.ReturnNode(105))
    local ir_b = first(Core.Compiler.typeinf_ircode(interp, only(Base._methods_by_ftype(Tuple{typeof(_c1_entry_semi), Int64}, -1, world)), nothing))
    # Must NOT fold _c1_ov_loop(5) == 50 to `return true` (native 50 vs overlay 500)
    @test !any(st -> st === Core.ReturnNode(true), ir_b.stmts.stmt)
end

@testset "a call whose answer turns on types its signature does not give only stands in for one" begin
    local m = only(methods(WI.static_parameter))
    # (`Core.Typeof`: the type a call gives a type value, which Julia 1.14 tells from `Type{T}`)
    local asked = (typeof(WI.static_parameter), Val{1}, Core.Typeof(Tuple{typeof(eltype),Type{<:AbstractArray{E}}} where E), typeof(eltype))
    @test WI.stands_in(m, Tuple{asked..., DataType})
    @test !WI.stands_in(m, Tuple{asked..., Type{Vector{Int}}})
    @test WI.stands_in(which(typejoin, (Any, Any)), Tuple{typeof(typejoin), DataType, Type{Int}})
    @test !WI.stands_in(which(length, (Vector{Any},)), Tuple{typeof(length), Vector})
end

end
