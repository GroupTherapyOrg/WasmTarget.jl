# StyledStrings (ext/WasmTargetStyledStringsExt.jl and src/patch/show_errors.jl): text with faces, written plain, with colors and as
# HTML, and faces a program defines. Against native Julia.
module StyledStringsTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Styled
using StyledStrings
a1(n::Int64) = (io = IOBuffer(); print(io, styled"{bold:a$n} {red:b}"); String(take!(io)))
a2(n::Int64) = (io = IOBuffer(); print(IOContext(io, :color => true), styled"{bold:a$n} {red:b} {green,bold:c}"); String(take!(io)))
a3(n::Int64) = (io = IOBuffer(); show(io, MIME"text/html"(), styled"{bold:a$n} {red:b}"); String(take!(io)))
a4(n::Int64) = (io = IOBuffer(); printstyled(IOContext(io, :color => true), "x$n"; color = (:green, :red, :light_blue)[n], bold = true); String(take!(io)))
a5(n::Int64) = (s = styled"ab{red:c$n}d"; string(length(s), length(StyledStrings.annotations(s)), s[3], s * "e"))
end

@testset "styled text as native Julia writes it" begin
    texts_match(Styled; inputs = 1:3)
end

end # module
