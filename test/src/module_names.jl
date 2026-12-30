# A global read by its module's name, `Held.SHAPES`, is a call of getglobal and reads what the global holds as `SHAPES` alone does: the type flow
# (src/julia/type_flow.jl flow_rhs) finds the values inside it, which the calls on them run by.
module ModuleNamesTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Programs
module Held
abstract type Shape end
struct Square <: Shape; side::Int64; end
struct Circle <: Shape; r::Float64; end
area(s::Square) = string("square ", s.side^2)
area(c::Circle) = string("circle ", c.r)
const SHAPES = Shape[Square(3), Circle(1.5)]
const NAMED = Dict{Symbol,Any}(:a => Square(2), :b => "text")
last_one::Any = Circle(2.0)
end
g1(n::Int64) = string(Held.area(Held.SHAPES[n - 1]), Held.area(Held.SHAPES[n - 2]))
g2(n::Int64) = string(Held.area(Held.NAMED[:a]), length(Held.NAMED[:b]))
g3(n::Int64) = (push!(Held.SHAPES, Held.Square(n)); string(Held.area(Held.SHAPES[end])))
g4(n::Int64) = string(Held.area(Held.last_one))
end

@testset "globals read by their module's name" begin
    texts_match(Programs; inputs = 3:4)
end

end # module
