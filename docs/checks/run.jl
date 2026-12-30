# Runs every example of the built site in Node and compares what it prints with native Julia.
#   julia --project=docs docs/app.jl build && julia --project=docs docs/checks/run.jl
include(joinpath(@__DIR__, "..", "compile_programs.jl"))

const SITE = joinpath(@__DIR__, "..", "dist", "programs")

# the inputs tried: the ends of what the page allows, and some between
const INPUTS = (
    shapes = (1, 2, 3, 10, 50), tasks = (1, 3, 10), dates = (0, 1, 3, 13, 48), regex = (2000, 2024, 2025, 2026, 2030),
    bignum = (1, 2, 20, 25, 100, 200), matrix = (1, 2, 3, 6, 12), parser = (1, 2, 3, 4, 5), lorenz = (1, 10, 28, 60), table = (2024, 2025),
)

const NODE = """
import fs from "node:fs";
import { makeJuliaHost } from "$(joinpath(SITE, "julia_host.mjs"))";
const [file, out, ...inputs] = process.argv.slice(1);
const module = new WebAssembly.Module(fs.readFileSync(file), { builtins: ["js-string"], importedStringConstants: "_" });
for (const n of inputs) {
  const parts = [];
  const host = makeJuliaHost(module, { write: (stream, bytes) => { parts.push(Buffer.from(bytes)); } });
  const instance = new WebAssembly.Instance(module, host.imports);
  host.bind(instance);
  await host.call(instance.exports.main, BigInt(n));
  fs.writeFileSync(out + "/" + n, Buffer.concat(parts));
}
"""

function native(main, n)
    path = tempname()
    open(path, "w") do io
        redirect_stdout(() -> Base.invokelatest(main, n), io)
    end
    return read(path, String)
end

function check(name)
    main = CompilePrograms.load(name)
    out = mktempdir()
    inputs = INPUTS[Symbol(name)]
    run(`node --input-type=module -e $NODE $(joinpath(SITE, name * ".wasm")) $out $inputs`)
    different = [n for n in inputs if read(joinpath(out, string(n)), String) != native(main, n)]
    println(rpad(name, 8), isempty(different) ? "same as native Julia for n = $(join(inputs, ", "))" : "DIFFERENT for n = $(join(different, ", "))")
    for n in different
        println("--- Wasm\n", read(joinpath(out, string(n)), String), "--- native\n", native(main, n))
    end
    return isempty(different)
end

names = isempty(ARGS) ? CompilePrograms.NAMES : ARGS
all([check(name) for name in names]) || exit(1)
