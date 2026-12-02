# dart2wasm's code_generator.dart from getLambdaCodeGenerator (:3502) on, ported (src/code_generator.jl):
# the code generators of tear-offs, forwarders, constructors, fields and lambdas, and the helpers of
# the switch, try and call statements. Each case is a located rejection of its kind, or a module run
# against native Julia (test/runner.jl).

module CodeGeneratorSubTest

using Test
using WasmTarget

const W = WasmTarget
const D = WasmTarget.Dart2Wasm
const B = WasmTarget.WasmBuilder
const IR = WasmTarget.WasmBuilder.IR

isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WTChild = Main.WTChild

# the rejection `f()` raises, or nothing
rejection(f) = try; f(); nothing; catch e; e isa W.RejectionError ? e : rethrow(); end

# node runs each case's module on its arguments, in one run: whether every answer is native Julia's
function answers_native(cases::Vector{WTChild.RunCase})
    local results = WTChild.run_cases(cases)
    foreach(r -> r.ok || println(r.label, ": ", r.why), results)
    return all(r -> r.ok, results)
end

@testset "code_generator.dart: the switch family: Julia's IR has no switch statement" begin
    # a switch statement's cases are a NoCounterpart (BrTableInfo's caseMap), so no jump table can be built:
    # every member reading it takes it, or the struct of no value
    @test fieldtype(D.BrTableInfo, :case_map) === Union{} && (Base.datatype_fieldtypes(D.BrTableInfo); !Core.Compiler.has_concrete_subtype(D.BrTableInfo))
    @test !hasmethod(D.BrTableInfo_build, Tuple{Dict{Int64,D.NoCounterpart}, Function})
    @test !hasmethod(D.BrTableInfo__is_too_sparse, Tuple{Int64, Int64, Dict{Int64,D.NoCounterpart}})
    @test hasmethod(D.BrTableInfo__, Tuple{Int64, Int64, D.NoCounterpart, Function})
    # dart's static constants and _rangeSize are values and arithmetic, dart's own
    @test D.BrTableInfo__minimum_table_occupancy === 0.5 && D.BrTableInfo__max_sparse_size === 50
    @test D.BrTableInfo__range_size(0, 4) == 5 && D.BrTableInfo__range_size(-3, 3) == 7
    # a backward jump's target is its initializer list over two wasm values, as dart's
    local mb = B.ModuleBuilder("m", nothing)
    local fb = B.define(mb.functions[], B.define_function(mb.types[], IR.ValueType[IR.NumType_i64], IR.ValueType[]), "f")
    local l = B.block(B.body(fb))
    local j = D.SwitchBackwardJumpInfo(B.locals(fb)[1], l)
    @test j.switch_value_local === B.locals(fb)[1] && j.loop_label === l && j.default_loop_label === nothing
end


# a program whose closed world holds DataType, the class of a closure's runtime type
is_int(r::Base.RefValue{Any}) = r[] isa Int64

# its translator as translate() leaves it before code: modules, closures and classes collected, the
# globals and constants made; built once for the file's cases
const TRANSLATOR = Ref{Any}()
let t = D.Translator(WasmTarget.build_nir(W.check_subset(is_int, (Base.RefValue{Any},), "code_generator_sub", Base.get_world_counter()), "test"),
        D.build_module_output_data(D.DefaultModuleStrategy(D.WasmCompilerOptions_default_options())), D.TranslatorOptions())
    D._init_modules(t, nothing)
    collect(t.closure_layouter[]); collect(t.class_info_collector[])
    t.globals[] = D.Globals(t); t.dart_globals[] = D.DartGlobals(t); t.constants[] = D.Constants(t)
    TRANSLATOR[] = t
end

@testset "code_generator.dart: MacroAssembler's closure accessors read #ClosureBase's context, vtable and function type where dart lays them out" begin
    local t = TRANSLATOR[]
    local layouter = t.closure_layouter[]
    # dart's layout (closures.dart:350-363): _Closure's context at FieldIndex.closureContext, #ClosureBase's vtable
    # and function type at closureVtable and closureRuntimeType; Julia's Function declares no field, so the
    # layouter lays the context on #ClosureBase, below Any's two-field header
    local base = layouter.closure_base_struct[]
    @test [get(base.field_names, i, nothing) for i in (D.FieldIndex_closure_context(), D.FieldIndex_closure_vtable(), D.FieldIndex_closure_runtime_type())] ==
          ["context", "vtable", "functionType"]
    local closure = IR.RefType(base; nullable = false)
    # each accessor's documented signature `[ref _Closure] -> [output]`, the output each one's own type, never read
    # back from the struct it reads: the builder, which refuses invalid wasm at the emitting instruction (D10),
    # takes its result as the function's output
    local mb = D.main_module(t)
    local input = IR.RefType(t.closure_info[].struct_; nullable = false)
    for (emit, output) in ((D.emit_instantiation_closure_check, IR.NumType_i32),
                           (D.emit_get_instantiated_closure, closure),
                           (D.emit_tear_off_check, IR.NumType_i32),
                           (D.emit_get_tear_off_receiver, t.top_type_non_nullable[]),
                           (D.emit_get_closure_vtable, IR.RefType(layouter._vtable_base_struct_uninitialized[]; nullable = false)))
        local fb = B.define(mb.functions[], B.define_function(mb.types[], IR.ValueType[input], IR.ValueType[output]), string(emit))
        local b = B.body(fb)
        B.local_get(b, B.locals(fb)[1])
        emit(b, t)
        @test B.var"end"(b) === nothing
    end
end

@testset "code_generator.dart: an invocation stub has no value: Julia has no noSuchMethod" begin
    local t = TRANSLATOR[]
    local mb = D.main_module(t)
    local shape = D.MethodCallShape(:f, 0, 1, Symbol[])
    local fb = B.define(mb.functions[], B.define_function(mb.types[], IR.ValueType[t.top_type[]], IR.ValueType[t.top_type[]]), "stub")
    # the stub's call shape is one that reaches noSuchMethod, a NoCounterpart: no stub can be made for a real shape
    @test !hasmethod(D.InvocationCreationStubGenerator, Tuple{D.Translator, D.MethodCallShape})
    @test fieldtype(D.InvocationCreationStubGenerator, :call_shape) === Union{}
    # the member noSuchMethod is invoked for is a NoCounterpart too: no Invocation can be made for a real name
    local L = typeof(B.locals(fb)[1])
    @test !hasmethod(D.create_invocation_object, Tuple{D.Translator, typeof(B.body(fb)), Symbol, L, L, L})
    @test hasmethod(D.create_invocation_object, Tuple{D.Translator, typeof(B.body(fb)), D.NoCounterpart, L, L, L})
end


@testset "code_generator.dart: a generator of a construct Julia replaces rejects at its constructor, Internal" begin
    local t = TRANSLATOR[]
    local mb = D.main_module(t)
    local ft = B.define_function(mb.types[], IR.ValueType[], IR.ValueType[])
    local body = only(nb for nb in t.component if nb.ci.def.def.name === :is_int)
    local mi = body.ci.def
    local field = W.ClassField(Base.RefValue{Any}, 1, "x", Any, true)
    local lambda = D.Lambda__(body, :code_generator_sub, mi, D.Closures(t, mi; find_captures = false), 0)
    # a dynamic forwarder takes getDynamicForwarder's target, a dynamic selector's, a NoCounterpart: a
    # MethodInstance cannot be passed, and the row's rejection names the trim verifier
    @test !hasmethod(D.DynamicForwarderCodeGenerator, Tuple{D.Translator, typeof(ft), typeof(mi), D.GetterCallShape})
    @test hasmethod(D.DynamicForwarderCodeGenerator, Tuple{D.Translator, typeof(ft), D.NoCounterpart, D.GetterCallShape})
    local e = rejection(() -> W.code_generator_no_counterpart_rejection(("dart2wasm/lib/code_generator.dart", "DynamicForwarderCodeGenerator"), "code_generator.dart:3808 DynamicForwarderCodeGenerator", "DynamicForwarderCodeGenerator"))
    @test e !== nothing && e.rejection isa W.Internal && occursin("trim verifier", e.rejection.site) &&
          occursin("DynamicForwarderCodeGenerator row", e.rejection.site)
    # Closures makes no Lambda: a lambda's code generator takes it as a NoCounterpart, so a Lambda cannot be passed
    for f in (D.SynchronousLambdaCodeGenerator, D.get_lambda_code_generator)
        @test !hasmethod(f, Tuple{D.Translator, typeof(lambda)}) && hasmethod(f, Tuple{D.Translator, D.NoCounterpart})
    end
    # an instance field's accessor is a field selector's target (_virtualCall), a generator of its own
    @test D.ImplicitFieldAccessorCodeGenerator(t, ft, field, true, false) isa D.ImplicitFieldAccessorCodeGenerator
end


@testset "code_generator.dart: the suspend-state helpers take a NoCounterpart: tasks are out of scope" begin
    local mi = only(nb for nb in TRANSLATOR[].component if nb.ci.def.def.name === :is_int).ci.def
    local mb = B.ModuleBuilder("m", nothing)
    local fb = B.define(mb.functions[], B.define_function(mb.types[], IR.ValueType[], IR.ValueType[]), "f")
    # the context it restores, and the function whose context the clone is of, are a suspend state's: the Kernel
    # table's AsyncMarker NoCounterpart, so a real Context or body cannot be passed
    @test !hasmethod(D.restore_this_and_context_chain, Tuple{typeof(B.body(fb)), D.Context, Nothing})
    @test hasmethod(D.restore_this_and_context_chain, Tuple{typeof(B.body(fb)), D.NoCounterpart, Nothing})
    @test !hasmethod(D.clone_function_level_context, Tuple{typeof(B.body(fb)), D.Closures, D.Context, W.NirBody})
    @test hasmethod(D.clone_function_level_context, Tuple{typeof(B.body(fb)), D.Closures, D.Context, D.NoCounterpart})
end

module UndefBitsCases
# `new` leaving isbits fields undefined: a number and an inline struct, each written before any read
struct P; x::Int; y::Int; end
mutable struct Late; set::Bool; v::Int; p::P; Late() = new(false); end
late(n::Int) = (l = Late(); l.v = n; l.p = P(n, 2n); l.set = true; l.set ? l.v + l.p.y : -1)
end

@testset "code_generator.dart: visitConstructorInvocation, an isbits field `new` leaves undefined is its type's zero bits" begin
    # Julia's frozen undef (emit_new_struct), which any one value refines; the case reads only fields it
    # set, so run by node it answers as native Julia
    local bytes = W.compile(UndefBitsCases.late, (Int,); optimize = false)
    @test answers_native([WTChild.RunCase("late($n)", bytes, (n,), UndefBitsCases.late(n)) for n in (3, -4)])
end

module RunTimeClassCases
# a closure capturing a variable of two types: Julia types the closure by the captured value's type
# (Core._typeof_captured_variable, apply_type), so its `new` names a class only run time knows,
# Union{Type{F{Nothing}}, Type{F{Int64}}}, and the captured value is wider than either case's field
@noinline maybe(x::Int) = x > 0 ? nothing : x
capture(x::Int) = (r = maybe(x); g = () -> r === nothing ? -1 : r::Int; g())
# two captures, one of two classes, the other one: F{A, Int64} or F{B, Int64}
struct A; v::Int; end
struct B; v::Int; end
@noinline pick(x::Int) = x > 0 ? A(x) : B(-x)
two(x::Int) = (p = pick(x); k = 2x; g = () -> p.v + k; g())
# a value of no field type of its class: Julia's `new` written as it is (Expr(:new), the form an inner
# constructor's `new{T}(x)` lowers to after its convert), the class P{Int} or P{Cell} and the value an
# Int, a Cell or nothing, so on a non-positive input jl_new_structv's jl_isa refuses nothing for P{Cell}'s
# field, TypeError(:new, "", Cell, nothing)
struct Cell; v::Int; end
struct P{T}; v::T; end
@eval made(x::Int) = (T = x > 10 ? P{Int} : P{Cell};
                      v = x > 10 ? x : x > 0 ? Cell(x) : nothing;
                      p = $(Expr(:new, :T, :v));
                      p isa P{Int} ? (p::P{Int}).v : (p::P{Cell}).v.v + 100)
raised(x::Int) = try
        made(x)
    catch e
        e isa TypeError || return -1
        local ctx = e.context
        (e.func === :new) + 2 * (ctx isa String && isempty(ctx)) + 4 * (e.expected === Cell) + 8 * (e.got === nothing)
    end
end

@testset "codegen.cpp: a `new` of a class only run time knows is jl_new_structv, split over its classes (visitConstructorInvocation)" begin
    local R = RunTimeClassCases
    # the IR's own `new` takes a type value Julia's inference types as a union of two classes
    local ir = only(Base.code_ircode(R.capture, (Int,)))[1]
    local news = [st for st in ir.stmts.stmt if Meta.isexpr(st, :new)]
    @test length(news) == 1 && length(Base.uniontypes(ir.stmts.type[findfirst(st -> Meta.isexpr(st, :new), ir.stmts.stmt)])) == 2
    # each case's class found by its type value, its values tested against its fields and narrowed; run
    # by node, each path answers as native Julia
    local cases = WTChild.RunCase[]
    # jl_new_structv's raise: native Julia raises TypeError(:new, "", Cell, nothing) on a non-positive input
    local nir = only(Base.code_ircode(R.made, (Int,)))[1]
    local inew = findfirst(i -> Meta.isexpr(nir.stmts.stmt[i], :new) && nir.stmts.type[i] isa Union, eachindex(nir.stmts.stmt))
    @test inew !== nothing && nir.stmts.type[inew] == Union{R.P{Int}, R.P{R.Cell}}
    @test R.raised(-3) == 15 && R.raised(5) == 105 && R.raised(20) == 20
    for (f, xs) in ((R.capture, [3, -4]), (R.two, [5, -6]), (R.raised, [20, 5, -3]))
        local bytes = W.compile(f, (Int,); optimize = false)
        append!(cases, [WTChild.RunCase("$(nameof(f))($x)", bytes, (x,), f(x)) for x in xs])
    end
    @test answers_native(cases)
    # a union member that is no Type{C} of a concrete class rejects at the statement, located
    local t = TRANSLATOR[]
    local e = rejection(() -> D.new_struct_classes(t, Union{Type{R.A}, DataType}, "here"))
    @test e.rejection isa W.Unquarantined && startswith(e.rejection.row, "src/julia: an allocation of a class given as")
    # the classes in the union's own order, the order Julia's union split tests its cases
    local U = Union{Type{R.A}, Type{R.B}}
    @test D.new_struct_classes(t, U, "here") == DataType[m.parameters[1] for m in Base.uniontypes(U)]
end

@testset "code_generator.dart: an instance invocation and an == are never virtual calls: every invoke has its single target" begin
    # visitInstanceInvocation and visitEqualsCall reject Internal where singleTarget is nothing; Julia's
    # invoke names its MethodInstance, so over a closed world every invoke's single target is one
    local t = TRANSLATOR[]
    local invokes = [st for nb in t.component for st in nb.stmts if st isa W.NirInvoke]
    @test !isempty(invokes) && all(st -> D.single_target(t, st) isa Core.MethodInstance, invokes)
end

@testset "code_generator.dart: _VirtualCallKind" begin
    @test [sprint(show, k) for k in instances(D._VirtualCallKind)] == ["get", "set", "call"]
    @test D.is_getter(D._VirtualCallKind_Get) && !D.is_getter(D._VirtualCallKind_Call)
    @test D.is_setter(D._VirtualCallKind_Set) && !D.is_setter(D._VirtualCallKind_Get)
end

module VirtualCases
abstract type S end
struct A <: S; side::Int; tag::Int; end
struct B <: S; tag::Int; side::Int; end
struct Holder; s::S; end
# a field read on a receiver Julia left abstract: the getter selector of `side`, two classes holding it
# at different positions, a call through the dispatch table; its value narrowed back to Int
@noinline read_side(h::Holder) = h.s.side
reads(n::Int) = (r = read_side(Holder(n > 0 ? A(n, 1) : B(2, -n))); r isa Int ? r : -1)
# one class under its abstract type: one range, a direct call of that class's getter
abstract type T end
struct D1 <: T; v::Int; end
struct HolderT; t::T; end
@noinline read_v(h::HolderT) = h.t.v
direct(n::Int) = (r = read_v(HolderT(D1(n))); r isa Int ? r : -1)
# a field write on a receiver Julia left abstract: the setter selector, its value used
abstract type U end
mutable struct M1 <: U; v::Int; end
mutable struct M2 <: U; w::Int; v::Int; end
struct HolderU; u::U; end
@noinline write_v!(h::HolderU, x::Int) = setfield!(h.u, :v, x)
writes(n::Int) = (m = n > 0 ? M1(0) : M2(5, 0); r = write_v!(HolderU(m), 3n); s = m isa M1 ? m.v : (m::M2).v; r isa Int ? r + s : -1)
# a class the receiver admits without the field: Julia's FieldError
struct C <: S; tag::Int; end
missing_side(n::Int) = (r = read_side(Holder(n > 0 ? A(n, 1) : C(n))); r isa Int ? r : -1)
end

@testset "code_generator.dart: _virtualCall, a field access on a receiver Julia left abstract through its selector" begin
    local V = VirtualCases
    # reads: the getter selector's two ranges, the receiver kept in a local and the table called
    # indirectly; writes: the setter selector's, its synthesized null dropped and the value kept;
    # direct: one range, a direct call of D1's getter. Run by node each answers as native Julia
    local cases = WTChild.RunCase[]
    for (f, xs) in ((V.reads, [5, -7]), (V.direct, [4]), (V.writes, [2, -3]))
        local bytes = W.compile(f, (Int,); optimize = false)
        append!(cases, [WTChild.RunCase("$(nameof(f))($x)", bytes, (x,), f(x)) for x in xs])
    end
    @test answers_native(cases)
    # SiteCheckTraps: a class the receiver admits without the field raises Julia's FieldError at the site, before
    # the selector's call, which admits the rest (test/src/field_site_check.jl runs the raise against native)
    @test rejection(() -> W.compile(V.missing_side, (Int,); optimize = false)) === nothing
end

module TypeofCases
# typeof of a value only run time knows: a Union slot holding either member, its type compared by ===
struct ToA end
struct ToB end
struct Slot; x::Union{ToA,ToB}; end
@noinline code_of(s::Slot) = (t = typeof(s.x); (t === ToA ? 1 : 0) + (t === ToB ? 2 : 0))
pick(n::Int) = code_of(Slot(n > 0 ? ToA() : ToB()))
# a slot admitting `nothing`, the null reference: its typeof is Nothing's type, past the table
struct NSlot; x::Union{Nothing,ToA}; end
@noinline code_of_n(s::NSlot) = (t = typeof(s.x); (t === ToA ? 1 : 0) + (t === Nothing ? 2 : 0))
pick_n(n::Int) = code_of_n(NSlot(n > 0 ? ToA() : nothing))
end

@testset "intrinsics.dart: typeof of a value run time knows is Julia's jl_typeof, its class id's entry in jl_to_typeof's table" begin
    # Julia leaves `typeof(s.x)` a builtin call on the Union; each member's type value is its canonical
    # constant, so === answers as native Julia for either member, `nothing` among them
    local cases = WTChild.RunCase[]
    for f in (TypeofCases.pick, TypeofCases.pick_n)
        local bytes = W.compile(f, (Int,); optimize = false)
        append!(cases, [WTChild.RunCase("$(nameof(f))($n)", bytes, (n,), f(n)) for n in (1, -1)])
    end
    @test answers_native(cases)
end

end
