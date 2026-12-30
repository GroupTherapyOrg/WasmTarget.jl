# Meta.parse and Meta.parseall (src/patch/meta.jl): Julia's own parser, compiled with the program. Every form of the grammar the
# list below names, several expressions read one at a time from one text, and what a text that cannot be read says. Against native Julia.
module MetaParseTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Parses
const SRC = ["function f(x::T, y=2; k...) where T<:Real\n  z = x .+ y.^2\n  for i in 1:10, j in 1:3; z += i; end\n  return z\nend",
 "struct P{T} <: Q\n a::T\n \"doc\"\n b\nend", "try\n g(x)\ncatch e\n h(e)\nfinally\n k()\nend", "[x^2 for x in v if x > 0]; [1 2; 3 4]; a.b.c; f.(x)", "x -> (x; 1), \"a\$(b)c\", `ls \$x`, r\"ab+\"i, 'c', '\\n', 0x1f, 1_000, 1e-3, 1.5f0",
 "@macro a b; import A: b, c as d; using X.Y; module M; end", "if a < b <= c && !d || e; 1 elseif q; 2 else 3 end; while true; break; end", "αβ = 3π; x′ = x'; a ∈ b; √2", "let x = 1, y; x end; do_it(3) do a, b; a + b end; quote \$x end", "12345678901234567890123, 123456789012345678901234567890123456789012345, 0xfffffffffffffffffff, 1e400",
 "f(a...; b=1, c...) = nothing; (; p, q) = r; a[begin:end, 1]; A'B; x?.y", "a .= b .+= c; x -= 1; -x^2; !p; ~q; a:b:c; a => b; x::Int; <:(A, B); a <: B",
 "function g end; const c = 1; global d; local e; return; abstract type T end; primitive type U 8 end; mutable struct V; end", "\"\"\"\n  a\n    b \$x\n  \"\"\"; raw\"a\\b\"; :(a + \$b); :sym; @m(a, b); @. x + y"]
a1(n::Int64) = string(Meta.parseall(SRC[n]))

const BAD = ("x +", "x + )", "f(1, 2", "\"abc", "1.0.2", "a b", "f(1,,2)", "end", "'ab'", "0x", "if a", "[1, 2", "function f(", "")
b1(n::Int64) = (e = Meta.parse(BAD[n]; raise = false); e isa Expr ? string(e.head, " ", e.args[1] isa String ? e.args[1] : sprint(showerror, e.args[1])) : string(e))
b2(n::Int64) = try string(Meta.parse(BAD[n])) catch e; string(typeof(e), sprint(showerror, e)) end

const TEXT = "a + 1; b = [c, d]\n f(x) do y; y end\n# note\n:z"
c1(n::Int64) = (out = ""; at = 1; for _ in 1:n; (e, at) = Meta.parse(TEXT, at); out *= string(e, "|", at, "|"); end; out)
c2(n::Int64) = string(Meta.parse("(x, y) = 3, $n", 11; greedy = false))
c3(n::Int64) = (e = Meta.parse("f(x) = x^2 - $n"; filename = "one.jl"); string(e, e.args[2].args[1]))
end

# one program of all of them, so the parser is compiled once
@testset "a text parses to native Julia's expression, or says where and why it cannot" begin
    texts_match(Parses; inputs = 1:14)
end

end # module
