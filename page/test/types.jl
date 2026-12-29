# the page's subtyping and specificity against Julia's own, over the signatures of Base's methods
include("../src/kernel.jl"); include("../src/lift.jl"); init_types!()
using Random; Random.seed!(1)
ms = Method[]; Base.visit(m -> push!(ms, m), Core.methodtable)
byf = Dict{Any,Vector{Method}}()
for m in ms; push!(get!(() -> Method[], byf, Base.unwrap_unionall(m.sig).parameters[1]), m); end
function run(byf)
    n = bad = 0; slow = 0.0; errs = 0; shown = 0
    n2 = bad2 = 0
    for (f, v) in byf
        length(v) > 1 || continue
        for _ in 1:min(40, length(v)^2)
            a, b = rand(v).sig, rand(v).sig; a === b && continue
            want = a <: b
            t = time(); got = try; subtype(lift(a), lift(b)); catch e; errs += 1; errs < 4 && println("ERR ", first(sprint(showerror, e, catch_backtrace()), 900)); nothing; end; slow = max(slow, time() - t)
            n += 1
            got === want || got === nothing || (bad += 1; (shown += 1) <= 25 && println("SUB ", want, "\n   ", a, "\n   ", b))
            want2 = ccall(:jl_type_morespecific, Cint, (Any, Any), a, b) != 0
            got2 = try; more_specific(lift(a), lift(b)); catch e; errs += 1; errs < 4 && println("ERR ", first(sprint(showerror, e, catch_backtrace()), 900)); nothing; end
            n2 += 1
            got2 === want2 || got2 === nothing || (bad2 += 1; bad2 <= 25 && println("SPEC ", want2, "\n   ", a, "\n   ", b))
        end
    end
    println("subtype: ", n, " asked, ", bad, " wrong; specificity: ", n2, " asked, ", bad2, " wrong; errors ", errs, "; slowest ", round(slow; digits = 3), " s")
end
run(byf)
