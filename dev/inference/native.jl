# the interpreter in native Julia: its optimized code beside code_typed's. julia +rc dev/inference/native.jl
include("interp.jl"); using .PageCompiler: Interp, optimized
fs = Any[(x -> x + 1, (Int,)), (v -> sum(a * a for a in v), (Vector{Float64},)), ((a, b) -> string(a, " ", b), (Int, String)), (n -> n < 2 ? n : (n - 1) * 2, (Int,)), (d -> sort(collect(keys(d))), (Dict{String,Int},)), (s -> try parse(Int, s) catch; -1 end, (String,)), (x -> [x, 2x, 3x] .+ 1, (Float64,)), (x -> x isa Int ? x : 0, (Any,)), (hypot, (Float64, Float64)), (sin, (Float64,)), (Base.show, (IOBuffer, Dict{Symbol,Any})), (sort!, (Vector{Int},)), (println, (IOBuffer, Any)), (lock, (ReentrantLock,))]
norm_(s) = replace(replace(replace(s, "Core.Intrinsics.bitcast" => "Base.bitcast"), " (foreign)" => "", "CodeInstance for " => ""), r"#[0-9]+" => "#")
same = 0
for (f, T) in fs
    mi = Base.method_instance(f, T); i = Interp(); t = @elapsed ci = optimized(i, mi)
    mine = ci.inferred; nat = only(code_typed(f, T; optimize = true))
    a = mine isa Core.CodeInfo ? norm_(string(mine.code)) : string(typeof(mine)); b = norm_(string(nat[1].code))
    global same += a == b; println(rpad(string(f), 14), " ", a == b ? "same" : "DIFFERS", " ", nat[2] == ci.rettype, " ", length(i.codes.of), " bodies ", round(t; digits = 2), " s")
    if a != b
        x, y = collect(a), collect(b); k = something(findfirst(j -> j > length(y) || x[j] != y[j], 1:length(x)), 1)
        println("   ", String(x[max(1, k-90):min(end, k+90)]), "\n   ", String(y[max(1, k-90):min(end, k+90)]))
    end
end
println(same, " of ", length(fs))
