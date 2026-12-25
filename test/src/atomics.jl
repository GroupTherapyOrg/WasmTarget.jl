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
end

@testset "atomic operations answer as native Julia, their errors included" begin
    programs_match(Atomics)
end

end # module
