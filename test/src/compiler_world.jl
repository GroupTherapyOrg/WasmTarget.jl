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
@enum Color Red Green Blue
struct Tagged{C}; x::Int64; end
@noinline tagged(n::Int64) = n > 0 ? Tagged{Red}(n) : Tagged{Green}(n)
pair(i::Int64) = Int64[i, i + 1]
struct Steps; n::Int64; end
Base.iterate(s::Steps, i::Int64 = 1) = i > s.n ? nothing : (2i, i + 1)
Base.length(s::Steps) = s.n
Base.eltype(::Type{Steps}) = Int64
t1(n::Int64) = string(Spot, Point{Float64}, Table{Int64}, Vector{Spot}, typeof(twice), twice)
t2(n::Int64) = string(Point(n, 2) + Point(1, n), Point(1.5, n / 1), SCALE[1] + counted)
t3(n::Int64) = (v = Any[Point(n, n), Table{Int64}(), twice, n]; join((string(typeof(x)) for x in v), "|"))
t4(n::Int64) = try; Point(n, 1).z; catch e; sprint(showerror, e); end
t5(n::Int64) = try; twice("a", n); catch e; first(sprint(showerror, e), 60); end
# what the compiler asks of a program while it compiles: what an iterator gives, and the name of a type with an enum's value
t6(n::Int64) = string(length(vcat((pair(i) for i in 1:n+12)...)), " ", sum((Steps(n + 14)...,)))
t7(n::Int64) = string(typeof(tagged(n)), " ", sizeof(Memory{Tagged{Red}}(undef, n)))
end

@testset "a program defined after the compiler was loaded" begin
    @test W.COMPILER_WORLD[] < Base.get_world_counter()
    texts_match(Later)
end

# (these two are such definitions themselves)
later()::Pair{Vector{UInt8},Vector{String}} = Pair(UInt8[1], String["found"])
wrong()::Pair{Vector{UInt8},Vector{String}} = Pair(UInt8[sin("no number")], String[])
@testset "a definition the compiler's world has not is found by a second try in the newest" begin
    @test W.in_compiler_world(later) == Pair(UInt8[1], String["found"])
    @test_throws MethodError W.in_compiler_world(wrong)
end

end # module
