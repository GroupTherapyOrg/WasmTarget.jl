# What Julia's own compiler (Base.Compiler: inference and the optimizer) asks of the runtime: a method's lowered code as the object it
# was read from, the instances of methods, and the cache of what was inferred of them (julia/src/gf.c, method.c, engine.cpp). The compiler
# itself is not written here. It runs in the page as any other Julia code.

# a method's facts, in this order: nospecialize, nospecializeinfer, constprop, purity, max_varargs, called, nkw, inlining,
# propagate_inbounds, has_fcall, its slots' flags, its statements' flags where not 0 (pairs), recursion_relation
const F_NOSPECIALIZE, F_NOSPECIALIZEINFER, F_CONSTPROP, F_PURITY, F_VARARGS, F_CALLED, F_NKW, F_INLINING, F_INBOUNDS, F_FCALL, F_SLOTS, F_STATEMENTS, F_RECURSION = 1:13
const NO_FACTS = PSvec(Any[0, false, 0, 0, 255, 0, 0, 0, false, false, "", PSvec(Any[]), nothing])
fact(m::PMethod, i::Int)::Int = Int((m.facts.v[i])::Union{Int,Bool})

"What a method's code says of the method (`jl_method_set_source`)."
function facts_of(code::PObj, nargs::Int)::PSvec
    local names = symbols(array_elems(code.f[5]::PObj)); local flags = UInt8[x::UInt8 for x in array_elems(code.f[6]::PObj)]
    local nospecialize, called = 0, 0
    for j in 1:min(nargs - 1, 8)
        names[j+1] !== Symbol("#unused#") && flags[j+1] & 64 != 0 && (called |= 1 << (j - 1))
    end
    for s in array_elems(code.f[1]::PObj)
        is_expr(s, :meta) || continue
        local xs = array_elems((s::PObj).f[2]::PObj)
        isempty(xs) && continue
        local on = xs[1] === :nospecialize
        on || xs[1] === :specialize || continue
        length(xs) == 1 && (nospecialize = on ? -1 : 0)
        for k in 2:length(xs)
            local x = xs[k]
            x isa PObj && (x.type === T_.SlotNumber || x.type === T_.Argument) || continue
            local n = (x.f[1]::Int) - 2
            0 <= n < 32 && (nospecialize = on ? nospecialize | 1 << n : nospecialize & ~(1 << n))
        end
    end
    local marked = Any[]
    for (i, x) in enumerate(array_elems(code.f[4]::PObj)); x === UInt32(0) || append!(marked, Any[i, Int(x::UInt32)]); end
    return PSvec(Any[Int(nospecialize % Int32), code.f[18]::Bool, Int(code.f[21]::UInt8), Int(code.f[22]::UInt16), 255, called, 0, Int(code.f[20]::UInt8),
        code.f[15]::Bool, code.f[16]::Bool, String(copy(flags)), PSvec(marked), nothing])
end

# ---- a method's code as `CodeInfo` ----------------------------------------------------------------------------------------------

"The statement an operation was read from."
function source_of(o::Op)
    local c = o.code
    if c == O_CONST
        o.b == 1 && return copy_ast(o.x)                               # one that says something of the code, and does nothing
        o.a == 1 && return make_expr(:boundscheck, o.b == 2 ? Any[o.x] : Any[])
        local x = o.x
        x isa Symbol && return PObj(T_.QuoteNode, Any[x])
        x isa PObj && (local t = x.type; t === T_.Expr || t === T_.QuoteNode || t === T_.SSAValue || t === T_.SlotNumber || t === T_.Argument || t === T_.GlobalRef || t === T_.GotoNode ||
            t === T_.GotoIfNot || t === T_.ReturnNode || t === T_.EnterNode || t === T_.NewvarNode || t === T_.LineNumberNode || t === T_.PiNode || t === T_.PhiNode || t === T_.PhiCNode ||
            t === T_.UpsilonNode) && return PObj(T_.QuoteNode, Any[x])
        return x
    end
    c == O_SSA && return PObj(T_.SSAValue, Any[o.a])
    c == O_SLOT && return PObj(o.b == 1 ? T_.Argument : T_.SlotNumber, Any[o.a])
    c == O_GLOBAL && return global_ref(o.x::PBinding)
    c == O_CALL && return make_expr(:call, sources_of(o.args))
    c == O_ASSIGN && return make_expr(:(=), Any[PObj(T_.SlotNumber, Any[o.a]), source_of(o.args[1])])
    c == O_GOTO && return PObj(T_.GotoNode, Any[o.a])
    c == O_IFNOT && return PObj(T_.GotoIfNot, Any[source_of(o.args[1]), o.a])
    c == O_RETURN && return PObj(T_.ReturnNode, Any[source_of(o.args[1])])
    c == O_NEW && return make_expr(:new, sources_of(o.args))
    c == O_SPLATNEW && return make_expr(:splatnew, sources_of(o.args))
    c == O_SPARAM && return make_expr(:static_parameter, Any[o.a])
    c == O_DEFINED && return make_expr(:isdefined, Any[PObj(T_.SlotNumber, Any[o.a])])
    c == O_SPDEFINED && return make_expr(:isdefined, Any[make_expr(:static_parameter, Any[o.a])])
    c == O_COPYAST && return make_expr(:copyast, sources_of(o.args))
    c == O_EXC && return make_expr(:the_exception)
    c == O_TUPLE && return make_expr(:tuple, sources_of(o.args))
    c == O_ENTER && return PObj(T_.EnterNode, Any[o.a, isempty(o.args) ? UNDEF : source_of(o.args[1])])
    c == O_LEAVE && return make_expr(:leave, sources_of(o.args))
    c == O_POPEXC && return make_expr(:pop_exception, sources_of(o.args))
    c == O_NEWVAR && return PObj(T_.NewvarNode, Any[PObj(T_.SlotNumber, Any[o.a])])
    # (what only optimized code has)
    c == O_INVOKE && return make_expr(:invoke, pushfirst!(sources_of(o.args), instance_of_spec(o.x::PSpec)))
    c == O_PI && return PObj(T_.PiNode, Any[source_of(o.args[1]), o.x])
    c == O_UNDEFCHECK && return make_expr(:throw_undef_if_not, Any[o.x, source_of(o.args[1])])
    if c == O_PHI
        # (`b` holds the statement each comes from; and only optimized code merges values, where a slot is an argument)
        local vs = Any[v.code == O_REFUSED ? UNDEF : source_of(Op(v.code, v.a, v.code == O_SLOT ? 1 : 0, v.x, v.args)) for v in o.args]
        return PObj(T_.PhiNode, Any[array_of(T_.prims[6], Any[v.b % Int32 for v in o.args]), array_of(NAMES.any, vs)])
    end
    c == O_UPSILON && return PObj(T_.UpsilonNode, Any[isempty(o.args) ? UNDEF : source_of(o.args[1])])
    if c == O_FOREIGN || c == O_FOREIGNGLOBAL
        local f = (o.x::PSvec).v
        c == O_FOREIGNGLOBAL && return make_expr(:foreignglobal, Any[f[2]])
        local by = f[1] === BY_POINTER
        return make_expr(:foreigncall, append!(Any[by ? source_of(o.args[2]) : f[2], source_of(o.args[1]), f[3], f[4], f[5]], sources_of(o.args[(by ? 3 : 2):end])))
    end
    if c == O_CFUNCTION || c == O_REFUSED
        isempty(o.args) && return PObj(T_.ReturnNode, Any[UNDEF])
        return copy_ast(last(o.args).x)                      # (the optimizer renumbers a statement in place)
    end
    err(:ErrorException, string("no statement for the operation ", c))
end
sources_of(os::Vector{Op})::Vector{Any} = (local out = Any[]; for o in os; push!(out, source_of(o)); end; out)
global_ref(b::PBinding)::PObj = PObj(T_.GlobalRef, Any[b.mod, b.name, b])
array_of(T::PData, xs::Vector{Any})::PObj = new_vector(make_type(T_.Array, Any[T, 1]), xs)
"Where the lines of a method's code would be: a page keeps none but the method's own."
no_lines(m::PMethod)::PObj = PObj(global_value(ROOT.Core, :DebugInfo)::PData, Any[m, nothing, PSvec(Any[]), ""])
lines_of(m::PMethod)::PObj = (local c = m.code; local l = c isa PCode ? c.lines : c isa Body ? c.lines : nothing; l isa PObj ? l : no_lines(m))
function code_info(m::PMethod, code::PCode)::PObj
    local n = length(code.ops)
    local flags = Any[UInt32(0) for _ in 1:n]
    local fs = m.facts.v
    local marked = (fs[F_STATEMENTS]::PSvec).v
    code === m.code && for k in 1:2:length(marked); flags[marked[k]::Int] = UInt32(marked[k+1]::Int); end
    local slots = Any[x for x in codeunits(fs[F_SLOTS]::String)]
    while length(slots) < code.nslots; push!(slots, 0x08); end
    length(slots) > code.nslots && resize!(slots, code.nslots)   # (code a generator made has slots of its own)
    return PObj(T_.CodeInfo, Any[array_of(NAMES.any, sources_of(code.ops)), code.lines isa PObj ? code.lines : no_lines(m), n, array_of(T_.prims[7], flags), array_of(T_.Symbol, Any[x for x in code.names]),
        array_of(T_.prims[3], slots), nothing, NAMES.any, nothing, nothing, UInt64(1), typemax(UInt64), nothing, UInt64(m.nargs), fs[F_INBOUNDS], fs[F_FCALL], false,
        fs[F_NOSPECIALIZEINFER], m.isva, UInt8(fact(m, F_INLINING)), UInt8(fact(m, F_CONSTPROP)), UInt16(fact(m, F_PURITY)), 0xffff])
end

# ---- the instances of a method, and what was inferred of them ---------------------------------------------------------------------

instance_type()::PData = global_value(ROOT.Core, :MethodInstance)::PData
cached_type()::PData = global_value(ROOT.Core, :CodeInstance)::PData
const MI_DEF, MI_TYPES, MI_SPARAMS, MI_BACKEDGES, MI_CACHE = 1:5
const CI_DEF, CI_OWNER, CI_NEXT, CI_MIN, CI_MAX, CI_RETTYPE, CI_EXCTYPE, CI_CONST, CI_INFERRED, CI_LINES, CI_EDGES, CI_RESULTS, CI_EFFECTS = 1:13
const CI_INVOKE, CI_SPECPTR = 19, 20
"The instance a call of these types would run, of the types it is compiled for."
function instance_for_call(@nospecialize(tt))::Union{Nothing,PObj}
    local ts = unwrap_all(tt)
    ts isa PData || return nothing
    !isempty(ts.params) || return nothing
    local found = find_method(ts.params)
    found === nothing && return nothing
    local types = compilable_sig(tt, found.sparams, found.method, false)
    types === nothing && (types = tt)
    return method_instance(found.method, types, PSvec(types === tt ? copy(found.sparams) : compiler_env(types, found.method.sig)))
end
"The instance of a method for these types of its arguments, the same one each time (`jl_specializations_get_linfo`)."
function method_instance(m::PMethod, @nospecialize(types), sparams::PSvec)::PObj
    local had = find_instance(m, types)
    had === nothing || return had
    local x = blank(instance_type())
    x.f[MI_DEF] = m; x.f[MI_TYPES] = types; x.f[MI_SPARAMS] = sparams
    push!(m.instances, x)
    return x
end
function find_instance(m::PMethod, @nospecialize(types))::Union{Nothing,PObj}
    for x in m.instances; values_egal((x::PObj).f[MI_TYPES], types) && return x; end
    return nothing
end
"An object of a type none of whose fields is set (`jl_new_struct_uninit`)."
function blank(T::PData)::PObj
    local f = Any[]
    for t in field_types(T); push!(f, t isa PData && is_bits(t) ? zero_of(t) : UNDEF); end
    return PObj(T, f)
end
function new_cached(mi::PObj, @nospecialize(owner))::PObj
    local x = blank(cached_type())
    x.f[CI_DEF] = mi; x.f[CI_OWNER] = owner; x.f[CI_MIN] = UInt64(0); x.f[CI_MAX] = UInt64(0)
    return x
end
"The instance a piece of the image's code is of."
instance_of_spec(s::PSpec)::PObj = method_instance(s.method::PMethod, s.types, PSvec(s.sparams))
fill_answer(l::Lazy) = err(:ErrorException, "an answer of no image")
"What Julia's inference said of an instance as the image was made, as the `CodeInstance` that native Julia has in its system image."
function recall!(mi::PObj)::Nothing
    local s = known_spec(mi)
    s === nothing && return nothing
    local w = s.answer
    w === nothing && return nothing
    s.answer = nothing                                       # (from here on it is in the instance's own cache)
    local a = (w isa Lazy ? fill_answer(w) : w)::Answer
    local x = new_cached(mi, nothing)
    x.f[CI_RETTYPE] = a.said[1]; x.f[CI_EXCTYPE] = a.said[2]
    a.said[3] === true && (x.f[CI_CONST] = a.said[4])
    x.f[CI_EFFECTS] = a.said[5]::UInt32; x.f[CI_MIN] = UInt64(1); x.f[CI_MAX] = typemax(UInt64)
    x.f[CI_LINES] = no_lines(s.method::PMethod); x.f[CI_EDGES] = PSvec(Any[]); x.f[CI_RESULTS] = global_value(global_value(ROOT.Base, :Compiler)::PModule, :NULL_ANALYSIS_RESULTS)
    x.f[CI_INFERRED] = a.code === nothing ? nothing : inlined_info(s.method::PMethod, a)
    if a.said[6] === true
        x.f[CI_SPECPTR] = PPtr(T_.PtrNothing, nothing, 2); x.f[CI_INVOKE] = PPtr(T_.PtrNothing, nothing, 2)
    elseif s.code !== nothing
        x.f[CI_INVOKE] = PPtr(T_.PtrNothing, nothing, 1)
    end
    x.f[CI_NEXT] = mi.f[MI_CACHE]
    mi.f[MI_CACHE] = x
    return nothing
end
function inlined_info(m::PMethod, a::Answer)::PObj
    local code = a.code::PCode
    local statements = sources_of(code.ops)
    for (i, o) in enumerate(code.ops)                        # each value stored for a handler, by the place it is stored to
        o.code == O_PHIC && (statements[i] = PObj(T_.PhiCNode, Any[array_of(NAMES.any, Any[PObj(T_.SSAValue, Any[j]) for (j, u) in enumerate(code.ops) if u.code == O_UPSILON && u.a == i])]))
    end
    local fs = a.facts
    return PObj(T_.CodeInfo, Any[array_of(NAMES.any, statements), no_lines(m), array_of(NAMES.any, copy(a.types)), array_of(T_.prims[7], Any[(x::Int) % UInt32 for x in a.flags]),
        array_of(T_.Symbol, Any[x for x in code.names]), array_of(T_.prims[3], Any[x for x in codeunits(fs[1]::String)]), nothing, a.said[1], nothing, PSvec(Any[]), UInt64(1), typemax(UInt64), nothing,
        UInt64(fs[2]::Int), fs[3], fs[4], false, fs[5], fs[6], UInt8(fs[7]::Int), UInt8(fs[8]::Int), UInt16(fs[9]::Int), UInt16(fs[10]::Int)])
end
function cached(mi::PObj, @nospecialize(owner), low::UInt64, high::UInt64)::Union{Nothing,PObj}
    owner === nothing && recall!(mi)
    local c = mi.f[MI_CACHE]
    while c isa PObj
        local rt = c.f[CI_RETTYPE]
        values_egal(c.f[CI_OWNER], owner) && c.f[CI_MIN]::UInt64 <= low && high <= c.f[CI_MAX]::UInt64 && !(rt isa Undef) && return c
        c = c.f[CI_NEXT]
    end
    return nothing
end
has_cached(mi::PObj, ci::PObj)::Bool = (local c = mi.f[MI_CACHE]; while c isa PObj; c === ci && return true; c = c.f[CI_NEXT]; end; false)
word(@nospecialize(x))::UInt64 = prim_bits(x) % UInt64
bool32(b::Bool)::Int32 = Int32(b ? 1 : 0)

struct NotOurs end
const NOT_OURS = NotOurs()
"Code good up to the last world is good from now on, and so is what it counts on (gf.c `_jl_promote_ci_to_current`)."
function promote!(c::PObj, world::UInt64)::Nothing
    c.f[CI_MAX]::UInt64 == world || return nothing
    c.f[CI_MAX] = typemax(UInt64)
    local edges = c.f[CI_EDGES]
    edges isa PSvec && for e in edges.v; e isa PObj && e.type === c.type && promote!(e, world); end
    return nothing
end
"A C function that only Julia's compiler calls."
function compiler_call(n::Symbol, a::Vector{Any})
    local rt = a[1]
    if n === :jl_specializations_get_linfo
        return method_instance(a[2]::PMethod, a[3], a[4]::PSvec)
    elseif n === :jl_method_instance_for_thunk                 # (of no method: its `def` is the module it runs in)
        local x = blank(instance_type())
        x.f[MI_DEF] = a[3]::PModule; x.f[MI_TYPES] = tuple_type(Any[]); x.f[MI_SPARAMS] = PSvec(Any[])
        return x
    elseif n === :jl_method_lookup_by_tt
        return instance_for_call(a[2])
    elseif n === :jl_specializations_lookup
        return find_instance(a[2]::PMethod, a[3])
    elseif n === :jl_uncompress_ir
        local m = a[2]::PMethod
        return code_info(m, code_of_method(m))
    elseif n === :jl_ir_nslots
        return a[2] isa String ? sizeof(a[2]) : length(array_elems((a[2]::PObj).f[5]::PObj))
    elseif n === :jl_ir_slotflag
        local i = count_of(a[3]) + 1
        return a[2] isa String ? codeunit(a[2], i) : array_elems((a[2]::PObj).f[6]::PObj)[i]
    elseif n === :jl_compress_ir
        return a[3]
    elseif n === :jl_scan_method_source_now
        a[2] isa PMethod && note_names!(a[2])
        return nothing
    elseif n === :jl_push_newly_inferred || n === :jl_typeinf_timing_end ||
           n === :jl_engine_fulfill || n === :jl_promote_mi_to_current || n === :jl_recache_method_by_type
        return nothing
    elseif n === :jl_typeinf_timing_begin
        return UInt64(0)
    elseif n === :jl_maybe_add_binding_backedge
        local b = a[2]::PBinding
        note_user!(b, a[3])
        return Int32(1)
    elseif n === :jl_method_instance_add_backedge
        a[3] === nothing || add_signature!(a[3], a[4]::PObj, true)
        add_caller!(spec_of(a[2]::PObj), a[4]::PObj)
        return nothing
    elseif n === :jl_method_table_add_backedge
        add_signature!(a[2], a[3]::PObj, false)
        return nothing
    elseif n === :jl_add_codeinsts_to_jit
        local cis, srcs = array_elems(a[2]::PObj), array_elems(a[3]::PObj)
        for i in eachindex(cis); take_code!(cis[i]::PObj, srcs[i]::PObj); end
        for i in reverse(eachindex(cis)); make_code_fast!(cis[i]::PObj, srcs[i]::PObj); end          # (those called come after their callers)
        return nothing
    elseif n === :jl_engine_reserve
        return new_cached(a[2]::PObj, a[3])
    elseif n === :jl_new_codeinst_uninit
        return new_cached(a[2]::PObj, a[3])
    elseif n === :jl_fill_codeinst
        local x = a[2]::PObj; local how = count_of(a[7])
        x.f[CI_RETTYPE] = a[3]; x.f[CI_EXCTYPE] = a[4]
        how & 2 != 0 && (x.f[CI_CONST] = a[5])
        x.f[CI_INFERRED] = a[6]; x.f[CI_MIN] = a[8]::UInt64; x.f[CI_MAX] = a[9]::UInt64; x.f[CI_EFFECTS] = a[10]::UInt32; x.f[CI_RESULTS] = a[11]
        x.f[CI_LINES] = a[15]; x.f[CI_EDGES] = a[16]
        how & 1 != 0 && (x.f[CI_SPECPTR] = PPtr(T_.PtrNothing, nothing, 2))      # (a call of it is its constant)
        return nothing
    elseif n === :jl_promote_ci_to_current
        promote!(a[2]::PObj, word(a[3]))
        return nothing
    elseif n === :jl_promote_cis_to_current
        local p = as_ptr(a[2])
        for i in 0:count_of(a[3])-1; promote!(load(p, NAMES.any, i)::PObj, word(a[4])); end
        return nothing
    elseif n === :jl_rettype_inferred
        return cached(a[3]::PObj, a[2], word(a[4]), word(a[5]))
    elseif n === :jl_mi_cache_insert
        local mi, ci = a[2]::PObj, a[3]::PObj
        ci.f[CI_NEXT] = mi.f[MI_CACHE]
        mi.f[MI_CACHE] = ci
        GENERATING[] && push!(MADE_CODE, (ci, TAGGED[] > 0))
        return nothing
    elseif n === :jl_mi_cache_has_ci
        return bool32(has_cached(a[2]::PObj, a[3]::PObj))
    elseif n === :jl_invoke_api
        return Int32(as_ptr((a[2]::PObj).f[CI_SPECPTR]).at)
    elseif n === :jl_get_ci_equiv
        return a[2]
    elseif n === :jl_method_has_root
        return Int32(0)
    elseif n === :jl_method_is_macro
        return bool32(startswith(String((a[2]::PMethod).name), "@"))
    elseif n === :jl_get_module_infer || n === :jl_get_module_compile
        return Int32(-1)
    elseif n === :jl_get_module_max_methods
        return Int32(-1)
    elseif n === :jl_istopmod
        return a[2] === ROOT.Base || a[2] === ROOT.Core || (a[2]::PModule).name === :Compiler ? 0x01 : 0x00
    elseif n === :jl_code_for_staged
        local mi = a[2]::PObj; local m = mi.f[MI_DEF]::PMethod
        return staged_info(m, unwrap_all(mi.f[MI_TYPES])::PData, (mi.f[MI_SPARAMS]::PSvec).v)
    elseif n === :jl_isa_compileable_sig
        return bool32(is_compilable(a[2], (a[3]::PSvec).v, a[4]::PMethod))
    elseif n === :jl_normalize_to_compilable_mi
        local mi = a[2]::PObj
        local m = mi.f[MI_DEF]
        m isa PMethod || return mi
        (mi.f[MI_TYPES] isa PData) || return mi
        local types = compilable_sig(mi.f[MI_TYPES], (mi.f[MI_SPARAMS]::PSvec).v, m, false)
        return types === nothing || same_type(types, mi.f[MI_TYPES]) ? mi : method_instance(m, types, PSvec(compiler_env(types, m.sig)))
    elseif n === :jl_normalize_to_compilable_sig
        return compilable_sig(a[2], (a[3]::PSvec).v, a[4]::PMethod, flag(a[5]))
    elseif n === :jl_widen_diagonal
        return widen_diagonal(a[2], a[3])
    elseif n === :jl_cdi_firstxy
        return first_place(a[2]::PObj, count_of(a[3]))
    elseif n === :jl_argument_datatypename
        return type_name_of(a[2])
    elseif n === :jl_new_structt
        return new_object(a[2], copy((a[3]::PTuple).v))
    elseif n === :jl_decode_inlining_cost
        return decode_cost(a[2]::UInt8)
    elseif n === :jl_has_concrete_subtype
        return Int32(1)
    elseif n === :jl_apply_cmpswap_type
        return make_type((global_value(ROOT.Core, :NamedTuple)::PAll |> unwrap_all).name, Any[PTuple(Any[:old, :success]), tuple_type(Any[a[2], T_.prims[1]])])
    elseif n === :jl_apply_modify_type
        return tuple_type(Any[a[2], a[2]])
    elseif n === :jl_apply_tuple_type_v
        return tuple_type(Any[load(as_ptr(a[2]), NAMES.any, i) for i in 0:count_of(a[3])-1])
    elseif n === :jl_instantiate_type_in_env
        local s, t, i = a[3], a[2], 0
        while s isa PAll                                     # each of the signature's variables, by its value
            local v = load(as_ptr(a[4]), NAMES.any, i)
            t = subst(t, s.var, v isa PSvec ? v.v[1] : v); s = s.body; i += 1      # (or the variable an open one is told by)
        end
        return t
    elseif n === :jl_new_code_info_uninit
        return PObj(T_.CodeInfo, Any[array_of(NAMES.any, Any[]), UNDEF, 0, array_of(T_.prims[7], Any[]), array_of(T_.Symbol, Any[]), array_of(T_.prims[3], Any[]), nothing, NAMES.any, nothing, nothing,
            UInt64(1), typemax(UInt64), nothing, UInt64(0), false, false, false, false, false, 0x00, 0x00, UInt16(0), 0xffff])
    elseif n === :jl_uncompress_codelocs
        local out = Any[]
        for i in 1:count_of(a[3]); append!(out, code_place(a[2], i).v); end
        return array_of(T_.prims[6], out)
    elseif n === :jl_uncompress1_codeloc
        return code_place(a[2], count_of(a[3]))
    elseif n === :jl_cdi_bytespan
        return byte_span(a[2]::PObj, count_of(a[3]))
    elseif n === :jl_cdi_byte_to_xy
        return byte_place(a[2]::PObj, count_of(a[3]))
    elseif n === :jl_cdi_firstline_all
        return first_line(a[2]::PObj)
    elseif n === :jl_ir_flag_inlining
        return a[2] isa PObj ? (a[2]::PObj).f[20] : 0x00
    elseif n === :jl_ir_flag_has_fcall
        return a[2] isa PObj ? (a[2]::PObj).f[16]::Bool : false
    elseif n === :jl_ir_inlining_cost
        return a[2] isa PObj ? (a[2]::PObj).f[23] : a[2] isa UInt8 ? decode_cost(a[2]::UInt8) : 0xffff
    elseif n === :jl_encode_inlining_cost
        return encode_cost(a[2]::UInt16)
    elseif n === :jl_as_global_root
        return a[2]
    elseif n === :jl_get_type_infer_preserve_ir || n === :jl_image_drops_source || n === :jl_suppress_precompile || n === :jl_precompile_suppressed || n === :jl_timing_enabled
        return zero_of(rt::PData)
    end
    return NOT_OURS
end
"A cost in a byte, rounded up: exact below 64, then five bits and an exponent (`jl_encode_inlining_cost`)."
function encode_cost(c::UInt16)::UInt8
    c < 32 && return UInt8(c)
    for e in 1:7
        local v = (Int(c) + (1 << (e - 1)) - 1) >> (e - 1)
        v < 64 && (e << 5 | v - 32) < 255 && return UInt8(e << 5 | v - 32)
    end
    return 0xff
end
decode_cost(b::UInt8)::UInt16 = b == 0xff ? 0xffff : b < 0x20 ? UInt16(b) : UInt16(32 + (b & 0x1f)) << ((b >> 5) - 1)
"What a generated function's generator gives for an instance."
function staged_info(m::PMethod, t::PData, sparams::Vector{Any})::PObj
    return code_info(m, generated_for(m, Any[p isa PVararg ? p.T : p for p in t.params], sparams))
end
