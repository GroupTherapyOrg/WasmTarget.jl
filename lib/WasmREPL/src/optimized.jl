# Julia's optimized code. Native Julia runs Base as its system image holds it, inferred, inlined and optimized; this is that code for the
# calls the image was trained on, run by the interpreter as julia/src/interpreter.c runs it. What it was optimized by may change: a new
# method can take a call it settled. The signatures it counted on are in the image (`Core.CodeInstance.edges`), and a method that meets
# one drops the code of whoever counted on it, as julia/src/gf.c jl_method_table_activate does; the method's own code then answers.

fill_code(l::Lazy, ::PSpec) = err(:ErrorException, "code of no image")
function spec_code(s::PSpec)::PCode
    local c = s.code
    c isa PCode && (c.types_at > 0 && warm!(s, c); return c)
    return s.code = fill_code(c::Lazy, s)::PCode
end
"After how much work the image's own optimized code becomes a function: inference had its say as the image was made, so all it costs is writing it."
const WARM_AT = Ref(0)
function warm!(s::PSpec, c::PCode)::Nothing
    c.runs += 1
    c.runs >= WARM_AT[] && WARM_AT[] > 0 && s.types isa PData || return nothing
    local at = c.types_at
    c.types_at = 0                                           # (asked once)
    make_fast!(c, image_types(at, c.types_in), arguments(s.method::PMethod, s.types::PData), s)
    return nothing
end
fill_specs(l::Lazy) = Any[]
specs_of(m::PMethod)::Vector{Any} = (local s = m.specs; s === nothing ? NO_SPECS : s isa Lazy ? (m.specs = fill_specs(s)) : s)::Vector{Any}
callers_of(s::PSpec)::Vector{Any} = (local c = s.callers; c === nothing ? NO_SPECS : c isa Lazy ? (s.callers = fill_specs(c)) : c)::Vector{Any}
const NO_SPECS = Any[]
"The optimized code of a method that a call with arguments of these types may run."
function find_spec(m::PMethod, ts::Vector{Any})::Union{Nothing,PSpec}
    local specs = specs_of(m)
    isempty(specs) && return nothing
    for s in specs
        s = s::PSpec
        holds(s) && s.types isa PData && same_types((s.types::PData).params, ts) && return s
    end
    local tt = tuple_type(copy(ts))
    for s in specs
        s = s::PSpec
        holds(s) && subtype(tt, s.types) && return s
    end
    return nothing
end
"A call whose method Julia's optimizer settled."
run_spec(s::PSpec, a::Vector{Any}) = finish(enter_spec(s, a))
function enter_spec(s::PSpec, a::Vector{Any})
    local m = s.method::PMethod
    local ps = s.sparams
    if any(p -> p isa PVar || p isa PSvec, ps)               # (values that only the arguments tell)
        ps = subtype_env(tuple_type(Any[call_type(x) for x in a]), m.sig)[2]
    end
    holds(s) && return enter_code(m, spec_code(s), a, ps, true)
    return enter_method(m, a, ps)
end

"The values the `phi`s at `to` take, coming from the statement `from` (`eval_phi`); where the code goes on."
function take_phis!(fr::Frame, from::Int, to::Int)::Int
    local ops = fr.code.ops
    local ip, final = to, to - 1
    while ip <= length(ops)
        local c = ops[ip].code
        c == O_PHI ? (final = ip) : c == O_CONST || c == O_GLOBAL || break
        ip += 1
    end
    if final == to                                           # one, as most are
        local o = ops[to]; local edge = 0
        for j in eachindex(o.args); o.args[j].b == from && (edge = j; break); end
        if edge > 0
            local v = o.args[edge]
            v.code == O_REFUSED || v.code == O_SSA && !isassigned(fr.ssa, v.a) && return to + 1
            local x = value(v, fr)
            x isa Undef || (fr.ssa[to] = x)
            return to + 1
        end
    end
    local n = final - to + 1
    local start = to - 1                                     # the statement before the first of them
    local vals = Vector{Any}(undef, n)
    local i = 0
    while i < n
        local o = ops[start+i+1]
        if o.code != O_PHI
            vals[i+=1] = value(o, fr)
            continue
        end
        local edge, closest = 0, start
        for j in eachindex(o.args)
            local e = o.args[j].b
            if e == from
                edge == 0 && (edge = j)
            elseif closest < e < start + i + 1
                edge = j; closest = e                        # a branch fallen through since, which is nearer
            end
        end
        local k = closest - start
        if k > 0                                             # a block that begins among them: those before it are done
            for j in 1:k; vals[j] isa Undef || (fr.ssa[start+j] = vals[j]); end
            for j in k+1:i; vals[j-k] = vals[j]; end
            from = closest; i -= k; start += k; n -= k
        end
        local v = edge == 0 ? NOTHING_OP : o.args[edge]
        # (one never set is passed on so: another value says whether it may be read)
        vals[i+=1] = edge == 0 || v.code == O_REFUSED || v.code == O_SSA && !isassigned(fr.ssa, v.a) ? UNDEF : value(v, fr)
    end
    for j in 1:n; vals[j] isa Undef || (fr.ssa[start+j] = vals[j]); end
    return final + 1
end
function phi_values(edges::Vector{Any}, values::Vector{Any})::Vector{Op}
    local out = Op[]
    for i in eachindex(edges)
        local v = values[i] isa Undef ? op(O_REFUSED) : operand(values[i])
        push!(out, Op(v.code, v.a, Int(edges[i]::Int32), v.x, v.args))
    end
    return out
end

# ---- when a method is added -----------------------------------------------------------------------------------------------------

"For each function's name, by its number, the signatures that code was optimized by."
const WATCHED = Dict{UInt,Any}()
function watched(n::PName)::Vector{Any}
    local w = get(WATCHED, n.id, nothing)
    w === nothing && return NO_SPECS
    return (w isa Lazy ? (WATCHED[n.id] = fill_specs(w)) : w)::Vector{Any}
end
function drop!(s::PSpec)::Nothing
    s.valid || return nothing
    s.valid = false
    local k = whole_of(s)
    k > 0 && host_state(k % Int32, Int32(2))
    of_image(s) || (s.code = nothing)
    s.answer = nothing
    if s.method !== nothing                                  # what was inferred of the instance goes with it
        local mi = find_instance(s.method::PMethod, s.types)
        local c = mi === nothing ? nothing : mi.f[MI_CACHE]
        while c isa PObj; c.f[CI_MAX]::UInt64 == typemax(UInt64) && (c.f[CI_MAX] = now() - UInt64(1)); c = c.f[CI_NEXT]; end
    end
    for c in callers_of(s); drop!(c); end
    return nothing
end
"The same for an answer of the page's own inference (gf.c invalidate_code_instance)."
function drop!(ci::PObj)::Nothing
    ci.f[CI_MAX]::UInt64 == typemax(UInt64) || return nothing
    ci.f[CI_MAX] = now() - UInt64(1)
    local s = known_spec(instance_in(ci))
    s === nothing || drop!(s)
    return nothing
end
"The same for all that was made of a method."
function drop!(m::PMethod)::Nothing
    for s in specs_of(m); drop!(s::PSpec); end
    for mi in m.instances
        local c = (mi::PObj).f[MI_CACHE]
        while c isa PObj; drop!(c); c = c.f[CI_NEXT]; end
    end
    return nothing
end
"Drop the code that counted on calls which a new method of this signature may take."
function drop_specs!(@nospecialize(f), @nospecialize(sig))::Nothing
    isempty(WATCHED) && return nothing
    local n = f isa PData ? f.name : f isa PTypeOf && unwrap_all(f.T) isa PData ? (unwrap_all(f.T)::PData).name : nothing
    if n === nothing || n.abstract && f isa PData            # a method of many functions
        for k in collect(keys(WATCHED)); drop_met!((WATCHED[k] isa Lazy ? (WATCHED[k] = fill_specs(WATCHED[k])) : WATCHED[k])::Vector{Any}, sig); end
    else
        drop_met!(watched(n), sig)
        drop_met!(watched(NAMES.any.name), sig)              # (calls of what no name says)
    end
    return nothing
end
function drop_met!(watch, @nospecialize(sig))::Nothing
    for s in watch::Vector{Any}
        s = s::PSpec
        (names_method(s) ? subtype(s.types, sig) : meet(s.types, sig) !== BOTTOM) || continue
        # (the method it calls stays the one that is called: gf.c jl_method_table_activate's `morespec`)
        s.method === nothing || !more_specific((s.method::PMethod).sig, sig) || continue
        for c in callers_of(s); drop!(c); end
        s.callers = nothing
    end
    filter!(s -> callers_of(s::PSpec) !== NO_SPECS, watch)
    return nothing
end

# ---- what Julia's compiler makes in the page ---------------------------------------------------------------------------------------

"The instance a `CodeInstance` is of, or the instance itself."
instance_in(x::PObj)::PObj = x.type === cached_type() ? (x.f[CI_DEF]::PObj) : x
binding_of(p::PObj)::PBinding = (local b = p.f[4]; while b isa PObj; b = b.f[4]; end; b::PBinding)
function known_spec(mi::PObj)::Union{Nothing,PSpec}
    mi.f[MI_DEF] isa PMethod || return nothing
    for s in specs_of(mi.f[MI_DEF]::PMethod)
        s = s::PSpec
        s.valid && same_type(s.types, mi.f[MI_TYPES]) && return s
    end
    return nothing
end
"The code of an instance, or the place where it will be."
function spec_of(mi::PObj)::PSpec
    local had = known_spec(mi)
    had === nothing || return had
    local m = mi.f[MI_DEF]::PMethod
    local s = PSpec(m, mi.f[MI_TYPES], (mi.f[MI_SPARAMS]::PSvec).v, nothing, nothing, true)
    m.specs = push!(Any[x for x in specs_of(m) if (x::PSpec).valid || of_image(x::PSpec)], s)
    return s
end
"The name of the function whose calls a signature is of, `Any` for that of several functions at once: what a new method is looked up by."
function function_name(@nospecialize(sig))::PName
    sig = unwrap_all(sig)
    local f = sig isa PData && !isempty(sig.params) ? unwrap_all(sig.params[1]) : nothing
    return f isa PData ? f.name : f isa PTypeOf && unwrap_all(f.T) isa PData ? (unwrap_all(f.T)::PData).name : NAMES.any.name
end
"What is written down as code counts on a call: whoever calls `s` is dropped when a new method may take a call of these types."
function add_caller!(s::PSpec, ci::PObj)::Nothing
    local cs = callers_of(s)
    if cs === NO_SPECS
        s.callers = cs = Any[]
        local n = function_name(s.types)
        local w = watched(n)
        w === NO_SPECS ? (WATCHED[n.id] = Any[s]) : push!(w, s)
    end
    isempty(cs) || last(cs) !== ci || return nothing
    push!(cs, ci)
    return nothing
end
"A call of these types that no one method was found for (gf.c jl_method_table_add_backedge), or `invoke` with them."
signature(@nospecialize(sig), named::Bool)::PSpec = PSpec(nothing, sig, named ? Any[:invoke] : Any[], nothing, nothing, true)
"Whether these types are those of an `invoke`, whose method a new one changes only where it takes them all (gf.c _invalidate_dispatch_backedges)."
names_method(s::PSpec)::Bool = s.method === nothing && !isempty(s.sparams)
function add_signature!(@nospecialize(sig), ci::PObj, named::Bool)::Nothing
    sig isa PBottomType || add_caller!(signature(sig, named), ci)         # (no method takes arguments there are none of)
    return nothing
end
"1.14's builtins of a binding's partition, as those of its module and name."
function by_name(a::Vector{Any})::Vector{Any}
    length(a) > 1 || return a
    local f, p = a[1], a[2]
    f isa PObj && f.type === T_.GlobalRef && (f = binding_value(binding(f.f[1]::PModule, f.f[2]::Symbol)))
    f isa PBuiltin || return a
    endswith(String(f.name), "_partition") || return a
    p isa PObj && p.type === T_.QuoteNode && (p = p.f[1])
    local b = p isa PObj ? (p.type === T_.GlobalRef ? binding(p.f[1]::PModule, p.f[2]::Symbol) : binding_of(p)) : p::PBinding
    local n = String(f.name)[1:end-10]
    local quoted = PObj(T_.QuoteNode, Any[b.name])
    n == "isdefinedglobal" && return append!(Any[global_value(ROOT.Core, :isdefinedglobal), b.mod, quoted, true], a[3:end])
    return append!(Any[global_value(ROOT.Core, Symbol(n == "getglobal" ? n : n * "!")), b.mod, quoted], a[3:end])
end
refused(o::Op)::Bool = o.code == O_REFUSED && o.x isa String && startswith(o.x, "a page cannot") || any(refused, o.args)
"The types of a method's arguments, the last a tuple's where it takes any number."
arguments(m::PMethod, types::PData)::Vector{Any} = Any[m.isva && i == m.nargs || i > length(types.params) ? nothing : types.params[i] for i in 1:m.nargs]
"Take over finished code (`jl_add_codeinsts_to_jit`): the interpreter runs it where the method's own code ran."
function take_code!(ci::PObj, src::PObj)::Nothing
    ci.f[CI_INVOKE] = PPtr(T_.PtrNothing, nothing, 1)
    local mi = instance_in(ci)
    mi.f[MI_DEF] isa PMethod || return nothing
    local code = compile_code(array_elems(src.f[1]::PObj), symbols(array_elems(src.f[5]::PObj)))
    any(refused, code.ops) && return nothing
    with_lines(code, src.f[2])
    local s = spec_of(mi)
    s.code = code
    GENERATING[] && src.f[3] isa PObj && (CODE_TYPES[s] = Any[kept_type(t) for t in array_elems(src.f[3]::PObj)])
    return nothing
end
function make_code_fast!(ci::PObj, src::PObj)::Nothing
    TAGGED[] > 0 && return nothing                           # (a workload runs for its code to be written down)
    local mi = instance_in(ci)
    local s = mi.f[MI_DEF] isa PMethod ? known_spec(mi) : nothing
    s !== nothing && s.code isa PCode && src.f[3] isa PObj && mi.f[MI_TYPES] isa PData || return nothing
    local code = s.code::PCode
    code.fast == 0 && make_fast!(code, array_elems(src.f[3]::PObj), arguments(mi.f[MI_DEF]::PMethod, mi.f[MI_TYPES]::PData), s)
    return nothing
end
"After how much work a method is compiled for some types of its arguments (`run_counted`), 0 for never."
const COMPILE_AT = Ref(0)
const COMPILING = Ref(false)
"Whether a package's file is being made for others, which is no matter of the compiler's own."
generating()::Bool = GENERATING[] && !isempty(RECORDINGS) && !COMPILING[]
# Native Julia runs its inference and optimizer in the world they were compiled in (gf.c jl_typeinf_world): no method a program adds changes them. So
# the image's code that such a method made wrong for a program is still the compiler's.
const IN_COMPILER = Ref(false)
function in_world(compiler::Bool, a::Vector{Any})
    local outer = IN_COMPILER[]
    IN_COMPILER[] = compiler
    try
        return call(a)
    finally
        IN_COMPILER[] = outer
    end
end
"Whether the code is the image's own."
of_image(s::PSpec)::Bool = (local c = s.code; s.whole != 0 || c isa AtImage && c.from === IMAGE)
holds(s::PSpec)::Bool = s.code !== nothing && (s.valid || IN_COMPILER[] && of_image(s))
"Ask Julia's compiler for the code of a call (gf.c jl_compile_method_internal); the method's own code stays where it has none."
function compile_call!(c::Cached)::Union{Nothing,PSpec}
    COMPILING[] && (c.runs = 0; return nothing)
    local depth, caught, count = length(STACK), length(EXCEPTIONS), COUNTS[2]
    local nested, deep = NESTED[], depth_now()
    COMPILING[] = true
    try
        local mi = instance_for_call(tuple_type(copy(c.types)))
        mi === nothing || in_world(true, Any[global_value(global_value(ROOT.Base, :Compiler)::PModule, :typeinf_ext_toplevel), mi, now(), 0x01])
    catch e
        e isa PageThrow || rethrow()
        resize!(STACK, depth); resize!(EXCEPTIONS, caught); NESTED[] = nested; to_depth!(deep)
    finally
        COMPILING[] = false; COUNTS[2] = count
    end
    return c.spec = find_spec(c.method, c.types)
end
