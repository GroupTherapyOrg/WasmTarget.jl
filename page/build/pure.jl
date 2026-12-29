# The matrix routines and the bulk random numbers in Julia, which this session's Julia asks of OpenBLAS and of LLVM: WasmTarget's own
# (src/patch/linearalgebra.jl, src/patch/random.jl), here as ordinary methods in place of those they stand for.
for (home, file) in ((LinearAlgebra, "linearalgebra.jl"), (Random, "random.jl"))
    local name = nameof(home)
    local own = Core.eval(home, Expr(:module, true, :InJulia, Expr(:block, LineNumberNode(1, Symbol(file)),
        :(import ..$name), :(using ..$name), :(const METHOD_TABLE = nothing),
        :(macro quarantine(pin, necessity, api, def); esc(def); end),
        :(macro consistent_overlay(table, def); esc(def); end), :(macro overlay(table, def); esc(def); end))))
    Base.include(own, joinpath(@__DIR__, "..", "..", "src", "patch", file))
end
