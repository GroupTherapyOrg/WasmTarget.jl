# A module runs one thread, of the default pool; the pools are the two Julia always sets up (julia/src/threading.c:720).
module OneThreadTest
using Test, WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))
module Pools
t1(n::Int64)::Int64 = Threads.nthreadpools()
t2(n::Int64)::Int64 = try; Threads.nthreads((:foreign, :bogus, :default)[n]); catch e; e isa ErrorException ? -length(e.msg) : 0; end
t3(n::Int64)::Int64 = try; Threads.threadpoolsize((:foreign, :bogus, :default)[n]); catch e; e isa ErrorException ? -length(e.msg) : 0; end
end
@testset "thread pools, as native Julia with one thread" begin
    programs_match(Pools; inputs = 1:3)
end
end # module
