# Julia's @cfunction, Expr(:cfunction) (julia/src/codegen.cpp:7605 emit_cfunction): the C function pointer of an adapter
# of the C signature calling the specialization Julia's trim inference queues for it. WebAssembly has no function
# address; LLVM lowers one to the function's slot in the indirect function table, slot 0 kept null
# (llvm/lib/Target/WebAssembly/WebAssemblyISelLowering.cpp:2112 LowerGlobalAddress), so the pointer is its adapter's slot
# in the compile's funcref table (src/julia/classes.jl cfunction_pointer). Each case's answer is native Julia's, compared
# in both modules; the module holds the table with the adapter at slot 1.
module CFunctionPointerTest
using Test, WasmTarget
const W = WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WTChild = Main.WTChild

module CFunctionCases
_cf_add(x::Cint)::Cint = x + Cint(1)
_cf_twice(x::Float64)::Float64 = 2x
# the smoke corpus's closed_world_edge_rejects/cfunction_pointer: the pointer is no C_NULL
cf_pointer(n::Int64) = (p = @cfunction(_cf_add, Cint, (Cint,)); p == C_NULL ? Int64(0) : n)
# two targets, two slots, neither null and each its own
function cf_two(n::Int64)::Int64
    local p = @cfunction(_cf_add, Cint, (Cint,))
    local q = @cfunction(_cf_twice, Float64, (Float64,))
    return Int64(p != C_NULL) + Int64(q != C_NULL) * 10 + Int64(p != q) * 100 + n
end
end
const CF = CFunctionCases

@testset "a C function pointer is its adapter's table slot" begin
    local cases = WTChild.RunCase[]
    for n in (0, 7)
        push!(cases, WTChild.compiled_case("cf_pointer($n)", W.compile, CF.cf_pointer, (Int64(n),)))
        push!(cases, WTChild.compiled_case("cf_two($n)", W.compile, CF.cf_two, (Int64(n),)))
    end
    for r in WTChild.run_cases(cases)
        @test (r.label => r.why) == (r.label => "")
    end
end
end
