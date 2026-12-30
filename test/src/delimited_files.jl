# DelimitedFiles (ext/WasmTargetDelimitedFilesExt.jl): tables of numbers, of texts and of both, their options, their errors, and what
# writedlm writes. Against native Julia.
module DelimitedFilesTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Tables
using DelimitedFiles
a1(n::Int64) = string(readdlm(IOBuffer("1,2\n3,$n"), ',', Float64), readdlm(IOBuffer("1 2\n3 $n"), Int))
a2(n::Int64) = string(readdlm(IOBuffer("a,2\nb,$n\ntrue,2.5"), ','), readdlm(IOBuffer("1\t2\n3\t$n\n")))
a3(n::Int64) = (t = readdlm(IOBuffer("x,y\n1,2.5\n3,$n"), ',', header = true); string(t[1], t[2]))
a4(n::Int64) = string(readdlm(IOBuffer("a \"b \"\" c\"\n3 $n 4\n# d"), ' ', String; comments = true, quotes = true))
a5(n::Int64) = string(readdlm(Vector{UInt8}("1;2|3;$n|"), ';', Float32, '|'; dims = (2, 2)), readdlm(IOBuffer("skip\n\n1,$n"), ',', Int; skipstart = 1))
end

module Errors
using DelimitedFiles
b1(n::Int64) = try string(readdlm(IOBuffer("1,2\n3,x$n"), ',', Int)) catch e; sprint(showerror, e) end
b2(n::Int64) = try string(readdlm(IOBuffer("1,\"2\n3,$n"), ',')) catch e; sprint(showerror, e) end
end

module Written
using DelimitedFiles
c1(n::Int64) = (io = IOBuffer(); writedlm(io, [1 2; 3 n], ','); writedlm(io, [1.5, n]); writedlm(io, zip([1, n], ["a", "b"]), ' '); String(take!(io)))
c2(n::Int64) = (io = IOBuffer(); writedlm(io, Any["a,b" 1.5; "q\"" n], ','); s = String(take!(io)); s * string(readdlm(IOBuffer(s), ',')))
end

@testset "tables read as native Julia reads them" begin
    texts_match(Tables; inputs = 1:3)
end

@testset "a table that cannot be read says where" begin
    texts_match(Errors; inputs = 1:3)
end

@testset "tables written as native Julia writes them" begin
    texts_match(Written; inputs = 1:3)
end

end # module
