# translator.dart's constructs Julia has no counterpart for (src/julia/translator_no_counterpart.jl), each
# unreachable by construction: a class Julia never makes holds a field of type Union{}, so it has no value; a dart
# input Julia has no counterpart for is a struct of the same kind; every definition only the construct reaches
# takes its type, so no call of it can be written, and each rejection reads its row, the one source of the reason.
# Beside them, the definitions whose Julia answer exists run against native Julia.
module TranslatorNoCounterpartTest
using Test, WasmTarget
const W = WasmTarget
const D = WasmTarget.Dart2Wasm

# a struct no value inhabits: a field of type Union{} (dev/progress_kinds.jl's uninhabited_struct)
uninhabited(@nospecialize(T)) = T isa DataType && isstructtype(T) && any(i -> fieldtype(T, i) === Union{}, 1:fieldcount(T))
# a row's type, by its spelling in WasmTarget (dev/progress_kinds.jl's _no_counterpart_type)
rowtype(c::String) = foldl((m, p) -> getglobal(m, Symbol(p)), split(c, '.'); init = W)
# whether every method of `f` defined in src/translator.jl takes `T` at some position
takes(f, T) = (local ms = [m for m in methods(f, D) if endswith(string(m.file), "translator.jl")];
               !isempty(ms) && all(m -> any(==(T), Base.unwrap_unionall(m.sig).parameters[2:end]), ms))
rejects(f, needle) = (local e = try; f(); nothing; catch x; x; end;
                      e isa W.RejectionError && e.rejection isa W.Internal && occursin(needle, sprint(showerror, e)))

@testset "TRANSLATOR_NO_COUNTERPART: one row per construct, each a type of no value with its reason" begin
    local rows = W.TRANSLATOR_NO_COUNTERPART
    @test allunique(r.first[2] for r in rows) && allunique(r.second[1] for r in rows)
    @test all(r -> uninhabited(rowtype(r.second[1])) && startswith(r.second[2], "no counterpart: "), rows)
    @test all(r -> nameof(rowtype(r.second[1])) === Symbol(r.first[2]), rows)
    @test rejects(() -> W.translator_no_counterpart_rejection("NodeCounter", "dart2wasm/lib/translator.dart:3420 NodeCounter", "test"),
                  "translator's NodeCounter row, no counterpart: dart's node count")
    @test rejects(() -> W.translator_no_counterpart_rejection("NoSuchRow", "a", "test"), "0 rows for NoSuchRow")
    # no value of a row's type can be made
    @test_throws Exception D.NodeCounter(nothing, false, 0, nothing)
end

@testset "each definition only a construct reaches takes the construct's type" begin
    local by = Dict(r.first[2] => rowtype(r.second[1]) for r in W.TRANSLATOR_NO_COUNTERPART)
    local uses = [
        "NodeCounter" => [D.default_tree_node, D.visit_field_initializer, D.visit_local_initializer, D.visit_super_initializer,
                          D.visit_redirecting_initializer, D.handle_field_initializer_value, D.visit_block, D.visit_empty_statement,
                          D.visit_return_statement, D.visit_labeled_statement, D.visit_block_expression, D.visit_expression_statement,
                          D.visit_let, D.visit_arguments, D.visit_named_expression, D.visit_is_expression, D.visit_as_expression,
                          D.default_dart_type, D.visit_instance_get, D.visit_instance_set, D.visit_instance_invocation,
                          D.visit_equals_call, D._count_instance_call_cost],
        "ConstructorPartReference" => [D._should_inline_constructor_call],
        "DeferredLoad" => [D.modules_for_load_id, D._patch_loading_map_getter, D.encode_load_list, D._patch_loading_map_names_getter,
                           D._lazy_initialize_global, D._replace_body],
        "InternalizedJSString" => [D.get_internalized_string_global],
        "DartFfiMemory" => [D.ffi_memory],
        "ExternalMemoryGetter" => [D.find_memory, D._find_memory_for_main_module],
        "TypeFlowMetadata" => [D._inferred_type_of_field, D._inferred_type_of_local_variable, D._filter_inferred_type],
        "DartListBase" => [D.index_list, D.get_list_length, D.get_list_base_array],
        "PartialInstantiator" => [D.get_partial_instantiator_for_module, D.get_one_type_argument_forwarder, D.get_two_type_argument_forwarder],
        "_ClosureTrampolineGenerator" => [D.get_tear_off_closure, D.get_closure],
        "_ClosureArgumentsToVtableEntryDispatcherGenerator" => [D.get_closure_arguments_dispatcher, D._handle_optional_positional_case,
                                                               D._handle_optional_named_case, D._verify_assumptions],
        "SingleClosureTarget" => [D.SingleClosureTarget__],
    ]
    for (row, fs) in uses, f in fs
        @test takes(f, by[row])
    end
    # `generate` is each generator's method: one per generator, each taking its struct
    for G in (D._ClosureTrampolineGenerator, D._ClosureDynamicEntryGenerator, D._ClosureArgumentsToVtableEntryDispatcherGenerator)
        @test hasmethod(D.generate, Tuple{G,W.WasmBuilder.InstructionsBuilder,Vector{W.WasmBuilder.IR.Local},Nothing})
    end
    # dart's constructors of the classes Julia never makes take the object they would initialize, which has no value
    @test hasmethod(D.NodeCounter, Tuple{D.NodeCounter,D.KernelNodes}) && !hasmethod(D.NodeCounter, Tuple{D.KernelNodes})
    @test hasmethod(D.PartialInstantiator, Tuple{D.PartialInstantiator,D.KernelNodes,W.WasmBuilder.ModuleBuilder}) &&
          !hasmethod(D.PartialInstantiator, Tuple{D.KernelNodes,W.WasmBuilder.ModuleBuilder})
    for G in (D._ClosureTrampolineGenerator, D._ClosureDynamicEntryGenerator, D._ClosureArgumentsToVtableEntryDispatcherGenerator, D.SingleClosureTarget)
        @test any(m -> length(m.sig.parameters) >= 2 && m.sig.parameters[2] === G, methods(G))
    end
    @test hasmethod(D.SingleClosureTarget__, Tuple{D.SingleClosureTarget,D.CallTarget,D.ParameterInfo})
    # the importers' abstract base runs only as a subclass's super initializer, the Kernel table's NoCounterpart
    @test takes(D._WasmImporter, W.NoCounterpart) && takes(D.single_closure_target, W.NoCounterpart)
end

module NativeCases
@noinline g(x::Int) = x + 1
@inline h(x::Int) = 2x
entry(x::Int) = g(x) + h(x)
end

@testset "the definitions Julia answers: the inferred types, the pragmas, a constant's module, against native Julia" begin
    local data = D.build_module_output_data(D.DefaultModuleStrategy(D.WasmCompilerOptions_default_options()))
    local t = D.Translator(W.build_nir(W.check_subset(NativeCases.entry, (Int,), "translator", Base.get_world_counter()), "test"), data, D.TranslatorOptions())
    local mi = t.component.entry
    # a parameter's inferred type is Julia's: the type the specialization binds it to
    @test D._inferred_type_of_parameter_variable(t, mi, 2) === mi.specTypes.parameters[2] === Int
    @test rejects(() -> D._inferred_type_of_parameter_variable(t, mi, 3), "has no parameter 3")
    @test D.type_of_checked_parameter_variable(t, mi, 2) === Int
    # a return value's inferred type is Julia's inference's
    @test D._inferred_type_of_return_value(t, mi) === only(Base.return_types(NativeCases.entry, (Int,))) === Int
    @test D.type_of_return_value(t, mi) === Int
    # the positional types to check are the specialization's
    @test D._types_from_positional_parameters(t, mi, [W.NirArgument(2)]) == Type[Int]
    @test D._types_from_positional_parameters(t, mi, W.NirArgument[]) == Type[]
    @test D.get_parameters_to_check(t, mi).positional_to_type_check == Type[Int]
    # a pragma is Julia's declaration standing for it: @noinline, @inline, the entry's export name
    local mg = Core.Compiler.specialize_method(Base._which(Base.signature_type(NativeCases.g, (Int,))))
    local mh = Core.Compiler.specialize_method(Base._which(Base.signature_type(NativeCases.h, (Int,))))
    @test Core.Compiler.is_declared_noinline(mg.def) && D.get_pragma(t, mg, "wasm:never-inline", true) === true
    @test Core.Compiler.is_declared_inline(mh.def) && D.get_pragma(t, mh, "wasm:prefer-inline", true) === true
    @test D.get_pragma(t, mh, "wasm:never-inline", true) === nothing && D.get_pragma(t, mg, "wasm:prefer-inline") === nothing
    @test D.get_pragma(t, mi, "wasm:export", "x") == "entry"
    @test D.get_pragma(t, Int, "wasm:export") === nothing
    # a constant's module: ModuleOutputData places none (one main module), so the backend places it
    @test D.module_for_constant(t, W.NirConst(Core.Const(1))) === nothing
end
end
