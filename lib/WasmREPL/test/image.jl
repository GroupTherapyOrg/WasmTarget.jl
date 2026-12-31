# the programs of programs.txt, run from the image alone: `julia lib/WasmREPL/test/image.jl <image>`, by any Julia the runtime loads in
include("../src/kernel.jl")
# AHEAD=<file>: with the functions build/write.jl wrote beside the image; COMPILE_AFTER=<n>: each method compiled after n calls
haskey(ENV, "AHEAD") && (println("functions read in ", round(@elapsed(include(abspath(ENV["AHEAD"]))); digits = 1), " s"); flush(stdout))
# short names in this file's own error reports: a record leads to every other
for T in (PName, PData, PUnion, PAll, PObj, PMem, PModule, PMethod, PBinding, PTuple, PSvec, PCode, Op, Image)
    @eval Base.show(io::IO, x::$T) = print(io, $(string(nameof(T))), hasproperty(x, :name) ? string("(", x.name isa PName ? x.name.name : x.name, ")") : x isa PObj ? string("(", x.type.name.name, ")") : "")
end
if haskey(ENV, "COUNT")                                      # COUNT=<file>: how often each body of the image runs, for build/select.jl
    @eval begin
        const BODIES = Dict{Int,Tuple{PMethod,PCode}}(); const RUNS = Dict{Int,Int}()
        function fill_code(l::AtImage, s::PSpec)::PCode
            local r = Reader(place(l.record)); local code = read_code!(r); local id = Int(number!(r))
            id > 0 && (code.fast = -id; BODIES[id] = (s.method, code))
            return code
        end
        function run_ahead(id::Int, k::Vector{Any}, sp::Vector{Any}, a::Vector{Any})
            RUNS[id] = get(RUNS, id, 0) + 1
            local (m, code) = BODIES[id]
            return finish(new_frame(m, code, a, sp, true))
        end
    end
    atexit() do; open(io -> foreach(p -> println(io, first(p), " ", last(p)), sort!(collect(RUNS); by = p -> -last(p))), ENV["COUNT"], "w"); end
end
t = @elapsed open_image!(read(ARGS[1])); println("opened in ", round(t; digits = 3), " s")
AHEAD[] == haskey(ENV, "AHEAD") || haskey(ENV, "COUNT") || error("the image and the functions are not of one build")
COMPILE_AT[] = parse(Int, get(ENV, "COMPILE_AFTER", "0"))
texts(f) = [String(strip(s)) for s in split(read(joinpath(@__DIR__, f), String), r"^-- .*\n"m; keepempty = true)[2:end]]
"Each program gets a `Main` of its own."
function new_main!()
    local m = new_module(:Main, nothing, true); m.edition = ROOT.Main.edition
    for (n, T) in ((:include, global_value(ROOT.Base, :IncludeInto)), (:eval, global_value(ROOT.Core, :EvalInto))); declare_const!(m, n, PObj(T, Any[m])); end
    ROOT.Main = m
end
"The numbers of the names a macro introduces, counted from the first of the answer: their order and what is left out between them are Julia's."
function counted(s::AbstractString)
    local ns = [parse(Int, m[1]) for m in eachmatch(r"#(\d+)#", s)]
    return isempty(ns) ? String(s) : replace(s, r"#(\d+)#" => m -> string("#", parse(Int, m[2:end-1]) - minimum(ns) + 1, "#"))
end
function check(src, want)
    local n = COUNTS[2]
    want === nothing || new_main!()
    COUNTS[4] = COUNTS[2] + 60_000_000
    local out
    local t = @elapsed out = try; evaluate(src); catch e
        string("KERNEL ", e isa PageThrow && e.value isa PObj ? e.value.f : "", " in ", join(map(frame_name, (e isa PageThrow ? e.places : trace())[max(1, end - 11):end]), " > "), "\n", first(sprint(showerror, e, catch_backtrace()), 700))
    end
    local ok = want === nothing || counted(strip(out)) == counted(want)
    println(ok ? "✓ " : "✗ ", first(replace(src, "\n" => " ; "), 60), "   ", round(t; digits = 2), " s, ", (COUNTS[2] - n) ÷ 1000, "k calls")
    want === nothing ? println(out) : ok || println("   want ", first(want, 300), "\n   got  ", first(out, 700))
    return ok
end
if length(ARGS) > 1 && isnothing(tryparse(Int, ARGS[2]))
    foreach(s -> check(s, nothing), ARGS[2:end])
else
    let programs = texts("programs.txt"), answers = texts("answers.txt"), these = length(ARGS) > 1 ? parse.(Int, ARGS[2:end]) : eachindex(programs)
        println(count(i -> check(programs[i], answers[i]), these), " of ", length(these), " alike")
    end
end
