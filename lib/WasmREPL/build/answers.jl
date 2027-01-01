# What native Julia 1.14 answers to programs.txt, as `evaluate` writes it: `julia +rc --startup-file=no lib/WasmREPL/build/answers.jl`
# and, with `libraries` after it, to libraries.txt
# (those of redefine.txt change Base itself, so each runs in a session of its own: with a number, only that one)
import REPL, SparseArrays, Serialization, InteractiveUtils          # (loaded in a page, so that `@doc` shows what the prompt does)
const HERE = joinpath(@__DIR__, "..", "test")
texts(name) = [String(strip(s)) for s in split(read(joinpath(HERE, name), String), r"^-- .*\n"m; keepempty = false)]
if isempty(ARGS)
    n = length(texts("redefine.txt"))
    each = [readchomp(`$(Base.julia_cmd()) --startup-file=no $(@__FILE__) $i`) for i in 1:n]
    write(joinpath(HERE, "redefine_answers.txt"), join(["-- $i\n$a\n" for (i, a) in enumerate(each)]))
end
const LIBRARIES = ARGS == ["libraries"]; LIBRARIES && empty!(ARGS)
programs = LIBRARIES ? texts("libraries.txt") : isempty(ARGS) ? texts("programs.txt") : texts("redefine.txt")[parse(Int, ARGS[1]):parse(Int, ARGS[1])]
answers = isempty(ARGS) ? joinpath(HERE, LIBRARIES ? "libraries_answers.txt" : "answers.txt") : tempname()
cd(mktempdir())                                             # (some programs write files)
open(answers, "w") do out
    for (i, src) in enumerate(programs)
        m = Module(:Main); Base.include_string(m, "const eval = Core.EvalInto(@__MODULE__)")
        path = tempname()
        shown = redirect_stdio(stdout = path) do
            empty!(Base.Multimedia.displays); push!(Base.Multimedia.displays, TextDisplay(stdout))
            try
                v = Base.include_string(m, src, "page")
                v === nothing ? "" : Base.invokelatest(repr, v)
            catch e
                while e isa LoadError; e = e.error; end
                string("ERROR: ", Base.invokelatest(sprint, showerror, e))
            end
        end
        print(out, "-- ", i, "\n", replace(read(path, String) * shown, "Main.Main" => "Main"), "\n")
    end
end
isempty(ARGS) || print(replace(read(answers, String), r"\A-- .*\n" => ""))
