# Compiles the files of docs/start, which the site shows as they are, into <folder> (docs/dist/start), where browser.mjs runs them.
const START = joinpath(@__DIR__, "..", "start")
const OUT = isempty(ARGS) ? joinpath(@__DIR__, "..", "dist", "start") : ARGS[1]

mkpath(OUT)
for file in readdir(START)
    cp(joinpath(START, file), joinpath(OUT, file); force = true)
end
cd(OUT) do
    for file in ("compile.jl", "add.jl", "greet.jl")
        Base.include(Module(), joinpath(OUT, file))
    end
    said = readchomp(`node add.mjs`)
    said == "6.5" || error("add.mjs printed $said")
    write("greet.html", "<!DOCTYPE html>\n<title>before</title>\n<script type=\"module\" src=\"greet.mjs\"></script>\n")
end
println("docs/start compiled; add.mjs prints 6.5")
