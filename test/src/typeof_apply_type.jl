# Julia's typeof of a value feeding apply_type (src/julia/classes.jl typeof_keys, type_operand_values,
# apply_type_folds; src/intrinsics.jl's run_time_type arm; src/code_generator.jl visitConstructorInvocation): Base
# builds a NamedTuple of a tuple whose element is a Union as NamedTuple{names, typeof(t)}(t), an apply_type on the
# typeof of a value inferred Type{<:Tuple{...}}, then a `new` of the class it answers. The typeof's values are the
# splits of the tuple's type (switchtupleunion), each a canonical constant the to_typeof arm answers; the apply_type's
# are their folds, the classes the allocation splits over. Each program's IR is checked to hold that shape, each
# answer native Julia's in both modules.
module TypeofApplyTypeTest
using Test, WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))

module TypeofCases
# the corpus's union_nothing_containers/namedtuple_field
@noinline nt_bool(x::Int64) = (a = x > 0 ? nothing : iseven(x), b = x)
field_a(x::Int64) = (t = nt_bool(x); t.a === nothing ? -1 : Int64(t.a::Bool))
field_b(x::Int64) = nt_bool(x).b * 2
@noinline nt_f64(x::Int64) = (a = x > 0 ? nothing : x / 4, b = x)
field_f64(x::Int64) = (t = nt_f64(x); t.a === nothing ? -1.0 : t.a::Float64)
# typeof of the tuple answers the canonical type of its value: === each split
@noinline tup(x::Int64) = (x > 0 ? nothing : iseven(x), x)
typeof_split(x::Int64) = (T = typeof(tup(x)); T === Tuple{Nothing,Int64} ? Int64(1) : T === Tuple{Bool,Int64} ? Int64(2) : Int64(-1))
end

const TC = TypeofCases

# a typeof statement typed Type{<:T} whose value feeds an apply_type, in f's IR
function typeof_feeds_apply_type(f)
    local ir = first(only(Base.code_ircode(f, (Int64,))))
    # a call's callee as IRCode holds it: the function, or the GlobalRef naming it
    local calls(st, g) = Meta.isexpr(st, :call) && (local c = st.args[1]; (c isa GlobalRef ? getglobal(c.mod, c.name) : c) === g)
    local typeofs = Set(i for (i, st) in enumerate(ir.stmts.stmt) if calls(st, Core.typeof) &&
                        Core.Compiler.widenconst(ir.stmts.type[i]) isa UnionAll)
    return !isempty(typeofs) && any(st -> calls(st, Core.apply_type) && any(a -> a isa Core.SSAValue && a.id in typeofs, st.args), ir.stmts.stmt)
end

@testset "typeof of a value feeding apply_type, keyed by its value's types" begin
    @test typeof_feeds_apply_type(TC.nt_bool) && typeof_feeds_apply_type(TC.nt_f64)
    @test WasmTarget.typeof_keys(Tuple{Union{Nothing,Bool},Int64}) == Union{Type{Tuple{Nothing,Int64}},Type{Tuple{Bool,Int64}}}
    # an element typed Type{X}, whose value's type is DataType, and a Vararg: no keys, the operand refused
    @test WasmTarget.typeof_keys(Tuple{Union{Nothing,Type{Int64}},Int64}) === nothing
    @test WasmTarget.typeof_keys(Tuple{Vararg{Int64}}) === nothing
    local cases = Main.WTChild.RunCase[]
    for f in (TC.field_a, TC.field_b, TC.field_f64, TC.typeof_split)
        local (p, o) = Main.WTVerdict._modules(WasmTarget.compile, f, (Int64(1),))
        for x in (1, -4, -3)
            push!(cases, Main.WTChild.RunCase("typeof_apply_type/$(nameof(f))($x)", p, (Int64(x),), Main.WTChild.native_answer(f, (Int64(x),)); optimized = o))
        end
    end
    # native's answers: nothing, true, false; the field b doubled; nothing, -1.0, -0.75; each split
    @test [c.native for c in cases] == [-1, 1, 0, 2, -8, -6, -1.0, -1.0, -0.75, 1, 2, 2]
    for r in Main.WTChild.run_cases(cases)
        @test r.ok || (@info r.label r.why; false)
    end
end

end # module
