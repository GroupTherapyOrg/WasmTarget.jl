# ENV is an environment of the module's own, empty as it starts, which answers as native Julia's (src/patch/env.jl).
module EnvTest
using Test, WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Texts
en(f) = (io = IOBuffer(); f(io); String(take!(io)))
e1(n) = en() do io
    println(io, haskey(ENV, "ENVTEST_A"), " ", get(ENV, "ENVTEST_A", "none")); ENV["ENVTEST_A"] = n; ENV["ENVTEST_B"] = "two"; ENV["ENVTEST_A"] = "é=x"
    println(io, ENV["ENVTEST_A"], " ", ENV["ENVTEST_B"], " ", "ENVTEST_A" in keys(ENV), " ", [k => v for (k, v) in ENV if startswith(k, "ENVTEST_")])
    println(io, withenv(() -> ENV["ENVTEST_A"], "ENVTEST_A" => "in", "ENVTEST_C" => "c"), " ", ENV["ENVTEST_A"], " ", haskey(ENV, "ENVTEST_C"))
    delete!(ENV, "ENVTEST_A"); println(io, pop!(ENV, "ENVTEST_B"), " ", haskey(ENV, "ENVTEST_B"), " ", get(() -> "d", ENV, "ENVTEST_A"), " ", Base.get_bool_env("ENVTEST_Q", true))
end
e2(n) = en() do io
    for f in (() -> ENV["ENVTEST_NO"], () -> (ENV["WT=A"] = "1"), () -> (ENV[""] = "1"), () -> (ENV["WT\0A"] = "1"), () -> Libc.strerror(9999), () -> Libc.strerror(2))
        println(io, try string(f()) catch e; sprint(showerror, e) end)
    end
end
end

@testset "ENV answers as native Julia" begin
    # Windows has its own rules for a name, and its own words for the C library's errors
    texts_match(Texts; inputs = 1:1, except = Sys.iswindows() ? (:e2,) : ())
end

end # module
