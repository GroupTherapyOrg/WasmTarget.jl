# The compiler runs in the world it was loaded in (src/julia/entry.jl COMPILER_WORLD), so a package loaded after it makes none of its code stale.
# What a program defines later is read where it is defined: its methods, its globals, and the names its types are printed by
module CompilerWorldTest
using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Later
struct Point{T}; x::T; y::T; end
const Spot = Point{Int64}
const Table{T} = Dict{T,Vector{T}}
const SCALE = [3, 4]
global counted::Int64 = 2
Base.show(io::IO, p::Point{Float64}) = print(io, "<", p.x, " ", p.y, ">")
Base.:(+)(a::Point, b::Point) = Point(a.x + b.x, a.y + b.y)
twice(x) = 2x
t1(n::Int64) = string(Spot, Point{Float64}, Table{Int64}, Vector{Spot}, typeof(twice), twice)
t2(n::Int64) = string(Point(n, 2) + Point(1, n), Point(1.5, n / 1), SCALE[1] + counted)
t3(n::Int64) = (v = Any[Point(n, n), Table{Int64}(), twice, n]; join((string(typeof(x)) for x in v), "|"))
t4(n::Int64) = try; Point(n, 1).z; catch e; sprint(showerror, e); end
t5(n::Int64) = try; twice("a", n); catch e; first(sprint(showerror, e), 60); end
end

@testset "a program defined after the compiler was loaded" begin
    @test W.COMPILER_WORLD[] < Base.get_world_counter()
    texts_match(Later)
end

end # module
