# The types of a running page: an open world, where a program adds types and methods as it runs, beside the closed one of the
# compiled module. Ported from the prototype Julia's own subtyping was written from (julia v0.6.4 examples/juliatypes.jl, MIT), with
# what `julia/src/subtype.c` added since that a call can meet: the diagonal rule, a Vararg's length, `Type{T}` and the kinds.

"A type variable."
mutable struct PVar
    const name::Symbol
    lb::Any
    ub::Any
end
"What reads the rest of a record when it is first asked for: `fill_name!`, `fill_binding!`, `fill_methods`, `fill_code`. The image has one kind, the session that builds it another."
abstract type Lazy end

const _ids = Ref{UInt}(0)
"An identity no other object has. (The low bits are spread: tables take a hash modulo their size.)"
fresh_id()::UInt = mix(_ids[] += 1, UInt(0x517cc1b727220a95))
"A hash of a text's bytes, the same wherever it is computed (FNV-1a, mixed)."
function text_hash(s::String)::UInt
    local h = 0xcbf29ce484222325
    for i in 1:ncodeunits(s); h = (h ⊻ codeunit(s, i)) * 0x100000001b3; end
    return mix(h, UInt(ncodeunits(s)))
end

"What the types of one name share (`Core.TypeName`): `vars`, the variables its fields' types and its supertype are written over."
mutable struct PName
    const name::Symbol
    mod::Any
    vars::Vector{PVar}
    super::Any                     # over `vars`
    types::Vector{Any}             # over `vars`
    names::Vector{Symbol}
    abstract::Bool
    mutable::Bool
    primitive::Int                 # its bits, or 0
    ninit::Int                     # fields every `new` gives
    wrapper::Any
    const made::Dict{UInt,Vector{Any}}
    singleton::Any                 # for a function's type: the name of the function
    fill::Union{Nothing,Lazy}      # what reads the rest of this record, until it has
    const id::UInt                 # its identity: the same in the session that builds the image and in the page
    methods::Union{Nothing,Lazy,Vector{Any}}       # of the functions of this type,
    constructors::Union{Nothing,Lazy,Vector{Any}}  # and of the type itself (a call of `T(…)`)
    const consts::Vector{Int}      # a mutable type's fields declared `const`,
    const atomics::Vector{Int}     # and those `@atomic`
    marks::Int                     # what inference is told of the function: max_methods, constprop_heuristic and concrete_only, a byte each
    prim::Int                      # its type's place in `PRIMS`, or 0; -1 until asked
end
PName(name::Symbol, mod, id::UInt = fresh_id()) = PName(name, mod, PVar[], nothing, Any[], Symbol[], false, false, 0, 0, nothing, Dict{UInt,Vector{Any}}(), nothing, nothing, id, nothing, nothing, Int[], Int[], 0, -1)
"A type of a name: `Int64`, `Array{Float64,1}`, `Tuple{Int64,Vararg{Any}}`, `Integer`."
mutable struct PData
    const name::PName
    const params::Vector{Any}
    const free::Bool               # a variable nothing here binds occurs in it
    super::Any
    types::Any
    concrete::Int8                 # -1 until asked
    instance::Any
    native::Any                    # the module's own type, where it has one
    const id::UInt
    bits::Int8                     # whether its values are plain bits, -1 until asked
    flags::Int                     # `DataType.flags`, -1 until asked
end
PData(n::PName, p::Vector{Any}, f::Bool, s, t, c::Int8, i, v, id::UInt) = PData(n, p, f, s, t, c, i, v, id, Int8(-1), -1)
mutable struct PUnion; const a::Any; const b::Any; end
mutable struct PAll; const var::PVar; const body::Any; end
struct PVararg; T::Any; N::Any; end
struct NoLength end
const NOLENGTH = NoLength()
struct PBottomType end
const BOTTOM = PBottomType()
"`Type{T}`, of every type equal to `T`; `TypeEgal{T}` where `egal`, of `T` itself alone."
mutable struct PTypeOf; const T::Any; const egal::Bool; end
PTypeOf(@nospecialize(T)) = PTypeOf(T, false)
"The type of the one value `x`, a type (julia/src/jltypes.c jl_wrap_TypeEgal, jl_inst_arg_tuple_type)."
exactly(@nospecialize(x)) = x isa PBottomType ? KINDS.TypeofBottom : PTypeOf(x, !has_free(x))
const PType = Union{PData,PUnion,PAll,PBottomType,PTypeOf}

ptype(@nospecialize(x)) = x isa PType

# ---- identity ---------------------------------------------------------------------------------------------------------------


has_free(@nospecialize(x))::Bool = has_free(x, nothing)
struct Bound; var::PVar; up::Union{Nothing,Bound}; end
bound_in(v::PVar, env::Union{Nothing,Bound})::Bool = (while env !== nothing; env.var === v && return true; env = env.up; end; false)
any_free(ps::Vector{Any}, env::Union{Nothing,Bound})::Bool = (for p in ps; has_free(p, env) && return true; end; false)
function has_free(@nospecialize(x), env::Union{Nothing,Bound})::Bool
    x isa PVar && return !bound_in(x, env)
    x isa PData && return x.free && (env === nothing || any_free(x.params, env))
    x isa PUnion && return has_free(x.a, env) || has_free(x.b, env)
    x isa PAll && return has_free(x.var.lb, env) || has_free(x.var.ub, env) || has_free(x.body, Bound(x.var, env))
    x isa PVararg && return has_free(x.T, env) || has_free(x.N, env)
    x isa PTypeOf && return has_free(x.T, env)
    return false
end
any_var(ps::Vector{Any}, v::PVar, from::Int = 1)::Bool = (for i in from:length(ps); has_var(ps[i], v) && return true; end; false)
function has_var(@nospecialize(x), v::PVar)::Bool
    x isa PVar && return x === v
    x isa PData && return x.free && any_var(x.params, v)
    x isa PUnion && return has_var(x.a, v) || has_var(x.b, v)
    x isa PAll && return x.var !== v && (has_var(x.var.lb, v) || has_var(x.var.ub, v) || has_var(x.body, v))
    x isa PVararg && return has_var(x.T, v) || has_var(x.N, v)
    x isa PTypeOf && return has_var(x.T, v)
    return false
end

"Whether two lists hold the same types in the same order."
function same_types(a::Vector{Any}, b::Vector{Any}, env::Vector{Pair{PVar,PVar}} = Pair{PVar,PVar}[])::Bool
    length(a) == length(b) || return false
    for k in eachindex(a); same_type(a[k], b[k], env) || return false; end
    return true
end
"Whether two lists hold the same objects in the same order."
all_same(a::Vector{Any}, b::Vector{Any})::Bool = length(a) == length(b) && (for i in eachindex(a); a[i] === b[i] || return false; end; true)
in_types(@nospecialize(t), ts::Vector{Any})::Bool = (for u in ts; same_type(t, u) && return true; end; false)
"`===` of two types, or of two values in a type's parameters."
function same_type(@nospecialize(a), @nospecialize(b), env::Vector{Pair{PVar,PVar}} = Pair{PVar,PVar}[])::Bool
    a === b && return true
    if a isa PData
        b isa PData || return false
        a.name === b.name && length(a.params) == length(b.params) || return false
        !a.free && !b.free && a.name !== NAMES.Tuple && return false      # one object each
        return same_types(a.params, b.params, env)
    elseif a isa PVar
        b isa PVar || return false
        for i in lastindex(env):-1:1
            env[i].first === a && return env[i].second === b
        end
        return false
    elseif a isa PUnion
        b isa PUnion || return false
        local as, bs = union_parts(a), union_parts(b)
        length(as) == length(bs) || return false
        for x in as
            local found = false
            for y in bs; same_type(x, y, env) && (found = true; break); end
            found || return false
        end
        return true
    elseif a isa PAll
        b isa PAll || return false
        a.var.name === b.var.name || return false
        same_type(a.var.lb, b.var.lb, env) && same_type(a.var.ub, b.var.ub, env) || return false
        push!(env, a.var => b.var)
        local ok = same_type(a.body, b.body, env)
        pop!(env)
        return ok
    elseif a isa PVararg
        return b isa PVararg && same_type(a.T, b.T, env) && same_type(a.N, b.N, env)
    elseif a isa PTypeOf
        return b isa PTypeOf && a.egal == b.egal && same_type(a.T, b.T, env)
    end
    ptype(b) || b isa PVar || b isa PVararg ? false : values_egal(a, b)
end
hash_type(@nospecialize(x))::UInt = hash_type(x, UInt(17))
hash_types(ts::Vector{Any}, h::UInt)::UInt = (for t in ts; h = hash_type(t, h); end; h)
function hash_type(@nospecialize(x), h::UInt)::UInt
    x isa PData && x.name.name === :AnyType && return mix(UInt(3), mix(UInt(11), mix(UInt(7), h)))      # (as of `Type`, which it equals)
    x isa PData && x.name.name === :TypeofBottom && return mix(UInt(23), h)                                            # (as of `Type{Union{}}`)
    x isa PData && return !x.free && x.name !== NAMES.Tuple ? mix(x.id, h) : hash_types(x.params, mix(x.name.id, h))
    x isa PVar && return mix(UInt(3), h)
    x isa PUnion && return (local u = UInt(0); for p in union_parts(x); u ⊻= hash_type(p, UInt(5)); end; mix(u, h))
    x isa PAll && return hash_type(x.body, mix(UInt(7), h))
    x isa PVararg && return hash_type(x.T, hash_type(x.N, h))
    x isa PTypeOf && return x.T isa PBottomType && !x.egal ? mix(UInt(23), h) : hash_type(x.T, mix(x.egal ? UInt(19) : UInt(11), h))
    x isa PBottomType && return mix(UInt(13), h)
    return mix(value_hash(x), h)
end
mix(a::UInt, h::UInt)::UInt = (h ⊻ a) * 0x9e3779b97f4a7c15 + (h >> 29)

union_parts(@nospecialize(x))::Vector{Any} = union_parts!(Any[], x)
union_parts!(out::Vector{Any}, @nospecialize(x)) = x isa PUnion ? union_parts!(union_parts!(out, x.a), x.b) : push!(out, x)

# ---- making types ------------------------------------------------------------------------------------------------------------

filled(n::PName)::PName = (local f = n.fill; f === nothing || (n.fill = nothing; fill_name!(f, n)); n)
"The type of a name with these parameters, one object for each where no variable is free."
function make_type(n::PName, params::Vector{Any})::PData
    return n === NAMES.Tuple ? make_type_(n, tuple_params(params)) : make_type_(n, params)
end
function make_type_(n::PName, params::Vector{Any})::PData
    local free = any_free(params, nothing)
    free && return PData(n, params, true, nothing, nothing, Int8(0), nothing, nothing, UInt(0))
    local h = hash_types(params, UInt(1))
    local bucket = get!(() -> Any[], n.made, h)
    for d in bucket
        local p = (d::PData).params
        same_types(p, params) && return d
        n !== NAMES.Tuple && equal_params(p, params) && return d
    end
    local d = PData(n, params, false, nothing, nothing, Int8(-1), nothing, nothing, mix(n.id, h))
    push!(bucket, d)
    return d
end
"Whether two lists of parameters are `==` one by one: outside a `Tuple` those make one type, the first that was made (jltypes.c typekey_eq)."
function equal_params(a::Vector{Any}, b::Vector{Any})::Bool
    length(a) == length(b) || return false
    for i in eachindex(a)
        same_type(a[i], b[i]) || ptype(a[i]) && ptype(b[i]) && types_equal(a[i], b[i]) || return false
    end
    return true
end
# Vararg{T,2} is T, T
function tuple_params(params::Vector{Any})::Vector{Any}
    isempty(params) && return params
    local l = last(params)
    l isa PVararg || return params
    local n = l.N
    n isa Int || return params
    n < 0 && throw(ArgumentError(string("Vararg length is negative: ", n)))
    local out = params[1:end-1]
    for _ in 1:n; push!(out, l.T); end
    return out
end
tuple_type(params::Vector{Any})::PData = make_type(NAMES.Tuple, params)

struct Env; var::PVar; val::Any; up::Union{Nothing,Env}; end
subst(@nospecialize(x), v::PVar, @nospecialize(val)) = subst(x, Env(v, val, nothing))
function subst(@nospecialize(x), env::Env)
    if x isa PVar
        local e = env
        while true
            e.var === x && return e.val
            local up = e.up
            up === nothing && return x
            e = up
        end
    elseif x isa PData
        x.free || return x
        local ps = Any[subst(p, env) for p in x.params]
        all_same(ps, x.params) && return x
        return make_type(x.name, ps)
    elseif x isa PUnion
        return make_union(Any[subst(p, env) for p in union_parts(x)])
    elseif x isa PAll
        has_free(x) || return x
        local lb, ub = subst(x.var.lb, env), subst(x.var.ub, env)
        local v = PVar(x.var.name, lb, ub)
        return make_all(v, subst(x.body, Env(x.var, v, env)))
    elseif x isa PVararg
        return PVararg(subst(x.T, env), subst(x.N, env))
    elseif x isa PTypeOf
        return PTypeOf(subst(x.T, env), x.egal)
    end
    return x
end
make_all(v::PVar, @nospecialize(body)) = !has_var(body, v) ? body : body === v ? (v.ub) : PAll(v, body)
"`Union{...}`: flat, none of its members in another (`jl_type_union`)."
function make_union(ts::Vector{Any})
    local flat = Any[]
    for t in ts
        for p in union_parts(t)
            p isa PBottomType || in_types(p, flat) || push!(flat, p)
        end
    end
    local keep = trues(length(flat))
    for i in eachindex(flat), j in eachindex(flat)
        i != j && keep[i] && keep[j] || continue
        has_free(flat[i]) || has_free(flat[j]) || (keep[i] = !subtype(flat[i], flat[j]))
    end
    local out = flat[keep]
    isempty(out) && return BOTTOM
    for i in 2:length(out)                                   # (an insertion sort, as Julia's: equal ones stay as they came)
        local x, j = out[i], i
        while j > 1 && part_order(out[j-1], x) > 0; out[j] = out[j-1]; j -= 1; end
        out[j] = x
    end
    local all = out[end]
    for i in length(out)-1:-1:1; all = PUnion(out[i], all); end
    return all
end
"Julia's order of a union's members (`union_sort_cmp`): types of one value, other types, `where` types; then by name, module and parameters."
function part_order(@nospecialize(a), @nospecialize(b))::Int
    local p, q = part_class(a), part_class(b)
    return p == q ? name_order(unwrap_all(a), unwrap_all(b)) : p - q
end
part_class(@nospecialize(t))::Int = t isa PTypeOf ? 1 : t isa PData ? (local n = filled(t.name); t.name !== NAMES.Tuple && isempty(n.types) && !n.abstract && !n.mutable && n.primitive == 0 ? 0 : 1) : 2
function name_order(@nospecialize(a), @nospecialize(b))::Int
    a isa PTypeOf && b isa PTypeOf && return a.T isa PData && b.T isa PData ? name_order(a.T, b.T) : 0
    local p, q = a isa PTypeOf ? "Type" : a isa PData ? String(a.name.name) : "", b isa PTypeOf ? "Type" : b isa PData ? String(b.name.name) : ""
    p == q || return cmp(p, q)
    a isa PData && b isa PData || return 0
    a.name.mod isa PModule && b.name.mod isa PModule && (local c = cmp(String(a.name.mod.name), String(b.name.mod.name)); c == 0 || return c)
    for i in 1:min(length(a.params), length(b.params))
        local x, y = a.params[i], b.params[i]
        (x === y || !(x isa Union{PData,PTypeOf} && y isa Union{PData,PTypeOf} || x isa PAll && y isa PAll)) && continue
        local c = name_order(unwrap_all(x), unwrap_all(y))
        c == 0 || return c
    end
    return 0
end
unwrap_all(@nospecialize(t)) = (while t isa PAll; t = t.body; end; t)
"A type of the given variables, the first the outermost."
wrap_all(vars::Vector{PVar}, @nospecialize(t)) = (for i in length(vars):-1:1; t = PAll(vars[i], t); end; t)
rewrap_all(@nospecialize(t), @nospecialize(u)) = u isa PAll ? make_all(u.var, rewrap_all(t, u.body)) : t

"`T{p}` (`jl_apply_type1`)."
function apply_type1(t::PAll, @nospecialize(p))
    local v = t.var
    if !(p isa PVar || has_free(p) || has_free(v.lb) || has_free(v.ub))
        ok = v.ub === NAMES.any && v.lb isa PBottomType || (ptype(p) ? subtype(p, v.ub) && subtype(v.lb, p) : false)
        ok || err(:TypeError, (local b = unwrap_all(t); b isa PData ? b.name.name : :Type), string(v.name), v, p)
    end
    return subst(t.body, v, p)
end

function super_of(d::PData)
    d.super === nothing || return d.super
    d === NAMES.any && return d
    d.name === NAMES.Tuple && return (d.super = NAMES.any)
    local n = filled(d.name)
    return d.super = subst_all(n.super, n.vars, d.params)
end
function subst_all(@nospecialize(x), vars::Vector{PVar}, vals::Vector{Any})
    local env = nothing
    for i in eachindex(vars); env = Env(vars[i], vals[i], env); end
    return env === nothing ? x : subst(x, env)
end
"The types of a type's fields."
function field_types(d::PData)::Vector{Any}
    d.types === nothing || return d.types
    d.name === NAMES.Tuple && return (d.types = d.params)
    if d.name === NAMES.NamedTuple
        local T = d.params[2]
        return d.types = (unwrap_all(T isa PVar ? T.ub : T)::PData).params
    end
    local n = filled(d.name)
    return d.types = Any[subst_all(t, n.vars, d.params) for t in n.types]
end
function field_names(d::PData)::Vector{Symbol}
    d.name === NAMES.NamedTuple && return d.params[1] isa PTuple ? Symbol[s for s in (d.params[1]::PTuple).v] : Symbol[]
    return filled(d.name).names
end

all_concrete(ts::Vector{Any})::Bool = (for t in ts; is_concrete(t) || return false; end; true)
is_concrete(@nospecialize(t))::Bool = t isa PData && concrete(t)
function concrete(d::PData)::Bool
    d.concrete >= 0 && return d.concrete == 1
    local r = if d.name === NAMES.Tuple
        all_concrete(d.params)
    elseif d.name === NAMES.NamedTuple
        !d.free                                                # (its fields may be abstract, as a struct's may)
    else
        !filled(d.name).abstract
    end
    d.concrete = r
    return r
end

# ---- subtyping -----------------------------------------------------------------------------------------------------------------

"What is known of a variable while it is compared: `exists` for one of the right side, which some type is to be found for."
mutable struct VB
    var::PVar
    lb::Any
    ub::Any
    const exists::Bool
    cov::Int                        # where it occurs: in the arguments of a tuple,
    const depth0::Int               # and under how many invariant types it was bound
    const body::Any
    concrete::Bool
end
mutable struct UnionState; depth::Int; more::Bool; stack::Vector{Bool}; end
UnionState() = UnionState(1, false, Bool[])
mutable struct SEnv
    vars::Vector{VB}
    L::UnionState
    R::UnionState
    depth::Int                      # invariant types around
    out::Vector{Any}                # what the outermost variables of the right side came to
    want::Int                       # how many of those there are
end
SEnv(want::Int = 0) = SEnv(VB[], UnionState(), UnionState(), 0, Any[], want)
lookup(e::SEnv, v::PVar)::Union{Nothing,VB} = (for i in lastindex(e.vars):-1:1; e.vars[i].var === v && return e.vars[i]; end; nothing)

function subtype(@nospecialize(x), @nospecialize(y))::Bool
    x === y && return true
    x isa PBottomType && return true
    y === NAMES.any && return true
    if x isa PData && y isa PData && !x.free && !y.free && isempty(y.params)      # a type of no parameters: its place among the supertypes
        while x !== NAMES.any
            x === y && return true
            x = super_of(x)
        end
        return false
    end
    return forall_exists(x, y, SEnv(), false)
end
"Whether `x <: y`, and then what the variables of `y` came to, outermost first; one that came to nothing is itself."
function subtype_env(@nospecialize(x), @nospecialize(y))::Tuple{Bool,Vector{Any}}
    local n, t = 0, y
    while t isa PAll; n += 1; t = t.body; end
    local e = SEnv(n)
    local ok = forall_exists(x, y, e, false)
    return ok, e.out
end
types_equal(@nospecialize(a), @nospecialize(b))::Bool =
    !(ptype(a) && ptype(b)) ? same_type(a, b) : same_type(a, b) || subtype(a, b) && subtype(b, a)

struct Kept; lb::Any; ub::Any; cov::Int; concrete::Bool; end
snapshot(e::SEnv)::Vector{Kept} = Kept[Kept(v.lb, v.ub, v.cov, v.concrete) for v in e.vars]
restore!(e::SEnv, s::Vector{Kept})::Nothing = for i in 1:min(length(s), length(e.vars)); local v, k = e.vars[i], s[i]; v.lb = k.lb; v.ub = k.ub; v.cov = k.cov; v.concrete = k.concrete; end

# every choice from the unions on the left has some choice from those on the right
function forall_exists(@nospecialize(x), @nospecialize(y), e::SEnv, inv::Bool)::Bool
    local ok = exists(x, y, e, inv)
    if ok && e.L.more
        push!(e.L.stack, false)
        ok = forall_exists(x, y, e, inv)
        if ok
            e.L.stack[end] = true
            ok = forall_exists(x, y, e, inv)
        end
        pop!(e.L.stack)
    end
    return ok
end
function exists(@nospecialize(x), @nospecialize(y), e::SEnv, inv::Bool)::Bool
    e.L.depth = e.R.depth = 1
    e.L.more = e.R.more = false
    local before = isempty(e.vars) ? Kept[] : snapshot(e)
    e.want > 0 && isempty(e.vars) && empty!(e.out)
    local found = sub(x, y, e, inv)
    e.L.more && (restore!(e, before); return true)
    if e.R.more
        restore!(e, before)
        push!(e.R.stack, false)
        found = exists(x, y, e, inv)
        if !found
            restore!(e, before)
            e.R.stack[end] = true
            found = exists(x, y, e, inv)
        end
        pop!(e.R.stack)
    end
    return found
end
# a question of its own, inside another: its unions are chosen for it alone
function apart(@nospecialize(x), @nospecialize(y), e::SEnv, inv::Bool)::Bool
    local L, R = e.L, e.R
    e.L, e.R = UnionState(), UnionState()
    local ok = forall_exists(x, y, e, inv)
    e.L, e.R = L, R
    return ok
end
function check(@nospecialize(x), @nospecialize(y), e::SEnv)::Bool
    # (what a variable's bound holds counts apart from where the variable is)
    local counts = Int[]
    for v in e.vars; push!(counts, v.cov); v.cov = 0; end
    local ok = apart(x, y, e, false)
    for i in eachindex(counts); local v = e.vars[i]; v.cov = max(v.cov, counts[i]); end
    return ok
end
function equal(@nospecialize(x), @nospecialize(y), e::SEnv)::Bool
    x === y && return true
    ptype(x) || x isa PVar || ptype(y) || y isa PVar || return same_type(x, y)
    e.depth += 1
    local ok = apart(x, y, e, true) && apart(y, x, e, true)
    e.depth -= 1
    return ok
end

function choose(@nospecialize(t), u::PUnion, e::SEnv, inv::Bool, right::Bool)::Bool
    local s = right ? e.R : e.L
    if s.depth > length(s.stack)
        s.more = true
        return true
    end
    local second = s.stack[s.depth]
    s.depth += 1
    local c = second ? u.b : u.a
    return right ? sub(t, c, e, inv) : sub(c, t, e, inv)
end

function sub(@nospecialize(x), @nospecialize(y), e::SEnv, inv::Bool)::Bool
    if x isa PVar || y isa PVar
        x === y && !(x isa PVar && (local b = lookup(e, x); b !== nothing && b.exists)) && return true
        if x isa PVar && y isa PVar
            local a, b = lookup(e, x), lookup(e, y)
            occurs!(a, e, inv); occurs!(b, e, inv)
            x === y && return true
            if a !== nothing && a.exists
                b !== nothing && b.exists && return check(a.lb, b.ub, e)
                return var_below(x, a, y, e)
            end
            b !== nothing && b.exists && return var_above(y, b, x, e)
            a !== nothing && sub(a.ub, y, e, inv) && return true
            return a === nothing && b === nothing ? sub(x.ub, y, e, inv) && false : b !== nothing && sub(x, b.lb, e, inv)
        elseif x isa PVar
            y isa PUnion && !inv && !(local q = lookup(e, x); q !== nothing && q.exists) && return choose(x, y, e, inv, true)
            local a = lookup(e, x)
            occurs!(a, e, inv)
            a === nothing && return y === NAMES.any || sub(x.ub, y, e, inv)
            return a.exists ? var_below(x, a, y, e) : sub(a.ub, y, e, inv)
        else
            local b = lookup(e, y)
            local whole = b !== nothing && b.exists && (inv || x isa PAll)       # (the type itself is what the variable is)
            x isa PUnion && !whole && return choose(y, x, e, inv, false)
            x isa PAll && !whole && return with_var(x, y, e, inv, false)
            occurs!(b, e, inv)
            b === nothing && return x isa PBottomType
            return b.exists ? var_above(y, b, x, e) : sub(x, b.lb, e, inv)
        end
    end
    x === y && return true
    x isa PBottomType && return ptype(y)
    y === NAMES.any && return true                                       # (a plain value too: `Tuple{1} <: Tuple`)
    ptype(x) && ptype(y) || return same_type(x, y)
    x isa PUnion && y isa PUnion && same_type(x, y) && return true
    x isa PUnion && return choose(y, x, e, inv, false)
    # a variable of the left is any type at all, so it is there before one of the right is looked for
    x isa PAll && return (y isa PAll && same_type(x, y)) || with_var(x, y, e, inv, false)
    y isa PAll && return with_var(y, x, e, inv, true)
    # (the types equal to one may be of several kinds, which only the union holds together)
    y isa PUnion && x isa PTypeOf && !x.egal && !(x.T isa PVar) && !has_free(y) && !dangling(x.T, e.vars) && all(k -> subtype(k, y), kinds_held(x.T)) && return true
    y isa PUnion && return (x === y.a || x === y.b) || choose(x, y, e, inv, true)
    y isa PBottomType && return false
    if x isa PTypeOf
        if y isa PTypeOf
            y.egal && return x.egal && same_type(x.T, y.T)
            return equal(x.T, y.T, e)
        end
        (x.egal || dangling(x.T, e.vars)) && return sub(kind_of(x.T), y, e, inv)
        is_any_type(y) && return true
        x.T isa PVar && return false
        for k in kinds_held(x.T); sub(k, y, e, inv) || return false; end
        return true
    elseif y isa PTypeOf
        # a kind holds each type of its kind, so only `Type` itself holds it
        y.egal && return false
        x === KINDS.TypeofBottom && return equal(BOTTOM, y.T, e)
        return x isa PData && (is_kind(x) || is_any_type(x)) && y.T isa PVar && sub_all(y.T, e, inv)
    end
    local a, b = x::PData, y::PData
    while a.name !== b.name
        a === NAMES.any && return false
        a = super_of(a)
        a isa PData || return sub(a, b, e, inv)
    end
    a === b && return true
    a.name === NAMES.Tuple && return sub_tuple(a.params, b.params, e, inv)
    for i in eachindex(a.params)
        equal(a.params[i], b.params[i], e) || return false
    end
    return true
end
sub_all(v::PVar, e::SEnv, inv::Bool)::Bool = (local b = lookup(e, v); (b === nothing ? v.ub : b.ub) === NAMES.any)
occurs!(b::Union{Nothing,VB}, e::SEnv, inv::Bool)::Nothing = (b === nothing || inv && e.depth > b.depth0 || (b.cov += 1); nothing)

function var_below(v::PVar, b::VB, @nospecialize(a), e::SEnv)::Bool      # v <: a
    b.ub === a && return true
    (b.lb isa PBottomType || check(b.lb, a, e)) || return false
    b.ub = b.ub === NAMES.any || !ptype(a) && !(a isa PVar) || check(a, b.ub, e) ? a : b.ub
    return true
end
function var_above(v::PVar, b::VB, @nospecialize(a), e::SEnv)::Bool      # v >: a
    b.lb === a && return true
    b.ub === NAMES.any || check(a, b.ub, e) || return false
    b.lb = join_types(b.lb, a)
    return true
end
function join_types(@nospecialize(a), @nospecialize(b))
    a isa PBottomType && return b
    b isa PBottomType || a === b && return a
    b isa PBottomType && return a
    (a === NAMES.any || b === NAMES.any) && return NAMES.any
    (ptype(a) || a isa PVar) && (ptype(b) || b isa PVar) || return same_type(a, b) ? a : PUnion(a, b)
    if !has_free(a) && !has_free(b)
        subtype(a, b) && return b
        subtype(b, a) && return a
    end
    return PUnion(a, b)
end

# (the kind of the one value of a `TypeEgal{T}`, or of all those of a `Type{T}` where they are of one: subtype.c widen_Type_if_concrete)
kind_or_self(@nospecialize(t)) = t isa PTypeOf && !(t.T isa PVar) && (t.egal || length(kinds_held(t.T)) == 1) ? kind_of(t.T) : t
"Whether `t` is a type with free variables, none of them bound here: a type passed as a value, which is of its own kind (subtype.c typeeq_is_dangling_key)."
dangling(@nospecialize(t), vars::Vector)::Bool = !(t isa PVar) && has_free(t) && !any(b -> has_var(t, b.var), vars)
"The kinds the types equal to `t` may be of (subtype.c typeeq_kind_mask): `Int` is also `T where Int<:T<:Int`, a UnionAll."
function kinds_held(@nospecialize(t))::Vector{PData}
    t isa PBottomType && return PData[KINDS.TypeofBottom]
    local out = PData[KINDS.UnionAll]
    hold_kinds!(out, t)
    return out
end
hold!(out::Vector{PData}, k::PData)::Nothing = (k in out || push!(out, k); nothing)
hold_all!(out::Vector{PData})::Nothing = foreach(k -> hold!(out, k), (KINDS.TypeofBottom, KINDS.DataType, KINDS.Union, KINDS.UnionAll, KINDS.TypeEq::PData, KINDS.TypeEgal::PData))
function hold_kinds!(out::Vector{PData}, @nospecialize(t))::Nothing
    if t isa PBottomType; hold!(out, KINDS.TypeofBottom)
    elseif t isa PTypeOf
        hold!(out, t.egal ? KINDS.TypeEgal : KINDS.TypeEq)
        !t.egal && (t.T isa PVar || may_be_empty(t.T)) && hold!(out, KINDS.DataType)
    elseif t isa PData
        hold!(out, KINDS.DataType)
        t === KINDS.TypeofBottom && hold!(out, KINDS.TypeEq)
        if t.name === NAMES.Tuple
            for p in t.params
                may_be_union(p) && hold!(out, KINDS.Union)
                p isa PVararg || may_be_empty(p) && hold!(out, KINDS.TypeofBottom)
            end
        end
    elseif t isa PUnion
        local ps = union_parts(t)
        all(p -> p isa PData || p isa PTypeOf, ps) || return hold_all!(out)
        hold!(out, KINDS.Union)
        all(p -> p isa PData && p.name === NAMES.Tuple, ps) && hold!(out, KINDS.DataType)
        has_free(t) && foreach(p -> hold_kinds!(out, p), ps)
    elseif t isa PAll
        same_type(t.var.lb, t.var.ub) && return hold_kinds!(out, subst(t.body, t.var, t.var.lb))
        wrapper_like(t) || hold_kinds!(out, t.body)
    else; hold_all!(out)
    end
    return nothing
end
may_be_union(@nospecialize(p))::Bool = p isa PUnion || p isa PVararg || p isa PVar && !is_concrete(p.ub) && !(p.ub isa PBottomType) || p isa PAll && may_be_union(p.body) ||
    p isa PData && p.name === NAMES.Tuple && any(may_be_union, p.params)
may_be_empty(@nospecialize(p))::Bool = p isa PBottomType || p isa PVar && (p.lb isa PBottomType || p.lb isa PVar) || p isa PUnion && may_be_empty(p.a) && may_be_empty(p.b) ||
    p isa PAll && may_be_empty(p.body) || p isa PData && p.name === NAMES.Tuple && any(q -> !(q isa PVararg) && may_be_empty(q), p.params)
"Whether each variable is a parameter by itself, met once: such a type equals only other UnionAlls."
function wrapper_like(@nospecialize(t))::Bool
    local core = unwrap_all(t)
    core isa PData || return false
    core.name !== NAMES.Tuple || return false
    while t isa PAll
        local v = t.var
        same_type(v.lb, v.ub) || v.lb isa PBottomType && !has_free(v.ub) && count_occurs(t.body, v) == 1 && any(p -> p === v, core.params) || return false
        t = t.body
    end
    return true
end
kinds_of(@nospecialize(t)) = make_union(Any[kind_or_self(p) for p in union_parts(t)])
function in_invariant(@nospecialize(x), v::PVar, inv::Bool)::Bool
    x isa PVar && return x === v && inv
    x isa PData && return x.free && (for p in x.params; in_invariant(p, v, inv || x.name !== NAMES.Tuple) && return true; end; false)
    x isa PUnion && return in_invariant(x.a, v, inv) || in_invariant(x.b, v, inv)
    x isa PAll && return x.var !== v && (in_invariant(x.var.lb, v, inv) || in_invariant(x.var.ub, v, inv) || in_invariant(x.body, v, inv))
    x isa PVararg && return in_invariant(x.T, v, inv) || in_invariant(x.N, v, true)
    x isa PTypeOf && return in_invariant(x.T, v, true)
    return false
end
leaf_bound(@nospecialize(t))::Bool = t isa PBottomType || t isa PTypeOf || (t isa PData ? concrete(t) : !ptype(t) && !(t isa PVar))

bounds_have(vars::Vector{VB}, v::PVar)::Bool = (for o in vars; has_var(o.lb, v) || has_var(o.ub, v) || continue; return true; end; false)
"The same type with a variable of its own."
renamed(u::PAll)::PAll = (local v = PVar(u.var.name, u.var.lb, u.var.ub); PAll(v, subst(u.body, u.var, v)))
function with_var(u::PAll, @nospecialize(t), e::SEnv, inv::Bool, right::Bool)::Bool
    if lookup(e, u.var) !== nothing || !right && bounds_have(e.vars, u.var)
        return with_var_(renamed(u), t, e, inv, right)
    end
    return with_var_(u, t, e, inv, right)
end
function with_var_(u::PAll, @nospecialize(t), e::SEnv, inv::Bool, right::Bool)::Bool
    local b = VB(u.var, u.var.lb, u.var.ub, right, 0, e.depth, u.body, false)
    local outermost = right && length(e.out) < e.want && length(e.out) == length(e.vars)
    outermost && push!(e.out, u.var)
    local at = length(e.out)
    push!(e.vars, b)
    local ok = right ? sub(t, u.body, e, inv) : sub(u.body, t, e, inv)
    pop!(e.vars)
    if ok && !e.L.more && !e.R.more
        # the diagonal rule: a variable that occurs more than once, and only among a tuple's arguments, is one concrete type
        if right && (b.concrete || b.cov > 1 && leaf_bound(u.var.lb) && !in_invariant(u.body, u.var, false))
            if b.lb isa PVar
                local o = lookup(e, b.lb)
                o === nothing || !o.exists && !(o.cov > 1 && !in_invariant(o.body, o.var, false)) ? (ok = false) : (o.concrete = true)
            else
                leaf_bound(b.lb) || (b.lb = kinds_of(b.lb))
                ok = leaf_bound(b.lb)
            end
        end
    end
    outermost && ok && at <= length(e.out) && (e.out[at] = same_type(b.lb, b.ub) ? b.lb : !(b.lb isa PBottomType) ? kind_or_self(b.lb) : u.var)
    # what others were found to be may name this variable, which ends here
    ok && for o in e.vars
        o.exists || continue
        # a variable of the left stays in what was found, equal to nothing else; one outside an invariant type can be no type inside it
        if !right
            e.depth > o.depth0 || continue
            has_var(o.ub, u.var) && return false
            has_var(o.lb, u.var) && (o.lb = subst(o.lb, u.var, u.var.ub))      # above each of them: above their bound
            continue
        end
        has_var(o.lb, u.var) && (o.lb = subst(o.lb, u.var, b.lb isa PBottomType ? b.ub : b.lb))
        has_var(o.ub, u.var) && (o.ub = subst(o.ub, u.var, b.ub))
    end
    return ok
end

known_length(@nospecialize(N), e::SEnv) = N isa Int ? N : N isa PVar ? (local b = lookup(e, N); b !== nothing && b.lb isa Int ? b.lb : nothing) : nothing
function sub_tuple(xs::Vector{Any}, ys::Vector{Any}, e::SEnv, inv::Bool)::Bool
    local nx, ny = length(xs), length(ys)
    local vx = nx > 0 && xs[nx] isa PVararg ? xs[nx]::PVararg : nothing
    local vy = ny > 0 && ys[ny] isa PVararg ? ys[ny]::PVararg : nothing
    if vx !== nothing && (local k = known_length(vx.N, e)) isa Int
        xs = Any[xs[1:nx-1]; Any[vx.T for _ in 1:k]]
        nx = length(xs); vx = nothing
    end
    vx !== nothing && vy === nothing && return false
    vx === nothing && vy === nothing && nx != ny && return false
    local fx, fy = nx - (vx !== nothing), ny - (vy !== nothing)          # the fixed ones
    vx === nothing && fx < fy && return false
    vx !== nothing && fx < fy && return false                            # a tuple of fewer is among those of `vx`
    for i in 1:fx
        local y = i <= fy ? ys[i] : (vy::PVararg).T
        sub(xs[i], y, e, inv) || return false
    end
    if vx !== nothing
        sub(vx.T, vy.T, e, inv) || return false
        sub(vx.T, vy.T, e, inv) || return false                          # (two of them: the diagonal rule)
        vy.N isa NoLength && return true
        vx.N isa NoLength && return vy.N isa PVar && fx == fy && (local b = lookup(e, vy.N); b !== nothing && b.exists && b.lb isa PBottomType && b.ub === NAMES.any && !in_invariant_elsewhere(b))
        fx == fy && return equal(vx.N, vy.N, e)
        return false
    end
    (vy === nothing || vy.N isa NoLength) && return true
    return equal(fx - fy, vy.N, e)
end
in_invariant_elsewhere(b::VB)::Bool = count_occurs(b.body, b.var) > 1

# ---- the kinds of types ----------------------------------------------------------------------------------------------------------

mutable struct Names
    Tuple::PName; NamedTuple::PName
    any::PData
    Names() = new()
end
const NAMES = Names()
mutable struct Kinds
    DataType::PData; Union::PData; UnionAll::PData; TypeofBottom::PData; TypeEq::Any; TypeEgal::Any; TypeVar::PData; Vararg::PData
    Kinds() = new()
end
const KINDS = Kinds()
is_kind(x::PData)::Bool = x === KINDS.DataType || x === KINDS.Union || x === KINDS.UnionAll || x === KINDS.TypeofBottom || x === KINDS.TypeEq || x === KINDS.TypeEgal
"`Core.AnyType`, which every type is of and every kind is below: the same set as `Type`, and another object."
is_any_type(@nospecialize(x))::Bool = x isa PData && isempty(x.params) && x.name.name === :AnyType && x === super_of(KINDS.DataType)
function kind_of(@nospecialize(t))
    t isa PData && return KINDS.DataType
    t isa PUnion && return KINDS.Union
    t isa PAll && return KINDS.UnionAll
    t isa PBottomType && return KINDS.TypeofBottom
    t isa PTypeOf && return t.egal ? KINDS.TypeEgal : KINDS.TypeEq
    t isa PVar && return nothing
    return nothing
end

# ---- the more specific of two methods (julia/src/subtype.c:7365-7843 jl_type_morespecific) -------------------------------------------

struct Occ; var::PVar; n::Int; up::Union{Nothing,Occ}; end
num_occurs(v::PVar, env::Union{Nothing,Occ})::Int = (while env !== nothing; env.var === v && return env.n; env = env.up; end; 0)
function count_occurs(@nospecialize(t), v::PVar)::Int
    t === v && return 1
    t isa PUnion && return max(count_occurs(t.a, v), count_occurs(t.b, v))
    t isa PAll && return t.var === v ? 0 : count_occurs(t.body, v)
    t isa PVararg && return count_occurs(t.T, v) + count_occurs(t.N, v)
    t isa PTypeOf && return count_occurs(t.T, v)
    t isa PData && return t.free ? (local n = 0; for p in t.params; n += count_occurs(p, v); end; n) : 0
    return 0
end
wrapped(@nospecialize(x), env::Union{Nothing,Occ}) = (while env !== nothing; (ptype(x) || x isa PVar) && (x = make_all(env.var, x)); env = env.up; end; x)
sub_msp(@nospecialize(x), @nospecialize(y), @nospecialize(y0), env::Union{Nothing,Occ})::Bool =
    ptype(x) || x isa PVar ? (ptype(y) || y isa PVar) && subtype(wrapped(x, env), wrapped(y, env)) : same_type(x, y)
eq_msp(@nospecialize(a), @nospecialize(b), @nospecialize(a0), @nospecialize(b0), env::Union{Nothing,Occ})::Bool =
    a === b || (!(ptype(a) || a isa PVar) || !(ptype(b) || b isa PVar) ? same_type(a, b) : sub_msp(a, b, b0, env) && sub_msp(b, a, a0, env))

function nth(ps::Vector{Any}, i::Int)
    local n = length(ps)
    n == 0 && return nothing
    i < n && return ps[i]
    local l = ps[n]
    if l isa PVararg
        local k = l.N
        return k isa Int && i >= n + k ? nothing : l.T
    end
    return i == n ? ps[i] : nothing
end
"The Vararg a tuple type's parameters end with."
va_of(ps::Vector{Any})::Union{Nothing,PVararg} = isempty(ps) ? nothing : (local l = ps[end]; l isa PVararg ? l : nothing)
va_kind(ps::Vector{Any})::Int = (local l = va_of(ps); l === nothing ? 0 : l.N isa Int ? 1 : l.N isa PVar ? 2 : 3)      # none, a number, bound, unbound

function tuple_specific(c::PData, p::PData, @nospecialize(c0), @nospecialize(p0), inv::Bool, env::Union{Nothing,Occ})::Bool
    local cs, ps = c.params, p.params
    local plen, clen = length(ps), length(cs)
    plen == 0 && return false
    clen == 0 && return true
    local ck = va_kind(cs)
    local cva, pva = ck > 1, va_kind(ps) > 1
    local cdiag = pdiag = some = false
    local i = 1
    while true
        cva && pva && i > clen && i > plen && break
        local ce, pe = nth(cs, i), nth(ps, i)
        if ce === nothing
            pe === nothing && break
            return true
        end
        if pe === nothing
            !cva && !some && return false
            break
        end
        specific(pe, ce, p0, c0, inv, env) && return false
        !cdiag && ce isa PVar && num_occurs(ce, env) > 1 && (cdiag = true)
        !pdiag && pe isa PVar && num_occurs(pe, env) > 1 && (pdiag = true)
        cva && pva && i >= clen && i >= plen && (some || cdiag && !pdiag) && return true
        local cms = specific(ce, pe, c0, p0, inv, env)
        !cms && !sub_msp(ce, pe, p0, env) && return some && cva && ck == 2 && num_occurs((va_of(cs)::PVararg).N::PVar, env) > 1
        !cms && i == clen && clen == plen && !cva && pva && eq_msp(ce, pe, c0, p0, env) && ce isa PVar && pe isa PVar && !cdiag && pdiag && return false
        cms && (some = true)
        i += 1
    end
    cva && pva && clen > plen && (!pdiag || cdiag) && return true
    cva && !pva && !some && return false
    return some || cdiag && !pdiag
end
full_length(ps::Vector{Any})::Int = (local l = va_of(ps); local n = l === nothing ? nothing : l.N; n isa Int ? length(ps) + n - 1 : length(ps))
function fix_length(a::PData, b::PData, @nospecialize(a0), @nospecialize(b0), swap::Bool, env::Union{Nothing,Occ})::Int
    local n = length(a.params)
    local tail = full_length(b.params) - n + 1
    tail <= 0 && return -1
    local new = subst(a, (va_of(a.params)::PVararg).N::PVar, tail)::PData
    local changed = false
    for i in 1:n-1; a.params[i] === new.params[i] || (changed = true; break); end
    changed || return -1
    eq_msp(b, new, b0, a0, env) && return swap
    return swap ? specific(b, new, b0, a0, false, env) : specific(new, b, a0, b0, false, env)
end
plain_param(@nospecialize(p)) = p isa PVararg ? p.T : p
function bottom_param(@nospecialize(t))::Bool
    while true
        t = unwrap_all(t)
        if t isa PVar; t = t.ub
        elseif t isa PUnion; bottom_param(t.a) || return false; t = t.b
        else; return t === KINDS.TypeofBottom || t isa PTypeOf && is_bottom(t.T)
        end
    end
end
is_bottom(@nospecialize(t))::Bool = t isa PBottomType || t isa PVar && is_bottom(t.ub)
under(u::PAll, env::Union{Nothing,Occ})::Occ = Occ(u.var, count_occurs(u.body, u.var), env)
function specific(@nospecialize(a), @nospecialize(b), @nospecialize(a0), @nospecialize(b0), inv::Bool, env::Union{Nothing,Occ})::Bool
    a === b && return false
    if a isa PData && b isa PData && a.name === NAMES.Tuple && b.name === NAMES.Tuple
        for i in 1:max(length(a.params), length(b.params))
            local xa = i <= length(a.params) && bottom_param(plain_param(a.params[i]))
            local xb = i <= length(b.params) && bottom_param(plain_param(b.params[i]))
            xa == xb || return xa
        end
        local ka, kb = va_kind(a.params), va_kind(b.params)
        ka == 2 && kb < 2 && fix_length(a, b, a0, b0, false, env) == 1 && return true
        kb == 2 && ka < 2 && fix_length(b, a, b0, a0, true, env) == 0 && return false
        return tuple_specific(a, b, a0, b0, inv, env)
    end
    if !inv
        a === NAMES.any && return false
        b === NAMES.any && !(a isa PVar) && return true
    end
    if a isa PUnion
        b isa PAll && return specific(a, b.body, a0, b0, inv, under(b, env))
        sub_msp(b, a, a0, env) && return false
        if specific(a.a, b, a0, b0, inv, env) || specific(a.b, b, a0, b0, inv, env)
            return !(b isa PUnion && (specific(b.a, a, b0, a0, inv, env) || specific(b.b, a, b0, a0, inv, env)))
        end
        return false
    end
    if a isa PTypeOf && !inv
        b === KINDS.TypeofBottom && return false
        local T = a.T
        if T isa PVar
            b isa PData && is_kind(b) && !sub_msp(NAMES.any, T.ub, b0, env) && return true
        elseif T isa PBottomType
            sub_msp(b, TYPE[], TYPE[], env) && return true
        elseif b isa PData && is_kind(b)
            return true
        end
    end
    if b isa PUnion
        a isa PAll && return specific(a.body, b, a0, b0, inv, under(a, env))
        (specific(a, b.a, a0, b0, inv, env) || specific(a, b.b, a0, b0, inv, env)) && return !specific(b, a, b0, a0, inv, env)
        return false
    end
    if a isa PTypeOf && b isa PTypeOf
        local af, bf = has_free(a.T), has_free(b.T)
        !af && !bf && !types_equal(a.T, b.T) && return false
        specific(a.T, b.T, a0, b0, true, env) && (a.T isa PVar || !af || bf) && return true
        specific(b.T, a.T, b0, a0, true, env) && (b.T isa PVar || !bf || af) && return false
        return eq_msp(a.T, b.T, a0, b0, env) && !af && bf
    end
    a isa PData && is_kind(a) && b isa PTypeOf && !inv && (local V = b.T; V isa PVar && sub_msp(NAMES.any, V.ub, b0, env)) && return true
    if a isa PData && b isa PData
        a === KINDS.TypeofBottom && is_kind(b) && return true
        local t, up = a, false
        while t !== NAMES.any
            if t.name === b.name
                up && return true
                return params_specific(t, b, a0, b0, env)
            end
            t = super_of(t); up = true
            t isa PData || return false
        end
        return false
    end
    if a isa PVar
        if b isa PVar
            return specific(a.ub, b.ub, a0, b0, false, env) && !specific(a.lb, b.lb, a0, b0, false, env) ||
                specific(b.lb, a.lb, b0, a0, false, env) && !specific(b.ub, a.ub, b0, a0, false, env)
        end
        ptype(b) || return false
        if inv
            a.ub isa PBottomType && return true
            has_free(b) || return false
            eq_msp(a.ub, b, a0, b0, env) && return num_occurs(a, env) >= 2
        else
            b === NAMES.any && a.ub === NAMES.any && num_occurs(a, env) >= 2 && return true
        end
        return specific(a.ub, b, a0, b0, false, env)
    end
    if b isa PVar
        ptype(a) || return true
        if inv
            b.ub isa PBottomType && return false
            if has_free(a)
                specific(a, b.ub, a0, b0, false, env) && return true
                return eq_msp(a, b.ub, a0, b0, env) && num_occurs(b, env) < 2
            end
            return !disjoint(a, b.ub) && !specific(b.ub, a, b0, a0, false, env)
        end
        return specific(a, b.ub, a0, b0, false, env)
    end
    a isa PAll && return specific(a.body, b, a0, b0, inv, under(a, env))
    b isa PAll && return specific(a, b.body, a0, b0, inv, under(b, env))
    return false
end
function params_specific(a::PData, b::PData, @nospecialize(a0), @nospecialize(b0), env)::Bool
    local as = bs = 0
    local as1 = bs1 = ad = bd = false
    for i in eachindex(a.params)
        local x, y = a.params[i], b.params[i]
        local xf, yf = has_free(x), has_free(y)
        !xf && !yf && !types_equal(x, y) && return false
        if specific(x, y, a0, b0, true, env) && (x isa PVar || !xf || yf); as += 1
        elseif specific(y, x, b0, a0, true, env) && (y isa PVar || !yf || xf); bs += 1
        elseif eq_msp(x, y, a0, b0, env)
            !xf && yf ? (as += 1) : xf && !yf && (bs += 1)
        end
        y isa PVar && !(x isa PVar) && !ptype(x) ? (as1 = true) : x isa PVar && !(y isa PVar) && !ptype(y) && (bs1 = true)
        x isa PVar && any_var(a.params, x, i + 1) && (ad = true)
        y isa PVar && any_var(b.params, y, i + 1) && (bd = true)
    end
    as1 > bs1 && return true
    (bs1 > as1 || bs > as || bd > ad) && return false
    return as > bs || ad > bd
end
# whether two types plainly share no value (subtype.c:841 obviously_disjoint_, as `specific` asks it)
super_named(t::PData, n::PName) = (while t !== NAMES.any && t.name !== n; t = super_of(t); t isa PData || return NAMES.any; end; t)
function disjoint(@nospecialize(a), @nospecialize(b))::Bool
    (a === b || a === NAMES.any || b === NAMES.any || a === KINDS.TypeofBottom) && return false
    is_concrete(a) && is_concrete(b) && return !same_type(a, b)
    a, b = unwrap_all(a), unwrap_all(b)
    a isa PUnion && return disjoint(a.a, b) && disjoint(a.b, b)
    b isa PUnion && return disjoint(a, b.a) && disjoint(a, b.b)
    if a isa PData && b isa PData
        if a.name !== b.name
            return super_named(a, b.name) === NAMES.any && super_named(b, a.name) === NAMES.any
        end
        local tuple = a.name === NAMES.Tuple
        local na, nb = length(a.params), length(b.params)
        if tuple
            local va, vb = na > 0 && last(a.params) isa PVararg, nb > 0 && last(b.params) isa PVararg
            va && (na -= 1)
            vb && (nb -= 1)
        end
        for i in 1:min(na, nb)
            local x, y = a.params[i], b.params[i]
            (x isa PVar || y isa PVar) && continue
            if ptype(x) && ptype(y)
                tuple && (x isa PBottomType || y isa PBottomType) || disjoint(x, y) && return true
            elseif ptype(x) || ptype(y)
                (x === NAMES.any || y === NAMES.any) || return true
            elseif !same_type(x, y)
                return true
            end
        end
        return false
    end
    return a isa PBottomType || b isa PBottomType
end
const TYPE = Ref{Any}(nothing)           # `Type`
function more_specific(@nospecialize(a), @nospecialize(b))::Bool
    disjoint(a, b) && return false
    subtype(b, a) && return false
    subtype(a, b) && return true
    return specific(a, b, a, b, false, nothing)
end

# ---- a type's text, for errors ------------------------------------------------------------------------------------------------------

show_type(@nospecialize(t))::String = sprint(show_type, t)
function show_type(io::IO, @nospecialize(t))::Nothing
    if t isa PData
        print(io, t.name.name)
        isempty(t.params) && t.name !== NAMES.Tuple || (print(io, '{'); for (i, p) in enumerate(t.params); i > 1 && print(io, ", "); show_type(io, p); end; print(io, '}'))
    elseif t isa PUnion
        print(io, "Union{"); for (i, p) in enumerate(union_parts(t)); i > 1 && print(io, ", "); show_type(io, p); end; print(io, '}')
    elseif t isa PAll
        show_type(io, t.body); print(io, " where "); show_bounds(io, t.var)
    elseif t isa PVar; print(io, t.name)
    elseif t isa PVararg; print(io, "Vararg{"); show_type(io, t.T); t.N isa NoLength || (print(io, ", "); show_type(io, t.N)); print(io, '}')
    elseif t isa PTypeOf; print(io, t.egal ? "TypeEgal{" : "Type{"); show_type(io, t.T); print(io, '}')
    elseif t isa PBottomType; print(io, "Union{}")
    elseif t isa Union{Prim,Symbol}; show(io, t)
    else; print(io, '_')
    end
    return nothing
end
function show_bounds(io::IO, v::PVar)
    v.lb isa PBottomType || (show_type(io, v.lb); print(io, "<:"))
    print(io, v.name)
    v.ub === NAMES.any || (print(io, "<:"); show_type(io, v.ub))
end
