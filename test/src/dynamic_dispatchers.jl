# dart2wasm's dynamic_dispatchers.dart, ported (src/dynamic_dispatchers.jl): the dispatchers are empty
# since type flow resolves every call Julia left open (src/julia/type_flow.jl) before a body is generated.
module DynamicDispatchersTest

using Test
using WasmTarget

const D = WasmTarget.Dart2Wasm
const W = WasmTarget.WasmBuilder

struct DispatcherNodes <: D.KernelNodes end

# a call Julia cannot resolve statically: the receiver's type is open
dynamic_call(n::Int64) = (xs = Any[[n], (n, n)]; length(xs[1 + n & 1]))

@testset "dynamic_dispatchers.dart" begin
    # no dispatcher until a dynamic call asks for one
    local d = D.DynamicDispatchers(DispatcherNodes(), W.ModuleBuilder("m", nothing))
    @test isempty(d._dispatchers)
    # and none ever does: type flow resolves a call Julia left open to the methods its values reach, before any NIR exists
    local world = WasmTarget.build_nir(WasmTarget.check_subset(dynamic_call, (Int64,), "dynamic_dispatchers", Base.get_world_counter()), "dynamic_dispatchers")
    @test !any(st -> st isa WasmTarget.NirCall && WasmTarget.nir_callee(st) === length, Iterators.flatten(b.stmts for b in world))
end

end
