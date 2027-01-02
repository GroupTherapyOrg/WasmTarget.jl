# A replacement of a method of Julia's (src/patch) takes every call its signature covers. Where Julia itself would answer some of them with
# another method, a more specific one, the replacement must do what that one does, or stand aside: `mapreduce_empty(abs, op, T)` once took the
# calls of `mapreduce_empty(abs, max, T)`, and the largest of no values raised. Each such method is listed here with why it is right
module OverlaidMethodsTest
using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))

const ANSWERED = Dict(
    :mapreduce_empty => "of the element type Union{}: both raise the error of an empty collection",
    :repeat => "a String's or a Char's by an integer of Base's: Base's own calls the method replaced",
    :show => "an OpaqueClosure, which no program WasmTarget compiles holds",
    :show_function => "the one method Base has, less the abstract types",
    :tail => "the empty tuple's, whose error the replacement raises",
    (VERSION < v"1.13-" ? () : (
        :rehash! => "Julia 1.13's, of any integer: the replacement converts it as the call to C does",
        :throw_eachindex_mismatch_indices => "Julia 1.13's one method, which Base calls with a text and never with an index style",
    ))...,
    :pow_fast => "a Float32's and a Float64's, each llvm.powi of its type, which the replacement's one loop is for both",
    :utf8proc_decompose => "of no function to map the text by, which the replacement tells apart",
    :with_output_color => "the one method Base has, less the abstract types",
    :write => "a String's and a byte Vector's, which the replacement writes as they do",
)

# (Base writes an atomic's operations once for each type: src/patch/runtime_internals.jl has each once for them all)
of_atomics(m::Method) = m.module === Base.Threads && basename(string(m.file)) == "atomics.jl"

module Empty
a1(n::Int64)::Float64 = maximum(abs, zeros(n))
a2(n::Int64)::Int64 = maximum(abs2, zeros(Int64, n))
a3(n::Int64)::Float64 = maximum(abs, skipmissing(Union{Missing,Float64}[missing for _ in 1:n]))
a4(n::Int64)::Float64 = mapreduce(abs, max, Float32[k for k in 1:n])
a5(n::Int64)::Float64 = try; minimum(abs, zeros(n)); catch e; e isa ArgumentError ? -1.0 : -2.0; end
a6(n::Int64)::Float64 = try; maximum(zeros(n)); catch e; e isa ArgumentError ? -1.0 : -2.0; end
a7(n::Int64)::Int64 = sum(abs, zeros(Int64, n)) + sum(abs2, zeros(Int64, n))
a8(n::Int64)::Float64 = maximum(abs, view([1.0, -2.0, 3.0], 1:n)) + maximum(abs2, (x for x in Float64[-k for k in 1:n]))
a9(n::Int64)::Float64 = sum(maximum(abs, zeros(n, 2); dims = 1))
end

@testset "a replacement answers for every method of Julia's it takes calls of" begin
    for table in (W.METHOD_TABLE, W.TRIM_METHOD_TABLE, W.EXACT_METHOD_TABLE), (m, hidden) in hidden_by(table)
        of_atomics(hidden) || haskey(ANSWERED, m.name) || @info "a method of Julia's is hidden" m hidden
        @test of_atomics(hidden) || haskey(ANSWERED, m.name) && hidden.sig != Tuple{typeof(Base.mapreduce_empty),typeof(abs),typeof(max),Any}
    end
    programs_match(Empty; inputs = 0:3)
end
end # module
