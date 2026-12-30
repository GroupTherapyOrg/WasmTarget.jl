# The overlays of src/julia/trim/base.jl change how a method compiles, never what it answers: a keyword Base refuses is refused, and a
# deprecation a program forces is printed.
module TrimBaseTest
using Test, WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Keywords
const V = [1, 3, 5, 7]
s1(n::Int64) = searchsortedfirst(V, n; by = abs) + 10 * searchsortedlast(V, n; lt = <) + 100 * searchsortedfirst([7, 5, 3, 1], n; rev = true)
s2(n::Int64) = Int64(issorted([n, 2, 1]; rev = true)) + 2 * Int64(issorted([n, -2, 3]; by = abs)) + 4 * Int64(issorted([n, 2]; lt = >))
s3(n::Int64) = ncodeunits(sprint(print, n, " and ", 1.5; context = :compact => true)) + 100 * ncodeunits(sprint(show, "a\n"; sizehint = 8))
# keywords none of them has
refused(f) = try f(); Int64(0) catch err; Int64(err isa MethodError) end
k1(n::Int64) = refused(() -> searchsortedfirst(V, n; bye = abs))
k2(n::Int64) = refused(() -> searchsortedlast(V, n; bye = abs))
k3(n::Int64) = refused(() -> issorted([n, 2]; reverse = true))
k4(n::Int64) = refused(() -> ncodeunits(sprint(print, n; contxt = :compact => true)))
end

module Deprecations
using Logging
struct Seen <: AbstractLogger; texts::Vector{String}; end
Logging.min_enabled_level(::Seen) = Logging.Info
Logging.shouldlog(::Seen, args...) = true
Logging.catch_exceptions(::Seen) = false
Logging.handle_message(l::Seen, level, message, _module, group, id, file, line; maxlog = nothing, kwargs...) =
    (push!(l.texts, string(level, ' ', message, ' ', group, ' ', maxlog)); nothing)
old(n::Int64; force) = (Base.depwarn("old($n) is deprecated", :old; force); n)
function d1(n::Int64)
    local l = Seen(String[])
    with_logger(() -> old(n; force = true), l)
    return join(l.texts, '\n')
end
end

@testset "keywords of sorts and sprint are Base's own" begin
    programs_match(Keywords; inputs = 1:3)
end

@testset "a forced deprecation is logged" begin
    texts_match(Deprecations; inputs = 1:2)
end

end # module
