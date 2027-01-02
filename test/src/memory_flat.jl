# A Memory of structs whose numbers are of one wasm storage class, held side by side in one wasm array (src/julia/classes.jl flat_element), and of structs
# that are not, held by reference: each read, written, copied, grown, sorted, wrapped, reached through a pointer and read from a constant, against native
# Julia. Every text shows all the numbers, so one in the wrong place shows.
module MemoryFlatTest
using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module FlatPrograms
struct Pixel; r::UInt8; g::UInt8; b::UInt8; end
struct Signed3; a::Int8; b::Int8; c::Int8; end
struct Line; from::NTuple{2,Float32}; to::NTuple{2,Float32}; end
struct Tagged; mark::Nothing; x::Int32; y::Int32; end
struct Mixed; n::Int64; x::Float64; end
struct Padded; a::UInt8; b::UInt16; end
struct Maybe; x::Union{Nothing,Int64}; end
@enum Side::Int32 left right
struct Turn; a::Side; b::Int32; end
struct Flags; a::Bool; b::Bool; end
const Z = ComplexF64[1+2im, -3.5+0.25im, 1e300-0.0im]
const P = [Pixel(1, 2, 3), Pixel(255, 128, 7)]
const M = ComplexF32[i + j * im for i in 1:3, j in 1:2]
const D = Dict{NTuple{2,Int64},Pixel}((1, 2) => Pixel(1, 2, 3), (3, 4) => Pixel(4, 5, 6))
text(x) = string(x)
text(v::AbstractArray) = join((text(x) for x in v), ";")
a1(n) = (v = ComplexF64[i + n * im for i in 1:n]; push!(v, n); v[1] *= 2; text(v) * string(sum(v), " ", length(v)))
a2(n) = (v = [Pixel(i, 2i, 255 - i) for i in 1:(4n)]; w = copy(v); w[1] = Pixel(9, 9, 9); text(v) * text(w[1:2]) * string(v == w))
a3(n) = (v = [Signed3(-i, i, -128) for i in 1:n]; text(reverse(v)) * string(v[1].a < 0, v[end].c))
a4(n) = (v = [Line((i, 2), (n, -i)) for i in 1:n]; insert!(v, 1, Line((0, 0), (1, 1))); deleteat!(v, 2); text(v))
a5(n) = (v = [Tagged(nothing, i, -i) for i in 1:n]; text(v) * string(v[1].mark === nothing))
a6(n) = (v = [Mixed(i, n / i) for i in 1:n]; text(v) * text(Maybe[Maybe(nothing), Maybe(n)]) * text([Padded(n, 300)]))
a7(n) = (v = [Turn(right, n), Turn(left, -n)]; text(v) * text([Flags(true, n > 1)]))
b1(n) = (v = [(mod(7i, 5), i) for i in 1:(3n)]; text(sort(v)) * text(sort(v; rev = true, by = last)) * string(maximum(v)))
b2(n) = (v = [(Float32(mod(7i, 5)), Float32(i)) for i in 1:50]; text(sort!(v; alg = MergeSort)[1:(5n)]))
b3(n) = (v = Vector{ComplexF64}(undef, 3); fill!(v, n + 1im); resize!(v, 5); v[4] = v[5] = 0; text(v))
b4(n) = text(Z) * text(P) * text(M) * string(Z[n]) * text(M')
b5(n) = (k = sort!(collect(keys(D))); text(k) * string(D[(3, 4)], get(D, (n, n), nothing), length(D)))
b6(n) = (d = Dict{ComplexF32,NTuple{3,Int16}}(); for i in 1:(20n); d[i - 1im] = (i, -i, 1); end; delete!(d, 2 - 1im); string(length(d), d[3 - 1im], haskey(d, 2 - 1im)))
c1(n) = (v = ComplexF64[i - n * im for i in 1:6]; copyto!(v, 2, v, 1, 4); copyto!(v, 1, v, 3, 2); text(v))
c2(n) = (v = ComplexF64[1, 2, 3]; w = Vector{ComplexF32}(undef, 4); copyto!(w, 2, v, 1, 3); w[1] = n; text(w) * text(convert(Vector{ComplexF64}, w)))
c3(n) = (v = ComplexF64[i + 2i * im for i in 1:4]; r = reinterpret(Float64, v); r[3] = -n; text(r) * text(v) * text(reinterpret(ComplexF64, Float64[1, 2, n, 4])))
c4(n) = (v = [Pixel(i, i + 1, i + 2) for i in 1:4]; b = reinterpret(UInt8, v); text(b) * text(reinterpret(reshape, UInt8, v)[:, n]))
c5(n) = (v = [(1f0, Float32(n)), (3f0, 4f0)]; GC.@preserve v (p = pointer(v); q = Ptr{Float32}(p); unsafe_store!(q, 7f0, 3); string(unsafe_load(p, 2), unsafe_load(q, 2), unsafe_load(Ptr{NTuple{2,Float32}}(q + 4)))))
c6(n) = (v = Float64[1, 2, 3, 4, n, 6]; GC.@preserve v (p = Ptr{ComplexF64}(pointer(v)); unsafe_store!(p, 9 - 1im, 2); w = unsafe_wrap(Array, p, 3); w[3] = 1im; string(unsafe_load(p, 1), w) * text(v)))
c7(n) = (v = [Pixel(1, 2, 3), Pixel(4, 5, 6)]; GC.@preserve v (p = Ptr{UInt16}(pointer(v)); unsafe_store!(p, 0x0102, 2); string(unsafe_load(p), unsafe_load(Ptr{UInt32}(p)), text(v), sizeof(v))))
d1(n) = (m = [complex(i, j) * n for i in 1:2, j in 1:3]; text(m * m') * text(transpose(m)) * text(m[:, 2]) * text(vcat(m, m)))
d2(n) = (v = Any[ComplexF64[1, n], [Pixel(1, 2, 3)]]; join((string(eltype(x), x[1], length(x)) for x in v), "|"))
d3(n) = try; ComplexF64[1, 2][n + 2]; catch e; sprint(showerror, e); end
d4(n) = (v = NTuple{2,Float64}[]; for i in 1:n; push!(v, (i, i)); pushfirst!(v, (-i, 0)); end; pop!(v); popfirst!(v); string(v, isempty(v), isassigned(v, 1)))
d5(n) = (v = [ntuple(j -> i + j, Val(16)) for i in 1:n]; w = [ntuple(j -> i - j, Val(17)) for i in 1:n]; s = 0; for x in v; s += x[16] * x[1]; end; for x in w; s -= x[17]; end; string(s, v[n][7], w[n][9], v == reverse(v)))
d6(n) = (v = ComplexF64[1, 2im, 3]; g = (x for x in v); string(collect(g), map(abs2, v), v .* n, real.(v), tuple(v...), findfirst(==(2im), v), accumulate(+, v)))
d7(n) = (v = [SubString("ab", 1, 1)]; m = Memory{ComplexF64}(undef, n); m .= 2; r = memoryref(m, n); r[] = r[] + 1im; string(m, v, unique(ComplexF64[1, 1, n])))
# what an outside review asked of (e1: Base takes no overlap where the copy begins within the last element, and native Julia's answer shows it)
struct Pair2; a::Int64; b::Int64; end
Base.convert(::Type{Int64}, p::Pair2) = p.a + p.b
struct Flags; a::Bool; b::Bool; end
@enum Big128::Int128 first_ = 1 second_ = 2
struct Segment; from::NTuple{2,Float32}; to::NTuple{2,Float32}; end
const Hollow = NTuple{3,NTuple{3,NTuple{3,NTuple{3,Nothing}}}}
e1(n) = (m = Memory{Int64}(undef, 6); m .= (10, 1, 20, 2, 30, n); GC.@preserve m (w = unsafe_wrap(Memory{Pair2}, Ptr{Pair2}(pointer(m)), 3); unsafe_copyto!(m, 4, w, 1, 2)); string(collect(m)))
e2(n) = (u = UInt8[0x02, n]; f = GC.@preserve u unsafe_load(Ptr{Flags}(pointer(u))); g = reinterpret(Flags, UInt8[n, 0x04])[1]; string(f.a === false, f.b === true, f, g))
e3(n) = (v = Tuple{Big128,Big128}[(first_, second_), (second_, first_)]; string(Int(v[n][1]), Int(v[n][2])))
e4(n) = (v = ComplexF64[1+2im, 3+4im, 5, 6]; w = GC.@preserve v unsafe_wrap(Array, pointer(v), (2, min(n, 2))); string(w, w[2, 1]))
e5(n) = (x = ComplexF64[1+2im, n][1]; try; Core.getfield(3.0 + 4.0im, :re, x); catch e; e isa TypeError ? string(e.got === 1.0 + 2.0im, e.got === 1.0 + 0.0im) : "other"; end)
e6(n) = (out = NTuple{2,Float32}[]; for l in [Segment((i, 2), (3, i)) for i in 1:n]; push!(out, l.from); end; string(out))
e7(n) = (v = Tuple{Hollow,Float64}[(ntuple(_ -> ntuple(_ -> ntuple(_ -> (nothing, nothing, nothing), Val(3)), Val(3)), Val(3)), i) for i in 1:n]; s = 0.0; for x in v; s += x[2]; end; string(s))
primitive type Small24 <: Enum{Int32} 24 end
e9(n) = (v = Vector{Tuple{Small24,Small24}}(undef, n); m = Base.AtomicMemory{NTuple{3,Float64}}(undef, n); @atomic m[n] = (1.0, 2.0, n); string(length(v), @atomic(m[n])))
e8(n) = (v = Tuple{Nothing,Int64,Val{2}}[(nothing, i, Val(2)) for i in 1:n]; s = 0; for x in v; s += x[2]; end; string(s, v))
# (pointers into atomic memories: no programs of `n`)
place(::Type{T}) where {T} = (m = Base.AtomicMemory{T}(undef, 3); GC.@preserve m UInt(memoryref(m, 2).ptr_or_offset) % Int64)
locked() = place(NTuple{3,Float64}); rounded() = place(NTuple{3,Int32}); plain() = place(ComplexF64)
end

@testset "arrays of structs, their numbers side by side, against native" begin
    @test W.flat_element(ComplexF64, "") == (W.WasmF64, 2) && W.flat_element(FlatPrograms.Pixel, "") == (W.WasmI8, 3) && W.flat_element(FlatPrograms.Line, "") == (W.WasmF32, 4)
    @test W.flat_element(NTuple{16,Int64}, "") == (W.WasmI64, 16)
    @test all(T -> W.flat_element(T, "") === nothing, (Float64, Int128, NTuple{17,Int64}, FlatPrograms.Mixed, FlatPrograms.Padded, FlatPrograms.Maybe, Tuple{}, Ptr{Int}, Tuple{Ptr{Int}},
                                                    Tuple{Int128}, Tuple{String}, Nothing, Union{Nothing,ComplexF64}, Any, Tuple{Int64,Float64}))
    texts_match(FlatPrograms)
    # a pointer into an atomic memory of elements Julia keeps a lock or padding with is refused; into one it lays out as a plain memory it is not
    for f in (FlatPrograms.locked, FlatPrograms.rounded)
        e = try; W.compile(f, ()); nothing; catch x; x; end
        @test e isa W.RejectionError && e.rejection isa W.Unquarantined && occursin("a lock or padding", sprint(showerror, e))
    end
    @test W.compile(FlatPrograms.plain, ()) isa Vector{UInt8}
    @test W.few_bits(Tuple{Int64,Nothing}) && !W.few_bits(Tuple{Int64,ntuple(_ -> Nothing, 200)...})
end

end # module
