# Config(assert_types = true) (src/julia/type_flow.jl assert_flow!): a program that checks, as it runs, each value against the types the
# compiler found for it. Every source test's programs run so with WT_ASSERT_TYPES=1 in the environment (test/verdict.jl _modules).
module AssertTypesTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

# values whose types only run time knows: through a field, an array, a tuple and a call
module Checked
const VS = Any[1, 2.5, "a", 'c', nothing]
mutable struct Held
    x::Any
end
twice(x::Number) = string(2x)
twice(x) = string(x, x)
a1(n::Int64) = twice(VS[n])
a2(n::Int64) = (h = Held(VS[n]); h.x = VS[n + 1]; string(h.x, twice(h.x)))
a3(n::Int64) = (t = Ref{Any}((VS[n], (n, VS[n + 1])))[]; string(twice(t[1]), twice(t[2][2])))
a4(n::Int64) = join([twice(v) for v in VS[n:n+2]], ",")
a5(n::Int64) = string(typeof(VS[n]), [typeof(v) for v in VS[n:n+1]])
end

# the check by itself: `n` under 3 holds
broken(n::Int64)::Int64 = (ccall(:wt_assert_type, Cvoid, (Bool, Any), n < 3, "a value is of none of the types found for it, Int64"); 10n)
hidden(n::Int64)::Int64 = try
    broken(n)
catch
    -1
end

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

@testset "a program that checks its types answers as native Julia" begin
    for name in (:a1, :a2, :a3, :a4, :a5)
        local text = getfield(Checked, name)
        local f = (n::Int64) -> text_hash(text(n))
        local bytes = W.compile(f, (Int64,); optimize = false, assert_types = true)
        @test length(bytes) > length(W.compile(f, (Int64,); optimize = false))
        for r in Main.WTChild.run_cases([Main.WTChild.RunCase("$name($n)", bytes, (Int64(n),), Main.WTChild.native_answer(f, (Int64(n),))) for n in 1:3])
            @test r.ok || (@info r.label r.why; false)
        end
    end
end

@testset "a value of a type not found for it ends the program, seen by no catch" begin
    for f in (broken, hidden)
        local held, ended = answers(W.compile(W.Entry(f, (Int64,); name = "f"); config = W.Config(; optimize = false)), 2, 3)
        @test held == "20"
        @test startswith(ended, "ended:") && occursin("assert_types: a value is of none of the types found for it, Int64", ended)
        # and names the statement
        @test occursin("assert_types.jl:", ended)
    end
end

@testset "a compile that does not ask for them has none" begin
    @test !W.Config().assert_types
    local f = Checked.a1
    @test W.compile(f, (Int64,); optimize = false) == W.compile(W.Entry(f, (Int64,)); config = W.Config(; optimize = false, assert_types = false))
end
end # module
