# Each extension has a test that loads its package, and each package a program would name has a row in the docs' table of what works.
# ImageFiltering, FFTL and others had neither from 0.9.0 to 0.9.3, and nothing said so.
module ExtensionCoverageTest

using Test, TOML

const ROOT = joinpath(@__DIR__, "..", "..")

# loaded by the packages of a group, not by its own text: the group, and why
const THROUGH = Dict(
    "DiffEqBase" => ("test/packages/ode.jl", "OrdinaryDiffEq's own base"),
    "SciMLBase" => ("test/packages/ode.jl", "OrdinaryDiffEq's own base"),
    "FindFirstFunctions" => ("test/packages/ode.jl", "a solution's search for a time"),
    "OrdinaryDiffEqDifferentiation" => ("test/packages/ode.jl", "Rodas5P's derivatives"),
    "Tables" => ("test/packages/tables.jl", "DataFrames' own interface"),
    "LazyModules" => ("test/images/filter.jl", "how ImageQualityIndexes loads ImageContrastAdjustment"),
    "AbstractFFTs" => ("test/images/fourier.jl", "FFTW's own interface"),
)
# Julia's own libraries are named in the table by what they do
const STANDARD = ("Dates", "DelimitedFiles", "Markdown", "SparseArrays", "StyledStrings", "TOML", "Unicode")

loaded_by(text::String)::Set{String} = Set{String}(n for line in eachmatch(r"^\s*(?:using|import) ([^\n#]*)"m, text) for n in split(line[1], r"[^A-Za-z0-9_]+"))

@testset "each extension is loaded by a test, and is in the docs' table" begin
    local tests = [joinpath(d, f) for (d, _, fs) in walkdir(joinpath(ROOT, "test")) for f in fs if endswith(f, ".jl") && !occursin("DartCorpus", d)]
    local loaded = union(Set{String}(), (loaded_by(read(f, String)) for f in tests)...)
    local table = read(joinpath(ROOT, "docs", "src", "components", "Works.jl"), String)
    for (extension, needs) in TOML.parsefile(joinpath(ROOT, "Project.toml"))["extensions"], package in (needs isa String ? [needs] : needs)
        if haskey(THROUGH, package)
            @test isfile(joinpath(ROOT, first(THROUGH[package])))
        else
            package in loaded || @info "no test loads this package" extension package
            @test package in loaded
            package in STANDARD || occursin(package, table) || @info "the docs' table does not name this package" extension package
            @test package in STANDARD || occursin(package, table)
        end
    end
end

end # module
