# Base's ntuple of more values than it writes out (julia/base/ntuple.jl). Base lists them in an array whose element type widens as they
# come; here the array is of the type inference gives them, so each is stored once and no array type is made of the values' own.

@quarantine pin"julia/base/ntuple.jl:36 _ntuple" "Base's _ntuple lists its values in an array that is made again for each new type among them, a type for each mixture; the tuple is of the values alone" Base._ntuple @consistent_overlay METHOD_TABLE function Base._ntuple(f::F, n::Int)::Tuple where {F}
    @noinline
    (n >= 0) || throw(ArgumentError(LazyString("tuple length should be ≥ 0, got ", n)))
    local listed = Vector{Base.promote_op(f, Int)}(undef, n)
    for i in 1:n
        listed[i] = f(i)
    end
    return (listed...,)
end
