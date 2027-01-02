# What packages write that a program alone seldom does: a question whether a function has a method, and a documented function inside another.
# WaterLily.jl has both. Against native Julia.
module PackageIdiomsTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Asked
struct Scaled{T}; by::T; end
(s::Scaled)(i::Int, x) = s.by * i * x
struct Plain; end
@noinline kind(f, x) = hasmethod(f, Tuple{Int,Float64}) ? f(2, x) : f(x)
@noinline some(f::F, ::Type{T}) where {F,T} = hasmethod(f, Tuple{T}) ? 1.0 : 2.0
one_arg(x) = x + 0.5
# a closure and an object with fields, whose types are known and whose values are not
a1(n::Int64) = kind((i, x) -> i * x + n, 1.5) + kind(x -> x - n, 1.5)
a2(n::Int64) = kind(Scaled(Float64(n)), 2.0) + kind(one_arg, Float64(n))
a3(n::Int64) = some(one_arg, Int) + 10some(Plain(), Int) + 100some(Scaled(n), Float32)
a4(n::Int64) = Float64(hasmethod(sin, Tuple{Float64})) + 2Float64(hasmethod(Plain(), Tuple{})) + n
# a type is asked for its constructors, and abstract types are an answer too
a5(n::Int64) = Float64(hasmethod(Scaled, Tuple{Int})) + 2Float64(hasmethod(Scaled, Tuple{})) + 4Float64(hasmethod(one_arg, Tuple{Any})) + n
end

module Documented
macro documented(ex)
    return esc(:(Core.@__doc__ $ex))
end
d1(n::Int64) = (s = 0; for i in 1:n; @documented(h(x) = x * i); s += h(n); end; s)
d2(n::Int64) = (if n > 1; @documented(h(x::A) where {A} = x + n); Float64(h(2)); else; 0.5; end)
end

@testset "hasmethod of types known when compiled" begin
    programs_match(Asked)
end

@testset "a documented function inside another" begin
    # (the hint is still there in what Julia's optimizer leaves)
    @test any(s -> Meta.isexpr(s, :meta), only(code_typed(Documented.d1, (Int64,)))[1].code)
    programs_match(Documented)
end

end # module
