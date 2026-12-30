# Calls Julia dispatches at run time (src/julia/type_flow.jl): which types reach each one is worked out over the whole
# program, dart's type flow analysis, and the call compiled as Julia's own union split over the methods they select. Every
# answer is native Julia's, a MethodError where native throws one. The types found are read back by a second inference
# (FlowAnswers), so a value that only passed through an untyped box or array is typed again.
module RunTimeCallsTest
using Test, WasmTarget
const W = WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))

module Cases
abstract type Shape end
struct Square <: Shape; a::Float64; end
struct Circle <: Shape; r::Float64; end
struct Triangle <: Shape; b::Float64; h::Float64; end
struct Rectangle <: Shape; a::Float64; b::Float64; end
struct Point <: Shape; end
struct NoArea <: Shape; end
area(s::Square) = s.a^2
area(s::Circle) = 3.0 * s.r^2
area(s::Triangle) = s.b * s.h / 2
area(s::Rectangle) = s.a * s.b
area(::Point) = 0.0
hit(::Square, ::Square) = 1
hit(::Square, ::Shape) = 2
hit(::Shape, ::Square) = 3
hit(::Circle, ::Circle) = 4
hit(::Triangle, ::Circle) = 6
hit(::Shape, ::Shape) = 5
# more methods than Julia's inference looks through (max_methods), over an array of an abstract type
shapes(n::Int64)::Float64 = (v = Shape[Square(1.0), Circle(2.0), Triangle(3.0, 4.0), Rectangle(1.0, 2.0), Point()]; s = Float64(n); for x in v; s += area(x); end; s)
# the method both arguments' types select together
pairs2(n::Int64)::Int64 = (v = Shape[Square(1.0), Circle(2.0), Triangle(3.0, 4.0), Point()]; s = 0; for y in v; s = 10s + hit(v[n], y); end; s)
# no method for one of the types: Julia's MethodError, thrown at that value alone, and caught
nomethod(n::Int64)::Float64 = area(Shape[Square(1.0), Circle(2.0), Triangle(3.0, 4.0), NoArea()][n])
caught(n::Int64)::Int64 = try; Int64(area(Shape[Square(1.0), Circle(2.0), Rectangle(3.0, 4.0), NoArea()][n])); catch e; e isa MethodError ? -1 : -2; end
# functions held in an array, each its own type
functions(n::Int64)::Float64 = Float64((Any[abs, sqrt, exp2, inv][n])(0.5))
# varargs whose tuple's types only run time knows
addall(xs...) = (s = 0.0; for x in xs; s += Float64(x)::Float64; end; s)
varargs(n::Int64)::Float64 = (v = Any[n, 2.5, 3f0, UInt8(4)]; addall(v[n], v[1], 0x02))
printed(n::Int64)::Int64 = length(string(Any[1, 2.5, "abc", :symbol][n]))
# variables a closure assigns (Core.Box), an untyped field, an untyped array: typed again by the second inference
boxed(n::Int64) = (s = 0; t = 1; f = i -> (s += i; t *= i); foreach(f, 1:n); s * 100 + t)
mutable struct Untyped; v::Any; end
field(n::Int64) = (v = Any[Untyped(1)]; v[1].v = n; (v[1]::Untyped).v)
array(n::Int64) = (v = Any[1, 2, n]; s = 0; for y in v; s += y; end; s)
end

const C = Cases
entry_type(f) = (cw = W.check_subset(f, (Int64,), "run_time_calls", Base.get_world_counter());
                 only(c.rettype for c in cw.codeinfos if c isa Core.CodeInstance && c.def === cw.entry))

@testset "a call dispatched at run time answers as native Julia, a MethodError included" begin
    local cases = Main.WTChild.RunCase[]
    for f in (C.shapes, C.pairs2, C.nomethod, C.caught, C.functions, C.varargs, C.printed, C.boxed, C.field, C.array)
        local (p, o) = Main.WTVerdict._modules(W.compile, f, (Int64(1),))
        for x in 1:4
            push!(cases, Main.WTChild.RunCase("run_time_calls/$(nameof(f))($x)", p, (Int64(x),), Main.WTChild.native_answer(f, (Int64(x),)); optimized = o))
        end
    end
    for r in Main.WTChild.run_cases(cases)
        @test r.ok || (@info r.label r.why; false)
    end
end

@testset "a value that passed through an untyped box, field or array is typed again" begin
    # Julia's own inference answers Any for each
    @test all(f -> only(Base.return_types(f, (Int64,))) === Any, (C.boxed, C.field, C.array))
    @test entry_type(C.boxed) === Int64
    @test entry_type(C.field) === Int64
    @test entry_type(C.array) === Int64
end

@testset "a module's bytes do not turn on what was compiled before it" begin
    local first_time = W.compile(C.shapes, (Int64,))
    W.compile(C.printed, (Int64,)); W.compile(C.boxed, (Int64,))
    @test W.compile(C.shapes, (Int64,)) == first_time
end

end # module
