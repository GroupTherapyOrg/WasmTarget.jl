# An object another function reads keeps its stores where the optimizer finds a use of it dead (src/julia/wasm_interpreter.jl
# sroa_mutables!). The answers are written out: native Julia 1.12.7 answers -1 and -100 where the program says 5 and 7.
module SroaDeadLinkTest
using Test, WasmTarget
const W = WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))

mutable struct Name; x::String; Name() = new(); end
struct Holder; b::Name; end
@noinline read_it(h::Holder) = isdefined(h.b, :x) ? length(h.b.x) : -1
@noinline function kept(n::Int64)
    local b = Name(); b.x = "hello"
    local r = read_it(Holder(b))
    local x = n > 0 ? (isdefined(b, :x) ? b.x : throw(UndefVarError(:s))) : 0.5
    return x isa Float64 ? r : r + 100
end
@noinline bump!(f) = f()
function boxed(n::Int64)
    s = 5
    g = () -> (s += 1)
    bump!(g); bump!(g)
    local x = n > 0 ? s : 0.5
    return x isa Float64 ? Int64(bump!(g)) - 1 : 2
end

@testset "a store another function reads is kept" begin
    for (f, x, answer) in ((kept, 0, 5), (kept, 1, 105), (boxed, 0, 7), (boxed, 1, 2))
        for optimize in (false, true)
            local bytes = W.compile(f, (Int64,); optimize)
            local r = only(Main.WTChild.run_cases([Main.WTChild.RunCase("$f($x)", bytes, (Int64(x),), Main.WTChild.native_answer(identity, (Int64(answer),)))]))
            @test r.ok || (@info r.label r.why; false)
        end
    end
end
end # module
