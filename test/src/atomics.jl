# Atomic fields, atomic memory, locks and Threads.Atomic: a module runs one thread, so each access is a plain one, its
# orders checked as Julia checks them (src/julia/wasm_interpreter.jl).
module AtomicsTest
using Test, WasmTarget
const W = WasmTarget

include(joinpath(@__DIR__, "..", "programs.jl"))

# atomic operations answer as native Julia, their errors included
module Atomics
enc(x::Tuple) = (s = 0.0; for y in x; s = 7s + enc(y); end; s); enc(x) = Float64(x)::Float64
mutable struct AT; @atomic n::Int; @atomic s::Any; m::Int; const k::Int; @atomic u::Union{Nothing,Int}; AT(n) = (x = new(n, "a", n, 7, nothing); x); end
mutable struct Un; r::Vector{Int}; Un() = new(); end
a1(n::Int64) = enc((x = AT(n); o = @atomicswap x.n = n + 5; o * 100 + (@atomic x.n)))
a2(n::Int64) = enc((x = AT(n); r = @atomicreplace x.n n => 9; q = @atomicreplace x.n n => 11; (r.old, r.success, q.old, q.success, (@atomic x.n))))
a3(n::Int64) = enc((x = Un(); a = Base.setfieldonce!(x, :r, [n]); b = Base.setfieldonce!(x, :r, [n, n]); (a, b, length(x.r))))
a4(n::Int64) = enc((x = AT(n); r = @atomic x.n += 4; p = Base.modifyfield!(x, :n, max, 100, :acquire_release); (r, p.first, p.second)))
a5(n::Int64) = enc((x = AT(n); o = swapfield!(x, :m, 8); (o, x.m)))
a6(n::Int64) = enc((x = AT(n); try; swapfield!(x, :m, 8, :monotonic); 0; catch e; e isa ConcurrencyViolationError ? length(sprint(showerror, e)) : -1; end))
a7(n::Int64) = enc((x = AT(n); try; swapfield!(x, :k, 8); 0; catch e; e isa ErrorException ? length(e.msg) : -1; end))
a8(n::Int64) = enc((x = AT(n); o = @atomicswap x.s = n; o isa String ? (length(o), (@atomic x.s) === n) : (0, false)))
a9(n::Int64) = enc((x = AT(n); a = @atomicreplace x.u nothing => n; b = @atomicreplace x.u nothing => 4; (a.old === nothing, a.success, b.old === n, b.success)))
b1(n::Int64) = enc((m = Base.AtomicMemory{Int}(undef, 3); @atomic m[1] = n; @atomic m[2] = 1; o = @atomicswap m[1] = 50; r = @atomic m[2] += 6; q = @atomicreplace m[2] 7 => 8; (o, (@atomic m[1]), r, q.success, (@atomic m[2]))))
b2(n::Int64) = enc((m = Base.AtomicMemory{Vector{Int}}(undef, 2); a = @atomiconce m[1] = [n]; b = @atomiconce m[1] = [n, n]; (a, b, length(@atomic m[1]))))
b3(n::Int64) = enc((m = Memory{Int}(undef, 2); m[1] = n; r = Core.memoryref(m, 1); o = Core.memoryrefswap!(r, 3, :not_atomic, true); (o, m[1])))
b4(n::Int64) = enc((x = Threads.Atomic{Int}(n); a = Threads.atomic_add!(x, 4); b = Threads.atomic_cas!(x, n + 4, 1); (a, b, x[])))
b5(n::Int64) = enc((l = Threads.SpinLock(); a = trylock(l); b = trylock(l); unlock(l); (a, b, trylock(l))))
b6(n::Int64) = enc((l = ReentrantLock(); lock(l) do; n + 1; end))
b7(n::Int64) = enc((x = Threads.Atomic{Float64}(n + 0.5); a = Threads.atomic_add!(x, 1.0); b = Threads.atomic_max!(x, 2.0); c = Threads.atomic_xchg!(x, 9.0); (a, b, c, x[])))
b8(n::Int64) = enc((x = Threads.Atomic{UInt8}(n); a = Threads.atomic_sub!(x, 0x04); b = Threads.atomic_min!(x, 0x10); Threads.atomic_nand!(x, 0x07); Threads.atomic_xor!(x, 0x55); (a, b, x[])))
b9(n::Int64) = enc((m = Memory{Int}(undef, 2); m[1] = n; try; Core.memoryrefget(Core.memoryref(m, 1), :monotonic, true); catch e; e isa ConcurrencyViolationError ? -length(e.msg) : 1; end))
c1(n::Int64) = enc((m = Base.AtomicMemory{Int}(undef, 2); try; @inbounds Core.memoryrefset!(Core.memoryref(m, 1), n, :not_atomic, true); catch e; e isa ConcurrencyViolationError ? -length(e.msg) : 1; end))
c2(n::Int64) = enc((m = Base.AtomicMemory{Any}(undef, 2); @atomic m[1] = "ab"; @atomic m[2] = n; r = @atomicreplace m[2] n => "xyz"; (length((@atomic m[1])::String), r.success, length((@atomic m[2])::String))))
mutable struct AW; @atomic w::Int128; @atomic u::Union{Nothing,Int}; @atomic s::String; @atomic p::Tuple{Int,Int}; @atomic f::Float32; m::Int; @atomic a::Any; @atomic b::Int8; end
aw(n) = AW(n, n, "a", (n, 1), n, n, n, n % Int8)
step(a, b) = (a[1] + b, a[2] * 2)
or_zero(a, b) = a === nothing ? b : a + b
c3(n::Int64) = enc((x = AT(n); a = @atomic :release x.n += 1; b = @atomic :acquire x.n += 2; c = @atomic :monotonic x.n -= 5; d = @atomic :acquire_release x.n max 3; (a, b, c, last(d), (@atomic x.n))))
c4(n::Int64) = enc((x = aw(n); a = @atomic x.w += 1; b = @atomic x.u or_zero 4; c = @atomic x.s *= "bc"; d = @atomic x.p step 3; (a, last(b), length(c), last(d)...)))
c5(n::Int64) = enc((x = aw(n); a = @atomic :release x.f += 1.5f0; p = Core.modifyfield!(x, :m, +, 7); b = @atomic x.a = "z"; c = @atomic :release x.b += Int8(3); (a, p.first, p.second, x.m, length(b), c)))
c6(n::Int64) = enc((x = AT(n); try; @atomic x.n += 1.5; 0; catch e; e isa TypeError ? 1 : -1; end))
c7(n::Int64) = enc((x = AT(n); try; Core.modifyfield!(x, :n, +, 1, :unordered); 0; catch e; e isa ConcurrencyViolationError ? length(sprint(showerror, e)) : -1; end))
c8(n::Int64) = enc((x = AT(n); try; Core.modifyfield!(x, :k, +, 1); 0; catch e; e isa ErrorException ? length(e.msg) : -1; end))
c9(n::Int64) = enc((x = AT(n); try; Core.modifyfield!(x, :n, +, 1); 0; catch e; e isa ConcurrencyViolationError ? length(sprint(showerror, e)) : -1; end))
c0(n::Int64) = enc((x = Threads.Atomic{Int}(n); Threads.atomic_fence(); x[] = n + 1; Threads.atomic_fence(); x[]))
mutable struct Plain; n::Int; end
d2(n::Int64) = enc((try; @atomic Plain(n).n; 0; catch e; e isa ConcurrencyViolationError ? length(e.msg) : -1; end, try; @atomic :release AT(n).n; 0; catch e; e isa ConcurrencyViolationError ? length(e.msg) : -1; end))
d3(n::Int64) = enc((try; getfield(AT(n), :n, :not_atomic); catch e; e isa ConcurrencyViolationError ? -length(e.msg) : 0; end, getfield(AT(n), :n, :sequentially_consistent, false), getfield(Plain(n), 1, :not_atomic, true)))
d4(n::Int64) = enc((o = (:acquire, :release, :not_atomic)[n]; try; getfield(AT(n), :n, o); catch e; e isa ConcurrencyViolationError ? -length(e.msg) : 0; end))
d5(n::Int64) = enc((r = Any[AT(n), Plain(n)][mod1(n, 2)]; try; getfield(r, :n, :monotonic)::Int; catch e; e isa ConcurrencyViolationError ? -length(e.msg) : 0; end))
# a pointer read or written in an order that is none of a read's or a write's
bad(f::F) where {F} = try; f(); catch e; e isa ConcurrencyViolationError ? -length(e.msg) : -1; end
e1(n::Int64) = enc((v = [n + 0.5]; GC.@preserve(v, bad(() -> unsafe_load(pointer(v), :release)))))
e2(n::Int64) = enc((v = [n]; GC.@preserve(v, (bad(() -> (unsafe_store!(pointer(v), 2, :acquire); 1)), v[1]))))
e3(n::Int64) = enc((v = [n % UInt8]; GC.@preserve(v, (bad(() -> unsafe_load(pointer(v), :acquire_release)), bad(() -> unsafe_load(pointer(v), :acquire))))))
e4(n::Int64) = enc((v = [n + 0.5]; GC.@preserve(v, (bad(() -> unsafe_swap!(pointer(v), 2.0, :unordered)), bad(() -> unsafe_swap!(pointer(v), 2.0, :monotonic)), v[1]))))
d1(n::Int64) = enc((x = AT(n); k = n + 1; r = @atomic :release x.n ((a, b) -> a * k + b) 3; (first(r), last(r))))
end

@testset "atomic operations answer as native Julia, their errors included" begin
    programs_match(Atomics)
end

end # module
