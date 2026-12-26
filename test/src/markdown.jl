# Markdown (ext/WasmTargetMarkdownExt.jl): a text read as the program runs, and written as HTML, LaTeX, reStructuredText and plain
# text. Each part of the language, one a run. Against native Julia.
module MarkdownTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Written
using Markdown
const PARTS = String["# Title\n\nSome *it* and **bold**, `code` and [a link](http://x.y)", "- one\n- two\n    - deep\n\n1. a\n2. b", "> quote\n\n```julia\nf(x) = x\n```\n\n---",
    "| a | b |\n|:--|--:|\n| 1 | 2 |", "!!! note \"Hey\"\n    body", "Last ![i](u.png) line\\\nnext <br>", "x \$\\alpha\$ y"]
# a part one of the forms has no method for (LaTeX of a line break) raises here as it does natively
written(f::F) where {F} = try f() catch e; e isa MethodError ? "MethodError" : "another error" end
a1(n::Int64) = (m = Markdown.parse(PARTS[n]); string(written(() -> Markdown.html(m)), "|", written(() -> Markdown.latex(m)), "|", written(() -> Markdown.rst(m)), "|", written(() -> string(m))))
end

@testset "Markdown read and written as native Julia" begin
    texts_match(Written; inputs = eachindex(Written.PARTS))
end

end # module
