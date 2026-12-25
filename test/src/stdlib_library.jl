# The smaller C libraries Julia's standard library calls, compiled for wasm32 (dev/clib/stdlib.sh) and linked into the module: dSFMT,
# whose random numbers are MersenneTwister's, and utf8proc, which normalizes text. Both compute with whole numbers or copy bits, so
# every answer is native Julia's to the last bit.
module StdlibLibraryTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Numbers
using Random
a1(n::Int64) = string(rand(MersenneTwister(n), 3), rand(MersenneTwister(n), 1:100, 5), rand(MersenneTwister(n), Bool), randstring(MersenneTwister(n), 8))
a2(n::Int64) = string(randn(MersenneTwister(n), 3, 2), " ", randexp(MersenneTwister(n)), rand(MersenneTwister(n), UInt128))
a3(n::Int64) = string(rand(MersenneTwister([UInt32(n), UInt32(2)])), " ", rand(MersenneTwister(n), Float64, 400)[end])
a4(n::Int64) = (r = MersenneTwister(n); s = 0.0; for _ in 1:2000; s += rand(r); end; string(s))
a5(n::Int64) = (r = MersenneTwister(n); string(shuffle(r, 1:10), randperm(r, 5), randsubseq(r, 1:20, 0.3), rand(r, ["a", "b", "c"], 4)))
a6(n::Int64) = (r = MersenneTwister(n); rand(r); q = copy(r); string(rand(r) == rand(q), r == q))
a7(n::Int64) = string(rand(MersenneTwister(n), Float32, 700)[end], rand(MersenneTwister(n), Float16, 10), rand(MersenneTwister(n), ComplexF64))
# an array dSFMT fills in place, read bit for bit, and one of another type than the cache its numbers are copied from
a8(n::Int64) = (x = UInt64(0); for a in rand(MersenneTwister(n), 30, 30); x = x * 31 + reinterpret(UInt64, a); end; string(x, " ", rand(MersenneTwister(n), Int, 500)[end]))
end

module Texts
using Unicode
b1(n::Int64) = Unicode.normalize("e\u0301cole", :NFC) * Unicode.normalize("é"^n, :NFD) * Unicode.normalize("ﬁ", :NFKC)
b2(n::Int64) = Unicode.normalize("Ünïcödé Straße"^n, stripmark = true, casefold = true)
b3(n::Int64) = string(Unicode.isequal_normalized("noe\u0308l"^n, "noël"), length(collect(graphemes("noe\u0308l"^n))))
b4(n::Int64) = Unicode.normalize("µ−·"^n, chartransform = Unicode.julia_chartransform)
b5(n::Int64) = try Unicode.normalize("ab\xff"^n, :NFC) catch e; sprint(showerror, e) end
b6(n::Int64) = string(length(Unicode.normalize("한글"^n, :NFD)))
end

@testset "MersenneTwister's numbers are native Julia's" begin
    texts_match(Numbers; inputs = 1:3)
end

@testset "text normalized as native Julia" begin
    texts_match(Texts; inputs = 1:3)
end

@testset "a function Julia calls without naming a library is utf8proc's by its name" begin
    @test W.linked_function(:utf8proc_decompose, nothing) === :utf8proc_decompose
    @test W.linked_function(:dsfmt_init_gen_rand, "libdSFMT") === :dsfmt_init_gen_rand
    @test W.linked_function(:dsfmt_init_gen_rand, nothing) === nothing
end

end # module
