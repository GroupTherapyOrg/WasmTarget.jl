# `macroexpand` (julia/src/ast.c jl_expand_macros), and the expansion of a quote (julia/src/macroexpand.scm). What runs a program expands its
# macros through JuliaLowering; this one is what a macro itself calls, `@kwdef` and `@doc` among them.

const DOLLAR = Symbol('\$')
args_of(@nospecialize(x))::Vector{Any} = array_elems((x::PObj).f[2]::PObj)
is_expr(@nospecialize(x))::Bool = x isa PObj && x.type === T_.Expr
is_expr(@nospecialize(x), h::Symbol)::Bool = x isa PObj && x.type === T_.Expr && x.f[1] === h
make_expr(h::Symbol, xs::Vector{Any})::PObj = PObj(T_.Expr, Any[h, new_vector(T_.ArrayAny, xs)])
make_expr(h::Symbol, @nospecialize(xs...))::PObj = make_expr(h, Any[xs...])
core_ref(n::Symbol) = PObj(T_.GlobalRef, Any[ROOT.Core, n, UNDEF])
quoted(@nospecialize(x)) = PObj(T_.QuoteNode, Any[x])

struct Splat; xs::Vector{Any}; end
function contains_interpolation(@nospecialize(x))::Bool
    x isa PObj || return false
    x.type === T_.QuoteNode && return contains_interpolation(x.f[1])
    x.type === T_.Expr || return false
    x.f[1] === DOLLAR && return true
    for y in args_of(x); contains_interpolation(y) && return true; end
    return false
end
function quote_args(xs::Vector{Any}, d::Int)::Vector{Any}
    local out = Any[]
    for x in xs
        local y = quote_expansion(x, d)
        y isa Splat ? append!(out, y.xs) : push!(out, y)
    end
    return out
end
function quote_expansion(@nospecialize(x), d::Int)                # julia-bq-expand-
    (x isa Symbol || x isa PObj && x.type === T_.SSAValue) && return quoted(x)
    if x isa PObj && x.type === T_.QuoteNode
        contains_interpolation(x) || return make_expr(:copyast, quoted(x))
        return make_expr(:call, pushfirst!(quote_args(Any[x.f[1]], d), core_ref(:QuoteNode)))
    end
    x isa PObj || return x
    x.type === T_.LineNumberNode && return quoted(x)
    x.type === T_.Expr || return x
    local h = x.f[1]::Symbol; local a = args_of(x)
    if d == 0 && h === :$
        length(a) == 1 || return Splat(a)
        return is_expr(a[1], :...) ? make_expr(:..., args_of(a[1])[1]) : a[1]
    end
    contains_interpolation(x) || return make_expr(:copyast, quoted(x))
    return make_expr(:call, append!(Any[core_ref(:_expr), quoted(h)], quote_args(a, h === :quote ? d + 1 : h === DOLLAR ? d - 1 : d)))
end
function expand_quote(@nospecialize(x))
    local e = quote_expansion(x, 0)
    return e isa Splat ? make_expr(:error, "\"...\" expression outside call") : e
end

function plain_expr(x::PObj)::Bool
    local h = x.f[1]::Symbol
    return h === :inert || h === :module || h === :toplevel || h === :meta || h === :quote
end
need_escape(@nospecialize(x))::Bool = x isa PObj && x.type === T_.Expr && !plain_expr(x) || x isa Symbol                                            # need_esc_node: what a scope could mean something else in
struct MacroScope; mod::PModule; up::Union{Nothing,MacroScope}; end
function expand_macros(@nospecialize(x), m::PModule, scope::Union{Nothing,MacroScope}, once::Bool)
    x isa PObj || return x
    x.type === T_.Expr || return x
    local h, list = x.f[1]::Symbol, x.f[2]::PObj
    local a = array_elems(list)
    (h === :inert || h === :module || h === :toplevel || h === :meta) && return x
    h === :quote && length(a) == 1 && return expand_macros(expand_quote(a[1]), m, scope, once)
    if h === Symbol("hygienic-scope") && length(a) >= 2
        local y = expand_macros(a[1], m, MacroScope(a[2]::PModule, scope), once)
        is_expr(y, :escape) && !need_escape(args_of(y)[1]) && return args_of(y)[1]
        need_escape(y) || return y
        y === a[1] || set_elem!(list, 1, y)
        return x
    elseif h === :macrocall
        local from = scope === nothing ? m : scope.mod
        local at = length(a) > 1 ? a[2] : nothing
        local line = at isa PObj && at.type === T_.LineNumberNode ? at : PObj(T_.LineNumberNode, Any[0, nothing])
        local args = append!(Any[toplevel_eval(from, a[1]), line, m], a[3:end])
        local home = dispatch(args).method.mod
        local y = call(args)
        need_escape(y) || return y
        local wrap = !is_expr(y, :escape)
        wrap || (y = args_of(y)[1])
        y = copy_ast(y)
        once || (y = expand_macros(y, m, wrap ? MacroScope(home, scope) : scope, once))
        wrap && need_escape(y) || return y
        is_expr(y, :escape) && return args_of(y)[1]
        return make_expr(Symbol("hygienic-scope"), y, home, line)
    elseif h === :do && length(a) == 2 && is_expr(a[1], :macrocall)
        local c = args_of(a[1])
        return expand_macros(make_expr(:macrocall, append!(Any[c[1], c[2], a[2]], c[3:end])), m, scope, once)
    end
    h === :escape && scope !== nothing && (scope = scope.up)
    for i in eachindex(a)
        local y = expand_macros(a[i], m, scope, once)
        y === a[i] || set_elem!(list, i, y)
    end
    return x
end
set_elem!(list::PObj, i::Int, @nospecialize(v))::Nothing = (local r = list.f[1]::PRef; mem_set!(r.mem, r.at + i - 1, v); nothing)
has_scope(@nospecialize(x))::Bool = is_expr(x) && (x.f[1] in (Symbol("hygienic-scope"), :escape, :symboliclabel, :symbolicgoto) || !(x.f[1] in (:inert, :module, :toplevel)) && any(has_scope, array_elems(x.f[2])))
function macroexpand(@nospecialize(x), m::PModule, recursive::Bool, inplace::Bool, scope::Bool)
    inplace || (x = copy_ast(x))
    x = expand_macros(x, m, nothing, !recursive)
    # jl-expand-macroscope renames what a macro introduced; with no scope left in the expression there is nothing to rename
    scope && has_scope(x) && err(:ErrorException, "a page's macroexpand cannot yet rename the variables a macro introduces (legacyscope = true)")
    return x
end
