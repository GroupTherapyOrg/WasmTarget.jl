# the C functions and run-time calls a program reaches. julia +rc --project=. dev/inference/calls.jl "$PWD/dev/inference/overlays.jl"
using WasmTarget; const W = WasmTarget; const CC = Core.Compiler
include(ARGS[1])   # defines `root`, a function of no arguments, and the overlays
mi = Base.method_instance(root, ()); mi === nothing && (Base.code_typed(root, ()); mi = Base.method_instance(root, ()))
world = Base.get_world_counter(); cis = Any[]
W.infer_closed_world(Any[mi], world; leaves = Core.Method[p.method for p in W.LOWERED_PRIMITIVES], trim_patches = true, codeinfos = cis)
where_ = Dict{String,Set{String}}(); dyn = Dict{String,Int}(); n = 0
for k in 1:2:length(cis)-1
    ci, src = cis[k], cis[k+1]; src isa Core.CodeInfo || continue; global n += 1
    d = CC.get_ci_mi(ci).def; name = d isa Method ? string(d.module, ".", d.name) : "top"
    for st in src.code
        e = st isa Expr && st.head === :(=) ? st.args[2] : st
        e isa Expr || continue
        if e.head === :foreigncall
            push!(get!(Set{String}, where_, string(e.args[1])), name)
        elseif e.head === :call
            f = e.args[1]; f = f isa GlobalRef ? (isdefined(f.mod, f.name) ? getglobal(f.mod, f.name) : nothing) : f
            f isa Core.Builtin || f isa Core.IntrinsicFunction || (dyn[name] = get(dyn, name, 0) + 1)
        end
    end
end
println(n, " bodies"); for k in sort(collect(keys(where_))); println(rpad(k, 46), join(first(sort(collect(where_[k])), 5), ", ")); end
println("run-time calls: ", sum(values(dyn); init = 0), " in ", length(dyn), " functions"); for (k, v) in first(sort(collect(dyn); by = last, rev = true), 40); print(k, " ", v, "; "); end; println()
