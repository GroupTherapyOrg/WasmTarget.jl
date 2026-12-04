# Tarjan-SCC cyclic heap constant serialization + Config.pre_image_hooks (dev/MARCH.md 2.2,
# formal(dev/formal/TarjanCyclicConstant.tla)).
module CyclicConstantsTest
using Test, WasmTarget
const W = WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WTChild = Main.WTChild

module CyclicCases
# 1. Self-referencing mutable struct (#undef-nullable next)
mutable struct RingNode
    val::Int64
    next::RingNode
    RingNode(v::Int64) = (n = new(v); n.next = n; n)
end
const SELF_RING = RingNode(Int64(42))
read_self_ring(k::Int64)::Int64 = begin
    local cur = SELF_RING
    for _ in Int64(1):k
        cur = cur.next
    end
    return cur.val + (cur === SELF_RING ? Int64(1) : Int64(0))
end

# 2. Doubly-linked 3-node cycle with Union{Nothing, DLNode}
mutable struct DLNode
    val::Int64
    prev::Union{Nothing,DLNode}
    next::Union{Nothing,DLNode}
end
const DL_A, DL_B, DL_C = let
    a = DLNode(Int64(10), nothing, nothing)
    b = DLNode(Int64(20), a, nothing)
    c = DLNode(Int64(30), b, a)
    a.prev = c
    a.next = b
    b.next = c
    (a, b, c)
end
walk_dl(steps::Int64)::Int64 = begin
    local cur::DLNode = DL_A
    local s = Int64(0)
    for _ in Int64(1):steps
        s += cur.val
        local nxt = cur.next
        nxt === nothing && break
        cur = nxt
    end
    local back = cur.prev
    local ok = back !== nothing && back.next === cur ? Int64(1) : Int64(0)
    return s * Int64(10) + ok
end

# 3. Mutual Parent (nullable child) <-> Child (NON-NULLABLE parent!)
abstract type AbstractMutChild end
mutable struct MutParent
    tag::Int64
    child::Union{Nothing,AbstractMutChild}
end
mutable struct MutChild2 <: AbstractMutChild
    weight::Int64
    parent::MutParent
end
const PARENT_OBJ, CHILD_OBJ = let
    p = MutParent(Int64(7), nothing)
    c = MutChild2(Int64(13), p)
    p.child = c
    (p, c)
end
read_parent_child()::Int64 = begin
    local c = PARENT_OBJ.child
    c === nothing && return Int64(-1)
    local c2 = c::MutChild2
    return c2.weight + c2.parent.tag + (c2.parent === PARENT_OBJ ? Int64(100) : Int64(0))
end
read_child_direct()::Int64 = begin
    local p = CHILD_OBJ.parent
    local c = p.child
    return p.tag * Int64(10) + (c === CHILD_OBJ ? Int64(1) : Int64(0))
end

# 4. Immutable struct + Tuple embedded inside a mutable cycle
mutable struct AnyBox
    x::Any
end
struct ImmWrap
    tag::Int64
    pair::Tuple{AnyBox,Int64}
end
const BOX_CYC = let
    b = AnyBox(nothing)
    w = ImmWrap(Int64(99), (b, Int64(5)))
    b.x = w
    b
end
read_imm_cycle()::Int64 = begin
    local w = BOX_CYC.x::ImmWrap
    local b2 = w.pair[1]
    return w.tag + w.pair[2] + (b2 === BOX_CYC ? Int64(1000) : Int64(0))
end

# 5. Self-referencing Vector{Any} (cycle through Vector -> MemoryRef -> Memory -> WasmArray)
const SELF_VEC = let
    v = Any[Int64(17)]
    push!(v, v)
    v
end
read_self_vec()::Int64 = begin
    local inner = SELF_VEC[2]::Vector{Any}
    local v1 = inner[1]::Int64
    return v1 + (inner === SELF_VEC ? Int64(100) : Int64(0))
end

# 6. Pre-built cyclic Dict{Symbol,Any}
const CYC_DICT = let
    d = Dict{Symbol,Any}(:alpha => Int64(11), :beta => Int64(22))
    d[:self] = d
    d
end
read_cyc_dict(use_beta::Bool)::Int64 = begin
    local sub = CYC_DICT[:self]::Dict{Symbol,Any}
    local v = (use_beta ? sub[:beta] : sub[:alpha])::Int64
    return v + (sub === CYC_DICT ? Int64(100) : Int64(0))
end

# 7. Cyclic graph referencing distinct Strings (C6 StringObject identity key)
mutable struct NamedRing
    name::String
    next::NamedRing
    NamedRing(s::String) = (n = new(s); n.next = n; n)
end
const NAMED_A, NAMED_B = let
    a = NamedRing("alpha_ring")
    b = NamedRing("beta_ring")
    a.next = b
    b.next = a
    (a, b)
end
read_named_ring()::Int64 = Int64(ncodeunits(NAMED_A.name)) * Int64(100) + Int64(ncodeunits(NAMED_A.next.name)) + (NAMED_A.next.next === NAMED_A ? Int64(1000) : Int64(0))

# 8. pre_image_hooks populating a constant Ref holding a cyclic graph before compile
const HOOK_GRAPH = Ref{Union{Nothing,RingNode}}(nothing)
read_hook_graph()::Int64 = begin
    local r = HOOK_GRAPH[]
    r === nothing && return Int64(-1)
    return r.next.val + (r.next === r ? Int64(1) : Int64(0))
end
end # module CyclicCases

const CC = CyclicCases

@testset "Tarjan-SCC cyclic heap constants and pre_image_hooks" begin
    local cases = WTChild.RunCase[]
    local function add_case(label::String, f, argtypes::Tuple, args::Tuple)
        local raw = W.compile(f, argtypes; optimize = false)
        local opt = W.compile(f, argtypes; optimize = true)
        push!(cases, WTChild.RunCase(label, raw, opt, args, f(args...), string(nameof(f))))
    end

    add_case("self_ring(5)", CC.read_self_ring, (Int64,), (Int64(5),))
    add_case("doubly_linked(7)", CC.walk_dl, (Int64,), (Int64(7),))
    add_case("parent_child_nonnull_backedge", CC.read_parent_child, (), ())
    add_case("imm_struct_and_tuple_in_cycle", CC.read_imm_cycle, (), ())
    add_case("self_referencing_vector_any", CC.read_self_vec, (), ())
    add_case("cyclic_dict_alpha", CC.read_cyc_dict, (Bool,), (false,))
    add_case("cyclic_dict_beta", CC.read_cyc_dict, (Bool,), (true,))
    add_case("named_string_ring", CC.read_named_ring, (), ())

    # Multi-entry accessing BOTH members of the SAME SCC (Parent and Child) in one module
    local multi_entries = [
        Entry(CC.read_parent_child, (); name = "from_parent"),
        Entry(CC.read_child_direct, (); name = "from_child"),
    ]
    local mraw = W.compile(multi_entries; config = Config(; optimize = false))
    local mopt = W.compile(multi_entries; config = Config(; optimize = true))
    push!(cases, WTChild.RunCase("scc_multi_entry_parent", mraw, mopt, (), CC.read_parent_child(), "from_parent"))
    push!(cases, WTChild.RunCase("scc_multi_entry_child", mraw, mopt, (), CC.read_child_direct(), "from_child"))

    # pre_image_hooks populating a cyclic graph right before check_subset
    local hook_ran = Ref(false)
    local hook_cfg = Config(;
        optimize = false,
        pre_image_hooks = [() -> begin
            hook_ran[] = true
            CC.HOOK_GRAPH[] = CC.RingNode(Int64(777))
        end],
    )
    local hraw = W.compile(Entry(CC.read_hook_graph, ()); config = hook_cfg)
    @test hook_ran[] == true
    local hopt = W.compile(Entry(CC.read_hook_graph, ()); config = Config(; optimize = true))
    push!(cases, WTChild.RunCase("pre_image_hook_cyclic", hraw, hopt, (), CC.read_hook_graph(), "read_hook_graph"))

    for r in WTChild.run_cases(cases)
        @test (r.label => r.why) == (r.label => "")
    end
end

end # module CyclicConstantsTest
