# Modules and their names (julia/src/module.c).

const USING_EPOCH = Ref(0)
const FROM_THE_START = 32                                    # a constant of Core that no world is without (1.14's `world1_const`)
const RESERVED = -2                                          # made by its name alone, with no value yet (-1 where only asked for)
function binding(m::PModule, n::Symbol)::PBinding
    local had = get(m.bindings, n, nothing)
    had === nothing || return had::PBinding
    local b = PBinding(m, n, GUARD, UNDEF, NAMES.any, nothing, false, false, -1)
    m.bindings[n] = b
    m.fill === nothing || fill_binding!(m.fill::Lazy, b)
    return b
end
const EXPLICIT, IMPORTED = 5, 6                               # `using A: x`, `import A: x`
"Whether a name only stands for what a module it uses exports: a definition of the module's own takes its place."
implicit(b::PBinding)::Bool = b.kind == IMPORT && b.how >= 0 && (local how = b.how & 31; how == 3 || how == 4)
"The binding a name stands for: itself, what it imports, or what a module it uses exports."
function resolve(b::PBinding)::PBinding
    b.kind == IMPORT && return resolve(b.target::PBinding)
    b.kind == GUARD || return b
    for u in b.mod.usings
        local t = binding(u, b.name)
        t.exported || continue
        t = t === b ? b : resolve(t)
        t.kind == GUARD && continue
        b.kind = IMPORT; b.target = t; b.how = t.kind == CONST ? 4 : 3   # (an implicit import)
        return t
    end
    return b
end
binding_value(b::PBinding) = (b.kind == GLOBAL || b.kind == CONST ? b : resolve(b)).value
global_value(m::PModule, n::Symbol) = (local b = binding(m, n); local v = binding_value(b); v isa Undef ? undef_var(b) : v)
undef_var(b::PBinding) = err(:UndefVarError, b.name, now(), b.mod)
global_defined(m::PModule, n::Symbol)::Bool = !(binding_value(binding(m, n)) isa Undef)
function set_global!(m::PModule, n::Symbol, @nospecialize(v))
    local b = binding(m, n)
    b.kind == CONST && err(:ErrorException, string("invalid assignment to constant ", m.name, ".", n, ". This redefinition may be permitted using the `const` keyword."))
    b.kind == IMPORT && err(:ErrorException, string("cannot assign a value to imported variable ", resolve(b).mod.name, ".", n, " from module ", m.name))
    b.kind == GLOBAL || err(:ErrorException, string("Global ", m.name, ".", n, " does not exist and cannot be assigned.\nNote: Julia 1.9 and 1.10 inadvertently omitted this error check (#56933).\nHint: Declare it using `global ", n, "` inside `", m.name, "` before attempting assignment."))
    is_a(v, b.type) || type_error(:setglobal!, b.type, v)
    b.value = v
    return v
end
function declare_global!(m::PModule, n::Symbol, strong::Bool, @nospecialize(T))::Nothing
    local b = binding(m, n)
    if b.kind == CONST
        T === nothing || err(:ErrorException, string("cannot set type for global ", m.name, ".", n, ". It already has a value or is already set to a different type."))
        return nothing
    end
    b.kind == IMPORT && !implicit(b) && return nothing       # (assigning to it is the error)
    b.kind == GLOBAL && (T === nothing || T === b.type) || rebound!(b)
    b.kind == GLOBAL || (b.kind = GLOBAL; b.target = nothing; b.type = NAMES.any; b.how = -1)
    T === nothing || (b.type = T)
    return nothing
end
function declare_const!(m::PModule, n::Symbol, @nospecialize(v))::Nothing
    local b = binding(m, n)
    b.kind == GLOBAL && !(b.value isa Undef) && err(:ErrorException, string("cannot declare ", m.name, ".", n, " constant; it was already declared global"))
    b.kind == IMPORT && !implicit(b) && err(:ErrorException, string("cannot declare ", m.name, ".", n, " constant; it was already declared as an import"))
    rebound!(b)
    b.kind = CONST; b.target = nothing; b.type = NAMES.any; b.how = -1
    b.value = v
    return nothing
end
"The modules made since the image was opened, by their numbers."
const MADE_HERE = Dict{UInt,Bool}()
made_here(m::PMethod)::Bool = haskey(MADE_HERE, m.mod.id) || m.mod === ROOT.Main
"Who counts on what a name is: code inferred with it, or a method whose text has it. One that a `using` brought in is counted on where it was made too."
function note_user!(b::PBinding, @nospecialize(u))::Nothing
    u isa PObj || u isa PMethod || return nothing
    local from = resolve(b)
    for at in (b, from)
        local had = at.users
        if had === nothing; at.users = Any[u]
        elseif !any(x -> x === u, had::Vector{Any}); push!(had, u); end
        from === b && break
    end
    return nothing
end
"Whether a `@generated` function has no ordinary body (method.c: `:generated_only`), for which Julia keeps no source."
only_generated(m::PMethod)::Bool = (local ops = code_of_method(m).ops; length(ops) == 1 && ops[1].code == O_REFUSED)
"The names in a method's text (module.c jl_scan_method_source_now): those of modules made in the page and of Main. No program gives Base's another meaning."
function note_names!(m::PMethod)::Nothing
    made_here(m) || return nothing
    for o in code_of_method(m).ops; note_names!(m, o); end
    return nothing
end
function note_names!(m::PMethod, o::Op)::Nothing
    local b = o.x
    b isa PBinding && note_user!(b, m)
    for a in o.args; note_names!(m, a); end
    return nothing
end
"Drop the code that counted on what a name was (module.c jl_invalidate_binding_refs)."
function rebound!(b::PBinding)::Nothing
    rebound_outside!(b)
    WORLD[] += 1
    local users = b.users
    users === nothing && return nothing
    b.users = nothing
    for u in users::Vector{Any}
        drop!(u)
        u isa PMethod && note_user!(b, u)                     # (its text has the name still)
    end
    forget_calls!()
    return nothing
end
"`import from.name as as`, or `using from: name as as`"
function import_name!(to::PModule, from::PModule, as::Symbol, name::Symbol, imported::Bool)::Nothing
    local b, t = binding(to, as), resolve(binding(from, name))
    b === t && return nothing
    b.kind == GLOBAL && !(b.value isa Undef) && err(:ErrorException, string("importing ", name, " into ", to.name, " conflicts with an existing global"))
    rebound!(b)
    b.how = imported || b.kind == IMPORT && b.target === t && b.how == IMPORTED ? IMPORTED : EXPLICIT
    b.kind = IMPORT
    b.target = t
    return nothing
end
function new_module(name::Symbol, @nospecialize(parent), std::Bool)::PModule
    local m = PModule(name, parent, Dict{Symbol,Any}(), PModule[], nothing, fresh_id(), 0, parent isa PModule ? parent.edition : UInt32(0), UInt128(0), :none)
    MADE_HERE[m.id] = true
    isempty(RECORDINGS) || push!(last(RECORDINGS).modules, m)
    parent isa PModule || (m.parent = m)
    std && (push!(m.usings, ROOT.Core); push!(m.usings, ROOT.Base))
    declare_const!(m, name, m)
    binding(m, name).exported = true
    return m
end
mutable struct Root; Core::PModule; Base::PModule; Main::PModule; JuliaLowering::PModule; Root() = new(); end
const ROOT = Root()
