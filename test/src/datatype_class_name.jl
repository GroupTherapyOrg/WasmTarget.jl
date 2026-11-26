# The premise of dev/formal/DataTypeEgal.tla: jl_egal_types's DataType arm compares two DataTypes' TypeNames through
# the closed world's table (src/julia/runtime/jltypes.jl jl_datatype_same_name; src/intrinsics.jl, the
# datatype_same_name arm), which reads each operand's classId, the class the DataType value denotes
# (src/constants.jl: a type constant's classId is `class_ids[v]`, the value's own class), so the answer is Julia's
# `dta->name != dtb->name` (julia/src/builtins.c:177) only where every such value, a non-concrete one too (a
# UnionAll's body, `Array{T,1}`; `Tuple{Int64,T}`), is a class of its own, numbered, whose TypeName is its own
# (src/julia/classes.jl _meet_value!: a type value with a free variable denotes itself, a class no value has).
# Checked on the numbering the compile makes (ClassIdNumbering__number, the table read at each class id), then
# against native Julia: UnionAlls made at run time over non-concrete bodies of one TypeName and of two, compared by
# === (jl_egal_unionall, the walk that reaches the arm), and distinct non-concrete DataTypes compared directly.
module DataTypeClassNameTest
using Test, WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))

module DTCases
const T1 = TypeVar(:T)
const T2 = TypeVar(:T)
@noinline ua(v::TypeVar, @nospecialize(b)) = UnionAll(v, b)
# bodies over T1 and over T2, each a non-concrete DataType: Array and Ref (two TypeNames), nested, and Tuple types of
# one TypeName at two arities and two parameter orders (each its own class)
const A = Any[Vector{T1}, Ref{T1}, Tuple{T1}, Tuple{T1,Int64}, Tuple{T1,Any}, Tuple{Int64,T1}, Vector{Ref{T1}}, Vector{Vector{T1}}]
const B = Any[Vector{T2}, Ref{T2}, Tuple{T2}, Tuple{T2,Int64}, Tuple{Int64,T2}, Vector{Ref{T2}}]
# the pairs (an index into A, one into B): one TypeName renamed (egal), two TypeNames, one TypeName at two lengths, one
# length with a parameter pair that differs, nested names alike and different, Array against Tuple
const PAIRS = ((1, 1), (1, 2), (3, 4), (4, 4), (5, 4), (6, 5), (6, 4), (7, 6), (8, 6), (1, 3), (2, 2), (3, 3))
function made_egal(k::Int64)::Int64
    local (i, j) = PAIRS[k]
    local a = ua(T1, A[i])
    local b = ua(T2, B[j])
    return Int64(a === b) + 2 * Int64(b === a)
end
# two non-concrete DataTypes compared by === directly (jl_egal__bitstag's jl_datatype_tag arm: names, then the
# parameters, a TypeVar by identity): one TypeName with distinct variables, two TypeNames, one value with itself
function direct_egal(k::Int64)::Int64
    local xs = Any[Tuple{Int64,T1}, Tuple{Int64,T2}, Tuple{T1,Int64}, Vector{T1}, Ref{T1}]
    local (i, j) = ((1, 2), (1, 3), (4, 5), (4, 4), (1, 1))[k]
    return Int64(xs[i] === xs[j])
end
end

const DC = DTCases
const D = WasmTarget.Dart2Wasm

@testset "a non-concrete DataType value is its own class, numbered, the table reading its own TypeName" begin
    local W = WasmTarget
    for f in (DC.made_egal, DC.direct_egal)
        local t = D.Translator(W.build_nir(W.check_subset(f, (Int64,), "datatype_class_name", Base.get_world_counter()), "test"),
                               D.build_module_output_data(D.DefaultModuleStrategy(D.WasmCompilerOptions_default_options())), D.TranslatorOptions())
        local n = D.ClassIdNumbering__number(t, Base.IdSet{DataType}())
        # the table as the datatype_same_name arm builds it: each class's TypeName an index, by class id
        local names = Any[]
        local index = fill(-1, n.max_class_id + 1)
        for (cls, id) in n.class_ids
            local tn = Base.unwrap_unionall(cls).name
            local k = findfirst(x -> x === tn, names)
            k === nothing && (push!(names, tn); k = length(names))
            index[id + 1] = k
        end
        local values = f === DC.made_egal ? vcat(DC.A, DC.B) : Any[Tuple{Int64,DC.T1}, Tuple{Int64,DC.T2}, Tuple{DC.T1,Int64}, Vector{DC.T1}, Ref{DC.T1}]
        for v in values
            # the class the value denotes is the value itself, numbered (src/constants.jl reads class_ids[v])
            @test v isa DataType && !isconcretetype(v) && haskey(n.class_ids, v)
            haskey(n.class_ids, v) || continue
            # the table at its class id names its own TypeName
            @test names[index[n.class_ids[v] + 1]] === v.name
        end
        # two values' indices are equal exactly when their TypeNames are (the model's NameTable)
        for v in values, w in values
            haskey(n.class_ids, v) && haskey(n.class_ids, w) || continue
            @test (index[n.class_ids[v] + 1] == index[n.class_ids[w] + 1]) == (v.name === w.name)
        end
    end
end

@testset "=== of non-concrete DataTypes, through jl_egal_unionall's DataType arm and directly, against native" begin
    local both(f, a) = Main.WTVerdict._modules(WasmTarget.compile, f, a)
    local cases = Main.WTChild.RunCase[]
    for (f, ks) in ((DC.made_egal, 1:length(DC.PAIRS)), (DC.direct_egal, 1:5))
        local (p, o) = both(f, (Int64(1),))
        append!(cases, [Main.WTChild.RunCase("datatype_class_name/$(nameof(f))$k", p, (Int64(k),), Main.WTChild.native_answer(f, (Int64(k),)); optimized = o) for k in ks])
    end
    # natively: egal by renaming within one TypeName and one length, never across TypeNames, lengths or a differing
    # parameter; two distinct variables keep two DataTypes apart, and a value is egal to itself
    @test [c.native for c in cases] == [3, 0, 0, 3, 0, 3, 0, 3, 0, 0, 3, 3, 0, 0, 0, 1, 1]
    for r in Main.WTChild.run_cases(cases)
        @test r.ok || (@info r.label r.why; false)
    end
end

end # module
