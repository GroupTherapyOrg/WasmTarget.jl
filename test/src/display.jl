# show by a MIME type, by its name and as a type, answers as native Julia (src/patch/multimedia.jl).
module DisplayTest
using Test, WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Texts
m1(n) = string(MIME("text/plain"))
m2(n) = sprint(io -> show(io, "text/plain", [1, n]))
m3(n) = repr(MIME("text/plain"), [1, n])
struct Mm; a::Int; end
Base.show(io::IO, ::MIME"text/plain", m::Mm) = print(io, "Mm of ", m.a)
Base.show(io::IO, ::MIME"text/html", m::Mm) = print(io, "<b>", m.a, "</b>")
t1(n) = repr("text/plain", Mm(n)) * repr("text/html", Mm(n)) * repr(Mm(n)) * string(istextmime("image/png"), showable("text/html", Mm(n)), showable("image/png", Mm(n)))
t2(n) = repr("text/plain", [Mm(n), Mm(2)]) * repr("text/plain", collect(1.5:n)) * repr("text/plain", ["a" 1; nothing 2.5])
t3(n) = repr("text/plain", (1, "a", n)) * repr("text/plain", "str") * repr("text/plain", :s) * repr("text/plain", 1:n) * repr("text/plain", Set([n])) * repr("text/plain", nothing)
t4(n) = repr("text/plain", rand(3, 0)) * repr("text/plain", Int[]) * repr("text/plain", zeros(2, 2, n)) * repr("text/plain", trues(n, 2)) * repr("text/plain", [1.0 + 2im 3.25; n 1])
t5(n) = repr("text/plain", reshape(collect(1:n * 60), n, 60); context = :limit => true) * repr("text/plain", collect(1:50n); context = :limit => true)
hm(x) = 1
t6(n) = string(hasmethod(sin, Tuple{Float64}), hasmethod(hm, Tuple{Int}), hasmethod(hm, Tuple{Int,Int}), applicable(hm, n), applicable(hm, n, n), hasmethod(Mm, Tuple{Int}), hasmethod(+, Tuple{String,Int}))
t7(n) = string(showable("text/html", Mm(n)), showable("text/html", n), showable("text/plain", 1), showable(MIME("text/html"), Mm(n)))
t8(n) = string(repr("text/plain", Returns(n)), repr("text/plain", sin ∘ cos), repr("text/plain", Base.Splat(+)), repr("text/plain", Base.Broadcast.BroadcastFunction(+)), repr("text/plain", hm))
a2(n) = repr("text/plain", [1 2; 3 n])
a6(n) = repr("text/plain", Any[1, "a", :b, n])
a7(n) = repr("text/plain", Dict(1 => n))
end

@testset "show by a MIME type answers as native Julia" begin
    texts_match(Texts; inputs = (2, 3))
end

end # module
