# Config.trim (src/julia/entry.jl), juliac's --trim=safe and --trim=unsafe-warn: a program with a call whose method WasmTarget cannot
# find is refused, or warned of and ended, with the reason, where the call is reached. Against native Julia up to that call.
module TrimModesTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

# a named tuple whose names only run time knows
named(row, names) = NamedTuple{Tuple(names)}(Tuple(row))
const NAMES = [:a, :b, :c]
const ROW = Any[1, 2.5, "x"]
# the call is in an error's text alone, as DataFrames' join writes a row that is there twice
sometimes(n::Int64)::Int64 = n > 5 ? error("a row is there twice: ", named(ROW[1:n-5], NAMES[1:n-5])) : 10n
caught(n::Int64)::Int64 = try
    sometimes(n)
catch
    -1
end

# so does the type of its values, as DataFrames makes a NamedTuple of a row
typed(row, names) = NamedTuple{Tuple(names),Tuple{ntuple(i -> typeof(row[i]), length(row))...}}(Tuple(row))
made(n::Int64)::Int64 = n > 5 ? length(typed(ROW[1:n-5], NAMES[1:n-5])) : 10n
# the call's answer is a condition, then an operand of others, in a loop and in a try that keeps a variable
asked(n::Int64)::Int64 = n > 5 && isempty(named(ROW[1:n-5], NAMES[1:n-5])) ? 1 : 10n
allowed(a::Vector{Int64}, b::NamedTuple) = length(a) > length(b)
allowed(a::Vector{Float64}, b::NamedTuple) = length(a) < length(b)
const LISTS = Any[[1, 2], [1.0]]
function summed(n::Int64)::Int64
    local s = 0
    for i in 1:n
        s += i > 5 && allowed(LISTS[i-5], named(ROW[1:i-5], NAMES[1:i-5])) ? 100 : i
    end
    return s
end
function kept(n::Int64)::Int64
    local s = 0
    try
        for i in 1:n
            s = i
            n == 2 && error("two")
            s += length(named(ROW[1:i], NAMES[1:i])) > 1 ? 1 : 2
        end
        s = -1
    catch
        s += 10
    end
    return s
end

# arrays of forty types, whose reads and writes share bodies in a program that may stop
const ARRAYS = Any[[ntuple(i -> i + k, k) for i in 1:3] for k in 1:40]
@noinline first_of(@nospecialize(A)) = A[1]
@noinline put_last(@nospecialize(A), @nospecialize(x)) = (A[3] = x; length(A[3]))
function shared(n::Int64)::Int64
    local s = 0
    for A in ARRAYS
        s += sum(first_of(A)::Tuple{Vararg{Int64}}) + put_last(A, A[2])
    end
    return n > 5 ? length(named(ROW[1:n-5], NAMES[1:n-5])) : s
end

# a generated function of thirty-three types, which has a body for each and none for all, and a question Julia answers by types alone
@generated of_width(x::T) where {T} = :($(sizeof(T)) + 0 * length(x))
const WIDTHS = Any[ntuple(identity, k) for k in 1:33]
widths(n::Int64)::Int64 = n > 5 ? length(named(ROW[1:n-5], NAMES[1:n-5])) + of_width(WIDTHS[n]) : n
const GIVEN = Any[Int64, Union{Missing,Int64}, Vector{Float64}]
present(n::Int64)::Int64 = (T = n > 5 ? typeof(ROW[n-5]) : GIVEN[n]; n > 5 ? length(named(ROW[1:n-5], NAMES[1:n-5])) : length(string(nonmissingtype(T::Type))))

# an array type made of a splat's own type, by one branch of a function whose other columns are plain arrays (as DataFrames joins tables)
struct Rows{T} <: AbstractVector{Int64}; cols::T; Rows(cs::AbstractVector...) = new{typeof(cs)}(cs); end
Base.size(r::Rows) = size(r.cols[1])
Base.getindex(r::Rows, i::Int64) = i + length(r.cols)
@noinline total(cs::Vector{AbstractVector}) = (s = 0; for c in cs; s += length(c) + Int64(c[1]); end; s)
joined(n::Int64)::Int64 = (cs = AbstractVector[[1, 2, n], [1.0, 2.0]]; n > 5 && (push!(cs, Rows(cs[1:n-5]...)); length(named(ROW[1:n-5], NAMES[1:n-5]))); total(cs))

const UNSAFE = W.Config(; trim = :unsafe_warn)
# a module called with each number: what it returns, or that it ended, with what it told the host
const CALLS = raw"""
import fs from 'fs';
const {makeJuliaHost} = await import((await import('url')).pathToFileURL(process.argv[1]).href);
const module = new WebAssembly.Module(fs.readFileSync(process.argv[2]), {builtins: ['js-string'], importedStringConstants: '_'});
for (const n of process.argv.slice(3)) {
  const told = [], host = makeJuliaHost(module, {write() {}, print: (line) => told.push(line)});
  const instance = new WebAssembly.Instance(module, host.imports);
  host.bind(instance);
  try { console.log(String(await host.call(instance.exports.f, BigInt(n)))); }
  catch (e) { console.log(`${e instanceof WebAssembly.RuntimeError ? 'ended' : 'threw'}: ${told.join(' ').replace(/\s+/g, ' ')}`); }
}
"""
function answers(bytes::Vector{UInt8}, inputs::Int...)::Vector{String}
    return mktempdir() do dir
        local file = joinpath(dir, "m.wasm")
        write(file, bytes)
        readlines(`$(Main.WTChild.node_binary()) --input-type=module -e $CALLS $(joinpath(pkgdir(W), "src", "js", "julia_host.mjs")) $file $(string.(inputs))`)
    end
end

@testset "a call of no known method refuses the program" begin
    @test_throws W.RejectionError W.compile(W.Entry(sometimes, (Int64,)))
    @test_throws W.RejectionError W.Config(; trim = :unsafe)
end

@testset "or ends it where it is reached, as asked" begin
    for (f, runs) in ((sometimes, 3), (caught, 3), (asked, 3), (made, 3), (summed, 3), (kept, 2), (kept, 0), (shared, 3), (widths, 3), (present, 2), (joined, 3))
        local bytes = @test_logs (:warn, r"end the program if they are reached.*(NamedTuple|only run time knows)"s) match_mode = :any W.compile(W.Entry(f, (Int64,); name = "f"); config = UNSAFE)
        local held, ended = answers(bytes, runs, 7)
        @test held == string(f(runs))
        # no catch of the program sees the end, whose reason names the call
        @test startswith(ended, "ended:") && occursin(r"NamedTuple|only run time knows|made at run time", ended)
    end
end

@testset "a program that needs no stop has none" begin
    local plain(n::Int64) = n + 1
    @test isempty(W.check_subset([W.Entry(plain, (Int64,))], "", Base.get_world_counter(); trim = :unsafe_warn).stops)
    @test W.check_subset([W.Entry(plain, (Int64,))], "", Base.get_world_counter()).stops === nothing
end
end # module
