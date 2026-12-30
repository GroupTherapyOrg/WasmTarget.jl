# Random numbers of a program that gives no seed: Julia seeds the task a session starts in from the OS as Random is loaded, and a module the
# first time a number is drawn, from its host (src/patch/random.jl, js/julia_host.mjs random_word). What cannot be compared with native Julia's
# numbers is what is said of them, which holds for both; numbers after a seed are native Julia's own.
module RandomNumbersTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Drawn
using Random
# the first numbers of a program that gives no seed are of the whole range, and not alike
q1(n::Int64) = (a = [rand() for _ in 1:200]; string(length(unique(a)), " ", 0.3 < sum(a) / 200 < 0.7, " ", all(x -> 0 <= x < 1, a)))
q2(n::Int64) = (k = [rand(1:3) for _ in 1:300]; string(sort(unique(k)), " ", length(unique(rand(1:1000, 100))) > 50, " ", abs(sum(randn(500)) / 500) < 0.4))
# a seed given, taken back, and given again; the host's random bytes themselves
q4(n::Int64) = (Random.seed!(n); a = rand(3); Random.seed!(); b = rand(3); Random.seed!(n); string(a == rand(3), " ", a == b, " ", length(unique(rand(RandomDevice(), UInt32, 50))) > 45, " ", rand(Xoshiro()) == rand(Xoshiro()), " ", length(randstring(8))))
# a copy of the task's generator goes on as it would
q6(n::Int64) = (r = copy(Random.default_rng()); string(rand(r, UInt64) == rand(UInt64), " ", rand(MersenneTwister()) == rand(MersenneTwister()), " ", shuffle(1:20) == 1:20))
end
# (apart: Julia's scheduler comes with a task, and is compiled with every program beside it)
module DrawnInTasks
using Random
# each task's own, seeded or split from its parent's
q3(n::Int64) = (t = [Threads.@spawn(rand(UInt64)) for _ in 1:4]; v = fetch.(t); string(length(unique(v)), " ", rand(UInt64) in v))
q5(n::Int64) = (Random.seed!(n); t = Threads.@spawn rand(UInt64); string(fetch(t), " ", rand(UInt64)))
end
seeded(n::Int64) = (Drawn.Random.seed!(n); rand())
none(n::Int64) = n + 1

@testset "random numbers with no seed" begin
    texts_match(Drawn; inputs = 3:4)
    texts_match(DrawnInTasks; inputs = 3:4)
    # only a program that draws a number asks its host for random bytes
    local asks(f) = occursin("random_word", String(copy(W.compile(f, (Int64,)))))
    @test asks(seeded) && !asks(none)
end

end # module
