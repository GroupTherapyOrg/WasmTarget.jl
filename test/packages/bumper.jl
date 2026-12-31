# Bumper: scratch arrays that live until the end of a block
module BumperPrograms
using Bumper
# two scratch arrays in different slabs: an alias check compares them, and one is handed on as an `Array`
b1(n::Int64) = string(@no_escape begin
    x = @alloc(ComplexF64, 50_000, n)
    y = @alloc(ComplexF64, 50_000, n)
    unsafe_wrap(Array, pointer(y), size(y)) .= n
    x .= 2 .* y
    (Base.mightalias(x, y), sum(x))
end)
# raw memory, from the default buffer
b2(n::Int64) = string(@no_escape begin
    p = Ptr{Int64}(@alloc_ptr(8n))
    foreach(i -> unsafe_store!(p, i^2, i), 1:n)
    sum(i -> unsafe_load(p, i), 1:n)
end)
end
