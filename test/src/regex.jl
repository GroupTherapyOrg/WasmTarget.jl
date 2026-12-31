# Regular expressions answer as native Julia: Base's own regex code over PCRE2 itself (src/julia/runtime/pcre2.jl).
module RegexTest
using Test, WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Texts
sh(x) = x === nothing ? "nothing" : string(x)
function r1(n)
    io = IOBuffer()
    m = match(r"(\d+)-(\w+)", "abc 123-xyz!")
    println(io, m === nothing, " ", m.match, " ", m.captures[1], " ", m.captures[2], " ", m.offset, " ", m.offsets)
    println(io, occursin(r"^a.*z$", "abcz"), occursin(r"^a.*z$", "abc"), occursin(r"ABC"i, "xabcx"), startswith("foobar", r"fo+"), endswith("foobar", r"ba."))
    return String(take!(io))
end
function r2(n)
    io = IOBuffer()
    for m in eachmatch(r"[a-z]+", "one two, three αβγ four")
        println(io, m.match, " ", m.offset)
    end
    println(io, length(collect(eachmatch(r"\w*", "héllo wörld"))), " ", count(r"o", "foo boo"), " ", findfirst(r"b+", "aabbb"), " ", findall(r"a.", "abacad"))
    return String(take!(io))
end
function r3(n)
    io = IOBuffer()
    println(io, replace("hello world", r"o" => "0"), " ", replace("john smith", r"(\w+) (\w+)" => s"\2, \1"), " ", replace("a1b22", r"\d+" => x -> string(parse(Int, x) + 1)))
    println(io, replace("x=1;y=2", r"(?<k>\w)=(?<v>\d)" => s"\g<v>=\g<k>"), " ", split("a, b ,c", r"\s*,\s*"), " ", split("1--2-3", r"-+"; limit = 2))
    return String(take!(io))
end
function r4(n)
    io = IOBuffer()
    m = match(r"(?<year>\d{4})-(?<month>\d\d)(-(?<day>\d\d))?", "on 2026-12")
    println(io, m["year"], " ", m[:month], " ", sh(m["day"]), " ", keys(m), " ", haskey(m, "day"), haskey(m, "zz"), " ", m[1])
    return String(take!(io))
end
function r5(n)
    io = IOBuffer()
    m = match(r"(?<y>\d+)(x)?", "ab 12")
    println(io, m); show(io, m); println(io); show(io, r"a\d\"b"ims); println(io); println(io, r"abc"); println(io, repr(m.regex), " ", r"a"i == r"a"i, " ", r"a" == r"b", " ", r"a" * r"b"i, " ", r"ab"^2)
    return String(take!(io))
end
function r6(n)
    io = IOBuffer()
    # (Julia 1.14's PCRE2 places two of these errors one character further than the module's own PCRE2, which Julia 1.12 has)
    for p in ("a(b", (VERSION < v"1.14-" ? ("[z-a]", "*a") : ())..., "a{2,1}", "(?P<n>a)(?P<n>b)", "\\")
        try
            Regex(p); println(io, "ok ", p)
        catch e
            println(io, sprint(showerror, e))
        end
    end
    return String(take!(io))
end
function r7(n)
    io = IOBuffer()
    s = "é日本語 αβγ ÄÖ"
    println(io, [m.match for m in eachmatch(r"\p{L}+", s)], " ", match(r"\p{Lu}+", s).offset, " ", match(r"ä"i, s).match, " ", occursin(r"\bαβγ\b", s), " ", match(r"."a, "é").match |> ncodeunits)
    return String(take!(io))
end
function r8(n)
    io = IOBuffer()
    p = "a+" * string(n); re = Regex(p, "i"); println(io, re.pattern, " ", match(re, "xAAA" * string(n)).match)
    println(io, sh(match(r"q", "abc")), " ", eachmatch(r"q", "abc") |> collect |> length, " ", match(r"a|(b)", "a").captures, " ", occursin(r"", ""))
    return String(take!(io))
end
function r9(n)
    io = IOBuffer()
    s = String(UInt8[0x61, 0xff, 0x62, 0xce, 0xb1]); println(io, occursin(r"b", s), " ", match(r"b.", s).offset)
    return String(take!(io))
end
r10(n) = (io = IOBuffer(); s = SubString("xxabcabcxx", 3, 8); println(io, [m.offset for m in eachmatch(r"bc", s)], " ", match(r"bc$", s).offset, " ", chopprefix("foobar", r"fo+"), " ", chopsuffix("foobar", r"[ar]+")); String(take!(io)))
r11(n) = (io = IOBuffer(); s = repeat("ab1 ", 20_000); c = 0; for m in eachmatch(r"\d", s); c += m.offset; end; println(io, c, " ", length(replace(s, r"\d " => ""))); String(take!(io)))
end

@testset "regular expressions answer as native Julia" begin
    texts_match(Texts; inputs = 2:2)
end

end # module
