# An intrinsic of a number whose type only the program's run tells: one of Base's integers, or of its floats
module NumberOfAnyType
using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Programs
integer(n) = Any[Int8(-5), Int16(300), UInt32(9), 77, UInt128(3) << 90, Int128(-5), Int32(6), UInt8(4), UInt16(4), ~UInt64(0)][mod1(n, 10)]
@noinline zeros_of(@nospecialize(x)) = leading_zeros(x)
@noinline tail_of(@nospecialize(x)) = trailing_zeros(x)
@noinline ones_of(@nospecialize(x)) = count_ones(x)
@noinline flipped(@nospecialize(x)) = ~x
a1(n::Int64) = zeros_of(integer(n))
a2(n::Int64) = tail_of(integer(n))
a3(n::Int64) = ones_of(integer(n))
a4(n::Int64) = (x = flipped(integer(n)); string(typeof(x), " ", x) == string(typeof(~integer(n)), " ", ~integer(n)))
# the size of a table, of a length that inference does not know
@noinline slots(@nospecialize(v)) = (sz = max(1 + ((5 * length(v)) >> 2), 16); 1 << (8 * sizeof(sz) - leading_zeros(sz - 1)))
a5(n::Int64) = slots(Any[1:100, (1, 2), "abc", [1, 2]][mod1(n, 4)])
end
@testset "an intrinsic of a number of any type" begin
    programs_match(Programs; inputs = 1:10)
end
end
