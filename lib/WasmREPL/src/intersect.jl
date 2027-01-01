# The type both of two types hold (julia/src/subtype.c:4398-6640 jl_type_intersection), its names and its order of work kept.

"A variable while its type is intersected (`jl_varbinding_t`)."
mutable struct IB
    var::PVar
    lb::Any
    ub::Any
    const exists::Bool
    const depth0::Int
    kind::Int                       # `constraintkind`: 0 keeps the variable's bounds, 1 lowers the upper one, 2 raises the lower one
    inv::Int; cov::Int; all::Int    # where it occurred, and how often
    concrete::Bool
    inner::Vector{PVar}             # variables that belong around this one
    counts::Bool                    # it is a Vararg's length
    const inside::Bool              # its body has it in an invariant type
    widened::Bool
end
mutable struct IEnv
    vars::Vector{IB}
    stack::Vector{Bool}; at::Int    # the choices of unions
    depth::Int                      # invariant types around
    offset::Int                     # how much longer the left tuple's fixed part is
    seeing::Vector{Tuple{PVar,Any}}
    triangular::Int
    varargs::Int
    size::Int
end
const NOWHERE, COV, INV = 0, 1, 2
ilookup(e::IEnv, v::PVar)::Union{Nothing,IB} = (for i in lastindex(e.vars):-1:1; e.vars[i].var === v && return e.vars[i]; end; nothing)
is_inner(e::IEnv, v::PVar)::Bool = any(b -> any(w -> w === v, b.inner), e.vars)
"What a variable's bounds and counts were."
struct Saved; lb::Any; ub::Any; inv::Int; cov::Int; all::Int; inner::Vector{PVar}; end
isave(e::IEnv)::Vector{Saved} = Saved[Saved(b.lb, b.ub, b.inv, b.cov, b.all, copy(b.inner)) for b in e.vars]
function irestore!(e::IEnv, s::Vector{Saved}, bounds::Bool = true)::Nothing
    for i in 1:min(length(s), length(e.vars))
        local b, t = e.vars[i], s[i]
        b.inv = t.inv; b.cov = t.cov; b.all = t.all
        bounds && (b.lb = t.lb; b.ub = t.ub; b.inner = copy(t.inner))
    end
    return nothing
end
function occurred!(b::Union{Nothing,IB}, e::IEnv, pos::Int)::Nothing
    (b === nothing || pos == NOWHERE) && return nothing
    b.all += 1
    pos == INV && e.depth > b.depth0 ? (b.inv += 1) : (b.cov += 1)
    return nothing
end

"A question of subtyping in the bounds found so far, with every variable open (`true`), closed (`false`), or as it is; the bounds stay."
function sub_in(@nospecialize(x), @nospecialize(y), e::IEnv, open::Union{Nothing,Bool}; flip::Bool = false)::Bool
    x isa PBottomType && return true
    y === NAMES.any && return true
    local s = SEnv()
    for b in e.vars; push!(s.vars, VB(b.var, b.lb, b.ub, open === nothing ? xor(b.exists, flip) : open, 0, b.depth0, NAMES.any, false)); end
    s.depth = e.depth
    return forall_exists(x, y, s, false)
end
in_union(@nospecialize(u), @nospecialize(x))::Bool = same_type(u, x) || u isa PUnion && (local us = union_parts(u); for p in union_parts(x); in_types(p, us) || return false; end; true)
function join_simple(@nospecialize(a), @nospecialize(b))
    a isa PBottomType && return b
    b isa PBottomType && return a
    same_type(a, b) && return a
    (a === NAMES.any || b === NAMES.any) && return NAMES.any
    (ptype(a) || a isa PVar) && (ptype(b) || b isa PVar) || return a
    b isa PTypeOf && a isa PData && (b.egal || b.T isa PBottomType) && kind_of(b.T) === a && return a
    a isa PTypeOf && b isa PData && (a.egal || a.T isa PBottomType) && kind_of(a.T) === b && return b
    return make_union(Any[a, b])
end
function meet_simple(@nospecialize(a), @nospecialize(b))
    a === NAMES.any && return b
    b === NAMES.any || same_type(a, b) && return a
    b === NAMES.any && return a
    has_free(a) || has_free(b) || (subtype(a, b) && return a; subtype(b, a) && return b)
    return BOTTOM
end
"Whether `v` can be reached from `x` through the bounds of what is bound."
function reaches(@nospecialize(x), v::PVar, e::IEnv, seen::Vector{PVar} = PVar[])::Bool
    x isa PVar || return false
    x === v && return true
    any(w -> w === x, seen) && return false
    push!(seen, x)
    local b = ilookup(e, x)
    b === nothing && return reaches(x.ub, v, e, seen) || reaches(x.lb, v, e, seen)
    return reaches(b.ub, v, e, seen) || reaches(b.lb, v, e, seen)
end
function has_via(@nospecialize(x), v::PVar, e::IEnv, seen::Vector{PVar} = PVar[])::Bool
    (ptype(x) || x isa PVar) || return false
    x isa PVar || !(x isa PData) || x.free || return false
    has_var(x, v) && return true
    for b in e.vars
        has_var(x, b.var) && !any(w -> w === b.var, seen) || continue
        push!(seen, b.var)
        (has_via(b.lb, v, e, seen) || has_via(b.ub, v, e, seen)) && return true
    end
    return false
end
"Whether `v` occurs in `x` as a type's parameter."
inside(@nospecialize(x), v::PVar)::Bool = !(x isa PVar) && has_var(x, v) && (x isa PUnion ? inside(x.a, v) || inside(x.b, v) : x isa PAll ? inside(x.body, v) || inside(x.var.lb, v) || inside(x.var.ub, v) : true)
unsat(@nospecialize(t), v::PVar, e::IEnv)::Bool = inside(t, v) || (for b in e.vars; b.lb === v && b.ub === v && inside(t, b.var) && return true; end; false)
lower!(b::IB, @nospecialize(t), e::IEnv) = (reaches(t, b.var, e) || (b.ub = t); nothing)
raise!(b::IB, @nospecialize(t), e::IEnv) = (reaches(t, b.var, e) || (b.lb = t); nothing)

function aside(@nospecialize(x), @nospecialize(y), e::IEnv, depth::Int)
    x === NAMES.any && !(y isa PVar) && return y
    y === NAMES.any && !(x isa PVar) && return x
    in_union(x, y) && return y
    in_union(y, x) && return x
    local counts = isave(e)
    local d = e.depth
    e.depth = depth
    local out = inter_all(x, y, e)
    e.depth = d
    irestore!(e, counts, false)
    return out
end
"Every choice from the unions, each intersected, and all of them together."
function inter_all(@nospecialize(x), @nospecialize(y), e::IEnv)
    local stack, at, va = e.stack, e.at, e.varargs
    e.stack = Bool[]; e.varargs = 0
    local before = isave(e)
    local merged::Union{Nothing,Vector{Saved}} = nothing; local kept = n = 0; local out = BOTTOM
    while true
        e.at = 0
        local i = inter(x, y, e, NOWHERE)
        resize!(e.stack, e.at)
        while !isempty(e.stack) && e.stack[end]; pop!(e.stack); end
        local more = !isempty(e.stack)
        if i isa PBottomType
            irestore!(e, before)
        elseif kept > 0 || more
            local now = isave(e)
            merged = merged === nothing ? now : Saved[merge_one(before[i], merged[i], now[i]) for i in eachindex(now)]
            kept += 1
            irestore!(e, before)
        end
        out = out isa PBottomType ? i : i isa PBottomType ? out : make_union(Any[out, i])
        more || break
        n += 1
        if kept > 4 || n > 400_000
            out = y; merged = nothing
            irestore!(e, before)
            break
        end
        e.stack[end] = true
    end
    merged === nothing || irestore!(e, merged)
    e.stack, e.at, e.varargs = stack, at, va
    return out
end
function merge_one(b::Saved, m::Saved, w::Saved)::Saved
    local inner = copy(m.inner)
    for v in w.inner; any(u -> u === v, inner) || push!(inner, v); end
    return Saved(m.lb === b.lb || w.lb === b.lb ? b.lb : meet_simple(m.lb, w.lb), m.ub === b.ub || w.ub === b.ub ? b.ub : join_simple(m.ub, w.ub),
        max(m.inv, w.inv), max(m.cov, w.cov), max(m.all, w.all), inner)
end
pick!(e::IEnv)::Bool = (e.at += 1; e.at > length(e.stack) && push!(e.stack, false); e.stack[e.at])

function inter_union(@nospecialize(x), u::PUnion, e::IEnv, R::Bool, pos::Int)
    local closed = !has_free(x) && !has_free(u)
    if pos == INV || closed
        local vars = e.vars
        closed && (e.vars = IB[])
        local a = R ? inter_all(x, u.a, e) : inter_all(u.a, x, e)
        local b = R ? inter_all(x, u.b, e) : inter_all(u.b, x, e)
        e.vars = vars
        return join_simple(a, b)
    end
    local c = u
    if e.varargs > 0
        while c isa PUnion; c = pick!(e) ? c.b : c.a; end
    else
        disjoint(x, u) && return BOTTOM
        while c isa PUnion; c = disjoint(x, c.a) ? c.b : disjoint(x, c.b) ? c.a : pick!(e) ? c.b : c.a; end
    end
    return R ? inter(x, c, e, pos) : inter(c, x, e, pos)
end

"The variable is a number or another value that is no type."
function to_const!(b::IB, @nospecialize(v), e::IEnv, R::Bool)
    local off = R ? -e.offset : e.offset
    if b.lb isa PBottomType && b.ub === NAMES.any
        if off == 0
            b.lb = b.ub = v
        elseif v isa Int
            b.lb = b.ub = v + off
            off > 0 && return v
            return v + off
        else
            return BOTTOM
        end
    elseif v isa Int && (local lb = b.lb; lb isa Int)
        v + off == lb || return BOTTOM
        off < 0 && return lb
    elseif ptype(b.lb) || b.lb isa PVar || !values_egal(v, b.lb)
        return BOTTOM
    end
    return v
end
function length_below(v::PVar, b::Union{Nothing,IB}, e::IEnv, R::Bool)
    b === nothing && return v
    b.depth0 == e.depth || return BOTTOM
    b.inv += 1; b.all += 1
    local off = R ? -e.offset : e.offset
    local lb = b.lb
    if lb isa Int
        (lb < off || lb < 0) && return BOTTOM
        return off <= 0 ? lb : lb - off
    end
    if off > 0
        local n = PVar(v.name, BOTTOM, NAMES.any)
        push!(b.inner, n)
        return n
    end
    return v
end

function inter_var(v::PVar, @nospecialize(a), e::IEnv, R::Bool, pos::Int)
    local b = ilookup(e, v)
    if b === nothing
        is_inner(e, v) && return R ? aside(a, v.ub, e, 0) : aside(v.ub, a, e, 0)
        return a === NAMES.any || a === v || ptype(a) && !has_free(a) && !has_free(v.ub) && subtype(v.ub, a) ? v : BOTTOM
    end
    (reaches(b.lb, v, e) || reaches(b.ub, v, e)) && return a
    (for (w, s) in e.seeing; w === v && same_type(s, a) && return a; end)
    b.lb === b.ub && b.lb isa PVar && return R ? inter(a, b.lb, e, pos) : inter(b.lb, a, e, pos)
    ptype(a) || a isa PVar || return to_const!(b, a, e, R)
    (ptype(b.lb) || b.lb isa PVar) || return BOTTOM
    if pos == INV
        local ub
        if !has_free(a)
            sub_in(b.lb, a, e, true) && sub_in(a, b.ub, e, true) || return BOTTOM
            ub = a
        else
            if !has_free(b.ub) && b.ub === NAMES.any
                ub = a
            else
                local t = e.triangular
                e.triangular = R + 1
                ub = R ? aside(a, b.ub, e, b.depth0) : aside(b.ub, a, e, b.depth0)
                e.triangular = t
            end
            sub_in(b.lb, ub, e, true) || return BOTTOM
        end
        if ub !== v
            if has_free(ub)
                unsat(ub, v, e) && return BOTTOM
                reaches(ub, v, e) && return a
            end
            b.ub = ub
            if ub isa PUnion && !(a isa PUnion) || ub isa PAll && !(a isa PAll)
                ub = v
            else
                b.lb = ub
            end
        end
        return ub
    end
    push!(e.seeing, (v, a))
    local ub = R ? aside(a, b.ub, e, b.depth0) : aside(b.ub, a, e, b.depth0)
    pop!(e.seeing)
    ub isa PBottomType && return BOTTOM
    if e.triangular > 0 && (e.triangular - 1 == 1) != R
        unsat(ub, v, e) && return BOTTOM
        lower!(b, ub, e)
        return v
    end
    if b.kind == 1
        local wide = kinds_of(ub)
        if !same_type(wide, ub)
            lower!(b, wide, e)
            is_concrete(wide) && return ub
            b.widened = true
            return v
        end
        lower!(b, ub, e)
        return v
    elseif b.kind == 0
        !(a isa PVar) && sub_in(b.ub, a, e, false) && return v
        return ub
    end
    same_type(ub, a) && !(b.lb isa PBottomType) && return ub
    same_type(b.ub, b.lb) && return ub
    leaf_bound(ub) && raise!(b, ub, e)
    return ub
end

function omit_bad(@nospecialize(u), t::PVar)
    has_var(u, t) || return u
    if u isa PAll
        local v = u.var
        local body = omit_bad(u.body, t)
        has_var(body, v) || return body
        has_var(v.lb, t) && return BOTTOM
        local ub = omit_bad(v.ub, t)
        ub isa PBottomType && !(v.lb isa PBottomType) && return BOTTOM
        same_type(v.lb, ub) && return subst(body, v, ub)
        ub === v.ub && return PAll(v, body)
        local w = PVar(v.name, v.lb, ub)
        return PAll(w, subst(body, v, w))
    elseif u isa PUnion
        return join_simple(omit_bad(u.a, t), omit_bad(u.b, t))
    end
    return BOTTOM
end
put(@nospecialize(t), v::PVar, @nospecialize(val)) = try; subst(t, v, val); catch err; err isa Union{TypeError,ArgumentError} || rethrow(); nothing; end

"A variable that ends: the value it has, if one, or the variable that stands for it after, and whether that is written around another's bound."
mutable struct Ending
    const v::PVar; const b::IB; const e::IEnv
    const known::Bool; const val::Any
    new::PVar; wrapped::Bool
end
# what the bounds of the others say of this variable, which ends here
function settle!(x::Ending, @nospecialize(t), o::IB, w::PVar, upper::Bool)
    local v, b, e = x.v, x.b, x.e
    has_var(t, v) || return t
    if upper && b.ub === w
        t = omit_bad(t, v)
        has_var(t, v) || return t
    end
    if x.known
        local r = put(t, v, x.val)
        return r === nothing ? NAMES.any : r
    end
    t === v && return upper ? b.ub : b.lb
    if o === b || o.depth0 != b.depth0 || has_via(b.lb, w, e) || has_via(b.ub, w, e)
        return PAll(v, t)
    end
    if !x.wrapped
        x.wrapped = true
        pushfirst!(o.inner, x.new)
    end
    return x.new === v ? t : subst(t, v, x.new)
end
function settle_inner!(x::Ending, @nospecialize(res), o::IB)
    local v, b, e = x.v, x.b, x.e
    for i in eachindex(o.inner)
        local w = o.inner[i]
        w === x.new && continue
        has_var(w.lb, v) || has_var(w.ub, v) || continue
        local n = PVar(w.name, settle!(x, w.lb, o, w, false), settle!(x, w.ub, o, w, true))
        for k in eachindex(o.inner); o.inner[k] === w && (o.inner[k] = n; break); end
        res = subst(res, w, n)
        for p in e.vars; p.lb = subst(p.lb, w, n); p.ub = subst(p.ub, w, n); end
        !x.known && !x.wrapped && (b.lb = subst(b.lb, w, n); b.ub = subst(b.ub, w, n))
    end
    return res
end
function finish_var(@nospecialize(res), b::IB, e::IEnv)
    local v = b.var
    local known = b.ub isa Int && b.lb isa PVar || same_type(b.lb, b.ub) || b.cov > 0 && leaf_bound(b.ub) && !has_free(b.ub)
    if b.counts
        known && b.ub isa Int || b.lb isa PBottomType && b.ub === NAMES.any || b.lb isa PVar && b.ub === b.lb || return BOTTOM
    end
    local x = Ending(v, b, e, known, known ? b.ub : nothing, !known && !(b.lb === v.lb && b.ub === v.ub) ? PVar(v.name, b.lb, b.ub) : v, false)
    for o in e.vars
        has_var(o.lb, v) && b.lb === o.var && return BOTTOM
        if has_var(o.lb, v) || has_var(o.ub, v)
            local lb = settle!(x, o.lb, o, o.var, false)
            local ub = settle!(x, o.ub, o, o.var, true)
            ub isa PBottomType && !(lb isa PBottomType) && return BOTTOM
            o.lb = lb; o.ub = ub
        end
    end
    res = settle_inner!(x, res, b)
    for o in e.vars; res = settle_inner!(x, res, o); end
    if has_var(res, v)
        if known
            res = put(res, v, x.val)
            while res isa PAll && same_type(res.var.lb, res.var.ub); res = put(res.body, res.var, res.var.lb); end
            res === nothing && (res = BOTTOM)
        else
            local new = x.new
            new.lb === b.lb && new.ub === b.ub || new === v && x.wrapped || (new = PVar(v.name, b.lb, b.ub))
            new === v || (res = subst(res, v, new))
            x.wrapped || (res = make_all(new, res))
        end
    end
    for w in b.inner; res isa PBottomType || (res = make_all(w, res)); end
    return res
end

bounds_have(vars::Vector{IB}, v::PVar)::Bool = (for o in vars; has_var(o.lb, v) || has_var(o.ub, v) || continue; return true; end; false)
function inter_all_once(@nospecialize(t), u::PAll, e::IEnv, R::Bool, pos::Int, b::IB)
    length(e.vars) > 120 && return t
    if ilookup(e, u.var) !== nothing || bounds_have(e.vars, u.var) || has_var(t, u.var)
        return inter_all_once_(t, renamed(u), e, R, pos, b)
    end
    return inter_all_once_(t, u, e, R, pos, b)
end
function inter_all_once_(@nospecialize(t), u::PAll, e::IEnv, R::Bool, pos::Int, b::IB)
    b.var = u.var
    push!(e.vars, b)
    local res = R ? inter(t, u.body, e, pos) : inter(u.body, t, e, pos)
    b.concrete |= b.cov > 1 && leaf_bound(u.var.lb) && !b.inside
    if !(res isa PBottomType) && b.concrete && !(b.lb isa PVar) && !leaf_bound(b.lb)
        leaf_bound(kinds_of(b.lb)) || (res = BOTTOM)
    end
    pop!(e.vars)
    res isa PBottomType && return BOTTOM
    has_var(b.lb, u.var) && return BOTTOM
    b.ub = omit_bad(b.ub, u.var)
    b.ub isa PBottomType && (b.cov > 0 || !(b.lb isa PBottomType)) && return BOTTOM
    return finish_var(res, b, e)
end
function always_cov(@nospecialize(x), v::PVar, pos::Int)::Bool
    pos == INV && return false
    x === v && return pos == COV
    x isa PUnion && return always_cov(x.a, v, pos) && always_cov(x.b, v, pos)
    x isa PAll && return x.var !== v && always_cov(x.body, v, pos)
    x isa PVararg && return always_cov(x.T, v, pos)
    x isa PData && return (for p in x.params; always_cov(p, v, x.name === NAMES.Tuple ? COV : pos) && return true; end; false)
    return false
end
function in_inner_ub(@nospecialize(x), v::PVar)::Bool
    x isa PAll && return x.var !== v && (has_var(x.var.ub, v) || in_inner_ub(x.body, v))
    x isa PUnion && return in_inner_ub(x.a, v) || in_inner_ub(x.b, v)
    x isa PVararg && return in_inner_ub(x.T, v)
    x isa PTypeOf && return in_inner_ub(x.T, v)
    x isa PData && return x.free && (for p in x.params; in_inner_ub(p, v) && return true; end; false)
    return false
end
function inter_unionall(@nospecialize(t), u::PAll, e::IEnv, R::Bool, pos::Int)
    local held = in_invariant(u.body, u.var, false)
    local b = IB(u.var, u.var.lb, u.var.ub, R, e.depth, 0, 0, 0, 0, false, PVar[], false, held, false)
    local before = isave(e)
    local never = !in_inner_ub(u.body, u.var)
    leaf_bound(u.var.lb) && !held && never && always_cov(u.body, u.var, pos) && (b.kind = 1)
    local res = inter_all_once(t, u, e, R, pos, b)
    reset() = (b.inv = b.cov = b.all = 0)
    if !(res isa PBottomType)
        local first = b.kind
        if b.concrete || b.inv > 1 || b.inv > 0 && b.cov > 0
            b.kind = b.concrete ? 1 : 2
        elseif !(u.var.lb isa PBottomType)
            b.kind = 2
        elseif b.cov > 0 && b.all < 2 && !held && never
            b.kind = 1
        end
        if first != b.kind || b.concrete || b.inv == 1 && b.all > 1
            first == 1 && (b.lb = u.var.lb; b.ub = u.var.ub)
            irestore!(e, before, b.kind == 1)
            reset()
            res = inter_all_once(t, u, e, R, pos, b)
        end
    end
    if !(res isa PBottomType) && b.kind == 1 && b.widened
        if b.cov > 1
            if leaf_bound(b.ub)
                irestore!(e, before); b.lb = u.var.lb; reset()
                res = inter_all_once(t, u, e, R, pos, b)
            end
        else
            irestore!(e, before); b.lb = u.var.lb; b.ub = u.var.ub; b.kind = 0; b.widened = false; reset()
            res = inter_all_once(t, u, e, R, pos, b)
        end
    end
    return res
end

"For a parameter of a type: `nothing` where no type is both."
function inter_invariant(@nospecialize(x), @nospecialize(y), e::IEnv)
    e.offset == 0 && !has_free(x) && !has_free(y) && return types_equal(x, y) ? y : nothing
    e.depth += 1
    local out = inter(x, y, e, INV)
    e.depth -= 1
    x isa PVar && y isa PVar && out isa PVar && return out
    out isa PBottomType && return sub_in(x, BOTTOM, e, nothing) && sub_in(y, BOTTOM, e, nothing; flip = true) ? BOTTOM : nothing
    (ptype(x) || x isa PVar) && (ptype(y) || y isa PVar) || return out
    local bx, by = x isa PVar ? ilookup(e, x) : nothing, y isa PVar ? ilookup(e, y) : nothing
    (bx !== nothing && !ptype(bx.lb) && !(bx.lb isa PVar) || by !== nothing && !ptype(by.lb) && !(by.lb isa PVar)) && return out
    return sub_in(x, y, e, true) && sub_in(y, x, e, true) ? out : nothing
end

function inter_varargs(x::PVararg, y::PVararg, off::Int, e::IEnv, pos::Int)
    inter(x.T, y.T, e, pos == NOWHERE ? COV : pos) isa PBottomType && return BOTTOM
    local t = inter(x.T, y.T, e, COV)                                   # (twice: the diagonal rule)
    t isa PBottomType && return BOTTOM
    x.N isa NoLength && y.N isa NoLength && return PVararg(t, NOLENGTH)
    e.offset = off
    local xb, yb = x.N isa PVar ? ilookup(e, x.N) : nothing, y.N isa PVar ? ilookup(e, y.N) : nothing
    xb === nothing || (xb.counts = true)
    yb === nothing || (yb.counts = true)
    local n = if y.N isa NoLength; length_below(x.N, xb, e, false)
    elseif x.N isa NoLength; length_below(y.N, yb, e, true)
    else
        local i = inter_invariant(x.N, y.N, e)
        i === nothing || !(i isa Int || i isa PVar && i.lb isa PBottomType && i.ub === NAMES.any) ? BOTTOM : i
    end
    e.offset = 0
    n isa PBottomType && return BOTTOM
    return PVararg(t, n)
end
long_enough(@nospecialize(N), n::Int, e::IEnv, R::Bool)::Bool = !(N isa PVar) || (local i = R ? inter_invariant(n, N, e) : inter_invariant(N, n, e); !(i === nothing || i isa PBottomType))
function inter_tuple(x::PData, y::PData, e::IEnv, pos::Int)
    local xs, ys = x.params, y.params
    local lx, ly = length(xs), length(ys)
    lx == 0 && ly == 0 && return y
    local vx, vy = lx > 0 && xs[lx] isa PVararg, ly > 0 && ys[ly] isa PVararg
    !vx && !vy && lx != ly && return BOTTOM
    local out = Any[]
    local i = j = 1
    while true
        local a, b = i <= lx ? xs[i] : nothing, j <= ly ? ys[j] : nothing
        a === nothing && b === nothing && break
        if a === nothing || b === nothing
            a isa PVararg && long_enough(a.N, ly + 1 - lx, e, false) && break
            b isa PVararg && long_enough(b.N, lx + 1 - ly, e, true) && break
            return BOTTOM
        end
        if a isa PVararg && b isa PVararg
            local before = isave(e)
            e.varargs += 1
            local t = inter_varargs(a, b, ly - lx, e, pos)
            e.varargs -= 1
            if t isa PBottomType                                        # none of them, then
                irestore!(e, before)
                local n = max(i, j) - 1
                local xb = a.N isa PVar ? ilookup(e, a.N) : nothing
                local yb = b.N isa PVar ? ilookup(e, b.N) : nothing
                (other_length(xb, n - lx + 1) || other_length(yb, n - ly + 1)) && return BOTTOM
                xb === nothing || to_const!(xb, n - lx + 1, e, false)
                yb === nothing || to_const!(yb, n - ly + 1, e, true)
            else
                push!(out, t)
            end
            break
        end
        local t = inter(a isa PVararg ? a.T : a, b isa PVararg ? b.T : b, e, pos == NOWHERE ? COV : pos)
        t isa PBottomType && return BOTTOM
        push!(out, t)
        a isa PVararg || (i += 1)
        b isa PVararg || (j += 1)
    end
    same_types(out, xs) && return x
    same_types(out, ys) && return y
    return tuple_type(out)
end
"`x` is the type of one type, so it is the intersection itself or nothing is."
function inter_exact(x::PTypeOf, @nospecialize(y), e::IEnv, R::Bool, pos::Int)
    if y isa PTypeOf
        y.egal && return same_type(x.T, y.T) ? x : BOTTOM
        local i = R ? inter_invariant(y.T, x.T, e) : inter_invariant(x.T, y.T, e)
        return i === nothing || i isa PBottomType ? BOTTOM : x
    end
    return pos != INV && !has_free(y) && subtype(kind_of(x.T), y) ? x : BOTTOM
end
function inter_type_kind(x::PTypeOf, @nospecialize(y), e::IEnv)
    (is_any_type(y) || y === NAMES.any) && return x
    y isa PData || return BOTTOM
    local T = x.T
    if !(T isa PVar)
        dangling(T, e.vars) && return kind_of(T) === y ? x : BOTTOM
        for k in kinds_held(T); sub_in(k, y, e, true) && return x; end
        return BOTTOM
    end
    is_kind(y) || return BOTTOM
    y === KINDS.TypeofBottom && T.lb isa PBottomType && return PTypeOf(BOTTOM)
    return T.ub === NAMES.any ? y : x
end

other_length(b::Union{Nothing,IB}, n::Int)::Bool = b !== nothing && (local lb = b.lb; lb isa Int && lb != n)
"Two variables, `x` the outer of them; `R` where they changed sides."
function inter_vars(x::PVar, y::PVar, xb::Union{Nothing,IB}, yb::Union{Nothing,IB}, R::Bool, e::IEnv, pos::Int)
    if pos == INV
        local xin, yin = is_inner(e, x), is_inner(e, y)
        local xl = xb !== nothing ? xb.lb : xin ? x.lb : x; local xu = xb !== nothing ? xb.ub : xin ? x.ub : x
        local yl = yb !== nothing ? yb.lb : yin ? y.lb : y; local yu = yb !== nothing ? yb.ub : yin ? y.ub : y
        if xb !== nothing && yb !== nothing && xb.depth0 != yb.depth0
            occurred!(xb, e, pos); occurred!(yb, e, pos)
            return sub_in(yb.ub, yb.lb, e, nothing) ? y : BOTTOM
        end
        if xu === xl && xu isa PVar && xu !== x
            occurred!(xb, e, pos)
            y === xu && (occurred!(yb, e, pos); return y)
            R && (e.offset = -e.offset); local r = inter(xu, y, e, pos); R && (e.offset = -e.offset)
            return r
        end
        if yu === yl && yu isa PVar && yu !== y
            occurred!(yb, e, pos)
            R && (e.offset = -e.offset); local r = inter(x, yu, e, pos); R && (e.offset = -e.offset)
            return r
        end
        occurred!(xb, e, pos); occurred!(yb, e, pos)
        local off = R ? -e.offset : e.offset
        if !ptype(yl) && !(yl isa PVar)
            xb !== nothing && return to_const!(xb, yl, e, R)
            return xl isa PBottomType && xu === NAMES.any && off == 0 ? yl : BOTTOM
        end
        if !ptype(xl) && !(xl isa PVar)
            yb !== nothing && return to_const!(yb, xl, e, !R)
            return yl isa PBottomType && yu === NAMES.any && off == 0 ? xl : BOTTOM
        end
        inside(xu, y) && !(xu isa PUnion) || inside(yu, x) && !(yu isa PUnion) ? (return BOTTOM) : nothing
        yu === xu || sub_in(xl, yu, e, true) && sub_in(yl, xu, e, true) || return BOTTOM
        (has_via(xu, y, e) || has_via(xu, x, e)) && (has_via(yu, x, e) || has_via(yu, y, e)) && return y
        local d = xb !== nothing ? xb.depth0 : yb !== nothing ? yb.depth0 : 0
        local ub = R ? aside(yu, xu, e, d) : aside(xu, yu, e, d)
        local lb = reaches(xl, y, e) ? yl : join_simple(xl, yl)
        if yb !== nothing && off == 0
            yb.lb = lb
            reaches(ub, y, e) || (yb.ub = ub)
        end
        xb !== nothing && off == 0 && !reaches(y, x, e) && (xb.lb = xb.ub = y)
        return off < 0 ? x : y
    end
    occurred!(xb, e, pos); occurred!(yb, e, pos)
    xb !== nothing && yb !== nothing && (xb.concrete && !yb.concrete || xb.lb === xb.ub && xb.lb === y) && return inter_var(x, y, e, R, pos)
    return inter_var(y, x, e, !R, pos)
end
position(e::IEnv, b::IB)::Int = (for i in eachindex(e.vars); e.vars[i] === b && return i; end; 0)
"The meet of `a` with the supertype of `b`'s name `a` has none of: whether a supertype of `a` has `b`'s name, and meets it."
function inter_super(a::PData, b::PData, e::IEnv, pos::Int, right::Bool)::Union{Nothing,Bool}
    local up = a::Any
    while up isa PData && up !== NAMES.any && up.name !== b.name; up = super_of(up); end
    up === NAMES.any && return nothing
    local s = super_of(a)
    return !((right ? inter(b, s, e, pos) : inter(s, b, e, pos)) isa PBottomType)
end
function inter(@nospecialize(x), @nospecialize(y), e::IEnv, pos::Int)
    x === y && return y
    if x isa PVar && y isa PVar
        local xb, yb = ilookup(e, x), ilookup(e, y)
        local xf, yf = xb === nothing && !is_inner(e, x), yb === nothing && !is_inner(e, y)
        xf && yf && return BOTTOM
        if xb !== nothing && yb !== nothing && position(e, xb) < position(e, yb)
            return inter_vars(y, x, yb, xb, true, e, pos)
        end
        return inter_vars(x, y, xb, yb, false, e, pos)
    elseif x isa PVar
        occurred!(ilookup(e, x), e, pos)
        return inter_var(x, y, e, false, pos)
    elseif y isa PVar
        occurred!(ilookup(e, y), e, pos)
        return inter_var(y, x, e, true, pos)
    end
    ptype(x) && ptype(y) || return same_type(x, y) ? y : BOTTOM
    (x isa PBottomType || y isa PBottomType) && return BOTTOM
    if e.offset == 0 && !has_free(x) && !has_free(y)
        subtype(x, y) && return x
        subtype(y, x) && return y
    end
    if x isa PUnion
        in_union(x, y) && return y
        y isa PUnion && in_union(y, x) && return x
        return inter_union(y, x, e, false, pos)
    end
    if y isa PUnion
        in_union(y, x) && return x
        x isa PAll && (has_free(x) || has_free(y)) && return inter_unionall(y, x, e, false, pos)
        return inter_union(x, y, e, true, pos)
    end
    y === NAMES.any && return x
    x === NAMES.any && return y
    if x isa PAll
        y isa PAll || return inter_unionall(y, x, e, false, pos)
        local before = isave(e)
        local a = inter_unionall(y, x, e, false, pos)
        local b = BOTTOM
        if a isa PAll && (local in_ = a.body; in_ isa PAll) && (has_var(in_.var.ub, a.var) || has_var(in_.var.lb, a.var))
            irestore!(e, before, false)
            b = inter_unionall(x, y, e, true, pos)
        end
        if !has_free(a) && !has_free(b)
            subtype(a, b) && return b
            subtype(b, a) && return a
        end
        return join_simple(a, b)
    end
    y isa PAll && return inter_unionall(x, y, e, true, pos)
    x isa PTypeOf && x.egal && return inter_exact(x, y, e, false, pos)
    y isa PTypeOf && y.egal && return inter_exact(y, x, e, true, pos)
    if x isa PTypeOf && y isa PTypeOf
        local i = inter_invariant(x.T, y.T, e)
        return i === nothing ? BOTTOM : PTypeOf(i)
    end
    if x isa PTypeOf || y isa PTypeOf
        pos == INV && return BOTTOM
        return x isa PTypeOf ? inter_type_kind(x, y, e) : inter_type_kind(y, x, e)
    end
    return inter_data(x::PData, y::PData, e, pos)
end
function inter_data(x::PData, y::PData, e::IEnv, pos::Int)
    if x.name === y.name
        x.name === NAMES.Tuple && return inter_tuple(x, y, e, pos)
        local new = Any[]
        for k in eachindex(x.params)
            local i = inter_invariant(x.params[k], y.params[k], e)
            i === nothing && return BOTTOM
            push!(new, i)
        end
        same_types(new, x.params) && return x
        same_types(new, y.params) && return y
        return make_type(x.name, new)
    end
    pos == INV && return BOTTOM
    local up = inter_super(x, y, e, pos, false)
    up === nothing || return up ? x : BOTTOM
    up = inter_super(y, x, e, pos, true)
    up === nothing || return up ? y : BOTTOM
    return BOTTOM
end

is_call(@nospecialize(t))::Bool = t isa PData && t.name === NAMES.Tuple && !t.free && all(p -> p isa PTypeOf ? !(p.T isa PVar) : is_concrete(p) && !is_kind(p), t.params)
function meet(@nospecialize(a), @nospecialize(b))
    subtype(a, b) && return a
    subtype(b, a) && return b
    (disjoint(a, b) || is_call(a) || is_call(b)) && return BOTTOM
    return inter_all(a, b, IEnv(IB[], Bool[], 0, 0, 0, Tuple{PVar,Any}[], 0, 0, 0))
end
