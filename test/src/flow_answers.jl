# The answers a program's type flow gives its second inference (src/julia/wasm_interpreter.jl note_answer!), a type's field found by a
# name only run time knows, and what a call that only throws is given. Against native Julia.
module FlowAnswersTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

# a call answered by what another call like it returned: the first is made known by the value its caller gives, so the flow never sees it
module Answers
struct Held; x::Any; end
first_of(b) = b.x[1]
const AS = Any["x", ("p", "q"), ["r"], [:s]]
z1(n::Int64) = (a = first_of(Held((n, n + 1))); s = AS[n + 1][1]; string(a + 1, s))
z2(n::Int64) = (a = first_of(Held((n, n + 1))); s = AS[n + 1][1]; string(a isa String ? "string" : "int", s isa String ? s : "no"))
z3(n::Int64) = (t = (n, 2.5); g = i -> t[i]; a = g(1); s = AS[n + 1][1]; string(a, s))
end

# a type's field found by a name only run time knows, and a call that can only throw
module Names
struct P1; a::Int; b::Float64; end
struct P2; b::String; end
const VS = Any[P1(1, 2.0), P2("x"), (; q = 1, b = 2), 3]
a1(n::Int64) = join([hasfield(typeof(v), s) for v in VS for s in (:a, :b, :q)], " ")
a2(n::Int64) = join([Base.fieldindex(typeof(VS[k]), n > 5 ? :a : :b, false) for k in n:4], " ")
a3(n::Int64) = try string(Base.fieldindex(typeof(VS[n]), n > 5 ? :b : :a)) catch e; e isa FieldError ? string(e.type, " ", e.field) : "?" end
a4(n::Int64) = join([hasproperty(v, n > 5 ? :b : :a) for v in VS], " ")
end
module Throws
@noinline refuse(x, y) = throw(ArgumentError(string("no ", x, y)))
b1(n::Int64) = try refuse(Any[4, "w"][1], Any["u", :v, 5][n]) catch e; (e::ArgumentError).msg end
end
module Stack
c1(n::Int64) = string(length(current_exceptions()))
c2(n::Int64) = try error("one") catch; try sqrt(-1.0 * n) catch; s = current_exceptions(; backtrace = false); string(length(s), [typeof(x.exception) for x in s], s[1].backtrace) end end
end

@testset "an answer is given only where the type flow saw the call, as native Julia" begin
    texts_match(Answers)
end
@testset "a field named as the program runs, and calls that only throw, as native Julia" begin
    texts_match(Names)
    texts_match(Throws)
    texts_match(Stack)
end

end # module
