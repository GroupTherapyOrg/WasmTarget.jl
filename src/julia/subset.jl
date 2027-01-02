# The strict subset (ledger D61): once type flow has resolved what run time decides, WasmTarget compiles exactly what Julia's own trim
# verifier accepts over Julia's unmodified Base, and never re-guesses it; outside it, a located
# rejection. It is strictly smaller than what `juliac --trim=safe` compiles: juliac verifies after
# patching Base and the stdlibs (juliac/juliac-trim-base.jl, juliac-trim-stdlib.jl: depwarn, stdio and
# the active project stubbed out), which WasmTarget does not do. A compile
# infers its program once, here, as trimming does: Core.Compiler's trim entry (typeinf_ext_toplevel,
# TRIM_UNSAFE) over the closed world one entry reaches, run with WasmTarget's interpreter, which reads
# its overlay method table (lib/WasmInterpreter). Julia's TrimVerifier then judges what it inferred: an
# error rejects the program as OutsideSubset, keeping Julia's own record of it with its statement and
# stack frames (shown in Julia's text); a warning is a note, as juliac treats it ("errors are fatal, warnings are not",
# verify_typeinf_trim). Nothing else in src infers or asks Julia for typed code.

"""
    Entry(f, argtypes::Tuple; name = nothing)

A declared entrypoint of a compiled Wasm module: its call signature (`Base.signature_type(f, argtypes)`),
optional explicit export `name` (defaulting to the method's `@ccallable` name or function name), and
diagnostic `label`.
"""
@quarantine pin"julia/src/julia.h:198 jl_method_instance_t" "a declared compile entrypoint naming the call signature to specialize, optional export name, and diagnostic label, resolved to a MethodInstance in ClosedWorld (julia/src/julia.h:198 jl_method_instance_t)" Core.Type struct Entry
    sig::Type
    name::Union{String,Nothing}
    label::String
    Entry(sig::Type, name::Union{String,Nothing}, label::String) = new(sig, name, label)
end
@quarantine pin"julia/src/gf.c:3910 jl_add_entrypoint" "build an Entry from a Julia callable and argument-type tuple via Base.signature_type, as juliac registers each entrypoint signature (julia/src/gf.c:3910 jl_add_entrypoint)" Base.signature_type function Entry(@nospecialize(f), argtypes::Tuple; name::Union{String,Nothing} = nothing)::Entry
    return Entry(Base.signature_type(f, argtypes), name, string(f, argtypes))
end

"""
    ClosedWorld

The program a compile has once Julia's trim verifier accepts it: `entry`, the MethodInstance the
trim inference was asked for (dart's Component.mainMethod; Julia's compile-hint specialization of the
call); `codeinfos`, what `typeinf_ext_toplevel` returned, a `Core.CodeInstance` followed by its
`Core.CodeInfo` for every function the entry reaches, inferred once, and the `svec(rettype, signature)`
record of each ccallable queued beside it; `notes`, the verifier's warnings,
each a `TrimError`; and `parents`, the verifier's map from each CodeInstance to the caller and
statement that first reached it, from which TrimVerifier.verify_create_stackframes locates any
statement of the world; and `world`, the world age the closed world was inferred in, the one source of
the world a compiled program's task runs at: an embedded or juliac image's task runs at the world its
code was inferred in (julia/src/jlapi.c:316 jl_call sets ct->world_age to jl_get_world_counter(), the
image's; a juliac image's @ccallable wrapper stores jl_world_counter into the task's world age,
julia/src/codegen.cpp:7190 emit_abi_call); `ports`, the runtime ports its foreign calls reach
(reached_runtime_ports, over libjulia_ports), each queued into it, found once here and read by every later stage; and
`standalone`, whether the build is standalone (dart's TranslatorOptions.standalone), the one source of that option for
the compile's stages (compile_world sets the translator's from it), which decided whether the standalone build's roots
(STANDALONE_ROOTS) or a JS-target program's (JS_ROOTS) were queued into it, as dart compiles one target's patch
libraries for a build (pkg/dart2wasm/lib/target.dart:156 WasmTarget.extraRequiredLibraries); and `host_modules`, the
caller-declared host JS module names accepted by `nir_foreign_import` alongside `HOST_MODULES[]`; and `stops`, why each statement
that ends the program where it is reached could not be compiled (`Config.trim = :unsafe_warn`), nothing where such a one refuses the program.

A typestate by construction, where constructing the world is verifying it (K6.1): its one
constructor, `ClosedWorld(entries, at, world, standalone, host_modules)`, is the subset check itself (Julia's
trim inference over all entries and the runtime's roots, then Julia's trim verifier), so a
`ClosedWorld` exists only for a program Julia's verifier accepted, and every stage after the subset
check takes one. `check_subset` is its keyword-argument spelling.

precedent(rust: "parse, don't validate", a type with private fields whose one constructor
validates, as `str::from_utf8` returns `&str`; haskell: smart constructors). Julia's differs: an
inner constructor is a struct's only `new` site, so with no other constructor method (checked by
reflection when the package loads, check_verifying_constructor) any value is a verified world; the
road past it is `Expr(:new)` through `eval`, Julia's counterpart of rust's `transmute`.
"""
@quarantine pin"precedent(dart: pkg/kernel/lib/src/ast/components.dart:12 Component)" "the front end's program, dart's CfeResult.component (src/compile.jl CfeResult); Julia differs: its trim inference returns the closed world as an untyped list of CodeInstance and CodeInfo pairs, inferred at the one world it is given (julia/Compiler/src/typeinfer.jl:1534 typeinf_ext_toplevel)" Core.Any struct ClosedWorld
    entry::Core.MethodInstance
    entries::Vector{Tuple{Core.MethodInstance,String}}
    codeinfos::Vector{Any}
    notes::Vector{TrimError}
    parents::IdDict{Core.CodeInstance,Tuple{Core.CodeInstance,Int}}
    world::UInt
    ports::Vector{Function}
    standalone::Bool
    host_modules::Vector{String}
    libraries::Vector{CLibrary}
    layers::OverlayLayers
    exception_mode::Symbol
    ir_cache::Bool
    stops::Union{Nothing,Vector{String}}
    # the one constructor is the subset check (check_subset's text says what it does): Julia's trim inference
    # of `entries_in` at `world`, judged by Julia's trim verifier, rejecting with OutsideSubset what it does
    # not accept; no constructor takes the fields, so no ClosedWorld holds a world Julia did not verify.
    # (a private-field type whose one constructor validates, as str::from_utf8 returns &str)
    # precedent(rust: "parse, don't validate"; haskell: smart constructors)
    function ClosedWorld(entries_in::Vector{Entry}, at::String, world::UInt, standalone::Bool, host_modules::Vector{String}, libraries::Vector{CLibrary}, layers::OverlayLayers, exception_mode::Symbol, ir_cache::Bool, trim::Symbol, assert_types::Bool)
        (exception_mode === :values || exception_mode === :control || exception_mode === :none) ||
            reject!(ProgramError("ClosedWorld exception_mode must be :values, :control, or :none, got :$exception_mode"), at)
        trim === :safe || trim === :unsafe_warn ||
            reject!(ProgramError("ClosedWorld trim must be :safe or :unsafe_warn, got :$trim"), at)
        isempty(entries_in) && reject!(ProgramError("compile requires at least one Entry"), at)
        local resolved = Tuple{Core.MethodInstance,String}[]
        local entry_mis = Core.MethodInstance[]
        local seen_entry_name = IdDict{Core.MethodInstance,String}()
        for e in entries_in
            local sig = e.sig
            local mi = _entry_specialization(sig, world)
            if mi === nothing
                # Julia's own words when the call has no unique method; otherwise it has one Julia compiles none for
                try
                    Base._which(sig; world = world)
                catch err
                    err isa ErrorException || rethrow()
                    reject!(OutsideSubset([TrimError(no_unique_method, nothing, 0, Base.StackTraces.StackFrame[], TrimEntryText(sprint(showerror, err)))]), at)
                end
                local bad_args = String[]
                local uw = Base.unwrap_unionall(sig)
                if uw isa DataType && length(uw.parameters) >= 2
                    for ai in 2:length(uw.parameters)
                        local pt = uw.parameters[ai]
                        Core.Compiler.isdispatchelem(pt) || push!(bad_args, "arg #$(ai - 1) :: $(julia_text(pt))")
                    end
                end
                local hint = isempty(bad_args) ? "" : " (non-concrete parameter(s): $(join(bad_args, ", ")) — pass concrete types)"
                reject!(OutsideSubset([TrimError(no_compileable_specialization, nothing, 0, Base.StackTraces.StackFrame[],
                                                 TrimEntryText("$sig: Julia gives the call no compileable specialization$hint"))]), at)
            end
            local m = mi.def::Method
            local ename = e.name !== nothing ? e.name :
                          (isdefined(m, :ccallable) ? (length(m.ccallable) == 3 ? m.ccallable[3]::String : string(m.name)) : string(m.name))
            local prev = get(seen_entry_name, mi, nothing)
            if prev !== nothing
                prev == ename || reject!(ProgramError("$(julia_text(mi.def)) is declared with two different export names: \"$prev\" and \"$ename\""), at)
                continue
            end
            seen_entry_name[mi] = ename
            push!(resolved, (mi, ename))
            push!(entry_mis, mi)
        end
        local entry = first(entry_mis)
        # the runtime's roots, every one queued beside the entries (RUNTIME_ROOTS), before them, so Julia's
        # inference returns the program's bodies first and the closed world keeps program order (its classes
        # met from the entries' callables on); the target's own roots after them, a standalone build's (STANDALONE_ROOTS: the
        # standalone patches' entry points and the printer the fatal arm calls, KernelNodes.printToConsole's port) or a
        # JS-target program's (JS_ROOTS: the JS patches' entry points)
        local roots = _runtime_roots(world, standalone, exception_mode)
        # Incremental inference and trim-verification state shared across discovery rounds so each
        # newly discovered ccallable, must-throw target, or runtime port is inferred and verified once
        # instead of re-walking and re-verifying the entire closed world on every round.
        # whether an entry returns a value inference could not type, which its caller could then only hold, never read
        local untyped(codeinfos::Vector{Any}) = any(c -> c isa Core.CodeInstance && c.def in entry_mis && !flow_known(Core.Compiler.widenconst(c.rettype)), codeinfos)
        # The splats called for each number of their arguments, as the program is found to need that number in a type: none at
        # first, so that every other splat takes any number, and then the world is grown again
        local counted = IdDict{Type,Bool}()
        # Where the last splats left are counted, those into tuples, and the program is refused all the same, its refusal is the one it
        # had before: that says what the program does, where the counted calls are WasmTarget's own
        local refusal = Ref{Any}(nothing)
        # Whether each combination of the types a tuple's values may have is a type of its own: where a method turns on it, and the
        # program is refused with the one type for them all (flow_tuples)
        local apart = Ref(false)
        # the methods of too many bodies, whose calls share one (type_flow.jl MAX_INSTANCES_PER_METHOD), told from one attempt to the next
        local general = Base.IdSet{Method}()
        # Whether a call no other way resolves ends the program where it is reached, as the caller asked (Config.trim)
        local stopping = Ref(false)
        local more_counted!(flow::TypeFlow, codeinfos::Vector{Any}, refused::Function)::Bool = begin
            local more = counted_splats(flow, codeinfos, counted)
            all(S -> haskey(counted, S), keys(more)) && return false
            refusal[] === nothing && any(S -> S.parameters[1] === typeof(Core.tuple) && !haskey(counted, S), keys(more)) && (refusal[] = refused())
            merge!(counted, more)
            return true
        end
        # The closed world, grown to its fixpoint under what an earlier type flow of it found (`answers`), or under nothing;
        # nothing where it needs more splats counted
        local grow(answers::Union{Nothing,FlowAnswers}) = begin
            local codeinfos = Any[]
            local queues = Ref{Union{Nothing,Tuple{Core.Compiler.CompilationQueue,Core.Compiler.CompilationQueue}}}(nothing)
            local inspected = Base.IdSet{Core.CodeInstance}()
            local caches = IdDict{Core.MethodInstance,Core.CodeInstance}()
            local errors = Core.Compiler.TrimVerifier.ErrorList()
            local parents = Core.Compiler.TrimVerifier.ParentMap()
            local verified = Base.IdSet{Core.CodeInstance}()
            local notes = TrimError[]
            # the calls Julia dispatches at run time, the verifier's unresolved calls, resolved below by type flow
            local open = TrimError[]
            local step!(new_items::Vector{Any}) = _infer_verified(new_items, world, at, layers;
                codeinfos = codeinfos, queues = queues, inspected = inspected, caches = caches,
                errors = errors, parents = parents, verified = verified, notes = notes, open = open, answers = answers, libraries = libraries)
            step!(Any[roots; entry_mis])
            # the ccallables the entries reach, queued beside them as juliac queues each, so the verifier judges
            # each declared signature and return (CCallableMissing); the inference's cache answers the rest
            local cc_seen = Base.IdSet{Method}()
            local cc_from = 1
            local ccallables = _reached_ccallables(codeinfos, cc_from, cc_seen)
            cc_from = length(codeinfos) + 1
            isempty(ccallables) || step!(ccallables)
            # must-throw unresolved calls (Compiler/src/verifytrim.jl:254-256 downgrades an unresolved :call whose
            # result is Union{} to a warning): where one method covers the call's argument types at `world` (e.g. an
            # abstract argument on a throwing method Julia's inliner neither inlines nor normalizes to a compileable
            # signature), queue its MethodInstance so Julia's inference and trim verifier judge its body; where no
            # method matches, the call is Julia's MethodError (Core.throw_methoderror, as inlining.jl:610 emits)
            local must_throw_seen = Base.IdSet{Core.MethodInstance}()
            local mt_from = 1
            # the runtime ports the program's foreign calls reach (reached_runtime_ports), queued after the entries as their
            # ccallables are, so the closed world holds a port where, and only where, the program reaches it
            local reached = Function[]
            # the methods its run-time calls reach (src/julia/type_flow.jl). Each of the three may bring in bodies that need
            # the others (a method a run-time call reaches makes a foreign call, whose port throws), so all run until none does
            local flow = TypeFlow(world, layers, libraries, Any[roots; entry_mis], apart[], stopping[], general)
            local table = WasmMethodTable(world, layers)
            while true
                local held = length(codeinfos)
                while true
                    local new_mt = Any[]
                    for mt in _must_throw_targets(codeinfos, table, mt_from)
                        mt in must_throw_seen && continue
                        push!(must_throw_seen, mt)
                        push!(new_mt, mt)
                    end
                    mt_from = length(codeinfos) + 1
                    isempty(new_mt) && break
                    step!(new_mt)
                    local more_cc = _reached_ccallables(codeinfos, cc_from, cc_seen)
                    cc_from = length(codeinfos) + 1
                    isempty(more_cc) || step!(more_cc)
                end
                local ports = Any[something(_entry_specialization(only(methods(f)).sig, world)) for f in reached_runtime_ports(codeinfos, world) if !(f in reached)]
                reached = reached_runtime_ports(codeinfos, world)
                isempty(ports) || (union!(flow.entries, ports); step!(ports))
                # under assumptions the analysis always runs, for they are checked against it (answers_hold)
                answers === nothing && isempty(open) && !untyped(codeinfos) && !holds_open_throw(codeinfos, table) && !holds_open_new(codeinfos) || resolve_open_calls!(flow, codeinfos, step!) || isempty(open) ||
                    # (past the limit of the whole analysis no try that takes more apart is made: each does as much again)
                    (flow.walks <= MAX_WALKS && more_counted!(flow, codeinfos, () -> (OutsideSubset(open, _bodies_by_instance(codeinfos), parents), something(flow.lost))) && return nothing) ||
                    (flow.walks <= MAX_WALKS && !stopping[] && !apart[] && (flow.joined || !isempty(general)) && (apart[] = true) && return nothing) ||
                    (trim === :unsafe_warn && !stopping[] && (apart[] = false; stopping[] = true) && return nothing) ||
                    begin
                        local why, lost = something(stopping[] ? nothing : refusal[], (OutsideSubset(open, _bodies_by_instance(codeinfos), parents), something(flow.lost)))
                        reject!(why, "$at (its run-time calls could not be resolved: $lost)")
                    end
                length(codeinfos) == held && break
            end
            return (; codeinfos, notes, parents, open, flow, reached)
        end
        local grown = grow(nothing)
        while grown === nothing
            grown = grow(FlowAnswers(copy(counted)))
        end
        # a program with run-time calls, or an untyped answer, is inferred again under the types its type flow found, so what follows from a call's
        # result or an untyped read is typed too (unboxed, and its own calls static). The second world stands only where
        # every type it assumed covers what its own type flow finds; otherwise the first does, which assumed nothing. A store
        # its inference met past an answer (widen_answers) widens it for the next, up to ANSWER_ROUNDS
        if grown.flow.lost === nothing && length(grown.flow.reached) <= MAX_ANSWERED_METHODS && (!isempty(grown.open) || untyped(grown.codeinfos))
            local answers = flow_answers(grown.flow, grown.codeinfos, copy(counted))
            for _ in 1:ANSWER_ROUNDS
                answers === nothing && break
                local narrowed = grow(answers)
                narrowed === nothing && break
                local wider = widen_answers(answers)
                wider === nothing && answers_hold(answers, narrowed.flow, narrowed.codeinfos) && (grown = narrowed)
                answers = wider
            end
        end
        local codeinfos, notes, parents, open, flow, reached = grown
        # an entry whose every call ends at a name that nothing defines is a mistake in the program (a misspelled name, a package not loaded)
        trim === :safe && for emi in entry_mis
            local (name, ci, k) = @something undefined_name(emi, codeinfos, world) continue
            reject!(ProgramError("every call of $(emi.def.name) ends in an UndefVarError: $(name.name) is not defined in $(julia_text(name.mod)), read in $(_exception_mode_location(ci, k, parents))"), at)
        end
        local stops = isempty(open) && flow.lost !== nothing ? String[] : rewrite_open_calls!(flow, codeinfos, assert_types)
        trim === :unsafe_warn && stop_unmade!(stops, codeinfos)
        _rewrite_must_throw_calls!(codeinfos, world, layers, libraries)
        # no call of a body that only stands in for an answer is left to run
        for (_, ci, src) in flow_bodies(codeinfos), e in src.code
            Meta.isexpr(e, :(=)) && (e = e.args[2])
            Meta.isexpr(e, :invoke) || continue
            local called = e.args[1] isa Core.CodeInstance ? Core.Compiler.get_ci_mi(e.args[1]) : e.args[1]::Core.MethodInstance
            called.def isa Method && stands_in(called.def, called.specTypes) &&
                reject!(Unquarantined("src/julia/subset.jl check_subset: a call of $(called.def.name) in $(Core.Compiler.get_ci_mi(ci).def), whose answer turns on types the type flow did not find$(flow.lost === nothing ? "" : " ($(flow.lost))")"), at)
        end
        _check_export_names(resolved, codeinfos, at)
        # the runtime's initializers, inferred at the program's world by this constructor too, the one place a
        # program's inference runs (K1.1): the analysis nir_binding_value reads (runtime_init_bindings), memoised
        # across worlds while Julia says it holds
        runtime_init_analysis!(world)
        # each root and declared entry queued is inferred into the closed world, Julia's answer for a queued item;
        # one missing is WasmTarget's own defect
        for r in roots
            any(x -> x isa Core.CodeInstance && x.def === r, codeinfos) ||
                reject!(Internal("src/julia/subset.jl check_subset: the runtime entry point $r is not in the closed world"), at)
        end
        for emi in entry_mis
            any(x -> x isa Core.CodeInstance && x.def === emi, codeinfos) ||
                reject!(Internal("src/julia/subset.jl check_subset: declared entry $(julia_text(emi)) is not in the closed world"), at)
        end
        return new(entry, resolved, codeinfos, notes, parents, world, reached, standalone, host_modules, libraries, layers, exception_mode, ir_cache, trim === :unsafe_warn ? stops : nothing)
    end
end

# The read of a name nothing defines that every call of `entry` comes to, with the body and the statement of it, where no call returns without one:
# no path from the body's first statement to a return passes by them all, a call of a body that cannot return for the same reason being one. A
# program is closed, so the name stays undefined. One read in a `try`, or on some paths only, is Julia's UndefVarError as the program runs
@quarantine pin"julia/src/rtutils.c:142 jl_undefined_var_error" "a name no module defines, dart's compile-time error, which Julia raises as the read runs" Base.lookup_binding_partition function undefined_name(entry::Core.MethodInstance, codeinfos::Vector{Any}, world::UInt)::Union{Nothing,Tuple{GlobalRef,Core.CodeInstance,Int}}
    local undefined(@nospecialize(x))::Bool = x isa GlobalRef && Base.is_some_guard(Base.binding_kind(Base.lookup_binding_partition(world, x)))
    local named(@nospecialize(e)) = undefined(e) ? e : e isa Core.ReturnNode && isdefined(e, :val) ? named(e.val) : !(e isa Expr) ? nothing :
        e.head === :(=) ? named(e.args[2]) : (k = findfirst(undefined, e.args); k === nothing ? nothing : e.args[k])
    any(((_, _, src),) -> any(e -> named(e) !== nothing, src.code), flow_bodies(codeinfos)) || return nothing
    local bodies = IdDict{Core.MethodInstance,Tuple{Core.CodeInstance,Core.CodeInfo}}(Core.Compiler.get_ci_mi(ci) => (ci, src) for (_, ci, src) in flow_bodies(codeinfos))
    local seen = Base.IdSet{Core.MethodInstance}()
    local ends_at(mi::Core.MethodInstance) = begin
        # (a body met again calls itself, or was found to return)
        (mi in seen || !haskey(bodies, mi)) && return nothing
        push!(seen, mi)
        local ci, src = bodies[mi]
        local found, todo, walked = nothing, Int[1], BitSet()
        while !isempty(todo)
            local pc = pop!(todo)
            pc in walked && continue
            push!(walked, pc)
            local e = src.code[pc]
            local name = named(e)
            local at = name === nothing ? nothing : (name, ci, pc)
            local call = Meta.isexpr(e, :(=)) ? e.args[2] : e
            at === nothing && Meta.isexpr(call, :invoke) &&
                (at = ends_at(call.args[1] isa Core.CodeInstance ? Core.Compiler.get_ci_mi(call.args[1]) : call.args[1]::Core.MethodInstance))
            at === nothing || (found = something(found, at); continue)
            if e isa Core.ReturnNode
                isdefined(e, :val) && return nothing
            elseif e isa Core.GotoNode
                push!(todo, e.label)
            elseif e isa Core.GotoIfNot
                push!(todo, e.dest, pc + 1)
            elseif src.ssavaluetypes[pc] !== Union{}
                e isa Core.EnterNode && e.catch_dest > 0 && push!(todo, e.catch_dest)
                push!(todo, pc + 1)
            end
        end
        return found
    end
    return ends_at(entry)
end

# Julia's closed-world inference for trimming at `world`, of its queue: the entry's MethodInstance and
# each @ccallable as `svec(rettype, signature)`, the item juliac queues for one
# (juliac-buildscript.jl's jl_add_ccallable_entrypoints), whose specialization the inference compiles
# and whose record it keeps for the verifier. It is typeinf_ext_toplevel's trim entry over
# WasmInterpreter (lib/WasmInterpreter), so the closed world is inferred over WasmTarget's overlays,
# walked by Julia's own Compiler.compile!; the walk lives in that package, whose image holds its
# compiled code apart from WasmTarget's. Its leaves are the methods of the table of the functions the
# code generator lowers at their call (LOWERED_PRIMITIVES, src/julia/lowered.jl): no body of one is
# inferred into the closed world.
@quarantine pin"julia/Compiler/src/typeinfer.jl:1534 typeinf_ext_toplevel" "the closed world is inferred by Julia's trim entry over WasmTarget's interpreter, a package of its own, its leaves the functions the code generator lowers at their call" WasmTarget.infer_closed_world _trim_infer(queue::Vector{Any}, world::UInt, layers::OverlayLayers = OverlayLayers(), libraries::Vector{CLibrary} = CLibrary[]; codeinfos::Vector{Any} = Any[], queues::Union{Nothing,Base.RefValue{Union{Nothing,Tuple{Core.Compiler.CompilationQueue,Core.Compiler.CompilationQueue}}}} = nothing, answers::Union{Nothing,FlowAnswers} = nothing)::Vector{Any} =
    infer_closed_world(queue, world; leaves = Core.Method[p.method for p in LOWERED_PRIMITIVES], layers = layers, codeinfos = codeinfos, queues = queues, answers = answers, libraries = libraries)

# Julia's inference of one runtime initializer's closed world at `world`, as juliac's trim infers each module of the
# init list as an entrypoint (julia/src/precompile.c:98 jl_write_compiler_output), unverified (TRIM_NO: Base's
# initializers are trimmed only once juliac stubs their host setup, which WasmTarget does not do), never queued into
# the program's closed world (no __init__ is compiled, dev/MODULE_INIT.md). Its one caller is init_world_bindings,
# reached only from ClosedWorld's constructor (runtime_init_analysis!), the one place a program's inference runs (K1.1)
@quarantine pin"julia/Compiler/src/typeinfer.jl:1534 typeinf_ext_toplevel" "the runtime initializers' closed worlds are inferred by Julia's trim entry, unverified, as juliac's trim infers the init list's entrypoints (julia/Compiler/src/typeinfer.jl:1534 typeinf_ext_toplevel)" Core.Compiler.typeinf_ext_toplevel function _infer_initializer(mi::Core.MethodInstance, world::UInt)::Vector{Any}
    @static if VERSION >= v"1.13-"
        return Core.Compiler.typeinf_ext_toplevel(Any[mi], [world], Core.Compiler.TRIM_NO, false)
    else
        return Core.Compiler.typeinf_ext_toplevel(Any[mi], [world], Core.Compiler.TRIM_NO)
    end
end

# whether code of this owner belongs to a closed world inferred with `layers`: the code every compile shares, or
# the code inferred under this program's own FlowAnswers (WasmCacheOwner.answers)
@quarantine pin"julia/Compiler/src/types.jl:419 cache_owner" "whether a CodeInstance's owner is one WasmTarget's interpreter infers under" WasmTarget.WasmCacheOwner _closed_world_owner(@nospecialize(owner), layers::OverlayLayers, program::UInt)::Bool =
    owner isa WasmCacheOwner && owner.layers === layers && owner.program === program

# Julia's trim verifier over the closed world: TrimVerifier.get_verify_typeinf_trim (Julia's
# Compiler/src/verifytrim.jl) with two changes. Julia's takes as a resolved callee only a native
# CodeInstance (owner nothing), where every one the closed world holds is WasmTarget's
# (`WasmCacheOwner`, src/julia/interpreter.jl); and a call of a function the code generator lowers at its
# call is resolved, as a foreigncall is, its body none of the closed world's; each body is judged by Julia's own verify_codeinstance!, and each queued
# ccallable's svec by Julia's check of its declared return against inference (CCallableMissing), as
# 1.12 and 1.13 write it. Julia's reads the world counter again (verifytrim.jl:301); this one judges
# `this_world`, check_subset's, the world the closed world was inferred at (ClosedWorld.world).
@quarantine pin"precedent(julia: Compiler/src/verifytrim.jl:300 get_verify_typeinf_trim)" "Julia's trim verifier resolves a callee among native CodeInstances alone; the closed world's are WasmTarget's" Core.Compiler.TrimVerifier.verify_codeinstance! function _verify_trim(codeinfos::Vector{Any}, this_world::UInt, at::String, layers::OverlayLayers = OverlayLayers(), libraries::Vector{CLibrary} = CLibrary[]; from::Int = 1, inspected::Base.IdSet{Core.CodeInstance} = Base.IdSet{Core.CodeInstance}(), caches::IdDict{Core.MethodInstance,Core.CodeInstance} = IdDict{Core.MethodInstance,Core.CodeInstance}(), errors::Core.Compiler.TrimVerifier.ErrorList = Core.Compiler.TrimVerifier.ErrorList(), parents::Core.Compiler.TrimVerifier.ParentMap = Core.Compiler.TrimVerifier.ParentMap(), verified::Base.IdSet{Core.CodeInstance} = Base.IdSet{Core.CodeInstance}())::Tuple{Core.Compiler.TrimVerifier.ErrorList,Core.Compiler.TrimVerifier.ParentMap}
    local interp = Core.Compiler.NativeInterpreter(this_world)
    local program = program_key(libraries)
    for i in from:length(codeinfos)
        local item = codeinfos[i]
        item isa Core.CodeInstance || continue
        push!(inspected, item)
        if _closed_world_owner(item.owner, layers, program) && item.min_world <= this_world <= item.max_world
            local mi = Core.Compiler.get_ci_mi(item)
            mi === item.def && (caches[mi] = item)
        end
    end
    for i in from:length(codeinfos)
        local item = codeinfos[i]
        if item isa Core.CodeInstance
            item in verified && continue
            push!(verified, item)
            local src = codeinfos[i + 1]
            src isa Core.CodeInfo ||
                reject!(Internal("src/julia/subset.jl: the closed world's CodeInstance at $i is followed by a $(typeof(src)), not its CodeInfo"), at)
            # a call of a function the code generator lowers at its call (lowered_primitive) is resolved: it has
            # no body in the closed world, its CodeInstance the native one its answer came from (the
            # WasmInterpreter's leaf), as Julia's verifier takes a foreigncall
            for st in src.code
                local e = Meta.isexpr(st, :(=)) ? st.args[2] : st
                Meta.isexpr(e, :invoke) && e.args[1] isa Core.CodeInstance && lowered_primitive(Core.Compiler.get_ci_mi(e.args[1])) !== nothing &&
                    push!(inspected, e.args[1])
            end
            Core.Compiler.TrimVerifier.verify_codeinstance!(interp, item, src, inspected, caches, parents, errors)
        elseif item isa Core.SimpleVector
            local rt = item[1]::Type
            local sig = item[2]::Type
            local asrt = Any
            local valid = @static if VERSION >= v"1.13-"
                local mi = ccall(:jl_get_specialization1, Any, (Any, Csize_t, Cint), sig, this_world, 0)
                if mi isa Core.MethodInstance && sig <: (mi.def::Method).sig
                    local ci = get(caches, mi, nothing)
                    ci isa Core.CodeInstance ? (asrt = ci.rettype; true) : false
                else
                    false
                end
            else
                local ptr = ccall(:jl_get_specialization1, Ptr{Cvoid}, (Any, Csize_t, Cint), sig, this_world, 0)
                if ptr !== C_NULL
                    local mi = unsafe_pointer_to_objref(ptr)::Core.MethodInstance
                    local ci = get(caches, mi, nothing)
                    ci isa Core.CodeInstance ? (asrt = ci.rettype; true) : false
                else
                    false
                end
            end
            if !valid
                push!(errors, false => Core.Compiler.TrimVerifier.CCallableMissing(rt, sig, "unresolved ccallable"))
            elseif !(asrt <: rt)
                push!(errors, Core.Compiler.hasintersect(asrt, rt) => Core.Compiler.TrimVerifier.CCallableMissing(asrt, sig, "ccallable declared return type does not match inference"))
            end
        end
    end
    return (errors, parents)
end

# The program's @ccallable members among an inferred closed world, each as juliac queues it,
# `svec(rettype, signature)` (Method.ccallable): a ccallable the entry reaches is exported
# (functions.jl's getExportName), so Julia's verifier judges its declared signature and return. juliac
# queues every ccallable of its image only when it builds a library (--compile-ccallable,
# juliac-buildscript.jl's jl_add_ccallable_entrypoints); an executable's one entry, main, queues none.
# WasmTarget compiles one entry as an executable does, and exports the ccallables that entry reaches,
# dart2wasm's precedent: TFA keeps a wasm:export member the program's libraries declare, and the
# program here is what the entry reaches (A54S2)
@quarantine pin"julia/Compiler/src/typeinfer.jl:1451 compile!" "a ccallable is queued for Julia's trim inference as its Method's svec(rettype, signature)" Core.Method function _reached_ccallables(codeinfos::Vector{Any}, from::Int = 1, seen::Base.IdSet{Method} = Base.IdSet{Method}())::Vector{Any}
    local out = Any[]
    for i in from:length(codeinfos)
        local x = codeinfos[i]
        x isa Core.CodeInstance && x.def isa Core.MethodInstance || continue
        local m = x.def.def
        m isa Method && isdefined(m, :ccallable) && !(m in seen) || continue
        push!(seen, m)
        push!(out, m.ccallable)
    end
    return out
end

"""
    libjulia_ports(name) -> Tuple{Vararg{Function}}

The runtime ports a foreign call of the libjulia function `name` lowers to, the one table of them: its first the
port the code generator calls for the foreign call (src/intrinsics.jl's arm for it), the rest the ports what that
port makes at run time reaches; none for a name lowered inline or not lowered. Julia's codegen calls its runtime's
function for a foreign call of a libjulia symbol (julia/src/ccall.cpp:1419 emit_ccall), its runtime linked whole
into every process; a WasmTarget module holds a port where its program reaches it, as dart compiles a runtime
member its program reaches (TFA). `jl_type_unionall`, Julia's inliner's foreign call of every UnionAll(v, t) whose
v is a TypeVar (Compiler/src/ssair/inlining.jl:1745), lowers to the port src/julia/runtime/jltypes.jl
jl_type_unionall, whose UnionAlls made at run time reach jl_egal_unionall, their egal (Julia's jl_egal's unionall
arm, builtins.c:167 egal_types), which the egal arm calls. `jl_types_equal` (Base's == of two types,
base/operators.jl:295) lowers to the port jl_types_equal, which the types_equal arm calls where no key splits the
operands; `jl_type_hash` (Base's hash of a type, base/hashing.jl:32) to the port jl_type_hash; `jl_symbol_n` (Core's
_Symbol, base/boot.jl:683, and Base's Symbol of a SubString{String}) to the port src/julia/runtime/rtutils.jl
jl_symbol_n, which reads its bytes through the managed pointer. A builtin is keyed
by itself: Julia's codegen emits a call of the builtin Core.finalizer as its runtime's jl_f_finalizer
(julia/src/builtins.c:2078), whose port is src/julia/runtime/rtutils.jl jl_gc_add_finalizer_, which the finalizer
arm calls. A module's binding queries, `jl_is_const` and `jl_is_binding_deprecated` (julia/src/module.c:1800,
:1853), lower to their ports in src/julia/runtime/bindings.jl, and the builtin Core.isdefinedglobal (julia/src/builtins.c:1353
jl_f_isdefinedglobal) to its port jl_f_isdefinedglobal, each reading the module binding table. The builtin `<:`
(julia/src/builtins.c:572 jl_f_issubtype) of two type values only run time knows lowers to jl_subtype
(src/julia/runtime/jltypes.jl), the run-time subtype walk inside Julia's loops over its union decisions, which no
program reaches but by that call (or by jl_types_equal's port, its caller). A module's bindings,
`jl_get_module_binding`, `jl_module_globalref`, `jl_get_binding_partition`, `jl_bpart_get_kind` and
`jl_bpart_get_restriction_value` (julia/src/module.c, julia/src/julia.h), to their ports there, each reading the
table's Binding entries.
"""
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "Julia's emit_ccall keys a libjulia function's lowering by its name (its is_libjulia_func, :1464); a WasmTarget module's port for one is the runtime function its code generator calls for it" Core.Symbol function libjulia_ports(name::Union{Core.Symbol,Tuple{Core.Symbol,String}})::Tuple{Vararg{Function}}
    local entry = libjulia_func(name)
    return entry === nothing ? () : entry[2]
end

"""
    runtime_port_rows() -> Tuple{Vararg{Pair}}

The one table of runtime ports (C1, K1.4): a row per libjulia function a WasmTarget module lowers, keyed by its C
name, per function of a library Julia's process links that Base calls, keyed by the `(name, library)` Base writes
(libgmp's mpz functions), and per builtin whose runtime function it calls, keyed by the builtin itself; each row's value is its intrinsic
arm (the `Val` tag of src/intrinsics.jl's generateStaticIntrinsic arm that lowers the foreign call, nothing where no
foreign-call arm lowers it) and its runtime ports (the functions of src/julia/runtime the arm calls, the first the one
it calls, the rest what that port reaches at run time). Julia's codegen keys libjulia's special functions by name in
one chain of `is_libjulia_func` tests (julia/src/ccall.cpp:1419 emit_ccall, :1464) and a builtin by its identity;
here both are rows of one table, which the intrinsic arm dispatches through and the closed world queues its ports
from (libjulia_func, libjulia_ports), so a name lowered is a name queued. `jl_genericmemory_owner`,
`jl_no_exc_handler`, `wt_assert_type`, `jl_alloc_genericmemory`, `jl_string_ptr`, `jl_value_ptr`, `jl_ptr_to_genericmemory`,
`jl_ptr_to_array_1d` and `jl_get_tls_world_age` are lowered inline, with no port; the libcalls the half intrinsics
make (`julia__gnu_h2f_ieee`, `julia__gnu_f2h_ieee`, `__extendhfsf2`) and the builtins' rows have ports and no
foreign-call arm. A function, not a const: the ports are defined after this file (src/julia/runtime). Checked when the
package loads (construction_check(::Val{:RUNTIME_PORTS}), check_runtime_ports).
"""
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "Julia's emit_ccall lowers each of libjulia's special functions by its name in one chain of is_libjulia_func tests (julia/src/ccall.cpp:1419 emit_ccall) and its codegen calls a builtin's runtime function by the builtin's identity; a WasmTarget module's lowering of one is an intrinsic arm, its ports the runtime functions that arm calls, one row each of one table" Core.Pair runtime_port_rows()::Tuple{Vararg{Pair{<:Union{Core.Symbol,Core.Builtin,Tuple{Core.Symbol,String}},<:Tuple{Union{Nothing,Core.Symbol},Tuple{Vararg{Function}}}}}} = (
    :jl_genericmemory_owner => (:genericmemory_owner, ()),
    :jl_no_exc_handler => (:no_exc_handler, ()),
    :wt_assert_type => (:assert_type, ()),
    :jl_types_equal => (:types_equal, (jl_types_equal,)),
    :jl_type_unionall => (:type_unionall, (jl_type_unionall, jl_egal_unionall)),
    :jl_type_hash => (:type_hash, (jl_type_hash,)),
    :jl_is_const => (:module_binding_query, (jl_is_const,)),
    :jl_is_binding_deprecated => (:module_binding_query, (jl_is_binding_deprecated,)),
    :jl_symbol_n => (:symbol_n, (jl_symbol_n,)),
    :jl_alloc_genericmemory => (:alloc_genericmemory, ()),
    :jl_string_ptr => (:string_ptr, ()),
    :jl_value_ptr => (:value_ptr, ()),
    :jl_ptr_to_genericmemory => (:ptr_to_genericmemory, ()),
    :jl_ptr_to_array_1d => (:ptr_to_array_1d, ()),
    :jl_ptr_to_array => (:ptr_to_array, ()),
    # a module's bindings (julia/src/module.c, julia/src/julia.h), each its port reading the table's Binding entries
    :jl_get_module_binding => (:binding_port, (jl_get_module_binding,)),
    :jl_module_globalref => (:binding_port, (jl_module_globalref,)),
    :jl_get_binding_partition => (:binding_port, (jl_get_binding_partition,)),
    :jl_bpart_get_kind => (:binding_port, (jl_bpart_get_kind,)),
    :jl_bpart_get_restriction_value => (:binding_port, (jl_bpart_get_restriction_value,)),
    # Core.getptls's foreign call (julia/base/boot.jl:486) and a C finalizer's registration (julia/base/gcutils.jl:90
    # finalizer of a Ptr{Cvoid}), each its port in src/julia/runtime/gc.jl, as finalize's, WeakRef's and GC.gc's are
    :jl_get_ptls_states => (:library_port, (jl_get_ptls_states,)),
    :jl_gc_add_ptr_finalizer => (:library_port, (jl_gc_add_ptr_finalizer,)),
    :jl_finalize_th => (:library_port, (jl_finalize_th,)),
    :jl_gc_new_weakref_th => (:library_port, (jl_gc_new_weakref_th,)),
    :jl_gc_collect => (:library_port, (jl_gc_collect,)),
    # Base's scheduler's calls (julia/base/task.jl, julia/base/partr.jl, julia/base/threadingconstructs.jl), each its port in
    # src/julia/runtime/task.jl; a switch's second port is what the host starts a task's stack by
    :jl_new_task => (:library_port, (jl_new_task,)),
    :jl_module_name => (:library_port, (jl_module_name,)),
    :jl_module_parent => (:library_port, (jl_module_parent,)),
    :jl_argument_datatype => (:library_port, (jl_argument_datatype,)),
    :jl_field_index => (:library_port, (jl_field_index,)),
    :jl_has_free_typevars => (:library_port, (jl_has_free_typevars,)),
    :jl_get_current_task => (:library_port, (jl_get_current_task,)),
    :jl_object_id => (:library_port, (jl_object_id_of_type,)),
    :jl_set_next_task => (:library_port, (jl_set_next_task,)),
    :jl_get_next_task => (:library_port, (jl_get_next_task,)),
    :jl_switch => (:library_port, (jl_switch, jl_task_entry)),
    :jl_is_task_started => (:library_port, (jl_is_task_started,)),
    :jl_get_task_tid => (:library_port, (jl_get_task_tid,)),
    :jl_gc_safepoint => (:library_port, (jl_gc_safepoint,)),
    :jl_set_precompile_field_replace => (:library_port, (jl_set_precompile_field_replace,)),
    :jl_generating_output => (:library_port, (jl_generating_output,)),
    :jl_iolock_begin => (:library_port, (jl_iolock_begin,)),
    :jl_iolock_end => (:library_port, (jl_iolock_end,)),
    :jl_close_uv => (:library_port, (jl_close_uv,)),
    :jl_set_task_tid => (:library_port, (jl_set_task_tid,)),
    :jl_get_task_threadpoolid => (:library_port, (jl_get_task_threadpoolid,)),
    :jl_set_task_threadpoolid => (:library_port, (jl_set_task_threadpoolid,)),
    :jl_task_get_next => (:library_port, (jl_task_get_next,)),
    :jl_wakeup_thread => (:library_port, (jl_wakeup_thread,)),
    :jl_wakeup_threadpool => (:library_port, (jl_wakeup_threadpool,)),
    :jl_threadpoolid => (:library_port, (jl_threadpoolid,)),
    :jl_get_ptls_rng => (:library_port, (jl_get_ptls_rng,)),
    :jl_set_ptls_rng => (:library_port, (jl_set_ptls_rng,)),
    :jl_enter_threaded_region => (:library_port, (jl_enter_threaded_region,)),
    :jl_exit_threaded_region => (:library_port, (jl_exit_threaded_region,)),
    :jl_in_threaded_region => (:library_port, (jl_in_threaded_region,)),
    :jl_process_events => (:library_port, (jl_process_events,)),
    # a function of a library Julia's process links, which Base calls by `(name, library)`: libgmp's, libmpfr's and
    # libpcre2-8's, each its port in src/julia/runtime, keyed by the name and the library as Base names it (GMP.libgmp, the one
    # string Julia's codegen loads it by, julia/src/ccall.cpp:571 interpret_symbol_arg); a name of another library has no row
    # (C_LIBRARY_PORTS). BigInt's finalizer, `cglobal((:__gmpz_clear, libgmp))` (julia/base/gmp.jl:71), is the address its port is
    (k => (:library_port, (p,)) for (k, p) in C_LIBRARY_PORTS)...,
    :jl_genericmemory_to_string => (:library_port, (jl_genericmemory_to_string,)),
    :jl_rand => (:library_port, (jl_rand,)),
    :strlen => (:library_port, (strlen,)),
    :strcmp => (:library_port, (strcmp,)),
    :memchr => (:library_port, (memchr,)),
    :memrchr => (:library_port, (memrchr,)),
    :memcmp => (:library_port, (memcmp,)),
    :memhash_seed => (:library_port, (memhash_seed_at,)),
    (k => (:library_port, (p,)) for (k, p) in (:malloc => malloc, :calloc => calloc, :realloc => realloc, :free => free,
        :jl_malloc => jl_malloc, :jl_calloc => jl_calloc, :jl_realloc => jl_realloc, :jl_free => jl_free))...,
    :jl_get_tls_world_age => (:tls_world_age, ()),
    # Julia's runtime exports of half_to_float and float_to_half (julia/src/runtime_intrinsics.c:286 julia__gnu_h2f_ieee,
    # :292 julia__gnu_f2h_ieee), the libcalls a soft-promoted half's conversions make (half_ports)
    :julia__gnu_h2f_ieee => (nothing, (julia_half_to_float,)),
    :julia__gnu_f2h_ieee => (nothing, (julia_float_to_half,)),
    # compiler-rt's own __extendhfsf2 (compiler-rt/lib/builtins/extendhfsf2.c), an arithmetic operand's extension, which
    # keeps a signalling NaN signalling
    :__extendhfsf2 => (nothing, (extendhfsf2,)),
    # a builtin, keyed by itself: Julia's codegen calls Core.finalizer's runtime function jl_f_finalizer
    # (julia/src/builtins.c:2078) and Core.isdefinedglobal's jl_f_isdefinedglobal (julia/src/builtins.c:1353)
    Core.finalizer => (nothing, (jl_gc_add_finalizer_,)),
    Core.isdefinedglobal => (nothing, (jl_f_isdefinedglobal,)),
    # a region with a dynamic scope: what its enter, its leave, a catch and a host's call of an export read and write
    Core.current_scope => (nothing, (jl_f_current_scope, jl_enter_scope, jl_set_scope)),
    Core.:(<:) => (nothing, (jl_subtype,)),
)

"""
    RUNTIME_PORTS

The one table of runtime ports (C1, K1.4): the constant binding of `runtime_port_rows`, which returns the
table's rows once `src/julia/runtime` has loaded; asserted at package load by
`construction_check(::Val{:RUNTIME_PORTS})` (`check_runtime_ports`) and checked by `check_precedents` (L202).

precedent(julia: julia/src/ccall.cpp:1464 is_libjulia_func, Julia's own one table of libjulia's special functions).
Julia's differs: the ports load after this file, so the binding holds the table builder `runtime_port_rows` and
the load checks `RUNTIME_PORTS()` against the runtime's files and the intrinsifier's arms.
"""
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the one table of runtime ports bound as RUNTIME_PORTS so construction_check(::Val{:RUNTIME_PORTS}) and check_precedents verify its precedent, as Julia keys libjulia's special functions in one table (julia/src/ccall.cpp:1464 is_libjulia_func)" Core.typeof const RUNTIME_PORTS::typeof(runtime_port_rows) = runtime_port_rows

# the table's rows by their keys, made when one is first asked for, after the ports are defined
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the rows of the one table, looked up by the function's name" Base.OncePerProcess const PORT_ROWS_BY_KEY = Base.OncePerProcess{IdDict{Any,Any}}(() -> IdDict{Any,Any}(runtime_port_rows()))

# a library as Base names it, by its file, where a package names it by the name it is loaded under, `:libgmp`; any other as it is
@quarantine pin"julia/src/ccall.cpp:571 interpret_symbol_arg" "a library of Julia's own process, which its loader finds by either name" Base.dirname function library_file(name::Core.Symbol, library::String)::String
    (dirname(library) != "" || haskey(C_LIBRARY_PORTS, (name, library))) && return library
    for (own, file) in keys(C_LIBRARY_PORTS)
        own === name && library_stem(file) == library_stem(library) && return file
    end
    return library
end

"""
    libjulia_func(key) -> Union{Nothing,Tuple{Union{Nothing,Symbol},Tuple{Vararg{Function}}}}

The row of the one table of runtime ports (runtime_port_rows) keyed by `key`, a libjulia function's C name or a
builtin: its intrinsic arm and its ports; nothing for a key the table does not hold.
"""
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "Julia's codegen reads a libjulia function's lowering from its name (julia/src/ccall.cpp:1464 is_libjulia_func); a WasmTarget module reads the row of the one table of runtime ports" Core.Symbol function libjulia_func(key::Union{Core.Symbol,Core.Builtin,Tuple{Core.Symbol,String}})::Union{Nothing,Tuple{Union{Nothing,Core.Symbol},Tuple{Vararg{Function}}}}
    if key isa Tuple # a row of C_LIBRARY_PORTS
        local port = get(C_LIBRARY_PORTS, key, nothing)
        return port === nothing ? nothing : (:library_port, (port,))
    end
    return get(PORT_ROWS_BY_KEY(), key, nothing)
end
@quarantine pin"julia/src/builtins.c:2078 jl_f_finalizer" "a builtin's ports are its row of the one table of runtime ports (runtime_port_rows)" Core.Builtin function libjulia_ports(f::Core.Builtin)::Tuple{Vararg{Function}}
    local entry = libjulia_func(f)
    return entry === nothing ? () : entry[2]
end
# a foreign call's or a cglobal's `(name, library)` as Julia's codegen reads it (julia/src/ccall.cpp:571
# interpret_symbol_arg), each element by static_eval (_nir_static_eval, the one reading of a known value): Julia
# 1.12's call of Core.tuple and Julia 1.13's tuple syntax; nothing where an element is computed at run time (the NIR
# rejects it there, located, _nir_ccall_name); `bindings` the closed world's NirBindings (src/julia/nir.jl, which loads after this file)
@quarantine pin"julia/src/ccall.cpp:571 interpret_symbol_arg" "Julia's codegen reads a foreign call's `(name, library)` by static_eval, a tuple when known" Base.something function _library_name(x, bindings)::Union{Tuple{Symbol,String},Nothing}
    local v = if Meta.isexpr(x, :tuple)
        local vals = Any[_nir_static_eval(a, bindings) for a in x.args]
        any(isnothing, vals) ? nothing : Tuple(something(v) for v in vals)
    else
        local known = _nir_static_eval(x, bindings)
        known === nothing ? nothing : something(known)
    end
    return library_function(v)
end
# a function of a library by its name and the library's, each a Symbol or a String as Julia's codegen reads them
# (julia/src/ccall.cpp:571 interpret_symbol_arg); libmpfr by the name Base's MPFR loads it by, where Base.MPFR, Random and Printf
# also write `:libmpfr`, which the dynamic linker finds as the same library
@quarantine pin"julia/src/ccall.cpp:571 interpret_symbol_arg" "Julia's codegen reads a foreign call's name and library as symbols or strings, and dlopen finds one library by several names; a module's ports are keyed by one" Core.String function library_function(@nospecialize(v))::Union{Tuple{Symbol,String},Nothing}
    v isa Tuple{Union{Symbol,String},Union{Symbol,String}} || return nothing
    local lib = String(v[2])
    return (Symbol(v[1]), lib == "libmpfr" ? Base.MPFR.libmpfr : lib)
end

# the type a C function takes or returns for the Julia type a foreign call declares: the Ptr a Ref converts to, an enum's number
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "Julia passes a Ref argument as the pointer unsafe_convert makes of it and an enum as its integer" Core.Ptr c_abi_type(@nospecialize(T::Type))::Type =
    T <: Base.Enums.Enum && isprimitivetype(T) ? Base.Enums.basetype(T) : T <: Ref && !(T <: Ptr) && T isa DataType && isabstracttype(T) ? Ptr{eltype(T)} : T

"""
    check_runtime_ports(rows, lower, self_type, node_type) -> Int

The one table of runtime ports' check (K1.4), run when the package loads: each key is one row; each port is the
value of exactly one row, a function every method of which src/julia/runtime defines; each row's arm is a method of
`lower` (src/intrinsics.jl's generate_static_intrinsic) taking a `node_type`; and each such method's arm is some
row's, so no arm lowers a name the table lacks and no name is lowered by an arm that does not exist. Throws a
`ConstructionViolation` naming every row, port and arm that fails.

precedent(julia: julia/src/ccall.cpp:1464 is_libjulia_func, Julia's own one table of libjulia's special functions).
Julia's differs: the rows are data whose ports and arms are functions of this package, so the load checks them
against the runtime's files and the intrinsifier's methods.
"""
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "Julia keys its libjulia special functions in one table of names (julia/src/ccall.cpp:1464 is_libjulia_func); the table's rows are data, so the load checks each against the runtime's files and the intrinsifier's arms" Base.hasmethod function check_runtime_ports(rows::Tuple, @nospecialize(lower::Function), self_type::Type, node_type::Type)::Int
    local out = String[]
    local runtime_dir = joinpath(@__DIR__, "runtime")
    local arms = Set{Core.Symbol}()
    for (k, (arm, ports)) in rows
        count(r -> r.first === k, rows) == 1 || push!(out, "$k is two rows")
        for p in ports
            count(r -> any(q -> q === p, r.second[2]), rows) == 1 || push!(out, "the port $p is the value of more than one row")
            local ms = methods(p)
            isempty(ms) && push!(out, "the port $p of $k has no method")
            for m in ms
                _inside(abspath(string(m.file)), runtime_dir) ||
                    push!(out, "the port $p of $k is defined at $(m.file):$(m.line), not in src/julia/runtime")
            end
        end
        arm === nothing && continue
        push!(arms, arm)
        Base.hasmethod(lower, Tuple{self_type, Val{arm}, node_type}) || push!(out, "$k's arm $arm is no method of $lower taking a $node_type")
    end
    for m in methods(lower)
        local sig = Base.unwrap_unionall(m.sig)
        length(sig.parameters) == 4 && sig.parameters[4] === node_type || continue
        for v in Base.uniontypes(sig.parameters[3])
            v isa DataType && v <: Val && v.parameters[1] isa Core.Symbol || continue
            v.parameters[1] in arms || push!(out, "the arm $(v.parameters[1]) ($(m.file):$(m.line)) lowers no row of the table")
        end
    end
    isempty(out) || throw(ConstructionViolation("RUNTIME_PORTS", join(out, "; ")))
    return 0
end

# the one table of runtime ports' assertion (K1.4), run when the package loads, over the intrinsifier's arms
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the one table of runtime ports is checked when the package loads, against the runtime's files and the intrinsifier's arms, as Julia's build fails on a libjulia name its codegen keys and does not define (julia/src/ccall.cpp:1419 emit_ccall)" Base.Val construction_check(::Val{:RUNTIME_PORTS})::Int =
    check_runtime_ports(RUNTIME_PORTS(), Dart2Wasm.generate_static_intrinsic, Dart2Wasm.Intrinsifier, NirForeignCall)

# The runtime ports a closed world's foreign calls reach: each foreign call's libjulia_ports, in the order the closed
# world first meets them, each queued as a runtime root is (_runtime_roots), its one method's specialization
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "Julia's codegen calls its runtime's function for a foreign call of a libjulia symbol; a WasmTarget module holds the port where a statement reaches it, as dart compiles a runtime member its program reaches" Core.CodeInfo function reached_runtime_ports(codeinfos::Vector{Any}, world::UInt)::Vector{Function}
    local out = Function[]
    local bindings = NirBindings(world)
    local rows = IdDict{Any,Any}(runtime_port_rows())
    for x in codeinfos
        x isa Core.CodeInfo || continue
        for st in x.code
            # a call of a builtin, named directly or by a GlobalRef of any module whose binding at the program's world
            # holds it (Base.isdefinedglobal is Core's builtin), keyed by the builtin; a foreign call by its name. The
            # binding is read by NirBinding's one constructor, the one reader of a binding's facts (src/julia/nir.jl)
            local key = nothing
            if st isa Core.EnterNode && isdefined(st, :scope)
                key = Core.current_scope
            elseif Meta.isexpr(st, :call)
                local f = st.args[1]
                f isa Core.Builtin && (key = f)
                if f isa GlobalRef
                    local fb = NirBinding(world, f)
                    fb.defined && fb.value isa Core.Builtin && (key = fb.value)
                end
                # cglobal of a `(name, library)`, the address of that library's function (julia/src/ccall.cpp:690
                # emit_cglobal): keyed by the name, as the foreign call of it is
                key === Core.Intrinsics.cglobal && length(st.args) >= 2 && (key = _library_name(st.args[2], bindings))
            elseif Meta.isexpr(st, :foreigncall)
                # its name as the NIR reads it (static_eval, _nir_static_eval): quoted, literal or a constant
                # binding's, a Symbol or a String (or Julia 1.13's 1-element tuple syntax `Expr(:tuple, name)`),
                # libjulia's own function as nir_libjulia_func keys it
                local raw = Meta.isexpr(st.args[1], :tuple) && length(st.args[1].args) == 1 ? st.args[1].args[1] : st.args[1]
                local name = _nir_static_eval(raw, bindings)
                local nv = name === nothing ? nothing : something(name)
                nv isa Tuple{Union{Symbol,String}} && (nv = nv[1])
                nv isa Union{Symbol,String} && (key = Symbol(nv))
                # a `(name, library)` of a library Julia's process links (runtime_port_rows' Tuple keys)
                key === nothing && (key = _library_name(st.args[1], bindings))
            end
            key === nothing && continue
            local row = get(rows, key, nothing)
            row === nothing && continue
            for p in row[2]
                p in out || push!(out, p)
            end
        end
        # an intrinsic on a Float16, an operand's or its result's: the half routines its soft-promoted lowering calls
        _half_intrinsic(x, world) && foreach(p -> p in out || push!(out, p), half_ports())
    end
    return out
end

# The routines a soft-promoted half's lowering calls (src/intrinsics.jl Val(:half)): Julia's half_to_float and
# float_to_half and compiler-rt's __extendhfsf2 (src/julia/runtime/runtime_intrinsics.jl), the libcalls LLVM's wasm
# target makes, their entries of the one table (libjulia_ports), linked where a statement references them as a static link pulls an archive member (a function: the
# ports load after this file)
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a WasmTarget module holds a runtime port where a statement of its program reaches it, as Julia's codegen calls its runtime's function where it emits the call; a soft-promoted half's libcalls are reached by an intrinsic on a Float16" Core.Function half_ports()::Vector{Function} = Function[p for k in (:julia__gnu_h2f_ieee, :julia__gnu_f2h_ieee, :__extendhfsf2) for p in libjulia_ports(k)]

# whether a statement of `x` is an intrinsic call with a Float16 operand or result, read from Julia's inferred types:
# an SSA value's ssavaluetypes, an argument's slottypes, a literal's own type
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a soft-promoted half's libcall is reached where Julia's inferred code holds an intrinsic on a Float16, its types the CodeInfo's" Core.CodeInfo function _half_intrinsic(x::Core.CodeInfo, world::UInt)::Bool
    local types = x.ssavaluetypes
    types isa Vector{Any} || return false
    local slots = x.slottypes isa Vector{Any} ? x.slottypes : Any[]
    local half(t::Any) = Core.Compiler.widenconst(t) === Float16
    local operand_type(a::Any) = a isa Core.SSAValue ? types[a.id] : a isa Core.Argument ? get(slots, a.n, Any) :
        a isa Core.SlotNumber ? get(slots, a.id, Any) : a isa QuoteNode ? typeof(a.value) : a isa GlobalRef ? Any : typeof(a)
    for (i, st) in enumerate(x.code)
        Meta.isexpr(st, :call) || continue
        local f = st.args[1]
        # a GlobalRef callee is the value its const binding holds at the program's world, read by NirBinding's one constructor, the one
        # reader of a binding's facts (src/julia/nir.jl)
        if f isa GlobalRef
            local fb = NirBinding(world, f)
            fb.defined && fb.constant && (f = fb.value)
        end
        f isa Core.IntrinsicFunction || continue
        (half(types[i]) || any(a -> half(operand_type(a)), st.args[2:end])) && return true
    end
    return false
end

# A member's export name, or nothing: a @ccallable method's C name, the one Base.@ccallable records
# (Method.ccallable's third entry, `Base.@ccallable "name" f(...)`) else its function's name, as
# juliac's image exports it; the entry's, its function's name (dart's main). The one statement of the
# rule: util.jl's getWasmExportPragma reads it, and check_subset refuses two exports sharing a name
@quarantine pin"julia/src/codegen.cpp:7766 jl_generate_ccallable" "a declared entry's export name or a ccallable's C name recorded in Method.ccallable, else its function's" Core.Method function program_export_name(member::Core.MethodInstance, entries::Vector{Tuple{Core.MethodInstance,String}})::Union{String,Nothing}
    for (emi, ename) in entries
        emi === member && return ename
    end
    local method = member.def::Method
    isdefined(method, :ccallable) && return length(method.ccallable) == 3 ? method.ccallable[3]::String : string(method.name)
    # the runtime's one entry the host calls itself: a task's first run (src/julia/runtime/task.jl)
    method === only(methods(jl_task_entry)) && return string(method.name)
    return nothing
end

# Two members of the closed world exporting one name: a program juliac's image would export as one
# symbol, the user's to rename, a ProgramError naming both methods, located at `at` (WasmTarget's
# judgment, not Julia's verifier's)
@quarantine pin"julia/src/codegen.cpp:7766 jl_generate_ccallable" "a C name names one symbol of juliac's image; two methods sharing one are the program's error" Core.MethodInstance function _check_export_names(entries::Vector{Tuple{Core.MethodInstance,String}}, codeinfos::Vector{Any}, at::String)::Nothing
    local by_name = Dict{String,Core.MethodInstance}()
    for (emi, ename) in entries
        local other = get!(by_name, ename, emi)
        other === emi && continue
        reject!(ProgramError("$(julia_text(other.def)) and $(julia_text(emi.def)) both export the name \"$ename\": one symbol for two methods; give one a name of its own (Entry(f, args; name = \"...\") or Base.@ccallable \"name\" f(...))"), at)
    end
    for x in codeinfos
        x isa Core.CodeInstance && x.def isa Core.MethodInstance || continue
        local mi = x.def
        local name = program_export_name(mi, entries)
        name === nothing && continue
        local other = get!(by_name, name, mi)
        other === mi && continue
        reject!(ProgramError("$(julia_text(other.def)) and $(julia_text(mi.def)) both export the name \"$name\": one symbol for two methods; give one a name of its own (Base.@ccallable \"name\" f(...))"), at)
    end
    return nothing
end

# The runtime's roots, RUNTIME_ROOTS (src/julia/packages.jl), dev/skeleton.jl's generated block: each
# `(module path, name)`, every Runtime port whose anchored dart declaration carries
# @pragma('wasm:entry-point') and every function of Julia's own runtime (src/julia/runtime/rtutils.jl's
# section of it: the raisers, jl_egal, a type tag's type), rooted in every closed world as dart's tree
# shaker roots every entry point in every program
# (pkg/vm/lib/transformations/type_flow/native_code.dart:144 PragmaEntryPointsVisitor.visitProcedure),
# so the code generator finds each one's method wherever it lowers a call of it. Julia differs: libjulia
# is linked whole, no demand keeping one of its functions out, and the code generator emits a root only
# where its code calls it. STANDALONE_ROOTS, the same block's second list, holds each entry point of the standalone
# patch libraries (the standalone StackTrace.current, the embedder's string makers) and each standalone-patch port a
# KernelNodes accessor resolves to (the fatal arm's printer, KernelNodes.printToConsole's port): a root of a
# standalone build alone, queued after RUNTIME_ROOTS only where the build is standalone; JS_ROOTS, its third, holds
# each entry point of the JS patch libraries (the JS StackTrace.current): a root of a JS-target program alone, queued
# after RUNTIME_ROOTS only where the build is not standalone, as dart compiles one target's patch libraries for a
# build (pkg/dart2wasm/lib/target.dart:156 WasmTarget.extraRequiredLibraries), never a standalone printer into a
# JS-target program nor a JS stack trace into a standalone one.

# a root's function, resolved in `mod` along its module path, or nothing
@quarantine pin"pkg/vm/lib/transformations/type_flow/native_code.dart:144 PragmaEntryPointsVisitor.visitProcedure" "a root names its function by module path and name, resolved where the package loaded, as dart's visitor reads each annotated procedure (pkg/vm/lib/transformations/type_flow/native_code.dart:144 PragmaEntryPointsVisitor.visitProcedure)" Core.getglobal function _runtime_entry_function(mod::Module, path::Tuple{Vararg{Symbol}}, name::Symbol)::Union{Function,Nothing}
    local m = mod
    for n in path
        isdefined(m, n) || return nothing
        m = getglobal(m, n)
        m isa Module || return nothing
    end
    isdefined(m, name) || return nothing
    local f = getglobal(m, name)
    return f isa Function ? f : nothing
end

"""
    check_runtime_roots(mod, roots) -> Int

The runtime roots' check: each of `roots` (RUNTIME_ROOTS' form, STANDALONE_ROOTS' and JS_ROOTS' too) names a function of `mod`
with exactly one method, its signature the root `check_subset` queues; throws a `ConstructionViolation` naming the
first that does not.

precedent(juliac: an entrypoint with no matching method fails the build, jl_add_ccallable_entrypoints
and Base.Experimental.entrypoint). Julia's differs: the roots are data, so the load resolves them.
"""
@quarantine pin"pkg/vm/lib/transformations/type_flow/native_code.dart:144 PragmaEntryPointsVisitor.visitProcedure" "the runtime roots are resolved when the package loads, by Julia's method table, as dart's visitor resolves each annotated procedure (pkg/vm/lib/transformations/type_flow/native_code.dart:144 PragmaEntryPointsVisitor.visitProcedure)" Base.methods function check_runtime_roots(mod::Module, roots)::Int
    for (path, name) in roots
        local f = _runtime_entry_function(mod, path, name)
        f === nothing && throw(ConstructionViolation("RUNTIME_ROOTS", "$(join((path..., name), '.')) names no function"))
        local n = length(methods(f))
        n == 1 || throw(ConstructionViolation("RUNTIME_ROOTS", "$(join((path..., name), '.')) has $n methods, not one"))
    end
    return 0
end

# the MethodInstance of each runtime root at `world`, its one method's compileable specialization, as
# the entry's: RUNTIME_ROOTS', then the build's target's own, STANDALONE_ROOTS' for a standalone build and JS_ROOTS'
# for a JS-target program
@quarantine pin"julia/src/rtutils.c:402 jl_push_excstack" "exception-stack runtime roots omitted when Config.exception_mode !== :values (formal(dev/formal/ExceptionMode.tla) NoExcStackOutsideValues)" Core.Symbol const _EXCSTACK_ROOT_NAMES::Tuple{Vararg{Symbol}} = (
    :jl_copy_excstack, :jl_current_exception, :jl_escape_excstack, :jl_escaped_bt_data, :jl_excstack_bt_data, :jl_excstack_exception,
    :jl_excstack_state, :jl_land_excstack, :jl_push_excstack, :jl_reserve_excstack, :jl_restore_excstack,
    :jl_rethrow, :jl_rethrow_other,
)
@quarantine pin"pkg/vm/lib/transformations/type_flow/native_code.dart:144 PragmaEntryPointsVisitor.visitProcedure" "a runtime root is the specialization Julia compiles for it, as juliac's entrypoint takes it, and every one is a root, as dart's visitor roots each (pkg/vm/lib/transformations/type_flow/native_code.dart:144 PragmaEntryPointsVisitor.visitProcedure); omits excstack roots outside :values (formal(dev/formal/ExceptionMode.tla) NoExcStackOutsideValues)" Base.methods function _runtime_roots(world::UInt, standalone::Bool, exception_mode::Symbol = :values)::Vector{Any}
    local out = Any[]
    for (path, name) in (standalone ? (RUNTIME_ROOTS..., STANDALONE_ROOTS...) : (RUNTIME_ROOTS..., JS_ROOTS...))
        exception_mode !== :values && name in _EXCSTACK_ROOT_NAMES && continue
        exception_mode === :none && name === :Error__throw_with_current_stack_trace && continue
        local f = something(_runtime_entry_function(@__MODULE__, path, name))
        # a function the code generator lowers at its call has no body to root (lowered_primitive), as
        # dart's entry-point pragma on an external member roots none
        lowered_primitive(only(methods(f))) === nothing || continue
        push!(out, something(_entry_specialization(only(methods(f)).sig, world)))
    end
    return out
end

# each walked body by its CodeInstance, which a rejection's message reads where a type came from in
@quarantine pin"julia/Compiler/src/verifytrim.jl:300 get_verify_typeinf_trim" "Julia's verifier maps each CodeInstance to the body beside it" Core.Compiler._uncompressed_ir function _bodies_by_instance(codeinfos::Vector{Any})::IdDict{Core.CodeInstance,Core.CodeInfo}
    local ci_map = IdDict{Core.CodeInstance,Core.CodeInfo}()
    local i = 1
    while i + 1 <= length(codeinfos)
        if codeinfos[i] isa Core.CodeInstance
            local ci_k = codeinfos[i]::Core.CodeInstance
            local ir_v = codeinfos[i + 1]
            if ir_v isa Core.CodeInfo
                ci_map[ci_k] = ir_v
            elseif ir_v isa String || ir_v isa Vector{UInt8}
                try
                    local u = Core.Compiler._uncompressed_ir(ci_k, ir_v)
                    u isa Core.CodeInfo && (ci_map[ci_k] = u)
                catch
                end
            end
            i += 2
        else
            i += 1
        end
    end
    return ci_map
end

# The closed world Julia infers for `queue` and its verifier's verdict: the inferred items, the
# warnings and the parents; an error rejects as OutsideSubset, located at `at`
@quarantine pin"precedent(julia: Compiler/src/verifytrim.jl:361 verify_typeinf_trim)" "the verifier judges what Julia's trim inference returned, errors fatal and warnings notes, as juliac" Base.push! function _infer_verified(queue::Vector{Any}, world::UInt, at::String, layers::OverlayLayers = OverlayLayers(); libraries::Vector{CLibrary} = CLibrary[], codeinfos::Vector{Any} = Any[], queues::Union{Nothing,Base.RefValue{Union{Nothing,Tuple{Core.Compiler.CompilationQueue,Core.Compiler.CompilationQueue}}}} = nothing, answers::Union{Nothing,FlowAnswers} = nothing, inspected::Base.IdSet{Core.CodeInstance} = Base.IdSet{Core.CodeInstance}(), caches::IdDict{Core.MethodInstance,Core.CodeInstance} = IdDict{Core.MethodInstance,Core.CodeInstance}(), errors::Core.Compiler.TrimVerifier.ErrorList = Core.Compiler.TrimVerifier.ErrorList(), parents::Core.Compiler.TrimVerifier.ParentMap = Core.Compiler.TrimVerifier.ParentMap(), verified::Base.IdSet{Core.CodeInstance} = Base.IdSet{Core.CodeInstance}(), notes::Vector{TrimError} = TrimError[], open::Union{Nothing,Vector{TrimError}} = nothing)::Tuple{Vector{Any},Vector{TrimError},Core.Compiler.TrimVerifier.ParentMap}
    local from = length(codeinfos) + 1
    local err_from = length(errors) + 1
    codeinfos = _trim_infer(queue, world, layers, libraries; codeinfos = codeinfos, queues = queues, answers = answers)
    errors, parents = _verify_trim(codeinfos, world, at, layers, libraries; from = from, inspected = inspected, caches = caches, errors = errors, parents = parents, verified = verified)
    local fatal = TrimError[]
    for idx in err_from:length(errors)
        local warn, cause = errors[idx]
        local err = _trim_error(cause, parents, at)
        # a registered finalizer is kept, whatever function it is, and called where the program finalizes: an open call there
        push!(warn ? notes : open !== nothing && (err.kind === unresolved_call || err.kind === unresolved_finalizer) ? open : fatal, err)
    end
    if !isempty(fatal)
        reject!(OutsideSubset(fatal, _bodies_by_instance(codeinfos), parents), at)
    end
    return codeinfos, notes, parents
end

# The MethodInstance Julia compiles for the entry `sig` at `world`: its compileable specialization, the
# signature Julia generates code for (an argument marked @nospecialize widened to its declared type, a
# Vararg's count dropped), as juliac takes an entrypoint (Base.Experimental.entrypoint: 1.13's
# jl_get_compile_hint_specialization, the call Compiler/src/precompile.jl's add_entrypoint makes; 1.12's
# compileable_specialization_for_call, which its trim inference and verifier use); nothing when Julia
# names none.
@quarantine pin"julia/Compiler/src/typeinfer.jl:1286 compileable_specialization_for_call" "the entry is the specialization Julia compiles for it, its compileable signature, as juliac's entrypoint takes it" Core.Compiler.compileable_specialization_for_call function _entry_specialization(@nospecialize(sig::Type), world::UInt)::Union{Nothing,Core.MethodInstance}
    @static if VERSION >= v"1.13-"
        return ccall(:jl_get_compile_hint_specialization, Any, (Any, Csize_t, Cint), sig, world, 1)
    else
        return Core.Compiler.compileable_specialization_for_call(Core.Compiler.NativeInterpreter(world), sig)
    end
end

# Each description Julia's trim verifier gives (Compiler/src/verifytrim.jl's CallMissing and
# CCallableMissing, 1.12 and 1.13), read into its TrimErrorKind
@quarantine pin"julia/Compiler/src/verifytrim.jl:27 CallMissing" "Julia's verifier states each error's kind as text, read here into the closed set of kinds" Base.Dict const TRIM_ERROR_KINDS = Dict{String,TrimErrorKind}(
    "unresolved invoke" => unresolved_invoke,
    "unresolved call to (unknown) builtin" => unresolved_builtin_call,
    "unresolved call to function" => unresolved_function_call,
    "unresolved argument to call" => unresolved_call_argument,
    "unresolved finalizer registered" => unresolved_finalizer,
    "trim verification not yet implemented for builtin `Core._apply`" => unimplemented_apply,
    "trim verification not yet implemented for builtin `Core._call_in_world_total`" => unimplemented_call_in_world_total,
    "trim verification not yet implemented for builtin `Core.invoke`" => unimplemented_invoke,
    "trim verification not yet implemented for builtin `Core.invoke_in_world`" => unimplemented_invoke_in_world,
    "trim verification not yet implemented for builtin `Core.invokelatest`" => unimplemented_invokelatest,
    "trim verification not yet implemented for builtin `Core.modifyfield!`" => unimplemented_modifyfield,
    "trim verification not yet implemented for builtin `Core.modifyglobal!`" => unimplemented_modifyglobal,
    "trim verification not yet implemented for builtin `Core.memoryrefmodify!`" => unimplemented_memoryrefmodify,
    "unresolved call" => unresolved_call,
    "unresolved cfunction" => unresolved_cfunction,
    "disallowed ccall into a runtime function" => runtime_ccall,
    "disallowed ccall with non-constant name and no library" => nonconstant_ccall,
    "unresolved opaque closure" => unresolved_opaque_closure,
    "unresolved ccallable" => unresolved_ccallable,
    "ccallable declared return type does not match inference" => ccallable_return_mismatch,
)

# One error the verifier reports, kept as Julia gives it: its kind, its statement and Julia's stack
# frames for it (verify_create_stackframes over the verifier's parents, read by src/julia/nir.jl's
# nir_statement_frames, the one reader of where a statement was written); a description with no kind
# in TRIM_ERROR_KINDS is an Internal rejection, the table behind this Julia's verifier
@quarantine pin"julia/Compiler/src/verifytrim.jl:125 verify_create_stackframes" "the verifier's error and the stack frames Julia builds for it (julia/Compiler/src/verifytrim.jl:125 verify_create_stackframes), kept as Julia gives them" Core.Compiler.TrimVerifier.CallMissing function _trim_error(@nospecialize(cause), parents, at::String)::TrimError
    local kind = get(TRIM_ERROR_KINDS, string(cause.desc), nothing)
    kind === nothing && reject!(Internal("src/julia/subset.jl TRIM_ERROR_KINDS: Julia $VERSION's trim verifier reports \"$(cause.desc)\", a description it has no kind for"), at)
    cause isa Core.Compiler.TrimVerifier.CCallableMissing && return TrimError(kind, nothing, 0, Base.StackTraces.StackFrame[], TrimCCallableMissing(cause))
    cause isa Core.Compiler.TrimVerifier.CallMissing ||
        reject!(Internal("src/julia/subset.jl _trim_error: Julia $VERSION's trim verifier reports a $(typeof(cause)), a record it has no kind for (TrimCause)"), at)
    # the chain of parents from the error's CodeInstance, cut where it meets one already on it: a
    # departure from Julia's, which has no repeat guard. verify_codeinstance! (verifytrim.jl:182) records a
    # parent for every invoke edge, inspected or not, so a recursion back to a root (the entry or a
    # runtime root, one calling another) gives the root a parent and the map a cycle, and
    # verify_create_stackframes (verifytrim.jl:125) follows the map until it ends, which a cycle never
    # does: juliac's walk would not end either. Here the frames end at the first repeat.
    local chain = _acyclic_parent_chain(cause.codeinst, parents)
    return TrimError(kind, cause.codeinst, cause.stmtidx, nir_statement_frames(cause.codeinst, cause.stmtidx, chain),
                     TrimCallMissing(cause))
end

# Resolution of one unresolved generic `:call` whose inferred result is Union{} (a call Julia's trim verifier
# admits as a must-throw warning, Compiler/src/verifytrim.jl:254-256): reads the call's argument types at `pc` as
# verify_codeinstance! reads them (argextype, argtypes_to_type) and looks up matching methods at the program's world
# (Core.Compiler.findall over its method tables, Julia's jl_apply_generic dispatch, julia/src/gf.c:4207). Where no method matches,
# returns `:throw_methoderror` (Julia's MethodError, as inlining.jl:610 emits Core.throw_methoderror); where one
# method covers every concrete tuple in the signature, all static parameters are bound, the argument count matches
# and the method is not a staged generator on a non-dispatch signature (julia/src/gf.c:1304), returns its
# specialized MethodInstance so check_subset queues and verifies it and rewrites the call to an invoke; otherwise
# nothing.
@quarantine pin"julia/Compiler/src/verifytrim.jl:169 verify_codeinstance!" "reads an unresolved must-throw call's argument types and method matches at the program's world, as Julia's verify_codeinstance! reads a call's types and jl_apply_generic dispatches it" Core.Compiler.argtypes_to_type function _must_throw_resolution(src::Core.CodeInfo, sptypes::AbstractVector, pc::Int, table::WasmMethodTable)::Union{Core.MethodInstance,Symbol,Nothing}
    local stmt = src.code[pc]
    local rhs = Meta.isexpr(stmt, :(=)) ? stmt.args[2] : stmt
    Meta.isexpr(rhs, :call) && !isempty(rhs.args) || return nothing
    local types = src.ssavaluetypes
    types isa Vector{Any} && types[pc] === Union{} || return nothing
    local ft = Core.Compiler.argextype(rhs.args[1], src, sptypes)
    local ftyp = Core.Compiler.widenconst(ft)
    (ft === Union{} || ftyp === Union{} || ftyp <: Core.Builtin || ftyp <: Core.IntrinsicFunction) && return nothing
    local argtypes = Any[Core.Compiler.argextype(a, src, sptypes) for a in rhs.args]
    any(a -> a === Union{} || Core.Compiler.isvarargtype(a), argtypes) && return nothing
    local atype = Core.Compiler.argtypes_to_type(argtypes)
    atype isa DataType && atype <: Tuple && !Core.Compiler.has_free_typevars(atype) || return nothing
    local found = Core.Compiler.findall(atype, table; limit = typemax(Int32) % Int)
    found === nothing && return nothing
    local matches = found.matches
    isempty(matches) && return :throw_methoderror
    length(matches) == 1 || return nothing
    local match = only(matches)::Core.MethodMatch
    match.fully_covers || return nothing
    match.spec_types isa DataType && !Base.isvatuple(match.spec_types) || return nothing
    any(sp -> sp isa TypeVar || sp isa Core.SimpleVector || Core.Compiler.isvarargtype(sp), match.sparams) && return nothing
    local m = match.method
    local nargs = length(rhs.args)
    (m.isva ? nargs >= m.nargs - 1 : nargs == m.nargs) || return nothing
    (!isdefined(m, :generator) || Base.isdispatchtuple(match.spec_types)) || return nothing
    lowered_primitive(m) === nothing || return nothing
    return Core.Compiler.specialize_method(match)
end

# whether a body holds a call Julia proved to throw whose method its static types do not say (_must_throw_resolution), which
# type flow then resolves with the calls that return
@quarantine pin"julia/Compiler/src/verifytrim.jl:169 verify_codeinstance!" "a must-throw call is only a warning to Julia's verifier, whose runtime dispatches it; a module needs its method" Core.Compiler.sptypes_from_meth_instance function holds_open_throw(codeinfos::Vector{Any}, table::WasmMethodTable)::Bool
    for (_, ci, src) in flow_bodies(codeinfos)
        local sp = Core.Compiler.sptypes_from_meth_instance(Core.Compiler.get_ci_mi(ci))
        src.ssavaluetypes isa Vector{Any} || continue
        any(pc -> src.ssavaluetypes[pc] === Union{} && flow_is_open(table, flow_rhs(src.code[pc]), src, sp, pc), eachindex(src.code)) && return true
    end
    return false
end

# whether a body makes an object with no fields whose type a value only run time knows is part of (`Val(x)`): the type flow finds the
# constants it may be (flow_picked)
@quarantine pin"julia/src/datatype.c:1627 jl_new_structv" "an object's type is a value, which dart's allocations name" Base.isconcretetype function holds_open_new(codeinfos::Vector{Any})::Bool
    for (_, ci, src) in flow_bodies(codeinfos)
        local sp = Core.Compiler.sptypes_from_meth_instance(Core.Compiler.get_ci_mi(ci))
        for st in src.code
            local e = flow_rhs(st)
            Meta.isexpr(e, :new) && length(e.args) == 1 && e.args[1] isa Core.SSAValue || continue
            local T = flow_type(e.args[1], src, sp)
            Base.isType(T) && isconcretetype(T.parameters[1]) || return true
        end
    end
    return false
end

# The MethodInstances of every must-throw unresolved call in `codeinfos` whose unique covering method can be
# specialized at `world` (_must_throw_resolution), in body order, deduplicated.
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "collects the MethodInstances of single-method must-throw calls left unresolved by Julia's inliner, so check_subset infers and trim-verifies them alongside the entry" Core.MethodInstance function _must_throw_targets(codeinfos::Vector{Any}, table::WasmMethodTable, from::Int = 1)::Vector{Core.MethodInstance}
    local out = Core.MethodInstance[]
    local seen = Base.IdSet{Core.MethodInstance}()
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
        local sptypes = Core.Compiler.sptypes_from_meth_instance(Core.Compiler.get_ci_mi(item))
        for pc in eachindex(src.code)
            local r = _must_throw_resolution(src, sptypes, pc, table)
            if r isa Core.MethodInstance && !(r in seen)
                push!(seen, r)
                push!(out, r)
            end
        end
        i += 2
    end
    return out
end

# Rewrites each resolved must-throw `:call` in `codeinfos` inside a copy of its CodeInfo (never mutating Julia's
# cache): a 0-match call becomes `Core.throw_methoderror(args...)` (as Julia's inliner emits at
# Compiler/src/ssair/inlining.jl:610) and a unique-covering call whose specialization was inferred into `codeinfos`
# becomes `Expr(:invoke, ci, args...)`.
@quarantine pin"julia/Compiler/src/ssair/inlining.jl:526 ir_inline_unionsplit!" "rewrites each resolved must-throw call in a copy of its CodeInfo to Core.throw_methoderror (zero matches, as inlining.jl:610 emits) or to an :invoke of its inferred CodeInstance" Core.CodeInfo function _rewrite_must_throw_calls!(codeinfos::Vector{Any}, world::UInt, layers::OverlayLayers = OverlayLayers(), libraries::Vector{CLibrary} = CLibrary[])::Nothing
    local table = WasmMethodTable(world, layers)
    local program = program_key(libraries)
    local caches = IdDict{Core.MethodInstance,Core.CodeInstance}()
    for item in codeinfos
        item isa Core.CodeInstance || continue
        if _closed_world_owner(item.owner, layers, program) && item.min_world <= world <= item.max_world
            local mi = Core.Compiler.get_ci_mi(item)
            mi === item.def && (caches[mi] = item)
        end
    end
    local i = 1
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
        local sptypes = Core.Compiler.sptypes_from_meth_instance(Core.Compiler.get_ci_mi(item))
        local resolved = src
        for pc in eachindex(src.code)
            local r = _must_throw_resolution(src, sptypes, pc, table)
            r === nothing && continue
            local stmt = resolved.code[pc]
            local rhs = Meta.isexpr(stmt, :(=)) ? stmt.args[2] : stmt
            local call = if r === :throw_methoderror
                Expr(:call, GlobalRef(Core, :throw_methoderror), rhs.args...)
            elseif r isa Core.MethodInstance && haskey(caches, r)
                Expr(:invoke, caches[r], rhs.args...)
            else
                continue
            end
            resolved === src && (resolved = copy(src))
            resolved.code[pc] = stmt === rhs ? call : Expr(:(=), stmt.args[1], call)
        end
        codeinfos[i + 1] = resolved
        i += 2
    end
    return nothing
end

"""
    check_subset(f, argtypes::Tuple, at::String, world::UInt; standalone::Bool = true, host_modules::AbstractVector{<:AbstractString} = String[]) -> ClosedWorld

Infer the program `f(argtypes...)` once, at `world` (compile's, the one world of a compile: the verifier and every
later stage read it from here and from the ClosedWorld), as Julia's trimming does, from the specialization Julia
compiles for that call (`_entry_specialization`), and let Julia's trim verifier judge it. Returns the
closed world it accepts; rejects with `OutsideSubset` when the entry has no unique method (Julia's
`which` text) or no compileable specialization, or the verifier reports errors, each a `TrimError`
holding Julia's own record, its statement and its stack frames.

`standalone` is the build's option (dart's TranslatorOptions.standalone), recorded in the ClosedWorld, which the
compile's stages read: a standalone build's closed world holds the standalone build's roots (STANDALONE_ROOTS, the
standalone patches' entry points and the fatal arm's printer), queued after RUNTIME_ROOTS; a JS-target program's holds
the JS patches' entry points (JS_ROOTS) in their place, as dart compiles one target's patch libraries for a build
(pkg/dart2wasm/lib/target.dart:156 WasmTarget.extraRequiredLibraries). The default, `true`, is the product entry's own build: `compile`
(src/julia/entry.jl) builds standalone.

formal(dev/formal/NirHandoff.tla) CcallablesJudged, QueuedReached: every reached ccallable's record queued and judged, none the entry never reaches
"""
@quarantine pin"julia/Compiler/src/verifytrim.jl:300 get_verify_typeinf_trim" "the strict subset is the one Julia's trim verifier accepts over unmodified Base, never re-guessed (julia/Compiler/src/verifytrim.jl:300 get_verify_typeinf_trim), its roots all declared entries and the runtime's, as juliac adds each entrypoint (julia/src/gf.c:3910 jl_add_entrypoint)" WasmTarget.ClosedWorld function check_subset(entries::AbstractVector{Entry}, at::String, world::UInt; standalone::Bool = true, host_modules::AbstractVector{<:AbstractString} = String[], libraries::Vector{CLibrary} = CLibrary[], trim_patches::Bool = true, exact_muladd::Bool = false, exception_mode::Symbol = :values, ir_cache::Bool = false, trim::Symbol = :safe, assert_types::Bool = false)::ClosedWorld
    return ClosedWorld(Entry[e for e in entries], at, world, standalone, String[String(m) for m in host_modules], libraries, OverlayLayers(trim_patches, exact_muladd), exception_mode, ir_cache, trim, assert_types)
end
@quarantine pin"julia/Compiler/src/verifytrim.jl:300 get_verify_typeinf_trim" "single-entry shorthand delegating to check_subset(::AbstractVector{Entry}, ...), one path through ClosedWorld (julia/Compiler/src/verifytrim.jl:300 get_verify_typeinf_trim)" WasmTarget.ClosedWorld function check_subset(@nospecialize(f), argtypes::Tuple, at::String, world::UInt; standalone::Bool = true, host_modules::AbstractVector{<:AbstractString} = String[], libraries::Vector{CLibrary} = CLibrary[], trim_patches::Bool = true, exact_muladd::Bool = false, exception_mode::Symbol = :values, ir_cache::Bool = false, trim::Symbol = :safe, assert_types::Bool = false)::ClosedWorld
    return check_subset(Entry[Entry(f, argtypes)], at, world; standalone = standalone, host_modules = host_modules, libraries = libraries, trim_patches = trim_patches, exact_muladd = exact_muladd, exception_mode = exception_mode, ir_cache = ir_cache, trim = trim, assert_types = assert_types)
end

# the typestate's assertion, run when the package loads: ClosedWorld has one constructor method, in this
# file, the subset check, taking the program and never the fields (a construction, L220, K6.1); its next
# state, src/julia/nir.jl's NirWorld, asserts its own one constructor, the conversion of a ClosedWorld
# (construction_check(::Val{:NirWorld}))
@quarantine pin"julia/src/gf.c:3910 jl_add_entrypoint" "the typestate's assertion, run when the package loads, its runtime roots each resolved to one method as juliac resolves an entrypoint (julia/src/gf.c:3910 jl_add_entrypoint)" Base.Val construction_check(::Val{:ClosedWorld})::Int =
    check_verifying_constructor(ClosedWorld, @__FILE__, Tuple{Vector{Entry},String,UInt,Bool,Vector{String},Vector{CLibrary},OverlayLayers,Symbol,Bool,Symbol,Bool}) +
    # a ClosedWorld holds every runtime root, and its target's own roots too: each one names one method
    check_runtime_roots(@__MODULE__, RUNTIME_ROOTS) + check_runtime_roots(@__MODULE__, STANDALONE_ROOTS) +
    check_runtime_roots(@__MODULE__, JS_ROOTS)

"""
    one_inference() -> Tuple

Every caller of Julia's inference in WasmTarget, by what it calls (C1, K1.1): callee => the definitions whose lowered
code calls it, exactly. A program's inference runs in ClosedWorld's one constructor alone: its closed world through
`_infer_verified` and `_trim_infer` (WasmInterpreter's `infer_closed_world`), its runtime initializers' through
`runtime_init_analysis!`, `init_world_bindings` and `_infer_initializer`. Within that run, WasmInterpreter infers one
method on its own in two places: a leaf over the native tables (`typeinf_edge`), and the return type a program asks for,
under no answer of its type flow (`return_type_tfunc`). The other rows are WasmTarget's own
load-time checks, which infer WasmTarget's methods and no program: `rejection_only_kinds` (src/julia/parity.jl),
`check_overlays_agree` (the overlays against Base), `check_translators` (the two translators, src/julia/parity.jl)
and `check_lowered_primitives` (src/julia/lowered.jl). Each of
Julia's other inference entries has no caller. A row whose caller no longer calls it is refused as a new caller is:
the table is exact, never a floor (D20).

precedent(rust: rustc's query system, each query one provider in `Providers`, memoised). Julia differs: Core.Compiler
is callable from any method, so the load reads every WasmTarget method's lowered code for its calls of it.
"""
@quarantine pin"julia/Compiler/src/typeinfer.jl:1534 typeinf_ext_toplevel" "a program's inference is Julia's trim entry, called by one constructor (julia/Compiler/src/typeinfer.jl:1534 typeinf_ext_toplevel); Julia differs: its inference is callable from anywhere, so every caller WasmTarget has is named" Core.Compiler.typeinf_ext_toplevel one_inference()::Tuple = (
    Core.Compiler.typeinf_ext_toplevel => (:_infer_initializer,),
    infer_closed_world => (:_trim_infer,),
    _trim_infer => (:_infer_verified,),
    _infer_verified => (:ClosedWorld,),
    _infer_initializer => (:init_world_bindings,),
    init_world_bindings => (:runtime_init_analysis!,),
    runtime_init_analysis! => (:ClosedWorld,),
    Core.Compiler.typeinf_frame => (:rejection_only_kinds,),
    Base.code_typed_by_type => (:check_overlays_agree, :check_translators),
    Base.infer_return_type => (:check_lowered_primitives,),
    Core.Compiler.typeinf_ext => (:typeinf_edge, :return_type_tfunc, :_resolve_invokes!),
    Core.Compiler.typeinf_type => (),
    Core.Compiler.typeinf_code => (),
    Core.Compiler.typeinf_ircode => (),
    Base.code_typed => (),
    Base.code_ircode => (),
    Base.code_ircode_by_type => (),
    Base.return_types => (),
    Base.infer_effects => (),
    Base.infer_exception_type => (),
    Core.Compiler.typeinf => (),
    Core.Compiler.typeinf_edge => (),
    Core.Compiler.typeinf_local => (),
    Core.Compiler.NativeInterpreter => (@static VERSION >= v"1.13-" ? (:_verify_trim, :check_overlays_agree, :rejection_only_kinds, :typeinf_edge, :_resolve_invokes!) : (:_verify_trim, :_entry_specialization, :check_overlays_agree, :rejection_only_kinds, :typeinf_edge, :_resolve_invokes!)),
    Core.Compiler.compileable_specialization_for_call => (@static VERSION >= v"1.13-" ? () : (:_entry_specialization,)),
)

# the definition (its first name in REGISTRY) whose text holds the method `m`, a closure's by its enclosing
# definition's lines; nothing for a method of no registered definition
@quarantine pin"julia/base/docs/Docs.jl:233 doc!" "a method is found in the record of the definition written around it, as Julia's docsystem registers a docstring's record where it was written (julia/base/docs/Docs.jl:233 doc!)" Core.Method function _definition_of(m::Method)::Union{Symbol,Nothing}
    local file = normpath(string(m.file))
    for e in REGISTRY
        normpath(string(e.file)) == file && e.first <= m.line <= e.last && return (isempty(e.names) ? m.name : first(e.names))
    end
    return nothing
end

"""
    one_inference_faults(root, table, reflection = (parity.jl, construction.jl)) -> Vector{String}

The faults of `table` (`one_inference()`'s form) over the methods of `root`: a definition whose lowered code calls (or
constructs via `:new`/`:splatnew`) one of the table's callees and is not among its row's callers (a second inference
path), a method outside `reflection` whose code escapes lowered inspection (`@generated`, `eval`, `include`,
`include_string`, or a module lookup by a computed name via `_code_escapes`), and a row's caller that no longer calls
it (a stale row).
"""
@quarantine pin"julia/Compiler/src/typeinfer.jl:1534 typeinf_ext_toplevel" "every caller of Julia's inference in WasmTarget, read in its lowered code against the one table (julia/Compiler/src/typeinfer.jl:1534 typeinf_ext_toplevel the program's entry)" Base.uncompressed_ast function one_inference_faults(root::Module, table::Tuple, reflection::Tuple = (joinpath(@__DIR__, "parity.jl"), joinpath(@__DIR__, "construction.jl")))::Vector{String}
    local out = String[]
    local callees = Union{Function,DataType}[first(row) for row in table]
    local found = IdDict{Union{Function,DataType},Vector{Symbol}}(f => Symbol[] for f in callees)
    local record(m::Method, f) = begin
        local d = _definition_of(m)
        push!(found[f], d === nothing ? m.name : d)
        d === nothing || d in last(table[findfirst(r -> first(r) === f, table)]) ||
            push!(out, "$(d) ($(m.file):$(m.line)) calls $(nameof(f)), whose callers are $(last(table[findfirst(r -> first(r) === f, table)]))")
        d === nothing && push!(out, "$(m.name) ($(m.file):$(m.line)), no registered definition, calls $(nameof(f))")
    end
    Base.visit(Core.methodtable) do m
        (m isa Method && _within(m.module, root)) || return
        local in_reflection = any(f -> normpath(string(m.file)) == normpath(f), reflection)
        if Base.hasgenerator(m)
            in_reflection || push!(out, "@generated $(m.name) ($(m.file):$(m.line)) escapes lowered inspection")
            return
        end
        isdefined(m, :source) || return
        local code = Base.uncompressed_ast(m).code
        !in_reflection && _code_escapes(code) &&
            push!(out, "$(m.name) ($(m.file):$(m.line)) escapes lowered inspection (eval, include, or dynamic module lookup)")
        local walk(x) = if x isa Expr
            if x.head === :call && !isempty(x.args)
                local f = _binding(code, x.args[1])
                # a call with keywords is Core.kwcall(kws, f, args...), Julia's lowering of it
                f === Core.kwcall && length(x.args) >= 3 && (f = _binding(code, x.args[3]))
                (f isa Function || f isa DataType) && haskey(found, f) && record(m, f)
            elseif (x.head === :new || x.head === :splatnew) && !isempty(x.args)
                local f = _binding(code, x.args[1])
                f isa DataType && haskey(found, f) && record(m, f)
            end
            foreach(walk, x.args)
        end
        foreach(walk, code)
    end
    for (f, callers) in table, c in callers
        c in found[f] || push!(out, "$(nameof(f))'s row names $c, which does not call it")
    end
    return out
end

# the one inference path's assertion, run when the package loads (src/WasmTarget.jl calls it once every definition exists)
@quarantine pin"julia/Compiler/src/typeinfer.jl:1534 typeinf_ext_toplevel" "the one inference path, asserted when the package loads (julia/Compiler/src/typeinfer.jl:1534 typeinf_ext_toplevel the program's entry)" Base.Val function construction_check(::Val{:one_inference})::Int
    local out = one_inference_faults(@__MODULE__, one_inference())
    isempty(out) || throw(ConstructionViolation("one_inference", join(out, "; ")))
    return 0
end
