# Dynamic scopes (Base.ScopedValues): the running task holds the scope, a region's enter stores its own there, and its
# leave, a catch and the host's return put back the one before it (src/julia/runtime/task.jl jl_enter_scope).
module ScopedValuesTest
using Test, WasmTarget
const W = WasmTarget

include(joinpath(@__DIR__, "..", "programs.jl"))

# dynamic scopes: ScopedValues read in and after regions, left by return, break and error, and seen by tasks
module Regions
using Base.ScopedValues
enc(x::Tuple) = (s = 0.0; for y in x; s = 7s + enc(y); end; s); enc(x) = Float64(x)::Float64
const SV = ScopedValue(1); const SF = ScopedValue(2.5); const SS = ScopedValue{String}()
a1(n::Int64) = enc(with(() -> SV[], SV => n) + 10SV[])
a2(n::Int64) = enc(with(SV => n, SF => 0.5n) do; SV[] + SF[] + with(() -> 100SV[] + SF[], SV => 7); end + SF[])
a3(n::Int64) = enc((s = 0; try; with(() -> (n > 1 && error("x"); SV[]), SV => 5); catch; s += 100; end; s + SV[]))
a4(n::Int64) = enc((s = 0; for i in 1:5; @with SV => i begin; i > n && break; s += SV[]; end; end; 10s + SV[]))
@noinline leave_early(n) = @with SV => n + 40 begin; n == 2 && return SV[]; SV[] + 1; end
a5(n::Int64) = enc(leave_early(n) + 1000SV[])
a6(n::Int64) = enc(with(SV => n) do; try; with(() -> error("y"), SV => 99); catch; SV[]; end; end)
a7(n::Int64) = enc(Base.ScopedValues.get(SS) === nothing ? with(() -> length(SS[]) + n, SS => "abc") : -1)
a8(n::Int64) = enc(try; SS[]; 1; catch e; e isa KeyError ? 2n : 3; end)
a9(n::Int64) = enc((t = 0; for i in 1:n; t += try; @with SV => i begin; isodd(i) ? throw(DivideError()) : SV[]; end; catch; -SV[]; end; end; t + 10SV[]))
end

@testset "scoped values answer as native Julia" begin
    programs_match(Regions)
end

end # module
