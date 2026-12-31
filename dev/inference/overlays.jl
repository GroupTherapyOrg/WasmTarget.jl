include("interp.jl"); using .PageCompiler: Interp, optimized
Base.Experimental.@overlay W.EXT_METHOD_TABLE CC.verify_ir(ir::CC.IRCode, print::Bool, allow_frontend_forms::Bool, 𝕃ₒ::CC.AbstractLattice, mi::Union{Nothing,Core.MethodInstance}) = nothing
Base.Experimental.@overlay W.EXT_METHOD_TABLE CC.finish!(interp::CC.AbstractInterpreter, mi::Core.MethodInstance, ci::Core.CodeInstance, src::Core.CodeInfo) = throw(ArgumentError("code with no inference"))
# The compiler calls functions while it compiles, and asks constants of any type for their fields. Julia's runtime answers both by a value's
# own header (jl_f__call_in_world_total, jl_f_tuple, jl_f_nfields, jl_f_isdefined, jl_f_getfield); here the page's runtime does, through one
# function: `call_total`, a call of a function it holds. Each definition below is Julia's own text with that expression changed, read from
# the sources Julia ships, so a Julia whose text differs is an error here and not another answer.
@noinline call_total(world::UInt, @nospecialize(f), args::Vector{Any})::Any = ccall(:page_call_total, Any, (UInt, Any, Any), world, f, args)
Core.eval(CC, quote
    const page_call_total = $call_total
    struct PageTask; work::Any; end
    page_push!(v::Vector{Any}, @nospecialize(f)) = push!(v, PageTask(f))
    page_stored_inline(@nospecialize(T)) = ccall(:jl_stored_inline, Cint, (Any,), T) != Cint(0)
    # a type made of a list of parameters, Julia's jl_f_apply_type
    page_type(@nospecialize(head), ps::Union{Vector{Any},SimpleVector}) = (v = Any[head]; for p in ps; push!(v, p); end; page_call_total(UInt(1), Core.apply_type, v))
    page_type(@nospecialize(head), @nospecialize(first), ps::Union{Vector{Any},SimpleVector}) = (v = Any[head, first]; for p in ps; push!(v, p); end; page_call_total(UInt(1), Core.apply_type, v))
    # a type function of five arguments or more: past six only those of any number are, and none of them reads how many it was given
    function page_tfunc(@nospecialize(tfunc), 𝕃, v::Vector{Any})
        length(v) == 5 && return tfunc(𝕃, v[1], v[2], v[3], v[4], v[5])
        return tfunc(𝕃, v[1], v[2], v[3], v[4], v[5], v[6])
    end
    page_mustalias(a::MustAlias, @nospecialize(vartyp), @nospecialize(fldtyp)) = MustAlias(a.slot, a.ssadef, vartyp, a.fldidx, fldtyp)
    page_mustalias(a::InterMustAlias, @nospecialize(vartyp), @nospecialize(fldtyp)) = InterMustAlias(a.slot, vartyp, a.fldidx, fldtyp)
    page_nfields(@nospecialize(x))::Int = page_call_total(UInt(1), nfields, Any[x])::Int
    page_isdefined(@nospecialize(x), i::Union{Int,Symbol})::Bool = page_call_total(UInt(1), isdefined, Any[x, i])::Bool
    page_getfield(@nospecialize(x), i::Union{Int,Symbol}) = page_call_total(UInt(1), getfield, Any[x, i])
end)
const CHANGES = [
    "abstractinterpretation.jl" => ["Tuple{ft, unwrapped.parameters...}" => "page_type(Tuple, ft, unwrapped.parameters)",
        "Tuple{ft, nargtype.parameters...}" => "page_type(Tuple, ft, nargtype.parameters)",
        "Tuple{Tuple, ocargsig′.parameters...}" => "page_type(Tuple, Tuple, ocargsig′.parameters)",
        "allocatedinline(ft)" => "page_stored_inline(ft)",
        "push!(sv.tasks, " => "page_push!(sv.tasks, ",
        "Core._call_in_world_total(world, f, args...)" => "page_call_total(world, f, args)",
        "Core._call_in_world_total(get_world_counter(), method.recursion_relation, method, callee_method2, sig, frame_instance(frame).specTypes)" =>
            "page_call_total(get_world_counter(), method.recursion_relation, Any[method, callee_method2, sig, frame_instance(frame).specTypes])::Bool",
        # (tuple types, by the checks above them)
        "Tuple{ft, argtype.parameters...}" => "page_type(Tuple, ft, (argtype::DataType).parameters)"],
    # (two values of any type, put one after the other and not in a tuple first)
    "stmtinfo.jl" => ["edgeᵢ === edge.def.def" => "edgeᵢ === (edge.def::MethodInstance).def",
        "@assert edge.def.def === info.results[i].method" => "@assert (edge.def::MethodInstance).def === info.results[i].method",
        "push!(edges, edge, target)" => "(push!(edges, edge); push!(edges, target))"],
    # (the queue of closures, a vector of Any, holds each in a struct: the WorkThunk that Compiler/src/types.jl:3 has as a comment)
    "inferencestate.jl" => ["push!(sv.tasks, " => "page_push!(sv.tasks, ", "completed = task(sv.interp, sv)" => "completed = (task::PageTask).work(sv.interp, sv)"],
    "typeinfer.jl" => ["push!(caller.tasks, " => "page_push!(caller.tasks, "],
    "ssair/irinterp.jl" => ["Core._call_in_world_total(world, invoke, callee, target, args...)" => "page_call_total(world, invoke, pushfirst!(args, callee, target))"],
    "tfuncs.jl" => ["isbitsunion(T)" => "page_stored_inline(T)",
        "return tfunc(𝕃ᵢ, argtypes...)" => "return page_tfunc(tfunc, 𝕃ᵢ, argtypes)",
        "sty.name.n_uninitialized == 0" => "(sty::DataType).name.n_uninitialized == 0",
        "apply_type(headtype, tparams...)" => "page_type(headtype, tparams)",
        "Tuple{params...}" => "page_type(Tuple, params)::Type",
        "Tuple{ft, unwrapped.parameters...}" => "page_type(Tuple, ft, unwrapped.parameters)",
        "Const(isdefined(arg1.val, idx))" => "Const(page_isdefined(arg1.val, idx))", "nfields(x.val)" => "page_nfields(x.val)", "nfields(sv)" => "page_nfields(sv)",
        "t = lbt == ubt ?" => "t = (lbt::Type) == (ubt::Type) ?",
        "nfields(type_parameter(x))" => "page_nfields(type_parameter(x))", "tuple(collect_const_args(argtypes, 1)...)" => "page_call_total(UInt(1), tuple, collect_const_args(argtypes, 1))",
        "f(argvals[1], argvals[2], argvals[3])" => "page_call_total(UInt(1), f, argvals)", "f(argvals[1], argvals[2])" => "page_call_total(UInt(1), f, argvals)",
        "f(argvals[1])" => "page_call_total(UInt(1), f, argvals)", "f(argvals...)" => "page_call_total(UInt(1), f, argvals)"],
    "typelattice.jl" => ["nfields(a.val)" => "page_nfields(a.val)", "isdefined(a.val, i)" => "page_isdefined(a.val, i)", "getfield(a.val, i)" => "page_getfield(a.val, i)",
        "isdefined(c.val, i)" => "page_isdefined(c.val, i)"],
    # (whether two types are one object)
    # (what an opaque closure holds is compared where either answer returns false)
    "typelimits.jl" => ["typea.env == typeb.env" => "typea.env === typeb.env",
        "return update_mustalias(typea; vartyp, fldtyp)" => "return page_mustalias(typea, vartyp, fldtyp)",
        "Tuple{Q...}" => "page_type(Tuple, Q)::Type",
        "Union{types...}" => "page_type(Union, types)::Type",
        "wr{p...}" => "page_type(wr, p)::Type",
        "Tuple{p...}" => "page_type(Tuple, p)::Type",
        "pointer_from_objref(typea) === pointer_from_objref(typeb)" => "typea === typeb", "nfields(t.val)" => "page_nfields(t.val)"],
    "utilities.jl" => ["1:nfields(x)" => "1:page_nfields(x)", "isdefined(x, i) ||" => "page_isdefined(x, i) ||", "f = getfield(x, i)" => "f = page_getfield(x, i)"],
    "typeutils.jl" => ["Tuple{resize!(types, nt)...}" => "page_type(Tuple, resize!(types, nt))::Type",
        "Union{ta...}" => "page_type(Union, ta)::Type",
        "Tuple{ta...}" => "page_type(Tuple, ta)::Type",
        "Tuple{t...}" => "page_type(Tuple, t)::Type"],
    "ssair/inlining.jl" => ["isa(e.args[1], Expr) && e.args[1].head === :static_parameter" => "isa(e.args[1], Expr) && (e.args[1]::Expr).head === :static_parameter",
        "Tuple{ft, unwrap_unionall(argtyps).parameters...}" => "page_type(Tuple, ft, (unwrap_unionall(argtyps)::DataType).parameters)::Type"],
    "ssair/slot2ssa.jl" => ["Pair{Any, Any}(stmt.val, idef)" => "Pair{Any, Any}((stmt::PiNode).val, idef)"],
]
for (file, changes) in CHANGES
    text = read(joinpath(Sys.BINDIR, "..", "share", "julia", "Compiler", "src", file), String)
    used = Set{String}(); pos = 1
    while pos <= ncodeunits(text)
        from = pos
        ex, pos = Meta.parse(text, pos; raise = true, mod = CC)
        t = text[from:prevind(text, pos)]
        any(c -> occursin(first(c), t), changes) || continue
        for (a, b) in changes; occursin(a, t) && (push!(used, a); t = replace(t, a => b)); end
        d = Meta.parse(strip(t))
        while Meta.isexpr(d, :macrocall)
            d = d.args[1] in (Symbol("@nospecs"), Symbol("@nospecializeinfer")) ? macroexpand(CC, d; recursive = false) : d.args[end]
        end
        while Meta.isexpr(d, :block); d = only(filter(x -> !(x isa LineNumberNode), d.args)); end
        Core.eval(CC, Expr(:macrocall, GlobalRef(Base.Experimental, Symbol("@overlay")), LineNumberNode(1, Symbol(file)), W.EXT_METHOD_TABLE, d))
    end
    for (a, _) in changes; a in used || error("$file no longer holds $a"); end
end
# which builtin a call is of, told by the function and not by its type's one value
let text = read(joinpath(Sys.BINDIR, "..", "share", "julia", "Compiler", "src", "ssair", "EscapeAnalysis.jl"), String)
    from = first(findfirst("function escape_call!(astate::AnalysisState, pc::Int, args::Vector{Any})", text)); own = text[from:last(findnext("\nend\n", text, from))]
    count("escape_builtin!(f, astate, pc, args)", own) == 1 || error("EscapeAnalysis.jl calls escape_builtin! elsewhere")
    Core.eval(CC.EscapeAnalysis, quote
        const page_quiet = Any[isa, typeof, Core.sizeof, ===, Core.donotdelete, isdefined, throw, Core.throw_methoderror]
        page_builtin!(@nospecialize(f), astate::AnalysisState, pc::Int, args::Vector{Any}) = any(g -> g === f, page_quiet) ? false : f === ifelse ? escape_builtin!(ifelse, astate, pc, args) :
            f === typeassert ? escape_builtin!(typeassert, astate, pc, args) : f === tuple ? escape_builtin!(tuple, astate, pc, args) : f === getfield ? escape_builtin!(getfield, astate, pc, args) :
            f === setfield! ? escape_builtin!(setfield!, astate, pc, args) : f === Core.finalizer ? escape_builtin!(Core.finalizer, astate, pc, args) : missing
    end)
    length(methods(CC.EscapeAnalysis.escape_builtin!)) == 15 || error("EscapeAnalysis.jl has other builtins now: $(length(methods(CC.EscapeAnalysis.escape_builtin!)))")
    Core.eval(CC.EscapeAnalysis, Expr(:macrocall, GlobalRef(Base.Experimental, Symbol("@overlay")), LineNumberNode(1, Symbol("EscapeAnalysis.jl")), W.EXT_METHOD_TABLE,
        Meta.parse(replace(own, "escape_builtin!(f, astate, pc, args)" => "page_builtin!(f, astate, pc, args)"))))
end
# the text of code and of types in the messages of the compiler's own bugs: their kind alone
Base.Experimental.@overlay W.EXT_METHOD_TABLE Base.show(io::IO, x::Expr) = print(io, "Expr(", x.head, ")")
Base.Experimental.@overlay W.EXT_METHOD_TABLE Base.show_unquoted(io::IO, @nospecialize(x), indent::Int, prec::Int) = print(io, "...")
Base.Experimental.@overlay W.EXT_METHOD_TABLE Base.show(io::IO, x::Core.MethodInstance) = print(io, "a MethodInstance")
Base.Experimental.@overlay W.EXT_METHOD_TABLE Base.show(io::IO, x::Core.CodeInstance) = print(io, "a CodeInstance")
Base.Experimental.@overlay W.EXT_METHOD_TABLE Base.show(io::IO, x::Core.DebugInfo) = print(io, "a DebugInfo")
Base.Experimental.@overlay W.EXT_METHOD_TABLE Base.show(io::IO, src::Core.CodeInfo; debuginfo::Symbol = :source) = print(io, "CodeInfo(...)")
Base.Experimental.@overlay W.EXT_METHOD_TABLE Base.print_partition(io::IO, partition::Core.BindingPartition) = print(io, "a partition")
Base.Experimental.@overlay W.EXT_METHOD_TABLE Base.show(io::IO, @nospecialize(x::Type)) = print(io, "a type")
h(x::Int64) = x + 1
const MI = Base.method_instance(h, (Int64,)); const NOW = Base.get_world_counter()
infer()::Int64 = (ci = optimized(Interp(NOW), MI); ci isa Core.CodeInstance ? 1 : 0)
println("native ", infer())
root() = infer()
