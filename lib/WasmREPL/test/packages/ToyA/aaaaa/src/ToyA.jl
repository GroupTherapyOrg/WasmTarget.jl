"A toy."
module ToyA
met(x) = "nothing else"
export Box, unbox, @twice
abstract type Shape end
"A box."
struct Box{T} <: Shape; x::T; end
mutable struct Count; n::Int; end
const SEEN = Count(0); const TABLE = Dict(:a => 1, "b" => 2.5); const V = [1.0, 2.0, 3.0]
const STARTED = Ref(false)
unbox(b::Box) = b.x
unbox(b::Box{String}; loud = false) = loud ? uppercase(b.x) : b.x
Base.length(b::Box) = 1
Base.show(io::IO, b::Box) = print(io, "Box(", b.x, ")")
Base.:+(a::Box, b::Box) = Box(a.x + b.x)
macro twice(e); esc(:($e; $e)); end
bump!() = (SEEN.n += 1)
@generated function kind(x); string(x); end
module Inner; using ..ToyA: Box; f(x) = Box(x + 1); const g = x -> x^2; end
@enum Fruit apple = 1 pear
__init__() = (STARTED[] = true; @eval Base.zero(::Type{Count}) = Count(0))
end
