# C1's one sources and C6's next typestate, each a construction whose one constructor computes its fact (K1.3, K1.5,
# K1.7, K6.1): ClassIdNumbering's one constructor is the class-id walk, which computes the closed world's one type chain;
# NirBinding's is the one reader of a binding's facts at a world; NirWorld's is the conversion of a verified ClosedWorld.
# Each construction_check runs when WasmTarget loads; here each passes on the real types, refuses its plants, and the
# fact it guards is read from its one source.
module OneSourceConstructionsTest

using Test
using WasmTarget

const W = WasmTarget
const D = WasmTarget.Dart2Wasm

module Cases
abstract type Shape end
abstract type Polygon <: Shape end
struct Circle <: Shape; r::Float64; end
struct Square <: Polygon; s::Float64; end
f_shapes(n::Int) = n > 0 ? Circle(1.0) : Square(2.0)
const K = 7
end

# the plants: a typestate whose one constructor takes the verification's inputs passes; one with a second constructor,
# one whose constructor takes its fields, and one checked against another file are each refused
module Plant
struct Verified
    x::Int
    Verified(world::UInt, ref::GlobalRef) = new(Int(world))
end
struct Second
    x::Int
    Second(world::UInt, ref::GlobalRef) = new(Int(world))
end
Second(x::Int) = Second(UInt(x), GlobalRef(Main, :x))
struct FieldsTaking
    x::Int
end
end

refusal(f) = try; f(); nothing; catch e; e isa W.ConstructionViolation ? e : rethrow(); end

@testset "one-source constructions: each check passes on the real type and refuses its plants" begin
    for name in (:ClassIdNumbering, :NirBinding, :NirWorld, :ClosedWorld)
        @test W.construction_check(Val(name)) == 0
    end
    local here = @__FILE__
    @test W.check_verifying_constructor(Plant.Verified, here, Tuple{UInt,GlobalRef}) == 0
    @test refusal(() -> W.check_verifying_constructor(Plant.Second, here, Tuple{UInt,GlobalRef})) !== nothing
    @test refusal(() -> W.check_verifying_constructor(Plant.FieldsTaking, here, Tuple{Int})) !== nothing
    @test refusal(() -> W.check_verifying_constructor(Plant.Verified, joinpath(@__DIR__, "elsewhere.jl"), Tuple{UInt,GlobalRef})) !== nothing
    @test refusal(() -> W.check_verifying_constructor(Plant.Verified, here, Tuple{Int})) !== nothing
    # the real types, each checked against its fields' tuple or another file, refused: no constructor takes the fields
    @test refusal(() -> W.check_verifying_constructor(W.NirWorld, here, Tuple{W.ClosedWorld,String})) !== nothing
    @test refusal(() -> W.check_verifying_constructor(W.NirWorld, pathof(W) |> dirname |> d -> joinpath(d, "julia", "nir.jl"),
                                                      Tuple{Core.MethodInstance,Vector{W.NirBody},W.NirBindings,Vector{Function}})) !== nothing
    @test refusal(() -> W.check_verifying_constructor(W.NirBinding, pathof(W) |> dirname |> d -> joinpath(d, "julia", "nir.jl"),
                                                      Tuple{GlobalRef,UInt,Bool,Bool,Bool,Any,Any,Core.BindingPartition})) !== nothing
    @test refusal(() -> W.check_verifying_constructor(D.ClassIdNumbering, pathof(W) |> dirname |> d -> joinpath(d, "class_info.jl"),
                                                      Tuple{D.KernelNodes,IdDict{DataType,Vector{DataType}}})) !== nothing
    # each has one constructor method, the verification
    @test length(methods(W.NirWorld)) == length(methods(W.NirBinding)) == length(methods(D.ClassIdNumbering)) == 1
end

@testset "one-source constructions: NirWorld is the conversion of a verified world, NirBinding the one reader" begin
    local world = Base.get_world_counter()
    local cw = W.check_subset(Cases.f_shapes, (Int,), "one_source", world)
    local nw = W.NirWorld(cw, "one_source")
    @test nw isa W.NirWorld && nw.entry === cw.entry && nw.world === cw.world && nw.ports == cw.ports
    @test any(b -> b.ci.def === cw.entry, nw.bodies)
    # build_nir is the constructor's spelling: the same bodies, by their CodeInstances, in Julia's order
    local nw2 = W.build_nir(cw, "one_source")
    @test [b.ci for b in nw2.bodies] == [b.ci for b in nw.bodies]
    # a binding read at the world: Julia's answers there
    local b = W.NirBinding(world, GlobalRef(Cases, :K))
    @test b.defined && b.constant && b.value === 7 && b.world === world && b.ref === GlobalRef(Cases, :K)
    local u = W.NirBinding(world, GlobalRef(Cases, :not_a_binding))
    @test !u.defined && u.value === nothing
    # the table reads each binding once, the same NirBinding every later time
    local t = W.NirBindings(world)
    @test W.nir_binding!(t, GlobalRef(Cases, :K)) === W.nir_binding!(t, GlobalRef(Cases, :K))
end

@testset "one-source constructions: the class ids and the one type chain, computed once by the walk" begin
    local cw = W.check_subset(Cases.f_shapes, (Int,), "one_source", Base.get_world_counter())
    local t = D.Translator(W.build_nir(cw, "one_source"), D.build_module_output_data(D.DefaultModuleStrategy(D.WasmCompilerOptions_default_options())), D.TranslatorOptions())
    local n = D.ClassIdNumbering(t, Base.IdSet{DataType}())
    @test n isa D.ClassIdNumbering
    # the walk's spelling numbers the same classes in the same order
    local n2 = D.ClassIdNumbering__number(t, Base.IdSet{DataType}())
    @test n2.dfs_order == n.dfs_order && all(c -> n2.class_ids[c] == n.class_ids[c], n.dfs_order)
    # every class's chain is Julia's supertype chain, nearest first, Any's empty
    @test isempty(n.superclasses[Any])
    @test n.superclasses[Cases.Square] == DataType[Cases.Polygon, Cases.Shape, Any]
    @test n.superclasses[Cases.Circle] == DataType[Cases.Shape, Any]
    @test all(c -> begin
            local s = c; local v = DataType[]
            while s !== Any; s = supertype(s); push!(v, s); end
            n.superclasses[c] == v
        end, n.dfs_order)
    # its implemented types read the chain: a class on the chain is never an implemented type
    @test isempty(W.class_implemented_types(n.supertypes[Cases.Square], n.superclasses[Cases.Square], Cases.Square, n.dfs_order))
    # _hasSuperclass reads the translator's numbering's chain
    D._init_modules(t, nothing)
    collect(D.ClassInfoCollector(t))
    @test D._has_superclass(t, Cases.Square, Cases.Shape) && D._has_superclass(t, Cases.Square, Cases.Polygon) && D._has_superclass(t, Cases.Square, Any)
    @test !D._has_superclass(t, Cases.Circle, Cases.Polygon) && !D._has_superclass(t, Any, Any) && !D._has_superclass(t, Cases.Shape, Cases.Shape)
    # a class outside the closed world has no chain: a located Internal rejection, never a walk of its own
    local e = try; D._has_superclass(t, Vector{Cases.Shape}, Any); nothing; catch x; x; end
    @test e isa W.RejectionError && e.rejection isa W.Internal
end

end
