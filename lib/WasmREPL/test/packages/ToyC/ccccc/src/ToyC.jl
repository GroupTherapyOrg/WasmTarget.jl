"One with a workload."
module ToyC
using ToyA
struct Pair2{A,B}; a::A; b::B; end
const SCALE = 3
area(x::Int) = x * SCALE
area(x::Pair2) = area(x.a) + area(x.b)
area(b::Box) = area(unbox(b))
total(xs) = (s = 0; for x in xs; s += area(x); end; s)
words(x::Pair2) = string("<", x.a, ", ", x.b, ">")
maybe(x) = applicable(extra, x) ? extra(x) : area(x)
function extra end
sorted(n) = sort!([Pair2(i % 7, i) for i in 1:n]; by = p -> (p.a, -p.b))
if ccall(:jl_generating_output, Cint, ()) == 1
    ccall(:jl_tag_newly_inferred_enable, Cvoid, ())
    try
        total([1, 2, 3]); total(Any[1, Pair2(1, 2), Box(4)]); words(Pair2(1, 2.5)); sorted(20); area(Box(2)); maybe(3)
        repr(Dict(Pair2(1, 2) => [1.5]))
    finally
        ccall(:jl_tag_newly_inferred_disable, Cvoid, ())
    end
    precompile(area, (Pair2{Int,Box{Int}},))
end
end
