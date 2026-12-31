# Types that are equal and not `===`, their ids, and a type tested against Type{X} as the program runs: against native.
module TypeEqualityTest
using Test, WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))

module Cases
using WasmTarget: wasm_f32x4_splat, wasm_f32x4_sqrt, wasm_f32x4_extract, wasm_f64x2_splat, wasm_f64x2_sqrt, wasm_f64x2_extract
const Split, Whole = Union{Tuple{Int},Tuple{Float64}}, Tuple{Union{Int,Float64}}
const IDS = (objectid(Vector), objectid(Union{S,Nothing} where S), objectid(AbstractArray{<:Real}), objectid(Split))
const TABLE = IdDict{Any,Int}(Vector => 5, (Array{T} where T<:Real) => 6, Whole => 7, Int => 8)
ids(n::Int64)::Int64 = (T = Any[Vector, Union{S,Nothing} where S, AbstractArray{<:Real}, Split, Set][n]; sum(k * (objectid(T) == IDS[k]) for k in 1:4))
found(n::Int64)::Int64 = get(TABLE, Any[Vector, Array{T} where T<:Real, Whole, Int, Set, Split][n], 0)
kept(n::Int64)::Int64 = (T = Any[Union{S,Nothing} where S, Vector, Split][n]; d = IdDict{Any,Int}(); d[T] = n; d[T])
of_type(n::Int64)::Int64 = (x = Any[Split, Whole, Int, Vector, Vector{T} where T<:Any][n]; (x isa Type{Whole}) + 2 * (x isa Type{Split}) + 4 * (x isa Type{Vector}) + 8 * (x isa Type{Int}))
below(n::Int64)::Int64 = Any[Type{Split}, Type{Whole}, Type{Int}, Int][n] <: Any[Type{Whole}, Type{Split}, Type{Float64}, Real][n]
@noinline chosen(::Type{Tuple{Union{Int,Float64}}}) = 1
@noinline chosen(::Type) = 2
called(n::Int64)::Int64 = chosen(Any[Split, Whole, Int][n])
equal(n::Int64)::Int64 = (a = Any[Split, Whole, Int, Vector][n]; b = Any[Whole, Split, Float64, Vector{T} where T][n]; (a == b) + 2 * (a === b))
held(n::Int64)::Int64 = (x = Any[Split, Whole, Int][n]; x isa Type{Whole} ? (y = Base.inferencebarrier(Ref{Type{Whole}}(x)); (y[] === Split) + 2 * (typeof(x) === Union)) : -1)
const Below, AnyOne, PairBelow = Tuple{<:Real}, (Tuple{T} where T), Tuple{Int,<:Real}
covariant(n::Int64)::Int64 = (x = Any[Below, Tuple{Real}, PairBelow, Tuple{Int,Real}, Tuple{Any}, Int][n]; (x isa Type{Tuple{Real}}) + 2 * (x isa Type{Below}) + 4 * (x isa Type{Tuple{Int,Real}}) + 8 * (x isa Type{AnyOne}))
held_below(n::Int64)::Int64 = (x = Any[Below, Tuple{Real}, Int][n]; x isa Type{Below} ? (y = Base.inferencebarrier(Ref{Type{Tuple{Real}}}(x)); (y[] === Below) + 2 * (typeof(y[]) === DataType)) : -1)
@noinline named(::Type{Tuple{Real}}) = 1
@noinline named(::Type{Tuple{Int,Int}}) = 2
@noinline named(::Type) = 3
const NAMED = (Below, Tuple{Real}, Tuple{Int,Int}, Tuple{Int,<:Int}, Int)
by_method(n::Int64)::Int64 = named(Any[Below, Tuple{Real}, Tuple{Int,Int}, Tuple{Int,<:Int}, Int][n])
const One, Exact = Vector{T} where T<:Union{}, Vector{T} where Int<:T<:Int
single(n::Int64)::Int64 = (x = Any[Vector{Union{}}, One, Int][n]; x isa Type{One} ? (y = Base.inferencebarrier(Ref{Type{One}}(x)); (y[] === Vector{Union{}}) + 2 * (typeof(y[]) === UnionAll)) : -1)
bottom(n::Int64)::Int64 = (x = Any[Type{Union{}}, Core.TypeofBottom, One, Int][n]; (x isa Type{Core.TypeofBottom}) + 2 * (x isa Type{Type{Union{}}}) + 4 * (x isa Type{Vector{Union{}}}))
exact(n::Int64)::Int64 = (x = Any[Exact, Vector{Int}, One, Int][n]; (x <: Vector{Int}) + 2 * (Vector{Int} <: x) + 4 * (x == One))
# a type equal to one the program names, held as Any beside a value that is no type
const Single = Tuple{T} where T<:Int
any_equal(n::Int64)::Int64 = (x = Any[Single, Vector, Int, 3, Exact][n]; ((x == Tuple{Int}) === true) + 2 * ((x == Vector{Int}) === true) + 4 * ((x == Single) === true))
@noinline which(::Type{Tuple{Int}}) = 1
@noinline which(::Type{Vector{Int}}) = 2
@noinline which(x) = 3
const HELD = (Single, Vector, Int, 3, Exact, Tuple{Int})
any_method(n::Int64)::Int64 = which(Any[Single, Vector, Int, 3, Exact, Tuple{Int}][n])
any_of_type(n::Int64)::Int64 = (x = Any[Single, Vector, Int, 3, Exact, Tuple{Int}][n]; (x isa Type{Tuple{Int}}) + 2 * (x isa Type{Vector{Int}}))
root(n::Int64)::Int64 = (x = Float32(n) - 2; a = wasm_f32x4_extract(wasm_f32x4_sqrt(wasm_f32x4_splat(x)), 0); b = wasm_f64x2_extract(wasm_f64x2_sqrt(wasm_f64x2_splat(Float64(x))), 1); isnan(a) + 2 * isnan(b) + 4 * (a == b))
end

@testset "$f answers as native Julia" for (f, n) in ((Cases.ids, 5), (Cases.found, 6), (Cases.kept, 3), (Cases.of_type, 5), (Cases.below, 4), (Cases.called, 3), (Cases.equal, 4), (Cases.held, 3), (Cases.covariant, 6), (Cases.held_below, 3), (Cases.exact, 4), (Cases.any_equal, 5), (Cases.root, 3))
    local plain, optimized = WasmTarget.compile(f, (Int64,); optimize = false), WasmTarget.compile(f, (Int64,))
    for r in Main.WTChild.run_cases([Main.WTChild.RunCase("$f($k)", plain, (k,), Main.WTChild.native_answer(f, (k,)); optimized) for k in Int64.(1:n)])
        @test r.ok
        r.ok || @info r.label r.why
    end
end

# Julia 1.12 compiles `x isa Type{X}`, X concrete, and the calls it splits by it, to `x === X` (julia/src/cgutils.cpp:1933 emit_isa), false for
# the other types equal to X where its jl_isa, its interpreter, its method table and Julia 1.14 say true: native is asked by a dynamic call
const DYNAMIC = (Cases.by_method => [Base.invokelatest(Cases.named, x) for x in Cases.NAMED],
    Cases.any_method => [Base.invokelatest(Cases.which, x) for x in Cases.HELD],
    Cases.single => [Base.invokelatest(isa, x, Type{Cases.One}) ? (x === Vector{Union{}}) + 2 * (typeof(x) === UnionAll) : -1 for x in (Vector{Union{}}, Cases.One, Int)],
    Cases.bottom => [sum(k * Base.invokelatest(isa, x, T) for (k, T) in ((1, Type{Core.TypeofBottom}), (2, Type{Type{Union{}}}), (4, Type{Vector{Union{}}}))) for x in (Type{Union{}}, Core.TypeofBottom, Cases.One, Int)],
    Cases.any_of_type => [Base.invokelatest(isa, x, Type{Tuple{Int}}) + 2 * Base.invokelatest(isa, x, Type{Vector{Int}}) for x in Cases.HELD])
@testset "$f answers as native Julia, asked by a dynamic call" for (f, answers) in DYNAMIC
    local plain, optimized = WasmTarget.compile(f, (Int64,); optimize = false), WasmTarget.compile(f, (Int64,))
    for r in Main.WTChild.run_cases([Main.WTChild.RunCase("$f($k)", plain, (Int64(k),), Int64(answer); optimized) for (k, answer) in enumerate(answers)])
        @test r.ok
        r.ok || @info r.label r.why
    end
end

@testset "a generic type's id is Julia's" begin
    local types = Any[getfield(m, n) for m in (Base, Core) for n in names(m; all = true) if isdefined(m, n) && getfield(m, n) isa UnionAll]
    append!(types, Any[Pair{A,B} where {A<:Integer,B<:Vector{A}}, Tuple{Vararg{T}} where T<:Real, (Array{T,N} where N) where T<:Union{Int,Float64}, Type{T} where T])
    @test [T for T in types if WasmTarget.jl_object_id_of_type(T) !== objectid(T)] == Any[]
end
end
