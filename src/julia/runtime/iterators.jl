# Base's own wrappers of an iterator, `zip`, `enumerate` and a generator, over a tuple whose own type only run time knows, values of many types.
# Julia makes the wrapper of a type that names the tuple's. Here it is of the type inference has for the tuple, as a closure holds a variable
# (src/julia/wasm_interpreter.jl captured_type): each only holds it, and reads it element by element. A call that makes one enters here where
# the type flow cannot tell the tuple's types apart (src/julia/type_flow.jl held_open); what asks such a wrapper for its elements' type, which
# Julia answers by the tuple's own, is refused (src/patch/iterators.jl)
@quarantine pin"julia/base/iterators.jl:367 zip" "a wrapper of an iterator holds what it is given, of the type `S` whatever the tuple's own" Core.Vararg function hold_open(::Type{S}, ::Type, held::Vararg{Any,N})::S where {S,N}
    return S(ntuple(k -> held[k]::fieldtype(S, k), Val(N))...)
end
