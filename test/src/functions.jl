# functions.dart (src/functions.jl): the shapes of dynamic calls. A shape's kind says whether it calls a
# getter, a setter or a method; a method shape matches a Julia method by its positional arity (a
# trailing vararg takes any number), and passes no type arguments or named ones, which a Julia
# method's body never declares; shapes compare and hash by their fields, as dart's do.

module FunctionsTest

using Test
using WasmTarget

const WT = WasmTarget
const W = WasmTarget.Dart2Wasm

module Targets
two(a::Int, b::Int) = a + b
rest(a::Int, xs::Int...) = a + length(xs)   # sum over a tuple of any length is a dynamic kwcall to the verifier
end

nir_body(f, at) = only(b for b in WT.build_nir(WT.check_subset(f, at, "functions", Base.get_world_counter()), "functions") if b.ci.def.def.name === nameof(f))

@testset "CallShape" begin
    local m = W.MethodCallShape(:two, 0, 2, Symbol[])
    local g = W.GetterCallShape(:x)
    local s = W.SetterCallShape(:x)
    @test (W.is_method(m), W.is_getter(m), W.is_setter(m)) == (true, false, false)
    @test (W.is_method(g), W.is_getter(g), W.is_setter(g)) == (false, true, false)
    @test (W.is_method(s), W.is_getter(s), W.is_setter(s)) == (false, false, true)
    @test W.total_argument_count(W.MethodCallShape(:f, 1, 2, [:a, :b])) == 5
    @test W.is_index_set(W.MethodCallShape(:setindex!, 0, 3, Symbol[])) && !W.is_index_set(m)

    @test m == W.MethodCallShape(:two, 0, 2, Symbol[]) && hash(m) == hash(W.MethodCallShape(:two, 0, 2, Symbol[]))
    @test m != W.MethodCallShape(:two, 0, 3, Symbol[]) && m != W.copy_with_name(m, :three)
    @test W.copy_with_name(m, :three) == W.MethodCallShape(:three, 0, 2, Symbol[])
    @test g == W.GetterCallShape(:x) && g != s && hash(g) != hash(s)      # a getter and a setter of one name differ
    @test length(Set{W.CallShape}([m, W.MethodCallShape(:two, 0, 2, Symbol[]), g, s])) == 3

    @test sprint(show, W.MethodCallShape(:f, 1, 2, [:a, :b])) == "MethodCallShape(f types:1 pos:2 names:a-b)"
    @test sprint(show, W.MethodCallShape(:f, 0, 0, Symbol[])) == "MethodCallShape(f)"
    @test sprint(show, g) == "GetterCallShape(x)" && sprint(show, s) == "SetterCallShape(x)"

    # the sealed class itself is constructed only through a kind's super initializer, a NoCounterpart: no call
    # is written
    @test hasmethod(W.CallShape, Tuple{WT.NoCounterpart,Symbol}) && !hasmethod(W.CallShape, Tuple{Symbol})
    # a constructor's allocator, initializer and body function types: each takes the constructor's initializer
    # list, a NoCounterpart (a Julia constructor is one method, typed by visitProcedure), and its row names itself
    for f in (W.visit_constructor, W._get_constructor_allocator_type, W._get_initializer_type, W._get_constructor_body_type, W._get_constructor_input_types)
        @test any(m -> length(m.sig.parameters) >= 3 && m.sig.parameters[3] === WT.NoCounterpart, methods(f))
    end
    local ie = try; WT.no_counterpart_rejection("Initializer", "functions.dart", "functions"); nothing; catch x; x; end
    @test ie isa WT.RejectionError && ie.rejection isa WT.Internal && occursin("the no-counterpart table's Initializer row, no counterpart", ie.rejection.site)

    local two = nir_body(Targets.two, (Int, Int))
    @test W.matches_target(W.MethodCallShape(:two, 0, 2, Symbol[]), two)
    @test !W.matches_target(W.MethodCallShape(:two, 0, 1, Symbol[]), two)   # too few
    @test !W.matches_target(W.MethodCallShape(:two, 0, 3, Symbol[]), two)   # too many
    @test !W.matches_target(W.MethodCallShape(:two, 1, 2, Symbol[]), two)   # a type argument
    @test !W.matches_target(W.MethodCallShape(:two, 0, 2, [:k]), two)       # a named argument
    local rest = nir_body(Targets.rest, (Int, Int, Int))
    @test W.matches_target(W.MethodCallShape(:rest, 0, 1, Symbol[]), rest)  # the vararg takes none
    @test W.matches_target(W.MethodCallShape(:rest, 0, 4, Symbol[]), rest)  # or any number
    @test !W.matches_target(W.MethodCallShape(:rest, 0, 0, Symbol[]), rest)
end

module Members
f(x::Int) = x + 1
end

@testset "FunctionCollector: names, selector uses, translated procedures" begin
    local data = W.build_module_output_data(W.DefaultModuleStrategy(W.WasmCompilerOptions_default_options()))
    local t = W.Translator(WasmTarget.build_nir(WT.check_subset(Members.f, (Int,), "functions", Base.get_world_counter()), "test"), data, W.TranslatorOptions())
    W._init_modules(t, nothing)
    collect(W.ClassInfoCollector(t))
    local fc = t.functions[]
    local mi = only(b.ci.def for b in t.component if b.ci.def.def.name === :f)
    local shape = W.MethodCallShape(:f, 0, 1, Symbol[])
    @test W.get_dynamic_forwarder_name(fc, mi, shape) == W.get_function_name(fc, mi) * " (MethodCallShape(f pos:1))"
    @test W.get_invocation_creator_stub_name(fc, shape) == "Invocation creator (MethodCallShape(f pos:1))"
    @test !W.has_dynamic_selector_call(fc, shape)
    push!(fc._called_dynamic_selectors, shape)
    @test W.has_dynamic_selector_call(fc, shape)
    @test isempty(W.translated_procedures(fc))
    # a selector whose targets cover class ids 3..4 for `mi`: neither class is allocated, so the
    # member waits for each; the class's allocation then makes its function, once
    local s = W.SelectorInfo__(t.dispatch_table[], 0, "f", 1; is_setter = false, is_index_setter = false)
    s.use_multiple_entry_points[] = false
    local RT = NamedTuple{(:range, :target),Tuple{W.Range,WasmTarget.Reference}}
    s._normal = W.SelectorTargets(RT[(range = W.Range(3, 4), target = mi)], RT[(range = W.Range(3, 4), target = mi)], RT[])
    W.record_selector_use(fc, s, false)
    @test 0 in fc._called_selectors && fc._pending_allocation[3] == [mi] && fc._pending_allocation[4] == [mi]
    @test W.get_existing_function(fc, mi) === nothing
    W.record_selector_use(fc, s, false)                     # a selector already used: nothing again
    @test fc._pending_allocation[3] == [mi]
    W.record_class_allocation(fc, 3)
    @test W.get_existing_function(fc, mi) !== nothing && W.translated_procedures(fc) == [mi]

    # a dynamic call's signature by its shape: the top type throughout, the receiver nullable for a
    # dispatcher, no result for a setter or an index set
    local top = t.top_type[]
    local nn = W.WasmBuilder.with_nullability(top, false)
    local g = W.make_dynamic_dispatcher_signature(t, W.GetterCallShape(:x))
    @test g.inputs == [top] && g.outputs == [top]
    @test W.make_dynamic_forwarder_signature(t, W.GetterCallShape(:x)).inputs == [nn]
    local st = W.make_dynamic_forwarder_signature(t, W.SetterCallShape(:x))
    @test st.inputs == [nn, top] && isempty(st.outputs)
    local mt = W.make_dynamic_dispatcher_signature(t, W.MethodCallShape(:f, 0, 2, [:k]))
    @test mt.inputs == [top, top, top, top] && mt.outputs == [top]
    # a type argument is a Type, a class of every world: the runtime's roots take one
    # (_TypeError._throwAsCheckError's tested type), so its value type is the type argument's input
    local ta = W.make_dynamic_dispatcher_signature(t, W.MethodCallShape(:f, 1, 0, Symbol[]))
    @test ta.inputs == [top, W.translate_type(t, Type)] && ta.outputs == [top]
    @test isempty(W.make_dynamic_dispatcher_signature(t, W.MethodCallShape(:setindex!, 0, 2, Symbol[])).outputs)
    @test W.make_dynamic_dispatcher_signature(t, W.GetterCallShape(:y)) === g     # one type per signature

    # a dynamic selector's targets are the members _lookupTarget answers for the Kernel table's DynamicInvocation
    # row, a NoCounterpart: the map holds no value, so a selector's use records nothing and an allocated class
    # asks for no forwarder; a MethodInstance cannot be a target, and the forwarder's path takes none
    local dshape = W.GetterCallShape(:f)                   # a shape no call has used yet
    local ds = W.DynamicSelector(Val(:_), dshape, W.make_dynamic_forwarder_signature(t, dshape))
    ds.targets[] = W.LinkedHashMap{Int,WT.NoCounterpart}()
    W.record_dynamic_selector_use(fc, ds)
    @test dshape in fc._called_dynamic_selectors && !haskey(fc._pending_allocation_dynamic, 7)
    @test W.record_class_allocation(fc, 7) === nothing && 7 in fc._allocated_classes
    @test W.get_existing_dynamic_forwarder(fc, mi, dshape) === nothing
    @test fieldtype(W.DynamicSelector, :targets) === WT.Late{WT.LinkedHashMap{Int,WT.NoCounterpart}}
    for (f, i) in ((W.get_dynamic_forwarder, 3), (W.record_class_dynamic_target_use, 5))
        @test only(methods(f)).sig.parameters[i] === WT.NoCounterpart
    end
    @test !applicable(W.get_dynamic_forwarder, fc, mi, dshape)

    # an Invocation is noSuchMethod's, which Julia lacks: the invocation creator's path takes a dynamic call's
    # shape, the Kernel table's DynamicInvocation row, a NoCounterpart, so no call is written
    @test only(methods(W.get_invocation_creator_stub)).sig.parameters[3] === WT.NoCounterpart
    @test only(methods(W.make_invocation_creator_signature)).sig.parameters[3] === WT.NoCounterpart
    local e2 = try; WT.no_counterpart_rejection("DynamicInvocation", "functions.dart:875 makeInvocationCreatorSignature", "functions"); nothing; catch x; x; end
    @test e2 isa WT.RejectionError && e2.rejection isa WT.Internal && occursin("the Kernel table's DynamicInvocation row", e2.rejection.site)
    # an instance field's getter takes its class's reference and returns the field's type
    local ftg = W._FunctionTypeGenerator(t, false, false)
    local cf = WT.ClassField(Int, 1, "x", Int, false)
    local ft = W.visit_field(ftg, cf, WT.FieldReference(cf, WT.FieldReferenceKind_getter))
    @test length(ft.inputs) == 1 && length(ft.outputs) == 1
end

module Callables
struct Adder
    k::Int
end
@noinline (a::Adder)(x::Int32) = a.k + Int(x)
use(k::Int, x::Int32) = Adder(k)(x)
end

@testset "makeFunctionTypeForBody and typeOfCheckedParameterVariable" begin
    local data = W.build_module_output_data(W.DefaultModuleStrategy(W.WasmCompilerOptions_default_options()))
    local t = W.Translator(WasmTarget.build_nir(WT.check_subset(Callables.use, (Int, Int32), "functions", Base.get_world_counter()), "test"), data, W.TranslatorOptions())
    W._init_modules(t, nothing)
    collect(W.ClassInfoCollector(t))
    local call = only(b.ci.def for b in t.component if b.ci.def.specTypes <: Tuple{Callables.Adder,Vararg})
    local use = only(b.ci.def for b in t.component if b.ci.def.def.name === :use)
    # a parameter's checked type is the specialization's, counting the callee as 1
    @test W.type_of_checked_parameter_variable(t, call, 2) === Int32
    @test_throws WT.RejectionError W.type_of_checked_parameter_variable(t, call, 3)
    # the body's signature: the receiver (the callable's value), then the parameters, then the return
    local ft = W.make_function_type_for_body(t, call, false, false)
    @test ft.inputs == [W.translate_type(t, Callables.Adder), W.translate_type(t, Int32)] && ft.outputs == [W.translate_return_type(t, Int)]
    @test isempty(W.make_function_type_for_body(t, call, true, false).outputs)
    # a member whose callee is a singleton function has no receiver: dart's assert, located
    @test_throws WT.RejectionError W.make_function_type_for_body(t, use, false, false)
end

module Lambdas
@noinline apply(f, x::Int) = f(x)
function use(k::Int, x::Int)
    @noinline inner(y) = y * k
    return apply(inner, x) + apply(@noinline(y -> y + k), x)
end
end

@testset "a closure's function type and name; a tear-off's type" begin
    local data = W.build_module_output_data(W.DefaultModuleStrategy(W.WasmCompilerOptions_default_options()))
    local t = W.Translator(WasmTarget.build_nir(WT.check_subset(Lambdas.use, (Int, Int), "functions", Base.get_world_counter()), "test"), data, W.TranslatorOptions())
    W._init_modules(t, nothing)
    collect(W.ClassInfoCollector(t))
    local fc = t.functions[]
    local use = only(b.ci.def for b in t.component if b.ci.def.def.name === :use)
    local c = W.Closures(t, use; find_captures = true)
    local bodies = [b for b in t.component if (Base.unwrap_unionall(b.ci.def.specTypes).parameters[1]) <: Function && !Base.issingletontype(Base.unwrap_unionall(b.ci.def.specTypes).parameters[1])]
    local named = only(b for b in bodies if occursin("inner", string(nameof(Base.unwrap_unionall(b.ci.def.specTypes).parameters[1]))))
    local anon = only(b for b in bodies if b !== named)
    local lam = W.Lambda__(named, :functions, use, c, 0)
    local ft = W.get_lambda_function_type(fc, lam)
    @test ft.inputs == [W.closure_context_field_type(), W.translate_type(t, Int)] && ft.outputs == [W.translate_type(t, Int)]
    local where_ = string(named.ci.def.def.file, ":", named.ci.def.def.line)
    @test W.get_lambda_function_name(fc, lam) == W.get_function_name(fc, use) * " closure inner at " * where_
    @test W.get_lambda_function_name(fc, W.Lambda__(anon, :functions, use, c, 1)) == W.get_function_name(fc, use) * " closure at " * string(anon.ci.def.def.file, ":", anon.ci.def.def.line)
    # a tear-off returns the closure's value, the type of its callee
    local callee = Base.unwrap_unionall(named.ci.def.specTypes).parameters[1]
    local tt = W.make_tear_off_function_type(t, named, nothing)
    @test isempty(tt.inputs) && tt.outputs == [W.translate_type(t, callee)]
    @test W.make_tear_off_function_type(t, named, t.top_type[]).inputs == [t.top_type[]]
end

module Boxes
@noinline id_any(v::Vector{Any}, i::Int64) = v[i]
kind(p::Ptr{Nothing}) = Int64(UInt64(p))
kind(x::Int64) = -x
f(n::Int64) = (v = Any[n, Ptr{Nothing}(UInt64(n))]; kind(id_any(v, 2)) + 3 * kind(id_any(v, 1)))
end

# Value classes are always implicitly allocated (functions.dart:71): every primitive class with a
# wasm value type, builtin or promoted (primitive_register), has its box recorded allocated, so a target
# pending on its class is compiled; a 128-bit integer, two halves, and a Ptr, a managed pointer's base and
# offset (src/julia/classes.jl managed_pointer), have none: each is recorded where a struct.new builds one
@testset "FunctionCollector.initialize: a primitive class's box, builtin or promoted, is allocated" begin
    local data = W.build_module_output_data(W.DefaultModuleStrategy(W.WasmCompilerOptions_default_options()))
    local t = W.Translator(WasmTarget.build_nir(WT.check_subset(Boxes.f, (Int64,), "functions", Base.get_world_counter()), "test"), data, W.TranslatorOptions())
    W._init_modules(t, nothing)
    collect(W.ClassInfoCollector(t))
    local fc = t.functions[]
    @test isempty(fc._allocated_classes)
    W.initialize(fc)
    local allocated(c) = W.class_id(t.class_info[c]) in fc._allocated_classes
    @test haskey(t.class_info, Ptr{Nothing}) && !allocated(Ptr{Nothing}) && allocated(Int64)
    @test haskey(t.class_info, Int128) && !allocated(Int128)
end

end # module FunctionsTest
