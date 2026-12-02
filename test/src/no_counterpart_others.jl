# The definitions of dart2wasm's types.dart, constants.dart, kernel_nodes.dart, dynamic_dispatchers.dart,
# functions.dart and wasm_builder's element.dart that Julia has no counterpart for, each made unreachable by
# construction: a parameter typed NoCounterpart, which no value inhabits, read from one row of KERNEL_TYPES or of
# NO_COUNTERPART_CONSTRUCTS (src/julia/kernel.jl); and the runtime's throwers, whose never-returning bodies are
# ports (Julia's throw), never a helper's rejection.
module NoCounterpartOthersTest

using Test
using WasmTarget

const W = WasmTarget
const D = WasmTarget.Dart2Wasm
const NC = W.NoCounterpart

# the parameter types of `f`'s one method whose first parameter (after the function) is a subtype of `S`
sig_of(f, S) = only(Base.unwrap_unionall(m.sig).parameters[2:end] for m in methods(f) if Base.unwrap_unionall(m.sig).parameters[2] <: S)

@testset "a definition Julia has no counterpart for takes a NoCounterpart, its why one row's" begin
    # (definition, its receiver's type, the position of its NoCounterpart among its own parameters)
    for (f, S, k) in ((D.named_parameter_type, D.Types, 2), (D.core_types, D.Types, 2), (D.core_types, D.RuntimeTypeInformation, 2),
                      (D.core_types, D.Constants, 2), (D._make_record_type, D.Types, 3), (D._make_function_type, D.Types, 3),
                      (D._uninitialized_hash_base_index_constant, D.ConstantCreator, 2), (D.list_base_class, D.KernelNodes, 2),
                      (D.throw_wasm_ref_error, D.KernelNodes, 2), (D.make_invocation_creator_signature, D.Translator, 2),
                      (D.get_invocation_creator_stub, D.FunctionCollector, 2), (D.create_getter_invocation_object, D.Translator, 3),
                      (D.create_setter_invocation_object, D.Translator, 3), (D.generate_dynamic_closure_call_shape_and_type_check, D.Translator, 7))
        @test sig_of(f, S)[k] === NC
    end
    # wasm_builder's sealed ActiveElementSegment: its own constructor runs only as a subclass's super initializer
    @test only(methods(W.WasmBuilder.IR.ActiveElementSegment)).sig.parameters[2] === NC
    # each row the definitions read rejects naming itself, Internal: the no-counterpart table's and the Kernel table's
    for (row, table) in (("_NamedParameter", "no-counterpart table"), ("_RecordType", "no-counterpart table"),
                         ("_FunctionType", "no-counterpart table"), ("Object.noSuchMethod", "no-counterpart table"),
                         ("LibraryIndex", "no-counterpart table"), ("CoreTypes", "Kernel table"), ("DynamicInvocation", "Kernel table"),
                         ("SuperInitializer", "Kernel table"))
        local e = try; W.no_counterpart_rejection(row, "no_counterpart_others", "no_counterpart_others"); nothing; catch x; x; end
        @test e isa W.RejectionError && e.rejection isa W.Internal && occursin("the $table's $row row, no counterpart", e.rejection.site)
    end
    # every row of the no-counterpart table names its counterpart and its why, the form a NoCounterpart table takes
    @test all(r -> r.second isa Tuple{String,String}, W.NO_COUNTERPART_CONSTRUCTS)
    @test count(r -> r.second[1] == "NoCounterpart", W.NO_COUNTERPART_CONSTRUCTS) == length(W.NO_COUNTERPART_CONSTRUCTS) - 2
    # CFECrashError, the front end's crash, holds a field of type Union{}: its toString's receiver has no value
    @test fieldtype(D.CFECrashError, :_never) === Union{}
end

@testset "dynamic_dispatchers.dart: no dispatcher's code generator exists" begin
    # a dispatcher is generated only for a dynamic call (D32): its generator holds a field of type Union{}, as
    # NoCounterpart does, and the row registering it names it
    @test fieldtype(D._DynamicDispatcherCodeGenerator, :_never) === Union{}
    local row = only(r for r in W.NO_COUNTERPART_CONSTRUCTS if r.first[2] == "_DynamicDispatcherCodeGenerator")
    @test row.second[1] == "Dart2Wasm._DynamicDispatcherCodeGenerator"
    # its every constructor takes the caller's shape, a dynamic call's, as a NoCounterpart
    @test all(m -> NC in Base.unwrap_unionall(m.sig).parameters, methods(D._DynamicDispatcherCodeGenerator))
end

@testset "closures.dart, constructor_info.dart: no capture and no context can be written" begin
    @test fieldtype(D.Closures, :captures) === Dict{Union{},D.Capture} && fieldtype(D.Closures, :contexts) === IdDict{Union{},D.Context}
    @test isconst(D.Closures, :_is_this_captured)
end

@testset "the runtime's throwers are bodies: Julia's throw, never a helper's rejection" begin
    local es = [e for e in W.REGISTRY if e isa W.ParityEntry && e.ported && any(m -> m.module === W.Runtime, e.methods) &&
                any(a -> endswith(e.anchor, a), ("errors_patch.dart:40 Error._throw", "errors_patch.dart:19 Error._throwWithCurrentStackTrace",
                                                 "errors_patch.dart:76 _TypeError._throwAsCheckError", "type.dart:1651 _throwInterfaceTypeAsCheckError0"))]
    @test length(es) == 4
    local k = W.rejection_only_kinds(es)
    @test all(e -> k[e.anchor] === :body, es)
    # Error._throw never returns: Julia's inference gives it Union{}, its body Julia's throw
    @test only(Base.return_types(W.Runtime.Error__throw)) === Union{}
end

end
