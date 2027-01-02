# Compiles the files of docs/start, which the site shows as they are, into docs/.cache/start, where browser.mjs runs them.
const START = joinpath(@__DIR__, "..", "start")
const OUT = joinpath(@__DIR__, "..", ".cache", "start")

mkpath(OUT)
for file in readdir(START)
    cp(joinpath(START, file), joinpath(OUT, file); force = true)
end
cd(OUT) do
    for file in ("compile.jl", "add.jl", "greet.jl", "library.jl")
        Base.include(Module(), joinpath(OUT, file))
    end
    said = readchomp(`node add.mjs`)
    said == "6.5" || error("add.mjs printed $said")
    write("total.mjs", """
        import fs from "node:fs"; import { makeJuliaHost } from "./julia_host.mjs";
        const module = await WebAssembly.compile(fs.readFileSync("total.wasm"), { builtins: ["js-string"], importedStringConstants: "_" });
        const host = makeJuliaHost(module, { print: (line) => console.log(line) });
        const instance = await WebAssembly.instantiate(module, host.imports);
        host.bind(instance);
        await host.call(instance.exports.total);
        """)
    total = readchomp(`node total.mjs`)
    total == "1.75" || error("library.jl's program printed $total")
    write("greet.html", "<!DOCTYPE html>\n<title>before</title>\n<script type=\"module\" src=\"greet.mjs\"></script>\n")
end
println("docs/start compiled; add.mjs prints 6.5, and the C library answers")
