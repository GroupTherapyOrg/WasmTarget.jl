# A constant Core.Binding and its GlobalRef, a cycle Julia's runtime builds allocate-then-set (julia/src/module.c:769-780
# new_binding: the Binding allocated with globalref NULL, the GlobalRef made holding it, then b->globalref written): the
# constant built the same way (src/constants.jl visitInstanceConstant, ClassField.runtime_written), its backedges NULL as
# Julia's trimmed image keeps them (julia/src/staticdata.c:841-842), each read compared with the same function run
# natively.
module BindingConstantTest
using Test, WasmTarget
const W = WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WTChild = Main.WTChild

module BindingCases
const _BC_GR = GlobalRef(Base, :sin)
@noinline _bc_globalref(b::Core.Binding) = b.globalref
@noinline _bc_flags(b::Core.Binding) = Int64(b.flags)
@noinline _bc_part_kind(b::Core.Binding) = Int64(b.partitions.kind & 0xf)
# the cycle: the binding's globalref is the GlobalRef constant itself, one object
bc_cycle(x::Int64) = Int64(_bc_globalref(_BC_GR.binding) === _BC_GR) + x
bc_name(x::Int64) = Int64(_bc_globalref(_BC_GR.binding).name === :sin) * 10 + Int64(_bc_globalref(_BC_GR.binding).binding === _BC_GR.binding) + x
bc_fields(x::Int64) = _bc_flags(_BC_GR.binding) * 100 + _bc_part_kind(_BC_GR.binding) + x
end
const BC = BindingCases

@testset "a constant Binding and its GlobalRef, allocate-then-set" begin
    # the one const field Julia's runtime writes after allocation, at its pin
    local fs = W.class_instance_fields(Core.Binding, "binding_constant")
    local gr = only(f for f in fs if f.name == "globalref")
    @test !gr.mutable && gr.runtime_written
    @test !any(f -> f.runtime_written, (f for f in fs if f.name != "globalref"))
    # the pin RUNTIME_WRITTEN_FIELDS names: new_binding still writes the const field after allocating the binding
    # (where a checkout of Julia's sources is there, dev/fetch_julia.sh)
    local module_c = joinpath(homedir(), ".cache", "wasmtarget", "julia", "src", "module.c")
    if isfile(module_c)
        local c = readlines(module_c)
        @test occursin("static jl_binding_t *new_binding(", c[769]) && occursin("b->globalref = NULL;", c[776]) &&
              occursin("b->globalref = jl_new_globalref(mod, name, b);", c[780])
    end
    local cases = WTChild.RunCase[]
    for f in (BC.bc_cycle, BC.bc_name, BC.bc_fields), x in (1, 2)
        push!(cases, WTChild.compiled_case("$(nameof(f))($x)", W.compile, f, (Int64(x),)))
    end
    for r in WTChild.run_cases(cases)
        @test (r.label => r.why) == (r.label => "")
    end
end
end
