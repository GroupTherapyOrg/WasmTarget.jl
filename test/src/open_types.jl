# Types a program works out as it runs: the element type of an array made from values of unknown type, a type asked of inference, a
# method's static parameter read where Julia inlined it (Core._compute_sparams), a type with a Bool for a parameter, and the join of types
# a broadcast or a map widens its array by. Each is a constant for each of the types that reach it, which the program's type flow
# finds. Each text against native Julia, whose element types what the type flow found must not narrow.
module OpenTypesTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module ElementTypes
inc(x) = x + 1
# no element kept, an empty map and an empty broadcast
a1(n::Int64) = (v = Any[n, 2]; r = [inc(x) for x in v if x == 100]; string(eltype(r), " ", length(r)))
a2(n::Int64) = (v = Any[n]; r = map(inc, v[2:end]); string(eltype(r), " ", length(r), " ", inc(v[1])))
a3(n::Int64) = (v = Any[n]; r = inc.(v[2:end]); string(eltype(r), " ", inc(v[1])))
# a comprehension, and the types asked for by name
a4(n::Int64) = (v = Any[n]; r = [inc(x) for x in v]; string(eltype(r)))
a5(n::Int64) = (v = Any[n]; string(Base.promote_op(inc, eltype(v)), " ", inc(v[1])))
a6(n::Int64) = string(Core.Compiler.return_type(inc, Tuple{Any}), Core.Compiler.return_type(inc, Tuple{Int64}), inc(Any[n][1]))
# an array widened by what it is given
a7(n::Int64) = (v = Any[n, 2.5]; r = inc.(v); string(eltype(r), " ", r[1], " ", r[2]))
a8(n::Int64) = (v = Any[n, n]; r = v .+ 1; string(eltype(r), " ", r[1]))
a9(n::Int64) = (v = Any[n, 2.5, "a"]; r = map(x -> x isa String ? 1 : inc(x), v); string(eltype(r), " ", length(r)))
a10(n::Int64) = (v = Any[n > 1, n > 2]; r = (!).(v); string(typeof(r), " ", r[1]))
# arrays of types, written
a11(n::Int64) = string(map(typeof, Any[n, 2.0, "s"]), " ", DataType[Int64, Float64], " ", Type[Int64, Real], " ", Type[])
a12(n::Int64) = string(Array[[n], [2.0]], " ", Symbol[], " ", AbstractString["a"], " ", Vector{Int64}[[n]], " ", Set([Int64]))
# the fields of a type only run time knows
a13(n::Int64) = (T = n > 1 ? Pair{Int64,Float64} : Tuple{Int64,Int64}; string([fieldtype(T, i) for i in 1:2]))
end

module Flags
struct Wrapper{flag,F}
    f::F
    Wrapper{flag,F}(f::F) where {flag,F} = isa(flag, Bool) ? new(f) : throw(ArgumentError("flag must be a Bool"))
end
Wrapper(f; flag::Bool = false) = Wrapper{flag,typeof(f)}(f)
(w::Wrapper{false})(x) = w.f(x)
(w::Wrapper{true})(x) = w.f(x) + 1.0
kind(::Val{true}) = "yes"
kind(::Val{false}) = "no"
b1(n::Int64) = string(Wrapper(abs; flag = n > 1)(-Float64(n)))
b2(n::Int64) = kind(Val(n > 1))
b3(n::Int64) = string(typeof(Val(n > 1)), " ", typeof(Wrapper(abs; flag = n > 2)))
end

@testset "element types a program works out as it runs are native Julia's" begin
    texts_match(ElementTypes; inputs = 1:2)
end

@testset "a type whose parameter is a Bool only run time knows" begin
    texts_match(Flags; inputs = 1:3)
end

end # module
