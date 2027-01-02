# Julia's builtin functions on the page's values (julia/src/builtins.c, toplevel.c). `a[1]` is the builtin itself.

const BUILTINS = Symbol[Symbol("==="), :getfield, :tuple, :isa, :typeof, :memoryrefget, :memoryrefnew, Symbol("memoryrefset!"), Symbol("setfield!"), :isdefined, :apply_type,
    Symbol("<:"), :_apply_iterate, :svec, :throw, :typeassert, :ifelse, :nfields, :sizeof, :fieldtype, :invoke, :invokelatest, :memorynew, :memoryrefoffset, :memoryref_isassigned,
    :applicable, :getglobal, Symbol("setglobal!"), :isdefinedglobal, :_svec_len, :_svec_ref, :_expr, :_typevar, :finalizer, :donotdelete, :compilerbarrier, :current_scope,
    :invoke_in_world, :_call_in_world_total, :_compute_sparams, :get_binding_type, :declare_global, :declare_const, :define_method, :_abstracttype, :_primitivetype,
    :_structtype, Symbol("_setsuper!"), Symbol("_typebody!"), :_equiv_typedef, :_import, :_using, Symbol("memoryrefunset!"), Symbol("memoryrefswap!"), Symbol("memoryrefmodify!"),
    Symbol("memoryrefreplace!"), Symbol("memoryrefsetonce!"), Symbol("swapfield!"), Symbol("modifyfield!"), Symbol("replacefield!"), Symbol("setfieldonce!"), Symbol("swapglobal!"),
    Symbol("modifyglobal!"), Symbol("replaceglobal!"), Symbol("setglobalonce!"), :const_memoryrefget, :bitsizeof, :has_free_typevars, :throw_methoderror, :_task, :task_result_type,
    :depwarn_binding, :intrinsic_call, :opaque_closure_call, :getglobal_partition, :isdefinedglobal_partition]

pair_of(@nospecialize(T), @nospecialize(a), @nospecialize(b)) = new_object(apply_type(known(:Pair).name.wrapper, Any[T, T]), Any[a, b])
replaced(@nospecialize(T), @nospecialize(old), ok::Bool) = make_named(Any[:old, :success], Any[old, ok], Any[T, T_.prims[1]])
make_named(ns::Vector{Any}, vs::Vector{Any}, ts::Vector{Any}) = PObj(make_type(NAMES.NamedTuple, Any[PTuple(ns), tuple_type(ts)]), vs)

"Whether a type can have it as a parameter (`jl_valid_type_param`): a type, a symbol, a module, plain bits, or a tuple of those."
function valid_parameter(@nospecialize(x))::Bool
    (ptype(x) || x isa PVar || x isa Symbol || x isa PModule) && return true
    x isa PVararg && return false
    x isa PTuple && return all(valid_element, x.v)
    local T = type_of(x)
    T isa PData && T.name === NAMES.NamedTuple && return all(valid_element, x.f)
    return T isa PData && all_bits(T)
end
valid_element(@nospecialize(x))::Bool = x isa Symbol || x isa PTuple && valid_parameter(x) || (local T = type_of(x); T isa PData && all_bits(T))
function apply_type(@nospecialize(t), ps::Vector{Any})
    if t === KINDS.Union
        return make_union(ps)
    elseif t === NAMES.Tuple.wrapper
        for (i, p) in enumerate(ps)
            valid_parameter(p) || p isa PVararg && i == length(ps) || err(:TypeError, :Tuple, p isa PVararg ? "non-final parameter" : "parameter", TYPE[], p)
        end
        return tuple_type(ps)
    elseif (t === KINDS.TypeEq || t === KINDS.TypeEgal) && t !== KINDS.DataType
        local T = only(ps)
        t === KINDS.TypeEq && return PTypeOf(T)
        ptype(T) && !has_free(T) || type_error(:TypeEgal, TYPE[], T)
        return exactly(T)
    elseif t isa PVararg
        local n = length(ps) == 2 ? ps[2] : nothing
        n isa Int && n < 0 && err(:ArgumentError, string("Vararg length is negative: ", n))
        return PVararg(isempty(ps) ? NAMES.any : ps[1], length(ps) > 1 ? ps[2] : NOLENGTH)
    end
    ptype(t) || err(:TypeError, Symbol("Type{...} expression"), "", KINDS.UnionAll, t)
    t isa PAll || err(:TypeError, :apply_type, "", KINDS.UnionAll, t)
    local whole = t
    for p in ps
        if !(t isa PAll)
            local n, b = 0, whole
            while b isa PAll; n += 1; b = b.body; end
            err(:ErrorException, b isa PData ? string("too many parameters for type `", b.name.name, "`: expected ", n, ", got ", length(ps)) : "too many parameters for type")
        end
        valid_parameter(p) || err(:TypeError, :Type, "parameter", TYPE[], p)
        t = apply_type1(t, p)
    end
    return t
end

"What a collection gives, for a splat: straight from it where the page knows its shape."
function spread!(out::Vector{Any}, @nospecialize(iterate), @nospecialize(x))::Nothing
    if x isa PTuple
        append!(out, x.v)
    elseif x isa PSvec
        append!(out, x.v)
    elseif x isa PObj && x.type.name === T_.Array
        for e in all_elems(x); e isa Undef && err(:UndefRefError); push!(out, e); end
    elseif x isa PObj && x.type.name === NAMES.NamedTuple
        append!(out, x.f)
    else
        local r = call(Any[iterate, x])
        while r !== nothing
            push!(out, (r::PTuple).v[1])
            r = call(Any[iterate, x, (r::PTuple).v[2]])
        end
    end
    return nothing
end

module_of(@nospecialize(x))::PModule = x isa PModule ? x : type_error(:getglobal, T_.Module, x)
function builtin(c::Int, a::Vector{Any})
    local x = length(a) > 1 ? a[2] : nothing
    if c == 1
        return values_egal(x, a[3])
    elseif c == 0
        err(:ErrorException, string("the page has no `", (a[1]::PBuiltin).name, "`"))
    elseif c == 2
        return x isa PModule ? global_value(x, a[3]::Symbol) : get_field(x, a[3])
    elseif c == 3
        popfirst!(a)
        return PTuple(a)
    elseif c == 4
        ptype(a[3]) || type_error(:isa, TYPE[], a[3])
        return is_a(x, a[3])
    elseif c == 5
        return type_of(x)
    elseif c == 6 || c == 66
        local r = x::PRef
        r.at < r.mem.n || bounds(r.mem, 1)
        local v = mem_get(r.mem, r.at)
        v isa Undef && err(:UndefRefError)
        return v
    elseif c == 7
        x isa PMem && length(a) == 2 && return ref_to(x)
        local r = x isa PMem ? ref_to(x) : x::PRef
        local i = r.at + a[3]::Int - 1
        0 <= i < r.mem.n || bounds(x, a[3])
        return PRef(r.type, r.mem, i)
    elseif c == 8
        local r = x::PRef
        r.at < r.mem.n || bounds(r.mem, 1)
        is_a(a[3], elem_type(r.mem)) || type_error(Symbol("memoryrefset!"), elem_type(r.mem), a[3])
        mem_set!(r.mem, r.at, a[3])
        return a[3]
    elseif c == 9
        return set_field!(x, a[3], a[4])
    elseif c == 10
        return field_defined(x, a[3])
    elseif c == 11
        return apply_type(x, a[3:end])
    elseif c == 12
        return subtype(x, a[3])
    elseif c == 13
        local out = Any[a[3]]
        for i in 4:length(a); spread!(out, x, a[i]); end
        return enter(out)
    elseif c == 14
        popfirst!(a)
        return PSvec(a)
    elseif c == 15
        throw(thrown!(PageThrow(x)))
    elseif c == 16
        is_a(x, a[3]) || type_error(:typeassert, a[3], x)
        return x
    elseif c == 17
        x isa Bool || type_error(:ifelse, T_.prims[1], x)
        return x ? a[3] : a[4]
    elseif c == 18
        return x isa PObj ? length(x.f) : x isa PTuple ? length(x.v) : length(field_types(type_of(x)::PData))
    elseif c == 19 || c == 67
        if c == 67                                           # (a number's own bits, without what fills them up)
            local T = ptype(x) ? x : type_of(x)
            T isa PData && filled(T.name).primitive != 0 && return T.name.primitive
            return 8size_value(x)
        end
        return size_value(x)
    elseif c == 20
        return field_type(x, a[3])
    elseif c == 21
        return invoke_as(a)
    elseif c == 22
        return enter(a[2:end])
    elseif c == 23
        return new_mem(x::PData, a[3]::Int)
    elseif c == 24
        return (x::PRef).at + 1
    elseif c == 25
        local r = x::PRef
        return r.at < r.mem.n && !(mem_get(r.mem, r.at) isa Undef)
    elseif c == 26
        return find_method(Any[call_type(y) for y in a[2:end]]) !== nothing
    elseif c == 27
        return global_value(module_of(x), a[3]::Symbol)
    elseif c == 28
        return set_global!(module_of(x), a[3]::Symbol, a[4])
    elseif c == 29
        local b = binding(module_of(x), a[3]::Symbol)
        length(a) > 3 && a[4] === false && return !(b.value isa Undef)
        return !(binding_value(b) isa Undef)
    elseif c == 30
        return length((x::PSvec).v)
    elseif c == 31
        local v = (x::PSvec).v
        local i = a[3]::Int
        1 <= i <= length(v) || bounds(x, i)
        return v[i]
    elseif c == 32
        return PObj(T_.Expr, Any[x::Symbol, new_vector(T_.ArrayAny, a[3:end])])
    elseif c == 33
        return PVar(x::Symbol, a[3], a[4])
    elseif c == 34 || c == 35
        return nothing
    elseif c == 36
        return a[3]
    elseif c == 37
        return SCOPE[]
    elseif c == 38 || c == 39
        return IN_COMPILER[] ? in_world(false, a[3:end]) : enter(a[3:end])      # (what a program's own functions give, asked by inference)
    elseif c == 40
        local m = x::PMethod
        return PSvec(subtype_env(tuple_type(Any[call_type(y) for y in a[3:end]]), m.sig)[2])
    elseif c <= 52
        return defining(c, a)
    elseif c <= 57
        return memory_op(c, a)
    elseif c <= 61
        return field_op(c, a)
    elseif c <= 65
        return global_op(c, a)
    elseif c == 68
        return has_free(x)
    elseif c == 69
        err(:MethodError, x, PTuple(a[3:end]), now())
    elseif c == 70
        return new_task(x)
    elseif c == 71
        return NAMES.any
    elseif c == 72
        return nothing
    elseif c == 75
        local g = x::PObj
        return global_value(g.f[1]::PModule, g.f[2]::Symbol)
    elseif c == 76
        local b = (x::PObj).f[4]::PBinding
        return global_defined(b.mod, b.name)
    end
    err(:ErrorException, string("the page has no `", BUILTINS[c], "`"))
end

function size_value(@nospecialize(x))::Int
    x isa String && return ncodeunits(x)
    x isa Symbol && return ncodeunits(String(x))
    x isa PMem && return x.n * (mem_width(x) + (elem_type(x) isa PUnion && isbits_union(elem_type(x)) ? 1 : 0))      # (which type each is, in a byte)
    x isa PSvec && return 8 + 8length(x.v)
    if ptype(x)
        local w = unwrap_all(x)                              # (every `Ptr` is of one size)
        w isa PData && filled(w.name).primitive != 0 && return bytes_of(w.name.primitive)
        x isa PData && concrete(x) || (x isa PUnion && isbits_union(x) || err(:ErrorException, string("Argument is an abstract type and does not have a definite size.")))
        x isa PUnion && return elem_width(x)
        (x === T_.String || x.name === T_.Memory) && err(:ErrorException, string("Argument is an incomplete ", x.name.name, " type and does not have a definite size."))
        return size_of(x)
    end
    return size_of(type_of(x)::PData)
end
function field_type(@nospecialize(t), @nospecialize(name))
    t isa PAll && return rewrap_all(field_type(t.body, name), t)
    t isa PUnion && return make_union(Any[field_type(p, name) for p in union_parts(t)])
    t isa PData || type_error(:fieldtype, KINDS.DataType, t)
    if t.name === NAMES.Tuple
        local i = name::Int
        local v = i >= 1 ? nth(t.params, i) : nothing
        v === nothing && bounds(t, name)
        return v
    end
    local i = field_at(t, name)
    local ts = field_types(t)
    1 <= i <= length(ts) || (name isa Symbol ? err(:FieldError, t, name) : bounds(t, name))
    return ts[i]
end
function invoke_as(a::Vector{Any})
    local f, how = a[2], a[3]
    local args = pushfirst!(a[4:end], f)
    if how isa PMethod
        local ok, env = subtype_env(tuple_type(Any[call_type(y) for y in args]), how.sig)
        ok || type_error(:invoke, how.sig, PTuple(args))
        return enter_method(how, args, env)
    end
    if how isa PObj && how.type.name.name === :CodeInstance   # (gf.c jl_f_invoke: the code compiled for some types; here its method runs)
        local mi = get_field(how, :def)
        mi isa PObj && mi.type.name.name === :ABIOverride && (mi = get_field(mi, :def))
        local m = get_field(mi, :def)::PMethod
        local given = tuple_type(Any[call_type(y) for y in args])
        local types = get_field(mi, :specTypes)
        subtype(given, types) || type_error(:invoke, types, PTuple(args))
        return enter_method(m, args, subtype_env(given, m.sig)[2])
    end
    ptype(how) || type_error(:invoke, KINDS.DataType, how)
    local ft = call_type(f)
    local ts = pushfirst!(copy((unwrap_all(how)::PData).params), ft)
    local found = find_method(ts)
    found === nothing && err(:MethodError, f, how, now())
    local ok, env = subtype_env(tuple_type(Any[call_type(y) for y in args]), found.method.sig)
    ok || type_error(:invoke, how, PTuple(args[2:end]))
    return enter_method(found.method, args, env)
end

function memory_op(c::Int, a::Vector{Any})
    local r = a[2]::PRef
    r.at < r.mem.n || bounds(r.mem, 1)
    local T = elem_type(r.mem)
    local old = mem_get(r.mem, r.at)
    if c == 53
        T isa PData && is_bits(T) || mem_set!(r.mem, r.at, UNDEF)
        return nothing
    elseif c == 54
        old isa Undef && err(:UndefRefError)
        mem_set!(r.mem, r.at, a[3])
        return old
    elseif c == 55
        old isa Undef && err(:UndefRefError)
        local new = call(Any[a[3], old, a[4]])
        is_a(new, T) || type_error(Symbol("memoryrefmodify!"), T, new)
        mem_set!(r.mem, r.at, new)
        return pair_of(T, old, new)
    elseif c == 56
        old isa Undef && err(:UndefRefError)
        local same = values_egal(old, a[3])
        same && mem_set!(r.mem, r.at, a[4])
        return replaced(T, old, same)
    end
    old isa Undef || return false
    mem_set!(r.mem, r.at, a[3])
    return true
end
function field_op(c::Int, a::Vector{Any})
    local x, n = a[2], a[3]
    if c == 61
        field_defined(x, n) && return false
        set_field!(x, n, a[4])
        return true
    end
    local old = get_field(x, n)
    local T = field_type(type_of(x), n)
    if c == 58
        set_field!(x, n, a[4])
        return old
    elseif c == 59
        local new = call(Any[a[4], old, a[5]])
        set_field!(x, n, new)
        return pair_of(T, old, new)
    end
    local same = values_egal(old, a[4])
    same && set_field!(x, n, a[5])
    return replaced(T, old, same)
end
function global_op(c::Int, a::Vector{Any})
    local m, n = module_of(a[2]), a[3]::Symbol
    if c == 65
        global_defined(m, n) && return false
        set_global!(m, n, a[4])
        return true
    end
    local old = global_value(m, n)
    local T = resolve(binding(m, n)).type
    if c == 62
        set_global!(m, n, a[4])
        return old
    elseif c == 63
        local new = call(Any[a[4], old, a[5]])
        set_global!(m, n, new)
        return pair_of(T, old, new)
    end
    local same = values_egal(old, a[4])
    same && set_global!(m, n, a[5])
    return replaced(T, old, same)
end

# ---- definitions ------------------------------------------------------------------------------------------------------------------

function new_type_name(m::PModule, name::Symbol, params::PSvec)::PName
    local n = PName(name, m)
    n.vars = PVar[p::PVar for p in params.v]
    n.super = NAMES.any
    local d = make_type(n, copy(params.v))
    n.wrapper = wrap_all(n.vars, d)
    return n
end
function defining(c::Int, a::Vector{Any})
    local x = a[2]
    if c == 41
        return resolve(binding(module_of(x), a[3]::Symbol)).type
    elseif c == 42
        declare_global!(module_of(x), a[3]::Symbol, a[4]::Bool, length(a) > 4 ? a[5] : nothing)
        return nothing
    elseif c == 43
        declare_const!(module_of(x), a[3]::Symbol, length(a) > 3 ? a[4] : UNDEF)
        return length(a) > 3 ? a[4] : nothing
    elseif c == 44
        length(a) == 3 && return declare_function!(module_of(x), a[3]::Symbol)
        return define_method!(module_of(x), a[4]::PSvec, a[5]::PObj, a[3])
    elseif c == 45
        local n = new_type_name(module_of(x), a[3]::Symbol, a[4]::PSvec)
        n.abstract = true
        return n.wrapper
    elseif c == 46
        local n = new_type_name(module_of(x), a[3]::Symbol, a[4]::PSvec)
        n.primitive = a[5]::Int
        1 <= n.primitive < 1 << 23 || err(:ErrorException, string("invalid number of bits in primitive type ", n.name))
        return n.wrapper
    elseif c == 47
        local n = new_type_name(module_of(x), a[3]::Symbol, a[4]::PSvec)
        n.names = symbols((a[5]::PSvec).v)
        n.mutable = a[7]::Bool
        n.ninit = a[8]::Int
        return n.wrapper
    elseif c == 48
        local d = unwrap_all(x)::PData
        local s = a[3]
        s isa PData && (filled(s.name).abstract || s === NAMES.any) && s.name !== NAMES.Tuple && s.name !== NAMES.NamedTuple && !subtype(s, TYPE[]) ||
            err(:ErrorException, string("invalid subtyping in definition of ", d.name.name, ": can only subtype abstract types."))
        d.name.super = s
        for ds in values(d.name.made), e in ds; (e::PData).super = nothing; end
        return nothing
    elseif c == 49
        local n = (unwrap_all(x)::PData).name
        if length(a) > 2
            n.types = copy((a[3]::PSvec).v)
            for (i, t) in enumerate(n.types)
                ptype(t) || t isa PVar || type_error(n.name, TYPE[], t)
            end
        end
        for ds in values(n.made), e in ds; renew!(e::PData); end
        return x
    elseif c == 50
        return same_definition(x, a[3])
    elseif c == 51
        length(a) == 4 ? import_name!(x::PModule, a[3]::PModule, a[4]::Symbol, a[4]::Symbol, true) : import_name!(x::PModule, a[3]::PModule, a[4]::Symbol, a[5]::Symbol, length(a) > 5 && flag(a[6]))
        length(a) == 4 && (local b = binding(x, a[4]::Symbol); rebound!(b); b.kind = CONST; b.value = a[3]; b.target = nothing; b.how = -1)
        return nothing
    end
    add_using!(x::PModule, a[3]::PModule)
    return nothing
end
add_using!(m::PModule, u::PModule)::Nothing = (for v in m.usings; v === u && return nothing; end; pushfirst!(m.usings, u); nothing)
function same_definition(@nospecialize(a), @nospecialize(b))::Bool
    local x, y = unwrap_all(a), unwrap_all(b)
    x isa PData || return false
    y isa PData || return false
    local m, n = filled(x.name), filled(y.name)
    m.name === n.name && m.mod === n.mod && m.abstract == n.abstract && m.mutable == n.mutable && m.primitive == n.primitive && m.ninit == n.ninit && m.names == n.names &&
        length(m.vars) == length(n.vars) || return false
    local to = Any[v for v in n.vars]
    for i in eachindex(to)
        local v, w = m.vars[i], n.vars[i]
        v.name === w.name && same_type(subst_all(v.ub, m.vars, to), w.ub) && same_type(subst_all(v.lb, m.vars, to), w.lb) || return false
    end
    return same_type(subst_all(m.super, m.vars, to), n.super)
end

const ADMONISHED = Set{Tuple{UInt,Symbol}}()
"The function a definition in a module adds a method to, or none where it makes one of the module's own (`jl_get_existing_strong_gf`)."
function existing_function(m::PModule, b::PBinding)
    b.kind == CONST && return b.value
    if b.kind == GLOBAL
        b.value isa Undef || err(:ErrorException, string("cannot define function ", b.name, "; it already has a value"))
        return UNDEF
    end
    local t = resolve(b)
    b.kind == IMPORT || return UNDEF
    local v = t.kind == CONST ? t.value : UNDEF
    if !ptype(v)
        implicit(b) && return UNDEF
        v isa Undef && err(:ErrorException, string("invalid method definition in ", m.name, ": exported function ", t.mod.name, ".", b.name, " does not exist"))
        b.how == EXPLICIT && err(:ErrorException, string("invalid method definition in ", m.name, ": function ", t.mod.name, ".", b.name, " must be explicitly imported to be extended"))
    elseif (implicit(b) || b.how == EXPLICIT) && !((m.id, b.name) in ADMONISHED)
        push!(ADMONISHED, (m.id, b.name))
        local n, from = b.name, t.mod.name
        call(Any[base(:write), PAGE_OUT[], string("WARNING: Constructor for type \"", n, "\" was extended in `", m.name, "` without explicit qualification or import.\n",
            "  NOTE: Assumed \"", n, "\" refers to `", from, ".", n, "`. This behavior is deprecated and may differ in future versions.\n",
            "  NOTE: This behavior may have differed in Julia versions prior to 1.12.\n",
            "  Hint: If you intended to create a new generic function of the same name, use `function ", n, " end`.\n",
            "  Hint: To silence the warning, qualify `", n, "` as `", from, ".", n, "` in the method signature or explicitly `import ", from, ": ", n, "`.\n")])
    end
    return v
end
"`function f end` (`jl_declare_const_gf`)."
function declare_function!(m::PModule, name::Symbol)
    local v = existing_function(m, binding(m, name))
    if !(v isa Undef)
        ptype(v) || v isa PBuiltin || v isa PObj && v.type.instance === v || err(:ErrorException, string("cannot define function ", name, "; it already has a value"))
        return v
    end
    local n = PName(Symbol('#', name), m)
    n.super = T_.Function
    n.singleton = name
    local t = make_type(n, Any[])
    n.wrapper = t
    local f = instance_of(t)
    declare_const!(m, name, f)
    return f
end
symbols(xs::Vector{Any})::Vector{Symbol} = Symbol[x::Symbol for x in xs]
function define_method!(m::PModule, data::PSvec, code::PObj, @nospecialize(table))::PMethod
    local types, sparams, loc = (data.v[1]::PSvec).v, (data.v[2]::PSvec).v, data.v[3]::PObj
    local sig = wrap_all(PVar[v::PVar for v in sparams], tuple_type(copy(types)))
    for t in types
        ptype(t) || t isa PVar || t isa PVararg || err(:ArgumentError, "invalid type in a method's signature")
    end
    local f = unwrap_all(types[1])
    local made = f isa PTypeOf ? unwrap_all(f.T) : nothing
    local name = f isa PData ? (local one = f.name.singleton; one === nothing ? f.name.name : one) : made isa PData ? made.name.name : :_
    local file = loc.f[2]
    local names = symbols(array_elems(code.f[5]::PObj))
    local code_ = array_elems(code.f[1]::PObj)
    # what a `@generated` function's body is made by (method.c jl_method_set_source)
    local generator = nothing
    for s in code_
        is_expr(s, :meta) || continue
        local xs = array_elems((s::PObj).f[2]::PObj)
        length(xs) == 2 && xs[1] === :generated && (generator = toplevel_eval(m, xs[2]))
        length(xs) == 1 && xs[1] === :generated_only && (code_ = Any[PObj(T_.ReturnNode, Any[UNDEF])])
    end
    local made_ = PMethod(name, m, sig, length(types), last(types) isa PVararg, length(sparams), file isa Symbol ? file : :none, loc.f[1]::Int,
        Body(resolve_calls!(code_, m, sig), names, code.f[2]), generator, Dict{UInt,Any}(), facts_of(code, length(types)))
    local own = own_table(table)
    return own === nothing ? add_method!(made_) : add_method!(made_, own)
end
