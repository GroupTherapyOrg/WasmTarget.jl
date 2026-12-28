# Julia's regular expressions, by PCRE2 compiled to WebAssembly.
const NOTES = """
2024-02-29 leap day
2025-07-04 fireworks at 21:30
no date here
2026-12-25 dinner at 18:00
"""

function main(year::Int64)
    for m in eachmatch(r"(?<y>\d{4})-(?<m>\d\d)-(?<d>\d\d) (?<what>.+)", NOTES)
        parse(Int, m["y"]) >= year && println(m["d"], "/", m["m"], "/", m["y"], ": ", m["what"])
    end
    println(replace(NOTES, r"(\d\d):(\d\d)" => s"\1h\2"))
end
