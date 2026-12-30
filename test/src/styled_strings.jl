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

# styled text read as the program runs, its faces' attributes by their names, and what is wrong with one that cannot be read
module Read
using StyledStrings
v_(a) = string(a.region, a.label, a.value isa StyledStrings.Face ? string(a.value.font, a.value.height, a.value.weight, a.value.slant, a.value.foreground === nothing ? "-" : string(a.value.foreground.value), a.value.underline === nothing ? "-" : "u", a.value.strikethrough, a.value.inverse, a.value.inherit) : string(a.value))
r_(s) = (o = ""; t = StyledStrings.styled(s); for a in Base.annotations(t); o *= v_(a) * ";"; end; String(t) * "|" * o)
s1(n::Int64) = r_("a {(foreground=red, weight=bold):x$n} b")
s2(n::Int64) = r_("{(fg=#ff00$(n)0, bg=nothing, underline=(blue, curly), slant=italic, inherit=[bold, light]):x$n} {bold:{italic:q} r}")
s3(n::Int64) = r_("{(height=1.$n, font=\"Iosevka\", strikethrough=true, inverse=false, underline=dotted):k}{(height=12, font=Mono Sans, inherit=:code):z}")
s4(n::Int64) = try r_("{(weight=heavy$n, zap=1):x}") catch e; string(typeof(e), "|", join([String(p.message) * "@" * string(p.position) for p in e.problems], ";")) end
s5(n::Int64) = try r_("{(weight=bold, weight=light):x$n}") catch e; string(typeof(e), "|", join([String(p.message) * "@" * string(p.position) for p in e.problems], ";")) end
s6(n::Int64) = try r_("{(underline=(red, wavy)):x$n} {(height=tall):y} {(slant=up):z}") catch e; string(typeof(e), "|", join([String(p.message) * "@" * string(p.position) for p in e.problems], ";")) end
end

@testset "styled text as native Julia writes it" begin
    texts_match(Styled; inputs = 1:3)
end
@testset "styled text read as the program runs, as native Julia reads it" begin
    texts_match(Read; inputs = 1:2)
end

end # module
