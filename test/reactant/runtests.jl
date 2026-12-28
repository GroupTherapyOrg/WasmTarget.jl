# The Reactant bridge against Reactant's own CPU run:
#
#   julia --project=test/reactant -e 'using Pkg; Pkg.instantiate()'
#   julia --project=test/reactant test/reactant/runtests.jl [ops|programs|refusals|webgpu|suite ...]
#
# Node is needed. The WebGPU kernels are run when WEBGPU_NODE names a directory where
# `npm install webgpu` was done, and only made otherwise.

include("harness.jl")

const PARTS = ["ops", "programs", "refusals", "webgpu", "suite"]
# included by test/runtests.jl (WT_REACTANT_TEST=1), every part runs
let chosen = abspath(PROGRAM_FILE) != @__FILE__() || isempty(ARGS) ? PARTS : ARGS
    issubset(chosen, PARTS) || error("unknown part among $chosen; the parts are $PARTS")
    # the other files use what ops.jl defines
    @testset "Reactant bridge" begin
        include("mlir.jl")
        for part in chosen
            @testset "$part" begin
                include(part == "suite" ? joinpath("..", "reactant_suite.jl") : "$part.jl")
            end
        end
    end
end
