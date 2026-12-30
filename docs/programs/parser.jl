# Julia's own parser, JuliaSyntax, compiled to WebAssembly.
const LINES = ["1 + 2 * x", "f(x; y = 1)...", "[i^2 for i in 1:3 if isodd(i)]", "a ? b : c", "x -> x +"]

function main(n::Int64)
    println(LINES[n])
    try
        Meta.show_sexpr(Meta.parse(LINES[n]))
        println()
    catch err
        println(sprint(showerror, err))
    end
end
