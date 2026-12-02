# The module binding table's Binding entries (src/julia/runtime/bindings.jl): a pair's Binding constant (built with its
# GlobalRef allocate-then-set), read by jl_get_module_binding's port and jl_module_globalref's, its partitions walked by
# jl_get_binding_partition's and read by jl_bpart_get_kind's and jl_bpart_get_restriction_value's: Base.isvisible of a
# TypeName's module and names only run time knows, and Base.check_world_bounded, which reads the same entries and tests
# the partition's value with Julia's <: of two type values only run time knows, each compared with the same function run
# natively.
module BindingTableEntriesTest
using Test, WasmTarget
const W = WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WTChild = Main.WTChild

module EntryCases
_bte_type(x::Int64) = x > 0 ? Int64 : Float64
_bte_type2(x::Int64) = x > 0 ? Int64 : Base.RefValue{Int64}
bte_world_bounded(x::Int64) = (r = Base.check_world_bounded(_bte_type(x).name); r === nothing ? -1 : Int64(first(r) >= 0))
bte_visible(x::Int64) = (tn = _bte_type2(x).name; Int64(Base.isvisible(tn.name, tn.module, Main)))
end
const EC = EntryCases

@testset "the module binding table's Binding entries, as native" begin
    local cases = WTChild.RunCase[]
    for f in (EC.bte_visible, EC.bte_world_bounded), x in (1, -1)
        push!(cases, WTChild.compiled_case("$(nameof(f))($x)", W.compile, f, (Int64(x),)))
    end
    for r in WTChild.run_cases(cases)
        @test (r.label => r.why) == (r.label => "")
    end
end
end
