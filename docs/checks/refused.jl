# What the site says WasmTarget refuses: each program here is run by native Julia and must be refused at compile time, with a reason.
#   julia --project=docs docs/checks/refused.jl
using WasmTarget, CSV, DataFrames

# a type made of a number that is one of many, as the chunk size is that ForwardDiff picks for NonlinearSolve
struct Pass{N} end
Pass(n::Int64) = n >= 12 ? Pass{12}() : n >= 8 ? Pass{8}() : n >= 4 ? Pass{4}() : n == 3 ? Pass{3}() : n == 2 ? Pass{2}() : n == 1 ? Pass{1}() : Pass{0}()
struct Carried{N}
    x::NTuple{N,Float64}
end
carried(::Pass{N}) where {N} = Carried{N}
carried_size(::Type{C}) where {C} = sizeof(C)

const REFUSED = (
    "open a file" => (n::Int64) -> (open(io -> write(io, "a"), "a.txt", "w"); n),
    "read a file" => (n::Int64) -> length(read("a.txt", String)) + n,
    "list a folder" => (n::Int64) -> length(readdir(".")) + n,
    "read from the keyboard" => (n::Int64) -> length(readline()) + n,
    "run a program" => (n::Int64) -> (run(`ls`); n),
    "evaluate code" => (n::Int64) -> Core.eval(Main, Expr(:call, :+, n, 1))::Int64,
    "redirect the output" => (n::Int64) -> (redirect_stdout(devnull); n),
    "combine the groups of a table" => (n::Int64) -> nrow(combine(groupby(DataFrame(a = [1, 1, n], x = [1.0, 2.0, 3.0]), :a), :x => sum => :s)),
    "group a table read with CSV" => (n::Int64) -> length(groupby(CSV.read(IOBuffer("a,x\n1,2\n3,$n"), DataFrame), :a)[1].x),
    "join two tables" => (n::Int64) -> nrow(innerjoin(DataFrame(k = [1, 2], a = [1, n]), DataFrame(k = [2, 3], b = [5, 6]); on = :k)),
    "make a type of a number picked among many" => (n::Int64) -> carried_size(carried(Pass(n))),
    "call a C library of your own" => (n::Int64) -> ccall((:f, "mylibrary"), Int64, (Int64,), n),
)

accepted = String[]
for (what, program) in REFUSED
    try
        WasmTarget.compile(program, (Int64,))
        push!(accepted, what)
        println("ACCEPTED  ", what)
    catch err
        err isa WasmTarget.RejectionError || rethrow()
        println("refused   ", what)
        "--why" in ARGS && println(sprint(showerror, err), "\n")
    end
end
isempty(accepted) || exit(1)
