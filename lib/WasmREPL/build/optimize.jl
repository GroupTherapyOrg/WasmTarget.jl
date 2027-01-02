# The code of this session's own inference and optimizer for the calls the training programs made, and for those that code calls in turn.
const C = Base.Compiler
const WATCH = IdDict{PName,Vector{Any}}()                    # the signatures some code was optimized by, under the name of what is called
const WATCHERS = Dict{Any,PSpec}()
"Whether nothing in a type, or a module, is of `Main`, where this runtime and the training programs are."
of_session(m::Module) = m === Main || Base.moduleroot(m) !== Main
const OF_SESSION = IdDict{Any,Bool}()
of_session(@nospecialize(t)) = get!(() -> names_no_main(t), OF_SESSION, t)::Bool
function names_no_main(@nospecialize(t))::Bool
    t isa DataType && return Base.moduleroot(t.name.module) !== Main && all(of_session, t.parameters)
    t isa Union && return of_session(t.a) && of_session(t.b)
    t isa UnionAll && return of_session(t.var) && of_session(t.body)
    t isa TypeVar && return of_session(t.lb) && of_session(t.ub)
    t isa Core.TypeofVararg && return (!isdefined(t, :T) || of_session(t.T)) && (!isdefined(t, :N) || of_session(t.N))
    t isa Type && return !occursin("Main.", string(t))
    return Base.moduleroot(typeof(t).name.module) !== Main && !(t isa Module && !of_session(t))
end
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
    p isa Core.Binding || p isa GlobalRef || return Expr(:partition_of_run_time, s.args...)      # (refused: the method's own code answers)
    local r = p isa Core.Binding ? p.globalref : p
    local n = nameof(f)
    n === :isdefinedglobal_partition && return Expr(:call, Core.isdefinedglobal, r.mod, QuoteNode(r.name), true, s.args[3:end]...)
    n === :getglobal_partition && return Expr(:call, Core.getglobal, r.mod, QuoteNode(r.name), s.args[3:end]...)
    n === :setglobal_partition && return Expr(:call, Core.setglobal!, r.mod, QuoteNode(r.name), s.args[3:end]...)
    return Expr(:call, getglobal(Core, Symbol(chopsuffix(string(n), "_partition"), n === :setglobalonce_partition ? "!" : "!")), r.mod, QuoteNode(r.name), s.args[3:end]...)
end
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
"Keep what this session's inference says of an instance."
function answer!(spec::PSpec, mi::Core.MethodInstance)::Bool
    local ci = C.typeinf_ext(C.NativeInterpreter(Base.get_world_counter()), mi, C.SOURCE_MODE_NOT_REQUIRED)
    ci isa Core.CodeInstance && isdefined(ci, :rettype) || return false
    local has = isdefined(ci, :rettype_const)
    local said = Any[lift(ci.rettype), lift(ci.exctype), has, has ? lift_object(ci.rettype_const) : nothing, ci.ipo_purity_bits, C.use_const_api(ci)]
    local src = isdefined(ci, :inferred) ? ci.inferred : nothing
    src isa String && (src = ccall(:jl_ir_inlining_cost, UInt16, (Any,), src) == 0xffff ? nothing : Base._uncompressed_ir(ci, src))
    src isa Core.CodeInfo && src.inlining_cost != 0xffff || (src = nothing)
    if src !== nothing
        local code = compile_code(Any[lift_object(by_name(s)) for s in src.code], copy(src.slotnames))
        for (i, s) in enumerate(src.code); s isa Core.PiNode && (code.ops[i] = op(O_PI, lift_object(s.typ), Op[code.ops[i]])); end
        if !any(refused, code.ops) && src.ssavaluetypes isa Vector{Any}
            spec.answer = Answer(said, code, Any[lift_object(t) for t in src.ssavaluetypes], Any[Int(x) for x in src.ssaflags], Any[String(copy(src.slotflags)), Int(src.nargs), src.propagate_inbounds, src.has_fcall,
                src.nospecializeinfer, src.isva, Int(src.inlining), Int(src.constprop), Int(src.purity), Int(src.inlining_cost)])
            return true
        end
    end
    spec.answer = Answer(said, nothing, Any[], Any[], Any[])
    return true
end
"What the generator of the page's functions reads of a statement's type: nothing of one that many types could be."
function kept_type(@nospecialize(t))
    t isa PObj && t.type.name.name === :Const && (t = type_of(t.f[1]))
    t = wide(t)
    return t isa PData && concrete(t) ? t : nothing
end
const SPEC_TYPES = IdDict{Any,Vector{Any}}()                 # of the statements of each piece of optimized code
function optimize!()
    page_display!()
    local work, asked = Core.MethodInstance[], IdDict{Any,Bool}()
    local add!(mi) = mi isa Core.MethodInstance && mi.def isa Method && of_session(mi.specTypes) && of_session(mi.def.module) && !haskey(asked, mi) && (asked[mi] = true; push!(work, mi))
    Trainer.keep_calls!()
    for bucket in values(Trainer.MADE), c in bucket
        # (a type is passed as itself, which 1.14 tells from the types equal to it)
        local tt = try; Tuple{Any[Trainer.native_of(t) for t in c.types]...}; catch; continue; end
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
        src.ssavaluetypes isa Vector{Any} && (SPEC_TYPES[spec] = Any[kept_type(lift_object(t)) for t in src.ssavaluetypes])
        push!(AHEAD_WORK, (spec, src, mi))
        local m = spec.method
        m.specs === nothing && (m.specs = Any[]); push!(m.specs, spec)
        for (sig, callee) in C.ForwardToBackedgeIterator(src.edges isa Core.SimpleVector ? src.edges : Core.svec())
            callee isa Core.Binding && continue
            local named = callee isa Core.MethodInstance     # (by `invoke`, where there are types too)
            local w = if sig === nothing
                lift_spec(callee)
            else
                callee isa Core.MethodInstance && (local s = lift_spec(callee); watch!(s); push!(s.callers, spec))
                get!(() -> PSpec(nothing, lift(sig), named ? Any[:invoke] : Any[], nothing, Any[], true), WATCHERS, (sig, named))
            end
            watch!(w); push!(w.callers, spec)
        end
        answer!(spec, mi)
        get(ENV, "IMAGE_CLOSURE", "1") == "1" && for s in src.code
            s isa Expr && s.head === :(=) && (s = s.args[2])
            s isa Expr && s.head === :invoke && add!(s.args[1] isa Core.CodeInstance ? Base.get_ci_mi(s.args[1]) : s.args[1])
        end
    end
    local more, seen = 0, 0                                  # what the code called, and what that inlines in turn
    while get(ENV, "IMAGE_ANSWERS", "1") == "1" && seen < length(LIFTED_SPECS)
        local all_ = collect(LIFTED_SPECS); seen = length(all_)
        for (mi, spec) in all_; spec.answer === nothing && of_session(mi.specTypes) && answer!(spec, mi) && (more += 1); end
    end
    println(count(s -> s.answer !== nothing, values(LIFTED_SPECS)), " answers, ", count(s -> s.answer !== nothing && s.answer.code !== nothing, values(LIFTED_SPECS)), " with code to inline, ", more, " of them of calls without their own")
    LIFTING_CODE[] = false
    println(trained, " calls trained, ", n, " bodies, ", no, " without, ", sum(length(m.specs) for m in values(LIFTED_METHODS) if m.specs !== nothing; init = 0), " kept, ", length(LIFTED_SPECS), " instances")
end
