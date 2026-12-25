# Lengths a program needs in a type: Julia compiles a method for each length it meets (zip(xs...) is a Zip{NTuple{N,...}}, an array
# of size (d...,) an Array{T,N}, t .+ 1 a Broadcasted of t's own type), as the program runs. A module holds the code for each length
# up to ten past the arguments a call lists, and a longer one ends the program, located, seen by no catch. A call whose types do not turn on
# its length takes any. Each text against native Julia.
module CountedLengthsTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Splats
b1(n::Int64) = (xs = [[1, 2], [n, 4]]; string(collect(zip(xs...))))
b2(n::Int64) = (xs = [[i, n] for i in 1:n]; s = 0; for t in zip(xs...); s += sum(t); end; string(s))
b3(n::Int64) = (xs = [[1.5, 2.0], [3.0, n]]; s = 0.0; for (a, b) in zip(xs...); s += a * b; end; string(s))
b4(n::Int64) = (v = [3.0, 4.0 * n]; string(hypot(v...)))
b5(n::Int64) = (xs = [[1, n], [3]]; string(map(+, xs...)))
b6(n::Int64) = (xs = [collect(1:n) for _ in 1:3]; string(map((a...) -> sum(a), xs...)))
end

module Counts
# a static parameter that is the number of arguments
f(xs::Vararg{Int64,N}) where {N} = N
b1(n::Int64) = (v = collect(1:n); string(f(v...), " ", f(1, 2, v...)))
# the trailing arguments given back, a tuple of any length inside another
g(x, y...) = (x, y)
b2(n::Int64) = (v = collect(1:n); string(g(v...), g("a", v...)))
b3(n::Int64) = (v = collect(1:n); (x, y) = g(v...); string(x, y, length(y)))
end

module Sizes
b1(n::Int64) = (v = zeros(fill(2, n)...); v[1] = 5; string(sum(v), ndims(v), length(v)))
b2(n::Int64) = (d = ntuple(i -> i + 1, n); a = zeros(d); string(size(a), length(a)))
b3(n::Int64) = (d = fill(2, n); a = reshape(collect(1:2^n), Tuple(d)); string(size(a), a[end]))
end

module Tuples
b1(n::Int64) = (t = ntuple(i -> i * 1.5, n); string(t .+ 1, t .* t, sum(t .- 1)))
b2(n::Int64) = (t = Tuple(collect(1:n)); d = Dict(t => "a"); string(d[t], haskey(d, (1, 2)), t == (1, 2)))
end

@testset "a splat into a type of its arguments' number is native Julia's" begin
    texts_match(Splats; inputs = 1:3)
end

@testset "a method reads how many arguments it is given" begin
    texts_match(Counts; inputs = 1:3)
end

@testset "an array of as many dimensions as a program works out" begin
    texts_match(Sizes; inputs = 1:3)
end

@testset "broadcasting over a tuple of any length, and one as a key" begin
    texts_match(Tuples; inputs = 1:3)
end

@testset "more values than the module has code for end the program, and no catch sees it" begin
    local long(n::Int64)::Float64 = (v = collect(1.0:n); try; hypot(v...); catch; -1.0; end)
    local any_length(n::Int64) = (v = collect(1:n); max(v...) + (+)(v...))
    local bytes = W.compile(long, (Int64,))
    local ran(n) = only(Main.WTChild.run_cases([Main.WTChild.RunCase("long($n)", bytes, (Int64(n),), Main.WTChild.native_answer(long, (Int64(n),)))]))
    local ten = ran(10)
    @test ten.ok || (@info ten.why; false)
    local past = ran(11)
    @test !past.ok && occursin("more than 10 values", string(past.why))
    local free = W.compile(any_length, (Int64,))
    @test only(Main.WTChild.run_cases([Main.WTChild.RunCase("any_length", free, (Int64(500),), Main.WTChild.native_answer(any_length, (Int64(500),)))])).ok
end

end # module
