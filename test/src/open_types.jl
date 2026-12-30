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
a0(n::Int64) = (x = Any[(1.0, 1.0), (1, 2), (1, 2.0), (true, false)][n]; string(x isa (Tuple{T,T} where {Int<:T<:Real}), x isa (Tuple{T,T} where {T<:Real}), x isa (Tuple{Vararg{T}} where {Int<:T<:Real}), x isa (Tuple{T,Vararg{T}} where {T<:Integer})))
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
# a type written with `<:` and a dimension the code computes, asserted and tested
a14(n::Int64) = string(Base.inferencebarrier(Any[n, [1], [1.0]][n + 1])::(AbstractArray{<:Real, ndims([n])}) isa Vector{Int64})
a15(n::Int64) = (x = Any[n, [1], [1.0]][n]; T = AbstractArray{<:Real, ndims([n])}; string(x isa T))
a16(n::Int64) = try; string(Base.inferencebarrier(Any[n, "s"][n])::(AbstractArray{<:Any, ndims([n])})); catch e; string(typeof(e)); end
end

module Joins
# arrays splatted into a join, as many as the program has
b1(n::Int64) = (xs = [[n, 2], [3, 4]]; m = hcat(xs...); string(size(m), sum(m), m))
b2(n::Int64) = (xs = [[i, n] for i in 1:n]; string(vcat(xs...), hcat(xs...), hcat([7, 7], xs...)))
b3(n::Int64) = (xs = [ones(2, n), fill(2.0, 2, n)]; string(vcat(xs...), hcat(xs...)))
b4(n::Int64) = (xs = Vector{Int64}[]; string(n, vcat(xs...), hcat(xs...)))
# arrays that do not fit, in Julia's words
b5(n::Int64) = (xs = [[1, 2], fill(3, n)]; try; string(hcat(xs...)); catch e; sprint(showerror, e); end)
b6(n::Int64) = (xs = Vector[[1, 2], fill(3.0, n)]; try; string(hcat(xs...)); catch e; sprint(showerror, e); end)
b7(n::Int64) = (xs = [ones(2, n), ones(n, 2)]; try; string(hcat(xs...)); catch e; sprint(showerror, e); end)
b8(n::Int64) = (xs = [ones(n, 2), ones(2, n)]; try; string(vcat(xs...)); catch e; sprint(showerror, e); end)
# vectors in a list that could hold a matrix join as vectors, and with a matrix among them as matrices
b9(n::Int64) = (xs = Union{Vector{Int},Matrix{Int}}[[1, n], [3, 4]]; string(vcat(xs...), hcat(xs...), ndims(vcat(xs...))))
b10(n::Int64) = (xs = Union{Vector{Int},Matrix{Int}}[[1, n], [3; 4;;], [5]]; string(vcat(xs...)))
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

@testset "arrays splatted into hcat and vcat join as native Julia joins them" begin
    texts_match(Joins; inputs = 1:3)
end

@testset "a type whose parameter is a Bool only run time knows" begin
    texts_match(Flags; inputs = 1:3)
end

end # module
