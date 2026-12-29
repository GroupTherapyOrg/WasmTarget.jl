# What native Julia 1.14 answers to programs.txt, as `evaluate` writes it: `julia +rc --startup-file=no page/build/answers.jl`
programs = [String(strip(s)) for s in split(read(joinpath(@__DIR__, "..", "test", "programs.txt"), String), r"^-- .*\n"m; keepempty = false)]
open(joinpath(@__DIR__, "..", "test", "answers.txt"), "w") do out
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
