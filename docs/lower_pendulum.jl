# Compiles train_step of docs/programs/pendulum.jl with Reactant and writes it, with the numbers training starts from, to
# docs/src/generated/pendulum.jl, which the example on the site trains with. Stops unless 320 steps give the errors Reactant gives.
#   julia --project=test/reactant docs/lower_pendulum.jl
using WasmTarget

include(joinpath(@__DIR__, "programs", "pendulum.jl"))

const STEPS = 320
const FRICTION = 0.7f0

pendulum(u, p, t) = Float32[u[2], -9 * sin(u[1]) - FRICTION * u[2]]
points = reduce(hcat, solve(ODEProblem(pendulum, Float32[2.3, 0], (0.0f0, 2.4f0)), Tsit5(); dt = 0.15f0, adaptive = false, saveat = 0.15f0).u)
from, to, friction = points[:, 1:16], points[:, 2:17], [FRICTION]

lowered = WasmTarget.lower_reactant(train_step, WEIGHTS, MEMORY, from, to, friction)

# the arrays of a structure in the order the compiled function takes them, each with whether training changes it
arrays(x::AbstractArray{<:Number}, changes = true) = [(vec(Array(x)), changes)]
arrays(x::Number, changes = true) = [([x], changes)]
arrays(x::Union{Tuple,NamedTuple}, changes = true) = reduce(vcat, [arrays(v, changes) for v in values(x)])
arrays(x::Optimisers.Leaf, _ = true) = [arrays((x.rule.eta, x.rule.beta, x.rule.epsilon), false); arrays(x.state)]
held = [arrays(WEIGHTS); arrays(MEMORY)]
start, changed = first.(held), findall(last, held)

given = [start; [vec(from), vec(to), friction]]
[(eltype(g), length(g)) for g in given] == [(l.eltype, l.len) for l in lowered.input_layout] || error("the compiled function takes other arrays")
length(lowered.output_layout) == 1 + length(changed) || error("the compiled function returns other arrays")

# the same training by Reactant itself
function worst_difference(compiled, weights, memory, data)
    now, worst = copy(start), 0.0
    for _ in 1:STEPS
        error, weights, memory = compiled(weights, memory, data...)
        out = lowered.run_native(now..., vec(from), vec(to), friction)
        now[changed] = collect(Any, out[2:end])
        worst = max(worst, abs(out[1][1] / Float32(error) - 1))
    end
    return worst
end
traced = map(Base.get_extension(WasmTarget, :WasmTargetReactantExt)._to_rarg, (WEIGHTS, MEMORY, from, to, friction))
worst = worst_difference(@compile(train_step(traced...)), traced[1], traced[2], traced[3:5])
println("worst relative difference from Reactant in $STEPS steps: ", worst)
worst < 1e-3 || error("the compiled training differs from Reactant's")

literal(x::Vector{T}) where {T} = string(T, "[", join(repr.(x), ", "), "]")
kernel = first(split(lowered.julia_source, "function _wasm_run()"))
names = ["s[$i]" for i in eachindex(start)]
next = [i in changed ? "out[$(findfirst(==(i), changed) + 1)]" : names[i] for i in eachindex(start)]
write(joinpath(mkpath(joinpath(@__DIR__, "src", "generated")), "pendulum.jl"), """
# Written by docs/lower_pendulum.jl from docs/programs/pendulum.jl. Do not edit.
module PendulumTraining

import WasmTarget

# the weights, then for each of them what Adam keeps
const START = ($(join(literal.(start), ",\n    ")))

# the error before a step of training, and what the step leaves
function train(s::typeof(START), from::Vector{Float32}, to::Vector{Float32}, friction::Vector{Float32})::Tuple{Float32,typeof(START)}
    out = _run_native($(join(names, ", ")), from, to, friction)
    return out[1][1], ($(join(next, ", ")))
end

$kernel
end # module PendulumTraining
""")
