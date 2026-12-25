# Julia's tasks, channels, locks, timers and waits (src/julia/runtime/task.jl, src/julia/runtime/jl_uv.jl), Base's own
# scheduler compiled, each task on a stack of its own the host switches (src/js/julia_host.mjs).
module TasksTest
using Test, WasmTarget
const W = WasmTarget

include(joinpath(@__DIR__, "..", "programs.jl"))

# tasks, channels and threads' loops answer as native Julia
module Tasks
t1(n::Int64) = (t = Task(() -> n + 1); schedule(t); fetch(t)::Int64)
t2(n::Int64) = (c = Channel{Int64}(2); t = @async (for i in 1:n; put!(c, i); end; close(c)); s = 0; for v in c; s += v; end; s)
t3(n::Int64) = (s = Ref(0); @sync for i in 1:n; @async (yield(); s[] += i); end; s[])
t4(n::Int64) = (t = @async error("boom"); try; wait(t); 0; catch e; e isa TaskFailedException ? 1 : 2; end)
t5(n::Int64) = (a = zeros(Int64, n + 3); Threads.@threads for i in eachindex(a); a[i] = i; end; sum(a))
t6(n::Int64) = (t = Threads.@spawn n * 2; fetch(t)::Int64)
end

# timers and waits
module Waits
t1(n::Int64) = (sleep(0.02n); n)
t2(n::Int64) = (c = Channel{Int}(8); @sync for k in (3, 1, 2); @async (sleep(0.03k); put!(c, k)); end; r = 0; for _ in 1:3; r = 10r + take!(c); end; r + n)
t3(n::Int64) = (k = Ref(0); tm = Timer(t -> (k[] += 1; k[] == n + 1 && close(t)), 0.01; interval = 0.01); while isopen(tm); sleep(0.005); end; k[])
t4(n::Int64) = (x = Ref(0); @async (sleep(0.03); x[] = n); r = timedwait(() -> x[] > 0, 2.0; pollint = 0.01); q = timedwait(() -> false, 0.05; pollint = 0.01); r === :ok && q === :timed_out ? x[] : -1)
t5(n::Int64) = (e = Base.Event(); s = Ref(0); a = @async (wait(e); s[] += n); b = @async (wait(e); s[] += 10n); @async (sleep(0.01); notify(e)); wait(a); wait(b); s[])
t6(n::Int64) = (c = Threads.Condition(); v = Ref(0); t = @async (lock(c); try; while v[] < n; wait(c); end; v[]; finally; unlock(c); end); for _ in 1:n; yield(); lock(c); v[] += 1; notify(c); unlock(c); end; fetch(t)::Int)
t7(n::Int64) = (t0 = time_ns(); tm = Timer(0.05); wait(tm); dt = (time_ns() - t0) / 1e6; 45 < dt < 400 ? n : -1)
t8(n::Int64) = (t = Timer(0.01); close(t); try; wait(t); 0; catch e; e isa EOFError ? n : -1; end)
end

# tasks take the scope they were made in, and one task's scope does not reach another
module Scopes
using Base.ScopedValues
const SV = ScopedValue(1)
t1(n::Int64) = with(SV => n) do; fetch(@async SV[] + 100) end + 10SV[]
t2(n::Int64) = (t = with(() -> Task(() -> SV[]), SV => n); schedule(t); fetch(t) + 10SV[])
t3(n::Int64) = (c = Channel{Int}(0); t = @async with(() -> (put!(c, SV[]); yield(); put!(c, SV[])), SV => n); a = take!(c); m = SV[]; b = take!(c); 100a + 10b + m)
end

@testset "tasks, channels and threads' loops answer as native Julia" begin
    programs_match(Tasks; inputs = 1:4)
end

@testset "timers and waits answer as native Julia" begin
    programs_match(Waits; inputs = 1:4)
end

@testset "a task takes the scope it was made in" begin
    programs_match(Scopes)
end

# native Julia waits forever for a channel nothing puts to: the host sees that no task can run, and the call fails, saying so
stuck(n::Int64)::Int64 = take!(Channel{Int64}(n))
@testset "a deadlock is reported" begin
    local r = only(Main.WTChild.run_cases([Main.WTChild.RunCase("deadlock", W.compile(stuck, (Int64,)), (Int64(1),), Int64(0))]))
    @test !r.ok && occursin("deadlock", r.why)
end

end # module
