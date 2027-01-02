# The compiled code in packages' files. Native Julia keeps in a package's `pkgimage` what its compiler made while the package's workload ran
# (PrecompileTools.jl), and checks as it loads one that no other package's method takes a call which that code settled (Compiler/src/reinfer.jl). Here it
# is the optimized code the interpreter runs, and what inference said for callers still to come, in the records the page's own image has them in
# (image.jl); what each piece counted on is written down with it, as in that image (optimized.jl), and read only when a method or a name may concern it.
#
# It comes after all else in a file, and has a mark of its own: a package loaded from its source has the same modules, types and methods as its file,
# which others' files may then count on, and has no such code.

"What a piece of code counts on, by the list Julia's inference leaves with it: the instances it calls, its other calls by their types, and names."
struct Edges; calls::Vector{PObj}; sigs::Vector{Any}; named::Vector{Any}; names::Vector{PBinding}; methods::Vector{PMethod}; end
is_code(@nospecialize(x))::Bool = x isa PObj && (x.type === cached_type() || x.type === instance_type())
function add_met!(out::Edges, @nospecialize(x))::Nothing
    x isa PMethod && (push!(out.methods, x); return nothing)
    x isa PObj && (x.type === cached_type() || x.type === instance_type()) && push!(out.calls, instance_in(x))
    return nothing
end
function edges_of(ci::PObj)::Edges
    local out = Edges(PObj[], Any[], Any[], PBinding[], PMethod[])
    local es = ci.f[CI_EDGES]
    es isa PSvec || return out
    local v, j = es.v, 1
    while j <= length(v)
        local e = v[j]
        if e isa PBinding
            push!(out.names, e); j += 1
        elseif e isa Int                                     # so many methods met, for a call of these types
            # (where they take all of it, a new method for the call is one for what one of them took)
            (e <= 0 || any(k -> v[k] isa PMethod, j+2:j+1+e)) && push!(out.sigs, v[j+1])
            for k in j+2:j+1+abs(e); add_met!(out, v[k]); end
            j += 2 + abs(e)
        elseif e isa PObj && (e.type === cached_type() || e.type === instance_type())
            add_met!(out, e); j += 1
        elseif e isa PObj && e.type.name.name === :PossiblyAmbiguous
            j += 1
        else                                                 # `invoke` with these types, or a call that no method was found for
            push!(is_code(v[j+1]) ? out.named : out.sigs, e)
            add_met!(out, v[j+1]); j += 2
        end
    end
    return out
end

# ---- while a file is made for others ------------------------------------------------------------------------------------------------

"What the compiler made of the code it was given (`take_code!`): the types of its statements, for the generator of functions."
const CODE_TYPES = IdDict{Any,Vector{Any}}()
"Each `CodeInstance` made since, and whether a workload asked for it."
const MADE_CODE = Tuple{PObj,Bool}[]
"The one type of a statement's value, or nothing."
function kept_type(@nospecialize(t))
    t isa PObj && t.type.name.name === :Const && (t = type_of(t.f[1]))
    t = wide(t)
    return t isa PData && concrete(t) ? t : nothing
end
"Compile a call before anyone makes it (`precompile`)."
function compile_ahead!(ts::Vector{Any})::Nothing
    local found = find_method(ts)
    found === nothing || find_spec(found.method, ts) !== nothing || compile_call!(Cached(ts, found.method, found.sparams, nothing, 0))
    return nothing
end

"The code a file will have, by its method; who counts on each piece; and by what names it is to be found."
struct KeptCode
    made::IdDict{PSpec,PObj}                                 # each with its `CodeInstance`
    of::IdDict{PMethod,Vector{Any}}
    callers::IdDict{PSpec,Vector{Any}}
    there::Vector{PSpec}                                     # those of other files that this code calls
    watch::Dict{UInt,Vector{Any}}
    names::Dict{UInt,Vector{Any}}
end
"Whose a module is: 1 the package's own, 0 the image's or a package's that this one needs, 2 another's."
function whose(w::Writer, m::PModule)::Int
    own_module(w, m) && return 1
    m === ROOT.Main && return 2
    haskey(MADE_HERE, m.id) || return 0
    local r = root_of(m)
    return any(p -> p.uuid == r.uuid && p.name == String(r.name), w.needs) ? 0 : 2
end
"The same for all that a type names, 2 where any is another's."
function whose(w::Writer, @nospecialize(t))::Int
    t isa PData && return (local n = t.name.mod; local k = n isa PModule ? whose(w, n) : 0; for p in t.params; k = max(k, whose(w, p)); end; k)
    t isa PAll && return max(whose(w, t.var), whose(w, t.body))
    t isa PVar && return max(whose(w, t.lb), whose(w, t.ub))
    t isa PUnion && return max(whose(w, t.a), whose(w, t.b))
    t isa PTypeOf && return whose(w, t.T)
    t isa PVararg && return max(whose(w, t.T), whose(w, t.N))
    return 0
end
function kept_code(w::Writer)::KeptCode
    local k = KeptCode(IdDict{PSpec,PObj}(), IdDict{PMethod,Vector{Any}}(), IdDict{PSpec,Vector{Any}}(), PSpec[], Dict{UInt,Vector{Any}}(), Dict{UInt,Vector{Any}}())
    # what is good still, of what this page could have in a file
    local good, seeds, met = IdDict{PSpec,Tuple{PObj,Edges}}(), PSpec[], PSpec[]
    for (ci, asked) in MADE_CODE
        local mi = instance_in(ci)
        ci.f[CI_MAX] === typemax(UInt64) && ci.f[CI_OWNER] === nothing && mi.f[MI_DEF] isa PMethod || continue
        local m = mi.f[MI_DEF]::PMethod; local s = spec_of(mi)
        haskey(PLACED, s) && continue
        local mine = max(whose(w, m.mod), whose(w, mi.f[MI_TYPES]))
        local es = edges_of(ci)
        (mine == 2 || any(x -> whose(w, x.mod) == 2, es.methods) || any(x -> whose(w, x) == 2, es.sigs) || any(x -> whose(w, x) == 2, es.named) || any(x -> whose(w, x.mod) == 2, es.names)) && continue
        haskey(good, s) || push!(met, s)
        good[s] = (ci, es)
        (asked || mine == 1) && push!(seeds, s)
    end
    # without what calls a method that a file cannot name
    filter!(p -> all(mi -> has_place(w, mi), last(p.second).calls), good)
    # what the package's own code comes down to
    local at = 0
    while at < length(seeds)
        local s = seeds[at+=1]
        haskey(good, s) && !haskey(k.made, s) || continue
        local ci, es = good[s]
        k.made[s] = ci
        push!(get!(() -> Any[], k.of, s.method::PMethod), s)
        for mi in es.calls
            local t = spec_of(mi)
            push!(seeds, t)
            # (one with no code here, as of an error nobody met, has the place where its code will be: as in the session this was made in)
            haskey(good, t) || haskey(PLACED, t) || haskey(k.callers, t) || (k.callers[t] = Any[]; push!(get!(() -> Any[], k.of, t.method::PMethod), t); push!(get!(() -> Any[], k.watch, watch_id(t.types)), t))
        end
    end
    for s in met; haskey(k.made, s) && note_edges!(k, s, good[s][2]); end
    return k
end
has_place(w::Writer, mi::PObj)::Bool = mi.f[MI_DEF] isa PMethod && whose(w, (mi.f[MI_DEF]::PMethod).mod) != 2 && whose(w, mi.f[MI_TYPES]) != 2
"By what a new method of a function may concern the code that calls it: the function's name, by its number (`drop_specs!`)."
watch_id(@nospecialize(sig))::UInt = function_name(sig).id
name_key(b::PBinding)::UInt = mix(b.mod.id, text_hash(String(b.name)))
"Add to a list what may be its last already: a piece of code comes with all it counts on at a time."
once!(xs::Vector{Any}, @nospecialize(x))::Nothing = (isempty(xs) || last(xs) !== x ? push!(xs, x) : nothing; nothing)
"That the code counts on a call of these types (optimized.jl signature)."
function note_signature!(k::KeptCode, s::PSpec, @nospecialize(sig), named::Bool)::Nothing
    sig isa PBottomType && return nothing                    # (no method takes arguments there are none of)
    local list = get!(() -> Any[], k.watch, watch_id(sig))
    for t in list
        t = t::PSpec
        t.method === nothing && names_method(t) === named && same_type(t.types, sig) && (once!(k.callers[t], s); return nothing)
    end
    local t = signature(sig, named)
    push!(list, t); k.callers[t] = Any[s]
    return nothing
end
function note_edges!(k::KeptCode, s::PSpec, es::Edges)::Nothing
    for mi in es.calls
        local t = known_spec(mi)::PSpec
        if !haskey(k.callers, t)
            k.callers[t] = Any[]
            haskey(k.made, t) || push!(k.there, t)
            push!(get!(() -> Any[], k.watch, watch_id(t.types)), t)
        end
        once!(k.callers[t], s)
    end
    for sig in es.sigs; note_signature!(k, s, sig, false); end
    for sig in es.named; note_signature!(k, s, sig, true); end
    for b in es.names
        once!(get!(() -> Any[], k.names, name_key(b)), s)
        local from = resolve(b)
        from === b || once!(get!(() -> Any[], k.names, name_key(from)), s)
    end
    return nothing
end

# ---- writing ------------------------------------------------------------------------------------------------------------------------

function put_spec!(w::Writer, s::PSpec)::Nothing
    local o, k = w.out, w.code
    local ci = k isa KeptCode ? get(k.made, s, nothing) : nothing
    put_number!(o, R_SPEC); put_value!(w, s.method); put_value!(w, s.types); put_values!(w, s.sparams)
    ci !== nothing && s.code isa PCode ? put_part!(w, PART_SPEC, s) : put_number!(o, 0)
    put_list!(w, k isa KeptCode ? get(k.callers, s, NO_SPECS) : NO_SPECS)
    ci === nothing ? put_number!(o, 0) : put_part!(w, PART_ANSWER, ci)
    return nothing
end
function put_spec_code!(w::Writer, s::PSpec)::Nothing
    put_code!(w, s.code::PCode)
    local types = get(CODE_TYPES, s, nothing)
    put_number!(w.out, types === nothing ? 0 : 1)
    types === nothing || put_values!(w, types)
    return nothing
end
"What `recall!` makes a `CodeInstance` of again."
function put_answer!(w::Writer, ci::PObj)::Nothing
    local c = ci.f[CI_CONST]; local has = !(c isa Undef)
    put_values!(w, Any[ci.f[CI_RETTYPE], ci.f[CI_EXCTYPE], has, has ? c : nothing, ci.f[CI_EFFECTS], as_ptr(ci.f[CI_SPECPTR]).at == 2])
    local src = ci.f[CI_INFERRED]
    local f = src isa PObj && src.type === T_.CodeInfo && src.f[23] !== 0xffff && src.f[3] isa PObj ? src.f : nothing
    if f !== nothing
        local statements = array_elems(f[1]::PObj)
        local code = compile_code(statements, symbols(array_elems(f[5]::PObj)))
        for (i, s) in enumerate(statements); s isa PObj && s.type === T_.PiNode && (code.ops[i] = Op(O_PI, 0, 0, s.f[2], Op[code.ops[i]])); end
        if !any(refused, code.ops)
            put_number!(w.out, 1); put_code!(w, code); put_values!(w, array_elems(f[3]::PObj)); put_values!(w, Any[Int(x::UInt32) for x in array_elems(f[4]::PObj)])
            put_values!(w, Any[String(UInt8[x::UInt8 for x in array_elems(f[6]::PObj)]), Int(f[14]::UInt64), f[15], f[16], f[18], f[19], Int(f[20]::UInt8), Int(f[21]::UInt8), Int(f[22]::UInt16), Int(f[23]::UInt16)])
            return nothing
        end
    end
    put_number!(w.out, 0)
    return nothing
end
"The roots of a file's compiled code: each method's, what of others' is called, and what it counts on."
function put_kept!(w::Writer, k::KeptCode)::Nothing
    local o = w.out
    local own, others = PMethod[], PMethod[]
    for (m, _) in k.of; push!(own_module(w, m.mod) ? own : others, m); end
    put_number!(o, length(own)); for m in own; put_number!(o, object_number(w, m)); put_list!(w, k.of[m]); end
    put_number!(o, length(others)); for m in others; put_value!(w, m); put_list!(w, k.of[m]); end
    put_number!(o, length(k.there)); for s in k.there; put_value!(w, s); put_list!(w, k.callers[s]); end
    put_number!(o, length(k.watch)); for (id, xs) in k.watch; put_word!(o, id); put_list!(w, xs); end
    put_number!(o, length(k.names)); for (id, xs) in k.names; put_word!(o, id); put_list!(w, xs); end
    return nothing
end

# ---- reading ------------------------------------------------------------------------------------------------------------------------

"A list of a file's, and what was there before."
struct Joined <: Lazy; new::Lazy; had::Any; end
fill_specs(l::Joined)::Vector{Any} = (local h = l.had; append!(fill_specs(l.new), h isa Lazy ? fill_specs(h) : h isa Vector{Any} ? h : NO_SPECS))
joined(new::Lazy, @nospecialize(had)) = had === nothing || had === NO_SPECS ? new : Joined(new, had)
"The code of packages that counts on what a name is, by the name's key."
const NAME_USERS = Dict{UInt,Any}()
"The names of packages and of the image that the page gave another meaning since."
const REBOUND = Dict{UInt,Bool}()
function rebound_outside!(b::PBinding)::Nothing
    b.mod === ROOT.Main && return nothing
    isempty(RECORDINGS) || !any(m -> m === b.mod, last(RECORDINGS).modules) || return nothing
    local key = name_key(b)
    REBOUND[key] = true
    local users = get(NAME_USERS, key, nothing)
    users === nothing && return nothing
    delete!(NAME_USERS, key)
    for s in fill_specs(users::Lazy); drop!(s::PSpec); end
    return nothing
end
"Every method added to the page since it started, in order: a file's code was made without those of packages that it does not name."
const ADDED = PMethod[]
function restore_code!(p::PackageImage, r::Reader)::Nothing
    local im = p.image
    for _ in 1:Int(number!(r))
        local i = Int(number!(r)) - im.before; local list = Int(number!(r))
        im.specs[i] = list
        isassigned(im.objects, i) && ((im.objects[i]::PMethod).specs = AtImage(im, list))
    end
    for _ in 1:Int(number!(r))
        local m = value!(r)::PMethod; local list = AtImage(im, Int(number!(r)))
        m.specs = joined(list, m.specs)
    end
    for _ in 1:Int(number!(r))
        local s = value!(r)::PSpec; local list = AtImage(im, Int(number!(r)))
        if s.valid; s.callers = joined(list, s.callers)
        else; for c in fill_specs(list); drop!(c::PSpec); end; end
    end
    local watch = Dict{UInt,AtImage}()
    for _ in 1:Int(number!(r)); local id = word!(r); watch[id] = AtImage(im, Int(number!(r))); end
    local names = Dict{UInt,AtImage}()
    for _ in 1:Int(number!(r)); local id = word!(r); names[id] = AtImage(im, Int(number!(r))); end
    # what it was not made with
    for m in ADDED
        known_to(p, m.mod) && continue
        local f = unwrap_all((unwrap_all(m.sig)::PData).params[1])
        local n = f isa PData ? f.name : f isa PTypeOf && unwrap_all(f.T) isa PData ? (unwrap_all(f.T)::PData).name : nothing
        if n === nothing || n.abstract && f isa PData
            for l in values(watch); drop_met!(fill_specs(l), m.sig); end
        else
            for id in (n.id, NAMES.any.name.id); haskey(watch, id) && drop_met!(fill_specs(watch[id]), m.sig); end
        end
    end
    for (key, _) in REBOUND; haskey(names, key) && for s in fill_specs(names[key]); drop!(s::PSpec); end; end
    for (id, l) in watch; WATCHED[id] = joined(l, get(WATCHED, id, nothing)); end
    for (key, l) in names; NAME_USERS[key] = joined(l, get(NAME_USERS, key, nothing)); end
    return nothing
end
"Whether a method of this module was there as the package's file was made: the package's own, or of one it needs."
function known_to(p::PackageImage, m::PModule)::Bool
    local r = root_of(m)
    r.uuid == p.uuid && String(r.name) == p.name && return true
    for (_, name, uuid, _, _) in p.uses; uuid == r.uuid && name == String(r.name) && return true; end
    return false
end
