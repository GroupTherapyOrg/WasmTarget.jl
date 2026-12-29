# source text, parsed, lowered and run by the page alone, against native Julia
ARGS_ = copy(ARGS); empty!(ARGS); push!(ARGS, "1"); include("calls.jl")
const PROGRAMS = [strip(s) for s in split(read(joinpath(@__DIR__, "programs.txt"), String), r"^-- .*\n"m; keepempty = false)]
only_ = isempty(ARGS_) ? eachindex(PROGRAMS) : parse.(Int, ARGS_)
thrown_name(v) = v isa PObj ? string(v.type.name.name, v.type.name.name === :ErrorException ? v.f[1] : "") : v
good = 0
const SEEN = Set{String}()
function run_program(i)
    src = PROGRAMS[i]
    global N = Module(:Main); Base.include_string(N, "const eval = Core.EvalInto(@__MODULE__)")
    path = tempname()
    want = redirect_stdio(stdout = path) do; try; Base.invokelatest(repr, Base.include_string(N, String(src), "p")); catch e; while e isa LoadError; e = e.error; end; string("throws ", nameof(typeof(e)), e isa ErrorException ? e.msg : ""); end; end
    want = replace(read(path, String) * want, "Main.Main" => "Main")
    M = new_module(:Main, nothing, true); M.edition = ROOT.Main.edition
    for (n, T) in ((:include, global_value(ROOT.Base, :IncludeInto)), (:eval, global_value(ROOT.Core, :EvalInto))); declare_const!(M, n, PObj(T, Any[M])); end
    empty!(EXCEPTIONS); empty!(STACK); empty!(PLACES); n0, c0 = COUNTS[2], COUNTS[1]; COUNTS[4] = COUNTS[2] + 60_000_000
    t = @elapsed got = try
        v = call(Any[lift_object(Base.include_string), M, String(src), "p"])
        r = call(Any[lift_object(repr), v])
        printed() * r
    catch e
        inner = isempty(EXCEPTIONS) ? "" : "\n     while handling " * join([string(first(shown(x), 300), i <= length(PLACES) ? " at " * join([string(m.name, ":", m.line) for m in PLACES[i][max(1, end - 11):end]], " > ") : "") for (i, x) in enumerate(first(EXCEPTIONS, 2))], "\n       and ")
        out = try; printed(); catch; "?"; end
        at = join([string(m.name, ":", m.line) for m in (e isa PageThrow ? WHERE[] : STACK)[max(1, end - 14):end]], " > ")
        if e isa PageThrow
            v = e.value; while v isa PObj && v.type.name.name === :LoadError; v = v.f[3]; end
            string(out, "throws ", thrown_name(v), want == string(out, "throws ", thrown_name(v)) ? "" : string("   ", first(shown(v), 400), "\n     at ", at, inner))
        else; string(out, typeof(e), " ", first(sprint(showerror, e), 400), "\n     in ", at, inner, "\n     ", first(trace_of(e, catch_backtrace()), 900)); end
    end
    ok = got == want; 
    println(ok ? "✓ " : "✗ ", i, " ", replace(first(src, 60), "\n" => " ; "), "   ", round(t; digits = 2), " s, ", (COUNTS[2] - n0) ÷ 1000, "k calls")
    key = replace(got, r"\d+" => "#")
    ok || println(key in SEEN ? "   (as above)" : string("   want ", first(want, 300), "\n   got  ", first(got, 1800))); push!(SEEN, key)
    flush(stdout)
    return ok
end
println(count(run_program, only_), " of ", length(only_), " alike")
