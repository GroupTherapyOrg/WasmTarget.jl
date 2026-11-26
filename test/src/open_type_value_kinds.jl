# The kinds a value of a UnionAll under Type may be (src/julia/classes.jl open_type_value_kinds): DataType alone
# where Julia's inference folds `isa(v, DataType)` to true (Compiler/src/tfuncs.jl isa_tfunc: subtyping, guarded by
# isnotbrokensubtype), else every kind. The class walk (_meet_value!) and the translator's
# toMostSpecificInterfaceType read the one answer; a run-time-length tuple's type, `Type{NTuple{N,Int64}} where N`,
# is a DataType, compiled and compared with native Julia.
module OpenTypeValueKinds
using Test, WasmTarget
const W = WasmTarget
const D = WasmTarget.Dart2Wasm
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))

otk_add(a::Int, b::Int) = a + b
@noinline otk_mk(v::Vector{Int64}) = Core.tuple(v...)
# a type value of `Type{NTuple{N,Int64}} where N`: its kind, its identity with a type, two of them egal, and held
# in an Any slot
otk_digit(b::Bool) = b ? Int64(1) : Int64(2)
function otk_main(n::Int64)
    local T = typeof(otk_mk([n, 2, 3]))
    local U = typeof(otk_mk([n, 5, 7]))
    local V = typeof(otk_mk([n, 2]))
    local held = Any[T][1]
    return otk_digit(T isa DataType) + 10 * otk_digit(T === Tuple{Int64,Int64,Int64}) +
           100 * otk_digit(T === U) + 1000 * otk_digit(T === V) + 10000 * otk_digit(held === NTuple{3,Int64}) +
           100000 * otk_digit(typeof(T) === DataType)
end

const OPEN_NTUPLE = Type{NTuple{N,Int64}} where N

@testset "open_type_value_kinds: DataType where Julia's inference folds isa DataType, else every kind" begin
    # every value of these is a DataType, as Julia's isa_tfunc folds it
    for t in (OPEN_NTUPLE, Type{Vector{T}} where T, Type{Array{T,N}} where {T,N})
        @test t <: DataType && Core.Compiler.isnotbrokensubtype(t, DataType)
        @test W.open_type_value_kinds(t) === (DataType,)
    end
    # a value of these may be a Union or a UnionAll: every kind; the Union body's fold is not taken, since Int64, a
    # DataType, is a value of `Type{Union{Int64,T}} where T`
    for t in (Type{<:Integer}, Type{<:Tuple{Int64}}, Type{T} where T<:Tuple, Type, Type{Union{Int64,T}} where T)
        @test W.open_type_value_kinds(t) === W._KINDS
    end
    @test Int64 isa (Type{Union{Int64,T}} where T) && !(Int64 isa Union)
    @test Union{Int8,Int16} isa Type{<:Integer}
end

@testset "the walk and toMostSpecificInterfaceType read open_type_value_kinds" begin
    # the walk meets DataType for a value of `Type{NTuple{N,Int64}} where N`, every kind for `Type{<:Integer}`
    local met(t) = (out = DataType[]; W._meet_value!(out, Base.IdSet{DataType}(), t, "open_type_value_kinds"); out)
    local m1 = met(OPEN_NTUPLE)
    @test DataType in m1 && !(UnionAll in m1) && !(Union in m1)
    @test all(k -> k in met(Type{<:Integer}), W._KINDS)
    local t = D.Translator(W.build_nir(W.check_subset(otk_add, (Int, Int), "open_type_value_kinds", Base.get_world_counter()), "test"), D.build_module_output_data(D.DefaultModuleStrategy(D.WasmCompilerOptions_default_options())), D.TranslatorOptions())
    @test D.to_most_specific_interface_type(t, OPEN_NTUPLE) === DataType
    @test D.to_most_specific_interface_type(t, Type{Vector{T}} where T) === DataType
    @test D.to_most_specific_interface_type(t, Union{Nothing,OPEN_NTUPLE}) === Union{Nothing,DataType}
    for ty in (Type{<:Integer}, Type{Union{Int64,T}} where T, Type)
        @test D.to_most_specific_interface_type(t, ty) === supertype(DataType)
    end
end

@testset "a run-time-length tuple's type value, compiled, answers as native" begin
    local (p, o) = Main.WTVerdict._modules(W.compile, otk_main, (Int64(3),))
    local cases = [Main.WTChild.RunCase("otk_main($n)", p, (n,), Main.WTChild.native_answer(otk_main, (n,)); optimized = o) for n in (Int64(3), Int64(9))]
    for r in Main.WTChild.run_cases(cases)
        @test r.ok || (@info r.label r.why; false)
    end
end
end
