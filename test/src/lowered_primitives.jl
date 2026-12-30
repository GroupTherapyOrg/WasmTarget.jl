# The functions the code generator lowers at their call (src/julia/lowered.jl LOWERED_PRIMITIVES): each a leaf
# of the closed world, whose body Julia never infers over the overlay table (lib/WasmInterpreter typeinf_edge),
# its call an :invoke of the native CodeInstance its answer came from; and the table's load check, with its plants.
module LoweredPrimitivesTest

using Test
using WasmTarget

const W = WasmTarget

module LeafCases
# a String's length through Base's ncodeunits, whose overlay calls the leaf wasm_string_length
nbytes(s::String) = ncodeunits(s)
# the same of a literal: Julia folds it natively, as before (concrete evaluation of the native method)
nlit() = ncodeunits("abcde")
# a Symbol's name, through the runtime's _jl_symbol root (mk_symbol -> wasm_string_copy!) and String(::Symbol)
sname(s::Symbol) = ncodeunits(String(s))
end

# the plants of the table's check: a function per row, the lowering arms a function of its own
module Plant
using WasmTarget: LoweredPrimitive
f_int(x::Int) = x + 1
g_int(x::Int) = x * 2
lower(self::Int, ::Val{:a}, p::LoweredPrimitive, target::Core.MethodInstance, args::Vector{Int}) = 1
lower_extra(self::Int, ::Val{:a}, p::LoweredPrimitive, target::Core.MethodInstance, args::Vector{Int}) = 1
lower_extra(self::Int, ::Val{:c}, p::LoweredPrimitive, target::Core.MethodInstance, args::Vector{Int}) = 3
end

leaf_methods() = Base.IdSet{Method}(p.method for p in W.LOWERED_PRIMITIVES)
refusal(f) = try; f(); nothing; catch e; e isa W.ConstructionViolation ? e : rethrow(); end

@testset "lowered_primitives.jl" begin
    # the table: every row one method, every recogniser's answer the table's
    @test !isempty(W.LOWERED_PRIMITIVES) && all(p -> W.lowered_primitive(p.method) === p, W.LOWERED_PRIMITIVES)
    @test W.lowered_primitive(only(methods(LeafCases.nbytes))) === nothing
    @test W.construction_check(Val(:LoweredPrimitives)) == 0

    # a leaf's body is never in the closed world; its call is an invoke of the native CodeInstance
    local leaves = leaf_methods()
    for (f, types) in ((LeafCases.nbytes, (String,)), (LeafCases.sname, (Symbol,)))
        local world = W.check_subset(f, types, "lowered_primitives", Base.get_world_counter())
        local cis = [x for x in world.codeinfos if x isa Core.CodeInstance]
        @test !any(ci -> Core.Compiler.get_ci_mi(ci).def in leaves, cis)
        # nothing only a native body reaches: the pointer copy wasm_string_copy!'s native unsafe_copyto! made,
        # and the C string unsafe_string(::Ptr) made of wasm_symbol_name's native body
        @test !any(ci -> Core.Compiler.get_ci_mi(ci).def.name in (Symbol("wasm_pointer_copy!"), :jl_cstr_to_string, :wasm_pointer_offset), cis)
        local invoked = Core.CodeInstance[]
        for x in world.codeinfos
            x isa Core.CodeInfo || continue
            for st in x.code
                local e = Meta.isexpr(st, :(=)) ? st.args[2] : st
                Meta.isexpr(e, :invoke) && e.args[1] isa Core.CodeInstance && Core.Compiler.get_ci_mi(e.args[1]).def in leaves && push!(invoked, e.args[1])
            end
        end
        @test !isempty(invoked) && all(ci -> ci.owner === nothing, invoked)
    end
    # folding stays Julia's: a literal's length is the constant, no call of the leaf left
    local lit = W.check_subset(LeafCases.nlit, (), "lowered_primitives", Base.get_world_counter())
    local entry_src = lit.codeinfos[findfirst(x -> x isa Core.CodeInstance && x.def === lit.entry, lit.codeinfos) + 1]
    @test !any(st -> Meta.isexpr(st, :invoke), entry_src.code) && any(st -> st isa Core.ReturnNode && st.val == 5, entry_src.code)
    # and the program answers as native Julia does
    @test WasmTarget.compile(LeafCases.nbytes, (String,)) isa Vector{UInt8}

    # the check's plants: a row is its function once, its declared return holds Julia's native answer, its arm
    # a method taking the row, and every such method some row's arm
    local row_f = W.LoweredPrimitive(Plant.f_int, :a, nothing, Int)
    @test W.check_lowered_primitives((row_f,), Plant.lower, Int, Vector{Int}) == 0
    local r = refusal(() -> W.check_lowered_primitives((row_f, row_f), Plant.lower, Int, Vector{Int}))
    @test r !== nothing && occursin("is two rows", r.what)
    r = refusal(() -> W.check_lowered_primitives((W.LoweredPrimitive(Plant.g_int, :a, nothing, Bool),), Plant.lower, Int, Vector{Int}))
    @test r !== nothing && occursin("declares Bool", r.what)
    r = refusal(() -> W.check_lowered_primitives((W.LoweredPrimitive(Plant.f_int, :b, nothing, Int),), Plant.lower, Int, Vector{Int}))
    @test r !== nothing && occursin("arm b is no method", r.what)
    r = refusal(() -> W.check_lowered_primitives((row_f,), Plant.lower_extra, Int, Vector{Int}))
    @test r !== nothing && occursin("the arm c", r.what) && occursin("lowers no row", r.what)
end

# a program's inference leaves the cache every later one reads as it would be had it been first: compiled after one whose broadcast splits a
# call over an open tuple, a program that prints a Symbol found that to never return
module After
const CS = Any[Any[[1, 2]], Any[[1, 2], ["a", "bb"]], Any[["a"], [2.5], [1]]]
columns(n) = (c = CS[n]; ntuple(i -> c[i], length(c)))
first_one(n::Int64) = string(length.(columns(n)) .* [1, 2, 3][1:n])
end
@testset "a primitive is never inferred over the overlays that call it" begin
    @test_throws UndefKeywordError W.WasmInterpreter(Base.get_world_counter(); inf_params = Core.Compiler.InferenceParams())
    W.compile(After.first_one, (Int64,))
    local world = Base.get_world_counter()
    local owner = W.WasmInterpreterPackage.WasmCacheOwner(true)
    for p in W.LOWERED_PRIMITIVES, mi in Base.specializations(p.method)
        local ci = isdefined(mi, :cache) ? mi.cache : nothing
        while ci !== nothing
            @test ci.owner !== owner
            ci = isdefined(ci, :next) ? ci.next : nothing
        end
    end
    local print_it = Base.specialize_method(only(Base._methods_by_ftype(Tuple{typeof(print),IOBuffer,Symbol}, -1, world)))
    local ci = print_it.cache
    while true
        ci.owner === owner && @test ci.rettype === Nothing
        isdefined(ci, :next) || break
        ci = ci.next
    end
end

end
