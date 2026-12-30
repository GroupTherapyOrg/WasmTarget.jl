# the page's type intersection against Julia's, over the signatures of Base's methods
include("../src/kernel.jl"); include("../src/lift.jl"); init_types!()
using Random; Random.seed!(1)
ms = Method[]; Base.visit(m -> push!(ms, m), Core.methodtable)
byf = Dict{Any,Vector{Method}}()
for m in ms; push!(get!(() -> Method[], byf, Base.unwrap_unionall(m.sig).parameters[1]), m); end
function run(byf)
    n = bad = errs = empty_bad = 0; slow = 0.0; none = 0
    for (f, v) in byf
        length(v) > 1 || continue
        for _ in 1:min(40, length(v)^2)
            a, b = rand(v).sig, rand(v).sig; a === b && continue
            want = typeintersect(a, b); n += 1
            t = time()
            got = try; Some(meet(lift(a), lift(b))); catch e; errs += 1; errs < 6 && println("ERR ", first(sprint(showerror, e, catch_backtrace()), 1200), "\n   ", a, "\n   ", b); nothing; end
            slow = max(slow, time() - t)
            got === nothing && continue
            g = something(got)
            if (want === Union{}) != (g isa PBottomType)
                empty_bad += 1; empty_bad <= 12 && println("EMPTY want ", want, "\n   got ", show_type(g), "\n   ", a, "\n   ", b)
                continue
            end
            want === Union{} && (none += 1; continue)
            back = try; native_of(g); catch e; nothing; end
            back == want && continue
            bad += 1; bad <= 14 && println("MEET want ", want, "\n     got ", back === nothing ? show_type(g) : back, "\n   ", a, "\n   ", b)
        end
    end
    println("intersection: ", n, " asked, ", none, " empty; ", empty_bad, " wrongly empty or not, ", bad, " another type, errors ", errs, "; slowest ", round(slow; digits = 3), " s")
end
run(byf)
