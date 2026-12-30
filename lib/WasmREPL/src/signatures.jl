# The signature a method is compiled by for a call (julia/src/gf.c jl_compilation_sig, jl_isa_compileable_sig): an argument that
# `@nospecialize` marks, a type passed to an open slot, a function that is only passed on and a long tail of arguments are not told apart.

all_types()::PAll = (local v = PVar(:T, BOTTOM, NAMES.any); PAll(v, PTypeOf(v)))
is_kind_(@nospecialize(t))::Bool = t isa PData && is_kind(t)
no_vararg(@nospecialize(t)) = t isa PVararg ? t.T : t
general_type(@nospecialize(t))::Bool = t === NAMES.any || types_equal(t, all_types())
"The declared type of the argument `i`, from 1, the last one repeated where it is a `Vararg`."
slot_type(ps::Vector{Any}, i::Int) = no_vararg(ps[min(i, length(ps))])
rewrap(@nospecialize(t), @nospecialize(sig)) = (local vs = PVar[]; while sig isa PAll; push!(vs, sig.var); sig = sig.body; end; for i in length(vs):-1:1; has_free(t) && (t = PAll(vs[i], t)); end; t)
"Whether a signature's last parameter is a `Vararg`, and whether of any length."
function tail_of(@nospecialize(sig))::Tuple{Bool,Bool}
    local ps = (unwrap_all(sig)::PData).params
    local l = isempty(ps) ? nothing : last(ps)
    return l isa PVararg, l isa PVararg && l.N isa NoLength
end
is_called(m::PMethod, i::Int)::Bool = 0 < i <= 8 && fact(m, F_CALLED) & (1 << (i - 1)) != 0
unmarked(m::PMethod, i::Int)::Bool = 0 < i <= 32 && fact(m, F_NOSPECIALIZE) & (1 << (i - 1)) != 0
function name_of_call(@nospecialize(sig), i::Int)::Union{Nothing,PName}
    local ps = (unwrap_all(sig)::PData).params
    i <= length(ps) || return nothing
    return type_name_of(ps[i])
end
"The name of the type a value of `t` is known to be of (`jl_argument_datatype`)."
function type_name_of(@nospecialize(t))::Union{Nothing,PName}
    t = unwrap_all(no_vararg(t))
    t isa PVar && return type_name_of(t.ub)
    if t isa PUnion
        local a, b = type_name_of(t.a), type_name_of(t.b)
        return a === b ? a : nothing
    end
    return t isa PData ? t.name : nothing
end
function max_varargs(m::PMethod)::Int
    fact(m, F_VARARGS) != 255 && return fact(m, F_VARARGS)
    local n = name_of_call(m.sig, 1)
    local kwcall = n !== nothing && n.singleton === :kwcall
    kwcall && (n = name_of_call(m.sig, 3))
    (n === nothing || n.singleton === :kwcall) && return 1
    local most = 0
    local ms = methods_of(n)
    ms === nothing || for x in ms; most = max(most, (x::PMethod).nargs - ((x::PMethod).isva ? 1 : 0)); end
    return max(most + 2 + (kwcall ? 2 : 0) - m.nargs, 0)
end
"The declared tail with the signature's variables given their values."
function tail_in_env(@nospecialize(sig), sparams::Vector{Any})::PVararg
    local vm = last((unwrap_all(sig)::PData).params)::PVararg
    local t, i, open_ = vm.T, 0, PVar[]
    while sig isa PAll
        i += 1
        local v = i <= length(sparams) ? sparams[i] : sig.var
        v isa PSvec && (v = v.v[1])
        t = subst(t, sig.var, v)
        v isa PVar && push!(open_, v)
        sig = sig.body
    end
    return PVararg(wrap_all(open_, t), vm.N isa NoLength ? NOLENGTH : vm.N isa PVar ? NOLENGTH : vm.N)
end

"The type a slot holds an argument to be, exactly or up to `==`; nothing for a slot of no type value (`slot_type_value`)."
type_held(@nospecialize(t)) = t === KINDS.TypeofBottom ? BOTTOM : t isa PTypeOf && !(t.T isa PVar) ? t.T : nothing
"Whether `t` is a `Type{Type{...}}` too deep to specialize on."
nested_type(@nospecialize(t), closed::Bool)::Bool = (local a = type_held(t); local b = a === nothing ? nothing : some_type(a); b !== nothing && (closed || some_type(b) !== nothing))
some_type(@nospecialize(t)) = t === KINDS.TypeofBottom ? BOTTOM : t isa PTypeOf ? t.T : nothing
"Whether `t` is what a nested type is widened to in a slot of the declared `ti`."
function nested_widening(@nospecialize(t), @nospecialize(ti), closed::Bool)::Bool
    local d = meet(ti, all_types())
    is_kind_(d) || !types_equal(d, t) && return false
    local v = PVar(:T, BOTTOM, NAMES.any)
    return !(meet(d, PAll(v, closed ? PTypeOf(PTypeOf(v)) : PTypeOf(PTypeOf(PTypeOf(v))))) isa PBottomType)
end
"""
What a compilation signature has in the slot `i` in place of `t`, nothing where it keeps it; `ok` is set to whether a signature with `t`
there is one (julia/src/gf.c:1212 compile_slot, rule by rule in its order).
"""
function slot_kept(m::PMethod, i::Int, @nospecialize(decl), @nospecialize(ti), @nospecialize(t), from_vararg::Bool, ok::Union{Nothing,Ref{Bool}})
    local at = min(i, m.nargs) - 1
    local closed, tail = !has_free(decl), i > m.nargs && m.isva
    local uncalled = 0 < at <= 8 && !is_called(m, at)
    local held = type_held(t)
    local says(b::Bool) = (ok === nothing || (ok[] = b); nothing)
    if is_kind_(ti)
        says(held !== nothing ? held isa PBottomType && subtype(KINDS.TypeofBottom, ti) : is_kind_(t) && subtype(t, ti))
        return ti
    end
    if held !== nothing && closed && subtype(kind_of(held), ti) && !subtype(all_types(), ti)
        if t isa PData || (t::PTypeOf).egal || held isa PBottomType
            says(held isa PBottomType)
            return kind_of(held)
        end
        ok === nothing || return says(false)
    end
    if held === nothing && is_kind_(t)
        local kept = subtype(t, ti) && !subtype(all_types(), ti)
        says(kept)
        kept && return nothing
        return unmarked(m, at) && closed ? decl : all_types()
    end
    if unmarked(m, at) && closed
        says(same_type(t, decl))
        return decl === t ? nothing : decl
    end
    ok !== nothing && t isa PTypeOf && !t.egal && !(t.T isa PBottomType) && !closed && !from_vararg && return says(false)
    types_equal(t, all_types()) && return says(subtype(all_types(), ti) || tail)
    if held === nothing && !(t isa PData) && subtype(t, all_types())
        local widened = !tail && !(decl isa PTypeOf && !decl.egal && closed) && nested_widening(t, ti, closed)
        says(widened)
        return widened ? nothing : all_types()
    end
    if held !== nothing
        if closed && general_type(ti) && !is_called(m, at)
            says(false)
            return all_types()
        end
        decl isa PTypeOf && !decl.egal && closed && return says(true)
        if nested_type(t, closed)
            ok === nothing || return says(!tail && nested_widening(t, ti, closed))
            tail && return all_types()
            local d = meet(ti, all_types())
            return is_kind_(d) ? all_types() : d
        end
        return says(true)
    end
    if uncalled && closed && subtype(t, T_.Function) && subtype(T_.Function, ti)
        says(t === T_.Function)
        return T_.Function
    end
    return says(is_concrete(t))
end

function compilation_params(tt::PData, sparams::Vector{Any}, m::PMethod)::Union{Nothing,Vector{Any}}
    m.generator === nothing || return nothing
    local ds = (unwrap_all(m.sig)::PData).params
    local nargs, most = m.nargs, max_varargs(m)
    local nspec = most + nargs
    local np = length(tt.params)
    local va, unbound = tail_of(m.sig); local tva = tail_of(tt)[1]
    if !va
        (tva || np != nargs) && return nothing
    elseif !unbound
        (tva || np < nargs - 1) && return nothing
    else
        np < nspec && tva && return nothing
    end
    local out = copy(tt.params)
    local tail = tva ? last(out)::PVararg : nothing
    for i in 1:np
        local decl = slot_type(ds, i)
        local put = slot_kept(m, i, decl, rewrap(decl, m.sig), no_vararg(out[i]), false, nothing)
        put === nothing || (out[i] = put)
    end
    tail === nothing || out[np] isa PVararg || (out[np] = PVararg(out[np], tail.N))
    if np >= nspec && unbound
        local ti = most > 0 && nspec >= 2 ? out[nspec-1] : BOTTOM
        local all_in = true
        for j in nspec:length(out); subtype(no_vararg(out[j]), ti) || (all_in = false; break); end
        local t = if all_in
            PVararg(nested_type(ti, true) ? all_types() : ti, NOLENGTH)
        else
            tail_in_env(m.sig, sparams)
        end
        out = push!(out[1:nspec-1], t)
    end
    return out
end
dispatch_tuple(t::PData)::Bool = t.name === NAMES.Tuple && all(dispatched, t.params)
"`jl_normalize_to_compilable_sig`"
function compilable_sig(@nospecialize(t), sparams::Vector{Any}, m::PMethod, only::Bool)
    t isa PData || return only ? nothing : t
    local new = compilation_params(t, sparams, m)
    local out = new === nothing || same_types(new, t.params) ? t : tuple_type(new)::PData
    only || return out
    if !dispatch_tuple(t)
        out === t || (sparams = subtype_env(meet(out, m.sig), m.sig)[2])
        is_compilable(out, sparams, m) || return nothing
    end
    return out
end
"`jl_isa_compileable_sig`"
function is_compilable(@nospecialize(t), sparams::Vector{Any}, m::PMethod)::Bool
    t isa PData || return false
    !t.free || return false
    local ds = (unwrap_all(m.sig)::PData).params
    local np, nargs = length(t.params), m.nargs
    np == 0 && return nargs == 0
    m.generator === nothing || return (m.isva ? np >= nargs - 1 : np == nargs) && dispatch_tuple(t)
    if m.isva
        local unbound = tail_of(m.sig)[2]
        local low = nargs + max_varargs(m)
        local high = fact(m, F_VARARGS) == 255 && name_of_call(m.sig, 1) !== nothing ? typemax(Int) : low
        if last(t.params) isa PVararg
            unbound && low <= np <= high || return false
        else
            (np < nargs - 1 || unbound && np >= high) && return false
        end
    elseif np != nargs || last(t.params) isa PVararg
        return false
    end
    for i in 1:np
        local elt = t.params[i]
        if elt isa PVararg
            same_type(elt, tail_in_env(m.sig, sparams)) && continue
            elt = elt.T
            nested_type(elt, true) && return false
        end
        local decl = slot_type(ds, i)
        local ok = Ref(false)
        slot_kept(m, i, decl, rewrap(decl, m.sig), elt, t.params[i] isa PVararg, ok)
        ok[] || return false
    end
    return true
end

# A type without the diagonal rule: each place of a variable that only stands for concrete types gets a variable of its own (subtype.c
# jl_widen_diagonal), which is what `Type{<:t}` says of the values of `t`.
mutable struct Diagonal; var::Union{Nothing,PVar}; const inner::Vector{PVar}; cov::Int; inv::Int; end
counts(vs::Vector{Diagonal})::Vector{Tuple{Int,Int}} = Tuple{Int,Int}[(v.cov, v.inv) for v in vs]
function count_places!(@nospecialize(t), vs::Vector{Diagonal}, param::Int)::Nothing
    if t isa PUnion
        local before = counts(vs)
        count_places!(t.a, vs, param)
        local first_ = counts(vs)
        for i in eachindex(vs); vs[i].cov, vs[i].inv = before[i]; end
        count_places!(t.b, vs, param)
        for i in eachindex(vs); vs[i].cov = max(vs[i].cov, first_[i][1]); vs[i].inv = max(vs[i].inv, first_[i][2]); end
    elseif t isa PAll
        local hidden = nothing
        for v in vs; v.var === t.var && (hidden = v; v.var = nothing; break); end
        count_places!(t.body, vs, param)
        hidden === nothing || (hidden.var = t.var)
    elseif t isa PTypeOf
        count_places!(t.T, vs, 2)
    elseif t isa PData
        for p in t.params; count_places!(p, vs, t.name === NAMES.Tuple ? max(param, 1) : 2); end
    elseif t isa PVararg
        local n = t.N isa Int ? t.N : 2
        n > 0 && count_places!(t.T, vs, param)
        n > 1 && count_places!(t.T, vs, param)
        t.N isa NoLength || count_places!(t.N, vs, 2)
    elseif t isa PVar
        for v in vs
            v.var === t || continue
            param == 1 && v.cov < 2 && (v.cov += 1)
            param == 2 && v.inv < 2 && (v.inv += 1)
            return nothing
        end
        count_places!(t.ub, vs, 0)
    end
    return nothing
end
function part_places(@nospecialize(t), vs::Vector{Diagonal}, up::Int)
    if t isa PVar
        for v in vs
            v.inv == 0 && v.cov > (up > 1 ? 0 : 1) && v.var === t || continue
            up > 0 && return part_places(t.ub, vs, 2)
            local new = PVar(t.name, t.lb, t)
            push!(v.inner, new)
            return new
        end
    elseif t isa PAll
        local hidden = nothing
        for v in vs; v.var === t.var && (hidden = v; v.var = nothing; break); end
        local body = part_places(t.body, vs, up)
        hidden === nothing || (hidden.var = t.var)
        body === t.body || has_var(body, t.var) || return t
        local ub = part_places(t.var.ub, vs, up)
        ub === t.var.ub && return body === t.body ? t : PAll(t.var, body)
        local new = PVar(t.var.name, t.var.lb, ub)
        return make_all(new, subst(body, t.var, new))
    elseif t isa PUnion
        local a, b = part_places(t.a, vs, up), part_places(t.b, vs, up)
        a === t.a && b === t.b || return make_union(Any[a, b])
    elseif t isa PVararg
        up == 0 && (up = t.N isa Int && t.N <= 1 ? 0 : 1)
        local T = part_places(t.T, vs, up)
        T === t.T || return PVararg(T, t.N)
    elseif t isa PData && t.name === NAMES.Tuple
        local ps = Any[part_places(p, vs, up) for p in t.params]
        same_types(ps, t.params) || return tuple_type(ps)
    end
    return t
end
function widen_diagonal(@nospecialize(t), @nospecialize(all))
    local vs = Diagonal[]
    while all isa PAll; pushfirst!(vs, Diagonal(all.var, PVar[], 0, 0)); all = all.body; end
    count_places!(t, vs, 0)
    any(v -> v.cov > 1 && v.inv == 0, vs) || return t
    t = part_places(t, vs, 0)
    for v in vs, new in v.inner; t = make_all(new, t); end
    return t
end

# What the variables of a method's signature are for a call of these types, as the compiler wants it told (1.14's subtype.c
# subtype_unionall_envout_value): a value, or `svec(variable, certain)` where the types leave it open, `certain` saying whether every call of them
# gives it some value.
"Whether matching any value of `x` against `y` gives `v` a value."
function pins(@nospecialize(y), @nospecialize(x), v::PVar)::Bool
    y === v && return true
    y isa PTypeOf && return has_var(y.T, v)
    y isa PAll && return pins(y.body, x, v)
    x = x isa PVar ? x.ub : unwrap_all(x)
    if y isa PUnion
        for p in union_parts(x)
            local on_a = has_var(y.a, v) ? pins(y.a, p, v) : p === NAMES.any || !subtype(p, y.a)
            local on_b = has_var(y.b, v) ? pins(y.b, p, v) : p === NAMES.any || !subtype(p, y.b)
            on_a && on_b || return false
        end
        return true
    end
    y isa PData || return false
    y.name === NAMES.Tuple || return any(p -> has_var(p, v), y.params)
    local xs = x isa PData && x.name === NAMES.Tuple ? x.params : nothing
    for (i, p) in enumerate(y.params)
        if p isa PVararg
            has_var(p.N, v) && return true
            xs === nothing && continue
            for j in i:length(xs); !(xs[j] isa PVararg) && pins(p.T, xs[j], v) && return true; end
        else
            pins(p, xs === nothing ? NAMES.any : i <= length(xs) ? no_vararg(xs[i]) : no_vararg(last(xs)), v) && return true
        end
    end
    return false
end
"Whether each place of `v` is within a `Type{...}`, which tells types apart only by `==`."
only_in_type(@nospecialize(t), v::PVar)::Bool =
    t === v ? false : t isa PData ? all(p -> only_in_type(p, v), t.params) : t isa PUnion ? only_in_type(t.a, v) && only_in_type(t.b, v) :
    t isa PAll ? only_in_type(t.body, v) : t isa PVararg ? only_in_type(t.T, v) && only_in_type(t.N, v) : true
"The types met where `v` stands for the whole of an argument."
function gather!(out::Vector{Any}, @nospecialize(y), @nospecialize(x), v::PVar)::Nothing
    if y === v
        push!(out, x)
    elseif y isa PUnion
        for p in union_parts(x)
            (!has_var(y.a, v) && subtype(p, y.a) || !has_var(y.b, v) && subtype(p, y.b)) && (push!(out, nothing); continue)
            gather!(out, y.a, p, v); gather!(out, y.b, p, v)
        end
    elseif y isa PData && y.name === NAMES.Tuple
        local t = unwrap_all(x)
        t isa PData || return nothing
        t.name === NAMES.Tuple || return nothing
        for (i, p) in enumerate(t.params)
            i <= length(y.params) || last(y.params) isa PVararg || break
            gather!(out, slot_type(y.params, i), no_vararg(p), v)
        end
    end
    return nothing
end
"What `v` is in a type's parameters, where the types matched are of one name."
function fixed(@nospecialize(y), @nospecialize(x), v::PVar, within::Bool = false)
    y === v && return within ? x : nothing
    y isa PTypeOf && return x isa PTypeOf ? fixed(y.T, x.T, v, true) : x === KINDS.TypeofBottom ? fixed(y.T, BOTTOM, v, true) : nothing
    y isa PVararg && return x isa PVararg ? (local r = fixed(y.T, x.T, v, within); r === nothing && !(x.N isa NoLength) ? fixed(y.N, x.N, v, true) : r) : fixed(y.T, x, v, within)
    y isa PData || return nothing
    x isa PData || return nothing
    x.name === y.name && has_var(y, v) || return nothing
    for (i, p) in enumerate(y.params)
        i <= length(x.params) || break
        local r = fixed(p, x.params[i], v, within || y.name !== NAMES.Tuple)
        r === nothing || return r
    end
    return nothing
end
"Whether the members of a union passed for one argument give `v` values of their own."
function varies(@nospecialize(y), @nospecialize(x), v::PVar)::Bool
    y = no_vararg(y); x = no_vararg(x)
    has_var(y, v) || return false
    if x isa PUnion && y !== v
        local first_ = nothing
        for p in union_parts(x)
            local at = fixed(y, p, v)
            at === nothing && continue
            first_ === nothing ? (first_ = at) : same_type(first_, at) || return true
        end
        return false
    end
    y isa PData || return false
    y.name === NAMES.Tuple && x isa PData && x.name === NAMES.Tuple || return false
    for (i, p) in enumerate(x.params)
        i <= length(y.params) || last(y.params) isa PVararg || break
        varies(slot_type(y.params, i), p, v) && return true
    end
    return false
end
"Whether the value of `v` is met spelled as it is: in the one type of a `TypeEgal`, or a parameter outside every `Type`."
function spelled(@nospecialize(y), @nospecialize(x), v::PVar, within::Bool = false)::Bool
    y === v && return within
    y isa PTypeOf && return x isa PTypeOf ? x.egal && spelled(y.T, x.T, v, true) : x === KINDS.TypeofBottom && spelled(y.T, BOTTOM, v, true)
    y isa PVararg && return x isa PVararg ? spelled(y.T, x.T, v, within) || !(x.N isa NoLength) && spelled(y.N, x.N, v, true) : spelled(y.T, x, v, within)
    y isa PData || return false
    x isa PData || return false
    x.name === y.name && has_var(y, v) || return false
    for (i, p) in enumerate(y.params)
        i <= length(x.params) || break
        spelled(p, x.params[i], v, within || y.name !== NAMES.Tuple) && return true
    end
    return false
end
"Whether a variable that another one's bound names gets a value from that one's."
function bound_pins(vars::Vector{PVar}, found::Vector{Any}, @nospecialize(body), @nospecialize(left), v::PVar)::Bool
    for (i, u) in enumerate(vars)
        u !== v && i <= length(found) && has_var(u.ub, v) && pins(body, left, u) && pins(u.ub, found[i], v) && return true
    end
    return false
end
function compiler_env(@nospecialize(t), @nospecialize(sig))::Vector{Any}
    local vars, body = PVar[], sig
    while body isa PAll; push!(vars, body.var); body = body.body; end
    isempty(vars) && return Any[]
    local own, left = PVar[], t                              # the variables of the call's types stay as they are
    while left isa PAll; push!(own, left.var); left = left.body; end
    local ok, found = subtype_env(left, sig)
    local out = Any[]
    for (i, v) in enumerate(vars)
        local sure = pins(body, left, v) || ok && bound_pins(vars, found, body, left, v)
        local x = ok && i <= length(found) ? found[i] : v
        local at = fixed(body, left, v)
        if at !== nothing
            x = at
        elseif varies(body, left, v)
            x = v
        elseif has_var(body, v) && !in_invariant(body, v, false)   # (a variable of another's bound alone is what the subtype test found)
            local met = Any[]
            gather!(met, body, left, v)
            x = isempty(met) || any(isnothing, met) ? v : make_union(met)
        end
        if x === v
            push!(out, PSvec(Any[v, sure]))
        elseif has_free(x)
            push!(out, PSvec(Any[x, sure]))
        elseif has_var(body, v) && !in_invariant(body, v, false) && !leaf_bound(x)
            local wide = kinds_of(x)
            push!(out, leaf_bound(wide) ? wide : PSvec(Any[PVar(v.name, BOTTOM, x), sure]))
        elseif spelled(body, left, v) || any(u -> has_var(u.ub, v) && spelled(body, left, u), vars)
            push!(out, x)
        elseif ptype(x) && (has_var(body, v) ? only_in_type(body, v) : all(u -> !has_var(u.ub, v) || has_var(body, u) && only_in_type(body, u), vars))
            push!(out, PSvec(Any[PVar(v.name, x, x), true]))
        else
            push!(out, kind_or_self(x))
        end
    end
    return out
end
