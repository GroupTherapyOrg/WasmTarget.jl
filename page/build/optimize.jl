# The code of this session's own inference and optimizer for the calls the training programs made, and for those that code calls in turn.
const C = Base.Compiler
const WATCH = IdDict{PName,Vector{Any}}()                    # the signatures some code was optimized by, under the name of what is called
const WATCHERS = Dict{Any,PSpec}()
of_session(@nospecialize(t)) = !occursin("Main.", string(t))
"The method instance Julia would compile for a call of these types."
function instance_for(@nospecialize(tt))
    local match = Base._which(tt; raise = false)
    match === nothing && return nothing
    local m, sp, sig = match.method, match.sparams, match.spec_types
    local wide = C.get_compileable_sig(m, sig, sp)
    if wide !== nothing && wide !== sig
        sig = wide; (_, sp) = ccall(:jl_type_intersection_with_env, Any, (Any, Any), sig, m.sig)::Core.SimpleVector
    end
    return C.specialize_method(m, sig, sp)
end
name_called(@nospecialize(sig)) = (local f = unwrap_all(unwrap_all(sig).params[1]); f isa PData ? f.name : f isa PTypeOf && unwrap_all(f.T) isa PData ? unwrap_all(f.T).name : NAMES.any.name)
function watch!(s::PSpec)
    isempty(s.callers) && push!(get!(() -> Any[], WATCH, name_called(s.types)), s)
end
"1.14's builtins of a binding's partition, as those of its module and name."
function by_name(@nospecialize(s))
    s isa Expr || return s
    if s.head === :(=)                                       # a global is written: optimized code has no other names
        local to = s.args[1]
        while to isa Core.BindingPartition; to = to.next; end
        to isa Core.Binding && (to = to.globalref)
        return Expr(:call, Core.setglobal!, (to::GlobalRef).mod, QuoteNode(to.name), s.args[2])
    end
    s.head === :call && length(s.args) > 1 || return s
    local f, p = s.args[1], s.args[2]
    while f isa Core.BindingPartition || f isa Core.Binding; f = f isa Core.Binding ? f.globalref : f.next; end
    f isa GlobalRef && (f = getglobal(f.mod, f.name))
    f isa Core.Builtin && endswith(string(nameof(f)), "_partition") || return s
    p isa QuoteNode && (p = p.value)
    while p isa Core.BindingPartition; p = p.next; end
    local r = p isa Core.Binding ? p.globalref : p::GlobalRef
    local n = nameof(f)
    n === :isdefinedglobal_partition && return Expr(:call, Core.isdefinedglobal, r.mod, QuoteNode(r.name), true, s.args[3:end]...)
    n === :getglobal_partition && return Expr(:call, Core.getglobal, r.mod, QuoteNode(r.name), s.args[3:end]...)
    n === :setglobal_partition && return Expr(:call, Core.setglobal!, r.mod, QuoteNode(r.name), s.args[3:end]...)
    return Expr(:call, getglobal(Core, Symbol(chopsuffix(string(n), "_partition"), n === :setglobalonce_partition ? "!" : "!")), r.mod, QuoteNode(r.name), s.args[3:end]...)
end
refused(o::Op)::Bool = o.code == O_REFUSED && o.x isa String && startswith(o.x, "a page cannot") || any(refused, o.args)
"Each function of Julia's compiler that this Julia comes with compiled, for the types it was compiled for."
function compiler_instances()::Vector{Core.MethodInstance}
    local mods, work = Set{Module}([C]), Module[C]
    while !isempty(work)
        local m = pop!(work)
        for n in names(m; all = true)
            isdefined(m, n) || continue
            local x = getglobal(m, n)
            x isa Module && parentmodule(x) === m && !(x in mods) && (push!(mods, x); push!(work, x))
        end
    end
    local out = Core.MethodInstance[]
    Base.visit(Core.methodtable) do m
        m isa Method && m.module in mods && for mi in Base.specializations(m); isdefined(mi, :cache) && push!(out, mi); end
    end
    return out
end
function optimize!()
    page_display!()
    local work, asked = Core.MethodInstance[], IdDict{Any,Bool}()
    local add!(mi) = mi isa Core.MethodInstance && mi.def isa Method && of_session(mi.specTypes) && of_session(mi.def.module) && !haskey(asked, mi) && (asked[mi] = true; push!(work, mi))
    Trainer.keep_calls!()
    for bucket in values(Trainer.MADE), c in bucket
        # (a type is passed as itself, which 1.14 tells from the types equal to it)
        local tt = try; Tuple{Any[t isa Trainer.PTypeOf ? Core.TypeEgal{Trainer.native_of(t.T)} : Trainer.native_of(t) for t in c.types]...}; catch; continue; end
        of_session(tt) && add!(instance_for(tt))
    end
    get(ENV, "IMAGE_COMPILER", "1") == "1" && foreach(add!, compiler_instances())
    local trained, n, no = length(work), 0, 0
    local at = 0
    LIFTING_CODE[] = true
    while at < length(work)
        local mi = work[at+=1]
        local src = C.typeinf_code(C.NativeInterpreter(Base.get_world_counter()), mi, true)
        src isa Core.CodeInfo || (no += 1; continue)
        haskey(LIFTED_METHODS, mi.def) || (no += 1; continue)
        local code = compile_code(Any[lift_object(by_name(s)) for s in src.code], copy(src.slotnames))
        any(refused, code.ops) && (no += 1; continue)
        local spec = lift_spec(mi)
        spec.code = code; n += 1
        local m = spec.method
        m.specs === nothing && (m.specs = Any[]); push!(m.specs, spec)
        for (sig, callee) in C.ForwardToBackedgeIterator(src.edges isa Core.SimpleVector ? src.edges : Core.svec())
            callee isa Core.Binding && continue
            local w = if sig === nothing
                lift_spec(callee)
            else
                callee isa Core.MethodInstance && (local s = lift_spec(callee); watch!(s); push!(s.callers, spec))
                get!(() -> PSpec(nothing, lift(sig), Any[], nothing, Any[], true), WATCHERS, sig)
            end
            watch!(w); push!(w.callers, spec)
        end
        get(ENV, "IMAGE_CLOSURE", "1") == "1" && for s in src.code
            s isa Expr && s.head === :(=) && (s = s.args[2])
            s isa Expr && s.head === :invoke && add!(s.args[1] isa Core.CodeInstance ? Base.get_ci_mi(s.args[1]) : s.args[1])
        end
    end
    LIFTING_CODE[] = false
    println(trained, " calls trained, ", n, " bodies, ", no, " without, ", sum(length(m.specs) for m in values(LIFTED_METHODS) if m.specs !== nothing; init = 0), " kept, ", length(LIFTED_SPECS), " instances")
end
