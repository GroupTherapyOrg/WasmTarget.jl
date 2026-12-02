# The definitions of code_generator.dart only a construct Julia has no counterpart for reaches: each takes a type
# of no value, NoCounterpart (src/julia/kernel.jl) or one of code_generator.dart's own classes made one by a field
# of type Union{}, so no call of it can be written; the row its body names, in KERNEL_TYPES or its sibling
# CODE_GENERATOR_NO_COUNTERPART (src/julia/code_generator_no_counterpart.jl), is the one source of its reason.

module CodeGeneratorNoCounterpartTest

using Test
using WasmTarget

const W = WasmTarget
const D = WasmTarget.Dart2Wasm
const IR = WasmTarget.WasmBuilder.IR
const FILE = "dart2wasm/lib/code_generator.dart"

# Julia's own answer to whether a struct type has a value: has_concrete_subtype, set by the layout
no_value(T::DataType) = (Base.datatype_fieldtypes(T); !Core.Compiler.has_concrete_subtype(T))

# the rejection `f()` raises, or nothing
rejection(f) = try; f(); nothing; catch e; e isa W.RejectionError ? e : rethrow(); end

# the parameter types of the one method of `f` whose receiver is `self` (nothing: f's only method)
params(f, self = nothing) = Base.unwrap_unionall(only(m for m in methods(f) if self === nothing || m.sig.parameters[2] === self).sig).parameters[2:end]

# the type a row's counterpart names, read as KERNEL_TYPES' counterparts are, in WasmTarget
row_type(c::String) = foldl((v, p) -> getglobal(v, Symbol(p)), split(c, '.'); init = W)

kernel_row_is_none(library::String, name::String) =
    let i = findfirst(p -> p.first == (library, name), W.KERNEL_TYPES)
        i !== nothing && W.KERNEL_TYPES[i].second[1] == "NoCounterpart"
    end

@testset "the code generator's table: each row a type of no value, its reason Julia's answer" begin
    @test no_value(W.NoCounterpart)
    @test allunique(first.(W.CODE_GENERATOR_NO_COUNTERPART))
    # no row is also a Kernel row: one source of each reason
    @test !any(r -> any(k -> k.first == r.first, W.KERNEL_TYPES), W.CODE_GENERATOR_NO_COUNTERPART)
    for ((library, name), (counterpart, why)) in W.CODE_GENERATOR_NO_COUNTERPART
        local T = row_type(counterpart)
        @test T isa DataType && no_value(T) && (T === W.NoCounterpart || any(i -> fieldtype(T, i) === Union{}, 1:fieldcount(T)))
        @test startswith(why, "no counterpart: ") && occursin(r"julia/\S+:\d+", why)
        local e = rejection(() -> W.code_generator_no_counterpart_rejection((library, name), "$library $name", "test"))
        @test e !== nothing && e.rejection isa W.Internal && occursin("the code generator's table's $name row, $why", e.rejection.site)
    end
    # a Kernel node outside ast.dart is read from KERNEL_TYPES: a visitor's default arm
    local v = rejection(() -> W.code_generator_no_counterpart_rejection(("kernel/lib/visitor.dart", "VisitorDefault"), "a", "test"))
    @test v.rejection isa W.Internal && occursin("the Kernel table's VisitorDefault row, no counterpart", v.rejection.site)
    # a row no table holds, and a Kernel row that has a counterpart, are refused, located, never a reason made up
    local u = rejection(() -> W.code_generator_no_counterpart_rejection((FILE, "NoSuchClass"), "a", "test"))
    @test u.rejection isa W.Internal && occursin("no row for $FILE NoSuchClass", u.rejection.site)
    local k = rejection(() -> W.code_generator_no_counterpart_rejection(("kernel/lib/ast.dart", "StaticInvocation"), "a", "test"))
    @test k.rejection isa W.Internal && occursin("the Kernel row for StaticInvocation is NirInvoke", k.rejection.site)
end

@testset "Kernel nodes Julia lowers away, and the helpers only they reach, take NoCounterpart" begin
    local A = D.AstCodeGenerator
    # (function, the parameter's position after the receiver, the Kernel row)
    for (f, i, row) in (
            (D.visit_super_method_invocation, 1, "SuperMethodInvocation"), (D.visit_super_property_get, 1, "SuperPropertyGet"),
            (D.visit_super_property_set, 1, "SuperPropertySet"), (D._lookup_super_target, 1, "SuperMethodInvocation"),
            (D.visit_function_invocation, 1, "FunctionInvocation"), (D.visit_local_function_invocation, 1, "LocalFunctionInvocation"),
            (D._generate_direct_closure_call, 1, "FunctionInvocation"), (D._generate_closure_invocation, 1, "FunctionInvocation"),
            (D._handle_dynamic_invocation, 1, "DynamicInvocation"),
            (D.visit_string_concatenation, 1, "StringConcatenation"), (D.visit_list_literal, 1, "ListLiteral"),
            (D.visit_map_literal, 1, "MapLiteral"), (D.visit_set_literal, 1, "SetLiteral"), (D.visit_null_check, 1, "NullCheck"),
            (D.visit_function_declaration, 1, "FunctionDeclaration"), (D.visit_function_expression, 1, "FunctionExpression"),
            (D._instantiate_closure, 1, "FunctionExpression"), (D._push_closure, 1, "FunctionExpression"),
            (D._push_context, 1, "FunctionExpression"), (D.setup_lambda_parameters_and_contexts, 1, "FunctionExpression"),
            (D._conditional, 1, "IfStatement"))
        @test params(f, A)[i + 1] === W.NoCounterpart
        @test kernel_row_is_none("kernel/lib/ast.dart", row)
    end
    # a visitor's default arm: the NIR sums are matched @exhaustive, so no node reaches it
    @test params(D.default_expression, A)[2] === W.NoCounterpart && params(D.unimplemented, A)[2] === W.NoCounterpart
    @test kernel_row_is_none("kernel/lib/visitor.dart", "VisitorDefault")
    # the dynamic call site collector visits no Julia statement: a call of a function value is an invoke
    @test params(D.visit_function_invocation, D.DynamicCallSiteCollector)[2] === W.NoCounterpart
    # a suspend state's helpers: an async or sync* function's, the AsyncMarker row
    @test kernel_row_is_none("kernel/lib/ast.dart", "AsyncMarker")
    @test params(D.restore_suspend_state_context)[3] === W.NoCounterpart
    @test params(D.restore_this_and_context_chain)[2] === W.NoCounterpart
    @test params(D.clone_function_level_context)[4] === W.NoCounterpart
end

@testset "dart's constructs that are no Kernel node take NoCounterpart, each its row" begin
    local A = D.AstCodeGenerator
    local row(library, name) = any(r -> r.first == (library, name) && r.second[1] == "NoCounterpart", W.CODE_GENERATOR_NO_COUNTERPART)
    for (f, self, i, key) in (
            (D.setup_parameters_for_checked_entry, A, 1, ("dart2wasm/lib/translator.dart", "Translator.needToCheckTypesFor")),
            (D.setup_parameters_for_unchecked_entry, A, 1, ("dart2wasm/lib/translator.dart", "Translator.needToCheckTypesFor")),
            (D._generate_argument_type_check, A, 3, ("dart2wasm/lib/translator.dart", "Translator.needToCheckTypesFor")),
            (D._make_multiple_entry_point, D.SynchronousProcedureCodeGenerator, 1, ("dart2wasm/lib/translator.dart", "Translator.needToCheckTypesFor")),
            (D._make_multiple_entry_point_shared_body, D.SynchronousProcedureCodeGenerator, 1, ("dart2wasm/lib/translator.dart", "Translator.needToCheckTypesFor")),
            (D._generate_type_argument_bound_check, A, 2, (FILE, "AstCodeGenerator.typeLocals")),
            (D.instantiate_type_parameter, A, 1, (FILE, "AstCodeGenerator.typeLocals")),
            (D.emit_unimplemented_external_error, A, 1, ("kernel/lib/ast.dart", "Member.isExternal")),
            (D.throw_wasm_ref_error, A, 1, ("sdk/lib/_wasm/wasm_types.dart", "WasmAnyRef")),
            (D._get_constructor_argument_locals, D.ConstructorCodeGeneratorBase, 1, (FILE, "ConstructorCodeGeneratorBase")),
            (D._setup_constructor_parameters, D.ConstructorCodeGeneratorBase, 1, (FILE, "ConstructorCodeGeneratorBase")))
        @test params(f, self)[i + 1] === W.NoCounterpart
        @test row(key...)
    end
end

@testset "code_generator.dart's classes Julia has no counterpart for are structs of no value" begin
    for ((library, name), (counterpart, why)) in W.CODE_GENERATOR_NO_COUNTERPART
        counterpart == "NoCounterpart" && continue
        local T = row_type(counterpart)
        @test library == FILE && T === getglobal(D, Symbol(name)) && no_value(T)
    end
    # each class's own members take it, so none can be called
    for (f, T) in ((D.generate_internal, D.TearOffCodeGenerator), (D.generate_internal, D.DynamicForwarderCodeGenerator),
                   (D._generate_dynamic_tear_off_forwarder, D.DynamicForwarderCodeGenerator),
                   (D._generate_dynamic_method_forwarder, D.DynamicForwarderCodeGenerator),
                   (D._generate_dynamic_getter_forwarder, D.DynamicForwarderCodeGenerator),
                   (D._generate_dynamic_setter_forwarder, D.DynamicForwarderCodeGenerator),
                   (D.generate, D.InvocationCreationStubGenerator),
                   (D.generate_internal, D.ConstructorInitializerCodeGenerator), (D.generate_initializer_list, D.ConstructorInitializerCodeGenerator),
                   (D.generate_redirecting_initializer_list, D.ConstructorInitializerCodeGenerator),
                   (D._setup_initializer_list_parameters_and_contexts, D.ConstructorInitializerCodeGenerator),
                   (D.get_type_fields, D.ConstructorInitializerCodeGenerator), (D._setup_default_field_values, D.ConstructorInitializerCodeGenerator),
                   (D.visit_variable_get, D.ConstructorInitializerCodeGenerator),
                   (D.generate_internal, D.ConstructorAllocatorCodeGenerator), (D.generate_constructor_allocator, D.ConstructorAllocatorCodeGenerator),
                   (D.generate_internal, D.ConstructorBodyCodeGenerator), (D.generate_constructor_body, D.ConstructorBodyCodeGenerator),
                   (D._setup_constructor_body_parameters_and_contexts, D.ConstructorBodyCodeGenerator),
                   (D.generate_internal, D.EagerStaticFieldInitializerCodeGenerator), (D.generate_internal, D.SynchronousLambdaCodeGenerator),
                   (D.generate_internal, D.UnreachableCodeGenerator), (D.range_size, D.BrTableInfo), (D.emit_br_table_expr, D.BrTableInfo))
        @test any(m -> m.sig.parameters[2] === T, methods(f))
    end
    # dart's constructors take the construct of no value as a NoCounterpart: a real member cannot be passed
    local ft = IR.FunctionType
    for f in (D.TearOffCodeGenerator, D.ConstructorCodeGeneratorBase, D.ConstructorInitializerCodeGenerator,
              D.ConstructorAllocatorCodeGenerator, D.ConstructorBodyCodeGenerator, D.UnreachableCodeGenerator)
        @test !hasmethod(f, Tuple{D.Translator, ft, Core.MethodInstance}) && hasmethod(f, Tuple{D.Translator, ft, W.NoCounterpart})
    end
    @test hasmethod(D.InvocationCreationStubGenerator, Tuple{D.Translator, W.NoCounterpart})
    @test hasmethod(D.SynchronousLambdaCodeGenerator, Tuple{D.Translator, W.NoCounterpart})
    @test hasmethod(D.BrTableInfo_build, Tuple{W.NoCounterpart, Function}) && hasmethod(D.BrTableInfo__is_too_sparse, Tuple{Int64, Int64, W.NoCounterpart})
    # each struct's inner constructor rejects with its own row, when the NoCounterpart could be made (it cannot)
    @test rejection(() -> W.NoCounterpart()).rejection isa W.Internal
end

end
