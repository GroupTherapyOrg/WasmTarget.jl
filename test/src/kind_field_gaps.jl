# A DataType's field read from its table by class id (src/code_generator.jl visitInstanceGet, src/julia/classes.jl
# kind_field_table) where the table holds no value: `name` (a TypeName, which no class of the closed world holds),
# `layout` (a host address) and an entry whose state is GAP (a field type no constant of the closed world holds). Each
# is a gap WasmTarget defers to run time: the read reports it, named and located at its statement, and traps, in both
# modules (the fatal arm, src/intrinsics.jl), where native answers. Read by a name only run time knows.
module KindFieldGapsTest
using Test, WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WTChild = Main.WTChild
const W = WasmTarget

module GapCases
# a field type whose type value no constant of the closed world holds, so the `types` entry is GAP: a Type{X} (no
# value's typeof is one) and a UnionAll (Vector)
struct HoldsType; t::Type{Int128}; end
struct HoldsUnionAll; v::Vector; end
@noinline _get(@nospecialize(T::DataType), s::Symbol) = getfield(T, s)
@noinline _type(x::Int64)::DataType = x == 1 ? Int64 : x == 3 ? HoldsType : HoldsUnionAll
name_of(x::Int64)::Int64 = (v = _get(_type(x), x > 0 ? :name : :hash); v isa Core.TypeName ? 1 : 2)
layout_of(x::Int64)::Int64 = (v = _get(_type(x), x > 0 ? :layout : :hash); v isa Ptr{Nothing} ? 1 : 2)
types_of(x::Int64)::Int64 = (v = _get(_type(x), x > 0 ? :types : :hash); v isa Core.SimpleVector ? length(v) : -1)
end

const GC = GapCases

@testset "a DataType field its table holds no value of ends at the fatal arm, named and located" begin
    # native's answers
    @test GC.name_of(1) == 1 && GC.layout_of(1) == 1 && GC.types_of(3) == 1 && GC.types_of(4) == 1
    for (label, f, n, gap) in (("name_of(1)", GC.name_of, 1, "a DataType's name, a TypeName"),
                               ("layout_of(1)", GC.layout_of, 1, "a host address"),
                               ("types_of(3)", GC.types_of, 3, "julia/src/julia.h:605 jl_datatype_t.types of a type whose value there no constant of the closed world holds"),
                               ("types_of(4)", GC.types_of, 4, "julia/src/julia.h:605 jl_datatype_t.types of a type whose value there no constant of the closed world holds"))
        # (a Type{X} is a value's typeof on Julia 1.14, so a constant can hold it)
        if label == "types_of(3)" && VERSION >= v"1.14-"
            local answered = only(WTChild.run_cases([WTChild.compiled_case("kind_field_gaps/$label", W.compile, f, (Int64(n),))]))
            @test answered.ok || (@info label answered.why; false)
            continue
        end
        local fatal = only(WTChild.run_cases([WTChild.compiled_case("kind_field_gaps/$label", W.compile, f, (Int64(n),))]))
        @test fatal.outcome === :unported || (@info label fatal.outcome fatal.why; false)
        # both modules report it, at the statement: its method, file and line
        @test count(gap, fatal.why) == 2 || (@info label fatal.why; false)
        @test occursin("(at run time, ", fatal.why) && occursin("kind_field_gaps.jl:", fatal.why) && occursin(", statement %", fatal.why)
    end
end

# A type's masks of const and atomic fields are pointers Base reads: a constant's are copies of their words
module MaskCases
mutable struct Marked; const a::Int64; b::Int64; @atomic c::Int64; const d::Int64; end
const NAMES = Any[Marked.name, 1]
field(k::Int64)::Ptr{Nothing} = (tn = NAMES[1]::Core.TypeName; k == 1 ? tn.constfields : tn.atomicfields)
word(k::Int64)::Int64 = Int64(unsafe_load(Ptr{UInt32}(field(k)), 1))
end

@testset "a TypeName's masks of const and atomic fields" begin
    @test MaskCases.word(1) == 9 && MaskCases.word(2) == 4
    for n in 1:2
        local r = only(WTChild.run_cases([WTChild.compiled_case("kind_field_gaps/word($n)", W.compile, MaskCases.word, (Int64(n),))]))
        @test r.ok || (@info n r.why; false)
    end
end

end # module
