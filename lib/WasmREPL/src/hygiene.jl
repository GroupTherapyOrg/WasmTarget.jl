# The renaming of what a macro introduces (julia/src/macroexpand.scm julia-expand-macroscope), its names and its order of work kept. Only
# `macroexpand` asks for it: what runs a program renames in JuliaLowering.

const HYGIENIC = Symbol("hygienic-scope")
"A name in a macro's own code, and what stands for it."
struct Renamed; from::Symbol; to::Any; end
struct HScope; env::Vector{Renamed}; mod::PModule; rest::Vector{Any}; up::Union{Nothing,HScope}; end
head_of(@nospecialize(e))::Symbol = is_expr(e) ? (e::PObj).f[1]::Symbol : :_
is_quoted(@nospecialize(e))::Bool = head_of(e) in (:quote, :top, :core, :globalref, :line, :break, :inert, :meta, :inbounds, :inline, :noinline, :loopinfo)
is_assign(@nospecialize(e))::Bool = head_of(e) === :(=)
unescape(@nospecialize(e)) = (while head_of(e) === :escape; e = args_of(e)[1]; end; e)
eventually_call(@nospecialize(e))::Bool = (local h = head_of(e); h === :call || (h === :where || h === :(::)) && !isempty(args_of(e)) && eventually_call(args_of(e)[1]))
function_def(@nospecialize(e))::Bool = (local h = head_of(e); h === :function || h === :-> || h === :(=) && length(args_of(e)) == 2 && eventually_call(args_of(e)[1]))
rebuilt(e::PObj, xs::Vector{Any})::PObj = make_expr(head_of(e), xs)

function typevar_names(ts::Vector{Any})::Vector{Any}
    local out = Any[]
    for t in ts
        t = unescape(t)
        local h = head_of(t)
        if h === :(<:) || h === :(>:); t = unescape(args_of(t)[1])
        elseif h === :comparison && length(args_of(t)) == 5; t = unescape(args_of(t)[3]) end
        t isa Symbol && push!(out, t)
    end
    return out
end
function arg_names!(out::Vector{Any}, @nospecialize(v), escaped::Bool)::Nothing      # try-arg-name
    if v isa Symbol
        escaped || push!(out, v)
        return nothing
    end
    local h = head_of(v)
    h === :_ && return nothing
    local a = args_of(v)
    if h === :(::); length(a) == 1 || arg_names!(out, a[1], escaped)
    elseif h === :... || h === :kw || h === :(=) || h === HYGIENIC; arg_names!(out, a[1], escaped)
    elseif h === :escape; escaped && push!(out, a[1])
    elseif h === :tuple; for x in a; arg_names!(out, x, escaped); end
    elseif h === :meta; length(a) == 2 && (a[1] === :nospecialize || a[1] === :specialize) && arg_names!(out, a[2], escaped) end
    return nothing
end
function positional_names(args::Vector{Any}, escaped::Bool = false)::Vector{Any}
    local out = Any[]
    for x in args; head_of(x) === :parameters || arg_names!(out, x, escaped); end
    for x in args; head_of(x) === :parameters && for y in args_of(x); head_of(y) === :... && arg_names!(out, y, escaped); end; end
    return out
end
function keyword_names(args::Vector{Any})::Vector{Any}
    local out = Any[]
    for escaped in (false, true), x in args; head_of(x) === :parameters && for y in args_of(x); head_of(y) === :... || arg_names!(out, y, escaped); end; end
    return append!(out, positional_names(args, true))
end
typedef_name(@nospecialize(e)) = (while head_of(e) === :curly || head_of(e) === :(<:); e = args_of(e)[1]; end; e)
typedef_vars(@nospecialize(e))::Vector{Any} = (while head_of(e) === :(<:); e = args_of(e)[1]; end; head_of(e) === :curly ? args_of(e)[2:end] : Any[])
function let_name(@nospecialize(e))                                          # let-decl-var
    while true
        local h = head_of(e)
        (h === HYGIENIC || h === :escape || h === :(::) && length(args_of(e)) > 1) || return h === :(::) ? nothing : e
        e = args_of(e)[1]
    end
end
let_binds(e::PObj)::Vector{Any} = (local b = args_of(e)[1]; head_of(b) === :block ? args_of(b) : Any[b])
"The call a function's head comes to, and the types' variables around it."
function call_of(@nospecialize(e), vars::Vector{Any})
    while head_of(e) === :where; append!(vars, args_of(e)[2:end]); e = args_of(e)[1]; end
    if head_of(e) === :(::) && length(args_of(e)) == 2 && head_of(args_of(e)[1]) === :call; e = args_of(e)[1]; end
    return e
end
"The names a form introduces (vars-introduced-by-patterns), or nothing where it is no such form."
function introduced(e::PObj)::Union{Nothing,Vector{Any}}
    local h = head_of(e); local a = args_of(e)
    if h === :macro && length(a) == 2 && head_of(a[1]) === :call
        return positional_names(args_of(a[1])[2:end])
    elseif (h === :function || h === :(=)) && length(a) == 2
        if h === :(=) && head_of(a[1]) === :curly; return typevar_names(args_of(a[1])[2:end]); end
        local vars = Any[]
        local c = call_of(a[1], vars)
        h === :function && head_of(c) === :tuple && return append!(positional_names(args_of(c)), typevar_names(vars))
        head_of(c) === :call || return isempty(vars) ? nothing : typevar_names(vars)
        local xs = args_of(c)
        local args = xs[2:end]
        if head_of(xs[1]) === :curly; append!(vars, args_of(xs[1])[2:end])
        elseif head_of(xs[1]) === :(::) && length(args_of(xs[1])) == 2; pushfirst!(args, args_of(xs[1])[1]) end
        return append!(positional_names(args), typevar_names(vars))
    elseif h === :-> && length(a) == 2
        local x = a[1]; local vars = Any[]
        while head_of(x) === :where; append!(vars, args_of(x)[2:end]); x = args_of(x)[1]; end
        return append!(positional_names(head_of(x) === :tuple ? args_of(x) : Any[x]), typevar_names(vars))
    elseif h === :where && length(a) >= 1
        return typevar_names(a[2:end])
    elseif h === :let && length(a) == 2                     # (each before those of the binding above it, as the Scheme conses them)
        local out = Any[]
        for b in let_binds(e)
            local u = unescape(b)
            if u isa Symbol || head_of(u) === :(::); pushfirst!(out, let_name(u))
            elseif is_assign(b) && length(args_of(b)) == 2
                u = unescape(args_of(b)[1])
                if u isa Symbol || head_of(u) === :(::); pushfirst!(out, let_name(u))
                elseif eventually_call(args_of(b)[1])
                    local f = args_of(b)[1]
                    while head_of(f) in (:call, :curly, :where) || head_of(f) === :(::) && eventually_call(f); f = args_of(f)[1]; end
                    pushfirst!(out, f)
                elseif head_of(args_of(b)[1]) === :tuple; prepend!(out, Any[let_name(x) for x in args_of(args_of(b)[1])])
                else; return nothing end
            else; return nothing end
        end
        return out
    elseif h === :for && length(a) == 2
        return Any[args_of(r)[1] for r in (head_of(a[1]) === :block ? args_of(a[1]) : Any[a[1]]) if is_expr(r)]
    elseif h === :generator && length(a) >= 2
        return Any[args_of(r)[1] for r in (head_of(a[2]) === :filter ? args_of(a[2])[2:end] : a[2:end]) if is_expr(r)]
    elseif h === :try && 3 <= length(a) <= 4
        return a[2] === false ? Any[] : Any[a[2]]
    elseif h === :struct && length(a) == 3
        return append!(Any[Renamed(:new, :new), own_name(typedef_name(a[2]))], typevar_names(typedef_vars(a[2])))
    elseif h === :abstract || h === :primitive
        return append!(Any[own_name(typedef_name(a[1]))], typevar_names(typedef_vars(a[1])))
    end
    return nothing
end
own_name(@nospecialize(e)) = (e = unescape(e); e isa Symbol ? Renamed(e, e) : nothing)
"Keywords keep their names: a caller writes them (keywords-introduced-by-patterns)."
function introduced_keywords(e::PObj)::Vector{Any}
    local h = head_of(e); local a = args_of(e)
    (h === :function || h === :(=)) && length(a) == 2 || return Any[]
    local c = call_of(a[1], Any[])
    return head_of(c) === :call ? keyword_names(args_of(c)[2:end]) : Any[]
end

function declared_name(@nospecialize(e))                                     # decl-var*
    while is_expr(e)
        local h = head_of(e)
        (h === HYGIENIC || h === :escape || h === :(::) && length(args_of(e)) == 1) && return nothing
        h in (:call, :(=), :curly, :(::), :where) || return e
        e = args_of(e)[1]
    end
    return e
end
"Go on where an escape leads out of a macro's code inside this code (resume-on-escape)."
function on_escape!(f::F, out::Vector{Any}, @nospecialize(e), blocks::Int)::Nothing where {F}
    is_expr(e) && !is_quoted(e) || return nothing
    local h = head_of(e)
    h in (:lambda, :module, :toplevel) && return nothing
    h === HYGIENIC && return on_escape!(f, out, args_of(e)[1], blocks + 1)
    h === :escape && return blocks == 0 ? f(out, args_of(e)[1]) : on_escape!(f, out, args_of(e)[1], blocks - 1)
    for x in args_of(e); on_escape!(f, out, x, blocks); end
    return nothing
end
function declared!(out::Vector{Any}, @nospecialize(e), what::Symbol, outer::Bool)::Nothing
    is_expr(e) && !is_quoted(e) && head_of(e) !== :escape || return nothing
    head_of(e) === HYGIENIC && return on_escape!((o, x) -> declared!(o, x, what, outer), out, args_of(e)[1], 0)
    if head_of(e) === what
        for x in args_of(e); push!(out, declared_name(x)); end
    elseif outer || !function_def(e)
        for x in args_of(e); declared!(out, x, what, false); end
    end
    return nothing
end
assigned_names!(out::Vector{Any}, @nospecialize(e))::Nothing = head_of(e) === :tuple ? (for x in args_of(e); assigned_names!(out, x); end; nothing) : (push!(out, declared_name(e)); nothing)
function assigned!(out::Vector{Any}, @nospecialize(e), outer::Bool)::Nothing
    is_expr(e) && !is_quoted(e) && head_of(e) !== :escape || return nothing
    local h = head_of(e); local a = args_of(e)
    h === HYGIENIC && return on_escape!((o, x) -> assigned!(o, x, outer), out, a[1], 0)
    if !outer && function_def(e)
        h === :-> || head_of(a[1]) === :tuple || push!(out, declared_name(a[1]))
    elseif h === :(=) && !function_def(e)
        assigned_names!(out, a[1]); assigned!(out, a[2], false)
    elseif h === :tuple
        for x in a; assigned!(out, is_assign(x) ? args_of(x)[2] : x, false); end
    else
        for x in a; assigned!(out, x, false); end
    end
    return nothing
end
has_name(xs::Vector{Any}, n::Symbol)::Bool = (for x in xs; x === n && return true; end; false)
has_name(env::Vector{Renamed}, n::Symbol)::Bool = (for x in env; x.from === n && return true; end; false)
function new_env(@nospecialize(e), env::Vector{Renamed}, outermost::Bool)::Vector{Renamed}
    is_expr(e) || return env
    local vars = is_quoted(e) ? nothing : introduced(e::PObj)
    vars === nothing && !outermost && return env
    local globals, mine = Any[], Any[]
    declared!(globals, e, :global, true)
    declared!(mine, e, :local, true); assigned!(mine, e, true)
    vars === nothing || append!(mine, vars)
    local out = Renamed[x for x in mine if x isa Renamed]
    # (delete-duplicates keeps the last of a name, of more than twenty the first; and a number is taken for each, those the scope around has renamed too)
    filter!(x -> x isa Symbol, mine)
    local first_kept = length(mine) > 20
    for (i, x) in enumerate(mine)
        !has_name(globals, x) && !any(j -> mine[j] === x, first_kept ? (1:i-1) : (i+1:length(mine))) || continue
        local to = Symbol(string("#", COUNTS[3] += 1, "#", x))
        has_name(env, x) || push!(out, Renamed(x, to))
    end
    is_quoted(e) || for k in introduced_keywords(e::PObj); k isa Symbol && push!(out, Renamed(k, k)); end
    return append!(out, env)
end

"`e` with the names it introduced renamed, and its other names those of the macro's module (resolve-expansion-vars)."
in_new_env(@nospecialize(e), s::HScope, inarg::Bool, outermost::Bool = false) =
    resolved(e, head_of(e) === :let ? s : HScope(new_env(e, s.env, outermost), s.mod, s.rest, s.up), inarg)
all_in_new_env(xs::Vector{Any}, s::HScope, inarg::Bool)::Vector{Any} = (local out = Any[]; for x in xs; push!(out, in_new_env(x, s, inarg)); end; out)
function resolved(@nospecialize(e), s::HScope, inarg::Bool)
    if e isa Symbol
        (e === :begin || e === :end || e === :ccall || e === :cglobal || all(==('_'), String(e))) && return e
        for r in s.env; r.from === e && return r.to; end
        return PObj(T_.GlobalRef, Any[s.mod, e, UNDEF])
    end
    is_expr(e) && !is_quoted(e) || return head_of(e) in (:meta, :inbounds, :loopinfo, :inline, :noinline) ? unescaped(e) : e
    local h = head_of(e); local a = args_of(e)
    if h === :escape
        local up = s.up
        return up === nothing ? without_scopes(a[1]) : in_new_env(a[1], up, inarg)
    elseif h === :global
        return rebuilt(e, Any[is_assign(x) ? make_expr(:(=), global_lhs(args_of(x)[1], s, inarg), in_new_env(args_of(x)[2], s, inarg)) : global_lhs(x, s, inarg) for x in a])
    elseif h === :toplevel
        return rebuilt(e, Any[x isa PObj && x.type === T_.LineNumberNode ? x : in_scopes(x, s) for x in a])
    elseif h in (:using, :import, :export, :line, :boundscheck, :purity)
        return unescaped(e)
    elseif h === :macrocall || h === :symboliclabel || h === :symbolicgoto || h === :ssavalue
        return e
    elseif h === :struct
        return make_expr(:struct, a[1], resolved(a[2], s, inarg), rebuilt(a[3], Any[field_resolved(x, s, inarg) for x in args_of(a[3])]))
    elseif h === :parameters
        return rebuilt(e, Any[(local u = unescape(x); resolved(!inarg && u isa Symbol ? make_expr(:kw, u, x) : x, s, false)) for x in a])
    elseif h === :->
        return make_expr(:->, in_lhs(arrow_args(a[1]), s, inarg), in_new_env(a[2], s, inarg))
    elseif h === :(=) || h === :function
        return rebuilt(e, pushfirst!(all_in_new_env(a[2:end], s, inarg), in_lhs(a[1], s, inarg)))
    elseif h === :kw
        length(a) == 2 || return e
        if head_of(a[1]) === :(::)
            local d = args_of(a[1])
            local t = resolved(last(d), s, inarg)
            return make_expr(:kw, length(d) == 1 ? make_expr(:(::), t) : make_expr(:(::), inarg ? resolved(d[1], s, inarg) : unescape(d[1]), t), in_new_env(a[2], s, inarg))
        end
        return make_expr(:kw, inarg ? resolved(a[1], s, inarg) : unescape(a[1]), in_new_env(a[2], s, inarg))
    elseif h === :let                                        # (the body first, as the Scheme does: the numbers follow)
        local inner = HScope(new_env(e, s.env, false), s.mod, s.rest, s.up)
        local body = resolved(a[2], inner, inarg)
        return make_expr(:let, make_expr(:block, Any[let_assign(b, s, inner, inarg) for b in let_binds(e)]), body)
    elseif h === :for                                        # (its scope is made on the way in and once more here, which takes numbers)
        new_env(e, s.env, false)
        local body = resolved(a[2], s, inarg)
        local rs = Any[let_assign(r, s, s, inarg) for r in ranges_of(a[1])]
        return make_expr(:for, length(rs) == 1 ? rs[1] : make_expr(:block, rs), body)
    elseif h === :generator
        new_env(e, s.env, false)
        local body = resolved(a[1], s, inarg)
        if head_of(a[2]) === :filter
            local f = args_of(a[2])
            return make_expr(:generator, body, make_expr(:filter, pushfirst!(Any[let_assign(r, s, s, inarg) for r in f[2:end]], resolved(f[1], s, inarg))))
        end
        return make_expr(:generator, pushfirst!(Any[let_assign(r, s, s, inarg) for r in a[2:end]], body))
    elseif h === HYGIENIC
        return in_new_env(a[1], HScope(Renamed[], a[2]::PModule, a[3:end], s), inarg, true)
    elseif h === :tuple
        return rebuilt(e, Any[is_assign(x) ? make_expr(:(=), unescape(args_of(x)[1]), in_new_env(args_of(x)[2], s, inarg)) : in_new_env(x, s, inarg) for x in a])
    end
    return rebuilt(e, all_in_new_env(a, s, inarg))
end
unescaped(e::PObj)::PObj = rebuilt(e, Any[unescape(x) for x in args_of(e)])
in_scopes(@nospecialize(x), s::HScope) = (local at = s; while true; x = make_expr(HYGIENIC, append!(Any[x, at.mod], at.rest)); at.up === nothing && return x; at = at.up::HScope; end)
ranges_of(@nospecialize(r))::Vector{Any} = head_of(r) === :escape ? Any[make_expr(:escape, x) for x in ranges_of(args_of(r)[1])] : head_of(r) === :block ? args_of(r) : Any[r]
let_assign(@nospecialize(b), s::HScope, inner::HScope, inarg::Bool) = !is_assign(b) ? resolved(b, inner, inarg) :
    make_expr(:(=), args_of(resolved(make_expr(:(=), args_of(b)[1], 0), inner, inarg))[1], resolved(args_of(b)[2], s, inarg))
function arrow_args(@nospecialize(e))
    head_of(e) === :tuple && return e
    head_of(e) === :escape && return make_expr(:escape, arrow_args(args_of(e)[1]))
    head_of(e) === :where && return rebuilt(e, pushfirst!(args_of(e)[2:end], arrow_args(args_of(e)[1])))
    return make_expr(:tuple, e)
end
function in_lhs(@nospecialize(e), s::HScope, inarg::Bool)                    # resolve-in-lhs
    local h = head_of(e)
    h === :where && return rebuilt(e, pushfirst!(all_in_new_env(args_of(e)[2:end], s, inarg), in_lhs(args_of(e)[1], s, inarg)))
    h === :(::) && length(args_of(e)) == 2 && return make_expr(:(::), in_lhs(args_of(e)[1], s, inarg), in_new_env(args_of(e)[2], s, inarg))
    h === :call && return rebuilt(e, pushfirst!(all_in_new_env(args_of(e)[2:end], s, true), in_new_env(args_of(e)[1], s, inarg)))
    h === :tuple && return rebuilt(e, all_in_new_env(args_of(e), s, true))
    return in_new_env(e, s, inarg)
end
function global_lhs(@nospecialize(e), s::HScope, inarg::Bool)                # unescape-global-lhs
    local h = head_of(e)
    h === :_ && return e
    h === :escape && return global_lhs(args_of(e)[1], s, inarg)
    (h === :parameters || h === :tuple) && return rebuilt(e, Any[global_lhs(x, s, inarg) for x in args_of(e)])
    (h === :(::) || h === :kw) && length(args_of(e)) == 2 && return rebuilt(e, Any[global_lhs(args_of(e)[1], s, inarg), in_new_env(args_of(e)[2], s, inarg)])
    return in_new_env(e, s, inarg)
end
reescape(@nospecialize(u), @nospecialize(x)) = (while head_of(x) === :escape; u = make_expr(:escape, u); x = args_of(x)[1]; end; u)
function field_resolved(@nospecialize(x), s::HScope, inarg::Bool)            # resolve-struct-field-expansion
    local u = unescape(x)
    is_expr(u) || return u
    local a = args_of(u)
    head_of(u) === :(::) && length(a) == 2 && return make_expr(:(::), unescape(a[1]), resolved(reescape(a[2], x), s, inarg))
    head_of(u) in (:const, :atomic) && return rebuilt(u, Any[field_resolved(reescape(a[1], x), s, inarg)])
    return in_new_env(x, s, inarg)
end
"Every macro's code in `e` resolved (julia-expand-macroscopes-)."
function without_scopes(@nospecialize(e))
    is_expr(e) && !(head_of(e) in (:inert, :module, :toplevel)) || return e
    local a = args_of(e)
    head_of(e) === HYGIENIC && return in_new_env(a[1], HScope(Renamed[], a[2]::PModule, a[3:end], nothing), false, true)
    return rebuilt(e, Any[without_scopes(x) for x in a])
end
