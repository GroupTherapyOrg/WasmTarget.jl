include("live.jl"); using Test
module JLD2; end                                             # (its tests are about files)
src = read(joinpath(pkgdir(GPUArrays), "test", "testsuite.jl"), String); src = replace(src, "using JLD2\n" => "", r"include\(\"testsuite/(jld2ext|sparse|alloc_cache|unions)\.jl\"\)" => "", "include(\"testsuite/" => "include(\"$(joinpath(pkgdir(GPUArrays), "test", "testsuite"))/")
include_string(Main, src); using .TestSuite
TestSuite.supported_eltypes(::Type{<:WebGPUArray}) = (Int16, Int32, Int64, Float32, ComplexF32, Complex{Int32})
struct Say <: Test.AbstractTestSet; name::String; n::Base.RefValue{Int}; bad::Vector{String}; kids::Vector{Any}; end
Say(name; kw...) = Say(name, Ref(0), String[], [])
Test.record(s::Say, r::Test.Pass) = (s.n[] += 1; r)
Test.record(s::Say, r::Test.Broken) = r
Test.record(s::Say, r::Union{Test.Fail,Test.Error}) = (push!(s.bad, first(string(r.orig_expr), 110) * " => " * first(replace(r isa Test.Error ? string(r.value) : string(r.data), '\n' => ' '), 230) * " @" * string(r.source.line)); r)
Test.record(s::Say, r::Say) = (push!(s.kids, r); r)
Test.finish(s::Say) = (Test.get_testset_depth() > 0 && Test.record(Test.get_testset(), s); s)
total(s) = s.n[] + sum(total, s.kids; init = 0); bads(s) = [s.name * ": " .* s.bad; reduce(vcat, bads.(s.kids); init = String[])]
for n in ARGS
    t = @elapsed s = @testset Say "$n" begin; try; TestSuite.tests[n](WebGPUArray); catch e; @test "$n" == first(sprint(showerror, e), 300); end; end
    b = bads(s); println("$n: $(total(s)) passed, $(length(b)) failed, $(round(Int, t)) s"); foreach(x -> println("   ", first(x, 420)), b[1:min(end, 14)]); flush(stdout)
end
