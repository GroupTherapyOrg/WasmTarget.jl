# A variable a closure captures and the program sets again is a Core.Box, whose type Julia's inference gives up; the type flow finds
# it, so what follows from it is typed: an index, a splat (src/julia/type_flow.jl, apply_iterate.jl apply_listed).
module CapturedVariablesTest
using Test, WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Texts
function x1(n)
    s = 0; a = ones(2, 2, n)
    for I in CartesianIndices((n,))
        idxs = I.I
        any(d -> idxs[d] == 3, 1:1) && continue
        s += length(view(a, 1:2, 1:2, idxs...))
    end
    string(s)
end
function x2(n)
    s = 0; idxs = (0,)
    for i in 1:n
        idxs = (i,)
        any(d -> idxs[d] == 3, 1:1) && continue
        s += max(1, idxs...)
    end
    string(s)
end
function x3(n)
    s = 0; idxs = (0,)
    for i in 1:n
        idxs = (i,)
        any(d -> idxs[d] == 3, 1:1) && continue
        s += idxs[1]
    end
    string(s)
end
function x4(n)
    s = 0; idxs = (0,)
    a = ones(2, 2, n)
    for i in 1:n
        idxs = (i,)
        any(d -> idxs[d] == 3, 1:1) && continue
        v = view(a, 1:2, 1:2, idxs...); s += length(v)
    end
    string(s)
end
function x5(n)
    axs = (1:2, 1:2, 1:n); a = ones(2, 2, n); s = 0
    tailinds = Base.tail(Base.tail(axs))
    lastidxs = first(CartesianIndices(tailinds)).I
    for I in CartesianIndices(tailinds)
        idxs = I.I
        if n > 100
            for i in 1:1
                all(d -> idxs[d] == first(tailinds[d]), 1:i-1) && @goto skip
            end
        end
        slice = view(a, axs[1], axs[2], idxs...)
        s += length(slice) + (idxs == lastidxs)
        @label skip
        lastidxs = idxs
    end
    string(s)
end
end

@testset "a program of captured variables answers as native Julia" begin
    texts_match(Texts; inputs = (2, 4))
end

end # module
