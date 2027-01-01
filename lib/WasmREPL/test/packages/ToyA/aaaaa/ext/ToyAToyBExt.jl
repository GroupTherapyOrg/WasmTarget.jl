module ToyAToyBExt                                           # loaded once both are
using ToyA, ToyB
ToyA.met(::typeof(ToyB)) = "ToyB"
end
