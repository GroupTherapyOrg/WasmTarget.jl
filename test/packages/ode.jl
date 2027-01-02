# OrdinaryDiffEq: a stepper for smooth problems, one for stiff ones, and an event
module OdePrograms
using OrdinaryDiffEqTsit5, OrdinaryDiffEqRosenbrock
# (the solver takes its second step from the first one's error estimate, which is rounding noise: native's own 5th digit moves with the last bit of an input)
r(x) = round(x; sigdigits = 3)
lorenz!(du, u, p, t) = (du[1] = 10.0(u[2] - u[1]); du[2] = u[1] * (28.0 - u[3]) - u[2]; du[3] = u[1] * u[2] - 8 / 3 * u[3]; nothing)
decay!(du, u, p, t) = (du[1] = -p * u[1]; nothing)
g1(n::Int64) = (s = solve(ODEProblem(lorenz!, [1.0, 0, 0], (0.0, 0.5)), Tsit5()); string(r(s.u[end][1]), " ", r(s(0.25)[2])))
g2(n::Int64) = (s = solve(ODEProblem(decay!, [1.0], (0.0, 1.0), Float64(n)), Tsit5(); abstol = 1e-10, reltol = 1e-10); string(r(s.u[end][1]), " ", string(s.retcode)))
g3(n::Int64) = (s = solve(ODEProblem(decay!, [1.0], (0.0, 0.1), 1000.0n), Rodas5P()); string(abs(s.u[end][1]) < 1e-6))
g4(n::Int64) = (s = solve(ODEProblem(decay!, [1.0], (0.0, 2.0), 1.0), Tsit5(); callback = DiscreteCallback((u, t, i) -> t > 0.5n, terminate!)); string(s.t[end] > 0.5n, " ", s.t[end] < 2.0))
end
