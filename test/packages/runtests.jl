# Programs that use the most used packages, in Wasm against native Julia. Each group is a file beside this one, a module of programs
# `f(n)::String`; `julia --project=test/packages test/packages/runtests.jl json tables` runs the groups named, or every one.
using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

const GROUPS = sort!([first(splitext(f)) for f in readdir(@__DIR__) if endswith(f, ".jl") && f != basename(@__FILE__)])
const CHOSEN = isempty(ARGS) ? GROUPS : ARGS
issubset(CHOSEN, GROUPS) || error("no such group: $(join(setdiff(CHOSEN, GROUPS), ", ")); the groups are $(join(GROUPS, ", "))")
@testset "packages" begin
    @testset "$group" for group in CHOSEN
        texts_match(include(joinpath(@__DIR__, group * ".jl")))
    end
end
