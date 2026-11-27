# The helpers test/src/unicode.jl, test/src/unicode_case.jl and test/src/unicode_grapheme.jl share (each file includes
# this into its own module): a table of a pinned C file, read again entry for entry, the guard against a copied table
# regenerated or edited.
using Test

# the pinned file's table `decl` (its declaration line, utf8proc_data.c's or another C file's), its entries in order, each token as it stands
function pinned_entries(lines::Vector{String}, decl::String)::Vector{String}
    local i = findfirst(==(decl), lines)
    @test i !== nothing
    local out = String[]
    while true
        i += 1
        local l = lines[i]
        append!(out, filter(!isempty, strip.(split(replace(l, "};" => ""), ','))))
        endswith(rstrip(l), "};") && return out
    end
end

# the pinned utf8proc_data.c's utf8proc_properties (its lines), each entry's fields in order (utf8proc.h's
# utf8proc_property_t), each token as it stands; every entry one line `  {...},`
function pinned_property_rows(lines::Vector{String})::Vector{Vector{String}}
    local p = findfirst(==("static const utf8proc_property_t utf8proc_properties[] = {"), lines)
    @test p !== nothing
    local out = Vector{String}[]
    for l in lines[p + 1:end]
        l == "};" && break
        local m = match(r"^  \{(.*)\},$", l)
        @test m !== nothing
        m === nothing || push!(out, String.(strip.(split(m[1], ','))))
    end
    return out
end
