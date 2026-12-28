# StatsBase, Distributions, Interpolations
module StatsPrograms
using StatsBase, Distributions, Interpolations, Statistics
r(x) = round(x; sigdigits = 10)
c1(n::Int64) = (d = countmap([1, 1, 2, n]); string([k => d[k] for k in sort!(collect(keys(d)))]))
c2(n::Int64) = (x = [1.0, 2, 3, n]; string(r(mean(x, weights([1.0, 1, 2, 1]))), " ", r(std(x)), " ", mode([1, 2, 2, n]), " ", r(skewness(x)), " ", ordinalrank([3, 1, n])))
c3(n::Int64) = (h = fit(Histogram, [1.0, 2, 2.5, 4, n], 0:1:5); string(h.weights, " ", collect(h.edges[1])))
c4(n::Int64) = (d = Normal(0, n); string(r(pdf(d, 0.5)), " ", r(cdf(d, 0.5)), " ", r(quantile(d, 0.9)), " ", mean(d), " ", std(d)))
c5(n::Int64) = string(r(quantile(Gamma(2.0, n), 0.4)), " ", r(pdf(Beta(2.0, n), 0.3)), " ", r(cdf(TDist(n + 2), 1.0)), " ", r(ccdf(Chisq(n), 2.0)))
c6(n::Int64) = string(r(pdf(Binomial(10, 0.3), n)), " ", r(cdf(Poisson(2.5), n)), " ", r(logpdf(Exponential(2.0), n)))
c7(n::Int64) = (d = fit(Normal, [1.0, 2, 3, n]); string(r(d.μ), " ", r(d.σ)))
c8(n::Int64) = string(linear_interpolation(1:3, [1.0, 4, 9])(1 + n / 2), " ", r(cubic_spline_interpolation(1:5, [1.0, 4, 9, 16, 25])(1.5 + n / 2)))
c9(n::Int64) = (d = MixtureModel([Normal(0, 1), Normal(3, n)], [0.3, 0.7]); string(r(pdf(d, 1.0)), " ", r(mean(d)), " ", r(var(d)), " ", r(loglikelihood(Normal(0, 1), [0.1, 0.2n]))))
# a surface's coefficients, solved for along each of its dimensions
c0(n::Int64) = (f = cubic_spline_interpolation((1:4, 1:5), [Float64(i^2 + n * j) for i in 1:4, j in 1:5]); string(r(f(1.5, 2.25)), " ", r(f(3.0, 4.5))))
end
