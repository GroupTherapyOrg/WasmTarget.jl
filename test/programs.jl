# Included in a test's module: its programs run in Wasm, plain and optimized, against native Julia.
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "run_child.jl"))

# each program of a module, a letter and a number, in Wasm against native Julia
function programs_match(M::Module; inputs = 1:3)
    local cases = Main.WTChild.RunCase[]
    for name in sort!([n for n in names(M; all = true) if occursin(r"^[a-z][0-9]+$", string(n))])
        local f = getfield(M, name)
        local (plain, optimized) = Main.WTVerdict._modules(W.compile, f, (Int64(1),))
        for x in inputs
            push!(cases, Main.WTChild.RunCase("$(nameof(M))/$name($x)", plain, (Int64(x),), Main.WTChild.native_answer(f, (Int64(x),)); optimized))
        end
    end
    @test !isempty(cases)
    for r in Main.WTChild.run_cases(cases)
        @test r.ok || (@info r.label r.why; false)
    end
end

# a text's hash, which a program returns for the text it made
text_hash(s::String) = (v = 0.0; for c in codeunits(s); v = (31v + c) % 1.0e9; end; v)

# the programs of a module of texts, each `f(n)::String`, as one program of their number that returns the text's hash: a group's
# library code is compiled once. A group whose programs are given C libraries names them, `LIBRARIES`
function texts_match(M::Module; inputs = 1:3, except = ())
    local programs = sort!([n for n in names(M; all = true) if occursin(r"^[a-z][0-9]+$", string(n)) && !(n in except)])
    @test !isempty(programs)
    local tests = [:(k == $k && return $text_hash($name(n))) for (k, name) in enumerate(programs)]
    local f = Core.eval(M, :((k::Int64, n::Int64) -> ($(tests...); 0.0)))
    Base.invokelatest() do
        local compile = isdefined(M, :LIBRARIES) ? ((x...; options...) -> W.compile(x...; libraries = M.LIBRARIES, options...)) : W.compile
        local (plain, optimized) = Main.WTVerdict._modules(compile, f, (Int64(1), Int64(1)))
        local cases = [Main.WTChild.RunCase("$(nameof(M))/$name($n)", plain, (k, Int64(n)), Main.WTChild.native_answer(f, (k, Int64(n))); optimized)
                       for (k, name) in enumerate(programs) for n in inputs]
        for r in Main.WTChild.run_cases(cases; run_budget = Sys.iswindows() || haskey(ENV, "CI") ? 30.0 : Main.WTChild.RUN_BUDGET)      # (CI's machines are slow)
            @test r.ok || (@info r.label r.why; false)
        end
    end
end

# the methods of Julia's that a replacement takes calls of, besides the one it stands for
function hidden_by(table)
    local world = Base.get_world_counter()
    local lookup = W.WasmMethodTable(world, true)
    local chosen(sig) = (m = first(Core.Compiler._findsup(sig, nothing, world)); m === nothing ? nothing : m.method)
    local out = Pair{Method,Method}[]
    for m in Base.MethodList(table)
        local stands = chosen(m.sig)
        for x in something(Base._methods_by_ftype(m.sig, nothing, -1, world), ())
            local both = typeintersect(m.sig, x.method.sig)
            x.method === stands || both === Union{} || chosen(both) !== x.method && continue
            x.method === stands && continue
            local found = Core.Compiler.findall(both, lookup; limit = -1)
            found !== nothing && any(y -> y.method === m, found.matches) && push!(out, m => x.method)
        end
    end
    return out
end
