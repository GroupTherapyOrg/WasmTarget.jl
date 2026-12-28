# Random numbers after `Random.seed!` equal native Julia's, and a program that gives no seed gets new ones each time it runs.
using Random, WasmTarget

seeded(n::Int64) = (Random.seed!(n); println(rand(UInt64), " ", rand(1:3), " ", rand(), " ", randn(), " ", shuffle(1:5)))
unseeded(n::Int64) = println(rand(UInt64), " ", rand())

const HOST = joinpath(pkgdir(WasmTarget), "src", "js", "julia_host.mjs")
const RUN = """
import fs from "node:fs";
import { pathToFileURL } from "node:url";
const [file, name, n, hostFile] = process.argv.slice(-4);
const { makeJuliaHost } = await import(pathToFileURL(hostFile));
const module = new WebAssembly.Module(fs.readFileSync(file), { builtins: ["js-string"], importedStringConstants: "_" });
const host = makeJuliaHost(module, { write: (stream, bytes) => fs.writeSync(stream, bytes) });
const instance = new WebAssembly.Instance(module, host.imports);
host.bind(instance);
await host.call(instance.exports[name], BigInt(n));
"""

native(f, n) = (path = tempname(); open(io -> redirect_stdout(() -> f(n), io), path, "w"); read(path, String))

mktempdir() do dir
    script = joinpath(dir, "run.mjs")
    write(script, RUN)
    function compiled(f, ns)
        file = joinpath(dir, "$f.wasm")
        write(file, WasmTarget.compile(f, (Int64,)))
        return [read(`node $script $file $f $n $HOST`, String) for n in ns]
    end
    seeds = [1, 3, 2026]
    compiled(seeded, seeds) == [native(seeded, n) for n in seeds] || error("seeded random numbers differ from native Julia")
    println("same      seeded random numbers")
    allunique(compiled(unseeded, [1, 1, 1])) || error("two runs with no seed gave the same numbers")
    println("differ    random numbers without a seed, from run to run")
end
