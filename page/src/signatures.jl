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
        t = subst(t, sig.var, v)
        v isa PVar && push!(open_, v)
        sig = sig.body
    end
    return PVararg(wrap_all(open_, t), vm.N isa NoLength ? NOLENGTH : vm.N isa PVar ? NOLENGTH : vm.N)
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
        local elt = no_vararg(out[i])
        local decl = slot_type(ds, i); local ti = rewrap(decl, m.sig)
        local at = min(i, nargs) - 1
        if is_kind_(ti)
            out[i] = elt = ti
        elseif elt isa PTypeOf && !(elt.T isa PVar)
            local kind = kind_of(elt.T)
            subtype(kind, ti) && !subtype(all_types(), ti) && (out[i] = elt = kind)
        elseif is_kind_(elt)
            subtype(elt, ti) && !subtype(all_types(), ti) || (out[i] = elt = all_types())
        end
        is_kind_(elt) && continue
        if unmarked(m, at) && !has_free(decl) && !is_kind_(decl)
            decl === elt || (out[i] = decl)
            continue
        end
        if elt isa PAll && types_equal(elt, all_types())
        elseif !(elt isa PData || elt isa PTypeOf) && subtype(elt, all_types())
            out[i] = all_types()
        elseif elt isa PTypeOf
            if !has_free(decl) && general_type(ti)
                is_called(m, at) || (out[i] = all_types())
            elseif elt.T isa PTypeOf && ((elt.T::PTypeOf).T isa PTypeOf || !has_free(decl))
                if i < nargs || !m.isva
                    local d = meet(ti, all_types())
                    out[i] = is_kind_(d) ? all_types() : d
                else
                    out[i] = all_types()
                end
            end
        end
        0 < at <= 8 && !is_called(m, at) && !has_free(decl) && subtype(elt, T_.Function) && subtype(T_.Function, ti) && (out[i] = T_.Function)
    end
    tail === nothing || out[np] isa PVararg || (out[np] = PVararg(out[np], tail.N))
    if np >= nspec && unbound
        local ti = most > 0 && nspec >= 2 ? out[nspec-1] : BOTTOM
        local all_in = true
        for j in nspec:length(out); subtype(no_vararg(out[j]), ti) || (all_in = false; break); end
        local t = if all_in
            PVararg(ti isa PTypeOf && ti.T isa PTypeOf ? all_types() : ti, NOLENGTH)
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
    t isa PData && !t.free || return false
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
            elt isa PTypeOf && elt.T isa PTypeOf && return false
        end
        local decl = slot_type(ds, i); local ti = rewrap(decl, m.sig)
        local at = min(i, nargs) - 1
        if unmarked(m, at) && !has_free(decl) && !is_kind_(decl)
            same_type(elt, decl) || return false
            continue
        end
        if is_kind_(elt)
            subtype(elt, ti) && !subtype(all_types(), ti) || return false
            continue
        end
        is_kind_(ti) && return false
        if unwrap_all(elt) isa PTypeOf
            local called = is_called(m, at) || has_free(decl)
            if types_equal(elt, all_types())
                !called && general_type(ti) || i >= nargs && m.isva || return false
                continue
            end
            !called && general_type(ti) && return false
            elt isa PTypeOf || return false
            elt.T === BOTTOM && return false
            local kind = kind_of(elt.T)
            subtype(kind, ti) && !subtype(all_types(), ti) && return false
            if elt.T isa PTypeOf && ((elt.T::PTypeOf).T isa PTypeOf || !has_free(decl))
                i < nargs || !m.isva || return false
                local d = meet(ti, all_types())
                !is_kind_(d) && types_equal(d, elt) || return false
            end
            continue
        end
        if 0 < at <= 8 && !is_called(m, at) && !has_free(decl) && subtype(elt, T_.Function) && subtype(T_.Function, ti)
            elt === T_.Function || return false
            continue
        end
        elt isa PData && concrete(elt) || return false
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
        t isa PData && t.name === NAMES.Tuple || return nothing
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
    y isa PTypeOf && return x isa PTypeOf ? fixed(y.T, x.T, v, true) : nothing
    y isa PVararg && return x isa PVararg ? (local r = fixed(y.T, x.T, v, within); r === nothing && !(x.N isa NoLength) ? fixed(y.N, x.N, v, true) : r) : fixed(y.T, x, v, within)
    y isa PData && x isa PData && x.name === y.name && has_var(y, v) || return nothing
    for (i, p) in enumerate(y.params)
        i <= length(x.params) || break
        local r = fixed(p, x.params[i], v, within || y.name !== NAMES.Tuple)
        r === nothing || return r
    end
    return nothing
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
            push!(out, PSvec(Any[PVar(v.name, BOTTOM, x), sure]))
        elseif ptype(x) && (has_var(body, v) ? only_in_type(body, v) : all(u -> !has_var(u.ub, v) || has_var(body, u) && only_in_type(body, u), vars))
            push!(out, PSvec(Any[PVar(v.name, x, x), true]))
        else
            push!(out, kind_or_self(x))
        end
    end
    return out
end
