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

# A method of WasmTarget's in place of Base's takes more types than Base's do, and Base has none for these
module Wider
w1(n::Int64) = hasmethod(Base.with_output_color, Tuple{Int64,Symbol,IO}) + 2hasmethod(Base.with_output_color, Tuple{Function,Symbol,IO}) + n
const ANY_ATOMIC = Tuple{Threads.Atomic{Union{Int,Float32}}}
w2(n::Int64) = hasmethod(getindex, ANY_ATOMIC) + 2hasmethod(getindex, Tuple{Threads.Atomic{Int}}) + n
w3(n::Int64) = hasmethod(Base.show_function, Tuple{IO,typeof(sin),Bool,Any}) + n
end
# one the program adds for WebAssembly alone is there
function only_there end
W.@wasm_overlay only_there(x::Int64) = x + 1
asks_there(n::Int64) = Int64(hasmethod(only_there, Tuple{Int64})) + 2Int64(hasmethod(only_there, Tuple{String})) + n

module Documented
macro documented(ex)
    return esc(:(Core.@__doc__ $ex))
end
d1(n::Int64) = (s = 0; for i in 1:n; @documented(h(x) = x * i); s += h(n); end; s)
d2(n::Int64) = (if n > 1; @documented(h(x::A) where {A} = x + n); Float64(h(2)); else; 0.5; end)
end

@testset "hasmethod of types known when compiled" begin
    programs_match(Asked)
    programs_match(Wider)
    @test only(Main.WTChild.run_cases([Main.WTChild.RunCase("asks_there", W.compile(asks_there, (Int64,)), (3,), Main.WTChild.native_answer(identity, (4,)))])).ok
end

# GPU kernels are made so: the code of a call is written by a generator, which refuses what it cannot write
@generated picked(::Val{N}) where {N} = N < 3 ? :(N) : error("`picked` has $N, and the most is 2")
picks_two(n::Int64) = picked(Val(2)) + n
picks_five(n::Int64) = picked(Val(5)) + n

@testset "a generator's own error is in the refusal" begin
    @test !isempty(W.compile(picks_two, (Int64,)))
    local said = try; W.compile(picks_five, (Int64,)); ""; catch e; sprint(showerror, e); end
    @test occursin("The generated function `picked` raised an error as its code was made:\n  `picked` has 5, and the most is 2", said)
end

@testset "a documented function inside another" begin
    # (the hint is still there in what Julia's optimizer leaves)
    @test any(s -> Meta.isexpr(s, :meta), only(code_typed(Documented.d1, (Int64,)))[1].code)
    programs_match(Documented)
end

end # module
