# A call of one of the many functions a table holds, with a value of one of many types: where the functions are marked `@nospecialize`, each has
# one body for every type, so the program has as many cases as the table has functions, not one for each function and type.
module FunctionTablesTest
using Test, WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Tables
for k in 1:40
    @eval struct $(Symbol(:S, k)); x::Int64; end
    @eval $(Symbol(:fn_, k))(@nospecialize(a), @nospecialize(b)) = $k + (a isa $(Symbol(:S, k)) ? 100 : 0) + (b isa Int64 ? b : 0)
end
# one that takes two arguments of no type the table is called with, and one that takes three
one_(a::String, b::String) = 1
two_(@nospecialize(a), @nospecialize(b), @nospecialize(c)) = 2
const FS = Any[[getglobal(@__MODULE__, Symbol(:fn_, k)) for k in 1:40]; one_; two_]
const VS = Any[[getglobal(@__MODULE__, Symbol(:S, k))(k) for k in 1:40]; "text"; 1.5]
t1(n::Int64) = string(FS[mod1(n, 40)](VS[mod1(n, 42)], n), " ", FS[mod1(3n, 40)](VS[mod1(n + 1, 42)], VS[mod1(n, 42)]))
t2(n::Int64) = try string(FS[40 + n](VS[n], VS[n + 1])) catch e; e isa MethodError ? string("no method, ", length(e.args), " arguments") : "another error" end
end
@testset "a table of functions called with values of many types, as native Julia" begin
    texts_match(Tables; inputs = 1:2)
end
end
