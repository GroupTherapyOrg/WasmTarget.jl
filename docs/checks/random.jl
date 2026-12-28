# Random numbers after `Random.seed!` equal native Julia's. Without a seed the default generator gives only zeros,
# and the site says so: when that is fixed, the second check fails and the pages can drop the warning.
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
    only(compiled(unseeded, [1])) == "0 0.0\n" || error("unseeded random numbers are no longer zero: update the pages")
    println("known     random numbers without a seed are zero")
end
