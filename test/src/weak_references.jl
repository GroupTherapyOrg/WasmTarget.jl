# A WeakRef's object, read and written however Julia lets a program name the field: of a constant made before the module was compiled, of
# a value that may be an object of another type, and by a name only run time knows. Each answer is native Julia's.
module WeakReferencesTest
using Test, WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))

module Weak
const OBJ = [10, 20, 30]
const HELD = WeakRef(OBJ)
const TABLE = WeakKeyDict(OBJ => 7)
mutable struct Holder; value::Any; end
@noinline either(n::Int64, obj::Vector{Int64}) = isodd(n) ? WeakRef(obj) : Holder(obj)
w1(n::Int64)::Int64 = (v = HELD.value; v === nothing ? -1 : length(v::Vector{Int64}) + n)
w2(n::Int64)::Int64 = (obj = [n]; Int64(getfield(either(n, obj), :value) === obj))
w3(n::Int64)::Int64 = (obj = [n]; o = [n, n]; r = either(n, obj); r.value = o; Int64(r.value === o) + length(obj))
w4(n::Int64)::Int64 = (obj = [n]; v = Any[WeakRef(obj), Holder(obj), 1 => 2, "a", 5.0, 'c']; r = try; getfield(v[n], :value); catch e; e isa FieldError; end; r === obj ? 1 : r === true ? 2 : 3)
w5(n::Int64)::Int64 = (obj = [n]; w = WeakRef(obj); r = try; getfield(w, isodd(n) ? :value : :bad); catch e; e isa FieldError; end; r === obj ? 1 : r === true ? 2 : 3)
w6(n::Int64)::Int64 = (o = [n]; first = HELD.value === OBJ; HELD.value = o; r = first && HELD.value === o; HELD.value = OBJ; Int64(r))
w7(n::Int64)::Int64 = (w = WeakRef([n]); try; getfield(w, :bad); 1; catch e; e isa FieldError ? 2 : 3; end)
w8(n::Int64)::Int64 = Int64(HELD == WeakRef(OBJ)) + 2 * Int64(hash(HELD) == hash(OBJ)) + 4 * Int64(repr(HELD) == "WeakRef([10, 20, 30])")
w9(n::Int64)::Int64 = get(TABLE, OBJ, -1) + n
end

# a number's box has a field of the module's own, which Julia knows no name of
module Numbers
struct R1 <: Real; value::Int64; end
struct R2 <: Real; value::Float64; end
const REALS = Real[R1(7), R2(1.5), 5.0, 3, 0x01, Int128(4)]
kind(e) = e isa FieldError ? 3 : e isa ErrorException ? 4 : 5
n1(n::Int64)::Int64 = try; (n * 1.5).value; 1; catch e; kind(e); end
n2(n::Int64)::Int64 = try; x = REALS[n].value; x isa Int64 ? x : 2; catch e; kind(e); end
n3(n::Int64)::Int64 = try; x = getfield(REALS[n], :value); x isa Int64 ? x : 2; catch e; kind(e); end
n4(n::Int64)::Int64 = try; getfield(REALS[n], :lo); 1; catch e; kind(e); end
n5(n::Int64)::Int64 = try; setfield!(REALS[n], :value, 1); 1; catch e; kind(e); end
end

@testset "a weak reference's object, and a field no number has, as native Julia" begin
    programs_match(Weak; inputs = 1:6)
    programs_match(Numbers; inputs = 1:6)
end
end # module
