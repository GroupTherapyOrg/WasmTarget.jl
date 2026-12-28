# The Lorenz equations, solved by OrdinaryDiffEq.
using OrdinaryDiffEqTsit5

function lorenz!(du, u, p, t)
    du[1] = p[1] * (u[2] - u[1])
    du[2] = u[1] * (p[2] - u[3]) - u[2]
    du[3] = u[1] * u[2] - p[3] * u[3]
    return nothing
end

function main(rho::Int64)
    problem = ODEProblem(lorenz!, [1.0, 0.0, 0.0], (0.0, 1.0), (10.0, Float64(rho), 8 / 3))
    solution = solve(problem, Tsit5(); abstol = 1e-9, reltol = 1e-9)
    for t in 0.0:0.25:1.0
        println("t = ", t, "  ", round.(solution(t); digits = 4))
    end
end
