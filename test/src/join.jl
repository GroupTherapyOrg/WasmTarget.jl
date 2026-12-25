# join and string of values of mixed types, and what names a type's fields as the program runs, answer as native Julia.
module JoinTest
using Test, WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Texts
j1(n) = join(Any[n, "a", 2.5], ", ")
j2(n) = string(Any[n, "a", 2.5]...)
j3(n) = (e(f) = string(f()); join(Any[e(() -> n), e(() -> n + 1)], "|"))
j4(n) = (e(f) = string(f()); string(e(() -> n), e(() -> n + 0.5)))
j5(n) = (e(f) = try string(f()) catch x; sprint(showerror, x) end; join(Any[e(() -> n), e(() -> div(n, 0))], "|"))
j6(n) = join(Any[], ",") * join((1, "b", n), "-", " and ")
j7(n) = string(Base.setindex((a = 1, b = "x"), n, :a), Base.setindex((a = 1,), n, :c), merge((a = 1, b = 2), (b = "q", d = n)))
j8(n) = join([n, "a", nothing, :s, 'c', 1.5, 1 // 2], "; ")
j9(n) = join(Any[1:n, [1, 2], (1, "a")], " & ") * join(Union{Int,String}[n, "z"])
struct Pt; a::Int; b::String; c::Float64; end
k2(n) = string(fieldnames(Pt), fieldname(Pt, n), fieldcount(Pt), fieldtypes(Pt), [getfield(Pt(n, "q", 1.0), i) for i in 1:3])
k1(n) = string(fieldtype(Pt, n), fieldtype(Tuple{Int,String,Char}, n))
end

@testset "join of mixed values answers as native Julia" begin
    texts_match(Texts; inputs = 1:3)
end

end # module
