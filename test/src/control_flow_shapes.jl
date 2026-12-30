# Each control flow shape of test/flow_shapes.jl in Wasm, plain and optimized, against native Julia: what it answers or throws, what it logs, and
# the exceptions it leaves on the stack.
module ControlFlowShapesTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))
include(joinpath(@__DIR__, "..", "flow_shapes.jl"))

# a shape as a program of the number of its input
function shape(k::Int)
    local (f, kind, inputs) = Shapes.ALL[k]
    local log = kind == "x" ? Shapes.EH_LOG : Shapes.JL_LOG
    return Core.eval(@__MODULE__, quote
        const $(Symbol("inputs_", k)) = $([i for i in inputs])
        @noinline function $(Symbol("shape_", k))(n::Int64)::String
            empty!($log)
            local before = length(current_exceptions())
            local answer = try
                local r = $f($(Symbol("inputs_", k))[n]...)
                r isa Exception ? string("exception ", Shapes.rt_payload(r)) : string("ok ", r)
            catch e
                string("threw ", Shapes.rt_payload(e))
            end
            return string(answer, " ", length(current_exceptions()) - before, " ", length($log), " ", join($log, ","))
        end
    end)
end

# several to a module, whose library code is then compiled once
@testset "control flow shapes $(first(ks)) to $(last(ks))" for ks in Iterators.partition(eachindex(Shapes.ALL), 25)
    local shapes = [shape(k) for k in ks]
    local f = Core.eval(@__MODULE__, :((k::Int64, n::Int64) -> ($([:(k == $k && return text_hash($g(n))) for (k, g) in zip(ks, shapes)]...); 0.0)))
    Base.invokelatest() do
        local (plain, optimized) = Main.WTVerdict._modules(W.compile, f, (Int64(1), Int64(1)))
        local cases = [Main.WTChild.RunCase("$(nameof(Shapes.ALL[k][1]))$(Shapes.ALL[k][3][n])", plain, (Int64(k), Int64(n)), Main.WTChild.native_answer(f, (Int64(k), Int64(n))); optimized)
                       for k in ks for n in eachindex(Shapes.ALL[k][3])]
        for r in Main.WTChild.run_cases(cases)
            @test r.ok || (@info r.label r.why; false)
        end
    end
end
end # module
