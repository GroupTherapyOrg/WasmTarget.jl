# WasmInterpreter: the interpreter WasmTarget infers a program's closed world with, kept in an
# internal submodule of its own so its namespace holds exactly the interpreter, its method table
# and the closed-world walk (test/src/interpreter.jl reads its names); every overlay lives in
# WasmTarget's src/patch/, and WasmTarget's src/julia/subset.jl, which runs the walk, is the one
# place that calls it.
#
# precedent(julia: GPUCompiler.jl, the module holding GPUInterpreter, its method table and its
# Compiler hooks; dart: the wasm target's @patch libraries, sdk/lib/_internal/wasm, which the
# overlay table is the counterpart of).

@quarantine pin"julia/Compiler/src/types.jl:380 NativeInterpreter" "host module isolating the interpreter submodule, whose name WasmTarget binds itself (src/julia/interpreter.jl)" Core.Module module _WasmInterpreterHost
import ..@quarantine

@quarantine pin"julia/Compiler/src/types.jl:380 NativeInterpreter" "the interpreter submodule holding WasmInterpreter, its overlay method table, cache owner, method table view and closed-world walk, each definition declared in src/julia/interpreter.jl and verified by check_package_declared; a module of the struct's own name could not hold it (Julia 1.14)" Core.Module module WasmInterpreterPackage
import ..@quarantine

"""
    METHOD_TABLE

WasmTarget's overlay method table: the methods that replace a Base method for a wasm program, each
an `Base.Experimental.@overlay METHOD_TABLE` definition in src/patch/. Inference of a program
(`WasmInterpreter`) finds a method here before Base's; the host's Base is never changed.

precedent(julia: GPUCompiler.jl's GLOBAL_METHOD_TABLE, CUDA.jl's method_table; dart: the wasm target's
patch libraries, sdk/lib/libraries.yaml). Julia's differs: dart merges a patch into its library before
compiling, where Julia keeps the overlay in a table of its own, which only an interpreter that asks
for it consults.
"""
@quarantine pin"julia/src/datatype.c:54 jl_new_method_table" "Julia replaces a Base method for one compiler by an overlay method table, its own @MethodTable" Base.Experimental.var"@MethodTable" Base.Experimental.@MethodTable METHOD_TABLE
@quarantine pin"julia/src/datatype.c:54 jl_new_method_table" "layered trim overlay method table (src/julia/trim/), active when Config.trim_patches == true so zero Base methods are mutated (D58)" Base.Experimental.var"@MethodTable" Base.Experimental.@MethodTable TRIM_METHOD_TABLE
@quarantine pin"julia/src/datatype.c:54 jl_new_method_table" "layered extension and user @wasm_overlay method table (ext/ and user packages), keeping METHOD_TABLE strictly src/patch/ (D57)" Base.Experimental.var"@MethodTable" Base.Experimental.@MethodTable EXT_METHOD_TABLE

"""
    FlowAnswers

What the type flow of a closed world (src/julia/type_flow.jl) found where Julia's inference answers `Any`, handed back to
a second inference of the same program: the type each run-time call returns, by the call's signature (`calls`), and the
type held by each array's elements (`elements`, by the declared element type) and by each field (`fields`, by its owner
and index). `bodies` are the bodies the flow read: a call's answer holds in those the program may run (answers_calls). dart writes these types onto its Kernel tree (_setInferredType), which its code generator reads; here they
are read where Julia infers, so every type that follows from one narrows too. They are assumptions of the second
inference: answers_hold (src/julia/type_flow.jl) checks each against what that inference's own closed world does. A field
is also checked as the inference meets each store to it (`missed`), since Julia's optimizer removes an object no other
body sees along with its stores (sroa_pass!), and the closed world it leaves no longer shows them. So is a call
(`answered`): Julia infers a body again for one caller's constants (const_prop_call), where it may find the method the body's own
inference could not, and that call, made only there, the flow never saw. An answer it is found outside of is given no more at that
call (`outside`, note_answer!), by the inference after (`refused`). `counted` assumes
nothing: a splat it names is called for each number of its arguments up to a bound, and past it stops (COUNTED_ARGUMENTS).
"""
@quarantine pin"pkg/vm/lib/transformations/type_flow/transformer.dart:564 AnnotateKernel._setInferredType" "dart's transformer writes the types its analysis found onto the program for its later phases; Julia differs: its later phase is Julia's inference, which reads them" Core.DataType mutable struct FlowAnswers
    const calls::Vector{Pair{Type,Type}}
    const elements::IdDict{Type,Type}
    const fields::Dict{Tuple{Core.DataType,Int},Type}
    # what the second inference saw stored in a field past its answer (note_store!)
    const missed::Dict{Tuple{Core.DataType,Int},Type}
    const bodies::Base.IdSet{Core.MethodInstance}
    # what each call of a body was answered, by its statement, the calls found outside of it, and those given no answer (note_answer!)
    const answered::Dict{Tuple{Core.MethodInstance,Int},Type}
    const outside::Set{Tuple{Core.MethodInstance,Int}}
    const refused::Set{Tuple{Core.MethodInstance,Int}}
    # the reads of a field whose answer leaves out what the object read holds there (short_reads!)
    const short::Vector{Pair{Type,Type}}
    # the signatures of the splats called for each number of arguments, and whether the answer's type turns on it (counted_splats)
    const counted::IdDict{Type,Bool}
    FlowAnswers(counted::IdDict{Type,Bool}) = new(Pair{Type,Type}[], IdDict{Type,Type}(), Dict{Tuple{Core.DataType,Int},Type}(), Dict{Tuple{Core.DataType,Int},Type}(), Base.IdSet{Core.MethodInstance}(),
        Dict{Tuple{Core.MethodInstance,Int},Type}(), Set{Tuple{Core.MethodInstance,Int}}(), Set{Tuple{Core.MethodInstance,Int}}(), Pair{Type,Type}[], counted)
end

"""
    WasmCacheOwner(trim::Bool = true)

The cache owner `WasmInterpreter` caches its inferred `CodeInstance`s under: parameterized by `trim`
so compiles with `trim_patches = true` and `trim_patches = false` never collide in Julia's integrated
code cache, and neither ever collides with the native cache (owner `nothing`).

precedent(julia: GPUCompiler.jl's GPUCompilerCacheToken, the cache_owner of its interpreter).
"""
@quarantine pin"julia/Compiler/src/types.jl:380 NativeInterpreter" "Julia's integrated code cache is partitioned by an interpreter's cache owner (NativeInterpreter uses owner nothing; WasmInterpreter uses WasmCacheOwner(trim) to keep trim_patches=true and trim_patches=false caches strictly isolated)" Core.DataType struct WasmCacheOwner
    trim::Bool
    # the assumptions code was inferred under, each its own owner, or nothing for the code every compile shares
    answers::Union{Nothing,FlowAnswers}
    # which methods of the program stand before an overlay (hidden_methods), 0 where none does, as in nearly every program
    program::UInt
    WasmCacheOwner(trim::Bool = true, answers::Union{Nothing,FlowAnswers} = nothing, program::UInt = UInt(0)) = new(trim, answers, program)
end

# the code an inference under FlowAnswers reads: its own, kept with the interpreter and gone with it, then the code every
# compile shares where no answer could change it (answers_may_change), so only the bodies the answers bear on are
# inferred again. Julia's compiler reads and writes an interpreter's code through code_cache alone
@quarantine pin"julia/Compiler/src/cicache.jl:10 InternalCodeCache" "an inference under one program's assumptions keeps its code apart from the shared cache and reads the shared code they cannot change" Core.Compiler.InternalCodeCache struct LayeredCodeCache
    shared::Core.Compiler.InternalCodeCache
    own::IdDict{Core.MethodInstance,Core.CodeInstance}
end

# what a method's environment holds for a static parameter the call's types leave open: its variable or a bare Vararg, and from Julia 1.14
# a pair of the variable and whether every call gives it a value
@quarantine pin"julia/Compiler/src/inferencestate.jl:689 sptypes_from_meth_instance" "a static parameter only the arguments' run-time types give" Core.TypeVar open_parameter(@nospecialize(held))::Bool =
    held isa TypeVar || Core.Compiler.isvarargtype(held) || VERSION >= v"1.14-" && held isa Core.SimpleVector
# The type of one type value a static type names. Julia 1.14's `Type{Int}` is the type of every type equal to Int, and `Core.TypeEgal{Int}`
# that of Int alone, the one a value's own type and a method's signature are written with. They hold the same where Int has one
# representation; before, `Type{Int}` is both
@static if VERSION < v"1.14-"
@quarantine pin"julia/Compiler/src/typeutils.jl:12 hasuniquerep" "a type value's type is the static one" Core.Type exact_type(@nospecialize(t))::Type = t
@quarantine pin"julia/Compiler/src/typeutils.jl:12 hasuniquerep" "whether a type holds one type value" Core.Compiler.isconstType one_type(@nospecialize(t))::Bool = Core.Compiler.isconstType(t)
else
@quarantine pin"julia/Compiler/src/typeutils.jl:12 hasuniquerep" "whether every type equal to one is that one" Core.TypeofBottom function has_one_form(@nospecialize(t))::Bool
    t === Core.TypeofBottom && return false
    t === Union{} && return true
    t isa TypeVar && return false
    t isa Type || return true
    isconcretetype(t) && return true
    Base.isType(t) && return has_one_form(t.parameters[1])
    return t isa DataType && t.name !== Tuple.name && all(has_one_form, t.parameters)
end
@quarantine pin"julia/Compiler/src/typeutils.jl:12 hasuniquerep" "a type value's type by the one form its type has" Core.TypeEgal function exact_type(@nospecialize(t))::Type
    t isa Union && return Union{exact_type(t.a),exact_type(t.b)}
    # (Union{}'s own type is a kind, not one of these)
    return t isa Core.TypeEq && t.T !== Union{} && has_one_form(t.T) ? Core.TypeEgal{t.T} : t
end
@quarantine pin"julia/Compiler/src/typeutils.jl:12 hasuniquerep" "whether a type holds one type value" Core.Compiler.isconstType one_type(@nospecialize(t))::Bool =
    t isa Type && Core.Compiler.isconstType(exact_type(t)) || t === Type{Union{}}
end
@quarantine pin"julia/Compiler/src/typeutils.jl:12 hasuniquerep" "whether a signature gives every argument's own type, a type value among them" Base.isdispatchtuple known_signature(S::Type)::Bool =
    isdispatchtuple(S) || VERSION >= v"1.14-" && S isa DataType && !Base.isvatuple(S) && isdispatchtuple(Tuple{map(exact_type, fieldtypes(S))...})

# whether a shared body may differ under an answer: one whose effects are all unknown may hold a run-time call (the
# effects Julia gives a call it cannot infer), and one that returns no concrete type may return what one, or an untyped
# read, gave it. Any other body returns the same type to its callers; at worst it keeps a wider type inside
@quarantine pin"julia/Compiler/src/effects.jl:180 EFFECTS_UNKNOWN" "a body holding a call Julia could not infer has the unknown effects of that call" Core.Compiler.decode_effects function answers_may_change(ci::Core.CodeInstance)::Bool
    local e = Core.Compiler.decode_effects(ci.ipo_purity_bits)
    local unknown = !Core.Compiler.is_consistent(e) && !Core.Compiler.is_effect_free(e) && !Core.Compiler.is_nothrow(e) && !Core.Compiler.is_terminates(e)
    local rt = exact_type(Core.Compiler.widenconst(ci.rettype))
    return unknown || !(rt === Union{} || Base.isdispatchelem(rt) || rt isa Union && all(Base.isdispatchelem, Base.uniontypes(rt)))
end

@static if VERSION < v"1.14-"
@quarantine pin"julia/Compiler/src/cicache.jl:70 get" "a layered cache answers its own code, then the shared code no answer could change" Core.Compiler.get function Core.Compiler.get(view::Core.Compiler.WorldView{LayeredCodeCache}, mi::Core.MethodInstance, default::Nothing)::Union{Nothing,Core.CodeInstance}
    local own = get(view.cache.own, mi, nothing)
    own === nothing || return own
    local ci = Core.Compiler.get(Core.Compiler.WorldView(view.cache.shared, view.worlds), mi, nothing)
    return ci === nothing || answers_may_change(ci) ? nothing : ci
end
@quarantine pin"julia/Compiler/src/cicache.jl:66 haskey" "a layered cache holds what its get answers" Core.Compiler.haskey Core.Compiler.haskey(view::Core.Compiler.WorldView{LayeredCodeCache}, mi::Core.MethodInstance)::Bool =
    Core.Compiler.get(view, mi, nothing) !== nothing
@quarantine pin"julia/Compiler/src/cicache.jl:78 getindex" "a layered cache's code for a method instance it holds" Core.Compiler.getindex Core.Compiler.getindex(view::Core.Compiler.WorldView{LayeredCodeCache}, mi::Core.MethodInstance)::Core.CodeInstance =
    Core.Compiler.get(view, mi, nothing)::Core.CodeInstance
@quarantine pin"julia/Compiler/src/cicache.jl:84 setindex!" "code inferred under assumptions goes to the layer of its own, never the shared cache" Core.Compiler.setindex! function Core.Compiler.setindex!(view::Core.Compiler.WorldView{LayeredCodeCache}, ci::Core.CodeInstance, mi::Core.MethodInstance)::Core.Compiler.WorldView{LayeredCodeCache}
    view.cache.own[mi] = ci
    return view
end
else    # (Julia 1.14's cache holds its worlds itself)
@quarantine pin"julia/Compiler/src/cicache.jl:70 get" "a layered cache answers its own code, then the shared code no answer could change" Core.Compiler.get function Core.Compiler.get(cache::LayeredCodeCache, mi::Core.MethodInstance, default::Nothing)::Union{Nothing,Core.CodeInstance}
    local own = get(cache.own, mi, nothing)
    own === nothing || return own
    local ci = Core.Compiler.get(cache.shared, mi, nothing)
    return ci === nothing || answers_may_change(ci) ? nothing : ci
end
@quarantine pin"julia/Compiler/src/cicache.jl:66 haskey" "a layered cache holds what its get answers" Core.Compiler.haskey Core.Compiler.haskey(cache::LayeredCodeCache, mi::Core.MethodInstance)::Bool =
    Core.Compiler.get(cache, mi, nothing) !== nothing
@quarantine pin"julia/Compiler/src/cicache.jl:78 getindex" "a layered cache's code for a method instance it holds" Core.Compiler.getindex Core.Compiler.getindex(cache::LayeredCodeCache, mi::Core.MethodInstance)::Core.CodeInstance =
    Core.Compiler.get(cache, mi, nothing)::Core.CodeInstance
@quarantine pin"julia/Compiler/src/cicache.jl:84 setindex!" "code inferred under assumptions goes to the layer of its own, never the shared cache" Core.Compiler.setindex! function Core.Compiler.setindex!(cache::LayeredCodeCache, ci::Core.CodeInstance, mi::Core.MethodInstance)::LayeredCodeCache
    cache.own[mi] = ci
    return cache
end
end

"""
    WasmMethodTable(world, trim_patches = true)

The layered method table inference reads at `world`:
`EXT_METHOD_TABLE` -> (`TRIM_METHOD_TABLE` when `trim_patches`) -> `METHOD_TABLE` -> Base's internal
method table, wrapped so `Core.Compiler.isoverlayed` answers `false` for concrete evaluation of
non-overlaid Base calls (PR #125).

precedent(julia: Core.Compiler's MethodTableView interface, Compiler/src/methodtable.jl:37 OverlayMethodTable).
"""
@quarantine pin"julia/Compiler/src/methodtable.jl:37 OverlayMethodTable" "Julia folds a call natively only through a method table view that answers isoverlayed false; WasmMethodTable layers EXT_METHOD_TABLE, optional TRIM_METHOD_TABLE, and METHOD_TABLE over Base's internal table" Core.Compiler.MethodTableView struct WasmMethodTable <: Core.Compiler.MethodTableView
    world::UInt
    trim_patches::Bool
    WasmMethodTable(world::UInt, trim_patches::Bool = true) = new(world, trim_patches)
end

# The arguments Julia 1.14 gives the methods of its interface beside 1.12's and 1.13's, each written into the methods below: the types of the
# caller's variables at the call (by which a call narrows them), whether an edge was found by the walk of the call stack to recurse, and whether
# a lookup answers its ambiguous matches too. 1.13's abstract_apply takes the limit on methods, which 1.14's finds itself
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:110 abstract_call_gf_by_type" "an argument Julia 1.14 added to the interface an interpreter's methods answer" Core.Expr const CALLER_VARIABLES = VERSION < v"1.14-" ? Core.Expr[] : Core.Expr[:(vtypes::Union{Nothing,Vector{Core.Compiler.VarState}})]
@quarantine pin"julia/Compiler/src/typeinfer.jl:897 typeinf_edge" "an argument Julia 1.14 added to the interface an interpreter's methods answer" Core.Expr const EDGE_RECURSED = VERSION < v"1.14-" ? Core.Expr[] : Core.Expr[:(edgerecursed::Bool)]
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "an argument Julia 1.14 added to the interface a method table's methods answer" Core.Expr const WITH_AMBIGUOUS = VERSION < v"1.14-" ? Core.Expr[] : Core.Expr[Expr(:kw, :(include_ambiguous::Bool), false)]
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:1726 abstract_apply" "an argument Julia 1.14 took from the interface an interpreter's methods answer" Core.Expr const APPLY_LIMIT = VERSION < v"1.14-" ? Core.Expr[:(max_methods::Int)] : Core.Expr[]
@quarantine pin"julia/src/julia-syntax.scm:1175 expand-function-def-" "the name of an argument a function's header writes with its type" Core.Expr argument_names(args::Vector{Expr})::Vector{Any} = Any[a.head === :kw ? argument_names(Expr[a.args[1]])[1] : a.args[1] for a in args]

# An overlay stands for a method of Julia's own. A method that a program or a package adds for its own types and that is more specific is
# not what the overlay was written for, and Julia calls it: `showable(::MIME"image/svg+xml", c::Chart)` before Base's for any value
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "the names of Julia's standard library, whose methods an overlay stands for as it does for Base's" Base.readdir const STDLIB_NAMES = Set{String}(readdir(Sys.STDLIB))
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "whether a method is a program's or a package's, not Julia's or WasmTarget's" Base.moduleroot function of_program(m::Method)::Bool
    local root = Base.moduleroot(m.module)
    return !(root === Core || root === Base || root === Base.moduleroot(@__MODULE__) || startswith(string(nameof(root)), "WasmTarget") || string(nameof(root)) in STDLIB_NAMES)
end
@quarantine pin"julia/base/loading.jl:147 uuid5" "whether a method is a package's own, or one of its extensions', whose id Julia makes of the package's and the extension's name" Base.uuid5 function of_package(m::Method, owner::Module)::Bool
    local root = Base.moduleroot(m.module)
    root === owner && return true
    local package = Base.PkgId(owner).uuid
    return package !== nothing && Base.PkgId(root).uuid == Base.uuid5(package, string(nameof(root)))
end
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "the package whose function, or type to construct, a method's signature is of" Base.unwrap_unionall function function_owner(@nospecialize(sig))::Union{Nothing,Module}
    local ps = (Base.unwrap_unionall(sig)::DataType).parameters
    local f = ps[1] === typeof(Core.kwcall) && length(ps) > 2 ? ps[3] : ps[1]
    local t = Base.unwrap_unionall(Base.isType(f) ? f.parameters[1] : f)
    return t isa DataType ? Base.moduleroot(parentmodule(t)) : nothing
end
# whether an overlay is one of WasmTarget's, or of its extensions: one a program or a package adds (@wasm_overlay) is its own choice, and
# stands before every method, as a method table's overlays do in GPUCompiler
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "whose an overlay is" Base.moduleroot of_wasmtarget(m::Method)::Bool = startswith(string(nameof(Base.moduleroot(m.module))), "WasmTarget")
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "the methods of hidden_methods, for the world and the setting they were last asked for; a session's own, no part of a package's image, whose worlds are others" Base.OncePerProcess const HIDDEN_METHODS =
    Base.OncePerProcess{Base.RefValue{Tuple{UInt,Bool,Vector{Pair{Method,Method}}}}}(() -> Base.RefValue{Tuple{UInt,Bool,Vector{Pair{Method,Method}}}}((UInt(0), true, Pair{Method,Method}[])))
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "each overlay with a method of the program that takes some of its calls and is not less specific" Base.visit function hidden_methods(world::UInt, trim_patches::Bool)::Vector{Pair{Method,Method}}
    local last_ = HIDDEN_METHODS()[]
    last_[1] == world && last_[2] == trim_patches && return last_[3]
    local own = Dict{Symbol,Vector{Method}}()
    Base.visit(isdefined(Core, :methodtable) ? Core.methodtable : Core.GlobalMethods) do m
        m isa Method && m.primary_world <= world && of_program(m) && push!(get!(() -> Method[], own, m.name), m)
    end
    local out = Pair{Method,Method}[]
    isempty(own) || for table in (trim_patches ? (EXT_METHOD_TABLE, TRIM_METHOD_TABLE, METHOD_TABLE) : (EXT_METHOD_TABLE, METHOD_TABLE))
        Base.visit(table) do overlay
            # a package's extension of WasmTarget stands for that package's methods; a program's own overlay is what the program asks for
            of_wasmtarget(overlay) || return
            local owner = function_owner(overlay.sig)
            for m in get(own, overlay.name, ())
                !(overlay.sig <: m.sig) && typeintersect(overlay.sig, m.sig) !== Union{} && !(owner !== nothing && of_package(m, owner)) && push!(out, overlay => m)
            end
        end
    end
    HIDDEN_METHODS()[] = (world, trim_patches, out)
    return out
end
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "the code of a program whose own methods stand before an overlay is cached apart" Base.objectid hidden_key(world::UInt, trim_patches::Bool)::UInt =
    foldl((h, p) -> hash(objectid(p.second), h), hidden_methods(world, trim_patches); init = UInt(0))

@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "whether a method is an overlay a program or a package adds" Core.isdefined of_others(m::Method)::Bool = isdefined(m, :external_mt) && !of_wasmtarget(m)
# The program's own methods that take some of a call's values. Loops over typed arrays, and no variable both captured and assigned: what
# Julia cannot type here it compiles again after each later definition of a method, with the whole of its compiler
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "the program's methods, of those an overlay takes calls of, that take some of a call's" Base.typeintersect function own_methods(@nospecialize(sig::Type), table::WasmMethodTable)::Vector{Method}
    local out = Method[]
    for p in hidden_methods(table.world, table.trim_patches)
        typeintersect(sig, p.second.sig) === Union{} || holds_method(out, p.second) || push!(out, p.second)
    end
    return out
end
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "whether a method is one of some" Core.:(===) function holds_method(some::Vector{Method}, m::Method)::Bool
    for o in some; o === m && return true; end
    return false
end
# The matches of a call that some of the program's own methods take: Julia's lookup, which knows no overlay, says which calls are theirs
# (`all_`), and an overlay goes before one where Julia answers the calls both take with a method of its own, for which the overlay stands.
# With it, whether a call may be of two methods, neither the more specific
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "the program's own methods and the overlays in the order Julia's lookup gives them" Core.Compiler._findsup function own_first(overlays::Vector{Any}, all_::Core.Compiler.MethodLookupResult, own::Vector{Method}, world::UInt)::Tuple{Vector{Any},Bool}
    # (Julia finds none, though the program's own takes some of the calls, where two are ambiguous for them all)
    isempty(all_.matches) && return (Any[x for x in overlays if of_others((x::Core.MethodMatch).method)], all_.ambig)
    local front, before, after = Any[], Any[], Any[]
    for x in all_.matches
        holds_method(own, (x::Core.MethodMatch).method) && push!(front, x)
    end
    local doubtful = all_.ambig
    for x in overlays
        local overlay = x::Core.MethodMatch
        holds_method(own, overlay.method) && continue
        local first_ = of_others(overlay.method)
        first_ || for y in front
            local both = typeintersect(overlay.spec_types, (y::Core.MethodMatch).spec_types)
            both === Union{} && continue
            local julias = first(Core.Compiler._findsup(both, nothing, world))
            julias === nothing ? (doubtful = true) : holds_method(own, julias.method) || (first_ = true)
        end
        push!(first_ ? before : after, overlay)
    end
    local out = Any[]
    for part in (before, front, after), x in part
        push!(out, x)
        (x::Core.MethodMatch).fully_covers && break
    end
    return (out, doubtful)
end

@eval begin
@quarantine pin"julia/Compiler/src/methodtable.jl:73 findall" "a method table view answers its matches across layered overlay tables (EXT_METHOD_TABLE -> optional TRIM_METHOD_TABLE -> METHOD_TABLE -> Base) with domination filtering" Core.Compiler.findall function Core.Compiler.findall(@nospecialize(sig::Type), table::WasmMethodTable; limit::Int = -1, $(WITH_AMBIGUOUS...))::Union{Nothing,Core.Compiler.MethodLookupResult}
    local mts = table.trim_patches ? (EXT_METHOD_TABLE, TRIM_METHOD_TABLE, METHOD_TABLE, nothing) : (EXT_METHOD_TABLE, METHOD_TABLE, nothing)
    local acc = Any[]
    local min_w = typemin(UInt)
    local max_w = typemax(UInt)
    local ambig = false
    for mt in mts
        local res = Core.Compiler._findall(sig, mt, table.world, limit, $(argument_names(WITH_AMBIGUOUS)...))
        res === nothing && return nothing
        min_w = max(min_w, res.valid_worlds.min_world)
        max_w = min(max_w, res.valid_worlds.max_world)
        ambig |= res.ambig
        if isempty(acc)
            append!(acc, res.matches)
        else
            for bm in res.matches
                local base_match = bm::Core.MethodMatch
                local dominated = any(acc) do om
                    return base_match.method.sig <: (om::Core.MethodMatch).method.sig
                end
                dominated || push!(acc, base_match)
            end
        end
        local nr = length(res)
        if nr >= 1 && res[nr].fully_covers
            break
        end
    end
    local own = own_methods(sig, table)
    if !isempty(own)
        local all_ = Core.Compiler._findall(sig, nothing, table.world, -1, $(argument_names(WITH_AMBIGUOUS)...))::Core.Compiler.MethodLookupResult
        local ordered, doubtful = own_first(acc, all_, own, table.world)
        limit >= 0 && length(ordered) > limit && return nothing
        return Core.Compiler.MethodLookupResult(ordered, Core.Compiler.WorldRange(max(min_w, all_.valid_worlds.min_world), min(max_w, all_.valid_worlds.max_world)), ambig | doubtful)
    end
    return Core.Compiler.MethodLookupResult(acc, Core.Compiler.WorldRange(min_w, max_w), ambig)
end
end

@quarantine pin"julia/Compiler/src/methodtable.jl:144 findsup" "a method table view answers its unique match across layered overlay tables (EXT_METHOD_TABLE -> optional TRIM_METHOD_TABLE -> METHOD_TABLE -> Base) with world-range intersection" Core.Compiler.findsup function Core.Compiler.findsup(@nospecialize(sig::Type), table::WasmMethodTable)::Tuple{Union{Nothing,Core.MethodMatch},Core.Compiler.WorldRange}
    local mts = table.trim_patches ? (EXT_METHOD_TABLE, TRIM_METHOD_TABLE, METHOD_TABLE, nothing) : (EXT_METHOD_TABLE, METHOD_TABLE, nothing)
    local min_w = typemin(UInt)
    local max_w = typemax(UInt)
    for mt in mts
        local m, wr = Core.Compiler._findsup(sig, mt, table.world)
        min_w = max(min_w, wr.min_world)
        max_w = min(max_w, wr.max_world)
        m === nothing && continue
        # (as in findall: the program's own method where Julia's lookup answers with it, and none where it answers none)
        local own = mt === nothing || of_others(m.method) ? Method[] : own_methods(sig, table)
        if !isempty(own)
            local julias, seen = Core.Compiler._findsup(sig, nothing, table.world)
            local worlds = Core.Compiler.WorldRange(max(min_w, seen.min_world), min(max_w, seen.max_world))
            julias === nothing && return (nothing, worlds)
            return (holds_method(own, julias.method) ? julias : m, worlds)
        end
        return (m, Core.Compiler.WorldRange(min_w, max_w))
    end
    return (nothing, Core.Compiler.WorldRange(min_w, max_w))
end

@quarantine pin"julia/Compiler/src/inferencestate.jl:432 isoverlayed" "a method table view answers whether Julia may fold its calls natively; true keeps non-overlayed Base and @consistent_overlay folding while preventing native concrete evaluation of non-consistent overlays along both abstractinterpretation and irinterp paths" Core.Compiler.isoverlayed Core.Compiler.isoverlayed(::WasmMethodTable)::Bool = true

# where an interpreter keeps the results of an inference: a vector, which Julia 1.14 indexes by the method instance
@quarantine pin"julia/Compiler/src/types.jl:380 NativeInterpreter" "the type of NativeInterpreter's inference cache" Core.Compiler.NativeInterpreter const InferenceResults = fieldtype(Core.Compiler.NativeInterpreter, :inf_cache)

"""
    WasmInterpreter(world; inf_params, leaves, trim_patches = true)

Julia's `NativeInterpreter` with GPUCompiler's `GPUInterpreter`'s two changes: its method table is
the layered `WasmMethodTable(world, trim_patches)` (cached as the native one's is), and its cache
owner is `WasmCacheOwner(trim_patches)`; plus `leaves`, the methods WasmTarget's code generator
lowers at their call (src/julia/lowered.jl).

precedent(julia: GPUCompiler.jl's GPUInterpreter, Core.Compiler.NativeInterpreter).
"""
@quarantine pin"julia/Compiler/src/types.jl:380 NativeInterpreter" "Julia's inference runs over an overlay method table only through an AbstractInterpreter of its own" Core.Compiler.AbstractInterpreter struct WasmInterpreter <: Core.Compiler.AbstractInterpreter
    world::UInt
    method_table::Core.Compiler.CachedMethodTable{WasmMethodTable}
    inf_cache::InferenceResults
    codegen::IdDict{Core.CodeInstance,Core.CodeInfo}
    inf_params::Core.Compiler.InferenceParams
    opt_params::Core.Compiler.OptimizationParams
    leaves::Vector{Method}
    trim_patches::Bool
    # what an earlier type flow of this program found (FlowAnswers), and the code inferred under it
    answers::Union{Nothing,FlowAnswers}
    own::IdDict{Core.MethodInstance,Core.CodeInstance}
    # (`leaves` has no default: every interpreter writes the cache they share, and one without them infers a primitive over the overlays that
    # call it, a method that only calls itself, whose answer is that it never returns)
    WasmInterpreter(world::UInt; inf_params::Core.Compiler.InferenceParams, leaves::Vector{Method}, trim_patches::Bool = true, answers::Union{Nothing,FlowAnswers} = nothing) =
        new(world, Core.Compiler.CachedMethodTable(WasmMethodTable(world, trim_patches)),
            InferenceResults(), IdDict{Core.CodeInstance,Core.CodeInfo}(), inf_params,
            Core.Compiler.OptimizationParams(), leaves, trim_patches, answers, IdDict{Core.MethodInstance,Core.CodeInstance}())
end

# the AbstractInterpreter interface, each answer NativeInterpreter's but the method table and the owner
@quarantine pin"julia/Compiler/src/types.jl:415 InferenceParams" "an AbstractInterpreter answers its inference parameters, NativeInterpreter's" Core.Compiler.InferenceParams Core.Compiler.InferenceParams(interp::WasmInterpreter)::Core.Compiler.InferenceParams = interp.inf_params
@quarantine pin"julia/Compiler/src/types.jl:416 OptimizationParams" "an AbstractInterpreter answers its optimization parameters, NativeInterpreter's" Core.Compiler.OptimizationParams Core.Compiler.OptimizationParams(interp::WasmInterpreter)::Core.Compiler.OptimizationParams = interp.opt_params
@quarantine pin"julia/Compiler/src/types.jl:417 get_inference_world" "an AbstractInterpreter answers the world it infers in" Core.Compiler.get_inference_world Core.Compiler.get_inference_world(interp::WasmInterpreter)::UInt = interp.world
@quarantine pin"julia/Compiler/src/types.jl:418 get_inference_cache" "an AbstractInterpreter keeps its local inference cache" Core.Compiler.get_inference_cache Core.Compiler.get_inference_cache(interp::WasmInterpreter)::InferenceResults = interp.inf_cache
@quarantine pin"julia/Compiler/src/types.jl:464 codegen_cache" "an AbstractInterpreter keeps the sources it infers for codegen; Compiler.compile! reads them" Core.Compiler.codegen_cache Core.Compiler.codegen_cache(interp::WasmInterpreter)::IdDict{Core.CodeInstance,Core.CodeInfo} = interp.codegen
@quarantine pin"julia/Compiler/src/types.jl:451 method_table" "the overlay is applied by the interpreter's method table, GPUInterpreter's method_table" Core.Compiler.method_table Core.Compiler.method_table(interp::WasmInterpreter)::Core.Compiler.CachedMethodTable{WasmMethodTable} = interp.method_table
@quarantine pin"julia/Compiler/src/types.jl:419 cache_owner" "the overlaid code is cached under its own owner, GPUInterpreter's cache_owner, isolated by trim_patches" Core.Compiler.cache_owner Core.Compiler.cache_owner(interp::WasmInterpreter)::WasmCacheOwner = WasmCacheOwner(interp.trim_patches, interp.answers, hidden_key(interp.world, interp.trim_patches))
@static if VERSION < v"1.14-"
@quarantine pin"julia/Compiler/src/types.jl:495 code_cache" "an AbstractInterpreter answers the cache its code is read from: the owner's, or under FlowAnswers the layered one" Core.Compiler.code_cache function Core.Compiler.code_cache(interp::WasmInterpreter)::Union{Core.Compiler.WorldView{Core.Compiler.InternalCodeCache},Core.Compiler.WorldView{LayeredCodeCache}}
    local shared = Core.Compiler.InternalCodeCache(WasmCacheOwner(interp.trim_patches, nothing, hidden_key(interp.world, interp.trim_patches)))
    return Core.Compiler.WorldView(interp.answers === nothing ? shared : LayeredCodeCache(shared, interp.own), Core.Compiler.WorldRange(interp.world))
end
else
@quarantine pin"julia/Compiler/src/types.jl:495 code_cache" "an AbstractInterpreter answers the cache its code is read from: the owner's, or under FlowAnswers the layered one" Core.Compiler.code_cache function Core.Compiler.code_cache(interp::WasmInterpreter)::Union{Core.Compiler.InternalCodeCache,LayeredCodeCache}
    local shared = Core.Compiler.InternalCodeCache(WasmCacheOwner(interp.trim_patches, nothing, hidden_key(interp.world, interp.trim_patches)), interp.world)
    return interp.answers === nothing ? shared : LayeredCodeCache(shared, interp.own)
end
end
@quarantine pin"julia/Compiler/src/types.jl:489 infer_compilation_signature" "NativeInterpreter infers each call's compilation signature too, as the closed world needs" Core.Compiler.infer_compilation_signature Core.Compiler.infer_compilation_signature(::WasmInterpreter)::Bool = true

# Julia 1.13 keeps a NativeInterpreter's trees when the runtime asks it to (its flag); 1.12 discards them
@quarantine pin"julia/Compiler/src/types.jl:441 may_discard_trees" "NativeInterpreter keeps its trees on the runtime's flag from Julia 1.13" Core.Compiler.may_discard_trees function Core.Compiler.may_discard_trees(::WasmInterpreter)::Bool
    @static if VERSION >= v"1.13-"
        return ccall(:jl_get_type_infer_preserve_ir, Int8, ()) == 0
    else
        return true   # 1.12's NativeInterpreter takes AbstractInterpreter's answer
    end
end

# A cached CodeInstance has source when Julia's codegen cache or its stored inferred code holds it:
# Julia's own ci_has_source, its branch for a native CodeInstance (owner nothing) taken for
# WasmTarget's owner, whose code is kept as the native code is. Julia's branch for another owner
# assumes the owner keeps its sources itself, which would leave Compiler.compile! with none.
@quarantine pin"julia/Compiler/src/typeinfer.jl:1180 ci_has_source" "Julia's ci_has_source reads a stored source into the codegen cache for the native owner alone" Core.Compiler.ci_has_source function Core.Compiler.ci_has_source(interp::WasmInterpreter, code::Core.CodeInstance)::Bool
    local codegen = Core.Compiler.codegen_cache(interp)
    Core.Compiler.use_const_api(code) && return true
    haskey(codegen, code) && return true
    local inf = @atomic :monotonic code.inferred
    inf isa String && (inf = Core.Compiler._uncompressed_ir(code, inf))
    inf isa Core.CodeInfo || return false
    codegen[code] = inf
    return true
end

# Julia compiles a varargs method for a few arguments and shares one body, on a Vararg{Any} of unknown length, among the
# longer calls (gf.c:51 get_max_varargs), so that a session does not compile one for each length it meets. A closed world
# holds only the calls its program makes, and a body that knows how many arguments it has needs no splat of run-time
# length: a call only that limit widens invokes the body for its own arguments. So it is with a parameter marked
# `@nospecialize`, or a function a method only hands on: Julia shares one body among all it may be, whose calls on it are
# found as the program runs, and a module's body is the one for the type it is given (GPUCompiler's optimization_params asks
# the same of its every call, compilesig_invokes = false). A parameter given a type keeps Julia's one body for every type, but where
# what the call answers is of a type made of the one given: the shared body cannot name the type of the object it makes. WasmTarget's
# own runtime keeps the one body each of its functions is written to have.
@quarantine pin"julia/Compiler/src/ssair/inlining.jl:770 compileable_specialization" "Julia widens an invoke of a varargs method to limit how much a session compiles, a limit a closed world has by what its program calls" Core.Compiler.compileable_specialization function Core.Compiler.compileable_specialization(code::Union{Core.MethodInstance,Core.CodeInstance}, effects::Core.Compiler.Effects,
                                    et::Core.Compiler.InliningEdgeTracker, @nospecialize(info::Core.Compiler.CallInfo), state::Core.Compiler.InliningState{WasmInterpreter})::Union{Nothing,Core.Compiler.InvokeCase}
    local julias() = @invoke Core.Compiler.compileable_specialization(code::Union{Core.MethodInstance,Core.CodeInstance}, effects::Core.Compiler.Effects,
                                                                      et::Core.Compiler.InliningEdgeTracker, info::Core.Compiler.CallInfo, state::Core.Compiler.InliningState)
    local mi = code isa Core.CodeInstance ? Core.Compiler.get_ci_mi(code) : code
    local method = mi.def::Method
    (any(m -> m === method, state.interp.leaves) || Base.isvatuple(mi.specTypes) || any(t -> open_parameter(t) && !Core.Compiler.isvarargtype(t), mi.sparam_vals)) && return julias()
    local widened = Core.Compiler.get_compileable_sig(method, mi.specTypes, mi.sparam_vals)
    widened isa DataType && widened !== mi.specTypes || return julias()
    local exact, shared = (mi.specTypes::DataType).parameters, widened.parameters
    local declared = Base.isvatuple(widened) ? length(shared) - 1 : length(shared)
    local runtime = Base.moduleroot(method.module) === PACKAGE && !isdefined(method, :external_mt)
    local inferred = code isa Core.CodeInstance ? code : get(Core.Compiler.code_cache(state), mi, nothing)
    # (Julia 1.14's cache also answers the code of a body it is still inferring, which has no answer yet)
    local answer = inferred isa Core.CodeInstance && isdefined(inferred, :rettype) ? inferred.rettype : Any
    local told(@nospecialize(P)) = P <: Type ? one_type(P) && isconcretetype(answer) && Core.Compiler.is_derived_type(P.parameters[1], answer, 0) :
                                   isconcretetype(P)
    local kept = Any[k > declared || !runtime && told(exact[k]) ? exact[k] : shared[k] for k in 1:length(exact)]
    # the types a mark hides are all this keeps, so where it keeps none the body is Julia's
    kept == Any[shared...] && return julias()
    if kept != Any[exact...]
        runtime && return julias()
        local sig = Tuple{kept...}
        local env = ccall(:jl_type_intersection_with_env, Any, (Any, Any), sig, method.sig)::Core.SimpleVector
        any(t -> t isa TypeVar, env[2]) && return julias()
        mi = Core.Compiler.specialize_method(method, sig, env[2])::Core.MethodInstance
    end
    local found = get(Core.Compiler.code_cache(state), mi, nothing)
    local target = found isa Core.CodeInstance ? found : mi
    Core.Compiler.add_inlining_edge!(et, target)
    return Core.Compiler.InvokeCase(target, effects, info)
end

# Julia 1.12's pass that replaces a local object by the values of its fields decides that the object goes nowhere else by counting its
# uses, less one for each link through which a use sees it (a PiNode, a phi's edge). It leaves out the uses found dead and still takes
# one off for a dead link, so an object with one is one use short: handed to a function that reads it, it is taken for one that is not,
# and the stores to it are removed. Native Julia 1.12.7 compiles a wrong answer so (test/src/sroa_dead_link.jl). A dead link is left out
# here as a dead use is there (julia/Compiler/src/ssair/passes.jl:1564).
@quarantine pin"julia/Compiler/src/ssair/passes.jl:1743 sroa_mutables!" "Julia's pass counts a dead link to an object among its uses, and may remove stores another function reads" Core.Compiler.sroa_mutables! function Core.Compiler.sroa_mutables!(ir::Core.Compiler.IRCode, defuses::IdDict{Int,Tuple{Core.Compiler.SPCSet,Core.Compiler.SSADefUse}}, used_ssas::Vector{Int}, lazydomtree::Core.Compiler.LazyDomtree, inlining::Core.Compiler.InliningState{WasmInterpreter})::Nothing
    for (_, (links, _)) in defuses
        filter!(link -> ir[Core.SSAValue(link)][:stmt] !== nothing, links)
    end
    @invoke Core.Compiler.sroa_mutables!(ir::Core.Compiler.IRCode, defuses::IdDict{Int,Tuple{Core.Compiler.SPCSet,Core.Compiler.SSADefUse}}, used_ssas::Vector{Int},
                                         lazydomtree::Core.Compiler.LazyDomtree, inlining::Union{Nothing,Core.Compiler.InliningState})
    return nothing
end

# Inference asks about `getfield(x, 2)` in a closure, which holds `x` as `Any` (captured_type), and is answered by what the flow saw of
# such reads of other objects. Inlined where `x` is made, the read is of a known type, and no longer one of the open calls the answers
# are checked at; and the pass that replaces an object by its fields' values removes it. So it is checked before that pass
@quarantine pin"julia/Compiler/src/ssair/passes.jl:1257 sroa_pass!" "a read answered by the type flow is held against the object's own type while the read is there; Julia differs: its inference assumes nothing of the program" Core.Compiler.sroa_pass! function Core.Compiler.sroa_pass!(ir::Core.Compiler.IRCode, inlining::Core.Compiler.InliningState{WasmInterpreter})::Core.Compiler.IRCode
    inlining.interp.answers === nothing || short_reads!(inlining.interp.answers, ir)
    return @invoke Core.Compiler.sroa_pass!(ir::Core.Compiler.IRCode, inlining::Union{Nothing,Core.Compiler.InliningState})
end
# the reads of a field whose answer does not hold what the object's own type says is there, each as the call it was asked as
@quarantine pin"julia/src/builtins.c:1258 jl_f_fieldtype" "an answer is held against the type the object read has for the field; Julia differs: its inference assumes no such answer" Core.fieldtype function short_reads!(answers::FlowAnswers, ir::Core.Compiler.IRCode)::Nothing
    for k in 1:length(ir.stmts)
        local e = ir[Core.SSAValue(k)][:stmt]
        Meta.isexpr(e, :call) && length(e.args) >= 3 || continue
        Core.Compiler.singleton_type(Core.Compiler.argextype(e.args[1], ir)) === Core.getfield || continue
        local field = Core.Compiler.argextype(e.args[3], ir)
        field isa Core.Const && field.val isa Int || continue
        local owner = Core.Compiler.widenconst(Core.Compiler.argextype(e.args[2], ir))
        owner isa DataType && !isabstracttype(owner) && !Base.isvatuple(owner) && !Base.has_free_typevars(owner) || continue
        1 <= field.val <= fieldcount(owner) && !haskey(answers.fields, (owner, field.val)) || continue
        local held = fieldtype(owner, field.val)
        local typed = Core.Compiler.widenconst(ir[Core.SSAValue(k)][:type])
        (typed === Union{} || held === Any || held <: typed) && continue
        local answer = answer_call(answers, Tuple{typeof(field_at),Any,Val{field.val}})
        typed <: answer && !(held <: answer) && push!(answers.short, Pair{Type,Type}(Tuple{typeof(field_at),owner,Val{field.val}}, held))
    end
    return nothing
end

# A leaf of the closed world: a method WasmTarget's code generator lowers at its call, so no body of it is
# compiled into wasm and nothing its native body reaches belongs in the closed world. This interpreter
# treats its call as Julia's inference treats a call it does not walk into, a builtin (abstract_call_builtin,
# its tfunc's answer, no callee inferred) or a foreigncall (abstract_eval_foreigncall, its declared type):
# the call's answer is the one Julia's native inference gives the native body, its return type and effects
# (typeinf_edge's own cached-result path, return_cached_result over the NativeInterpreter's CodeInstance),
# never this interpreter's inference of the body over the overlay table. The call stays a call (the leaf is
# never inlined, @noinline), an :invoke the code generator lowers; Julia may still fold it natively, by
# concrete evaluation, where the native effects allow, as it folds a call through a consistent overlay
# (concrete_eval_eligible's is_consistent_overlay: the native method runs).
@eval begin
@quarantine pin"julia/Compiler/src/typeinfer.jl:897 typeinf_edge" "an edge to a leaf is answered by the native inference of its body, Julia's cached-result path; any other is Julia's own" Core.Compiler.typeinf_edge function Core.Compiler.typeinf_edge(interp::WasmInterpreter, method::Method, @nospecialize(atype), sparams::Core.SimpleVector,
                                    caller::Core.Compiler.AbsIntState, edgecycle::Bool, edgelimited::Bool, $(EDGE_RECURSED...))::Core.Compiler.Future{Core.Compiler.MethodCallResult}
    any(m -> m === method, interp.leaves) ||
        return @invoke Core.Compiler.typeinf_edge(interp::Core.Compiler.AbstractInterpreter, method::Method, atype::Any, sparams::Core.SimpleVector,
                                                  caller::Core.Compiler.AbsIntState, edgecycle::Bool, edgelimited::Bool, $(EDGE_RECURSED...))
    # the native interpreter's answer for the leaf's specialization, its CodeInstance
    local native = Core.Compiler.typeinf_ext(Core.Compiler.NativeInterpreter(interp.world), Core.Compiler.specialize_method(method, atype, sparams),
                                             Core.Compiler.SOURCE_MODE_NOT_REQUIRED)
    # Julia's answer where the native inference gives none: typeinfer.jl's own, a call it knows nothing of
    native isa Core.CodeInstance ||
        return Core.Compiler.Future(Core.Compiler.MethodCallResult(interp, caller, method, Any, Any, Core.Compiler.Effects(), nothing, edgecycle, edgelimited, $(argument_names(EDGE_RECURSED)...)))
    @static if VERSION < v"1.14-"
        return Core.Compiler.return_cached_result(interp, method, native, caller, edgecycle, edgelimited)
    else    # (with the native body's source, which it has none of here)
        return Core.Compiler.return_cached_result(interp, method, native, nothing, caller, edgecycle, edgelimited, edgerecursed)
    end
end
end

# the binding a read of `stdout` or `stderr` reads: Base's holds the compiling session's own terminal or pipe, a libuv
# handle Base's __init__ opened, so it is the stream Base declares it with (julia/base/coreio.jl:39), Core's constant,
# which inference reads (abstract_eval_globalref below) and NIR too (src/julia/nir.jl nir_binding!). So with the stack of displays, which the compiling session
# may have pushed its own on: a module's starts as Julia's does (src/patch/multimedia.jl). Any other binding is itself
@quarantine pin"julia/base/boot.jl:750 io_pointer" "Base.stdout and Base.stderr hold the compiling session's libuv streams; a wasm module's are Core's, written through its host" Base.binding_module nir_stream_ref(ref::GlobalRef)::GlobalRef =
    (ref.name === :stdout || ref.name === :stderr) && Base.binding_module(ref.mod, ref.name) === Base ? GlobalRef(Core, ref.name) :
    ref.name === :displays && Base.binding_module(ref.mod, ref.name) === Base.Multimedia ? GlobalRef(Base.moduleroot(@__MODULE__), :module_displays) : ref

# `stdout` and `stderr` are the program's standard streams, Core's (julia/base/coreio.jl:39, the value each is
# declared with), which a wasm module writes through its host. In the session that compiles, each holds that session's
# own terminal or pipe, a libuv handle opened by Base's __init__ (base/libuv.jl:149 reinit_stdio), which no compiled
# program can hold; a wasm module starts as Julia does before that __init__ runs. No program assigns either (redirect_stdout
# moves an OS file descriptor), which visit_static_set rejects, located, so a read of one is its constant
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:3736 abstract_eval_globalref" "Base.stdout and Base.stderr hold the compiling session's libuv streams; a wasm module's are Core's, written through its host" Core.Compiler.abstract_eval_globalref function Core.Compiler.abstract_eval_globalref(interp::WasmInterpreter, g::GlobalRef, saw_latestworld::Bool, sv::Core.Compiler.AbsIntState)::Core.Compiler.RTEffects
    local ret = @invoke Core.Compiler.abstract_eval_globalref(interp::Core.Compiler.AbstractInterpreter, g::GlobalRef, saw_latestworld::Bool, sv::Core.Compiler.AbsIntState)
    local r = nir_stream_ref(g)
    r === g && return ret
    return Core.Compiler.RTEffects(Core.Compiler.Const(getglobal(r.mod, r.name)), Union{}, Core.Compiler.EFFECTS_TOTAL)
end

# a call Julia has too many methods for, or cannot match, answers `Any`; under FlowAnswers it answers the types the
# calls it may be were found to return. Its effects stay unknown: which method runs is still a run-time matter
@eval begin
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:110 abstract_call_gf_by_type" "a call Julia's inference gives up on returns what the program's type flow found it to return, dart's inferred type of a dynamic call" Core.Compiler.abstract_call_gf_by_type function Core.Compiler.abstract_call_gf_by_type(interp::WasmInterpreter, @nospecialize(func), arginfo::Core.Compiler.ArgInfo, si::Core.Compiler.StmtInfo,
                                                 @nospecialize(atype), $(CALLER_VARIABLES...), sv::Core.Compiler.AbsIntState, max_methods::Int)::Core.Compiler.Future{Core.Compiler.CallMeta}
    if func === Base.Broadcast.broadcasted && !any(Base.isvarargtype, arginfo.argtypes)
        # a broadcast over a tuple whose own type only run time knows is the call of another function (src/julia/runtime/broadcast.jl), of one
        # method, so that the inliner reads its body for this statement
        local entry = broadcast_entry(Any[Core.Compiler.widenconst(T) for T in arginfo.argtypes[2:end]])
        if entry !== nothing
            # (a call of its own: with its arguments assigned anew, the call below would be looked up as inference runs, at each call inferred)
            local opened = Any[Core.Const(entry); arginfo.argtypes[2:end]]
            return Core.Compiler.abstract_call_gf_by_type(interp, entry, Core.Compiler.ArgInfo(nothing, opened), si, Core.Compiler.argtypes_to_type(opened), $(argument_names(CALLER_VARIABLES)...), sv, max_methods)
        end
    end
    local call = @invoke Core.Compiler.abstract_call_gf_by_type(interp::Core.Compiler.AbstractInterpreter, func::Any, arginfo::Core.Compiler.ArgInfo, si::Core.Compiler.StmtInfo,
                                                                atype::Any, $(CALLER_VARIABLES...), sv::Core.Compiler.AbsIntState, max_methods::Int)
    # A constructor given values of types only run time knows makes an object of such a type (`Cache(solver)` of a Cache{S}). Inlined, it
    # would be an object of a type made then; left as the call it is, it is made by the constructor of each type the values have.
    # Not a named tuple of values each of a few known types: twelve of two each would be 4,096 types, a constructor for each
    # (one handed on as an argument, `map(Cache, solvers)`, is known by its type, `Type{Cache}`, which Julia takes for no one value)
    local given = Core.Compiler.widenconst(first(arginfo.argtypes))
    local maker = func === nothing && Base.isType(given) && !(given.parameters[1] isa TypeVar) ? given.parameters[1] : func
    maker isa Type && !(maker isa DataType && isconcretetype(maker)) && !known_signature(atype) &&
        !(maker <: NamedTuple && !any(T -> open_elements(Core.Compiler.widenconst(T)), arginfo.argtypes)) &&
        return Core.Compiler.Future{Core.Compiler.CallMeta}(opened_constructor, call, interp, sv)
    interp.answers !== nothing || return call
    # the call's type is held untyped: a function holding a type itself is of a type of its own, which Julia would compile for each call
    local asked = Ref{Any}(atype)
    return Core.Compiler.Future{Core.Compiler.CallMeta}(call, interp, sv) do meta, _, _
        return answered_call(interp, arginfo, asked[], sv, meta)
    end
end
end
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:110 abstract_call_gf_by_type" "a constructor's call left to run time where the type it makes is known only then" Core.Compiler.widenconst function opened_constructor(meta::Core.Compiler.CallMeta, interp::WasmInterpreter, sv::Core.Compiler.AbsIntState)::Core.Compiler.CallMeta
    local made = Base.unwrap_unionall(Core.Compiler.widenconst(meta.rt))
    made isa DataType && isstructtype(made) && !(made <: Tuple) && !(made <: Type) && !isabstracttype(made) && Base.has_free_typevars(made) || return meta
    return Core.Compiler.CallMeta(meta.rt, meta.exct, meta.effects, Core.Compiler.NoCallInfo())
end
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:110 abstract_call_gf_by_type" "a call's inferred result, or what the program's type flow found where Julia's inference gives up" Core.Compiler.widenconst function answered_call(interp::WasmInterpreter, arginfo::Core.Compiler.ArgInfo, @nospecialize(atype), sv::Core.Compiler.AbsIntState, meta::Core.Compiler.CallMeta)::Core.Compiler.CallMeta
    meta.rt === Any && meta.info isa Core.Compiler.NoCallInfo && answers_calls(interp, sv) || (note_answer!(interp.answers, sv, Core.Compiler.widenconst(meta.rt), false); return meta)
    # `x.name` is asked about by its name, as _open_builtins! writes it
    local (F, given) = (Core.Compiler.singleton_type(arginfo.argtypes[1]), arginfo.argtypes)
    local rt = answer_call(interp.answers, F === Base.getproperty && length(given) == 3 && names_property(given[3]) ?
        Tuple{typeof(property_at),Core.Compiler.widenconst(given[2]),Val{given[3].val}} : atype)
    note_answer!(interp.answers, sv, rt, true)
    return rt === Any ? meta : Core.Compiler.CallMeta(rt, meta.exct, meta.effects, meta.info)
end

# what a call of the body under inference answers, `T`: kept where the body is inferred for every caller, and compared with that where it
# is inferred for one caller's constants. Outside it, the call's answer left out what this caller gets, and is given no more
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1251 _FieldValue.setValue" "a call's result is the union of what each caller gets; Julia differs: a body inferred for one caller's constants is seen by inference alone" Core.Compiler.frame_instance function note_answer!(answers::FlowAnswers, sv::Core.Compiler.AbsIntState, @nospecialize(T::Type), given::Bool)::Nothing
    sv isa Core.Compiler.InferenceState || return nothing
    local at = (Core.Compiler.frame_instance(sv), sv.currpc)
    if Core.Compiler.is_constproped(sv)
        haskey(answers.answered, at) && !(T <: answers.answered[at]) && push!(answers.outside, at)
    elseif given && T !== Any
        answers.answered[at] = Union{get(answers.answered, at, Union{}), T}
    end
    return nothing
end
@quarantine pin"julia/Compiler/src/inferencestate.jl:911 frame_instance" "whether a call is answered, by the body it is in and its statement" Core.MethodInstance answers_at(answers::FlowAnswers, at::Tuple{Core.MethodInstance,Int})::Bool =
    !(at in answers.refused) && (known_signature(first(at).specTypes) || first(at) in answers.bodies)

# whether the body under inference is one the program may run, whose run-time calls the type flow has seen: one of its own
# bodies, or one of arguments of known types. Inference also reads a method for arguments of unknown types, to learn what
# a run-time call returns. No call enters that body, so the flow saw none of its calls, and another call's answer is not theirs
@quarantine pin"julia/Compiler/src/inferencestate.jl:911 frame_instance" "the body a call is inferred in, by its method instance" Core.Compiler.frame_instance function answers_calls(interp::WasmInterpreter, sv::Union{Core.Compiler.AbsIntState,Nothing})::Bool
    interp.answers !== nothing && sv !== nothing || return false
    local mi = Core.Compiler.frame_instance(sv)
    # inferred for one caller's constants, a call still open is one the flow saw, inlined there
    (known_signature(mi.specTypes) || mi in interp.answers.bodies) || return false
    return !(sv isa Core.Compiler.InferenceState) || Core.Compiler.is_constproped(sv) || answers_at(interp.answers, (mi, sv.currpc))
end

# `return_type` under FlowAnswers is Julia's own answer, inferred under none: a program shows it, as the element type of an
# array made from no element (base/array.jl:783 collect), so what the type flow found must not narrow it
@quarantine pin"julia/Compiler/src/typeinfer.jl:1579 return_type" "a body that asks for the return type of a signature, which inference answers" Core.Compiler.return_type function asked_return_type(::Type{T})::Type where {T<:Tuple}
    return Core.Compiler.return_type(T)
end
@quarantine pin"julia/Compiler/src/tfuncs.jl:3058 return_type_tfunc" "a return type a program asks for is what Julia infers, whatever the program's type flow found" Core.Compiler.return_type_tfunc function Core.Compiler.return_type_tfunc(interp::WasmInterpreter, argtypes::Vector{Any}, si::Core.Compiler.StmtInfo,
                                          sv::Core.Compiler.AbsIntState)::Core.Compiler.Future{Core.Compiler.CallMeta}
    local own = @invoke Core.Compiler.return_type_tfunc(interp::Core.Compiler.AbstractInterpreter, argtypes::Vector{Any}, si::Core.Compiler.StmtInfo, sv::Core.Compiler.AbsIntState)
    interp.answers !== nothing && 2 <= length(argtypes) <= 3 || return own
    # the signature asked about, as Julia's method reads it: a constant tuple type, after the function where one is given
    local asked = Core.Compiler.widenslotwrapper(argtypes[end])
    local types = asked isa Core.Const ? asked.val : Core.Compiler.isType(asked) && !Base.has_free_typevars(asked) ? asked.parameters[1] : nothing
    types isa DataType && types <: Tuple || return own
    if length(argtypes) == 3
        local f = Core.Compiler.widenslotwrapper(argtypes[2])
        types = Tuple{f isa Core.Const ? Core.Typeof(f.val) : Core.Compiler.widenconst(f),types.parameters...}
    end
    Base.has_free_typevars(types) && return own
    local plain = WasmInterpreter(interp.world; inf_params = interp.inf_params, leaves = interp.leaves, trim_patches = interp.trim_patches)
    local mi = Core.Compiler.specialize_method(only(methods(asked_return_type)), Tuple{typeof(asked_return_type),Core.Typeof(types)}, Core.svec(types))
    local ci = Core.Compiler.typeinf_ext(plain, mi, Core.Compiler.SOURCE_MODE_NOT_REQUIRED)
    ci isa Core.CodeInstance || return own
    local rt = isdefined(ci, :rettype_const) ? Core.Const(ci.rettype_const) : ci.rettype
    return Core.Compiler.Future{Core.Compiler.CallMeta}(own, interp, sv) do call, _, _
        call.rt === Type ? call : Core.Compiler.CallMeta(rt, call.exct, call.effects, call.info)
    end
end

# what the calls a signature may be were found to return, together; Any where none was seen, or where they only throw
@quarantine pin"pkg/vm/lib/transformations/type_flow/transformer.dart:564 AnnotateKernel._setInferredType" "the type found for a call, looked up by its signature; Julia differs: a second inference meets the same call under another signature" Base.typeintersect function answer_call(answers::FlowAnswers, @nospecialize(atype))::Type
    local rt = Union{}
    # a splat of run-time length is a call the flow saw only where it has one of that signature: what another call it may meet returns,
    # `w[n]` beside `Any[v..., x]`, both of getindex, is no answer to it
    local splat(@nospecialize(t)) = Base.isvatuple(Base.unwrap_unionall(t))
    splat(atype) && !any(c -> splat(first(c)) && (atype <: first(c) || first(c) <: atype), answers.calls) && return Any
    for (sig, found) in answers.calls
        typeintersect(sig, atype) === Union{} && continue
        found === Any && return Any
        rt = Union{rt, found}
    end
    return rt === Union{} || length(Base.uniontypes(rt)) > MAX_ANSWER_TYPES ? Any : rt
end
# a wider union costs Julia's inference more than it saves: its own limit for the types a call is split over
@quarantine pin"julia/Compiler/src/types.jl:199 InferenceParams" "the number of types Julia's inference splits a union of (max_union_splitting)" Core.Int const MAX_ANSWER_TYPES = Core.Int(4)

# a store to a field whose answer does not hold it, `T` the type stored: kept, and widen_answers infers again with it.
# `owner` and `name` are what inference knows of the object and the field, every answered field they may name checked
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1251 _FieldValue.setValue" "a field's value is the union of every value stored to it; Julia differs: a store is met by inference, before its optimizer may remove it" Base.typeintersect function note_store!(answers::FlowAnswers, @nospecialize(owner), @nospecialize(name), @nospecialize(T))::Nothing
    for ((O, k), found) in answers.fields
        typeintersect(O, owner) === Union{} && continue
        name === nothing || name === k || name === fieldname(O, k) || continue
        T <: found || (answers.missed[(O, k)] = Union{get(answers.missed, (O, k), Union{}), T})
    end
    return nothing
end

# the function a broadcast of arguments of these types enters, where it is not Base's: one or more is a tuple whose type leaves an element open. So
# does one of more combinations of types than type flow follows apart, which it holds as one tuple of many (flow_tuples).
# Inference (abstract_call_gf_by_type above) and type flow (flow_cases) both ask here, so that a call has one answer; where inference had none,
# type flow asks of the types it found, any of which that is not of one tuple type alone is open
@quarantine pin"julia/base/broadcast.jl:1336 broadcasted" "the function the call of a broadcast enters by its arguments' static types" Base.isvatuple function broadcast_entry(given::Vector{Any}, is_open::Function = T -> open_elements(T) || PACKAGE.flow_combinations(T) > PACKAGE.MAX_TUPLE_TYPES)::Union{Nothing,Function}
    any(T -> T isa Union, given) && return nothing
    local open = Any[T for T in given if is_open(T)]
    isempty(open) && return nothing
    return any(T -> Base.isvatuple(Base.unwrap_unionall(T)), open) ? PACKAGE.open_broadcasted : PACKAGE.sized_broadcasted
end

# whether a type is of tuples some element of which may be of any type
@quarantine pin"julia/base/runtime_internals.jl:918 isdispatchelem" "whether a tuple type leaves the type of an element open" Base.isdispatchelem open_elements(@nospecialize(T))::Bool =
    T isa DataType && T <: Tuple && !all(p -> all(q -> Base.isdispatchelem(exact_type(q)), Base.uniontypes(Base.unwrapva(p))), T.parameters)

# whether a type leaves the length of a tuple in it open, whose value's own type has it: Zip{<:Tuple{Vararg{T}}}
@quarantine pin"julia/src/jltypes.c:109 has_free_typevars" "whether a type holds a tuple of a length only run time knows, a walk of its parts" Base.isvatuple function unsized(@nospecialize(T))::Bool
    T isa UnionAll && return unsized(T.var.ub) || unsized(T.body)
    T isa Union && return unsized(T.a) || unsized(T.b)
    T isa DataType || return false
    return T <: Tuple && Base.isvatuple(T) || any(p -> p isa Type && unsized(p), T.parameters)
end

# the answer of a splat called for each number of its arguments, where its type turns on that number, is one of several types;
# inference, which reads the splat's method once for every number, would give their common supertype and one body to each call on it
@eval begin
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:1726 abstract_apply" "a splat counted by its arguments answers a type only run time knows, as the call of its port does (counted_args_source)" Core.Compiler.abstract_apply function Core.Compiler.abstract_apply(interp::WasmInterpreter, argtypes::Vector{Any}, si::Core.Compiler.StmtInfo,
                                       $(CALLER_VARIABLES...), sv::Core.Compiler.AbsIntState, $(APPLY_LIMIT...))::Core.Compiler.Future
    local call = @invoke Core.Compiler.abstract_apply(interp::Core.Compiler.AbstractInterpreter, argtypes::Vector{Any}, si::Core.Compiler.StmtInfo, $(CALLER_VARIABLES...), sv::Core.Compiler.AbsIntState, $(APPLY_LIMIT...))
    interp.answers !== nothing && !isempty(interp.answers.counted) && length(argtypes) >= 3 || return call
    local f = argtypes[3]
    local F = f isa Core.Const ? Core.Typeof(f.val) : Core.Compiler.widenconst(f)
    # a tuple made by its length, by its values' types too: any other stays one tuple of any length
    local tuple_of() = begin
        local ps = Any[]
        for a in argtypes[4:end]
            local of = segment_parameters(Core.Compiler.widenconst(a))
            of === nothing && return Union{}
            append!(ps, of)
        end
        local k = findfirst(p -> p isa Core.TypeofVararg, ps)
        k === nothing ? Union{} : Tuple{F,ps[1:k-1]...,Vararg{Union{(Base.unwrapva(p) for p in ps[k:end])...}}}
    end
    (F === typeof(Core.tuple) ? haskey(interp.answers.counted, tuple_of()) : any(((S, apart),) -> apart && S.parameters[1] === F, collect(interp.answers.counted))) || return call
    return Core.Compiler.Future{Core.Compiler.CallMeta}(call, interp, sv) do meta, _, _
        unsized(Core.Compiler.widenconst(meta.rt)) ? Core.Compiler.CallMeta(Any, meta.exct, meta.effects, meta.info) : meta
    end
end
end

# an object made with a field's value stores it there
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:3083 abstract_eval_new" "the values an object is made with are stores to its fields, met before the optimizer may remove the object" Core.Compiler.abstract_eval_new function Core.Compiler.abstract_eval_new(interp::WasmInterpreter, e::Expr, sstate::Core.Compiler.StatementState,
                                          sv::Core.Compiler.AbsIntState)::Core.Compiler.RTEffects
    local made = @invoke Core.Compiler.abstract_eval_new(interp::Core.Compiler.AbstractInterpreter, e::Expr, sstate::Core.Compiler.StatementState, sv::Core.Compiler.AbsIntState)
    # A Task is made by a port here (src/julia/runtime/task.jl), which gives every field. Julia 1.14 holds that only its run time makes a
    # value of a type with fields it does not show, and infers `new` of one to throw
    @static VERSION < v"1.14-" || made.rt === Union{} && Core.Compiler.singleton_type(Core.Compiler.abstract_eval_value(interp, e.args[1], sstate, sv)) === Task &&
        (made = Core.Compiler.RTEffects(Task, Any, Core.Compiler.EFFECTS_UNKNOWN))
    local owner = interp.answers === nothing ? Union{} : Core.Compiler.widenconst(made.rt)
    owner === Union{} && return made
    for i in 2:length(e.args)
        note_store!(interp.answers, owner, i - 1, Core.Compiler.widenconst(Core.Compiler.abstract_eval_value(interp, e.args[i], sstate, sv)))
    end
    return made
end

# an object made of a tuple's values: which value a field takes is the tuple's
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:3155 abstract_eval_splatnew" "the tuple an object is made of stores its values to the object's fields" Core.Compiler.abstract_eval_splatnew function Core.Compiler.abstract_eval_splatnew(interp::WasmInterpreter, e::Expr, sstate::Core.Compiler.StatementState,
                                               sv::Core.Compiler.AbsIntState)::Core.Compiler.RTEffects
    local made = @invoke Core.Compiler.abstract_eval_splatnew(interp::Core.Compiler.AbstractInterpreter, e::Expr, sstate::Core.Compiler.StatementState, sv::Core.Compiler.AbsIntState)
    local owner = interp.answers === nothing ? Union{} : Core.Compiler.widenconst(made.rt)
    owner === Union{} || note_store!(interp.answers, owner, nothing, Any)
    return made
end

# a read of an untyped field or of an array of an untyped element answers what the program was found to store there
@quarantine pin"julia/Compiler/src/tfuncs.jl:2759 builtin_tfunction" "an untyped read returns what the program's type flow found stored, dart's inferred type of a field" Core.Compiler.builtin_tfunction function Core.Compiler.builtin_tfunction(interp::WasmInterpreter, @nospecialize(f), argtypes::Vector{Any},
                                          sv::Union{Core.Compiler.AbsIntState,Nothing})::Any
    local rt = @invoke Core.Compiler.builtin_tfunction(interp::Core.Compiler.AbstractInterpreter, f::Any, argtypes::Vector{Any}, sv::Union{Core.Compiler.AbsIntState,Nothing})
    # Julia 1.13 answers a constant memory's address, which is one of the process that compiles and no constant of the program
    f === Core.getfield && rt isa Core.Const && rt.val isa Ptr && Core.Compiler.widenconst(argtypes[1]) <: GenericMemory && return typeof(rt.val)
    interp.answers !== nothing && f === Core.setfield! && length(argtypes) >= 3 &&
        note_store!(interp.answers, Core.Compiler.widenconst(argtypes[1]), argtypes[2] isa Core.Const ? argtypes[2].val : nothing, Core.Compiler.widenconst(argtypes[3]))
    if answers_calls(interp, sv) && rt === Any
        local given(k) = Core.Compiler.widenconst(argtypes[k])
        local asked = if f === Core.invokelatest && !isempty(argtypes)
            Core.Compiler.argtypes_to_type(argtypes)
        elseif f === Core.getfield && length(argtypes) >= 2 && argtypes[2] isa Core.Const && argtypes[2].val isa Int && reads_open_field(given(1), argtypes[2].val)
            Tuple{typeof(field_at),given(1),Val{argtypes[2].val}}
        elseif f === Core.getfield && length(argtypes) >= 2 && !(argtypes[2] isa Core.Const) && names_field(given(2)) && reads_open_field(given(1), 0)
            Tuple{typeof(field_at),given(1),given(2)}
        end
        if asked !== nothing
            local answer = answer_call(interp.answers, asked)
            note_answer!(interp.answers, sv, answer, true)
            return answer
        end
    end
    interp.answers !== nothing && sv !== nothing && Core.Compiler.is_constproped(sv) && note_answer!(interp.answers, sv, Core.Compiler.widenconst(rt), false)
    interp.answers !== nothing && rt isa Type && (f === Core.getfield || f === Core.memoryrefget) && length(argtypes) >= 2 || return rt
    Base.isdispatchelem(exact_type(rt)) && return rt
    local owner = Core.Compiler.widenconst(argtypes[1])
    owner isa DataType || return rt
    # what a WeakRef's field holds is the host's reference, which only the ports read there: the program's read is a call of one (weak_access)
    owner === WeakRef && !(sv !== nothing && reads_weak_references(Core.Compiler.frame_instance(sv).def)) && return rt
    local found = if f === Core.memoryrefget
        owner <: GenericMemoryRef && !(owner.parameters[2] isa TypeVar) ? get(interp.answers.elements, owner.parameters[2], Any) : Any
    else
        local field = argtypes[2]
        local name = field isa Core.Const ? field.val : nothing
        local k = !isconcretetype(owner) ? 0 : name isa Int ? name : name isa Symbol ? Base.fieldindex(owner, name, false) : 0
        get(interp.answers.fields, (owner, k), Any)
    end
    return found <: rt ? found : rt
end

# The type a closure's type holds for a variable it captures, where inference does not know the value's own. Julia makes the closure's
# type of the value's type as the program runs, a new one for each; here the closure has one type and holds the variable as `Any`, as
# dart2wasm's contexts hold a variable in one field (pkg/dart2wasm/lib/closures.dart:1411 Capture). It is `Any` and not what inference
# knows of the value, which the program's second inference narrows (FlowAnswers): the closure's type is then the same in both, and the
# field's own answer narrows it. Nothing where the value's own type is known, which is Julia's answer
@quarantine pin"julia/base/boot.jl:352 _typeof_captured_variable" "a captured variable of a type only run time knows is held in one field of one closure type, as dart's contexts hold theirs" Core.Const function captured_type(@nospecialize(held))::Union{Nothing,Some{Type}}
    held isa Core.Const && return nothing
    local T = Core.Compiler.widenconst(held)
    T isa Type && T !== Union{} && !one_type(T) || return nothing
    isconcretetype(T) && !(T <: Type) && return nothing
    return Some{Type}(Any)
end

# which method a call of known types would run, `which(f, Tuple{typeof(x)})`, asked by a program to learn whether a type has a method of its
# own (DataAPI's `levels`): a constant, found as Julia's inference answers `hasmethod`, with the edge that has the body inferred anew where a
# method is added. It is the method Julia itself would answer, not WasmTarget's in place of it. Nothing where the function or the types are
# known only as the program runs, or no method is found, which raises
@quarantine pin"julia/Compiler/src/tfuncs.jl:3171 _hasmethod_tfunc" "the method a call of constant types would run is a constant, as whether there is one is" Base.signature_type function which_answer(argtypes::Vector{Any}, world::UInt)::Union{Nothing,Core.Compiler.CallMeta}
    length(argtypes) == 3 && !Base.isvarargtype(argtypes[2]) && argtypes[3] isa Core.Const || return nothing
    local (f, types) = (Core.Compiler.singleton_type(argtypes[2]), argtypes[3].val)
    f === nothing && return nothing
    types isa Tuple && all(T -> T isa Type, types) || types isa Type && types <: Tuple && types !== Union{} && Base.unwrap_unionall(types) isa DataType || return nothing
    local sig = Base.signature_type(f, types)
    local match, worlds = Core.Compiler._findsup(sig, nothing, world)
    match === nothing && return nothing
    return Core.Compiler.CallMeta(Core.Const(match.method), Union{}, Core.Compiler.EFFECTS_TOTAL, Core.Compiler.VirtualMethodMatchInfo(Core.Compiler.InvokeCallInfo(nothing, match, nothing, sig)))
end

# whether a value is a constant of the program (known_constant, src/julia/wasm_array.jl) is what inference holds of it; and
# where a log record was made is a path the program writes, which its module names by the file alone (src/patch/logging.jl): the
# name is a constant of the program, so the path, one of the machine that compiles, is not in the module
@eval begin
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:2653 abstract_call_known" "the name of a source file the program writes is a constant, as Julia's inference answers the calls it knows" Core.Compiler.abstract_call_known function Core.Compiler.abstract_call_known(interp::WasmInterpreter, @nospecialize(f), arginfo::Core.Compiler.ArgInfo,
                                            si::Core.Compiler.StmtInfo, $(CALLER_VARIABLES...), sv::Core.Compiler.AbsIntState, max_methods::Int)::Core.Compiler.Future{Core.Compiler.CallMeta}
    local argtypes = arginfo.argtypes
    if f === Base.fixup_stdlib_path && length(argtypes) == 2 && argtypes[2] isa Core.Const && argtypes[2].val isa String
        return Core.Compiler.Future{Core.Compiler.CallMeta}(Core.Compiler.CallMeta(Core.Const(PACKAGE.source_file_name(argtypes[2].val)), Union{}, Core.Compiler.EFFECTS_TOTAL, Core.Compiler.MethodResultPure()))
    end
    if f === PACKAGE.known_constant && length(argtypes) == 2
        return Core.Compiler.Future{Core.Compiler.CallMeta}(Core.Compiler.CallMeta(Core.Const(argtypes[2] isa Core.Const), Union{}, Core.Compiler.EFFECTS_TOTAL, Core.Compiler.MethodResultPure()))
    end
    if f === Base.which
        local answer = which_answer(argtypes, Core.Compiler.get_inference_world(interp))
        answer === nothing || return Core.Compiler.Future{Core.Compiler.CallMeta}(answer)
    end
    if f === Core._typeof_captured_variable && length(argtypes) == 2
        local T = captured_type(argtypes[2])
        T === nothing || return Core.Compiler.Future{Core.Compiler.CallMeta}(Core.Compiler.CallMeta(Core.Const(something(T)), Union{}, Core.Compiler.EFFECTS_TOTAL, Core.Compiler.MethodResultPure()))
    end
    return @invoke Core.Compiler.abstract_call_known(interp::Core.Compiler.AbstractInterpreter, f::Any, arginfo::Core.Compiler.ArgInfo,
                                                     si::Core.Compiler.StmtInfo, $(CALLER_VARIABLES...), sv::Core.Compiler.AbsIntState, max_methods::Int)
end
end

# a leaf's call is never constant-propagated into its body (const-prop and semi-concrete evaluation would infer
# the body over this interpreter); concrete evaluation, the native method run, comes first and stays Julia's
# A method written `@constprop :aggressive` takes a constant String too: Julia's heuristic asks for a constant of an
# immutable type (abstractlattice.jl:178 is_const_prop_profitable_arg), which it counts a String out of, though no program
# changes one, and a MIME type named by a String is a type made at run time without it (src/patch/multimedia.jl)
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:1036 maybe_get_const_prop_profitable" "a leaf's call is never constant-propagated into its body over this interpreter" Core.Compiler.maybe_get_const_prop_profitable function Core.Compiler.maybe_get_const_prop_profitable(interp::WasmInterpreter, result::Core.Compiler.MethodCallResult, @nospecialize(f),
                                                       arginfo::Core.Compiler.ArgInfo, si::Core.Compiler.StmtInfo,
                                                       match::Core.MethodMatch, sv::Core.Compiler.AbsIntState)::Union{Nothing,Core.MethodInstance}
    any(m -> m === match.method, interp.leaves) && return nothing
    Core.Compiler.is_aggressive_constprop(match.method) && any(a -> a isa Core.Const && a.val isa String, arginfo.argtypes) &&
        Core.Compiler.const_prop_rettype_heuristic(interp, result, si, sv, true) && return Core.Compiler.specialize_method(match)
    return @invoke Core.Compiler.maybe_get_const_prop_profitable(interp::Core.Compiler.AbstractInterpreter, result::Core.Compiler.MethodCallResult, f::Any,
                                                                 arginfo::Core.Compiler.ArgInfo, si::Core.Compiler.StmtInfo,
                                                                 match::Core.MethodMatch, sv::Core.Compiler.AbsIntState)
end

# Julia's closed-world inference for trimming at `world`, of its queue: the entry's MethodInstance and
# each @ccallable as `svec(rettype, signature)`, the item juliac queues for one
# (juliac-buildscript.jl's jl_add_ccallable_entrypoints), whose specialization the inference compiles
# and whose record it keeps for the verifier. It is typeinf_ext_toplevel's trim entry with its
# NativeInterpreters WasmInterpreters, so the closed world is inferred over
# WasmTarget's overlays, walked by Julia's own Compiler.compile!: the queue, then the queue of calls
# made at the latest world (a finalizer, a ccallable's adapter), aliased as Julia aliases it. Julia
# 1.13 adds external_linkage: false, so every body the queue reaches is inferred and none is taken as
# already compiled into a package image (WasmTarget compiles every body to wasm). A call the optimizer
# left to a bare MethodInstance (`_resolve_invokes!`) is inferred and walked too, until none is left;
# a call of a leaf (`leaves`, WasmInterpreter's) is resolved and never walked.
@quarantine pin"julia/Compiler/src/typeinfer.jl:1534 typeinf_ext_toplevel" "the closed world is inferred by Julia's trim entry over WasmTarget's interpreter; the entry builds a NativeInterpreter" Core.Compiler.compile! function infer_closed_world(queue::Vector{Any}, world::UInt; leaves::Vector{Method} = Method[], trim_patches::Bool = true, codeinfos::Vector{Any} = Any[], queues::Union{Nothing,Base.RefValue{Union{Nothing,Tuple{Core.Compiler.CompilationQueue,Core.Compiler.CompilationQueue}}}} = nothing, answers::Union{Nothing,FlowAnswers} = nothing)::Vector{Any}
    local workqueue::Core.Compiler.CompilationQueue
    local invokelatest_queue::Core.Compiler.CompilationQueue
    if queues !== nothing && queues[] !== nothing
        workqueue, invokelatest_queue = something(queues[])
    else
        local inf_params = Core.Compiler.InferenceParams(; force_enable_inference = true)
        invokelatest_queue = Core.Compiler.CompilationQueue(; interp = WasmInterpreter(Base.get_world_counter(); inf_params, leaves, trim_patches, answers))
        workqueue = Core.Compiler.CompilationQueue(; interp = WasmInterpreter(world; inf_params, leaves, trim_patches, answers))
        queues !== nothing && (queues[] = (workqueue, invokelatest_queue))
    end
    local walked = length(codeinfos)
    foreach(item -> push!(workqueue, item), queue)
    local waiting = copy(queue)
    while !isempty(workqueue)
        @static if VERSION >= v"1.14-"
            # (each body once, whichever queue reaches it)
            local emitted = Core.Compiler.IdSet{Core.CodeInstance}()
            foreach(ci -> ci isa Core.CodeInstance && push!(emitted, ci), codeinfos)
            Core.Compiler.compile!(codeinfos, workqueue; invokelatest_queue, external_linkage = false, emitted)
            Core.Compiler.compile!(codeinfos, invokelatest_queue; invokelatest_queue, external_linkage = false, emitted)
            open_parameter_bodies!(codeinfos, walked + 1, waiting, workqueue, emitted)
        elseif VERSION >= v"1.13-"
            Core.Compiler.compile!(codeinfos, workqueue; invokelatest_queue, external_linkage = false)
            Core.Compiler.compile!(codeinfos, invokelatest_queue; invokelatest_queue, external_linkage = false)
        else
            Core.Compiler.compile!(codeinfos, workqueue; invokelatest_queue)
            Core.Compiler.compile!(codeinfos, invokelatest_queue; invokelatest_queue)
        end
        local from = walked + 1
        walked = length(codeinfos)
        @static VERSION < v"1.14-" || name_globals!(codeinfos, from)
        _type_arguments!(codeinfos, from)
        _open_builtins!(codeinfos, from, workqueue.interp.world, workqueue.interp.trim_patches, workqueue.interp.answers)
        # every call of such a body is now one to resolve by the types that reach it, so none enters it
        for i in length(codeinfos)-1:-1:from
            codeinfos[i] isa Core.CodeInstance && codeinfos[i + 1] isa Core.CodeInfo && called_by_types(Core.Compiler.get_ci_mi(codeinfos[i])) && deleteat!(codeinfos, i:i+1)
        end
        walked = length(codeinfos)
        _resolve_invokes!(codeinfos, from, workqueue)
    end
    return codeinfos
end

# Julia 1.14 compiles no body with a static parameter the call's types leave open, whose value its run time gives the interpreter. Here
# it is compiled as Julia 1.13 compiles it: one that reads the parameter is refused or resolved where it is called (reads_open_parameter)
@static if VERSION >= v"1.14-"
@quarantine pin"julia/Compiler/src/typeinfer.jl:1451 compile!" "the bodies with a static parameter left open, which Julia 1.14's compile! passes over" Core.Compiler.collectinvokes! function open_parameter_bodies!(codeinfos::Vector{Any}, from::Int, waiting::Vector{Any}, workqueue::Core.Compiler.CompilationQueue, emitted::Core.Compiler.IdSet{Core.CodeInstance})::Nothing
    local interp = workqueue.interp
    local later = Any[]
    local i = from
    while true
        while !isempty(waiting)
            local item = pop!(waiting)
            local mi = item isa Core.CodeInstance ? Core.Compiler.get_ci_mi(item) : item
            mi isa Core.MethodInstance && !Core.Compiler.has_valid_abi_sparams(mi) || continue
            local ci = item isa Core.CodeInstance && (Core.Compiler.use_const_api(item) || haskey(interp.codegen, item)) ? item : get(Core.Compiler.code_cache(interp), mi, nothing)
            if Core.Compiler.isinspected(workqueue, mi) && !(ci isa Core.CodeInstance && (Core.Compiler.use_const_api(ci) || haskey(interp.codegen, ci)))
                # (compile! inferred it, and the cache holds another answer of the same body, kept without its code)
                for made in keys(interp.codegen)
                    Core.Compiler.get_ci_mi(made) === mi && (ci = made)
                end
            end
            if !(ci isa Core.CodeInstance) || !Core.Compiler.use_const_api(ci) && !haskey(interp.codegen, ci)
                # compile! infers it, and it is met here again
                Core.Compiler.isinspected(workqueue, mi) || (push!(workqueue, mi); push!(later, mi))
                continue
            end
            ci in emitted && continue
            local src = Core.Compiler.use_const_api(ci) ?
                Core.Compiler.codeinfo_for_const(interp, mi, Core.Compiler.WorldRange(ci.min_world, ci.max_world), ci.edges, ci.rettype_const) : interp.codegen[ci]
            push!(emitted, ci)
            push!(codeinfos, ci, src)
            Core.Compiler.collectinvokes!(workqueue, src, Core.Compiler.sptypes_from_meth_instance(mi); external_linkage = false)
        end
        i <= length(codeinfos) || break
        local body = codeinfos[i]
        i += 1
        body isa Core.CodeInfo || continue
        for st in body.code
            local e = Meta.isexpr(st, :(=)) ? st.args[2] : st
            Meta.isexpr(e, (:invoke, :invoke_modify)) && e.args[1] isa Core.CodeInstance && push!(waiting, e.args[1])
        end
    end
    append!(waiting, later)
    return nothing
end
end

# the field at a position, of a value whose type only run time knows: a method, so each type it may be gets its own body
@quarantine pin"julia/src/codegen.cpp:4064 emit_builtin_call" "a field read by its position from a value of unknown type, which Julia's codegen leaves to its runtime (jl_f_getfield)" Core.getfield function field_at(x::X, ::Val{K})::Any where {X,K}
    return getfield(x, K)
end
@quarantine pin"julia/src/codegen.cpp:4064 emit_builtin_call" "a field read by a position or a name only run time knows, from a value of unknown type" Core.getfield function field_at(x::X, k::Union{Int64,Symbol})::Any where {X}
    return getfield(x, k)
end
@quarantine pin"julia/src/codegen.cpp:4064 emit_builtin_call" "how many fields a value of unknown type has, which Julia's codegen reads from its type as the program runs" Core.nfields function field_count(x::X)::Int where {X}
    return nfields(x)
end
# a type applied to one parameter or to two that only run time knows, by the runtime's own functions of those names
@quarantine pin"julia/src/jltypes.c:1475 jl_apply_type1" "a type of one parameter only run time knows" Core.Any @noinline function type_of_one(@nospecialize(head), @nospecialize(p))::Any
    return ccall(:jl_apply_type1, Any, (Any, Any), head, p)
end
@quarantine pin"julia/src/jltypes.c:1480 jl_apply_type2" "a type of two parameters, one of which only run time knows" Core.Any @noinline function type_of_two(@nospecialize(head), @nospecialize(p), @nospecialize(q))::Any
    return ccall(:jl_apply_type2, Any, (Any, Any, Any), head, p, q)
end
# `x.name` of a value whose type only run time knows: the name is kept in the call's types, which hold a Symbol's type alone, so the
# call answers that one property of each type and not any property of any
@quarantine pin"julia/base/Base_compiler.jl:54 getproperty" "x.f is getproperty(x, :f), of a value of unknown type" Base.getproperty function property_at(x::X, ::Val{K})::Any where {X,K}
    return Base.getproperty(x, K)
end
# (of a module it is a global of that name, whose value no type of the program says where the module is one only run time knows: nothing
# is answered, and the program ends there, saying so)
@quarantine pin"julia/base/Base_compiler.jl:47 getproperty" "a global read by a module only run time knows ends the program" Base.C_NULL function property_at(::Module, ::Val{K})::Union{} where {K}
    ccall(:jl_no_exc_handler, Union{}, (Any, Ptr{Cvoid}), "WasmTarget: a global read from a module that only run time knows", C_NULL)
end
# A load and a store through a pointer to values of T. What the pointer is into is known only as the program runs, so each tests
# every kind of memory the program has, and is one function of the module for each T, called wherever Julia's own code has the load
@quarantine pin"julia/src/intrinsics.cpp:742 emit_pointerref" "a load through a pointer, once for each type loaded" Core.Intrinsics.pointerref @noinline function load_element(p::Ptr{T}, i::Int)::T where {T}
    return Core.Intrinsics.pointerref(p, i, 1)
end
@quarantine pin"julia/src/intrinsics.cpp:817 emit_pointerset" "a store through a pointer, once for each type stored" Core.Intrinsics.pointerset @noinline function store_element(p::Ptr{T}, x::T, i::Int)::Ptr{T} where {T}
    return Core.Intrinsics.pointerset(p, x, i, 1)
end
@quarantine pin"julia/src/intrinsics.cpp:742 emit_pointerref" "whether an access is one of a known plain type at an Int index" Base.isbitstype accessed_by_call(@nospecialize(P), @nospecialize(I))::Bool =
    P isa DataType && P <: Ptr && isconcretetype(P) && isbitstype(P.parameters[1]) && sizeof(P.parameters[1]) > 0 && I === Int
# An intrinsic of a number that is one of several types, as in `leading_zeros(x)` of an `x` of unknown type, whose one method takes any
# integer of Base's: called by the number's type, once for each. Julia's own finds the type as it runs (runtime_intrinsics.c)
@quarantine pin"julia/src/runtime_intrinsics.c:967 jl_iintrinsic_1" "an intrinsic of one number, by the type it has as it runs" Core.IntrinsicFunction @noinline function intrinsic_of(::Val{F}, x::X)::X where {F,X}
    return (F::Core.IntrinsicFunction)(x)
end
@quarantine pin"julia/src/runtime_intrinsics.c:967 jl_iintrinsic_1" "an intrinsic's operand of several number types" Base.uniontypes one_of_numbers(@nospecialize(T))::Bool =
    T isa Union && all(S -> S isa DataType && isprimitivetype(S), Base.uniontypes(T))
# `x.f = v` where the type of `x` or of `v` is one only run time knows: the call by the property's name, which the program writes and a
# call resolved by its operands' types alone would lose
@quarantine pin"julia/base/Base_compiler.jl:55 setproperty!" "x.f = v is setproperty!(x, :f, v), of a value of unknown type" Base.setproperty! function set_property_at(x::X, ::Val{K}, v::V)::Any where {X,K,V}
    return Base.setproperty!(x, K, v)
end

@quarantine pin"julia/base/Base_compiler.jl:54 getproperty" "whether what inference knows of a property's name is the name" Core.Const names_property(@nospecialize(name))::Bool = name isa Core.Const && name.val isa Symbol
# whether a value of static type `T` names a field to getfield
@quarantine pin"julia/src/codegen.cpp:4064 emit_builtin_call" "whether a value's static type is that of a field's position or its name" Core.Symbol names_field(@nospecialize(T))::Bool = T === Int64 || T === Symbol

# The builtins that read and write a field or an element as one step (`@atomicswap`, `@atomicreplace`, `@atomiconce`, an
# unresolved `@atomic x.f op= v`), Julia's runtime functions written in Julia. A module runs one thread, and a task
# switches only where it calls the scheduler, so nothing comes between the read and the write and each is a plain one
# (atomic_access_plain, src/julia/nir.jl). The field and the memory orders are constants of the call, so every check
# below is decided when it is compiled, in the order Julia's codegen makes them (emit_f_opfield, emit_f_opmemory)

# an order's rank in jl_memory_order, -1 where it is no order of such an access
@quarantine pin"julia/src/builtins.c:967 jl_get_atomic_order" "the ordering of Julia's memory orders, which a failure order must not exceed" Core.Symbol function atomic_rank(order::Symbol, loading::Bool, storing::Bool)::Int
    order === :not_atomic && return 0
    order === :unordered && (loading ⊻ storing) && return 1
    order === :monotonic && (loading || storing) && return 2
    order === :acquire && loading && return 4
    order === :release && storing && return 5
    order === :acquire_release && loading && storing && return 6
    return order === :sequentially_consistent ? 7 : -1
end

@quarantine pin"julia/src/rtutils.c:181 jl_atomic_error" "an access whose memory order does not fit raises Julia's error" Core.ConcurrencyViolationError function check_exchange_orders(name::Symbol, what::Symbol, atomic::Bool, order::Symbol, fail::Union{Symbol,Nothing})::Nothing
    local o = atomic_rank(order, true, true)
    (o == 0) == atomic && throw(ConcurrencyViolationError(atomic ? "$name: atomic $what cannot be written non-atomically" : "$name: non-atomic $what cannot be written atomically"))
    fail === nothing || (atomic_rank(fail, true, false) == 0) == atomic &&
        throw(ConcurrencyViolationError(atomic ? "$name: atomic $what cannot be accessed non-atomically" : "$name: non-atomic $what cannot be accessed atomically"))
    return nothing
end

@quarantine pin"julia/src/builtins.c:986 jl_get_atomic_order_checked" "an order that is none of an access's, or a failure order past the success order, is refused first" Core.ConcurrencyViolationError function check_exchange_valid(order::Symbol, fail::Union{Symbol,Nothing})::Nothing
    local o = atomic_rank(order, true, true)
    local p = fail === nothing ? min(o, 0) : atomic_rank(fail, true, false)
    o < 0 || p < 0 || p > o ? throw(ConcurrencyViolationError("invalid atomic ordering")) : nothing
end

# the checks of a field's exchange: `v` the value to be stored, or nothing given where the operation makes it
@quarantine pin"julia/src/builtins.c:994 get_checked_fieldindex" "the field an exchange writes: one its type has, mutable and of the value's type" Base.fieldindex function check_exchange_field(name::Symbol, x::X, ::Val{F}, ::Val{O}, ::Val{P}, v::Union{Some,Nothing})::Nothing where {X,F,O,P}
    check_exchange_valid(O, P)
    local k = F isa Symbol ? Base.fieldindex(X, F, false) : F
    if !(1 <= k <= fieldcount(X))
        ismutabletype(X) || error("$name: immutable struct of type $(nameof(X)) cannot be changed")
        getfield(x, F)
    end
    v === nothing || something(v) isa fieldtype(X, k) || throw(TypeError(name, "", fieldtype(X, k), something(v)))
    check_exchange_orders(name, :field, Base.isfieldatomic(X, k), O, P)
    ismutabletype(X) || error("$name: immutable struct of type $(nameof(X)) cannot be changed")
    Base.isconst(X, k) && error("$name: const field .$(fieldname(X, k)) of type $(nameof(X)) cannot be changed")
    return nothing
end

@quarantine pin"julia/src/datatype.c:1864 set_nth_field" "the plain write an exchange ends with, in the order its field takes" Core.setfield! function store_field(x::X, ::Val{F}, v)::Nothing where {X,F}
    Base.isfieldatomic(X, F) ? setfield!(x, F, v, :sequentially_consistent) : setfield!(x, F, v)
    return nothing
end
@quarantine pin"julia/src/datatype.c:1808 jl_get_nth_field" "the plain read an exchange starts with, in the order its field takes" Core.getfield function load_field(x::X, ::Val{F})::Any where {X,F}
    return Base.isfieldatomic(X, F) ? getfield(x, F, :sequentially_consistent) : getfield(x, F)
end

@quarantine pin"julia/src/builtins.c:1081 jl_f_swapfield" "a field's exchange, its value written and the one before it returned" Core.UndefRefError function swap_field(x::X, f::Val{F}, v, o::Val{O})::Any where {X,F,O}
    check_exchange_field(:swapfield!, x, f, o, Val(nothing), Some(v))
    if !isdefined(x, F)
        store_field(x, f, v)
        throw(UndefRefError())
    end
    local old = load_field(x, f)
    store_field(x, f, v)
    return old
end

@eval begin
@quarantine pin"julia/src/builtins.c:1119 jl_f_replacefield" "a field written where it holds what was expected, and what it held" Core.NamedTuple function replace_field(x::X, f::Val{F}, expected, v, o::Val{O}, p::Val{P})::Any where {X,F,O,P}
    check_exchange_field(:replacefield!, x, f, o, p, Some(v))
    local old = load_field(x, f)
    local success = old === expected
    success && store_field(x, f, v)
    return $(Expr(:new, :(NamedTuple{(:old, :success),Tuple{fieldtype(X, F),Bool}}), :old, :success))
end
end

@quarantine pin"julia/src/builtins.c:1149 jl_f_setfieldonce" "a field written where it holds nothing yet" Core.isdefined function set_field_once(x::X, f::Val{F}, v, o::Val{O}, p::Val{P})::Bool where {X,F,O,P}
    check_exchange_field(:setfieldonce!, x, f, o, p, Some(v))
    isdefined(x, F) && return false
    store_field(x, f, v)
    return true
end

# the operation may itself write the field, or yield to a task that does; it then runs again on what the field holds
@quarantine pin"julia/src/builtins.c:1100 jl_f_modifyfield" "a field rewritten by an operation on what it holds, both values returned" Core.Pair function modify_field(x::X, f::Val{F}, op, v, o::Val{O})::Any where {X,F,O}
    local T = fieldtype(X, F)
    check_exchange_field(:modifyfield!, x, f, o, Val(nothing), nothing)
    while true
        local old = load_field(x, f)
        local new = op(old, v)
        check_exchange_field(:modifyfield!, x, f, o, Val(nothing), Some(new))
        if load_field(x, f) === old
            store_field(x, f, new)
            return Pair{T,T}(old, new)
        end
    end
end

# the same of an element, through its reference
# A read of a field given a memory order (`@atomic x.f`). One that fits the field is a plain read
@quarantine pin"julia/src/builtins.c:1023 jl_f_getfield" "whether a read's memory order is one of a load's, and one the field takes" Core.ConcurrencyViolationError function check_read_order(atomic::Bool, order::Symbol)::Nothing
    atomic == (order !== :not_atomic) ||
        throw(ConcurrencyViolationError(atomic ? "getfield: atomic field cannot be accessed non-atomically" : "getfield: non-atomic field cannot be accessed atomically"))
    return nothing
end
@quarantine pin"julia/src/builtins.c:1023 jl_f_getfield" "a read of a field in a memory order, the field or the order one only run time knows" Core.getfield function ordered_field(x::X, f::Union{Int64,Symbol}, order::Symbol)::Any where {X}
    atomic_rank(order, true, false) < 0 && throw(ConcurrencyViolationError("invalid atomic ordering"))
    if !(x isa Module)
        # (no field of that name or at that place: the read itself says so)
        local names, atomics = ntuple(i -> fieldname(X, i), Val(fieldcount(X))), ntuple(i -> Base.isfieldatomic(X, i), Val(fieldcount(X)))
        for i in 1:fieldcount(X)
            (f isa Symbol ? names[i] === f : i == f) && check_read_order(atomics[i], order)
        end
    end
    return getfield(x, f)
end
@quarantine pin"julia/src/builtins.c:1023 jl_f_getfield" "a read of a field the program names in a memory order it names" Core.getfield function ordered_field(x::X, ::Val{F}, ::Val{O})::Any where {X,F,O}
    atomic_rank(O, true, false) < 0 && throw(ConcurrencyViolationError("invalid atomic ordering"))
    if !(x isa Module)
        local k = F isa Symbol ? Base.fieldindex(X, F, false) : F
        1 <= k <= fieldcount(X) && check_read_order(Base.isfieldatomic(X, k), O)
    end
    return getfield(x, F)
end
@quarantine pin"julia/src/builtins.c:1023 jl_f_getfield" "a read whose order, or whose field's name, may be of a type that is none: each argument is checked as the builtin checks it" Core.TypeError function checked_field(x, f, order, check...)::Any
    if check === () && order isa Bool
        f isa Union{Int64,Symbol} || throw(TypeError(:getfield, "", Union{Int64,Symbol}, f))
        return getfield(x, f)
    end
    order isa Symbol || throw(TypeError(:getfield, "", Symbol, order))
    check === () || check[1] isa Bool || throw(TypeError(:getfield, "", Bool, check[1]))
    atomic_rank(order, true, false) < 0 && throw(ConcurrencyViolationError("invalid atomic ordering"))
    f isa Union{Int64,Symbol} || throw(TypeError(:getfield, "", Union{Int64,Symbol}, f))
    return ordered_field(x, f, order)
end
# the call for a read given an order, or a read and whether it is checked: nothing where the order is one its field takes
@quarantine pin"julia/src/codegen.cpp:4064 emit_builtin_call" "a read's memory order, checked when the program is compiled where the program says it all" Core.Const function ordered_read(args::Vector{Any}, value::Function)::Union{Expr,Nothing}
    local owner, f, order = Core.Compiler.widenconst(value(args[1])), value(args[2]), value(args[3])
    length(args) == 3 && Core.Compiler.widenconst(order) === Bool && return nothing
    local named = f isa Core.Const ? f.val isa Union{Int64,Symbol} : names_field(Core.Compiler.widenconst(f))
    named && Core.Compiler.widenconst(order) === Symbol && (length(args) == 3 || Core.Compiler.widenconst(value(args[4])) === Bool) || return Expr(:call, checked_field, args...)
    f isa Core.Const && order isa Core.Const || return Expr(:call, ordered_field, args[1:3]...)
    if owner isa DataType && isconcretetype(owner) && f.val isa Union{Int,Symbol}
        local k = f.val isa Symbol && owner !== Module ? Base.fieldindex(owner, f.val, false) : f.val
        atomic_rank(order.val, true, false) >= 0 && (owner === Module || k isa Int && 1 <= k <= fieldcount(owner) && Base.isfieldatomic(owner, k) == (order.val !== :not_atomic)) && return length(args) == 3 ? nothing : Expr(:call, GlobalRef(Core, :getfield), args[1:2]...)
    end
    return Expr(:call, ordered_field, args[1], Val(f.val), Val(order.val))
end

@quarantine pin"julia/src/codegen.cpp:3876 emit_f_opmemory" "the checks of an element's exchange: its memory's kind and its element type" Core.GenericMemoryRef function check_exchange_element(name::Symbol, ::GenericMemoryRef{K,T}, ::Val{O}, ::Val{P}, v::Union{Some,Nothing})::Nothing where {K,T,O,P}
    check_exchange_valid(O, P)
    check_exchange_orders(name, :memory, K === :atomic, O, P)
    v === nothing || something(v) isa T || throw(TypeError(name, "", T, something(v)))
    return nothing
end

@quarantine pin"julia/src/builtins.c:1858 jl_f_memoryrefswap" "an element's exchange, its value written and the one before it returned" Core.memoryrefset! function swap_element(r::GenericMemoryRef{K,T}, v, o::Val{O})::Any where {K,T,O}
    check_exchange_element(:memoryrefswap!, r, o, Val(nothing), Some(v))
    local plain = K === :atomic ? :sequentially_consistent : :not_atomic
    if !Core.memoryref_isassigned(r, plain, true)
        Core.memoryrefset!(r, v, plain, true)
        throw(UndefRefError())
    end
    local old = Core.memoryrefget(r, plain, true)
    Core.memoryrefset!(r, v, plain, true)
    return old
end

@eval begin
@quarantine pin"julia/src/builtins.c:1908 jl_f_memoryrefreplace" "an element written where it holds what was expected, and what it held" Core.memoryrefset! function replace_element(r::GenericMemoryRef{K,T}, expected, v, o::Val{O}, p::Val{P})::Any where {K,T,O,P}
    check_exchange_element(:memoryrefreplace!, r, o, p, Some(v))
    local plain = K === :atomic ? :sequentially_consistent : :not_atomic
    local old = Core.memoryrefget(r, plain, true)
    local success = old === expected
    success && Core.memoryrefset!(r, v, plain, true)
    return $(Expr(:new, :(NamedTuple{(:old, :success),Tuple{T,Bool}}), :old, :success))
end
end

@quarantine pin"julia/src/builtins.c:1942 jl_f_memoryrefsetonce" "an element written where it holds nothing yet" Core.memoryref_isassigned function set_element_once(r::GenericMemoryRef{K,T}, v, o::Val{O}, p::Val{P})::Bool where {K,T,O,P}
    check_exchange_element(:memoryrefsetonce!, r, o, p, Some(v))
    local plain = K === :atomic ? :sequentially_consistent : :not_atomic
    Core.memoryref_isassigned(r, plain, true) && return false
    Core.memoryrefset!(r, v, plain, true)
    return true
end

@quarantine pin"julia/src/builtins.c:1883 jl_f_memoryrefmodify" "an element rewritten by an operation on what it holds, both values returned" Core.memoryrefget function modify_element(r::GenericMemoryRef{K,T}, op, v, o::Val{O})::Any where {K,T,O}
    local plain = K === :atomic ? :sequentially_consistent : :not_atomic
    check_exchange_element(:memoryrefmodify!, r, o, Val(nothing), nothing)
    while true
        local old = Core.memoryrefget(r, plain, true)
        local new = op(old, v)
        check_exchange_element(:memoryrefmodify!, r, o, Val(nothing), Some(new))
        if Core.memoryrefget(r, plain, true) === old
            Core.memoryrefset!(r, new, plain, true)
            return Pair{T,T}(old, new)
        end
    end
end

# whether a field's modify is the code generator's own (visit_instance_set of a NirInvokeModify): a primitive one of a mutable
# type, by an operation that carries no data and returns the field's type, in an order the field can have. Any other is its port's
@quarantine pin"julia/src/codegen.cpp:3728 emit_f_opfield" "the modifies of a field emitted in place, the others the calls of their port" Core.modifyfield! function stored_in_place(e::Expr, value::Function)::Bool
    length(e.args) == 7 && Core.Compiler.singleton_type(value(e.args[2])) === Core.modifyfield! || return false
    local X, name, order = Core.Compiler.widenconst(value(e.args[3])), value(e.args[4]), value(e.args[7])
    X isa DataType && isconcretetype(X) && ismutabletype(X) && name isa Core.Const && name.val isa Union{Symbol,Int} && order isa Core.Const && order.val isa Symbol || return false
    local k = name.val isa Symbol ? Base.fieldindex(X, name.val, false) : name.val
    1 <= k <= fieldcount(X) && !Base.isconst(X, k) && isprimitivetype(fieldtype(X, k)) || return false
    local rank = atomic_rank(order.val, true, true)
    rank >= 0 && (rank == 0) != Base.isfieldatomic(X, k) || return false
    Base.issingletontype(Core.Compiler.widenconst(value(e.args[5]))) && e.args[1] isa Core.CodeInstance || return false
    return Core.Compiler.widenconst(e.args[1].rettype) <: fieldtype(X, k) && sizeof(fieldtype(X, k)) <= 8
end

# an exchange's call of its port: the field and the memory orders, constants of the call, as the port's Vals, an order
# not given not_atomic and a failure order not given none; nothing where only run time knows one. The call of a
# port whose arguments' types are all known is that specialization's; any other is resolved by type flow
@quarantine pin"julia/src/codegen.cpp:3728 emit_f_opfield" "an exchange of a field or an element is the call of its port" Base.isdispatchtuple function exchange_call(@nospecialize(f), args::Vector{Any}, value::Function, world::UInt)::Union{Expr,Nothing}
    local n = length(args)
    local constant(i::Int, default::Symbol) = i > n ? Val(default) : (c = value(args[i]); c isa Core.Const && (c.val isa Symbol || c.val isa Int) ? Val(c.val) : nothing)
    local order(i::Int) = constant(i, :not_atomic)
    local fail(i::Int) = i > n ? Val(nothing) : order(i)
    local call = if f === Core.swapfield!
        Any[swap_field, args[1], constant(2, :_), args[3], order(4)]
    elseif f === Core.replacefield!
        Any[replace_field, args[1], constant(2, :_), args[3], args[4], order(5), fail(6)]
    elseif f === Core.setfieldonce!
        Any[set_field_once, args[1], constant(2, :_), args[3], order(4), fail(5)]
    elseif f === Core.modifyfield!
        Any[modify_field, args[1], constant(2, :_), args[3], args[4], order(5)]
    elseif f === Core.memoryrefswap!
        Any[swap_element, args[1], args[2], order(3)]
    elseif f === Core.memoryrefreplace!
        Any[replace_element, args[1], args[2], args[3], order(4), fail(5)]
    elseif f === Core.memoryrefsetonce!
        Any[set_element_once, args[1], args[2], order(3), fail(4)]
    else
        Any[modify_element, args[1], args[2], args[3], order(4)]
    end
    any(isnothing, call) && return nothing
    local sig = Tuple{Any[a isa Union{Val,Function} ? typeof(a) : Core.Compiler.widenconst(value(a)) for a in call]...}
    Base.isdispatchtuple(sig) || return Expr(:call, call...)
    return Expr(:invoke, Core.Compiler.specialize_method(Base._which(sig; world = world)), call...)
end
@quarantine pin"julia/src/builtins.c:2493 jl_init_primitives" "the builtins that exchange a field or an element, and how many arguments each takes at least" Core.swapfield! const EXCHANGES = Core.Tuple((
    Core.swapfield! => 3, Core.replacefield! => 4, Core.setfieldonce! => 3, Core.modifyfield! => 4,
    Core.memoryrefswap! => 4, Core.memoryrefreplace! => 6, Core.memoryrefsetonce! => 5, Core.memoryrefmodify! => 5))

include("apply_iterate.jl")

# A type's names. A module holds no TypeName, and `nameof(T)` or `typeof(f).name.singletonname` of a type only run time
# knows is a read of one name through it: the name is the type's text in that mode (src/julia/runtime/jltypes.jl jl_type_text)
@quarantine pin"julia/base/runtime_internals.jl:21 parentmodule" "the package, whose runtime functions are defined after this module" Base.parentmodule const PACKAGE = parentmodule(parentmodule(@__MODULE__))
@quarantine pin"julia/base/runtime_internals.jl:386 nameof" "a type's name read from the table of the types' texts, a module holding no TypeName" Base.Symbol @noinline function type_symbol(@nospecialize(t::Type), ::Val{M})::Symbol where {M}
    return Symbol(PACKAGE.jl_type_text(t::DataType, M))
end
@quarantine pin"julia/base/Base_compiler.jl:54 getproperty" "x.f is getproperty(x, :f), a type's or a TypeName's its getfield, the call where inference left x open" Base.getproperty reads_property(@nospecialize(f))::Bool =
    f === Core.getfield || f === Base.getproperty
# the other facts of a TypeName, each its port (src/julia/runtime/jltypes.jl) and its type
@quarantine pin"julia/src/julia.h:547 jl_typename_t" "the fields of a TypeName a program reads of a type only run time knows" Core.SimpleVector function typename_read(@nospecialize(field))::Union{Tuple{Function,Type},Nothing}
    field === :flags && return (PACKAGE.jl_typename_flags, UInt8)
    field === :n_uninitialized && return (PACKAGE.jl_typename_n_uninitialized, Int32)
    field === :names && return (PACKAGE.jl_typename_names, Core.SimpleVector)
    return field === :module ? (PACKAGE.jl_typename_module, Module) : nothing
end
# the type, one only run time knows, that the TypeName `arg` was read of; nothing where it is anything else
@quarantine pin"julia/src/julia.h:547 jl_typename_t" "the type a TypeName was read of" Core.PiNode function type_of_name(@nospecialize(arg), value::Function, made::Function)::Union{Some{Any},Nothing}
    local from = made(arg)
    # inference names a TypeName by a check of the field's value, where it left the type itself open
    from isa Core.PiNode && from.typ === Core.TypeName && (from = made(from.val))
    Meta.isexpr(from, :call) && length(from.args) >= 3 && reads_property(Core.Compiler.singleton_type(value(from.args[1]))) || return nothing
    local key, t = value(from.args[3]), value(from.args[2])
    key isa Core.Const && key.val === :name && !(t isa Core.Const) && Core.Compiler.widenconst(t) <: Type || return nothing
    return Some{Any}(from.args[2])
end

@quarantine pin"julia/base/runtime_internals.jl:386 nameof" "a read through the TypeName of a type only run time knows, and that type" Core.Compiler.specialize_method function type_name_call(args::Vector{Any}, value::Function, made::Function, world::UInt)::Union{Pair{Expr,Type},Nothing}
    local field = value(args[2])
    field isa Core.Const && (field.val === :name || field.val === :singletonname || typename_read(field.val) !== nothing) || return nothing
    local from = type_of_name(args[1], value, made)
    from === nothing && return nothing
    local t = something(from)
    local fact = typename_read(field.val)
    if fact !== nothing
        local read, T = fact
        # a type's own field is read only where it is a DataType, the one kind with a name
        Core.Compiler.widenconst(value(t)) <: DataType || return nothing
        return Expr(:invoke, Core.Compiler.specialize_method(Base._which(Tuple{typeof(read),DataType}; world = world)), read, t) => T
    end
    local mode = Val(field.val === :name ? 3 : 4)
    return Expr(:invoke, Core.Compiler.specialize_method(Base._which(Tuple{typeof(type_symbol),Type,typeof(mode)}; world = world)), type_symbol, t, mode) => Symbol
end

# Julia's functions of types alone: `typejoin` and those over it, and whether an array's elements show their type
# (base/arrayshow.jl:556 typeinfo_implicit), each a constant for each types it is given. Julia marks
# their arguments `@nospecialize` and runs one body over the types as the program runs, a walk of its type system; in a closed program
# each is a run-time call like another, resolved for each types that reach it, its body for them the constant. So is a question a package's
# extension asks of types alone (`@consistent_overlay` with `:foldable`: whether a type has a method), which only the session can answer
@quarantine pin"julia/base/promotion.jl:24 typejoin" "Julia's joins of types, pure functions of them" Base.typejoin joins_types(m::Method)::Bool =
    m.module === Base && m.name in (nameof(Base.typejoin), nameof(Base.promote_typejoin), nameof(Base.typesplit), nameof(Base.typeinfo_implicit)) ||
    isdefined(m, :external_mt) && m.external_mt === EXT_METHOD_TABLE && m.nargs > 1 && Core.Compiler.decode_effects_override(m.purity).consistent &&
        all(Base.isType, (Base.unwrap_unionall(m.sig)::DataType).parameters[2:end])

# whether a call of `m` has its answer only from the types of its arguments, and `S`, its signature, does not give them: the
# interpreter's body for it stands in until type flow has found them (InferenceState, src/julia/apply_iterate.jl), and answers nothing
@quarantine pin"julia/Compiler/src/verifytrim.jl:169 verify_codeinstance!" "a call with no body to run, which the trim verifier names an unresolved call" Core.Method stands_in(m::Method, S::Type)::Bool =
    !known_signature(S) && (joins_types(m) || any(f -> m === only(methods(f)), (method_count, function_text))) ||
    !known_signature(S) && m === only(methods(static_parameter)) && settled_parameter(S.parameters) === nothing

# whether a body is one Julia shares among all the types it is given, whose every call is resolved here for each type that reaches it:
# a function of types alone, or `similar(array, S)`, which makes an array of a type worked out as the program runs. A closed
# program's arrays are each of a type it knows
@quarantine pin"julia/base/array.jl:372 similar" "a body Julia shares among the types it is given, called for each of them" Base.similar function called_by_types(mi::Core.MethodInstance)::Bool
    mi.def isa Method && !known_signature(mi.specTypes) || return false
    return joins_types(mi.def) || mi.def.module === Base && mi.def.name === nameof(similar) &&
        any(T -> T === Type || T === supertype(DataType) || T === DataType, (Base.unwrap_unionall(mi.specTypes)::DataType).parameters)
end

# `a.name === b.name`, whether two types are of one name, where only run time knows either: the types' own test, or a
# table of the types of the one name the program names
@quarantine pin"julia/src/julia.h:547 jl_typename_t" "two types are of one name where their TypeNames are one" Core.TypeName function same_name_call(args::Vector{Any}, value::Function, made::Function, world::UInt)::Union{Pair{Expr,Type},Nothing}
    local from = map(a -> Core.Compiler.widenconst(value(a)) === Core.TypeName ? type_of_name(a, value, made) : nothing, args)
    all(isnothing, from) && return nothing
    if !any(isnothing, from)
        local a, b = map(something, from)
        all(x -> Core.Compiler.widenconst(value(x)) <: DataType, (a, b)) || return nothing
        return Expr(:invoke, Core.Compiler.specialize_method(Base._which(Tuple{typeof(PACKAGE.jl_datatype_same_name),DataType,DataType}; world = world)), PACKAGE.jl_datatype_same_name, a, b) => Bool
    end
    local k = findfirst(!isnothing, from)::Int
    local t, name = something(from[k]), value(args[3 - k])
    name isa Core.Const && Core.Compiler.widenconst(value(t)) <: DataType || return nothing
    return Expr(:invoke, Core.Compiler.specialize_method(Base._which(Tuple{typeof(PACKAGE.jl_typename_is),DataType,Core.TypeName}; world = world)), PACKAGE.jl_typename_is, t, name.val) => Bool
end

# the statements that read a TypeName and nothing but it, from `id` on: its checks, none of whose values is read; nothing
# where some other statement reads it
@quarantine pin"julia/Compiler/src/ssair/ir.jl:643 userefs" "the statements that use a value" Core.Compiler.userefs function record_reads(code::Vector{Any}, id::Int)::Union{Nothing,Vector{Int}}
    local out = Int[id]
    for (pc, st) in enumerate(code)
        any(use -> use[] === Core.SSAValue(id), Core.Compiler.userefs(st)) || continue
        local check = Meta.isexpr(st, :call) && length(st.args) == 3 && st.args[1] isa GlobalRef && st.args[1].name === :typeassert
        local read = st isa Core.PiNode || check ? record_reads(code, pc) : nothing
        read === nothing && return nothing
        append!(out, read)
    end
    return out
end

# Whether a type made as the program runs is the type of `x` itself: a field's, of a struct whose parameter the statement filled in with
# `typeof(x)`, as the constructor of a wrapper does (`new{typeof(f)}(f)`), which lowering has test for its type and convert to it. The
# test is true, so the convert, run where it is not, is never reached; by its operands' types alone it would be a call of each type with each other
@quarantine pin"julia/base/Base_compiler.jl:133 convert" "a value converted to its own type is itself, which the statements that made the type show" Core.fieldtype function to_own_type(@nospecialize(T), @nospecialize(x), value::Function, made::Function)::Bool
    local calls(@nospecialize(st), f::Core.Builtin, n::Int) = Meta.isexpr(st, :call) && length(st.args) == n && Core.Compiler.singleton_type(value(st.args[1])) === f
    local field = made(T)
    calls(field, Core.fieldtype, 3) || return false
    local at, applied = value(field.args[3]), made(field.args[2])
    at isa Core.Const && at.val isa Int && Meta.isexpr(applied, :call) && length(applied.args) >= 3 || return false
    local whole = value(applied.args[2])
    whole isa Core.Const && whole.val isa UnionAll || return false
    # the parameters in the order they are given in, an alias's own (`const Pair2{B,A} = Pair{A,B}`)
    local parts, order = whole.val, Any[]
    while parts isa UnionAll
        push!(order, parts.var)
        parts = parts.body
    end
    # (a type of no definite number of fields shows nothing here)
    parts isa DataType && !(parts <: Union{Tuple,NamedTuple}) && !isabstracttype(parts) && calls(applied, Core.apply_type, 2 + length(order)) && at.val in 1:fieldcount(parts) || return false
    local k = findfirst(P -> P === fieldtype(parts, at.val), order)
    k === nothing && return false
    local given = made(applied.args[2 + k])
    return calls(given, Core.typeof, 2) && given.args[2] == x
end

# Julia 1.14's optimizer writes a global a body names as the binding's partition it found (Compiler/src/optimize.jl reformulate_globals_pass!): the
# partition itself where its value is read or stored, and `getglobal_partition(name, partition, order)` and the like for the other uses. The world
# is one here, so each says what the name says, and a body is read with the names, as every Julia before writes it
@static if VERSION >= v"1.14-"
@quarantine pin"julia/src/codegen.cpp:3247 emit_globalref" "the builtins of a binding's partition, each with that of its name" Core.setglobal! const PARTITION_BUILTINS = Core.Tuple((
    Core.isdefinedglobal_partition => Core.isdefinedglobal, Core.setglobal_partition => Core.setglobal!, Core.swapglobal_partition => Core.swapglobal!,
    Core.replaceglobal_partition => Core.replaceglobal!, Core.modifyglobal_partition => Core.modifyglobal!, Core.setglobalonce_partition => Core.setglobalonce!))
@quarantine pin"julia/src/codegen.cpp:3247 emit_globalref" "a use of a binding's partition as that of its name" Core.BindingPartition function with_names(@nospecialize(x))::Any
    x isa Core.BindingPartition && return Base.partition_owner(x).globalref
    x isa Core.ReturnNode && return isdefined(x, :val) ? Core.ReturnNode(with_names(x.val)) : x
    x isa Core.PiNode && return Core.PiNode(with_names(x.val), x.typ)
    x isa Core.GotoIfNot && return Core.GotoIfNot(with_names(x.cond), x.dest)
    x isa Core.UpsilonNode && return isdefined(x, :val) ? Core.UpsilonNode(with_names(x.val)) : x
    if x isa Core.PhiNode || x isa Core.PhiCNode
        local held = Vector{Any}(undef, length(x.values))
        for i in eachindex(held)
            isassigned(x.values, i) && (held[i] = with_names(x.values[i]))
        end
        return x isa Core.PhiNode ? Core.PhiNode(x.edges, held) : Core.PhiCNode(held)
    end
    x isa Expr || return x
    local args = Any[with_names(a) for a in x.args]
    local at = x.head === :call ? 1 : x.head === :invoke_modify ? 2 : 0
    local f = at > 0 && length(args) >= at && args[at] isa GlobalRef && (args[at]::GlobalRef).mod === Core ? (args[at]::GlobalRef).name : :_
    f === :depwarn_binding && return nothing
    # a store to a global, which was a call of the builtin
    if x.head === :(=) && args[1] isa GlobalRef
        local ref = args[1]::GlobalRef
        return Expr(:call, GlobalRef(Core, :setglobal!), QuoteNode(ref.mod), QuoteNode(ref.name), args[2])
    end
    # the calling convention, written with the method that makes the call, which is no value of the program's
    if x.head === :foreigncall && args[5] isa QuoteNode && (args[5]::QuoteNode).value isa Core.SimpleVector
        args[5] = QuoteNode((args[5]::QuoteNode).value[3])
    end
    # the address of a C function or variable, a statement of its own where it was the intrinsic's call
    if x.head === :foreignglobal
        local name = args[1]
        if Meta.isexpr(name, :tuple, 1)
            name = only(name.args)
        elseif Meta.isexpr(name, :tuple, 2)
            local held = name.args[2]
            # (one of a variable is known when the call is made: a variable's value now is no answer)
            local lib = held isa GlobalRef && !isconst(held.mod, held.name) ? nothing : named_library(held)
            # (a library computed as the program runs stays the call it is, refused where it stands)
            lib === nothing || (name = QuoteNode((something(named_library(name.args[1])), lib isa Symbol ? String(lib) : lib)))
        end
        return Expr(:call, GlobalRef(Core.Intrinsics, :cglobal), name)
    end
    if f === :getglobal_partition
        local ref = args[2].value::GlobalRef
        return Expr(:call, GlobalRef(Core, :getglobal), QuoteNode(ref.mod), QuoteNode(ref.name), args[4:end]...)
    end
    for (part, named) in PARTITION_BUILTINS
        f === nameof(part) || continue
        local ref = Base.partition_owner(args[at + 1].value::Core.BindingPartition).globalref
        # (whether a name is defined is asked through its imports, as the partition was found)
        return Expr(x.head, args[1:at-1]..., GlobalRef(Core, nameof(named)), QuoteNode(ref.mod), QuoteNode(ref.name), (named === Core.isdefinedglobal ? (true,) : ())..., args[at+2:end]...)
    end
    return Expr(x.head, args...)
end
# Julia 1.14's optimizer may go on naming a value, of a wide type, where its `typeassert` has said the narrow one, and its code generator then
# reads the bits of an operand unasked. The assertion answers the value itself: what runs after it names its answer, whose type is the narrow one
@quarantine pin"julia/src/codegen.cpp:3247 emit_globalref" "the bodies read with the names of their globals" Core.typeassert function name_asserted!(src::Core.CodeInfo)::Nothing
    local types = src.ssavaluetypes::Vector{Any}
    local wide(@nospecialize(x)) = Core.Compiler.widenconst(types[(x::Core.SSAValue).id])
    local asserted = Int[pc for (pc, e) in enumerate(src.code) if Meta.isexpr(e, :call, 3) && e.args[1] in (Core.typeassert, GlobalRef(Core, :typeassert)) &&
        e.args[2] isa Core.SSAValue && !(wide(e.args[2]) <: wide(Core.SSAValue(pc)))]
    isempty(asserted) && return nothing
    local cfg = Core.Compiler.compute_basic_blocks(src.code)
    local tree = Core.Compiler.construct_domtree(cfg.blocks)
    local block(pc::Int) = Core.Compiler.block_for_inst(cfg, pc)
    # the last assertion of the value a statement runs after
    local named(x::Core.SSAValue, pc::Int) = begin
        local at = findlast(a -> a < pc && src.code[a].args[2] == x && Core.Compiler.dominates(tree, block(a), block(pc)), asserted)
        at === nothing ? x : Core.SSAValue(asserted[at])
    end
    local code = copy(src.code)
    for (pc, e) in enumerate(src.code)
        pc in asserted && continue
        if e isa Core.PhiNode
            code[pc] = Core.PhiNode(e.edges, let held = Vector{Any}(undef, length(e.values))
                # (a value arrives by the end of the way it comes)
                for i in eachindex(held)
                    isassigned(e.values, i) && (held[i] = e.values[i] isa Core.SSAValue && e.edges[i] > 0 ? named(e.values[i], Int(e.edges[i])) : e.values[i])
                end
                held
            end)
        elseif !(e isa Core.PhiCNode)
            code[pc] = Core.Compiler.ssamap(x -> named(x, pc), e isa Expr ? copy(e) : e)
        end
    end
    src.code = code
    return nothing
end
@quarantine pin"julia/src/codegen.cpp:3247 emit_globalref" "the bodies read with the names of their globals" Core.CodeInfo function name_globals!(codeinfos::Vector{Any}, from::Int = 1)::Vector{Any}
    for i in from:length(codeinfos)
        local src = codeinfos[i]
        src isa Core.CodeInfo || continue
        src = copy(src)
        for pc in eachindex(src.code)
            src.code[pc] = with_names(src.code[pc])
        end
        # (and with the exact type of a type value, which a body compiled for its type names)
        local types = src.ssavaluetypes
        types isa Vector{Any} && (src.ssavaluetypes = Any[T isa Type ? exact_type(T) : T for T in types])
        types isa Vector{Any} && name_asserted!(src)
        codeinfos[i] = src
    end
    return codeinfos
end
end

# Builtins that are calls in a closed program, written as the calls they are before the verifier reads a body, so
# Julia's run-time dispatch of them is resolved with every other by type flow (src/julia/type_flow.jl).
# `invokelatest(f, args...)` calls f by the methods defined when it runs. A compiled program defines none, so its latest
# world is the one it was compiled at, and the call is f(args...), as WasmCodegen.jl compiles it (src/patches.jl,
# DIRECT_INVOKELATEST), and so is `invoke_in_world(world, f, args...)`. `getfield(x, 1)` of an x inference left open reads the first field of whatever type x has, a
# different one for each: field_at's body for that type. An exchange of a field or an element is its port's call, and so is
# a splat whose length only run time knows
@quarantine pin"julia/base/reflection.jl:1289 invokelatest_gr" "a closed program's latest world is its own, so a call at the latest world is a call" Core.invokelatest function _open_builtins!(codeinfos::Vector{Any}, from::Int, world::UInt, trim::Bool, answers::Union{Nothing,FlowAnswers})::Nothing
    for i in from:length(codeinfos)-1
        codeinfos[i] isa Core.CodeInstance && codeinfos[i + 1] isa Core.CodeInfo || continue
        local src = codeinfos[i + 1]::Core.CodeInfo
        local sp = Core.Compiler.sptypes_from_meth_instance(Core.Compiler.get_ci_mi(codeinfos[i]))
        local body = src
        local records = Set{Int}()
        local parts = Int[]
        # whether the body is one of WasmTarget's own runtime functions, which hold what the program's values are made of
        local own = Core.Compiler.get_ci_mi(codeinfos[i]).def
        local of_runtime = own isa Method && Base.moduleroot(own.module) === PACKAGE && !isdefined(own, :external_mt)
        for pc in eachindex(src.code)
            local st = src.code[pc]
            local e = Meta.isexpr(st, :(=)) ? st.args[2] : st
            # a constant binding's read, which Julia's optimized code can type Any (`const A = Set()`, passed to a function it inlines
            # and collected there: code_typed shows it): of its value's type
            if st isa GlobalRef && (src.ssavaluetypes::Vector{Any})[pc] === Any
                local T = Core.Compiler.widenconst(Core.Compiler.argextype(st, src, sp))
                T === Any && continue
                body === src && (body = copy(src))
                body.ssavaluetypes[pc] = T
                continue
            end
            # an element's modify whose operation Julia's optimizer resolved, the call its target of (invoke_modify), and a field's that is
            # more than a primitive's load, call and store
            Meta.isexpr(e, :invoke_modify) && !stored_in_place(e, a -> Core.Compiler.argextype(a, src, sp)) &&
                (e = Expr(:call, e.args[2:end]...))
            if Meta.isexpr(e, :invoke)
                local callee = e.args[1] isa Core.CodeInstance ? Core.Compiler.get_ci_mi(e.args[1]) : e.args[1]
                local answered = callee.def === only(methods(method_count)) ? method_count : callee.def === only(methods(function_text)) ? function_text : nothing
                local joins = answered === nothing && called_by_types(callee)
                joins || answered !== nothing && !known_signature(callee.specTypes) || continue
                body === src && (body = copy(src))
                local asked = joins ? Expr(:call, e.args[2:end]...) : Expr(:call, answered, e.args[3])
                body.code[pc] = Meta.isexpr(st, :(=)) ? Expr(:(=), st.args[1], asked) : asked
                continue
            end
            if Meta.isexpr(e, :foreigncall) && foreign_name(e) === :jl_type_unionall
                local whole = whole_type(e.args[6:7], a -> Core.Compiler.argextype(a, src, sp), a -> a isa Core.SSAValue ? src.code[a.id] : nothing)
                whole === nothing && continue
                body === src && (body = copy(src))
                body.code[pc] = Meta.isexpr(st, :(=)) ? Expr(:(=), st.args[1], QuoteNode(whole)) : Core.PiNode(QuoteNode(whole), Core.Typeof(whole))
                body.ssavaluetypes[pc] = Core.Typeof(whole)
                append!(parts, Int[a.id for a in e.args[6:7] if a isa Core.SSAValue])
                continue
            end
            if Meta.isexpr(e, :foreigncall) && (Meta.isexpr(foreign_target(e), :call, 3) || foreign_name(e) !== nothing)
                local target = foreign_target(e)
                # a function of a library the program links, by the call that copies its operands (linked_call)
                local names = target isa QuoteNode ? Any[target.value, nothing] : Any[named_library(a) for a in target.args[2:3]]
                names[1] isa Union{Symbol,String} && (names[2] !== nothing || target isa QuoteNode) || continue
                local (called, library) = names
                local ported = PACKAGE.libjulia_func(library === nothing ? Symbol(called) : (Symbol(called), String(library))) !== nothing
                local routine = ported ? nothing : linked_function(called, library)
                # a library named by an expression, `Base.MPFR.libmpfr`, by its name
                routine === nothing && (library === nothing || !(target.args[3] isa Expr)) && continue
                body === src && (body = copy(src))
                if routine === nothing
                    e = copy(e)
                    e.args[1] = Expr(:call, GlobalRef(Core, :tuple), QuoteNode(called), String(library))
                    body.code[pc] = Meta.isexpr(st, :(=)) ? Expr(:(=), st.args[1], e) : e
                    continue
                end
                local linked = Expr(:call, linked_call, Val(routine), e.args[2], Tuple{e.args[3]...}, e.args[6:5+length(e.args[3])]...)
                body.code[pc] = Meta.isexpr(st, :(=)) ? Expr(:(=), st.args[1], linked) : linked
                continue
            end
            if (Meta.isexpr(e, :new) || Meta.isexpr(e, :splatnew)) && e.args[1] isa Core.SSAValue
                local applied = src.code[e.args[1].id]
                local names = names_of_named_tuple(applied, a -> Core.Compiler.argextype(a, src, sp))
                if names !== nothing
                    # a named tuple of values whose types only run time knows, by the call that names them
                    body === src && (body = copy(src))
                    local named_values = Expr(:call, Meta.isexpr(e, :new) ? named_tuple_of : named_tuple_from, Val(names), e.args[2:end]...)
                    body.code[pc] = Meta.isexpr(st, :(=)) ? Expr(:(=), st.args[1], named_values) : named_values
                    append!(parts, Int[a.id for a in (e.args[1], applied.args[4]) if a isa Core.SSAValue])
                    continue
                end
                Meta.isexpr(e, :new) || continue
                # an object of a type applied to a Bool (flag_type_call): of one of two types, each made where the flag is its own
                local either = Meta.isexpr(applied, :call) && Core.Compiler.singleton_type(Core.Compiler.argextype(applied.args[1], src, sp)) === Core.apply_type ?
                    flag_type_call(applied.args[2:end], a -> Core.Compiler.argextype(a, src, sp)) : nothing
                either === nothing && continue
                body === src && (body = copy(src))
                local one = Expr(:call, new_of_flag, either.args[2:4]..., e.args[2:end]...)
                body.code[pc] = Meta.isexpr(st, :(=)) ? Expr(:(=), st.args[1], one) : one
                continue
            end
            Meta.isexpr(e, :call) || continue
            local f = Core.Compiler.singleton_type(Core.Compiler.argextype(e.args[1], src, sp))
            if f === Core.current_scope
                body === src && (body = copy(src))
                local read = Expr(:invoke, Core.Compiler.specialize_method(Base._which(Tuple{typeof(PACKAGE.jl_f_current_scope)}; world = world)), PACKAGE.jl_f_current_scope)
                body.code[pc] = Meta.isexpr(st, :(=)) ? Expr(:(=), st.args[1], read) : read
                continue
            end
            if f === Core.apply_type && (src.ssavaluetypes::Vector{Any})[pc] === Union{}
                local raised = error_of_applied(Any[Core.Compiler.argextype(a, src, sp) for a in e.args[2:end]])
                raised === nothing && continue
                body === src && (body = copy(src))
                body.code[pc] = Expr(:call, Core.throw, QuoteNode(something(raised)))
                continue
            end
            length(e.args) >= 2 || continue
            if answers !== nothing && !isempty(answers.counted) && !(Core.Compiler.widenconst(Core.Compiler.argextype(e.args[1], src, sp)) <: Core.Builtin)
                # a call whose method turns on the length of a tuple it is given (counted_splats)
                local sig = Core.Compiler.argtypes_to_type(Any[Core.Compiler.argextype(a, src, sp) for a in e.args])
                if is_counted(answers.counted, sig)
                    body === src && (body = copy(src))
                    body.code[pc] = Meta.isexpr(st, :(=)) ? Expr(:(=), st.args[1], sized_call_of(e.args, sig, world)) : sized_call_of(e.args, sig, world)
                    continue
                end
            end
            local named = nothing
            local call = if f === Core.invoke_in_world && length(e.args) >= 3
                Expr(:call, e.args[3:end]...)
            elseif f === Core.invokelatest
                Expr(:call, e.args[2:end]...)
            elseif reads_property(f) && length(e.args) >= 3 &&
                    (named = type_name_call(e.args[2:end], a -> Core.Compiler.argextype(a, src, sp), a -> a isa Core.SSAValue ? src.code[a.id] : nothing, world)) !== nothing
                first(named)
            elseif f === Base.getproperty && length(e.args) == 3 && !of_runtime &&
                    names_property(Core.Compiler.argextype(e.args[3], src, sp))
                Expr(:call, property_at, e.args[2], Val(Core.Compiler.argextype(e.args[3], src, sp).val))
            elseif f === Base.setproperty! && length(e.args) == 4 && !of_runtime &&
                    names_property(Core.Compiler.argextype(e.args[3], src, sp))
                Expr(:call, set_property_at, e.args[2], Val(Core.Compiler.argextype(e.args[3], src, sp).val), e.args[4])
            elseif f === Core.:(===) && length(e.args) == 3 &&
                    (named = same_name_call(e.args[2:end], a -> Core.Compiler.argextype(a, src, sp), a -> a isa Core.SSAValue ? src.code[a.id] : nothing, world)) !== nothing
                first(named)
            elseif (f === Core.getfield || f === Core.setfield!) && !reads_weak_references(own) &&
                    (named = weak_access(f, e.args[2:end], a -> Core.Compiler.argextype(a, src, sp))) !== nothing
                local access = named
                named = nothing
                access
            elseif f === Core.getfield && length(e.args) >= 4 && (named = ordered_read(e.args[2:end], a -> Core.Compiler.argextype(a, src, sp))) !== nothing
                local read = named
                named = nothing
                read
            elseif f === Core.getfield && length(e.args) >= 3 && !of_runtime && may_be_weak(Core.Compiler.widenconst(Core.Compiler.argextype(e.args[2], src, sp))) &&
                    Core.Compiler.argextype(e.args[3], src, sp) in (Core.Const(:value), Core.Const(1))
                # of a value that may be a WeakRef: each type's own body, a WeakRef's as above
                Expr(:call, field_at, e.args[2], Val(Core.Compiler.argextype(e.args[3], src, sp).val))
            elseif f === Core.getfield && length(e.args) >= 3
                local k = Core.Compiler.argextype(e.args[3], src, sp)
                local owner = Core.Compiler.widenconst(Core.Compiler.argextype(e.args[2], src, sp))
                if k isa Core.Const && k.val isa Int
                    reads_open_field(owner, k.val) || continue
                    Expr(:call, field_at, e.args[2], Val(k.val))
                else
                    !(k isa Core.Const) && names_field(Core.Compiler.widenconst(k)) && reads_open_field(owner, 0) || continue
                    Expr(:call, field_at, e.args[2], e.args[3])
                end
            elseif f === Core.nfields && length(e.args) == 2 && !of_runtime
                # (a tuple's record holds its count: src/intrinsics.jl)
                local owner = Core.Compiler.widenconst(Core.Compiler.argextype(e.args[2], src, sp))
                isconcretetype(owner) || Base.isType(owner) || owner <: Tuple ? nothing : Expr(:call, field_count, e.args[2])
            elseif f === Core.Intrinsics.pointerref && length(e.args) == 4 && own !== only(methods(load_element)) &&
                    accessed_by_call(Core.Compiler.widenconst(Core.Compiler.argextype(e.args[2], src, sp)), Core.Compiler.widenconst(Core.Compiler.argextype(e.args[3], src, sp)))
                local P = Core.Compiler.widenconst(Core.Compiler.argextype(e.args[2], src, sp))
                Expr(:invoke, Core.Compiler.specialize_method(Base._which(Tuple{typeof(load_element),P,Int}; world = world)), load_element, e.args[2:3]...)
            elseif f === Core.Intrinsics.pointerset && length(e.args) == 5 && own !== only(methods(store_element)) &&
                    accessed_by_call(Core.Compiler.widenconst(Core.Compiler.argextype(e.args[2], src, sp)), Core.Compiler.widenconst(Core.Compiler.argextype(e.args[4], src, sp))) &&
                    Core.Compiler.widenconst(Core.Compiler.argextype(e.args[3], src, sp)) === Core.Compiler.widenconst(Core.Compiler.argextype(e.args[2], src, sp)).parameters[1]
                local P = Core.Compiler.widenconst(Core.Compiler.argextype(e.args[2], src, sp))
                Expr(:invoke, Core.Compiler.specialize_method(Base._which(Tuple{typeof(store_element),P,P.parameters[1],Int}; world = world)), store_element, e.args[2:4]...)
            elseif f === Base.convert && length(e.args) == 3 && any(t -> Meta.isexpr(t, :call) && length(t.args) == 3 && t.args[2] == e.args[3] && t.args[3] == e.args[2] &&
                    Core.Compiler.singleton_type(Core.Compiler.argextype(t.args[1], src, sp)) === Core.isa, src.code) && to_own_type(e.args[2], e.args[3], a -> Core.Compiler.argextype(a, src, sp), a -> a isa Core.SSAValue ? src.code[a.id] : nothing)
                Core.PiNode(e.args[3], Core.Compiler.widenconst((src.ssavaluetypes::Vector{Any})[pc]))
            elseif f === Core.isa && length(e.args) == 3 && to_own_type(e.args[3], e.args[2], a -> Core.Compiler.argextype(a, src, sp), a -> a isa Core.SSAValue ? src.code[a.id] : nothing)
                Core.PiNode(true, Bool)
            elseif f === Core.fieldtype && length(e.args) == 3
                local owner, at = Core.Compiler.argextype(e.args[2], src, sp), Core.Compiler.widenconst(Core.Compiler.argextype(e.args[3], src, sp))
                # a field the program writes of a type it writes is the code generator's; any other is looked up as it runs
                local written = (owner isa Core.Const || one_type(Core.Compiler.widenconst(owner))) && Core.Compiler.argextype(e.args[3], src, sp) isa Core.Const
                at === Int && !written || continue
                Expr(:invoke, Core.Compiler.specialize_method(Base._which(Tuple{typeof(PACKAGE.jl_get_fieldtype),Any,Int64}; world = world)), PACKAGE.jl_get_fieldtype, e.args[2:3]...)
            elseif f === Core.apply_type && length(e.args) >= 3
                local flagged = flag_type_call(e.args[2:end], a -> Core.Compiler.argextype(a, src, sp))
                # one of parameters only run time knows is made by Julia's runtime, where the program has a port of it
                local unsettled = flagged === nothing && length(e.args) in 3:4 && own !== only(methods(type_of_one)) && own !== only(methods(type_of_two)) &&
                    any(a -> (T = Core.Compiler.argextype(a, src, sp); !(T isa Core.Const) && !one_type(Core.Compiler.widenconst(T))), e.args[2:end]) &&
                    PACKAGE.libjulia_func(length(e.args) == 3 ? :jl_apply_type1 : :jl_apply_type2) !== nothing
                local maker = length(e.args) == 3 ? type_of_one : type_of_two
                unsettled ? Expr(:invoke, Core.Compiler.specialize_method(Base._which(Tuple{typeof(maker),(Any for _ in 2:length(e.args))...}; world = world)), maker, e.args[2:end]...) : flagged
            elseif f === Core._svec_ref && length(e.args) == 3
                local read = parameter_call(e.args[2:end], a -> Core.Compiler.argextype(a, src, sp), a -> a isa Core.SSAValue ? src.code[a.id] : nothing)
                # (one that turns on the length of a tuple, counted as a call of any other method is, above)
                local sig = read === nothing ? Union{} : Core.Compiler.argtypes_to_type(Any[Core.Compiler.argextype(a, src, sp) for a in read.args])
                read !== nothing && answers !== nothing && is_counted(answers.counted, sig) ? sized_call_of(read.args, sig, world) : read
            elseif f === Core.invoke && length(e.args) >= 3
                invoke_call(e.args[2:end], a -> Core.Compiler.argextype(a, src, sp), trim, world, own === only(methods(invoke_within)))
            elseif f === Core._apply_iterate && length(e.args) >= 4
                local call = splat_call(e.args[2:end], a -> Core.Compiler.argextype(a, src, sp), a -> a isa Core.SSAValue ? src.code[a.id] : nothing, world, S -> answers !== nothing && haskey(answers.counted, S))
                # open even in the method made for it: no type was found, and the splat stays the verifier's error
                call !== nothing && call.args[1] === apply_open && Core.Compiler.get_ci_mi(codeinfos[i]).def === only(methods(apply_open)) ? nothing : call
            elseif f isa Core.IntrinsicFunction && length(e.args) == 2 && e.args[2] isa Union{Core.SSAValue,Core.Argument} && own !== only(methods(intrinsic_of)) &&
                    one_of_numbers(Core.Compiler.widenconst(Core.Compiler.argextype(e.args[2], src, sp)))
                Expr(:call, intrinsic_of, Val(f), e.args[2])
            else
                local least = findfirst(x -> first(x) === f, EXCHANGES)
                least === nothing || length(e.args) - 1 < last(EXCHANGES[least]) ? nothing :
                    exchange_call(f, e.args[2:end], a -> Core.Compiler.argextype(a, src, sp), world)
            end
            call === nothing && continue
            body === src && (body = copy(src))
            body.code[pc] = Meta.isexpr(st, :(=)) ? Expr(:(=), st.args[1], call) : call
            named === nothing && continue
            body.ssavaluetypes[pc] = last(named)
            for a in e.args[2:end]
                a isa Core.SSAValue && Core.Compiler.widenconst(Core.Compiler.argextype(a, src, sp)) in (Core.TypeName, Any) || continue
                push!(records, src.code[a.id] isa Core.PiNode ? src.code[a.id].val.id : a.id)
            end
        end
        # a TypeName read only for the names now read without it is read no more
        for id in Iterators.flatten(Iterators.filter(!isnothing, Any[record_reads(body.code, r) for r in records]))
            body.code[id] = nothing
            body.ssavaluetypes[id] = Nothing
        end
        # nor the variable and the body of a type now a constant, the body first, which reads the variable, itself or in a type it is made of
        for pc in parts
            Meta.isexpr(body.code[pc], :call) && append!(parts, Int[a.id for a in body.code[pc].args[2:end] if a isa Core.SSAValue && !(a.id in parts)])
        end
        for pc in sort!(unique!(parts); rev = true)
            local made = body.code[pc]
            Meta.isexpr(made, :call) && Core.Compiler.singleton_type(Core.Compiler.argextype(made.args[1], src, sp)) in (Core.apply_type, Core._typevar) || continue
            any(st -> any(use -> use[] === Core.SSAValue(pc), Core.Compiler.userefs(st)), body.code) && continue
            body.code[pc] = nothing
            body.ssavaluetypes[pc] = Nothing
        end
        # nor static parameters each of which is now read by a call of its own
        for pc in eachindex(body.code)
            body !== src && Meta.isexpr(body.code[pc], :call) && Core.Compiler.singleton_type(Core.Compiler.argextype(body.code[pc].args[1], src, sp)) === Core._compute_sparams || continue
            any(st -> any(use -> use[] === Core.SSAValue(pc), Core.Compiler.userefs(st)), body.code) && continue
            body.code[pc] = nothing
            body.ssavaluetypes[pc] = Nothing
        end
        codeinfos[i + 1] = body
    end
    return nothing
end

# `invoke(f, T, args...)` of an argument whose type does not say it is of T's: checked as the call is made, then of the types it was found to have
@quarantine pin"julia/src/builtins.c:1606 jl_f_invoke" "the arguments of a call of a method named by its signature are of the signature's types, or none" Core.invoke function invoke_within(f::F, ::Type{T}, args::Vararg{Any,N})::Any where {F,T,N}
    each_isa(args, T) || throw(TypeError(Symbol("invoke: argument type error"), "", T, args))
    return invoke(f, T, each_of(args, T)...)
end
# each argument by itself, as Julia checks them: a type is of `Type{Int64}`, which a tuple that holds it is not of `Tuple{Type{Int64}}`
@quarantine pin"julia/src/subtype.c:2464 jl_tuple_isa" "whether each argument is of its own parameter's type" Core.fieldtype function each_isa(args::Tuple, ::Type{T})::Bool where {T}
    args === () && return Tuple{} <: T
    T === Tuple{} && return false
    return args[1] isa fieldtype(T, 1) && each_isa(Base.tail(args), Base.tuple_type_tail(T))
end
@quarantine pin"julia/src/subtype.c:2464 jl_tuple_isa" "the arguments, each known to be of its parameter's type" Core.fieldtype function each_of(args::Tuple, ::Type{T})::Tuple where {T}
    args === () && return ()
    return (args[1]::fieldtype(T, 1), each_of(Base.tail(args), Base.tuple_type_tail(T))...)
end

# `invoke(f, Tuple{...}, args...)` left open by an argument's type names its method all the same: the call of that method's
# body for the arguments' static types, or where these do not say the method takes them, of invoke_within
@quarantine pin"julia/src/builtins.c:1606 jl_f_invoke" "a call of a method named by its signature" Core.Compiler.findsup function invoke_call(args::Vector{Any}, value::Function, trim::Bool, world::UInt, checked::Bool)::Union{Expr,Nothing}
    local f, given = value(args[1]), value(args[2])
    local F = f isa Core.Const ? Core.Typeof(f.val) : Core.Compiler.widenconst(f)
    local T = given isa Core.Const ? given.val : Base.isType(given) ? given.parameters[1] : nothing
    T isa DataType && T <: Tuple && (isconcretetype(F) || Base.isType(F)) || return nothing
    local named = Core.Compiler.findsup(Tuple{F,T.parameters...}, WasmMethodTable(world, trim))[1]
    named === nothing && return nothing
    local sig = Tuple{F,(Core.Compiler.widenconst(value(a)) for a in args[3:end])...}
    if !(sig <: named.method.sig && sig <: Tuple{F,T.parameters...})
        return checked || typeintersect(sig, Tuple{F,T.parameters...}) === Union{} ? nothing : Expr(:call, invoke_within, args[1], T, args[3:end]...)
    end
    local env = ccall(:jl_type_intersection_with_env, Any, (Any, Any), sig, named.method.sig)::Core.SimpleVector
    any(t -> t isa TypeVar, env[2]) && return nothing
    return Expr(:invoke, Core.Compiler.specialize_method(named.method, sig, env[2])::Core.MethodInstance, args[1], args[3:end]...)
end

# whether a position names a different field for each type a value of static type `T` may have; a tuple's fields have
# positions alone, which its record holds whatever its type. `k` is 0 for a position or a name only run time knows; a Union of types with one name at the position is one read
@quarantine pin"julia/src/codegen.cpp:4064 emit_builtin_call" "whether a value's static type leaves the field at a position open" Base.uniontypes function reads_open_field(@nospecialize(T), k::Int)::Bool
    local owners = Any[S for S in Base.uniontypes(T) if !(S <: Tuple) && !Base.isType(S)]
    all(isconcretetype, owners) || return true
    k == 0 && return length(owners) > 1
    return length(unique!(Symbol[fieldname(S, k) for S in owners if 1 <= k <= fieldcount(S)])) > 1
end

# a WeakRef's one field holds the host's reference: read and written as `w.value` is (src/patch/gcutils.jl), by the runtime's exchanges and its
# reads in an order too, but for the ports themselves (src/julia/runtime/gc.jl). Nothing for a name it has no field of, or an order its
# field does not take: Core's own access raises as any object's does
@quarantine pin"julia/src/gc-stock.c:360 jl_gc_new_weakref_th" "the runtime functions that hold what a WeakRef holds" Core.Tuple const WEAK_REFERENCE_PORTS =
    Core.Tuple((:jl_alloc_weakref, :jl_gc_new_weakref_th, :jl_weakref_value, :jl_weakref_set!))
@quarantine pin"julia/src/gc-stock.c:360 jl_gc_new_weakref_th" "whether a method is one of the runtime functions that hold what a WeakRef holds" Core.Method reads_weak_references(@nospecialize(m))::Bool =
    m isa Method && m.name in WEAK_REFERENCE_PORTS && Base.moduleroot(m.module) === PACKAGE
@quarantine pin"julia/src/codegen.cpp:4064 emit_builtin_call" "a read or a write of a WeakRef's object" Core.WeakRef function weak_access(@nospecialize(f), args::Vector{Any}, value::Function)::Union{Expr,Nothing}
    local n = f === Core.getfield ? 2 : 3
    length(args) >= n && Core.Compiler.widenconst(value(args[1])) === WeakRef || return nothing
    # an order, and for a read whether it is checked, as the builtins take them
    local given = Any[value(a) for a in args[n+1:end]]
    local checks = f === Core.getfield && !isempty(given) && Core.Compiler.widenconst(last(given)) === Bool ? given[1:end-1] : given
    length(checks) <= 1 && all(o -> o === Core.Const(:not_atomic), checks) || return nothing
    local k = value(args[2])
    (k isa Core.Const ? k.val === :value || k.val === 1 : names_field(Core.Compiler.widenconst(k))) || return nothing
    return Expr(:call, f === Core.getfield ? PACKAGE.jl_weakref_value : PACKAGE.jl_weakref_set!, args[1], (k isa Core.Const ? () : (args[2],))..., args[3:n]...)
end

# a value of more than one type, a WeakRef among them
@quarantine pin"julia/src/codegen.cpp:4064 emit_builtin_call" "whether a value of a static type may be a WeakRef or an object of another type" Core.WeakRef may_be_weak(@nospecialize(T))::Bool = T !== WeakRef && WeakRef <: T

# a body Julia read back from its cache holds no slottypes, which a body just inferred does, so what a reader of an
# argument's type sees would turn on what was compiled before. Each such body's copy is given its arguments' types as
# inference starts them (matching_cache_argtypes); a slot that is no argument is Any, as inline_ir's reader takes it
@quarantine pin"julia/Compiler/src/inferenceresult.jl:3 matching_cache_argtypes" "a specialization's argument types as inference starts them, for a body read back from the cache without them" Core.Compiler.matching_cache_argtypes function _type_arguments!(codeinfos::Vector{Any}, from::Int)::Nothing
    for i in from:length(codeinfos)-1
        codeinfos[i] isa Core.CodeInstance && codeinfos[i + 1] isa Core.CodeInfo || continue
        local src = codeinfos[i + 1]::Core.CodeInfo
        src.slottypes === nothing || continue
        local given = Core.Compiler.matching_cache_argtypes(Core.Compiler.fallback_lattice, Core.Compiler.get_ci_mi(codeinfos[i]))
        local typed = copy(src)
        typed.slottypes = Any[k <= length(given) ? given[k] : Any for k in eachindex(src.slotnames)]
        codeinfos[i + 1] = typed
    end
    return nothing
end

# CompilerCaching.jl's resolve_invoke_targets (GPUCompiler's closed-world walk): Julia's inliner leaves
# a call as an :invoke of a bare MethodInstance where the compileable specialization had no
# CodeInstance cached when its caller was optimized, so whether a body holds one depends on what an
# earlier inference happened to cache. Each such call whose static parameters are resolved is inferred by the queue's interpreter, the statement
# rewritten in a copy of the body to invoke the CodeInstance, and the CodeInstance queued to be walked.
# A call of a leaf (the interpreter's `leaves`, never inferred over it, typeinf_edge above) is rewritten to
# invoke the native CodeInstance its answer came from, and never queued: the leaf has no body in the
# closed world. A body is never mutated in Julia's cache.
@quarantine pin"julia/Compiler/src/typeinfer.jl:1212 typeinf_ext" "Julia's inliner leaves a call uncached at optimization as a bare MethodInstance invoke, which CompilerCaching.jl resolves" Core.Compiler.typeinf_ext function _resolve_invokes!(codeinfos::Vector{Any}, from::Int, workqueue::Core.Compiler.CompilationQueue)::Nothing
    local interp = workqueue.interp
    # the walked entries, each a CodeInstance followed by its CodeInfo or a ccallable's svec alone
    local i = from
    while i <= length(codeinfos)
        local item = codeinfos[i]
        if !(item isa Core.CodeInstance)
            i += 1
            continue
        end
        local src = codeinfos[i + 1]
        if !(src isa Core.CodeInfo)
            i += 2
            continue
        end
        local resolved = src
        for pc in eachindex(resolved.code)
            local stmt = resolved.code[pc]
            local rhs = Meta.isexpr(stmt, :(=)) ? stmt.args[2] : stmt
            (Meta.isexpr(rhs, :invoke) || Meta.isexpr(rhs, :invoke_modify)) && rhs.args[1] isa Core.MethodInstance || continue
            local callee = rhs.args[1]::Core.MethodInstance
            local leaf = any(m -> m === callee.def, interp.leaves)
            leaf || callee.def isa Method &&
                !any(sp -> VERSION < v"1.14-" && sp isa Core.SimpleVector || Core.Compiler.isvarargtype(sp), callee.sparam_vals) &&
                !reads_open_parameter(Core.MethodMatch(callee.specTypes, callee.sparam_vals, callee.def, true), interp.world) || continue
            local ci = leaf ? Core.Compiler.typeinf_ext(Core.Compiler.NativeInterpreter(interp.world), callee, Core.Compiler.SOURCE_MODE_NOT_REQUIRED) :
                              Core.Compiler.typeinf_ext(interp, callee, Core.Compiler.SOURCE_MODE_GET_SOURCE)
            ci isa Core.CodeInstance || continue
            resolved === src && (resolved = copy(src))
            local call = Expr(rhs.head, ci, rhs.args[2:end]...)
            resolved.code[pc] = stmt === rhs ? call : Expr(:(=), stmt.args[1], call)
            leaf || push!(workqueue, ci)
        end
        codeinfos[i + 1] = resolved
        i += 2
    end
    return nothing
end

end # module WasmInterpreterPackage
end # module _WasmInterpreterHost

@quarantine pin"julia/Compiler/src/types.jl:380 NativeInterpreter" "the interpreter submodule bound as WasmInterpreterPackage, the one module src/julia/interpreter.jl and check_package_declared read its definitions through" WasmTarget._WasmInterpreterHost const WasmInterpreterPackage = _WasmInterpreterHost.WasmInterpreterPackage
