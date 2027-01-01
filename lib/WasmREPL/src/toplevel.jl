# Top-level code: struct definitions (julia/src/datatype.c jl_resolve_typegroup), modules and the running of a thunk (julia/src/toplevel.c).

is_typeapp(@nospecialize(t))::Bool = t isa PObj && t.type.name.name === :TypeApp

"A type with the group's placeholders replaced by its types, and deferred applications made (`resolve_type_refs`)."
function resolve_refs(@nospecialize(t), to::IdDict{Any,Any})
    if t isa PVar
        haskey(to, t) && return to[t]
        local lb, ub = resolve_refs(t.lb, to), resolve_refs(t.ub, to)
        lb === t.lb && ub === t.ub && return t
        return to[t] = PVar(t.name, lb, ub)
    elseif is_typeapp(t)
        haskey(to, t) && return to[t]
        local ps = Any[]; local at::Any = t
        while at isa PObj && is_typeapp(at); pushfirst!(ps, resolve_refs(at.f[2], to)); at = at.f[1]; end
        local head = at
        if at !== KINDS.Union
            head = resolve_refs(at, to)
            head isa PVar && type_error(Symbol("Type{...} expression"), KINDS.UnionAll, head)
            head isa PData && (head = head.name.wrapper)
        end
        return to[t] = apply_type(head, ps)
    elseif t isa PAll
        local v, b = resolve_refs(t.var, to)::PVar, resolve_refs(t.body, to)
        return v === t.var && b === t.body ? t : PAll(v, b)
    elseif t isa PUnion
        local a, b = resolve_refs(t.a, to), resolve_refs(t.b, to)
        return a === t.a && b === t.b ? t : make_union(Any[a, b])
    elseif t isa PVararg
        local T, N = resolve_refs(t.T, to), t.N === NOLENGTH ? t.N : resolve_refs(t.N, to)
        return T === t.T && N === t.N ? t : PVararg(T, N)
    elseif t isa PTypeOf
        local T = resolve_refs(t.T, to)
        return T === t.T ? t : PTypeOf(T, t.egal)
    elseif t isa PData && !isempty(t.params)
        local ps = Any[resolve_refs(p, to) for p in t.params]
        all_same(ps, t.params) && return t
        return t.name === NAMES.Tuple ? tuple_type(ps) : apply_type(t.name.wrapper, ps)
    end
    return t
end
either_ref(@nospecialize(a), @nospecialize(b), group::IdDict{Any,Any})::Union{Nothing,PVar} = (local r = group_ref(a, group); r === nothing ? group_ref(b, group) : r)
function group_ref(@nospecialize(t), group::IdDict{Any,Any})::Union{Nothing,PVar}          # find_typegroup_ref
    if t isa PVar; haskey(group, t) && return t; return either_ref(t.lb, t.ub, group)
    elseif t isa PObj && is_typeapp(t); return either_ref(t.f[1], t.f[2], group)
    elseif t isa PAll; return either_ref(t.var, t.body, group)
    elseif t isa PUnion; return either_ref(t.a, t.b, group)
    elseif t isa PVararg; return either_ref(t.T, t.N, group)
    elseif t isa PTypeOf; return group_ref(t.T, group)
    elseif t isa PData; for p in t.params; local r = group_ref(p, group); r === nothing || return r; end
    end
    return nothing
end
"Whether a type may be a supertype (`jl_check_valid_supertype`)."
function check_super(@nospecialize(s), name::Symbol)::Nothing
    local bad = why -> err(:ErrorException, string("invalid subtyping in definition of ", name, ": ", why))
    if s isa PAll
        check_super(unwrap_all(s), name)
        bad(string("supertype `", show_type(unwrap_all(s)), "` has unbound type parameters."))
    end
    s isa PUnion && bad("cannot subtype a Union type.")
    s isa PVar && bad("cannot subtype a type variable.")
    s isa PTypeOf && bad("cannot add subtypes to Type.")
    s isa PData || bad(string("supertype must be a type, got a value of type `", show_type(type_of(s)), "`."))
    s.name === NAMES.Tuple && bad("cannot subtype a tuple type.")
    s.name === NAMES.NamedTuple && bad("cannot subtype a named tuple type.")
    s === NAMES.any && return nothing
    subtype(s, TYPE[]) && bad("cannot add subtypes to Type.")
    subtype(s, T_.Builtin) && bad("cannot add subtypes to Core.Builtin.")
    filled(s.name).abstract || bad("can only subtype abstract types.")
    return nothing
end
"The fields a definition marks (`jl_process_field_attrs`)."
function field_marks!(n::PName, marks::Vector{Any})::Nothing
    for i in 1:2:length(marks)-1
        local at, mark = marks[i]::Int, marks[i+1]::Symbol
        1 <= at <= length(n.names) || err(:ErrorException, string("invalid field attribute ", at))
        mark === :const || mark === :atomic || err(:ErrorException, string("invalid field attribute ", mark))
        n.mutable || err(:ErrorException, string("invalid field attribute ", mark, " for immutable struct"))
        push!(mark === :const ? n.consts : n.atomics, at)
    end
    return nothing
end

"The types of a group of struct definitions, made at once (`jl_resolve_typegroup`)."
function resolve_typegroup(m::PModule, vars::Vector{Any}, infos::Vector{Any}, olds::Vector{Any})::PTuple
    local to, group = IdDict{Any,Any}(), IdDict{Any,Any}()
    for v in vars; group[v] = true; end
    local names, out = PName[], Any[]
    for i in eachindex(vars)
        local v = vars[i]::PVar; local info = (infos[i]::PSvec).v
        for p in (info[1]::PSvec).v
            p isa PVar || continue
            local r = group_ref(p, group)
            r === nothing || err(:ErrorException, string("invalid type parameter bound in definition of ", v.name, ": bound of ", p.name, " references ", r.name, ", whose definition is not yet complete"))
            resolve_refs(p, IdDict{Any,Any}()) === p || err(:ErrorException, string("invalid type parameter bound in definition of ", v.name, ": bound of ", p.name, " is not a type"))
        end
        local n = new_type_name(m, v.name, info[1]::PSvec)
        n.names = symbols((info[2]::PSvec).v)
        n.mutable = info[4]::Bool
        n.ninit = info[5]::Int
        push!(names, n); push!(out, n.wrapper)
        to[v] = n.wrapper
    end
    for i in eachindex(names)
        local n = names[i]; local declared = (infos[i]::PSvec).v[6]
        declared === nothing && continue
        local s = resolve_refs(declared, to)
        s isa PData && s.name === n && err(:ErrorException, string("invalid subtyping in definition of ", n.name, ": a type cannot subtype itself."))
        check_super(s, n.name)
        n.super = s
    end
    for i in eachindex(names)
        local n = names[i]; local info = (infos[i]::PSvec).v
        n.types = Any[resolve_refs(t, to) for t in (info[7]::PSvec).v]
        for t in n.types; ptype(t) || t isa PVar || type_error(n.name, TYPE[], t); end
        field_marks!(n, (info[3]::PSvec).v)
    end
    for n in names, ds in values(n.made), e in ds; renew!(e::PData); end
    for i in eachindex(out)
        i <= length(olds) && olds[i] !== nothing && equal_definition(olds[i], out[i]) && (out[i] = olds[i])
    end
    return PTuple(out)
end
renew!(e::PData) = (e.types = nothing; e.super = nothing; e.concrete = -1; e.bits = -1; nothing)
"Whether a definition repeats the one before it, its fields among it."
function equal_definition(@nospecialize(old), @nospecialize(new))::Bool
    ptype(old) || return false
    same_definition(old, new) || return false
    local x, y = (unwrap_all(old)::PData).name, (unwrap_all(new)::PData).name
    x.consts == y.consts && x.atomics == y.atomics && length(x.types) == length(y.types) || return false
    for i in eachindex(x.types)
        local t = subst_all(old_for_new(y.types[i], y, x), y.vars, Any[v for v in x.vars])
        same_type(wrap_all(x.vars, x.types[i]), wrap_all(x.vars, t)) || return false
    end
    return true
end
# a type's mentions of one name as mentions of another
any_type(ps::Vector{Any})::Bool = (for p in ps; p isa Union{Prim,Symbol} || return true; end; false)
function old_for_new(@nospecialize(t), n::PName, o::PName)
    t isa PData && return t.name === n || any_type(t.params) ? make_type(t.name === n ? o : t.name, Any[old_for_new(p, n, o) for p in t.params]) : t
    t isa PUnion && return make_union(Any[old_for_new(t.a, n, o), old_for_new(t.b, n, o)])
    t isa PAll && return PAll(t.var, old_for_new(t.body, n, o))
    t isa PTypeOf && return PTypeOf(old_for_new(t.T, n, o), t.egal)
    t isa PVararg && return PVararg(old_for_new(t.T, n, o), t.N)
    return t
end

function base_relative_to(m::PModule)::PModule
    m === ROOT.Base || m === ROOT.Core ? m : m.parent === m ? ROOT.Base : base_relative_to(m.parent::PModule)
end
function begin_module(parent::PModule, name::Symbol, std::Bool)::PModule
    local m = PModule(name, parent, Dict{Symbol,Any}(), PModule[], nothing, fresh_id(), 0, parent.edition, parent.uuid, :none)
    MADE_HERE[m.id] = true
    isempty(RECORDINGS) || push!(last(RECORDINGS).modules, m)
    local b = binding(m, name); b.kind = CONST; b.value = m; b.exported = true
    if std
        push!(m.usings, ROOT.Base)
        local c = binding(m, :include); c.kind = CONST; c.value = PObj(global_value(ROOT.Base, :IncludeInto)::PData, Any[m])
        c = binding(m, :eval); c.kind = CONST; c.value = PObj(global_value(ROOT.Core, :EvalInto)::PData, Any[m])
    else
        push!(m.usings, ROOT.Core)
    end
    push!(OPEN_MODULES, m)
    if parent.name === :__toplevel__ && parent.parent === ROOT.Base                    # a package's: `loaded_modules` has it, not a name
        m.parent = m
        call(Any[global_value(ROOT.Base, :register_root_module), m])
        return m
    end
    local at = binding(parent, name)
    at.kind == GLOBAL && !(at.value isa Undef) && err(:ErrorException, string("cannot declare ", parent.name, ".", name, " constant; it was already declared global"))
    rebound!(at)
    at.kind = CONST; at.value = m; at.target = nothing
    return m
end
const OPEN_MODULES = PModule[]
const FINISHED_MODULES = PModule[]
inside_module(x::PModule, m::PModule)::Bool = x === m || x.parent !== x && inside_module(x.parent::PModule, m)
"A module's end; the `__init__`s wait for the outermost one's."
function end_module(m::PModule)::Nothing
    filter!(x -> x !== m, OPEN_MODULES)
    push!(FINISHED_MODULES, m)
    m.parent in OPEN_MODULES && return nothing
    local ready, others = PModule[], PModule[]
    for x in FINISHED_MODULES; push!(inside_module(x, m) ? ready : others, x); end
    empty!(FINISHED_MODULES); append!(FINISHED_MODULES, others)
    isempty(RECORDINGS) || return (append!(last(RECORDINGS).ready, ready); nothing)          # (they wait for the package's file: package.jl)
    run_inits(ready)
    return nothing
end
function run_inits(ready::Vector{PModule})::Nothing
    for x in ready
        local b = binding(x, :__init__)
        binding_value(b) isa Undef && continue
        try
            call(Any[binding_value(b)])
        catch e
            e isa PageThrow || rethrow()
            throw(thrown!(PageThrow(PObj(known(:InitError), Any[x.name, e.value]), e.places)))
        end
    end
    return nothing
end

const TOPLEVEL = Ref{Any}(nothing)
"Lowered top-level code run in a module (`jl_eval_thunk`)."
function eval_thunk(m::PModule, info::PObj)
    local code = compile_code(resolve_calls!(array_elems(info.f[1]::PObj), m, nothing), symbols(array_elems(info.f[5]::PObj)))
    with_lines(code, info.f[2])
    local slots = Vector{Any}(undef, code.nslots); fill!(slots, UNDEF)
    push!(STACK, Frame(code, slots, Vector{Any}(undef, length(code.ops)), Any[], nothing, m, 0, 0, 0, 0, nothing, nothing))
    return finish(last(STACK))
end
"What C itself runs of an expression (`jl_toplevel_eval_flex`): the rest it asks Julia to lower."
function toplevel_eval(m::PModule, @nospecialize(e))
    e isa Symbol && return global_value(m, e)
    e isa PObj || return e
    local t = e.type
    t === T_.GlobalRef && return global_value(e.f[1]::PModule, e.f[2]::Symbol)
    t === T_.QuoteNode && return e.f[1]
    t === T_.LineNumberNode && return nothing
    t === T_.Expr || t.name.name === :SyntaxTree || return e
    if t === T_.Expr
        local h, a = e.f[1]::Symbol, args_of(e)
        h === :thunk && return eval_thunk(m, a[1]::PObj)
        local field = h === :. && length(a) == 2 ? a[2] : nothing
        if field isa PObj && field.type === T_.QuoteNode
            local x = toplevel_eval(m, a[1])
            x isa PModule && return global_value(x, field.f[1]::Symbol)
            return call(Any[global_value(ROOT.Base, :getproperty), x, field.f[1]])
        end
    end
    return call(Any[global_value(ROOT.JuliaLowering, :eval), m, e])
end
