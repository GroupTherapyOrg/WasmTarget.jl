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
# in a memory order, and by the exchanges of a field
o1(n::Int64)::Int64 = (x = [n]; w = WeakRef(x); Int64(getfield(w, :value) === x))
o2(n::Int64)::Int64 = (x = [n]; w = WeakRef(x); Int64(getfield(w, :value, :not_atomic, false) === x) + 2 * Int64(getfield(w, 1, false) === x))
o3(n::Int64)::Int64 = (x = [n]; w = WeakRef(x); k = n > 0 ? :value : :bad; Int64(getfield(w, k, :not_atomic) === x))
o4(n::Int64)::Int64 = (w = WeakRef([n]); try; isodd(n) ? getfield(w, :value, :monotonic) : setfield!(w, :value, [n + 1], :monotonic); 1; catch e; e isa ConcurrencyViolationError ? 0 : -1; end)
o5(n::Int64)::Int64 = (a = [n]; b = [n + 1]; w = WeakRef(a); r = replacefield!(w, :value, a, b); Int64(r.success) + 2 * Int64(r.old === a) + 4 * Int64(w.value === b))
o6(n::Int64)::Int64 = (a = [n]; b = [n + 1]; w = WeakRef(a); r = swapfield!(w, :value, b); Int64(r === a) + 2 * Int64(w.value === b))
o7(n::Int64)::Int64 = (a = [n]; b = [n + 1]; w = WeakRef(a); r = modifyfield!(w, :value, (x, y) -> y, b); Int64(r[1] === a) + 2 * Int64(r[2] === b) + 4 * Int64(w.value === b))
o8(n::Int64)::Int64 = (x = [n]; w = WeakRef(nothing); setfield!(w, :value, x, :not_atomic); Int64(w.value === x))
end

# read with a check that only run time knows
module Checked
p1(n::Int64)::Int64 = (o = [n]; w = WeakRef(o); (getfield(w, :value, n > 2) === o) + 2 * (getfield(w, :value, :not_atomic, n > 2) === o) + 4 * (getfield(w, 1, n > 2) === o))
end
# a class may hold fields of the module's own, which Julia knows no name or position of
module Fields
struct R1 <: Real; value::Int64; end
struct R2 <: Real; value::Float64; end
const REALS = Real[R1(7), R2(1.5), 5.0, 3, 0x01, Int128(4)]
kind(e) = e isa FieldError ? 3 : e isa ErrorException ? 4 : e isa BoundsError ? 6 : 5
n1(n::Int64)::Int64 = try; (n * 1.5).value; 1; catch e; kind(e); end
n2(n::Int64)::Int64 = try; x = REALS[n].value; x isa Int64 ? x : 2; catch e; kind(e); end
n3(n::Int64)::Int64 = try; x = getfield(REALS[n], :value); x isa Int64 ? x : 2; catch e; kind(e); end
n4(n::Int64)::Int64 = try; getfield(REALS[n], :lo); 1; catch e; kind(e); end
n5(n::Int64)::Int64 = try; setfield!(REALS[n], :value, 1); 1; catch e; kind(e); end
m1(n::Int64)::Int64 = try; Memory{Int64}(undef, n).data; 1; catch e; kind(e); end
m2(n::Int64)::Int64 = try; Core.svec(1, n).data; 1; catch e; kind(e); end
m3(n::Int64)::Int64 = try; (isodd(n) ? :a : :b).hash; 1; catch e; kind(e); end
m4(n::Int64)::Int64 = try; string(n)._data; 1; catch e; kind(e); end
m5(n::Int64)::Int64 = try; getfield((n, n + 1), Symbol("1")); 1; catch e; kind(e); end
# a position past a value's fields, or before them, of a number, a string, a pair, and a type that may be one of two
z1(n::Int64)::Int64 = try; getfield(n * 1.5, 0); 1; catch e; kind(e); end
z2(n::Int64)::Int64 = try; getfield(string(n), 0); 1; catch e; kind(e); end
z3(n::Int64)::Int64 = try; getfield(n => 1, 0); 1; catch e; kind(e); end
z4(n::Int64)::Int64 = try; getfield(isodd(n) ? Int : String, 40); 1; catch e; kind(e); end
z5(n::Int64)::Int64 = try; (isodd(n) ? Int : String).nope; 1; catch e; kind(e); end
z6(n::Int64)::Int64 = length(string((isodd(n) ? Int : String).name.name))
end

@testset "a weak reference's object, and a field no value has, as native Julia" begin
    programs_match(Weak; inputs = 1:6)
    programs_match(Checked; inputs = 1:4)
    programs_match(Fields; inputs = 1:6)
end
end # module
