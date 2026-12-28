# What the site says WasmTarget refuses: each program here is run by native Julia and must be refused at compile time, with a reason.
#   julia --project=docs docs/checks/refused.jl
using WasmTarget

const REFUSED = (
    "open a file" => (n::Int64) -> (open(io -> write(io, "a"), "a.txt", "w"); n),
    "read a file" => (n::Int64) -> length(read("a.txt", String)) + n,
    "list a folder" => (n::Int64) -> length(readdir(".")) + n,
    "read from the keyboard" => (n::Int64) -> length(readline()) + n,
    "display a value" => (n::Int64) -> (display([1, n]); n),
    "run a program" => (n::Int64) -> (run(`ls`); n),
    "evaluate code" => (n::Int64) -> Core.eval(Main, Expr(:call, :+, n, 1))::Int64,
    "redirect the output" => (n::Int64) -> (redirect_stdout(devnull); n),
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
