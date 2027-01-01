module ToyB
using ToyA
import ToyA: unbox
struct Crate; boxes::Vector{Box{Int}}; end
unbox(c::Crate) = map(unbox, c.boxes)
Base.sum(c::Crate) = sum(unbox(c))
const DEFAULT = Crate([Box(1), Box(2)])
ToyA.Box(c::Crate) = Box(sum(c))
const COUNT = ToyA.SEEN
end
