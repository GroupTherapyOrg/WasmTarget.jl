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

const UNSAFE = W.Config(; trim = :unsafe_warn)
# a module called with each number: what it returns, or that it ended, with what it told the host
const CALLS = raw"""
import fs from 'fs';
const {makeJuliaHost} = await import(process.argv[1]);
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
    for f in (sometimes, caught)
        local bytes = @test_logs (:warn, r"end the program if they are reached.*NamedTuple"s) match_mode = :any W.compile(W.Entry(f, (Int64,); name = "f"); config = UNSAFE)
        local held, ended = answers(bytes, 3, 7)
        @test held == string(f(3))
        # no catch of the program sees the end, whose reason names the call
        @test startswith(ended, "ended:") && occursin("NamedTuple", ended)
    end
end

@testset "a program that needs no stop has none" begin
    local plain(n::Int64) = n + 1
    @test isempty(W.check_subset([W.Entry(plain, (Int64,))], "", Base.get_world_counter(); trim = :unsafe_warn).stops)
    @test W.check_subset([W.Entry(plain, (Int64,))], "", Base.get_world_counter()).stops === nothing
end
end # module
