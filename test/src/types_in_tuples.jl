# Type values held in tuples whose own type says only that they are types, (Int, 1) a Tuple{DataType,Int}, and tuples in tuples of any
# depth (src/julia/type_flow.jl flow_fill!, flow_widened!). Against native Julia.
module TypesInTuplesTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Held
const TS = Any[Int64, Float64, String]
const VS = Any[1, 2.5, "a"]
const VT = Type[Int64, Float64, String, Bool, UInt8, Int32, Float32]
mk(::Type{T}, n) where {T} = string("made ", T, " ", n, " ", eltype(Vector{T}(undef, 0)))
@noinline hide(x) = Ref{Any}(x)
r1(n::Int64) = (r = hide((TS[n], VS[n])); t = r[]; mk(t[1], n))
function r2(n::Int64)
    T, v = hide((TS[n], VS[n]))[]
    return string(mk(T, n), v)
end
function r3(n::Int64)
    T, v = (() -> (VT[n], VS[n]))()
    return mk(T, n)
end
function r4(n::Int64)
    f = Any[() -> (VT[n], VS[n]), () -> (VT[n + 1], n)][1]
    T, v = f()
    S, w = (VT[n + 2], v)
    return string(mk(T, n), mk(S, n), w)
end
r5(n::Int64) = (ps = Any[(VT[i], VS[mod1(i, 3)]) for i in 1:n+2]; join([mk(p[1], n) for p in ps], ","))
pick(t::Tuple{DataType,Int64}) = mk(t[1], t[2])
pick(t::Tuple) = string("other ", mk(t[1], 0))
r6(n::Int64) = pick(hide((VT[n], VS[n]))[])
gathered(ts...) = mk(ts[1], length(ts))
r7(n::Int64) = gathered(VT[n], VS[n], VS[1])
end

module Deep
using ..Held: mk, hide, TS, VS, VT
d1(n::Int64) = (t = hide((VS[n], (VS[1], (VS[2], (VT[n], VS[n])))))[]; string(mk(t[2][2][2][1], n), t[2][2][2][2]))
function d2(n::Int64)
    t = hide((VT[n], VS[n]))[]
    for i in 1:n
        t = hide((VT[i], t))[]
    end
    return string(mk(t[1], n), mk(t[2][1], n))
end
d4(n::Int64) = (a = Any[]; push!(a, (1, a)); push!(a, (VT[n], a[1])); string(mk(a[2][1], n), a[2][2][1], length(a[1][2])))
end

# Types that pass through a tuple Julia's optimizer removes: the type flow never sees that tuple made, and what it saw in others of its type
# (an InexactError's arguments, a Tuple{DataType,Int64}) is no answer for it (flow_answers)
module Unseen
using ..Held: hide
const MANY = Any[1, 2.5, "a", true, 0x01, Int32(1), 2f0, 'c', Int8(1), Int16(1), 0x0001, 0x00000001, 0x0000000000000001, :s, nothing, ErrorException("b"), KeyError(1), ArgumentError("x")]
s1(n::Int64) = string([typeof(x) for x in MANY[n:n+1]])
pairs_of(xs) = [(typeof(x), i) for (i, x) in enumerate(xs)]
s2(n::Int64) = string([p[1] for p in pairs_of(MANY[n:n+2])])
s3(n::Int64) = (t = iterate(typeof(x) for x in MANY[n:n+2]); string(t[1], t[2]))
s4(n::Int64) = string(Any[(typeof(MANY[n]), n)][1][1], Any[(Int32, n)][1][1])
end

# a global no code gives a value raises where it is read
module Undefined
u1(n::Int64) = n > 5 ? string(nobody_defines_this) : string(n)
u2(n::Int64) = try string(nobody_defines_this) catch e; string(e isa UndefVarError, " ", (e::UndefVarError).var) end
end

@testset "type values held in tuples, as native Julia" begin
    texts_match(Held)
end
@testset "types through a tuple the optimizer removes, as native Julia" begin
    texts_match(Unseen)
end
@testset "a global no code defines, as native Julia" begin
    texts_match(Undefined)
end
@testset "tuples in tuples, as native Julia" begin
    texts_match(Deep)
end

end # module
