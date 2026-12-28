# A small neural network learns the force on a pendulum from 17 measured points of its motion.
using Reactant, Enzyme, Lux, Optimisers, OrdinaryDiffEqTsit5, Random

const NETWORK = Chain(Dense(1 => 8, tanh), Dense(8 => 1))
const WEIGHTS, STATE = Lux.setup(Xoshiro(42), NETWORK)
const MEMORY = Optimisers.setup(Adam(0.08f0), WEIGHTS)

# The equation of motion: the network gives the force, the rest is friction.
function motion(u, p, t)
    angle, speed = u[1:1, :], u[2:2, :]
    force, _ = NETWORK(angle, p.weights, STATE)
    return vcat(speed, force .- p.friction .* speed)
end

# One step of the solver, with nothing saved but the last state.
const ONE_STEP = (dt = 0.15f0, adaptive = false, dense = false, calck = false,
    save_everystep = false, save_start = false, save_end = false, unstable_check = Returns(false))

# From each point, solve the equation up to the time of the next one. How far off is it?
function error_of(weights, from, to, friction)
    problem = ODEProblem(motion, from, (0.0f0, 0.15f0), (; weights, friction))
    solver = init(problem, Tsit5(); ONE_STEP...)
    step!(solver, 0.15f0, true)
    return sum(abs2, solver.u .- to) / length(to)
end

# One step of training: Enzyme takes the gradient through the solver, Adam changes the weights.
function train_step(weights, memory, from, to, friction)
    slope, error = Enzyme.gradient(
        ReverseWithPrimal, error_of, weights, Const(from), Const(to), Const(friction))
    memory, weights = Optimisers.update(memory, weights, slope[1])
    return error, weights, memory
end
