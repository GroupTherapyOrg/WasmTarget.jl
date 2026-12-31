# Bumper: a buffer for each task. (Beside what prints any error caught, tasks are more than one module of test/packages/bumper.jl can hold)
module BumperTaskPrograms
using Bumper
# large ones, with a slab of their own, in a loop and in tasks
function e6(n::Int64)
    s = SlabBuffer{4096}(); r = Int[]
    for k in 1:3
        push!(r, @no_escape s begin
            x = @alloc(Int, 512); y = @alloc(Int, 600n); z = @alloc(Int, 100); x .= k; y .= 2k; z .= 1
            inner = @no_escape s begin; w = @alloc(Int, 700); w .= 3; sum(w); end
            sum(x) + sum(y) + sum(z) + inner + 1000length(s.slabs) + 100000length(s.custom_slabs)
        end)
    end
    t = zeros(Int, 3)
    @sync for i in 1:3; @async t[i] = @no_escape begin; x = @alloc(Int, 10i); x .= i; yield(); sum(x); end; end
    string(r, length(s.slabs), length(s.custom_slabs), t)
end
end
