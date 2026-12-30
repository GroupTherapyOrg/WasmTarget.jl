# ForwardDiff: derivatives, gradients, jacobians and hessians
module ForwardDiffPrograms
using ForwardDiff
r(x) = round.(x; sigdigits = 10)
e1(n::Int64) = string(r(ForwardDiff.derivative(x -> sin(x) * x^2, Float64(n))))
e2(n::Int64) = string(ForwardDiff.gradient(x -> sum(abs2, x) + x[1] * x[2], [1.0, 2, n]))
e3(n::Int64) = string(ForwardDiff.jacobian(x -> [x[1]^2, x[1] * x[2], n * x[2]], [1.0, 2]))
e4(n::Int64) = string(ForwardDiff.hessian(x -> x[1]^3 + x[1] * x[2]^2, [Float64(n), 2]))
end
