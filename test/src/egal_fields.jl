# `===` and the default `==` of immutable values, by the type of each field a value can hold: against native, on values the compiler
# cannot know, equal ones made apart from each other.
module EgalFieldsTest
using Test, WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))

module Cases
struct One{T}; x::T; end
struct Mixed{T}; a::Int8; x::T; s::DataType; y::T; end
# the same number gives equal values made apart
of(::Type{T}, n::Int64) where {T<:Union{Integer,AbstractFloat}} = T(n)
of(::Type{Bool}, n::Int64) = isodd(n)
of(::Type{Char}, n::Int64) = Char(64 + n)
of(::Type{String}, n::Int64) = string("text ", n)
of(::Type{Symbol}, n::Int64) = Symbol("name", n)
of(::Type{Tuple{Int128,Bool}}, n::Int64) = (Int128(n) << 90, isodd(n))
of(::Type{Union{Nothing,Int64}}, n::Int64) = n > 2 ? nothing : n
of(::Type{Union{Int128,Float64}}, n::Int64) = n > 2 ? Int128(n) : Float64(n)
high(x::Union{Int128,UInt128}) = x << 100                    # equal in the low half alone
high(x) = x
function answers(::Type{T}, n::Int64, m::Int64)::Int64 where {T}
    local x, y = of(T, n), of(T, m)
    local h = 0
    for same in (One{T}(x) === One{T}(y), One{T}(x) == One{T}(y), (x,) === (y,), (x, 1) === (y, 1), (n, x) === (m, y), Mixed{T}(1, x, Int, x) === Mixed{T}(1, y, Int, y),
            Mixed{T}(1, x, Int, x) === Mixed{T}(1, x, Int, y), Mixed{T}(1, x, Int, y) === Mixed{T}(1, y, Bool, y), One{T}(high(x)) === One{T}(high(y)), Some{T}(x) === Some{T}(y))
        h = 2h + same
    end
    return h
end
ranges(n::Int64, m::Int64)::Int64 = ((Int128(n):Int128(9)) === (Int128(m):Int128(9))) + 2 * (Complex(Int128(n), Int128(1)) === Complex(Int128(m), Int128(1))) +
    4 * (Rational{Int128}(n, 7) === Rational{Int128}(m, 7)) + 8 * ((UInt128(n) => 1) === (UInt128(m) => 1))
end

const TYPES = (Int8, UInt8, Int16, UInt16, Int32, UInt32, Int64, UInt64, Int128, UInt128, Float16, Float32, Float64, Bool, Char, String, Symbol,
    Tuple{Int128,Bool}, Union{Nothing,Int64}, Union{Int128,Float64})

@testset "immutable values are egal by their fields" begin
    for (label, f) in Any[[("$T", @eval Cases (n::Int64, m::Int64) -> answers($T, n, m)) for T in TYPES]; ("ranges and numbers of Int128", Cases.ranges)]
        local arguments = [(n, m) for n in Int64.(1:4), m in Int64.(1:4)]
        Base.invokelatest() do
            local plain, optimized = WasmTarget.compile(f, (Int64, Int64); optimize = false), WasmTarget.compile(f, (Int64, Int64))
            for (k, r) in enumerate(Main.WTChild.run_cases([Main.WTChild.RunCase("$label $at", plain, at, Main.WTChild.native_answer(f, at); optimized) for at in vec(arguments)]))
                @test r.ok
                r.ok || @info r.label r.why
            end
        end
    end
end
end
