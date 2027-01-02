# The file map, the anchors and the quarantine (dev/CHARTER.md C2): every file of src/ outside
# src/julia loads through `include_dart` from the pin table, every definition in it carries
# `@parity "<file>.dart:<line> <Symbol>"`, the dart definition it copies, and every definition in
# src/julia carries `@quarantine "<necessity>" <Julia API>`, what Julia forces and dart lacks, the API
# one its code references. Each macro checks its definition where it is written and records it in
# REGISTRY with the world its evaluation spans; when the package has loaded, every method WasmTarget
# defines is matched to the definition whose evaluation made it, and every binding to the definition
# naming it, and the load refuses one no entry covers.

# The registry's own definitions carry @quarantine like every other src/julia definition, but the
# macro is one of them and cannot expand before it exists: this block evaluates each definition,
# noting the worlds it spans, then registers each through the functions the macro's expansion calls,
# so no definition goes unmarked.
let defs = quote
    """
        ConstructionViolation(definition, what)

    A construction's load-time check failed: `definition` names the construction and `what` the fault.
    """
    @quarantine pin"julia/base/boot.jl:460 LoadError" "a refused load raises an exception naming what failed, as Julia's LoadError reports a failed load; Julia differs: dart's analyzer reports a diagnostic and goes on, where the construction's check throws and stops the package's load" Core.Exception struct ConstructionViolation <: Exception
        definition::String
        what::String
    end
    @quarantine pin"julia/base/errorshow.jl:120 showerror" "the refusal's text, Julia's error display, as showerror prints a LoadError; Julia differs: the text names the construction and its faults" Base.showerror Base.showerror(io::IO, e::ConstructionViolation)::Nothing = print(io, "WasmTarget: construction ", e.definition, " broken: ", e.what)

    """
        ParityEntry(mod, anchor, ported, declares, names, file, first, last, worlds, pid, methods)

    A definition `@parity` checked: `anchor` the dart definition it copies, `ported` false for an
    `@unported` stub, `declares` true for a type declaration (a struct, an abstract or primitive
    type, an enum or a closed sum: the class itself, never one of its constructors or members),
    `names` the bindings it defines in `mod`, `file` lines `first` to `last` its
    text, `worlds` the world ages its evaluation spanned in the process `pid`, and `methods` the
    methods that evaluation made, matched when the package has loaded (`_attribute!`).
    """
    @quarantine pin"julia/base/docs/Docs.jl:161 DocStr" "a parity-checked definition's record, as Julia records one docstring with its metadata; Julia differs: the record holds the dart anchor it copies, its file lines, the worlds its evaluation spanned and the methods it made, matched when the package has loaded" Base.Method struct ParityEntry
        mod::Module
        anchor::String
        ported::Bool
        declares::Bool
        names::Vector{Symbol}
        file::Symbol
        first::Int
        last::Int
        worlds::UnitRange{UInt}
        pid::Int32
        methods::Vector{Method}
    end

    """
        QuarantineEntry(mod, necessity, api, names, file, first, last, identity, pin, worlds, pid, methods)

    A definition `@quarantine` checked: `necessity` what Julia forces, `api` the Julia API it relies
    on (resolved, and referenced by the definition, where it was checked), `identity` its identity
    across evaluations (`_identity`: a method's signature as written), `pin` its pinned source as its
    `pin"…"` argument writes it, `"unpinned"` for one declared so, or "" for the old form whose reason's
    prose carries its citations (1.K), and the rest as `ParityEntry`.
    """
    @quarantine pin"precedent(julia: base/docs/Docs.jl:161 DocStr)" "a quarantined definition's record, as Julia records one docstring with its metadata (precedent(julia: base/docs/Docs.jl:161 DocStr)); Julia differs: the record holds the definition's pinned source and its necessity, checked at load, where DocStr holds free text" Base.Method struct QuarantineEntry
        mod::Module
        necessity::String
        api::String
        names::Vector{Symbol}
        file::Symbol
        first::Int
        last::Int
        identity::String
        pin::String
        worlds::UnitRange{UInt}
        pid::Int32
        methods::Vector{Method}
    end

    @quarantine pin"julia/base/show.jl:1708 show_linenumber" "a refusal names the line it stands on, file and line, as Julia shows a LineNumberNode; Julia differs: the text is file:line without the comment markers, for a refusal's message" Core.LineNumberNode _at(source::LineNumberNode)::String = string(something(source.file, :none), ":", source.line)

    """
        CLOSED_SUMS

    Every `@closed` sum, by its module and name, in load order; `check_closed` reads it.
    """
    @quarantine pin"pkg/kernel/lib/src/ast/declarations.dart:102 Class.isSealed" "every closed sum by its module and name, as dart's Kernel records each sealed class; Julia differs: Julia keeps no list of the Unions a module means as closed, so @closed pushes each in load order for check_closed to read" Base.Vector const CLOSED_SUMS = Vector{Tuple{Module,Symbol}}()

    # the name of the sum `@closed` marks, or a refusal at its line: `const X = Union{K1, K2, ...}`,
    # two kinds or more, each a concrete type defined above it that subtypes nothing, so no other
    # module can add a kind
    @quarantine pin"pkg/analyzer/lib/src/generated/error_verifier.dart:7102 ErrorVerifier._checkForSealedSupertypeOutsideOfLibrary" "a closed sum's kinds are checked where it is written, as dart's analyzer refuses a sealed class's subtype outside its library; Julia differs: the sum is a Union of two kinds or more, each a concrete type defined above it that subtypes nothing, so no other module can add a kind" Base.supertype function _closed_sum(mod::Module, def, source::LineNumberNode)::Symbol
        refuse(why) = throw(ConstructionViolation("@closed", "$(_at(source)): $why"))
        Meta.isexpr(def, :const) && Meta.isexpr(def.args[1], :(=)) && def.args[1].args[1] isa Symbol ||
            refuse("@closed marks a `const X = Union{...}`")
        local rhs = def.args[1].args[2]
        Meta.isexpr(rhs, :curly) && rhs.args[1] === :Union && length(rhs.args) >= 3 ||
            refuse("a closed sum is a Union of two kinds or more")
        for k in rhs.args[2:end]
            k isa Symbol && isdefined(mod, k) || refuse("the kind $k is not a type defined above the sum")
            # a sealed class's sealed subclass: a closed sum whose kinds are this sum's too
            (mod, k) in CLOSED_SUMS && continue
            local T = getglobal(mod, k)
            T isa DataType && isconcretetype(T) || refuse("the kind $k is not a concrete type")
            supertype(T) === Any || refuse("the kind $k subtypes $(supertype(T)), an open hierarchy")
        end
        return def.args[1].args[1]
    end

    """
        @closed(const X = Union{K1, K2, ...})

    Declares a closed sum: its kinds concrete structs that subtype nothing, so no module adds a kind
    without editing this line; every `Union` binding WasmTarget defines carries it, and a match over
    it is `@exhaustive`.

    precedent(rust: enum; dart: sealed class, its subclasses in its own library). Julia's differs: a
    `Union` of concrete types is closed by its type, but Julia marks no Union as a sum, so the macro
    checks the kinds where it is written and the load refuses a Union binding without it.
    """
    @quarantine pin"pkg/_fe_analyzer_shared/lib/src/scanner/token.dart:506 Keyword.SEALED" "the mark of a closed sum, as dart's sealed modifier marks a class whose subclasses its library holds; Julia differs: Julia has no sealed classes or enums of structs, so a macro marks a Union as a closed sum and checks its kinds where it is written" Base.esc macro closed(def)
        local n = _closed_sum(__module__, def, __source__)
        return esc(Expr(:block, Expr(:macrocall, GlobalRef(Core, Symbol("@__doc__")), __source__, def),
                        Expr(:call, GlobalRef(Base, :push!), GlobalRef(@__MODULE__, :CLOSED_SUMS), Expr(:tuple, __module__, QuoteNode(n))), nothing))
    end

    """
        RegistryEntry

    A checked definition: `ParityEntry` (it copies a dart definition) or `QuarantineEntry` (Julia
    forces it). A closed sum: a `Union` of two concrete structs that subtype nothing.

    precedent(rust: enum; dart: sealed class). Julia's differs: a `Union` of concrete types.
    """
    @quarantine pin"julia/base/docs/Docs.jl:161 DocStr" "a definition's record, one of the two kinds a macro records, as Julia records a docstring with its metadata; Julia differs: a closed sum is a Union, since Julia has no sealed classes, of the parity and quarantine records" Core.Union @closed const RegistryEntry = Union{ParityEntry, QuarantineEntry}

    """
        REGISTRY

    Every checked definition of every module, in load order; the totality checks read it. Filled
    when the package loads (at precompile, and saved in the package image with the module). A
    definition evaluated again (Revise reloading its file in a live session, D39) replaces its own
    entry, found by its identity (`_identity`), so the registry holds one entry per definition.
    """
    @quarantine pin"julia/base/docs/Docs.jl:77 meta" "the table of every checked definition, built as the package loads, as Julia's Docs keeps each module's table of documented bindings; Julia differs: one vector holds every entry in load order, read by the load's checks" Base.Vector const REGISTRY = Vector{RegistryEntry}()

    # each definition's place in REGISTRY by its identity (`_identity`)
    @quarantine pin"julia/base/docs/Docs.jl:216 MultiDoc" "an index by identity that finds a definition evaluated again, as Julia's MultiDoc keys a binding's docstrings by signature so documenting one again replaces it; Julia differs: the identity is the definition's text as written, and the index points into the registry" Base.Dict const _IDENTITIES = Dict{String,Int}()

    # the worlds at which the definitions being evaluated began, innermost last (a module's
    # definitions are evaluated inside its own)
    @quarantine pin"julia/base/runtime_internals.jl:1269 get_world_counter" "the world ages that bracket a definition's evaluation, read from Julia's world counter; Julia differs: a stack of the opening world for each definition being evaluated, popped when it registers" Base.Vector const _WORLDS = Vector{UInt}()

    # the mirrors claimed: a quarantined type declaration whose Julia API is the Julia form it mirrors,
    # which its own text need not name (a mirror holds a projection of the form); each claim is
    # verified at load by converting a sample of exactly that form (check_mirrors)
    @quarantine pin"julia/Compiler/src/ssair/legacy.jl:22 inflate_ir!" "each mirror's claim that it projects a Julia form, as Julia's compiler converts a CodeInfo into its IRCode; Julia differs: a mirror holds a projection of its form, not the form, so each claim is recorded and verified at load by converting a sample" Base.Vector const MIRRORS = Vector{Tuple{Module,Symbol,Any}}()

    # the src directory, which the location rules and the include set are relative to
    @quarantine pin"julia/base/loading.jl:565 pkgdir" "the package's source directory, as Julia's pkgdir gives a package's root; Julia differs: it is the src directory, the parent of this file's, which every check reads files under" Base.dirname const SRC = dirname(@__DIR__)

    # notes the world a definition's evaluation begins at
    @quarantine pin"julia/base/runtime_internals.jl:1269 get_world_counter" "a definition's evaluation begins at the world it reads, Julia's world counter; Julia differs: the world is pushed so the definition's methods are attributed to it when it registers" Base.get_world_counter _mark!()::Nothing = (push!(_WORLDS, Base.get_world_counter()); nothing)

    # records a checked definition of identity `id` with the worlds its evaluation spanned, after `w0`
    # up to `w1`, in this process: a new entry, or in place of the entry of its earlier evaluation
    # (two definitions of one identity at load are one method overwriting another, whose first
    # method no entry then covers, so the load refuses it, _attribute!'s orphans)
    @quarantine pin"julia/base/docs/Docs.jl:233 doc!" "a definition's record registered as the package loads, as Julia's doc! registers a docstring for its binding; Julia differs: each entry is stamped with its identity, the worlds its evaluation spanned and the process that evaluated it, and one evaluated again replaces its entry" Base.getpid function _register_range!(e::RegistryEntry, id::String, w0::UInt, w1::UInt)::Nothing
        local T = typeof(e)
        local fields = Any[getfield(e, i) for i in 1:fieldcount(T)-3]
        local entry = T(fields..., (w0 + 1):w1, Int32(getpid()), Method[])
        local i = get(_IDENTITIES, id, 0)
        i == 0 ? (push!(REGISTRY, entry); _IDENTITIES[id] = length(REGISTRY)) : (REGISTRY[i] = entry)
        return nothing
    end

    # records a checked definition whose evaluation began at the last _mark! and ends now
    @quarantine pin"julia/base/docs/Docs.jl:233 doc!" "a definition's record registered where its macro expands, as Julia's doc! registers a docstring for its binding; Julia differs: the entry is stamped with the world its evaluation opened at and the world after it" Base.get_world_counter _register!(e::RegistryEntry, id::String)::Nothing = _register_range!(e, id, pop!(_WORLDS), Base.get_world_counter())

    # the macros a definition may stand under that leave it the definition it is: Julia's inlining and
    # inference annotations (an effects assumption, as Base's hash(::String) carries, kept by its
    # overlay), @closed (src/julia/exhaustive.jl) and Julia's overlay, consistent or not, which
    # defines the method in an overlay table instead (src/patch/); every reader of a marked definition
    # looks through these, one list (A54S4: four copies had drifted apart)
    @quarantine pin"julia/base/expr.jl:277 inline" "Julia's annotation macros wrap a definition without changing what it defines (julia/base/expr.jl:277 inline, :354 noinline, julia/base/expr.jl:764 assume_effects), and its overlays define it in another table (julia/base/experimental.jl:363 overlay, julia/base/experimental.jl:421 consistent_overlay)" Core.Symbol const _TRANSPARENT_MACROS = (Symbol("@inline"), Symbol("@noinline"), Symbol("@nospecializeinfer"), Symbol("@closed"), Symbol("@consistent_overlay"), Symbol("@overlay"), Symbol("@assume_effects"))

    # a definition's identity across its evaluations: its module and, for a function or a macro, its
    # signature as written, every line number dropped, and an overlay's method table (a method is its
    # table and signature, as Julia keys it, and a Revise of its file evaluates it again under the same
    # one, wherever its lines moved); for any other form, the form and its names
    @quarantine pin"julia/src/gf.c:3017 jl_method_table_insert" "a method is identified by its table and signature, as Julia keys a method in its table (julia/src/gf.c:3017 jl_method_table_insert), never by its lines" Core.LineNumberNode function _identity(mod::Module, def, source::LineNumberNode)::String
        local unlined(x) = x isa LineNumberNode ? nothing : x isa Expr ? Expr(x.head, Any[unlined(a) for a in x.args]...) : x
        local d = def
        local table = ""
        while Meta.isexpr(d, :macrocall) && (d.args[1] in _TRANSPARENT_MACROS || d.args[1] === Symbol("@unported"))
            d.args[1] in (Symbol("@consistent_overlay"), Symbol("@overlay")) && (table = string(" in ", d.args[end-1]))
            d = d.args[end]
        end
        local form = Meta.isexpr(d, (:function, :(=), :macro)) && !(d.args[1] isa Symbol) ?
            string(d.head, " ", unlined(d.args[1])) :
            string(Meta.isexpr(d, :macrocall) ? d.args[1] : d.head, " ", join(first(_defines(d, source)), ","))
        return join(fullname(mod), ".") * " " * form * table
    end

    # path normalized with forward slashes so mixed separators (e.g. Windows `C:\...\a/b.jl`) compare equal
    @quarantine pin"julia/base/path.jl:390 normpath" "a path normalized across OS path separators, as Julia's normpath collapses separators; Julia differs: backslashes are rewritten to forward slashes before and after normpath so mixed-separator paths match on Windows and Unix alike" Base.normpath _norm_path(path::AbstractString)::String = replace(normpath(replace(path, '\\' => '/')), '\\' => '/')

    # whether `file` lies in the directory `dir` (both absolute)
    @quarantine pin"julia/base/path.jl:573 relpath" "whether a file lies under a directory, by its path, as Julia's relpath reads one path relative to another; Julia differs: the answer is whether the normalized path starts with the directory's, never a relative path" Base.startswith _inside(file::AbstractString, dir::AbstractString)::Bool = startswith(_norm_path(file), rstrip(_norm_path(dir), '/') * "/")

    # the module and its submodules
    @quarantine pin"julia/base/runtime_internals.jl:32 moduleroot" "whether a module lies under another, walking its parent modules, as Julia's moduleroot walks them to the root; Julia differs: the walk stops at the given root, not at a module that is its own parent" Base.parentmodule function _within(m::Module, root::Module)::Bool
        while true
            m === root && return true
            local p = parentmodule(m)
            p === m && return false
            m = p
        end
    end

    # the file whose text the definitions being evaluated come from, its text and the byte index each
    # line starts at: one file at a time, as the package loads them
    @quarantine pin"julia/base/loading.jl:3002 _include" "the text of the file being loaded, held while the package loads it, as Julia's _include reads a file's text once to evaluate it; Julia differs: the file's line starts are kept beside its text so each definition's text is read by its lines" Base.Ref const _SOURCE = Ref{Tuple{String,String,Vector{Int}}}(("", "", Int[]))

    # the text of `file` and the byte index each of its lines starts at
    @quarantine pin"julia/base/loading.jl:3002 _include" "a definition's text read from its file, as Julia's _include reads the file it includes; Julia differs: the text and its line starts are read once per file and held while the package loads it" Base.read function _source_text(file::String)::Tuple{String,Vector{Int}}
        local held = _SOURCE[]
        held[1] == file && return (held[2], held[3])
        local text = read(file, String)
        local starts = vcat(1, [i + 1 for i in findall(==(UInt8('\n')), codeunits(text))])
        _SOURCE[] = (file, text, starts)
        return (text, starts)
    end

    # the last line of a definition's text: Julia's parser reads the statement at its macro's line in
    # its file and says where that statement's text ends, its closing `end` included (the parsed
    # expression records no line for a closing `end`, so its last LineNumberNode stops a line short);
    # a definition with no file, evaluated from an expression alone, ends at the last line its
    # expression records
    @quarantine pin"julia/base/meta.jl:236 parse" "where a statement's text ends, as Julia's parser returns the position after the expression it reads; Julia differs: the parsed expression records no line for its closing end, so the line is computed from that position" Base.Meta.parse function _last_line(def, source::LineNumberNode)::Int
        local file = string(something(source.file, :none))
        if isfile(file)
            local text, starts = _source_text(file)
            if 1 <= source.line <= length(starts)
                local _, next = Meta.parse(text, starts[source.line]; raise = false)
                local stop = findprev(!isspace, text, prevind(text, next))
                stop === nothing || return searchsortedlast(starts, stop)
            end
        end
        local recorded(ex, line) = ex isa LineNumberNode ? max(line, ex.line) :
                                   ex isa Expr ? foldl((l, a) -> recorded(a, l), ex.args; init = line) : line
        return recorded(def, source.line)
    end

    # a function definition's call, under its `where` and return annotation; nothing for no call
    @quarantine pin"julia/base/docs/Docs.jl:395 callargs" "a method signature's call, under its where clauses and return annotation, as Julia's Docs reads a signature's call; Julia differs: the call is returned for the names and the arguments a check reads" Base.Meta.isexpr function _call(sig)::Union{Expr,Nothing}
        while Meta.isexpr(sig, :where) || Meta.isexpr(sig, :(::), 2)
            sig = sig.args[1]
        end
        return Meta.isexpr(sig, :call) ? sig : nothing
    end

    # whether a parsed return-type annotation names `Any` (or `Core.Any`)
    @quarantine pin"julia/src/julia-syntax.scm:1175 expand-function-def-" "a return-type annotation naming Any is Julia's default untyped return (julia/src/julia-syntax.scm:1175 expand-function-def-)" Base.Meta.isexpr function _is_any_expr(ex)::Bool
        ex === :Any && return true
        Meta.isexpr(ex, :., 2) && ex.args[1] === :Core && ex.args[2] isa QuoteNode && ex.args[2].value === :Any && return true
        return false
    end

    # the `(call_name, first_param_name)` key of a parsed method `:call` signature, used to key
    # HETEROGENEOUS_RETURNS rows uniquely even where two methods share a function name (e.g. Base.get)
    @quarantine pin"julia/base/docs/Docs.jl:395 callargs" "a method signature's callee and first parameter name read from its parsed call expression, as Julia's Docs reads call arguments" Base.Meta.isexpr function _sig_call_key(call_ex::Expr)::Tuple{String,String}
        local dotted(x) = x isa Symbol ? string(x) :
                          Meta.isexpr(x, :., 2) && x.args[2] isa QuoteNode ? "$(dotted(x.args[1])).$(x.args[2].value)" :
                          Meta.isexpr(x, :curly) && !isempty(x.args) ? dotted(x.args[1]) : string(x)
        local cname = dotted(call_ex.args[1])
        local pname = ""
        for a in call_ex.args[2:end]
            Meta.isexpr(a, :parameters) && continue
            local x = a
            while true
                if Meta.isexpr(x, :kw) && !isempty(x.args)
                    x = x.args[1]
                elseif Meta.isexpr(x, :macrocall) && !isempty(x.args)
                    x = x.args[end]
                elseif Meta.isexpr(x, :(...)) && !isempty(x.args)
                    x = x.args[1]
                elseif Meta.isexpr(x, :(::))
                    x = length(x.args) == 2 ? x.args[1] : Symbol("")
                else
                    break
                end
            end
            pname = x isa Symbol ? string(x) : ""
            break
        end
        return (cname, pname)
    end

    # if `def` is a method definition declaring return type `Any` (or `Core.Any`), returns its
    # `(relpath, call_name, first_param_name)` key; otherwise `nothing`
    @quarantine pin"julia/src/julia-syntax.scm:1175 expand-function-def-" "extracts the key of a method declaring return type Any for lookup in HETEROGENEOUS_RETURNS (julia/src/julia-syntax.scm:1175 expand-function-def-)" Base.Meta.isexpr function _any_return_key(def, file::String)::Union{Tuple{String,String,String},Nothing}
        local d = def
        while Meta.isexpr(d, :macrocall)
            local head = d.args[1]
            local mname = head isa Symbol ? head :
                          head isa GlobalRef ? head.name :
                          Meta.isexpr(head, :., 2) && head.args[2] isa QuoteNode ? head.args[2].value : nothing
            (mname in _TRANSPARENT_MACROS || mname === Symbol("@unported")) || break
            d = d.args[end]
        end
        (Meta.isexpr(d, :function, 2) || Meta.isexpr(d, :(=), 2)) || return nothing
        local sig = d.args[1]
        while Meta.isexpr(sig, :where)
            sig = sig.args[1]
        end
        if Meta.isexpr(sig, :(::), 2) && Meta.isexpr(sig.args[1], :call) && _is_any_expr(sig.args[2])
            local cname, pname = _sig_call_key(sig.args[1])
            local rel = _inside(file, SRC) ? replace(relpath(file, SRC), '\\' => '/') : basename(file)
            return (rel, cname, pname)
        end
        return nothing
    end

    # why a marked function form declares no return type (or declares `Any` outside HETEROGENEOUS_RETURNS),
    # or nothing (C4, K4.1): a method definition, long or short, under the annotation macros that leave it
    # the definition it is, whose signature under its where clauses is no `call::R` (or has `R === Any` when
    # `allow_any` is false); a form that is no method definition (`function f end`, a struct, a constant, a
    # macro) declares none. precedent(rust: an item's signature states its return type, never inferred from its body)
    @quarantine pin"julia/src/julia-syntax.scm:1175 expand-function-def-" "a method's declared return type read from its signature, under its where clauses, as Julia's lowering reads a function definition's `::` declaration for the return type it converts each return to (julia/src/julia-syntax.scm:1175 expand-function-def-, its rett); Julia differs: Julia defaults a missing declaration to Any, inferred from the body, where the port refuses the form with none or an unlisted Any, as rust requires an item's signature to state its return type" Base.Meta.isexpr function _return_fault(def; allow_any::Bool = false)::Union{String,Nothing}
        local d = def
        while Meta.isexpr(d, :macrocall)
            local head = d.args[1]
            local mname = head isa Symbol ? head :
                          head isa GlobalRef ? head.name :
                          Meta.isexpr(head, :., 2) && head.args[2] isa QuoteNode ? head.args[2].value : nothing
            (mname in _TRANSPARENT_MACROS || mname === Symbol("@unported")) || break
            d = d.args[end]
        end
        (Meta.isexpr(d, :function, 2) || Meta.isexpr(d, :(=), 2)) || return nothing
        local sig = d.args[1]
        while Meta.isexpr(sig, :where)
            sig = sig.args[1]
        end
        if Meta.isexpr(sig, :(::), 2) && Meta.isexpr(sig.args[1], :call)
            if _is_any_expr(sig.args[2]) && !allow_any
                return "the method $(sig.args[1].args[1]) declares return type Any: tighten its return type or register it in HETEROGENEOUS_RETURNS (K4.1)"
            end
            return nothing
        end
        Meta.isexpr(sig, :call) || return nothing
        return "the method $(sig.args[1]) declares no return type: its signature is written `$(sig)::R` (K4.1), never left for Julia's inference to read from its body"
    end

    # the bindings a definition creates in its module and the Julia name the anchor's rule judges, or
    # a refusal naming its line: function (long, short, `function f end`), macro, struct, abstract and
    # primitive type, const, @enum and module, under @inline, @noinline or @closed
    @quarantine pin"julia/base/docs/Docs.jl:296 astname" "the names a definition binds, read from its parsed expression, as Julia's Docs reads the name a documented expression binds; Julia differs: every form a port writes is read, a function, a struct, a constant, a macro or a module, and a form it cannot read is refused at its line" Base.Meta.isexpr function _defines(def, source::LineNumberNode)::Tuple{Vector{Symbol},Symbol}
        refuse() = throw(ConstructionViolation("the definition forms",
            "$(_at(source)): not a definition @parity or @quarantine reads (function, macro, struct, abstract or primitive type, const, @enum, module)"))
        typename(t) = t isa Symbol ? t : Meta.isexpr(t, :(<:)) || Meta.isexpr(t, :curly) ? typename(t.args[1]) : refuse()
        if Meta.isexpr(def, :macrocall) && def.args[1] in _TRANSPARENT_MACROS
            return _defines(def.args[end], source)
        elseif Meta.isexpr(def, :macrocall) && def.args[1] === Symbol("@dart_export")
            # an export directive (src/julia/exports.jl): no binding; its target names it
            length(def.args) >= 3 && def.args[3] isa String || refuse()
            return ([Symbol("export ", def.args[3])], :export)
        elseif Meta.isexpr(def, :macrocall) && _is_macro(def, Symbol("@MethodTable"))
            length(def.args) >= 3 && def.args[3] isa Symbol || refuse()
            return ([def.args[3]], def.args[3])
        elseif Meta.isexpr(def, :macrocall) && def.args[1] === Symbol("@enum")
            local head = def.args[3]
            local x = Meta.isexpr(head, :(::)) ? head.args[1] : head
            local members = Symbol[]
            for a in def.args[4:end]
                for m in (Meta.isexpr(a, :block) ? a.args : (a,))
                    m isa LineNumberNode && continue
                    push!(members, m isa Symbol ? m : Meta.isexpr(m, :(=)) ? m.args[1] : refuse())
                end
            end
            return (vcat(typename(x), members), typename(x))
        elseif Meta.isexpr(def, :module)
            def.args[2] isa Symbol || refuse()
            return ([def.args[2]], def.args[2])
        elseif Meta.isexpr(def, :struct)
            local t = typename(def.args[2])
            return ([t], t)
        elseif Meta.isexpr(def, :abstract) || Meta.isexpr(def, :primitive)
            local t = typename(def.args[1])
            return ([t], t)
        elseif Meta.isexpr(def, :const) && Meta.isexpr(def.args[1], :(=))
            local lhs = def.args[1].args[1]
            local n = Meta.isexpr(lhs, :(::)) ? lhs.args[1] : lhs
            n isa Symbol || refuse()
            return ([n], n)
        elseif Meta.isexpr(def, :function, 1) && def.args[1] isa Symbol
            return ([def.args[1]], def.args[1])
        elseif Meta.isexpr(def, :macro)
            local c = _call(def.args[1])
            c === nothing && refuse()
            local n = c.args[1]::Symbol
            return ([Symbol("@", n)], n)
        elseif Meta.isexpr(def, :function) || Meta.isexpr(def, :(=))
            local c = _call(def.args[1])
            c === nothing && refuse()
            local f = c.args[1]
            f isa Symbol && return ([f], f)
            # a method of a function another module owns (Base.show): no binding here
            Meta.isexpr(f, :.) && f.args[2] isa QuoteNode && return (Symbol[], f.args[2].value)
            # a callable type's method, (c::T)(...): the type's binding is its own definition's
            Meta.isexpr(f, :(::)) && return (Symbol[], typename(f.args[end]))
            Meta.isexpr(f, :curly) && return (Symbol[], typename(f))
            refuse()
        end
        refuse()
    end

    # the value a dotted name resolves to in `mod`, every prefix a module, or nothing
    @quarantine pin"julia/base/docs/bindings.jl:22 splitexpr" "a qualified name resolved through its modules, as Julia's Docs splits a dotted name into its module and the name; Julia differs: the name is resolved to the value it binds by getglobal, and one that does not resolve gives nothing" Core.getglobal function _resolve_name(mod::Module, ex)::Union{Some,Nothing}
        ex isa Symbol && return isdefined(mod, ex) ? Some(getglobal(mod, ex)) : nothing
        ex isa GlobalRef && return isdefined(ex.mod, ex.name) ? Some(getglobal(ex.mod, ex.name)) : nothing
        Meta.isexpr(ex, :., 2) && ex.args[2] isa QuoteNode || return nothing
        local owner = _resolve_name(mod, ex.args[1])
        owner === nothing && return nothing
        local o, n = something(owner), ex.args[2].value
        return o isa Module && n isa Symbol && isdefined(o, n) ? Some(getglobal(o, n)) : nothing
    end

    # whether the definition's own text references `v`: a name, a qualified name or a GlobalRef in it
    # resolving to `v` in `mod`, or a form whose syntax stands for it (a module definition for
    # Core.Module, a type declaration for Core.DataType, an interpolated string for Base.string)
    @quarantine pin"julia/src/method.c:81 resolve_definition_effects" "the bindings a definition's code references, as Julia resolves each name of a definition's expression to its binding; Julia differs: the expression is read for the definition's declared Julia API, a type declaration counting for Core.DataType and an interpolated string for Base.string" Base.Meta.isexpr function _references(mod::Module, ex, @nospecialize(v))::Bool
        Meta.isexpr(ex, :module) && v === Core.Module && return true
        (Meta.isexpr(ex, :struct) || Meta.isexpr(ex, :abstract) || Meta.isexpr(ex, :primitive)) && v === Core.DataType && return true
        Meta.isexpr(ex, :string) && v === Base.string && return true
        local r = _resolve_name(mod, ex)
        r !== nothing && something(r) === v && return true
        ex isa Expr || return false
        Meta.isexpr(ex, :., 2) && return _references(mod, ex.args[1], v)
        return any(a -> _references(mod, a, v), ex.args)
    end

    # ---- a closed sum's precedent is an argument of its record (dev/CHARTER.md C0, MAP K0.3, L202) ----
    # A closed sum (`@closed`) or an `@enum` exists only under a mark whose record names its precedent,
    # `precedent(<ecosystem>: <mechanism>)`: a @parity definition's is its anchor, the dart definition it
    # copies (an argument the macro requires); a @quarantine definition's its pin, the pinned source of an
    # ecosystem it ports, or else a precedent(...) its necessity writes. @quarantine refuses at the
    # sum's line where the record names none, and check_precedents refuses at load a sum or enum written
    # with no mark (a raw Base.@enum), found by reflection over WasmTarget's modules.
    # precedent(rust: clippy's undocumented_unsafe_blocks, each unsafe block refused without its SAFETY
    # comment). Julia differs: no keyword marks a sum, so the record its mark builds carries the precedent.
    @quarantine pin"precedent(dart: pkg/dap_adapters/lib/src/utils.dart:73 _stackFrameLocationPattern)" "a precedent read from a citation's text by one regex, as dart's debug adapter reads a location from a line of output with one; Julia differs: the form is WasmTarget's precedent(<ecosystem>: <mechanism>), the ecosystem a lower-case word" Base.var"@r_str" const PRECEDENT_RX = r"precedent\(([a-z][a-z0-9+_-]*): ([^()]+)\)"

    # the precedent a citation names: its own precedent(...) form, or the ecosystem whose pinned checkout
    # its path lies under (dart's sdk for dart2wasm/, wasm_builder/, pkg/ and sdk/; julia/; llvm-project for
    # llvm/ and compiler-rt/; utf8proc/), or nothing for a citation of no pinned ecosystem
    @quarantine pin"precedent(dart: pkg/dap_adapters/lib/src/utils.dart:73 _stackFrameLocationPattern)" "a citation's ecosystem read from its text, as dart's debug adapter reads a location's file from a line of output; Julia differs: the ecosystem is the root of the citation's path, each root one pinned checkout's" Base.startswith function _cited_precedent(cite::AbstractString)::Union{String,Nothing}
        local m = match(PRECEDENT_RX, cite)
        m === nothing || return String(m.match)
        for (root, eco) in (("dart2wasm/", "dart"), ("wasm_builder/", "dart"), ("pkg/", "dart"), ("sdk/", "dart"),
                            ("julia/", "julia"), ("llvm/", "llvm"), ("compiler-rt/", "llvm"), ("utf8proc/", "utf8proc"))
            startswith(cite, root) && return "precedent($eco: $cite)"
        end
        return nothing
    end

    # a definition's precedent, read from its record: a @parity definition's anchor; a @quarantine
    # definition's pin, or else a precedent(...) its necessity writes; nothing when the record names none
    @quarantine pin"julia/base/docs/Docs.jl:538 finddoc" "a parity definition's precedent found in its record, as Julia's finddoc finds a definition's docstring record; Julia differs: the precedent is the dart anchor the record holds, a String" Core.String precedent_of(e::ParityEntry)::Union{String,Nothing} = _cited_precedent(e.anchor)
    @quarantine pin"julia/base/docs/Docs.jl:538 finddoc" "a quarantined definition's precedent found in its record, as Julia's finddoc finds a definition's docstring record; Julia differs: the precedent is the pinned source the record holds, or a precedent its necessity writes" Base.match function precedent_of(e::QuarantineEntry)::Union{String,Nothing}
        local p = e.pin in ("", "unpinned") ? nothing : _cited_precedent(e.pin)
        p === nothing || return p
        local m = match(PRECEDENT_RX, e.necessity)
        return m === nothing ? nothing : String(m.match)
    end

    # the QuarantineEntry of one definition, or a refusal at its line: its pin a `pin"<citation>"` literal,
    # `unpinned` or none (the old form, `pin` nothing), the necessity stated, the API a qualified name that
    # resolves and that the definition references, the file in src/julia or src/patch (a file under src/
    # elsewhere carries @parity), and a closed sum's or an @enum's precedent named (K0.3)
    @quarantine pin"precedent(julia: base/docs/Docs.jl:233 doc!)" "a definition's record is built where it is written and registered for its binding, as Julia builds and registers a docstring's record (precedent(julia: base/docs/Docs.jl:233 doc!)); Julia differs: the record is refused at the definition's line unless its pin, necessity and API are well formed" Base.Meta.isexpr function _quarantine_entry(mod::Module, source::LineNumberNode, pin, necessity, api, def)::QuarantineEntry
        refuse(why) = throw(ConstructionViolation("@quarantine", "$(_at(source)): $why"))
        local pintext = pin === nothing ? "" : pin === :unpinned ? "unpinned" :
            Meta.isexpr(pin, :macrocall) && pin.args[1] === Symbol("@pin_str") && pin.args[end] isa String && !isempty(strip(pin.args[end])) ? String(pin.args[end]) :
            refuse("the pin $(repr(pin)) is neither a pin\"<citation>\" literal nor `unpinned`")
        necessity isa String && !isempty(strip(necessity)) || refuse("the necessity is not a non-empty string")
        Meta.isexpr(api, :., 2) && api.args[2] isa QuoteNode || refuse("the Julia API $(repr(api)) is not a qualified name (Module.name)")
        local v = _resolve_name(mod, api)
        v === nothing && refuse("the Julia API $(repr(api)) does not resolve")
        if !_references(mod, def, something(v))
            local decl = Meta.isexpr(def, :struct) || Meta.isexpr(def, :abstract) || Meta.isexpr(def, :primitive)
            (decl && something(v) isa Type) || refuse("the definition does not reference its Julia API $api")
            push!(MIRRORS, (mod, last(_defines(def, source)), something(v)))   # a mirror's claim, verified at load
        end
        local file = string(something(source.file, :none))
        local julia = joinpath(SRC, "julia")
        (_inside(file, SRC) || _within(mod, @__MODULE__)) && !_inside(file, julia) && !_inside(file, joinpath(SRC, "patch")) &&
            refuse("a definition outside src/julia and src/patch carries @parity, the dart definition it copies")
        if _inside(file, SRC) || _within(mod, @__MODULE__)
            local allow_any = if isdefined(@__MODULE__, :HETEROGENEOUS_RETURNS)
                local k = _any_return_key(def, file)
                k !== nothing && any(r -> r[1] == k[1] && r[2] == k[2] && r[3] == k[3], getglobal(@__MODULE__, :HETEROGENEOUS_RETURNS))
            else
                true
            end
            local untyped = _return_fault(def; allow_any = allow_any)
            untyped === nothing || refuse(untyped)
        end
        local names, _ = _defines(def, source)
        local e = QuarantineEntry(mod, necessity, string(api), names, Symbol(file), source.line, _last_line(def, source),
                                  _identity(mod, def, source), pintext, UInt(0):UInt(0), Int32(0), Method[])
        # WasmTarget's own sums, the scope check_precedents reflects over (a file under src/ or a module of the package)
        (_inside(file, SRC) || _within(mod, @__MODULE__)) &&
            Meta.isexpr(def, :macrocall) && def.args[1] in (Symbol("@closed"), Symbol("@enum")) && precedent_of(e) === nothing &&
            refuse("the $(def.args[1] === Symbol("@enum") ? "@enum" : "closed sum") names no precedent: its pin cites no pinned ecosystem's source and its necessity writes no precedent(<ecosystem>: <mechanism>)")
        return e
    end

    # a checked definition's expansion: the evaluation bracketed by its worlds, then the entry; a
    # module, whose expression must stand at top level, in a top-level expression
    @quarantine pin"julia/base/docs/Docs.jl:504 __doc__!" "a definition's expansion, the definition with its record attached, as Julia's Docs expands a documented definition in place; Julia differs: the evaluation is bracketed by world reads, and a module stands at top level" Base.Meta.isexpr function _expansion(source::LineNumberNode, def, e::RegistryEntry)::Expr
        local mark = Expr(:call, GlobalRef(@__MODULE__, :_mark!))
        local reg = Expr(:call, GlobalRef(@__MODULE__, :_register!), e, _identity(e.mod, def, source))
        Meta.isexpr(def, :module) && return Expr(:toplevel, mark, def, reg, nothing)
        return Expr(:block, mark, Expr(:macrocall, GlobalRef(Core, Symbol("@__doc__")), source, def), reg, nothing)
    end

    """
        @quarantine pin"<citation>" "<necessity>" <Module.api> <definition>
        @quarantine unpinned "<necessity>" <Module.api> <definition>
        @quarantine "<necessity>" <Module.api> <definition>

    Marks a definition of src/julia: the source it ports, one citation (an anchor of a pin, a path of the
    dart checkout or a `precedent(<ecosystem>: <file>:<line> <symbol>)`) resolved when the package loads,
    or `unpinned` for a definition the debt list names; what Julia forces that dart lacks; and the Julia
    API it relies on, a qualified name that resolves and that the definition's own code references (one
    that does not refuses the load at this line). The third form, the citations read from the
    necessity's prose, is the old one, each site to be rewritten in the first (1.K). A definition outside
    src/julia carries `@parity` instead.

    precedent(rust: `unsafe` with clippy's undocumented_unsafe_blocks, each block saying why). Julia's
    differs: no keyword marks Julia-only code, so the macro checks and records it when it loads.
    """
    @quarantine pin"precedent(julia: base/docs/Docs.jl:639 docm)" "a macro attaches a record to the definition it precedes, as Julia's @doc attaches a docstring's (precedent(julia: base/docs/Docs.jl:639 docm)); Julia differs: the record names the definition's pinned source, resolved when the package loads, where a docstring is free text" Base.esc macro quarantine(necessity, api, def)
        return esc(_expansion(__source__, def, _quarantine_entry(__module__, __source__, nothing, necessity, api, def)))
    end
    @quarantine pin"precedent(julia: base/docs/Docs.jl:639 docm)" "a macro attaches a record to the definition it precedes, as Julia's @doc attaches a docstring's (precedent(julia: base/docs/Docs.jl:639 docm)); Julia differs: the record names the definition's pinned source, resolved when the package loads, where a docstring is free text" Base.esc macro quarantine(pin, necessity, api, def)
        return esc(_expansion(__source__, def, _quarantine_entry(__module__, __source__, pin, necessity, api, def)))
    end
end
    local marked = Tuple{LineNumberNode,Any,Any,Any,Any,UInt,UInt}[]
    for st in defs.args
        st isa LineNumberNode && continue
        local doc = nothing
        if Meta.isexpr(st, :macrocall) && st.args[1] == GlobalRef(Core, Symbol("@doc"))
            doc, st = st.args[3], st.args[4]
        end
        Meta.isexpr(st, :macrocall) && st.args[1] === Symbol("@quarantine") && length(st.args) in (5, 6) ||
            error("parity.jl: the registry's block holds only @quarantine definitions")
        local source, def = st.args[2], st.args[end]
        local pin, necessity, api = length(st.args) == 6 ? (st.args[3], st.args[4], st.args[5]) : (nothing, st.args[3], st.args[4])
        local w0 = Base.get_world_counter()
        Core.eval(@__MODULE__, doc === nothing ? def : Expr(:macrocall, GlobalRef(Core, Symbol("@doc")), source, doc, def))
        push!(marked, (source, pin, necessity, api, def, w0, Base.get_world_counter()))
    end
    for (source, pin, necessity, api, def, w0, w1) in marked
        Core.eval(@__MODULE__, Expr(:call, :_register_range!, Expr(:call, :_quarantine_entry, @__MODULE__, QuoteNode(source),
                                                                     QuoteNode(pin), necessity, QuoteNode(api), QuoteNode(def)),
                                    Expr(:call, :_identity, @__MODULE__, QuoteNode(def), QuoteNode(source)), w0, w1))
    end
end

"""
    construction_check(::Val{definition}) -> Int

The load-time check of the construction `definition` names, defined beside that definition; 0 when
it holds, and it throws, refusing the load, when it does not. `ConstructionLock(definition)` in
test/parity_ratchet.jl only calls it. This method is the file map's (`check_include_dart`, and the
overlay table's beside it, `check_include_patch` and `check_patch`); every
directory of src/ is a dependency of the package image by its listing, so a file added anywhere
under src/ rebuilds the image and meets the check, rather than loading the image built before it.
"""
@quarantine pin"precedent(julia: base/loading.jl:2368 include_dependency)" "Julia rebuilds a package image only for its include dependencies" Base.include_dependency function construction_check(::Val{:include_dart})::Int
    for (dir, _, _) in walkdir(SRC)
        include_dependency(dir; track_content = true)
    end
    return check_include_dart(SRC, INCLUDED) + check_include_patch(SRC, PATCHED) +
           check_patch(METHOD_TABLE, joinpath(SRC, "patch")) +
           check_patch(TRIM_METHOD_TABLE, joinpath(SRC, "julia", "trim")) +
           check_patch(EXACT_METHOD_TABLE, joinpath(SRC, "julia", "exact")) +
           check_overlays_agree(WasmInterpreter(Base.get_world_counter(); inf_params = Core.Compiler.InferenceParams(),
                                                leaves = Core.Method[p.method for p in LOWERED_PRIMITIVES],
                                                layers = OverlayLayers(false)),
                                METHOD_TABLE, _methods_of_file(joinpath(SRC, "julia", "wasm_array.jl")))
end

"""
    DART_FILES

The pin table: every dart file in scope at the pinned commit (dev/PARITY_MASTER.md), by its path
under the sdk's pkg/ exactly as it sits at the pin (`dart2wasm/lib/translator.dart`,
`wasm_builder/lib/src/ir/type.dart`); `include_dart` loads only these, each from its source file
(`_jl_path`), and an anchor names only these. The files left out are out of scope (dev/MARCH.md
1.A4's dev/skeleton_scope.toml gives each its reason).
"""
@quarantine pin"julia/base/Base_compiler.jl:10 _included_files" "the pin table of the dart files ported, as Julia keeps a table of the source files it includes; Julia differs: include takes any path, so the table is the file map dart's part directives fix, each port's file under src checked against it" Core.String const DART_FILES::Tuple{Vararg{String}} = (
    "dart2wasm/lib/abi.dart", "dart2wasm/lib/class_info.dart", "dart2wasm/lib/closures.dart",
    "dart2wasm/lib/code_generator.dart", "dart2wasm/lib/compile.dart",
    "dart2wasm/lib/compiler_options.dart", "dart2wasm/lib/constant_evaluator.dart",
    "dart2wasm/lib/constants.dart", "dart2wasm/lib/constructor_info.dart",
    "dart2wasm/lib/dispatch_table.dart", "dart2wasm/lib/dynamic_dispatch_table.dart",
    "dart2wasm/lib/dynamic_dispatchers.dart", "dart2wasm/lib/functions.dart",
    "dart2wasm/lib/generate_wasm.dart", "dart2wasm/lib/globals.dart",
    "dart2wasm/lib/intrinsics.dart", "dart2wasm/lib/js/runtime_blob.dart",
    "dart2wasm/lib/js/runtime_generator.dart", "dart2wasm/lib/kernel_nodes.dart",
    "dart2wasm/lib/modules.dart", "dart2wasm/lib/namer.dart", "dart2wasm/lib/param_info.dart",
    "dart2wasm/lib/record_class_generator.dart", "dart2wasm/lib/records.dart",
    "dart2wasm/lib/source_map_utils.dart", "dart2wasm/lib/static_dispatch_table.dart",
    "dart2wasm/lib/symbols.dart", "dart2wasm/lib/table_based_globals.dart",
    "dart2wasm/lib/tags.dart", "dart2wasm/lib/target.dart", "dart2wasm/lib/translator.dart",
    "dart2wasm/lib/types.dart", "dart2wasm/lib/util.dart", "dart2wasm/lib/wasm_annotations.dart",
    "wasm_builder/lib/wasm_builder.dart", "wasm_builder/lib/source_map.dart",
    "wasm_builder/lib/src/builder/builder.dart", "wasm_builder/lib/src/builder/data_segment.dart",
    "wasm_builder/lib/src/builder/data_segments.dart", "wasm_builder/lib/src/builder/elements.dart",
    "wasm_builder/lib/src/builder/exports.dart", "wasm_builder/lib/src/builder/function.dart",
    "wasm_builder/lib/src/builder/functions.dart", "wasm_builder/lib/src/builder/global.dart",
    "wasm_builder/lib/src/builder/globals.dart", "wasm_builder/lib/src/builder/instructions.dart",
    "wasm_builder/lib/src/builder/memories.dart", "wasm_builder/lib/src/builder/module.dart",
    "wasm_builder/lib/src/builder/table.dart", "wasm_builder/lib/src/builder/tables.dart",
    "wasm_builder/lib/src/builder/tags.dart", "wasm_builder/lib/src/builder/types.dart",
    "wasm_builder/lib/src/builder/util.dart", "wasm_builder/lib/src/ir/data_segment.dart",
    "wasm_builder/lib/src/ir/data_segments.dart", "wasm_builder/lib/src/ir/element.dart",
    "wasm_builder/lib/src/ir/elements.dart", "wasm_builder/lib/src/ir/exports.dart",
    "wasm_builder/lib/src/ir/finalizable.dart", "wasm_builder/lib/src/ir/function.dart",
    "wasm_builder/lib/src/ir/functions.dart", "wasm_builder/lib/src/ir/global.dart",
    "wasm_builder/lib/src/ir/globals.dart", "wasm_builder/lib/src/ir/imports.dart",
    "wasm_builder/lib/src/ir/indexable.dart", "wasm_builder/lib/src/ir/instruction.dart",
    "wasm_builder/lib/src/ir/instructions.dart", "wasm_builder/lib/src/ir/ir.dart",
    "wasm_builder/lib/src/ir/memories.dart", "wasm_builder/lib/src/ir/memory.dart",
    "wasm_builder/lib/src/ir/module.dart", "wasm_builder/lib/src/ir/table.dart",
    "wasm_builder/lib/src/ir/tables.dart", "wasm_builder/lib/src/ir/tags.dart",
    "wasm_builder/lib/src/ir/type.dart", "wasm_builder/lib/src/ir/types.dart",
    "wasm_builder/lib/src/serialize/sections.dart", "wasm_builder/lib/src/serialize/serialize.dart",
    "wasm_builder/lib/src/serialize/serializer.dart",
)

"""
    INCLUDED

The dart files `include_dart` has loaded, in order; when the package has loaded they are exactly
the .jl files under src/ outside src/julia (`construction_check(::Val{:include_dart})`).
"""
@quarantine pin"julia/base/Base_compiler.jl:10 _included_files" "the set of files include_dart loaded, as Julia keeps the files it includes; Julia differs: Julia records no include set a module can reflect on, so include_dart keeps it for the load's checks" Core.String const INCLUDED = String[]

"""
    LLVM_FILES

The LLVM pin table (dev/LEDGER.md D42: where dart2wasm has no counterpart, the port is LLVM's
WebAssembly backend's at the commit `LLVM_PIN`): each LLVM source unit a file of src/llvm ports, by
its path under llvm-project without its extension, the unit its `.h` and `.cpp` make together
(`llvm/lib/Target/WebAssembly/WebAssemblyCFGSort`), its Julia file named for it (`_jl_rel`:
src/llvm/cfg_sort.jl). A unit of compiler-rt's builtins at the same commit, the routines LLVM's
WebAssembly backend makes its libcalls to (`compiler-rt/lib/builtins/multi3`, its `.c`), is ported
under src/llvm/compiler_rt (`_jl_rel`: src/llvm/compiler_rt/multi3.jl). `include_dart` loads these
after the dart files, into the module LLVM.

precedent(dart: `part` naming each file, as DART_FILES; rust: `mod`). Julia's differs: as for
DART_FILES, `include` takes any path, so the second oracle's file map is a table too.
"""
@quarantine pin"julia/base/Base_compiler.jl:10 _included_files" "the LLVM pin table, the units of the second oracle ported, as Julia keeps a table of the source files it includes; Julia differs: include takes any path, so the table is the file map of the second oracle's ports" Core.String const LLVM_FILES::Tuple{Vararg{String}} = (
    "llvm/include/llvm/Support/GenericLoopInfo", "llvm/include/llvm/Support/GenericLoopInfoImpl",
    "llvm/include/llvm/Analysis/DominanceFrontier", "llvm/include/llvm/Analysis/DominanceFrontierImpl",
    "llvm/lib/Target/WebAssembly/WebAssemblyExceptionInfo", "llvm/lib/Target/WebAssembly/WebAssemblyUtilities",
    "llvm/lib/CodeGen/MachineBasicBlock", "llvm/lib/Target/WebAssembly/WebAssemblyInstrInfo",
    "llvm/lib/Target/WebAssembly/WebAssemblySortRegion", "llvm/lib/Target/WebAssembly/WebAssemblyCFGSort",
    "llvm/lib/Target/WebAssembly/WebAssemblyCFGStackify", "llvm/lib/Target/WebAssembly/WebAssemblyTargetMachine",
    "llvm/lib/Target/WebAssembly/WebAssemblyFixIrreducibleControlFlow", "llvm/lib/CodeGen/PHIElimination",
    "llvm/include/llvm/CodeGen/SelectionDAG", "llvm/lib/CodeGen/SelectionDAG/LegalizeIntegerTypes",
    "llvm/lib/CodeGen/SelectionDAG/LegalizeTypesGeneric", "llvm/lib/CodeGen/SelectionDAG/TargetLowering",
    "compiler-rt/lib/builtins/multi3", "compiler-rt/lib/builtins/ashlti3", "compiler-rt/lib/builtins/lshrti3",
    "compiler-rt/lib/builtins/ashrti3",
)

"""
    JULIA_FILES

The Julia pin table (dev/LEDGER.md D45: nothing bespoke, a pinned near 1:1 match ported): each unit of
Julia's own C and C++ sources at `JULIA_PIN`, the commit of the julia WasmTarget runs, that a
src/julia definition ports, by its path under the julia repository prefixed `julia/` and without its
extension, the unit its `.h`, `.c` and `.cpp` make together (`julia/src/genericmemory`), or a file of
Base or of Julia's compiler, written in Julia, its `.jl` (`julia/base/array`,
`julia/Compiler/src/typeinfer`). An anchor on one, `julia/src/genericmemory.c:<line> <X>` or
`julia/base/array.jl:<line> <X>`, resolves at that checkout under L213's rule, a Julia unit's line
beginning a definition of X (`function X`, `X(...) =`, a struct, a macro, a const) as Julia's parser
reads it (dev/fetch_julia.sh makes the checkout at ~/.cache/wasmtarget/julia).

precedent(llvm: LLVM_FILES, the second oracle's pin table). Julia's differs: its runtime is C, so the
ports of what Julia forces are anchored at the C that defines it, as the stackifier's are at LLVM's.
"""
@quarantine pin"precedent(julia: base/Base_compiler.jl:10 _included_files)" "Julia's runtime is its own C and C++ sources and its Base and compiler files, pinned at the julia WasmTarget runs, which src/julia ports, as Julia keeps a table of the source files it includes" Core.String const JULIA_FILES::Tuple{Vararg{String}} = (
    "julia/src/julia", "julia/src/genericmemory", "julia/src/builtins", "julia/src/cgutils",
    "julia/src/codegen", "julia/src/rtutils", "julia/src/jl_uv", "julia/src/ccall",
    "julia/base/genericmemory", "julia/base/array", "julia/Compiler/src/typeinfer", "julia/Compiler/src/types", "julia/base/hashing", "julia/base/expr", "julia/src/init", "julia/src/precompile", "julia/Compiler/src/effects",
    "julia/src/support/hashing", "julia/src/support/MurmurHash3", "julia/base/floatfuncs", "julia/base/experimental", "julia/base/float",
    "julia/Compiler/src/methodtable", "julia/Compiler/src/abstractinterpretation", "julia/src/method", "julia/Compiler/src/ssair/show", "julia/Compiler/src/verifytrim", "julia/src/gf", "julia/src/subtype",
    "julia/base/loading", "julia/base/stacktraces", "julia/base/libc", "julia/base/ryu/Ryu", "julia/base/docs/Docs",
    "julia/base/essentials", "julia/base/runtime_internals", "julia/base/scopedvalues", "julia/base/Base_compiler",
    "julia/Compiler/src/ssair/ir", "julia/base/show", "julia/base/reflection", "julia/base/errorshow", "julia/base/docs/utils",
    "julia/base/dict", "julia/base/reinterpretarray", "julia/src/staticdata",
    "julia/src/ast", "julia/src/flisp/julia_extensions", "julia/src/flisp/julia_opsuffs", "julia/src/support/utf8",
    "julia/src/julia-parser", "julia/src/support/strtod", "julia/src/jltypes", "julia/src/llvm-late-gc-lowering", "julia/src/runtime_intrinsics",
    "julia/src/iddict", "julia/src/support/htable", "julia/base/iddict", "julia/base/regex",
    "julia/Compiler/src/ssair/domtree",
    "julia/base/gmp", "julia/src/gc-stock", "julia/src/gc-common", "julia/src/threading",
)

"""
    RUNTIME_FILES

The runtime pin table: each file of dart's runtime library at the pin that WasmTarget's runtime
mirrors, by its path under the sdk (`sdk/lib/_internal/wasm/common/errors_patch.dart`), its port
`src/runtime/<its path under sdk/lib/_internal/wasm>.jl`, loaded into the module Runtime. dart2wasm
compiles a program together with these @patch libraries; WasmTarget compiles a Julia program together
with their ports, Julia methods each @parity-anchored to the dart definition it ports.

precedent(dart: the sdk's @patch libraries, each `part` of its library, as DART_FILES; GPUCompiler:
a runtime library of Julia methods compiled with every kernel). Julia's differs: `include` takes any
path, so the runtime's file map is a table too.
"""
@quarantine pin"pkg/dart2wasm/lib/target.dart:156 WasmTarget.extraRequiredLibraries" "Julia's include takes any path; the runtime pin table is the file map of the ports of the runtime libraries dart compiles every program with (pkg/dart2wasm/lib/target.dart:156 WasmTarget.extraRequiredLibraries)" Core.String const RUNTIME_FILES::Tuple{Vararg{String}} = (
    "sdk/lib/_internal/wasm/common/class_id.dart",
    "sdk/lib/_internal/wasm/common/errors_patch.dart",
    "sdk/lib/_internal/wasm/common/internal_patch.dart",
    "sdk/lib/_internal/wasm/common/object_helper.dart",
    "sdk/lib/_internal/wasm/common/object_patch.dart",
    "sdk/lib/_internal/wasm/common/record_patch.dart",
    "sdk/lib/_internal/wasm/common/type.dart",
    "sdk/lib/_internal/wasm/js_common/js_helper.dart",
    "sdk/lib/_internal/wasm/js_common/js_string.dart",
    "sdk/lib/_internal/wasm/js_common/print_patch.dart",
    "sdk/lib/_internal/wasm/js_common/stack_trace_patch.dart",
    "sdk/lib/_internal/wasm/standalone/embedder.dart",
    "sdk/lib/_internal/wasm/standalone/embedder_string.dart",
    "sdk/lib/_internal/wasm/standalone/print_patch.dart",
    "sdk/lib/_internal/wasm/standalone/stack_trace_patch.dart",
)

"""
    PATCH_FILES

The overlay table's file map: each file of src/patch/, by its path under src (`patch/string.jl`),
loaded into WasmTarget by `include_patch` after every other file, each a set of overlays of Base
methods in WasmInterpreter's METHOD_TABLE (lib/WasmInterpreter), each overlay a `@quarantine`
definition naming the Base method it replaces. When the package has loaded, the files it loaded are
exactly src/patch/'s (`check_include_patch`), and every method of METHOD_TABLE lies in one of them,
under the @quarantine naming its function (`check_patch`).

precedent(dart: the wasm target's @patch libraries, sdk/lib/_internal/wasm, merged over the platform's
members by the CFE; gpucompiler: the method table a device's overlays of Base live in). Julia's
differs: `include` takes any path, so the overlays' file map is a table too, beside RUNTIME_FILES.
"""
@quarantine pin"julia/base/experimental.jl:421 consistent_overlay" "julia/base/experimental.jl:421 consistent_overlay defines a method in an overlay table, from any file; the overlay table's files are a table, each one include_patch loads" Core.String const PATCH_FILES::Tuple{Vararg{String}} = (
    "patch/string.jl", "patch/substring.jl", "patch/genericmemory.jl", "patch/hashing.jl", "patch/floatfuncs.jl", "patch/io.jl", "patch/ryu.jl", "patch/reinterpretarray.jl",
    "patch/utf8proc_data.jl", "patch/unicode.jl", "patch/runtime_internals.jl", "patch/strtod.jl", "patch/pointer.jl", "patch/iddict.jl", "patch/hamt.jl",
    "patch/reduce.jl", "patch/ntuple.jl", "patch/iterators.jl", "patch/show_errors.jl", "patch/logging.jl", "patch/random.jl", "patch/linearalgebra.jl", "patch/pcre.jl", "patch/mpfr.jl", "patch/multimedia.jl", "patch/env.jl", "patch/namedtuple.jl", "patch/gcutils.jl", "patch/meta.jl",
)

# the patch files include_patch has loaded, in order
@quarantine pin"julia/base/Base_compiler.jl:10 _included_files" "the set of overlay files include_patch loaded, as Julia keeps the files it includes; Julia differs: Julia records no include set a module can reflect on, so include_patch keeps it for the load's checks" Core.String const PATCHED = String[]

"""
    include_patch("patch/<file>.jl", ...)

Loads the overlay files, each a key of `PATCH_FILES`, into WasmTarget, in their order: the only way a
file of src/patch/ loads, called once with every one.
"""
@quarantine pin"julia/base/loading.jl:3002 _include" "the overlay files included, as Julia's _include evaluates a file in a module; Julia differs: include loads any path, so include_patch admits the overlay table's files alone and records each it loads" Base.include function include_patch(files::String...)::Nothing
    isempty(PATCHED) || throw(ConstructionViolation("include_patch", "include_patch is called once, with every overlay file"))
    for f in files
        f in PATCH_FILES || throw(ConstructionViolation("include_patch", "$f is no file of the overlay table PATCH_FILES"))
        f in PATCHED && throw(ConstructionViolation("include_patch", "$f is included twice"))
        push!(PATCHED, f)
        Base.include(@__MODULE__, normpath(joinpath(SRC, f)))
    end
    return nothing
end

"""
    check_include_patch(src, patched) -> Int

The overlay file map's check: the .jl files under `src/patch` are exactly `patched`. Throws a
`ConstructionViolation` naming a file loaded otherwise or a listed file with no source.
"""
@quarantine pin"julia/base/file.jl:1194 walkdir" "the overlay files on disk, listed by walking the directory, as Julia's walkdir lists a tree; Julia differs: the listing is the overlay file map's other side, and a file it holds that include_patch did not load refuses the load" Base.Filesystem.walkdir function check_include_patch(src::String, patched::Vector{String})::Int
    # a tree with no src/patch directory holds no overlay file
    local listed = String[]
    local root = joinpath(src, "patch")
    for (dir, _, files) in (isdir(root) ? walkdir(root) : ()), f in files
        endswith(f, ".jl") && push!(listed, replace(relpath(joinpath(dir, f), src), '\\' => '/'))
    end
    for f in listed
        f in patched || throw(ConstructionViolation("include_patch", "src/$f is a file include_patch did not load from the overlay table"))
    end
    for f in patched
        f in listed || throw(ConstructionViolation("include_patch", "$f is included but src has no file of it"))
    end
    return 0
end

"""
    check_patch(table, patchdir) -> Int

The overlays' check: every method of the overlay method table `table` is defined in a file under
`patchdir`, inside a `@quarantine` definition whose Julia API is the function the overlay replaces
(the method's own function). Throws a `ConstructionViolation` listing each method that is not.

precedent(dart: `@patch`, each member of a patch library naming the member it patches by its own
name; gpucompiler: a device's overlays of Base, each a method of its overlay table). Julia's differs:
an overlay names nothing but its method's signature, so the load reads each overlay's file and the
@quarantine its line lies in.
"""
@quarantine pin"julia/base/boot.jl:282 Typeof" "Julia's overlay methods name only their signature, whose first parameter is the function's type as Core.Typeof gives it (Type{T} for a constructor, julia/base/boot.jl:285); the load reads each one's file and its @quarantine" Base.visit function check_patch(table::Core.MethodTable, patchdir::String)::Int
    local out = String[]
    Base.visit(table) do m
        local file = string(m.file)
        if !_inside(file, patchdir)
            push!(out, "the overlay $m lies outside $patchdir")
            return
        end
        local params = Base.unwrap_unionall(m.sig).parameters
        # a definition with keywords is two methods, its own and Core.kwcall's of its function (julia/base/boot.jl:357),
        # whose function type follows the keywords; an overlay of the second alone names either
        local fs = params[1] === typeof(Core.kwcall) ? (params[1], params[3]) : (params[1],)
        local named = false
        for e in REGISTRY
            e isa QuarantineEntry && _norm_path(string(e.file)) == _norm_path(file) && e.first <= m.line <= e.last || continue
            local api = _resolve_name(e.mod, Meta.parse(e.api))
            # the method's function type as Julia's signatures write it: a constructor's is Type{T}
            named |= api !== nothing && any(f -> Core.Typeof(something(api)) === f, fs)
        end
        named || push!(out, "the overlay $m at $(file):$(m.line) is under no @quarantine naming the function it replaces")
    end
    isempty(out) || throw(ConstructionViolation("patch", join(out, "; ")))
    return 0
end

"""
    check_overlays_agree(interp, table, helpers, root = WasmTarget) -> Int

The overlays' agreement (dev/AUDIT.md A69S3): each method of the overlay table `table`, and each of the
methods `helpers` (the operations an overlay calls, whose native bodies Julia infers), is inferred at its
own signature twice, by Julia's native interpreter over Base's table and by `interp` over `table`, and
the two return types must be equal. An overlay replaces a Base method by one that answers as it does
(Julia's consistent overlay), so a return type that differs is a disagreement Julia's inference already
sees; `Union{}` in one table alone is a call that never returns there, a cycle through the overlay (the
memory copy's native body calling Base's method, the overlay's own, made the code after it unreachable).
Throws a `ConstructionViolation` naming each.

precedent(julia: Compiler/src/abstractinterpretation.jl:935 concrete_eval_eligible, which evaluates an
overlaid call by the native method when the overlay claims `@consistent_overlay`, over the overlay
table of Compiler/src/methodtable.jl:37 OverlayMethodTable). Julia's differs: it trusts the
`@consistent_overlay` claim, where this check reads each one's inferred answer.
"""
@quarantine pin"precedent(julia: Compiler/src/abstractinterpretation.jl:935 concrete_eval_eligible)" "julia/Compiler/src/methodtable.jl:37 OverlayMethodTable redirects a query to an overlay's table apart from Base's; Julia trusts @consistent_overlay (precedent(julia: Compiler/src/abstractinterpretation.jl:935 concrete_eval_eligible) runs the native method for an overlaid call), the load infers each one over both tables" Core.Compiler.AbstractInterpreter function check_overlays_agree(interp::Core.Compiler.AbstractInterpreter, table::Core.MethodTable, helpers::Vector{Method}, root::Module = @__MODULE__)::Int
    local native = Core.Compiler.NativeInterpreter(Core.Compiler.get_inference_world(interp))
    local sigs = Any[]
    Base.visit(m -> push!(sigs, m.sig), table)
    foreach(m -> push!(sigs, m.sig), helpers)
    local answer(sig, i) = (local rts = Any[rt for (_, rt) in Base.code_typed_by_type(sig; optimize = false, interp = i)];
                            isempty(rts) ? nothing : Union{rts...})
    local out = String[]
    for sig in sigs
        local a, b = answer(sig, native), answer(sig, interp)
        # equal as types: two UnionAlls whose variables are named apart are one type
        a == b || push!(out, "$sig answers $a natively and $b over the overlay table")
    end
    # an effects claim (@assume_effects, a Method's purity), which Julia's inference trusts to fold or delete
    # a call, stands only on an overlay that claims what the Base method it replaces claims, read from that
    # method, or a part of it, never more: a weaker claim is always sound. Each effect the overlay drops is
    # stated at its own @quarantine, `<effect>: <why>`, the D7 text of how the module differs (an overlay
    # whose port may throw where Julia's runtime cannot keeps no nothrow); on any other WasmTarget method a
    # claim is refused (A75S6)
    local world = Core.Compiler.get_inference_world(interp)
    local overlays = Set{Method}()
    # a purity's claims, Julia's own decoding, less the consistent-overlay bit every overlay carries
    local effects = [f for f in fieldnames(Core.Compiler.EffectsOverride) if f !== :consistent_overlay]
    local claims(p) = (local e = Core.Compiler.decode_effects_override(p); Tuple(getfield(e, f) for f in effects))
    local none = claims(0x0000)
    # whether the @quarantine standing over `m` (its file and lines, REGISTRY's record) states the effect `n` it drops
    local stated(m::Method, n::Symbol) = any(e -> e isa QuarantineEntry && _norm_path(string(e.file)) == _norm_path(string(m.file)) &&
                                                  e.first <= m.line <= e.last && occursin(Regex("\\b$(n): \\S"), e.necessity), REGISTRY)
    Base.visit(table) do m
        push!(overlays, m)
        claims(m.purity) == none && return
        local ms = Base._methods_by_ftype(m.sig, -1, world)
        local i = ms === nothing ? nothing : findfirst(x -> x.method.sig == m.sig && x.method.module !== m.module, ms)
        i === nothing && return push!(out, "the overlay $m claims effects (purity $(m.purity)) and replaces no Base method of its signature")
        local base, mine = claims(ms[i].method.purity), claims(m.purity)
        base == mine && return
        any(k -> mine[k] && !base[k], eachindex(effects)) &&
            return push!(out, "the overlay $m claims effects (purity $(m.purity)) its Base method $(ms[i].method) does not (purity $(ms[i].method.purity))")
        for k in eachindex(effects)
            base[k] && !mine[k] && !stated(m, effects[k]) &&
                push!(out, "the overlay $m drops its Base method's $(effects[k]) claim without stating it at its @quarantine (`$(effects[k]): <why>`)")
        end
    end
    # a call-site claim (@assume_effects on an expression) writes its bits into the lowered statement's ssaflags,
    # above the IR's own flags (julia/src/julia.h:281 NUM_IR_FLAGS, three), and an @ccall's claim into its
    # foreigncall's calling convention (Base's @ccall_effects): no Base method backs either, so each is refused
    # wherever a WasmTarget method writes one (A78E2)
    local NUM_IR_FLAGS = 3
    local callsite(m::Method) = begin
        (isdefined(m, :generator) || m.source === nothing) && return nothing
        local ci = Base.uncompressed_ast(m)
        any(f -> (f >> NUM_IR_FLAGS) != 0, ci.ssaflags) && return "an @assume_effects on a call"
        for st in ci.code
            local c = Meta.isexpr(st, :(=)) ? st.args[2] : st
            Meta.isexpr(c, :foreigncall) && length(c.args) >= 5 || continue
            local cc = c.args[5] isa QuoteNode ? c.args[5].value : c.args[5]
            cc isa Tuple && length(cc) >= 2 && cc[2] isa Integer && cc[2] != 0 && return "an @ccall's effects claim"
        end
        return nothing
    end
    Base.visit(Core.methodtable) do m
        _within(m.module, root) || return
        claims(m.purity) != none && !(m in overlays) &&
            push!(out, "$m at $(m.file):$(m.line) claims effects (purity $(m.purity)) outside an overlay, which no Base claim backs")
        local why = callsite(m)
        why === nothing || push!(out, "$m at $(m.file):$(m.line) writes $why, which no Base claim backs")
    end
    isempty(out) || throw(ConstructionViolation("overlays_agree", join(out, "; ")))
    return 0
end

# the methods defined in `file`, read from Julia's one method table (Core.methodtable): wasm_array.jl's
# operations, the native bodies src/patch's overlays call
@quarantine pin"julia/src/method.c:1191 jl_method_def" "julia/src/method.c:1191 jl_method_def records each method's file as it defines it, which this reads back from Julia's method table" Base.visit function _methods_of_file(file::String)::Vector{Method}
    local out = Method[]
    local target = _norm_path(file)
    Base.visit(m -> _norm_path(string(m.file)) == target && push!(out, m), Core.methodtable)
    return out
end

"""
    DART_MODULES

The module each dart file loads into, by the first prefix of its key that matches: one module per
dart package (`Dart2Wasm` for dart2wasm/lib, `WasmBuilder` for wasm_builder), and inside it one per
library dart imports under a prefix at the pin (dart2wasm's `util.dart as util` and
`js/runtime_generator.dart as js`, wasm_builder's `ir/ir.dart as ir`, which exports every ir file);
dart2wasm's `package:wasm_builder/wasm_builder.dart as w` is the package module itself. A name dart
spells `p.X` is `P.X` in the module that binds P: the package modules and a package's library
modules are bound where src/julia/packages.jl declares them.

precedent(dart: an import prefix, the library's names under it; rust: a module per namespace).
Julia's differs: it has no per-file namespace, so a prefix is a module, and a file is loaded into it.
"""
@quarantine pin"pkg/analyzer/lib/src/dart/resolver/scope.dart:243 PrefixedNamespace" "the namespace a dart package or prefixed library gives its names, as dart's analyzer keeps a prefixed import's namespace; Julia differs: Julia has no per-file namespace, so each dart package or prefixed library is a Julia module" Base.Pair const DART_MODULES = (
    "dart2wasm/lib/util.dart" => (:Dart2Wasm, :Util),
    "dart2wasm/lib/js/runtime_generator.dart" => (:Dart2Wasm, :JS),
    "dart2wasm/lib/" => (:Dart2Wasm,),
    "wasm_builder/lib/src/ir/" => (:WasmBuilder, :IR),
    "wasm_builder/lib/" => (:WasmBuilder,),
)

# the module an LLVM unit loads into: LLVM's WebAssembly backend is one namespace, llvm::WebAssembly,
# and compiler-rt's builtins, the routines its libcalls name, load beside it
@quarantine pin"precedent(julia: base/ryu/Ryu.jl:1 Ryu)" "Julia has no per-file namespace; LLVM's ports share one module, as Julia keeps its port of the Ryu algorithm, an external code base, in one module of its own (precedent(julia: base/ryu/Ryu.jl:1 Ryu))" Base.Pair const LLVM_MODULES = (
    "llvm/" => (:LLVM,),
    "compiler-rt/" => (:LLVM,),
)

# the module a runtime file loads into: dart's patch libraries patch dart:core and its siblings, one
# runtime the program is compiled with, WasmTarget's module Runtime
@quarantine pin"pkg/dart2wasm/lib/target.dart:156 WasmTarget.extraRequiredLibraries" "the runtime's libraries, which every program is compiled with, as dart2wasm's target names them; Julia differs: Julia has no per-file namespace, so the runtime's ports share one module, the program's runtime" Base.Pair const RUNTIME_MODULES = (
    "sdk/lib/_internal/wasm/" => (:Runtime,),
)

# the module a file of the pin tables loads into
@quarantine pin"pkg/front_end/lib/src/base/uri_translator.dart:40 UriTranslator.translate" "a dart file's library resolved to where it lies, as dart's UriTranslator translates a package URI; Julia differs: the file key resolves to its package's or prefixed library's module, read by getglobal" Core.getglobal function _module_of(dart::String)::Module
    for (prefix, path) in (DART_MODULES..., LLVM_MODULES..., RUNTIME_MODULES...)
        startswith(dart, prefix) || continue
        local m = @__MODULE__
        for n in path
            isdefined(m, n) || throw(ConstructionViolation("include_dart", "the module $(join(path, '.')) for $dart is not declared (src/julia/packages.jl)"))
            m = getglobal(m, n)
        end
        return m
    end
    throw(ConstructionViolation("include_dart", "$dart is in no module of DART_MODULES"))
end

# the definition a top-level statement of a port carries, its docstring and @parity peeled, or nothing
@quarantine pin"julia/base/docs/Docs.jl:538 finddoc" "the definition a top-level statement marks, found inside its wrappers, as Julia's Docs finds the definitions inside a documented expression; Julia differs: a port's statement is a @parity or @quarantine definition, read by its parsed form" Base.Meta.isexpr function _marked_definition(st)::Union{Expr,Nothing}
    Meta.isexpr(st, :macrocall) && length(st.args) == 4 && st.args[1] == GlobalRef(Core, Symbol("@doc")) && (st = st.args[4])
    Meta.isexpr(st, :macrocall) && length(st.args) == 4 && _is_macro(st, Symbol("@parity")) || return nothing
    local def = st.args[4]
    _is_macro(def, Symbol("@unported")) && (def = def.args[end])
    return def
end

# whether a top-level statement of a port declares a type: a struct, abstract or primitive type,
# @enum or @closed sum behind @parity, which the first pass evaluates
@quarantine pin"julia/src/builtins.c:1978 jl_f__structtype" "a type declaration, evaluated before any signature names it, as Julia's lowering makes a struct's type with _structtype before its body; Julia differs: a declaration is read by its head, struct, abstract or primitive, so every file's declarations are evaluated first" Base.Meta.isexpr function _is_declaration(st)::Bool
    local def = _marked_definition(st)
    def === nothing && return false
    return Meta.isexpr(def, :struct) || Meta.isexpr(def, :abstract) || Meta.isexpr(def, :primitive) ||
           (Meta.isexpr(def, :macrocall) && def.args[1] in (Symbol("@enum"), Symbol("@closed")))
end

# the names a declaration's supertype and field types mention, each with the module path it is
# qualified by (empty for a bare name): the declarations it must follow
@quarantine pin"julia/src/builtins.c:2204 jl_f__typebody" "a type's supertype and field types, which must exist before it is declared, as Julia sets a struct's fields with _typebody once its types exist; Julia differs: they are read from the parsed declaration to order the declarations" Base.Meta.isexpr function _declaration_needs(def)::Vector{Tuple{Vector{Symbol},Symbol}}
    local out = Tuple{Vector{Symbol},Symbol}[]
    local walk(ex) = if ex isa Symbol
        push!(out, (Symbol[], ex))
    elseif Meta.isexpr(ex, :., 2) && ex.args[2] isa QuoteNode
        local path = Symbol[]
        local a = ex.args[1]
        while Meta.isexpr(a, :., 2) && a.args[2] isa QuoteNode
            pushfirst!(path, a.args[2].value); a = a.args[1]
        end
        a isa Symbol && pushfirst!(path, a)
        push!(out, (path, ex.args[2].value))
    elseif ex isa Expr
        foreach(walk, ex.args)
    end
    if Meta.isexpr(def, :struct)
        local head = def.args[2]
        Meta.isexpr(head, :(<:)) && (walk(head.args[2]); head = head.args[1])
        # a type parameter's bound (`Row{V<:Union{A,B}}`) names the declarations it must follow too
        Meta.isexpr(head, :curly) && foreach(p -> Meta.isexpr(p, :(<:)) && walk(p.args[2]), head.args[2:end])
        for f in def.args[3].args
            Meta.isexpr(f, :const) && (f = f.args[1])   # a mutable struct's `const f::T`
            Meta.isexpr(f, :(::)) && length(f.args) == 2 && walk(f.args[2])
        end
    elseif Meta.isexpr(def, :abstract) || Meta.isexpr(def, :primitive)
        Meta.isexpr(def.args[1], :(<:)) && walk(def.args[1].args[2])
    elseif Meta.isexpr(def, :macrocall) && def.args[1] === Symbol("@closed")
        walk(def.args[end].args[1].args[2])   # the sum's kinds
    end
    return out
end

# the function a top-level statement of a port defines by a marked definition, or nothing: the module
# path it is qualified by (empty for a bare name; `WasmBuilder.f` from an ir file, a package's member
# function owned by the package module) and its name, the generic the loader declares before the
# second pass
@quarantine pin"julia/src/method.c:1141 jl_declare_const_gf" "a generic function declared before another module adds a method to it, as Julia declares a function's binding before its methods; Julia differs: dart resolves a library's names first, so the function's name is read from the definition and declared between passes" Base.Meta.isexpr function _generic_name(st)::Union{Tuple{Any,Symbol},Nothing}
    local def = _marked_definition(st)
    def === nothing && return nothing
    while Meta.isexpr(def, :macrocall) && def.args[1] in _TRANSPARENT_MACROS
        def = def.args[end]
    end
    (Meta.isexpr(def, :function) || Meta.isexpr(def, :(=))) || return nothing
    local c = _call(def.args[1])
    c === nothing && return nothing
    local f = c.args[1]
    f isa Symbol && return (nothing, f)
    Meta.isexpr(f, :., 2) && f.args[2] isa QuoteNode && f.args[2].value isa Symbol && return (f.args[1], f.args[2].value)
    return nothing
end

"""
    include_dart("<file>.dart", ...)

Loads the ports of those dart files, each its path under the sdk's pkg/ (`_jl_path`), each into its
module (`DART_MODULES`): the only way a file of src/ outside src/julia loads, called once with every
port. The paths must be in `DART_FILES`; when the package has loaded, the files it loaded are
exactly the directory's (`check_include_dart`). It loads in two passes: first every file's type
declarations (struct, abstract and primitive type, @enum and @closed sum behind @parity), each
after the declarations its supertype, field types or kinds name, then every function a marked
definition binds declared (no method), then every other definition, file by file in DART_FILES
order; two declarations that need each other refuse the load.

precedent(dart: `part`/`part of` naming each file, and a library's declarations resolved before
its bodies; rust: `mod`, and items independent of their order). Julia's differs: `include` takes any
path and a signature can name only a type that exists, so the file map is a table checked against
the directory and the loader orders the passes.
"""
@quarantine pin"julia/base/loading.jl:3002 _include" "the pinned files included, as Julia's _include evaluates a file in a module; Julia differs: include loads any path in its text's order, so include_dart admits the pin table's files alone and records each it loads" Base.push! function include_dart(darts::String...)::Nothing
    isempty(INCLUDED) || throw(ConstructionViolation("include_dart", "include_dart is called once, with every port"))
    for d in darts
        d in DART_FILES || d in LLVM_FILES || d in RUNTIME_FILES ||
            throw(ConstructionViolation("include_dart", "$d is no file of the pin tables DART_FILES, LLVM_FILES and RUNTIME_FILES"))
        d in INCLUDED && throw(ConstructionViolation("include_dart", "$d is included twice"))
        push!(INCLUDED, d)
    end
    local order = String[d for d in (DART_FILES..., LLVM_FILES..., RUNTIME_FILES...) if d in INCLUDED]
    _load_two_pass!(Tuple{Module,String}[(_module_of(d), _jl_path(d)) for d in order])
    return nothing
end

"""
    _load_two_pass!(units)

Loads each `(module, file)` of `units` in two passes: the type declarations of every file first,
ordered so each follows the declarations its supertype and field types name in the units (by
module and name; a dotted name by the module named last before it), then each file's other
statements in order. Two declarations that need each other refuse the load, naming both.
"""
@quarantine pin"pkg/front_end/lib/src/kernel/kernel_target.dart:431 KernelTarget.buildOutlines" "every file's declarations built before any body, as dart's front end builds each library's outlines first; Julia differs: Julia evaluates a file top to bottom, so the type declarations of every file are evaluated in a first pass and the rest in a second" Base.include function _load_two_pass!(units::Vector{Tuple{Module,String}})::Nothing
    local decls = Tuple{Module,String,Any,Symbol}[]
    local generics = Tuple{Module,Tuple{Any,Symbol}}[]
    for (m, path) in units
        include_dependency(path; track_content = true)
        local top = Meta.parseall(read(path, String); filename = path)
        local lnn = LineNumberNode(1, Symbol(path))
        for st in top.args
            st isa LineNumberNode && (lnn = st; continue)
            _is_declaration(st) && push!(decls, (m, path, Expr(:toplevel, lnn, st), last(_defines(_marked_definition(st), lnn))))
            local g = _generic_name(st)
            g === nothing || push!(generics, (m, g))
        end
    end
    local index = Dict{Tuple{Module,Symbol},Int}((d[1], d[4]) => i for (i, d) in enumerate(decls))
    local needs(i) = begin
        local m = decls[i][1]
        local out = Int[]
        for (path, n) in _declaration_needs(_marked_definition(decls[i][3].args[2]))
            local target = isempty(path) ? m : nothing
            if !isempty(path)
                for (mm, _, _, _) in decls
                    nameof(mm) === path[end] && (target = mm; break)
                end
            end
            target === nothing && continue
            local j = get(index, (target, n), 0)
            j != 0 && j != i && push!(out, j)
        end
        out
    end
    local state = zeros(Int, length(decls))   # 0 unvisited, 1 on the path, 2 evaluated
    local visit(i, from) = begin
        state[i] == 2 && return
        state[i] == 1 && throw(ConstructionViolation("include_dart",
            "the declarations $(decls[from][4]) and $(decls[i][4]) need each other ($(decls[i][2]))"))
        state[i] = 1
        foreach(j -> visit(j, i), needs(i))
        Core.eval(decls[i][1], decls[i][3])
        state[i] = 2
    end
    foreach(i -> visit(i, i), eachindex(decls))
    # every function a marked definition binds exists before any body names it: a method another
    # module's file adds (`WasmBuilder.serialize(s, x::IR.RefType)`, dart's interface method
    # implemented elsewhere) loads whatever the file order; `function f end` makes no method
    for (m, (q, g)) in generics
        # a qualified name declares in the module it names, a package module of this one's root, never
        # Base or Core (a method of their functions extends what exists)
        local owner = q === nothing ? m : something(_resolve_name(m, q), nothing)
        owner isa Module && owner !== Base && owner !== Core && _within(owner, Base.moduleroot(m)) || continue
        isdefined(owner, g) || Core.eval(owner, Expr(:function, g))
    end
    for (m, path) in units
        Base.include(st -> _is_declaration(st) ? nothing : st, m, path)
    end
    return nothing
end

# the source file of a dart file of the pin table, relative to src/: dart2wasm's lib/<f>.dart is
# <f>.jl, wasm_builder's lib/<f>.dart and lib/src/<f>.dart are wasm_builder/<f>.jl (dev/MARCH.md 1.A4)
@quarantine unpinned "WasmTarget's own map from a pinned source file to its port's file under src/ (dev/MARCH.md 1.A4), where the sdk keeps two packages' lib/ and llvm-project its llvm/ and compiler-rt/: no ecosystem defines the map, so it has no counterpart (dev/quarantine_no_counterpart.txt)" Base.match function _jl_rel(dart::String)::String
    # an LLVM unit's port is src/llvm/<its name, WebAssembly's prefix dropped, snake_case>.jl
    local u = match(r"^llvm/(?:[\w]+/)*(?:WebAssembly)?(\w+)$", dart)
    u === nothing || return "llvm/" * snake(u[1]) * ".jl"
    # a unit of compiler-rt's builtins is src/llvm/compiler_rt/<its name>.jl
    local c = match(r"^compiler-rt/lib/builtins/(\w+)$", dart)
    c === nothing || return "llvm/compiler_rt/" * c[1] * ".jl"
    # a runtime file's port is src/runtime/<its path under sdk/lib/_internal/wasm>.jl
    local r = match(r"^sdk/lib/_internal/wasm/([\w/]+)\.dart$", dart)
    r === nothing || return "runtime/" * r[1] * ".jl"
    local m = match(r"^(?:dart2wasm/lib/|(wasm_builder/)lib/(?:src/)?)([\w/]+)\.dart$", dart)
    m === nothing && throw(ConstructionViolation("include_dart", "$dart is no path under dart2wasm/lib or wasm_builder/lib"))
    return something(m[1], "") * m[2] * ".jl"
end
@quarantine pin"julia/base/path.jl:448 abspath" "a port's file named by its absolute path, as Julia's abspath gives one; Julia differs: the path is src joined to the port's relative path, which _jl_rel maps from the pinned file" Base.joinpath _jl_path(dart::String)::String = normpath(joinpath(SRC, _jl_rel(dart)))

"""
    PIN

The dart-lang/sdk commit every anchor cites (dev/PARITY_MASTER.md states it; the ratchet's L213
holds the two equal). An anchor's file is its path under that checkout's pkg/.
"""
@quarantine pin"julia/stdlib/LibGit2/src/types.jl:19 GitHash" "the oracle's commit, a git object id, as Julia's LibGit2 holds a commit by its GitHash; Julia differs: the id is a constant string the anchors' resolver compares to the pinned checkout's HEAD" Core.String const PIN::String = "898a1e4bbfbc472dc0a9505dc7d2e4c21d6f856e"

"""
    check_include_dart(src, included) -> Int

The file map's check: the .jl files under `src` outside `src/julia`, the module file
`src/WasmTarget.jl` aside, are exactly the source files of the dart files `included` names.
Throws a `ConstructionViolation` naming a file loaded otherwise or a dart file with no source.
"""
@quarantine pin"julia/base/file.jl:1194 walkdir" "the port files on disk, listed by walking the directory, as Julia's walkdir lists a tree; Julia differs: the listing is the file map's other side, and a file it holds that include_dart did not load refuses the load" Base.Filesystem.walkdir function check_include_dart(src::String, included::Vector{String})::Int
    local listed = String[]
    for (dir, _, files) in walkdir(src), f in files
        local path = normpath(joinpath(dir, f))
        (endswith(f, ".jl") && !_inside(path, joinpath(src, "julia")) && !_inside(path, joinpath(src, "patch")) &&
         _norm_path(path) != _norm_path(joinpath(src, "WasmTarget.jl"))) || continue
        push!(listed, replace(relpath(path, src), '\\' => '/'))
    end
    local loaded = String[_jl_rel(d) for d in included]
    for f in listed
        f in loaded || throw(ConstructionViolation("include_dart", "src/$f is a file include_dart did not load from the pin table"))
    end
    for (d, f) in zip(included, loaded)
        f in listed || throw(ConstructionViolation("include_dart", "$d is included but src has no $f"))
    end
    return 0
end
"""
    snake(symbol) -> String

The one naming rule: a dart symbol's Julia name, camelCase to snake_case, an acronym run kept
together (`toJSON` → `to_json`, `i32Const` → `i32_const`), a leading `_` kept.
"""
@quarantine pin"pkg/linter/lib/src/utils.dart:67 isLowerCamelCase" "a dart member's name, lowerCamelCase as dart's linter requires, written in Julia's convention; Julia differs: Julia names functions in snake_case, so the camelCase is split at each capital and lowercased" Base.lowercase function snake(s::AbstractString)::String
    local m = match(r"^(_*)(.*)$"s, s)
    local body = replace(m[2], r"([A-Z]+)([A-Z][a-z])" => s"\1_\2")
    body = replace(body, r"([a-z0-9])([A-Z])" => s"\1_\2")
    return m[1] * lowercase(body)
end

# the dart members Julia spells as a Base function, the one name the rule admits for each: the
# operators dart declares on a class, and Object's toString and hashCode, which Julia's show and hash
# answer
@quarantine pin"dart2wasm/lib/intrinsics.dart:437 Intrinsifier._binaryOperatorMap" "dart's operators, each by its name, as dart2wasm's intrinsifier keys its operators; Julia differs: each operator and Object's toString and hashCode is a Base function, the one name the rule admits for it" Base.Dict const DART_BASE = Dict{String,Symbol}(
    "toString" => :show, "hashCode" => :hash,
    "==" => :(==), "[]" => :getindex, "[]=" => :setindex!, "+" => :+, "-" => :-, "unary-" => :-,
    "*" => :*, "/" => :/, "~/" => :div, "%" => :mod, "<" => :<, ">" => :>, "<=" => :<=, ">=" => :>=,
    "&" => :&, "|" => :|, "^" => :xor, "~" => :~, "<<" => :<<, ">>" => :>>, ">>>" => :>>>)

# the Julia names the rule admits for an anchor's symbol: `X` its type or unnamed constructor X, or
# Abstract<X> the hierarchy of a class another extends (a top-level function or variable `f`:
# snake(f)); `X.m` the Base function DART_BASE names for m alone, else snake(m) (a method, getter or
# field), X_snake(m) (a static or named constructor) or set_snake(m)! (a setter). A dart name that is
# a Julia keyword is written var"<name>", Julia's own spelling of any identifier, so the rule needs no
# case for it
@quarantine pin"pkg/kernel/lib/src/ast/names.dart:21 Name" "a dart member's name, an operator, a getter, a setter or a constructor, as dart's Kernel names each member; Julia differs: dart and Julia name a definition by different conventions, so one rule gives the Julia names it admits" Base.Symbol function _admitted_names(symbol::AbstractString)::Vector{Symbol}
    local parts = split(symbol, '.'; limit = 2)
    # a class another extends is also its hierarchy, Abstract<X>: Julia's own convention for a
    # concrete type with subtypes (precedent(julia: AbstractArray and Array, AbstractDict and Dict))
    length(parts) == 1 && return unique([Symbol(symbol), Symbol(snake(symbol)), Symbol("Abstract", symbol)])
    local x, m = parts
    haskey(DART_BASE, m) && return Symbol[DART_BASE[m]]
    return Symbol[Symbol(snake(m)), Symbol(x, "_", snake(m)), Symbol("set_", snake(m), "!")]
end

# the stub @unported stands for: a function whose body rejects with its anchor, or a struct written
# with no fields (its dart fields come with its port) whose only constructor does. The struct holds one
# field of type Union{}, which no value has, so no value of it exists: a fieldless struct would be a
# singleton, its `instance` a value no constructor made
@quarantine pin"sdk/lib/core/errors.dart:595 UnimplementedError" "an unported definition stops the compile at itself, as dart throws UnimplementedError at a member not yet implemented; Julia differs: the stub's body rejects with its anchor, and a struct stub holds a field of type Union{}, so no value of it exists" Base.Meta.isexpr function _unported(anchor::String, def, source::LineNumberNode)::Expr
    local reject = GlobalRef(@__MODULE__, :reject!)
    local unported = GlobalRef(@__MODULE__, :Unported)
    local refuse(why) = throw(ConstructionViolation("@unported", "$(_at(source)): $why"))
    if Meta.isexpr(def, :function, 2) || Meta.isexpr(def, :(=), 2)
        local c = _call(def.args[1])
        c === nothing && refuse("not a function definition")
        all(a -> a isa LineNumberNode, Meta.isexpr(def.args[2], :block) ? def.args[2].args : (def.args[2],)) ||
            refuse("an unported definition has no body: its body is the rejection")
        return Expr(def.head, def.args[1], Expr(:block, source, Expr(:call, reject, Expr(:call, unported, anchor), string(c))))
    elseif Meta.isexpr(def, :struct)
        local t = def.args[2]
        local x = Meta.isexpr(t, :(<:)) ? t.args[1] : t
        x isa Symbol || refuse("an unported struct has no type parameters")
        all(a -> a isa LineNumberNode, def.args[3].args) || refuse("an unported struct has no fields: its only constructor is the rejection")
        local ctor = Expr(:(=), Expr(:call, x, Expr(:..., :args)), Expr(:block, source, Expr(:call, reject, Expr(:call, unported, anchor), "$x(...)")))
        return Expr(:struct, def.args[1], t, Expr(:block, source, Expr(:(::), :_unported, :(Union{})), ctor))
    end
    refuse("@unported stands for a function or a struct")
end

# whether an expression is a call of the macro named `name` (bare or qualified)
@quarantine pin"julia/base/docs/Docs.jl:563 isquotedmacrocall" "whether an expression is a call of a named macro, as Julia's Docs reads a macro call's form; Julia differs: the macro is named bare or qualified, by its module or a GlobalRef" Base.Meta.isexpr _is_macro(ex, name::Symbol)::Bool =
    Meta.isexpr(ex, :macrocall) && (ex.args[1] === name || (Meta.isexpr(ex.args[1], :.) && ex.args[1].args[end] == QuoteNode(name)) ||
                                     (ex.args[1] isa GlobalRef && ex.args[1].name === name))

# ---- the anchors resolve at the pin (L213) ----------------------------------------------------------
# An anchor names a dart line; the line must declare the anchor's symbol at PIN, read from a checkout
# of dart-lang/sdk at that commit in one place, ~/.cache/wasmtarget/dart-sdk (dev/fetch_dart_sdk.sh
# makes it). Where the checkout exists, @parity refuses an anchor that does not resolve at its line
# and the package's load checks every anchor; the ratchet's L213 requires the checkout.

# An LLVM anchor names a line of the llvm-project checkout at LLVM_PIN, ~/.cache/wasmtarget/llvm-project
# (dev/fetch_llvm.sh makes it), its unit one of LLVM_FILES and its symbol `X` or `X::m`, read the
# same way: @parity refuses one that does not resolve where the checkout exists, the load checks
# every one, and the ratchet's L213 requires the checkout once an LLVM anchor exists.

"""
    LLVM_PIN

The llvm/llvm-project commit every LLVM anchor cites (dev/PARITY_MASTER.md's second oracle,
dev/LEDGER.md D42). An LLVM anchor's file is its path under that checkout.
"""
@quarantine pin"julia/stdlib/LibGit2/src/types.jl:19 GitHash" "the second oracle's commit, a git object id, as Julia's LibGit2 holds a commit by its GitHash; Julia differs: the id is a constant string the LLVM anchors' resolver compares to llvm-project's HEAD" Core.String const LLVM_PIN::String = "7a941dfb2877a0b8cf30323fefa85ad019e0b0f5"

# the checkout of llvm-project at LLVM_PIN, or nothing when there is none at the one path
@quarantine pin"julia/base/initdefs.jl:105 init_depot_path" "the second oracle's checkout at one path under the home directory, as Julia's default depot lies under it; Julia differs: the checkout counts only at the commit LLVM_PIN names, and nothing is given where there is none" Base.Filesystem.homedir function _pin_llvm()::Union{String,Nothing}
    local dir = joinpath(homedir(), ".cache", "wasmtarget", "llvm-project")
    return _head_commit(dir) == LLVM_PIN ? dir : nothing
end

# A Julia anchor names a line of Julia's own sources at JULIA_PIN, ~/.cache/wasmtarget/julia
# (dev/fetch_julia.sh makes it), its unit one of JULIA_FILES and its symbol a C function, struct,
# typedef or macro, read as an LLVM anchor is: @parity refuses one that does not resolve where the
# checkout exists, the load checks every one, and the ratchet's L213 requires the checkout.

"""
    JULIA_PIN

The JuliaLang/julia commit every Julia anchor cites: the julia WasmTarget runs, 1.12.7's tag
(Base.GIT_VERSION_INFO.commit). A Julia anchor's file is its path under that checkout.
"""
@quarantine pin"julia/stdlib/LibGit2/src/types.jl:19 GitHash" "the julia WasmTarget runs, a commit of JuliaLang/julia, a git object id as Julia's LibGit2 holds a commit by its GitHash; Julia differs: the id is a constant string, the one Julia records in Base.GIT_VERSION_INFO, which the Julia anchors' resolver compares to the checkout's HEAD" Core.String const JULIA_PIN::String = "6d172b025e4befc4d274d9fbc9339917a8a86b65"

# the checkout of Julia's sources at JULIA_PIN, or nothing when there is none at the one path
@quarantine pin"julia/base/initdefs.jl:105 init_depot_path" "the julia checkout at one path under the home directory, as Julia's default depot lies under it; Julia differs: the checkout counts only at the commit JULIA_PIN names, and nothing is given where there is none" Base.Filesystem.homedir function _pin_julia()::Union{String,Nothing}
    local dir = joinpath(homedir(), ".cache", "wasmtarget", "julia")
    return _head_commit(dir) == JULIA_PIN ? dir : nothing
end

# A utf8proc anchor names a line of JuliaStrings/utf8proc, Julia's own C dependency (libjulia links it; Base.Unicode
# ccalls it), a pin derived from JULIA_PIN (dev/LEDGER.md D42, D45): its commit is UTF8PROC_SHA1 in deps/utf8proc.version
# of the julia checkout at JULIA_PIN, the line Julia's own build reads, never a commit typed here; its checkout is
# ~/.cache/wasmtarget/utf8proc (dev/fetch_julia.sh makes it from the same line). Its anchors are
# `utf8proc/<file>.<c|h>:<line> <X>` and `precedent(utf8proc: <file>.<c|h>:<line> <X>)`, read as a Julia C anchor is.

# the checkout a C-family pin's anchors resolve at (LLVM's, Julia's or utf8proc's), or nothing where there is none
@quarantine unpinned "the checkout a C-family pin's anchors resolve at: the directory WasmTarget's own pin records (JULIA_PIN, LLVM_PIN, utf8proc's) name, held at the commit the record names; a reader of WasmTarget's own records, which no ecosystem defines" Base.Filesystem.homedir function _c_pin_checkout(pin::Symbol)::Union{String,Nothing}
    pin === :julia && return _pin_julia()
    pin === :llvm && return _pin_llvm()
    pin === :utf8proc || throw(ConstructionViolation("_c_pin_checkout", "no C-family pin is named $pin: llvm, julia and utf8proc are"))
    local jl = _pin_julia()
    jl === nothing && return nothing
    local version = joinpath(jl, "deps", "utf8proc.version")
    isfile(version) || return nothing
    local m = match(r"^UTF8PROC_SHA1=([0-9a-f]{40})$"m, read(version, String))
    m === nothing && return nothing
    local dir = joinpath(homedir(), ".cache", "wasmtarget", "utf8proc")
    return _head_commit(dir) == m[1] ? dir : nothing
end
@quarantine pin"julia/base/Base_compiler.jl:10 _included_files" "the pin table of a C-family pin, the units its ports include, as Julia keeps a table of the source files it includes; Julia differs: LLVM's and Julia's each have a table, chosen by the pin's name" Base.Symbol _c_pin_units(pin::Symbol)::Tuple{Vararg{String}} = pin === :julia ? JULIA_FILES : LLVM_FILES
# why a C-family pin has no checkout, and the command that makes it
@quarantine unpinned "the refusal of a C-family pin with no checkout, naming the dev/fetch_*.sh command that makes it; a message over WasmTarget's own pin records, which no ecosystem defines" Base.Symbol function _c_pin_missing(pin::Symbol)::String
    pin === :julia && return "no checkout of JuliaLang/julia at $JULIA_PIN at ~/.cache/wasmtarget/julia: bash dev/fetch_julia.sh"
    pin === :llvm && return "no checkout of llvm-project at $LLVM_PIN at ~/.cache/wasmtarget/llvm-project: bash dev/fetch_llvm.sh"
    pin === :utf8proc && return "no checkout of JuliaStrings/utf8proc at ~/.cache/wasmtarget/utf8proc at the commit deps/utf8proc.version names (UTF8PROC_SHA1) in the julia checkout at $JULIA_PIN: bash dev/fetch_julia.sh"
    throw(ConstructionViolation("_c_pin_missing", "no C-family pin is named $pin: llvm, julia and utf8proc are"))
end

# a C++ class or struct declared at column 0, a template's parameters before it, and its name
@quarantine pin"precedent(dart: pkg/dap_adapters/lib/src/utils.dart:73 _stackFrameLocationPattern)" "a C++ class or struct declared at column 0 read by one regex, its template parameters before it, as dart's debug adapter reads a stack frame's location by one; Julia differs: the regex is anchored at the line's start, since clang-format puts a namespace's declarations at column 0" Base.var"@r_str" const CPP_DECL_RX = r"^(?:template\s*<[^>]*>\s*)?(?:class|struct)\s+([A-Za-z_]\w*)"

# the class or struct whose body holds line `i` of an LLVM source: the nearest code line above it at
# column 0 (clang-format puts a namespace's declarations there and their members at column 2; an
# access specifier sits at column 0 inside the body), nothing for no class
@quarantine pin"pkg/analyzer/lib/src/dart/ast/utilities.dart:23 NodeLocator" "the class whose body holds a line of an LLVM source, as dart's NodeLocator finds the node enclosing an offset; Julia differs: Julia parses no C++, so the class is read from clang-format's columns, the nearest code line above it at column 0" Base.match function _cpp_enclosing(lines::Vector{String}, i::Int)::Union{String,Nothing}
    for j in i-1:-1:1
        local l = lines[j]
        (isempty(l) || l[1] in (' ', '}', '/', '#', '*')) && continue
        occursin(r"^(?:public|private|protected)\s*:", l) && continue
        local m = match(CPP_DECL_RX, l)
        return m === nothing ? nothing : String(m[1])
    end
    return nothing
end

# why line `ln` of an LLVM source does not declare `symbol`, or nothing when it does: `X` a class or
# struct X at column 0, a function X defined or declared at column 0, an array X declared at column 0
# (`static const T X[] = {`, a table of C data), or a variable X declared at column 0, a file-scope object
# (`static _Atomic(jl_sym_t*) symtab = NULL;`: its type's specifiers, then X, initialized or not, no `=`
# before it, so a use of X in another's initializer is none); `X::m` X's member m defined out of line at
# column 0 (X's template arguments between), or declared at column 2 of X's body (a method, constructor or field)
@quarantine pin"pkg/analyzer/lib/src/dart/resolver/comment_reference_resolver.dart:29 CommentReferenceResolver.resolve" "a C anchor's symbol is resolved by its form, a simple name read as a top-level declaration and a qualified one X::m as a member of X, as dart's analyzer resolves a comment reference by its form, a simple identifier looked up in scope and a prefixed one as a member of its prefix's element (pkg/analyzer/lib/src/dart/resolver/comment_reference_resolver.dart:29 CommentReferenceResolver.resolve); Julia differs: the declaration is the one line of the pinned checkout's file the anchor names, read by clang-format's columns and C's declaration forms where dart looks the name up in the resolved program's scopes, and it returns why the line does not declare the symbol where dart records the element or nothing" Base.occursin function _cpp_declares(lines::Vector{String}, ln::Int, symbol::AbstractString)::Union{String,Nothing}
    ln <= length(lines) || return "line $ln is past the file's end ($(length(lines)) lines)"
    local l = lines[ln]
    local s = lstrip(l)
    local col = ncodeunits(l) - ncodeunits(s)
    (startswith(s, "//") || startswith(s, "/*") || startswith(s, "*")) && return "line $ln is a comment"
    local parts = split(symbol, "::"; limit = 2)
    if length(parts) == 1
        local x = parts[1]
        col == 0 || return "line $ln is at column $col, not a top-level declaration's 0"
        local d = match(CPP_DECL_RX, s)
        d !== nothing && return d[1] == x ? nothing : "line $ln declares $(d[1]), not $x"
        # C's forms Julia's sources use: a struct's typedef closing its body (`} jl_genericmemory_t;`) or
        # naming its tag (`typedef struct _jl_value_t jl_value_t;`), a macro, and a builtin's JL_CALLABLE
        local c = match(r"^(?:\}\s*([A-Za-z_]\w*)\s*;|typedef\s+struct\s+\w+\s+\*?([A-Za-z_]\w*)\s*;|#\s*define\s+([A-Za-z_]\w*)|JL_CALLABLE\(([A-Za-z_]\w*)\))", s)
        if c !== nothing
            local n = something(c[1], c[2], c[3], c[4])
            return n == x ? nothing : "line $ln declares $n, not $x"
        end
        occursin(Regex("(?<![\\w:~.>])\\Q" * x * "\\E\\s*(?:\\(|\\[[^\\]]*\\]\\s*[=;])"), s) && return nothing
        # a file-scope variable: its specifiers (a word, a parenthesized _Atomic(T), a pointer's `*`) and no
        # `=` or `;` before X, then its initializer's `=` (not `==`) or the declaration's `;`
        return occursin(Regex("^(?!return\\b)[^=;]*[\\w)*]\\s*(?<![\\w:~.>])\\Q" * x * "\\E\\s*(?:=(?!=)|;)"), s) ? nothing :
            "line $ln does not declare $x"
    end
    local x, m = parts
    if col == 0
        return occursin(Regex("(?<![\\w:])\\Q" * x * "\\E(?:<[^<>]*>)?::\\Q" * m * "\\E\\s*\\("), s) ? nothing :
            "line $ln does not define $x::$m"
    end
    col == 2 || return "line $ln is at column $col, not a member's 2"
    local enc = _cpp_enclosing(lines, ln)
    enc == x || return "line $ln is in the body of $(enc === nothing ? "no class" : enc), not $x"
    return occursin(Regex("(?<![\\w:~.>])\\Q" * m * "\\E\\s*(?:[(;={\\[]|\$)"), s) ? nothing : "line $ln does not declare $x::$m"
end

# an anchor of either pin: a dart file under pkg/ (1), or an LLVM, compiler-rt, Julia or utf8proc unit (2) and its
# extension (3); its line (4); its symbol (5), dart's X or X.m, or C++'s X or X::m
@quarantine pin"precedent(dart: pkg/dap_adapters/lib/src/utils.dart:73 _stackFrameLocationPattern)" "an anchor names a pinned file, a line and the symbol declared there, read by one regex, as dart's debug adapter reads a stack frame's file, line and column from text by one (precedent(dart: pkg/dap_adapters/lib/src/utils.dart:73 _stackFrameLocationPattern)); Julia differs: this regex is anchored to one whole anchor, where :73's is unanchored and read by firstMatch, and it ends in the declared symbol where :73 ends in a column" Base.var"@r_str" const ANCHOR_RX = r"^(?:([\w/]+\.dart)|((?:llvm|julia|compiler-rt|utf8proc)/[\w/-]+)\.(cpp|c|h|inc|jl|scm)):([1-9]\d*) ([A-Za-z_$][\w$]*(?:\.\S+)?|[A-Za-z_]\w*!?(?:::[A-Za-z_]\w*)?|[A-Za-z_][\w<>-]*\??)$"

"""
    Anchor

An anchor's parts (`parse_anchor`), the one reading every check uses: `pin`, `:dart`, `:llvm` or `:julia`;
`unit`, its key in the pin table (a dart file under the sdk's pkg/, `DART_FILES`, or of its runtime
library, sdk/lib/_internal/wasm/; an LLVM unit, its
path without the extension, `LLVM_FILES`; a Julia unit, `julia/` and its path without the extension,
`JULIA_FILES`); `file`, its path under the pinned checkout; `line`;
`symbol`, as the naming rule reads it (dart's X or X.m; an LLVM member X::m read as X.m); and
`written`, the symbol as the anchor writes it.
"""
@quarantine pin"pkg/dap_adapters/lib/src/utils.dart:143 StackFrameLocation" "an anchor's parts, its file, line and symbol, read once from its string, as dart's debug adapter keeps a stack frame's parsed location; Julia differs: the parts name a pinned declaration, its pin and its unit in the pin table, where the location names a file, line and column" Core.Symbol struct Anchor
    pin::Symbol
    unit::String
    file::String
    line::Int
    symbol::String
    written::String
end

"""    parse_anchor(s) -> Union{Anchor,Nothing}

The parts of `s`, an anchor of either pin; nothing when it reads as neither
"<file>.dart:<line> <X or X.m>" nor "llvm/<unit>.<cpp|h>:<line> <X or X::m>" nor
"compiler-rt/<unit>.<c|h|inc>:<line> <X>" nor "julia/<unit>.<c|cpp|h|jl>:<line> <X>" nor
"utf8proc/<file>.<c|h>:<line> <X>"."""
@quarantine pin"precedent(dart: pkg/dap_adapters/lib/src/utils.dart:99 _parseStackFrame)" "an anchor's forms, one per pin, read by one regex into its file, line and symbol, as dart's debug adapter parses a stack frame's location from its pattern's match (precedent(dart: pkg/dap_adapters/lib/src/utils.dart:99 _parseStackFrame)); Julia differs: it reads a symbol where :99 reads a column; a string that is no anchor gives nothing, as :99 gives null, never a refusal" Base.match function parse_anchor(s::AbstractString)::Union{Anchor,Nothing}
    local m = match(ANCHOR_RX, s)
    m === nothing && return nothing
    local sym = String(m[5])
    if m[1] !== nothing
        occursin("::", sym) && return nothing
        # dart2wasm's units lie under the checkout's pkg/; the wasm runtime library's (sdk/lib/_internal/wasm/,
        # A52S1) under its sdk/, the unit itself
        local unit = String(m[1])
        return Anchor(:dart, unit, startswith(unit, "sdk/") ? unit : joinpath("pkg", unit), parse(Int, m[4]), sym, sym)
    end
    occursin('.', sym) && return nothing
    # Julia's units lie under its checkout's root, the unit less its `julia/` prefix; LLVM's (C++ alone)
    # under llvm-project's
    # a femtolisp name (a hyphen, a trailing `?`, `<` or `>`) is a .scm unit's alone, the femtolisp parser's
    occursin(r"[-<>?]", sym) && m[3] != "scm" && return nothing
    if startswith(m[2], "julia/")
        return Anchor(:julia, String(m[2]), m[2][length("julia/")+1:end] * "." * m[3], parse(Int, m[4]), replace(sym, "::" => "."), sym)
    end
    # utf8proc's files, C, lie under its checkout's root, the unit less its `utf8proc/` prefix; C has no member
    if startswith(m[2], "utf8proc/")
        m[3] in ("c", "h") && !occursin("::", sym) || return nothing
        return Anchor(:utf8proc, String(m[2]), m[2][length("utf8proc/")+1:end] * "." * m[3], parse(Int, m[4]), sym, sym)
    end
    # LLVM's units are C++, compiler-rt's builtins C (an .inc a file its units include), both at the llvm pin
    (startswith(m[2], "compiler-rt/") ? m[3] in ("c", "h", "inc") : m[3] in ("cpp", "h")) || return nothing
    return Anchor(:llvm, String(m[2]), m[2] * "." * m[3], parse(Int, m[4]), replace(sym, "::" => "."), sym)
end

# the commit a git checkout's HEAD names, or nothing (no checkout, or a HEAD it cannot resolve)
@quarantine pin"julia/stdlib/LibGit2/src/repository.jl:60 head_oid" "a checkout's commit, read from its HEAD, as Julia's LibGit2 reads a repository's head commit; Julia differs: the HEAD file and its ref are read without a git process or libgit2, and a HEAD it cannot resolve gives nothing" Base.read function _head_commit(dir::String)::Union{String,Nothing}
    local git = joinpath(dir, ".git")
    isdir(git) || return nothing
    local head = strip(read(joinpath(git, "HEAD"), String))
    startswith(head, "ref: ") || return String(head)
    local ref = head[length("ref: ")+1:end]
    isfile(joinpath(git, ref)) && return String(strip(read(joinpath(git, ref), String)))
    local packed = joinpath(git, "packed-refs")
    isfile(packed) || return nothing
    for l in eachline(packed)
        local f = split(l)
        length(f) == 2 && f[2] == ref && return String(f[1])
    end
    return nothing
end

# the checkout of dart-lang/sdk at PIN, or nothing when there is none at the one path
@quarantine pin"julia/base/initdefs.jl:105 init_depot_path" "the oracle's checkout at one path under the home directory, as Julia's default depot lies under it; Julia differs: the checkout counts only at the commit PIN names, and nothing is given where there is none" Base.Filesystem.homedir function _pin_sdk()::Union{String,Nothing}
    local dir = joinpath(homedir(), ".cache", "wasmtarget", "dart-sdk")
    return _head_commit(dir) == PIN ? dir : nothing
end

# the pinned files' lines, read once while the package loads and emptied before its image is saved
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/file_content_cache.dart:23 FileContentCache" "the pinned files' lines, each file read once, as dart's analyzer caches each file's content; Julia differs: the cache is emptied after each check reads it, so the package's saved image holds none" Base.Dict const _PIN_LINES = Dict{String,Vector{String}}()

# a dart declaration that opens a body at column 0, and its name
@quarantine pin"pkg/_fe_analyzer_shared/lib/src/scanner/token.dart:109 Keyword" "dart's declaration keywords and modifiers, as dart's scanner knows each keyword; Julia differs: Julia parses no dart, so a declaration that opens a body at column 0 is read from the formatted source by a regex" Base.var"@r_str" const DART_DECL_RX = r"^(?:(?:abstract|sealed|base|final|interface|mixin)\s+)*(?:class|mixin|enum|typedef|extension(?:\s+type)?)\s+([A-Za-z_$][\w$]*)"

# the name of the declaration whose body holds line `i`: the nearest code line above it at column 0
# (dart's formatter puts every top-level declaration there and its members at column 2); "" for an
# unnamed `extension on T`, nothing for no declaration with a body
@quarantine pin"pkg/analyzer/lib/src/dart/ast/utilities.dart:23 NodeLocator" "the declaration whose body holds a line, as dart's NodeLocator finds the node enclosing an offset; Julia differs: Julia parses no dart, so the declaration is read from the formatter's columns, the nearest code line above it at column 0" Base.match function _enclosing(lines::Vector{String}, i::Int)::Union{String,Nothing}
    for j in i-1:-1:1
        local l = lines[j]
        (isempty(l) || l[1] in (' ', '}', '/', '@', '*', ')')) && continue
        occursin(r"^extension\s+on\b", l) && return ""
        local m = match(DART_DECL_RX, l)
        return m === nothing ? nothing : String(m[1])
    end
    return nothing
end

# why line `ln` does not declare `symbol`, or nothing when it does: `X` a top-level declaration at
# column 0 (a class, mixin, enum, typedef or extension named X, or a function or variable X), or X's
# unnamed constructor at column 2 of X's body; `X.m` a member at column 2 of X's body (a method,
# getter, setter, field, named constructor X.m or operator m); a bare `m` also a member of an unnamed
# extension, which has no name to anchor by
@quarantine pin"pkg/analyzer/lib/src/dart/resolver/comment_reference_resolver.dart:29 CommentReferenceResolver.resolve" "a dart symbol resolved by its form, a simple name as a top-level declaration and a qualified one as a member of its class, as dart's analyzer resolves a comment reference; Julia differs: the declaration is the one line of the pinned file the anchor names, read by the formatter's columns, and it returns why the line does not declare the symbol" Base.occursin function _declares(lines::Vector{String}, ln::Int, symbol::AbstractString)::Union{String,Nothing}
    ln <= length(lines) || return "line $ln is past the file's end ($(length(lines)) lines)"
    local l = lines[ln]
    local s = lstrip(l)
    local col = ncodeunits(l) - ncodeunits(s)
    (startswith(s, "//") || startswith(s, "/*") || startswith(s, "*")) && return "line $ln is a comment"
    local member(x, m) = occursin(Regex("(?<![\\w\$.])\\Q" * m * "\\E(?![\\w\$])\\s*(?:[(<=;,]|\$)"), s) ||
        occursin(Regex("\\b(?:get|set)\\s+\\Q" * m * "\\E(?![\\w\$])"), s) ||
        occursin(Regex("\\boperator\\s*\\Q" * m * "\\E\\s*\\("), s) ||
        (x !== nothing && occursin(Regex("(?<![\\w\$])\\Q" * x * "." * m * "\\E(?![\\w\$])"), s))
    # an export directive, which declares no name: anchored by the word `export` at its first line
    symbol == "export" && return col == 0 && startswith(s, "export '") ? nothing : "line $ln is no export directive"
    local parts = split(symbol, '.'; limit = 2)
    if length(parts) == 1
        local x = parts[1]
        if col == 0
            local d = match(DART_DECL_RX, s)
            d !== nothing && return d[1] == x ? nothing : "line $ln declares $(d[1]), not $x"
            return occursin(Regex("(?<![\\w\$])\\Q" * x * "\\E(?![\\w\$])\\s*(?:[(<=;,]|\$)"), s) ? nothing : "line $ln does not declare $x"
        end
        col == 2 || return "line $ln is at column $col, no declaration's"
        local enc = _enclosing(lines, ln)
        enc == x && occursin(Regex("^(?:external\\s+)?(?:const\\s+|factory\\s+)?\\Q" * x * "\\E\\s*\\("), s) && return nothing
        enc == "" && member(nothing, x) && return nothing
        return "line $ln does not declare $x (a top-level declaration sits at column 0)"
    end
    local x, m = parts
    col == 2 || return "line $ln is at column $col, not a member's 2"
    local enc = _enclosing(lines, ln)
    enc == x || return "line $ln is in the body of $(enc === nothing ? "no declaration" : enc == "" ? "an unnamed extension" : enc), not $x"
    return member(x, m) ? nothing : "line $ln does not declare $x.$m"
end

# the dart class `name`'s declaration line in `lines`, or 0
@quarantine pin"pkg/analyzer/lib/src/dart/element/element.dart:7371 LibraryElementImpl.getClass" "a class found by its name, as dart's analyzer finds a class element in a library; Julia differs: the class is found by its declaration at column 0 of the pinned file's text, its line or 0" Base.match function _class_line(lines::Vector{String}, name::AbstractString)::Int
    for (i, l) in enumerate(lines)
        local d = match(DART_DECL_RX, l)
        d !== nothing && d[1] == name && occursin(r"\bclass\b", l) && return i
    end
    return 0
end

# the classes a dart class declaration at line `ln` extends, implements or mixes in, read up to the
# body's `{`, type arguments dropped
@quarantine pin"pkg/_fe_analyzer_shared/lib/src/parser/parser_impl.dart:3128 Parser.parseClassHeaderOpt" "a class's supertypes, after extends, implements and with, as dart's parser reads a class header; Julia differs: the header is read from the pinned file's text up to its body's brace, type arguments dropped" Base.eachmatch function _dart_supers(lines::Vector{String}, ln::Int)::Vector{String}
    local head = ""
    for j in ln:min(length(lines), ln + 8)
        head *= " " * lines[j]
        occursin('{', lines[j]) && break
    end
    head = replace(head, r"<[^<>]*>" => "", r"<[^<>]*>" => "")
    local m = match(r"\b(?:extends|implements|with)\b(.*?)(?:\{|$)", head)
    m === nothing && return String[]
    return String[x.match for x in eachmatch(r"[A-Za-z_$][\w$]*", m[1]) if !(x.match in ("extends", "implements", "with"))]
end

# whether the dart class at line `ln` is reachable from a sealed class through its supertypes: a kind
# of a sealed sum, its subclasses then the sum's too; `find(name)` gives a class declared in another
# file as `(lines, line)`, or nothing
@quarantine pin"pkg/analyzer/lib/src/error/best_practices_verifier.dart:1057 BestPracticesVerifier._checkForInvalidSealedSuperclass" "whether a class reaches a sealed class through its supertypes, as dart's analyzer walks a class's supertypes for a sealed one; Julia differs: the supertypes are read from the pinned files' class headers, to a bounded depth, since WasmTarget compiles a closed world the pinned sdk holds" Base.occursin function _sealed_ancestor(lines::Vector{String}, ln::Int, find::Function, depth::Int = 0)::Bool
    depth > 16 && return false
    for sup in _dart_supers(lines, ln)
        local i = _class_line(lines, sup)
        local where_ = i == 0 ? find(sup) : (lines, i)
        where_ === nothing && continue
        local ls, k = where_
        occursin(r"^(?:(?:abstract|base|final|interface|mixin)\s+)*sealed\s+class\b", ls[k]) && return true
        _sealed_ancestor(ls, k, find, depth + 1) && return true
    end
    return false
end

# why a mirror's form disagrees with the dart declaration at line `ln`, or nothing: a dart `sealed`
# class is a `@closed` sum of its subclasses (its kinds closed by the type), never an open abstract
# type or a struct; a `@closed` sum mirrors a sealed class, or an abstract class that is a kind of a
# sealed sum (reachable from one through its supertypes), whose subclasses the closed world holds
# (A34S4; the lead's ruling (a), 2026-10-22); `find` as _sealed_ancestor's
@quarantine pin"pkg/analyzer/lib/src/generated/error_verifier.dart:7102 ErrorVerifier._checkForSealedSupertypeOutsideOfLibrary" "a mirror's form against its dart declaration, a sealed class closing its hierarchy as dart's analyzer enforces it; Julia differs: Julia spells a sealed hierarchy as a closed Union, never an abstract type or a struct, and a @closed sum mirrors a sealed class or an abstract kind of one" Base.occursin function _form_fault(lines::Vector{String}, ln::Int, def, find::Function = _ -> nothing)::Union{String,Nothing}
    ln <= length(lines) || return nothing
    local sealed = occursin(r"^(?:(?:abstract|base|final|interface|mixin)\s+)*sealed\s+class\b", lines[ln])
    local closed = _is_macro(def, Symbol("@closed"))
    local typedecl = Meta.isexpr(def, :struct) || Meta.isexpr(def, :abstract)
    sealed && typedecl && return "dart's line $ln declares a sealed class, whose mirror is a @closed sum of its subclasses, not an open type"
    if closed && !sealed
        local abstract_ = occursin(r"^(?:(?:base|interface|mixin)\s+)*abstract\s+(?:(?:base|interface|mixin)\s+)*class\b", lines[ln])
        abstract_ && _sealed_ancestor(lines, ln, find) && return nothing
        return "a @closed sum mirrors a dart sealed class or an abstract kind of one; line $ln declares neither"
    end
    return nothing
end

# why line `ln` of a femtolisp file (julia/src/julia-parser.scm) does not define `symbol`, or nothing where it does: a
# top-level definition at column 0, `(define symbol ...` or a procedure's `(define (symbol ...`
@quarantine pin"julia/src/julia-parser.scm:4 add-dots" "a femtolisp definition is a top-level form at column 0, (define name value) or (define (name args...) body), as the parser's own file writes add-dots and every table it reads" Base.startswith function _scm_declares(lines::Vector{String}, ln::Int, symbol::AbstractString)::Union{String,Nothing}
    ln <= length(lines) || return "line $ln is past the file's end ($(length(lines)) lines)"
    local l = lines[ln]
    startswith(l, "(define ") || return "line $ln is no top-level (define"
    local m = match(r"^\(define \(?([^\s()]+)", l)
    m === nothing && return "line $ln defines no name"
    return m[1] == symbol ? nothing : "line $ln defines $(m[1]), not $symbol"
end

# why an anchor does not resolve in the checkout `sdk` (the llvm-project, julia or utf8proc checkout for
# an anchor of that pin), or nothing when it does
@quarantine unpinned "why an anchor of a C-family or Julia pin does not resolve at its checkout: its unit in the pin table, its line declaring its symbol by the anchor's form; a reader of WasmTarget's own anchor format and pin tables, which no ecosystem defines" Base.readlines function _anchor_fault(sdk::String, anchor::String)::Union{String,Nothing}
    local a = parse_anchor(anchor)
    if a !== nothing && a.pin in (:llvm, :julia, :utf8proc)
        local file = joinpath(sdk, a.file)
        isfile(file) || return "the $(a.pin) pin has no $(a.file)"
        local clines = get!(() -> readlines(file), _PIN_LINES, file)
        endswith(a.file, ".scm") && return _scm_declares(clines, a.line, a.written)
        endswith(a.file, ".jl") || return _cpp_declares(clines, a.line, a.written)
        # a unit of Base or of Julia's compiler, in Julia: Julia's parser reads the expression that begins at the line,
        # and it declares the symbol when it is a definition whose name (_defines') is the symbol
        a.line <= length(clines) || return "line $(a.line) is past the file's end ($(length(clines)) lines)"
        # the parser skips blank and comment lines to the next expression; the line itself must begin it
        (isempty(strip(clines[a.line])) || startswith(lstrip(clines[a.line]), '#')) && return "line $(a.line) is blank or a comment"
        local def = first(Meta.parse(join(clines[a.line:end], "\n"), 1; raise = false))
        while Meta.isexpr(def, :macrocall) && def.args[1] in _TRANSPARENT_MACROS
            def = def.args[end]
        end
        (Meta.isexpr(def, (:function, :macro, :struct, :abstract, :primitive, :module)) ||
         (Meta.isexpr(def, :(=)) && _call(def.args[1]) !== nothing) || (Meta.isexpr(def, :const) && Meta.isexpr(def.args[1], :(=)))) ||
            return "line $(a.line) begins no Julia definition"
        local name = last(_defines(def, LineNumberNode(a.line)))
        return string(name) == a.written ? nothing : "line $(a.line) defines $name, not $(a.written)"
    end
    a === nothing && return "$(repr(anchor)) is no anchor"
    local path = joinpath(sdk, a.file)
    isfile(path) || return "the pin has no $(a.file)"
    local lines = get!(() -> readlines(path), _PIN_LINES, path)
    return _declares(lines, a.line, a.symbol)
end

"""
    check_anchors_resolve(mod, sdk) -> Int

The oracle's check: the anchor of every `@parity` definition of `mod` names a line that declares
its symbol in `sdk`, a checkout of dart-lang/sdk at `PIN`; throws a `ConstructionViolation` listing
each anchor that does not, with the reason.

precedent(dart: the analyzer resolves every identifier to its declaration or the program does not
compile; rust: rustdoc denies broken intra-doc links). Julia's differs: nothing resolves a name in
another language's source, so the macro reads the pinned dart line where the anchor is written and
the load checks every anchor, both where the pinned checkout exists.
"""
@quarantine pin"pkg/analyzer/lib/src/dart/resolver/comment_reference_resolver.dart:29 CommentReferenceResolver.resolve" "every anchor resolves at its pin, as dart's analyzer resolves each reference to its declaration; Julia differs: Julia resolves no name in dart's or LLVM's source, so every anchor is read against the pinned files when the package loads, and one that does not resolve refuses the load" Base.empty! function check_anchors_resolve(mod::Module, sdk::String, llvm::Union{String,Nothing} = _pin_llvm())::Int
    local out = String[]
    for e in REGISTRY
        e isa ParityEntry && _within(e.mod, mod) || continue
        local pin = something(parse_anchor(e.anchor), Anchor(:dart, "", "", 0, "", "")).pin
        local cdir = pin === :llvm ? llvm : pin === :julia ? _pin_julia() : nothing
        local f = pin === :dart ? _anchor_fault(sdk, e.anchor) :
            cdir === nothing ? _c_pin_missing(pin) : _anchor_fault(cdir, e.anchor)
        f === nothing || push!(out, "$(basename(string(e.file))):$(e.first) $(e.anchor): $f")
    end
    empty!(_PIN_LINES)
    isempty(out) || throw(ConstructionViolation("check_anchors_resolve", join(out, "; ")))
    return 0
end
# the oracle's assertion: run when the package loads where the pinned checkout exists
# (src/WasmTarget.jl), and required by the ratchet's L213, which a missing checkout fails
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the oracle's assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics (pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints); Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, runs it over WasmTarget's records and whatever pinned checkout or Julia form that check reads, and the load stops at the first check that fails, its ConstructionViolation listing that check's faults, where dart loops over the enabled rules on each file's AST and its reporter collects every rule's diagnostics and goes on" Base.Val function construction_check(::Val{:check_anchors_resolve})::Int
    local sdk = _pin_sdk()
    sdk === nothing && throw(ConstructionViolation("check_anchors_resolve",
        "no checkout of dart-lang/sdk at $PIN at ~/.cache/wasmtarget/dart-sdk: bash dev/fetch_dart_sdk.sh"))
    local debt = _quarantine_debt(joinpath(dirname(SRC), "dev", "quarantine_unpinned.txt"))
    local exempt = check_no_counterpart(@__MODULE__, SRC, sdk, joinpath(dirname(SRC), "dev", "quarantine_no_counterpart.txt"), debt)
    return check_anchors_resolve(@__MODULE__, sdk) + check_late_anchors(@__MODULE__, sdk) + check_precedent_kinds(@__MODULE__, SRC) +
           check_quarantine_pinned(@__MODULE__, SRC, sdk, vcat(debt, exempt))
end

# ---- each model anchor resolves in its model (dev/LEDGER.md D11, L213) ------------------------------------
# A src comment or docstring names the dev/formal model that checks it and the claims it relies on, written
# `formal(dev/formal/IdTable.tla) LookupAgrees, CountAgrees`: the model's file, then (after an optional colon) one
# or more of its definitions, capitalised TLA+ identifiers separated by ", ", prose after them. Each is read when
# the package loads (check_formal_anchors): the file exists and defines every name, so a model renamed or a claim
# moved or removed refuses the load at the anchor instead of leaving prose that names nothing; and one name is a
# claim a TLC cfg of the model checks, so an anchor naming only an action or a helper cites nothing TLC verified.

# the names a TLA+ module defines at its top level, its own and those of each module of `dir` it EXTENDS, read
# with its comments blanked: a definition `Name == ...`, `Name(args) == ...` or `Name[x \in S] == ...` begun at
# column 0; a module of the standard library (Naturals, Sequences, ...), not in `dir`, adds none
@quarantine pin"pkg/analyzer/lib/src/dart/element/scope.dart:476 LibraryFragmentScope.lookup" "a model's names are its own top-level definitions, then those of each module it extends, as dart's analyzer looks a name up in the library's own declarations, then in the scope of its imports (pkg/analyzer/lib/src/dart/element/scope.dart:476 LibraryFragmentScope.lookup); Julia differs: the library is a TLA+ module of dev/formal read as text, its declarations the definitions begun at column 0 once its comments, (* *) nested and \\* to the line's end, are blanked, its imports the modules EXTENDS names that dev/formal holds (an INSTANCE's names are prefixed, so it adds none), and a module extended twice is read once" Base.eachmatch function _tla_definitions(dir::String, model::String, seen::Set{String} = Set{String}())::Set{String}
    local names = Set{String}()
    local path = joinpath(dir, model * ".tla")
    (model in seen || !isfile(path)) && return names
    push!(seen, model)
    local text = read(path, String)
    # blank every comment and string, character for character, newlines kept, so a definition's column is its own
    local out = IOBuffer()
    local depth, i, n = 0, firstindex(text), lastindex(text)
    while i <= n
        local c = text[i]
        local d = i < n ? text[nextind(text, i)] : '\0'
        if depth == 0 && c == '"'
            # a string ends at its closing quote, or unclosed at its line's end, whose newline stays
            local j = nextind(text, i)
            while j <= n && text[j] != '"' && text[j] != '\n'
                j = text[j] == '\\' && j < n ? nextind(text, nextind(text, j)) : nextind(text, j)
            end
            local closed = j <= n && text[j] == '"'
            local last_ = closed ? j : prevind(text, min(j, ncodeunits(text) + 1))
            print(out, ' ' ^ length(text, i, last_))
            i = nextind(text, last_)
        elseif c == '(' && d == '*'
            depth += 1; print(out, "  "); i = nextind(text, nextind(text, i))
        elseif depth > 0 && c == '*' && d == ')'
            depth -= 1; print(out, "  "); i = nextind(text, nextind(text, i))
        elseif depth == 0 && c == '\\' && d == '*'
            while i <= n && text[i] != '\n'
                print(out, ' '); i = nextind(text, i)
            end
        else
            print(out, depth > 0 && c != '\n' ? ' ' : c); i = nextind(text, i)
        end
    end
    local code = String(take!(out))
    for m in eachmatch(r"^([A-Za-z_][A-Za-z0-9_]*)[ \t]*(?:\([^()\n]*\)|\[[^\[\]\n]*\])?[ \t]*==(?!=)"m, code)
        push!(names, String(m.captures[1]))
    end
    for m in eachmatch(r"^EXTENDS\s+(\w+(?:\s*,\s*\w+)*)"m, code), ext in split(m.captures[1], r"\s*,\s*")
        union!(names, _tla_definitions(dir, String(strip(ext)), seen))
    end
    return names
end

# TLC's cfg keywords, each beginning a section of the names after it (TLC's own list; a constant may be named in
# capitals, so a section begins only at one of these)
@quarantine pin"precedent(dart: pkg/status_file/lib/status_file.dart:16 _sectionPattern)" "a TLC cfg's section begins at one of TLC's keywords, as a dart status file's section begins at the header its one pattern matches (precedent(dart: pkg/status_file/lib/status_file.dart:16 _sectionPattern)); Julia differs: the header is a word of TLC's list at a line's start, where dart's is a bracketed condition" Core.String const TLC_CFG_KEYWORDS::Tuple{Vararg{String}} = ("SPECIFICATION", "INIT", "NEXT", "CONSTANT", "CONSTANTS", "INVARIANT", "INVARIANTS", "PROPERTY",
    "PROPERTIES", "CHECK_DEADLOCK", "SYMMETRY", "VIEW", "CONSTRAINT", "CONSTRAINTS", "ACTION_CONSTRAINT",
    "ACTION_CONSTRAINTS", "ALIAS", "POSTCONDITION")

# the names a TLC cfg's sections `keys` list, its `\*` comments dropped to the line's end: a section begins at a
# keyword of TLC_CFG_KEYWORDS, its names after it on that line and on each line up to the next keyword; by
# default the claims TLC checks, its INVARIANT(S) and PROPERTY(IES). The one reader of a cfg's sections: the
# ratchet's L227 (test/parity_ratchet.jl cfg_claims, cfg_section_names) reads them through it
@quarantine pin"precedent(dart: pkg/status_file/lib/status_file.dart:45 StatusFile)" "a TLC cfg is read line by line, its comment dropped, each line a section's header or an entry of the section open above it, as dart's StatusFile.read reads a status file (precedent(dart: pkg/status_file/lib/status_file.dart:45 StatusFile)); Julia differs: a comment is TLC's \\* to the line's end, a header a keyword of TLC_CFG_KEYWORDS and the names on its line, an entry a line of names, and only the sections asked for are collected, where dart's reader keeps every section" Base.split function tlc_cfg_names(text::AbstractString, keys = ("INVARIANT", "INVARIANTS", "PROPERTY", "PROPERTIES"))::Set{String}
    local out = Set{String}()
    local section = false
    for raw in split(text, '\n')
        local l = strip(replace(raw, r"\\\*.*$" => ""))
        isempty(l) && continue
        local w = split(l)
        if w[1] in TLC_CFG_KEYWORDS
            section = w[1] in keys
            section && foreach(x -> push!(out, x), w[2:end])
        elseif section
            foreach(x -> push!(out, x), w)
        end
    end
    return out
end

# the claims TLC checks of each model of `dir`, by name: a cfg `MC*.cfg` of `dir` (the instances
# dev/formal/run_tlc.sh's `cfgs=(MC*.cfg)` lists) checks the module run_tlc.sh pairs it with, and every module of
# `dir` that one EXTENDS (_tla_definitions' reading), the names of its INVARIANT(S) and PROPERTY(IES)
# (tlc_cfg_names), a Broken cfg's among them. The pairing mirrors run_tlc.sh's, which a load cannot run (it
# fetches and compiles TLC first): `MC<X>.cfg` checks `MC<X>.tla`; `MC<X>Broken.cfg` checks `MC<X>.tla` when that
# module exists, else the MC module whose name is the longest prefix of `MC<X>`; a cfg with no module checks none
@quarantine pin"precedent(dart: pkg/test_runner/lib/src/expectation_set.dart:21 ExpectationSet)" "a model's checked claims are the union of the claims of every cfg whose instance is that model or extends it, as dart's test runner unions the expectations of every status entry whose path matches a test, a directory's entry covering each file under it (precedent(dart: pkg/test_runner/lib/src/expectation_set.dart:21 ExpectationSet)); Julia differs: an entry is a TLC cfg paired with its instance module by dev/formal/run_tlc.sh's rule (its own MC module, a Broken cfg's the longest MC module prefixing its name), and the paths it covers are the modules that instance extends" Base.readdir function _tla_checked_claims(dir::String)::Dict{String,Set{String}}
    local out = Dict{String,Set{String}}()
    isdir(dir) || return out
    local files = readdir(dir)
    local mods = [f[1:end-4] for f in files if startswith(f, "MC") && endswith(f, ".tla")]
    local covers = Dict{String,Set{String}}()
    for f in files
        (startswith(f, "MC") && endswith(f, ".cfg")) || continue
        local name = f[1:end-4]
        local inst = name
        if endswith(name, "Broken")
            inst = name[1:end-6]
            if !(inst in mods)
                local pre = filter(m -> startswith(inst, m), mods)
                inst = isempty(pre) ? "" : pre[argmax(length.(pre))]
            end
        end
        inst in mods || continue
        local claims = tlc_cfg_names(read(joinpath(dir, f), String))
        local within = get!(covers, inst) do
            local seen = Set{String}()
            _tla_definitions(dir, inst, seen)
            seen
        end
        for m in within
            union!(get!(Set{String}, out, m), claims)
        end
    end
    return out
end

"""
    check_formal_anchors(src) -> Int

D11's check inside L213: every model anchor in a file under `src` (a comment, a docstring or any other text of it)
reads `formal(dev/formal/IdTable.tla) LookupAgrees`: the word `formal`, the model's path under the repository at
`dirname(src)` in parentheses, an optional colon, a space and one or more names separated by ", ", each a
capitalised TLA+ identifier ended by neither a word character nor an apostrophe, the prose after them free. The
model's file exists and each name is a top-level definition of it or of a module it extends (_tla_definitions);
and at least one name is a claim TLC checks of the model, an INVARIANT or a PROPERTY a cfg of it lists, a Broken
cfg's included (_tla_checked_claims): an anchor may name the action its definition implements, but never that
alone, or it cites a model whose checked guarantees say nothing about the code. An occurrence of the word with a
parenthesis that does not read so (a model with no name, a path elsewhere, prose in place of the names) refuses
as well. Throws a `ConstructionViolation` listing each, at its file and line.

precedent(dart: the analyzer resolves every reference in a doc comment to its declaration; rust: rustdoc denies
broken intra-doc links). Julia's differs: the reference names a definition of a TLA+ model, which no Julia tool
reads, so the load reads the model's text.
"""
@quarantine pin"pkg/analyzer/lib/src/dart/resolver/comment_reference_resolver.dart:29 CommentReferenceResolver.resolve" "every model anchor of src resolves in the model it names, as dart's analyzer resolves each reference written in a doc comment to its declaration (pkg/analyzer/lib/src/dart/resolver/comment_reference_resolver.dart:29 CommentReferenceResolver.resolve); Julia differs: the reference is a file of dev/formal and the claims it defines, read from the model's text (_tla_definitions), not of the same program, at least one of them a claim a TLC cfg of the model checks (_tla_checked_claims), and one that does not resolve refuses the load where dart reports nothing" Base.eachmatch function check_formal_anchors(src::String)::Int
    local root = dirname(rstrip(src, ['/', '\\']))
    local dir = joinpath(root, "dev", "formal")
    local defs = Dict{String,Set{String}}()
    local checked = _tla_checked_claims(dir)
    local out = String[]
    for (d, _, files) in walkdir(src), f in sort(files)
        endswith(f, ".jl") || continue
        local file = joinpath(d, f)
        for (ln, line) in enumerate(eachline(file)), at in eachmatch(r"\bformal\(", line)
            local rest = SubString(line, at.offset)
            local here = "$(replace(relpath(file, root), '\\' => '/')):$ln"
            local m = match(r"^formal\(dev/formal/([A-Za-z][A-Za-z0-9_]*)\.tla\):? ([A-Z][A-Za-z0-9_]*(?:, [A-Z][A-Za-z0-9_]*)*)(?![\w'])", rest)
            if m === nothing
                push!(out, "$here $(repr(first(rest, 60))): no model anchor, the word formal, the model's path dev/formal/<Model>.tla in parentheses, then the claims it defines, `<Claim>[, <Claim>]...`")
                continue
            end
            local model = String(m.captures[1])
            if !isfile(joinpath(dir, model * ".tla"))
                push!(out, "$here dev/formal/$model.tla: dev/formal holds no $model.tla")
                continue
            end
            local has = get!(() -> _tla_definitions(dir, model), defs, model)
            local names = split(m.captures[2], ", ")
            for name in names
                name in has || push!(out, "$here dev/formal/$model.tla $name: $model.tla defines no $name at its top level, nor does a module it extends")
            end
            local cover = get(checked, model, Set{String}())
            any(in(cover), names) || push!(out, "$here dev/formal/$model.tla $(join(names, ", ")): names no claim a cfg of $model checks, " *
                "no INVARIANT or PROPERTY of a dev/formal/MC*.cfg whose instance is $model or extends it" *
                (isempty(cover) ? " (no cfg checks $model)" : " ($(join(sort!(collect(cover)), ", ")))"))
        end
    end
    isempty(out) || throw(ConstructionViolation("check_formal_anchors", join(out, "; ")))
    return 0
end

# the model anchors' assertion (C8, K8.1): run at every load, the models being files of this repository, not of a
# pinned checkout, so no pin gates it; the ratchet's ConstructionLock(:check_formal_anchors) calls the same method.
# precedent(rust: kani's #[kani::proof_for_contract(f)], the harness naming the function the compiler resolves;
# dart: the analyzer resolves every reference in a doc comment to its declaration). Julia differs: no attribute
# names a model, so the docstring's anchor is read at load, as the @parity anchors are (L213)
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the model anchors' assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics (pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints); Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, runs it over WasmTarget's records and whatever pinned checkout or Julia form that check reads, and the load stops at the first check that fails, its ConstructionViolation listing that check's faults, where dart loops over the enabled rules on each file's AST and its reporter collects every rule's diagnostics and goes on" Base.include_dependency function construction_check(::Val{:check_formal_anchors})::Int
    local root = dirname(rstrip(SRC, ['/', '\\']))
    local dir = joinpath(root, "dev", "formal")
    if isdir(dir)
        include_dependency(dir; track_content = true)
        for f in readdir(dir)
            (endswith(f, ".tla") || (startswith(f, "MC") && endswith(f, ".cfg"))) &&
                include_dependency(joinpath(dir, f); track_content = true)
        end
    end
    return check_formal_anchors(SRC)
end

# ---- each @quarantine ports a pinned source (dev/LEDGER.md D45, L213) --------------------------------
# A src/julia definition ports what Julia forces from a pinned near 1:1 match, never a bespoke build:
# its @quarantine reason carries a pinned anchor that resolves at its pin (a dart file of the sdk, an
# LLVM unit, a unit of JULIA_FILES or a runtime file) or a `precedent(<ecosystem>: <file>:<line> <symbol>)`
# that resolves the same way in its ecosystem's pinned checkout.
# The definitions that do not yet are an exact debt list, dev/quarantine_unpinned.txt, one line per
# definition, `<its file under src> <its names>` (`<its file> <its signature>` where its name has
# several methods in the file): a definition unpinned and unlisted refuses the load,
# and so does a line naming a definition now pinned or gone; the ratchet's L227 refuses a change that
# adds a line, so the list only shrinks (D20).

# the anchors a reason cites, each form of the pins', a C-family or Julia path read as ANCHOR_RX reads it: a component may
# hold a hyphen, as Julia's own sources do (julia/src/gc-stock.c, julia/src/llvm-late-gc-lowering.cpp)
@quarantine pin"precedent(dart: pkg/dap_adapters/lib/src/utils.dart:73 _stackFrameLocationPattern)" "an anchor in a reason's prose is found by its pins' forms with one unanchored regex, as dart's debug adapter finds a stack frame's location inside a line of output with one (precedent(dart: pkg/dap_adapters/lib/src/utils.dart:73 _stackFrameLocationPattern)); Julia differs: every anchor of the prose is read (eachmatch), where :73's pattern is read by firstMatch, and each ends in the declared symbol where :73's ends in a column" Base.var"@r_str" const REASON_ANCHOR_RX = r"((?:dart2wasm|wasm_builder)/lib/[\w/]+\.dart:[1-9]\d* [A-Za-z_$][\w$]*(?:\.(?:[\w$]+|\[\]=?|[-+*/%<>=~&|^]+))?|sdk/lib/[\w/]+\.dart:[1-9]\d* [A-Za-z_$][\w$]*(?:\.(?:[\w$]+|\[\]=?|[-+*/%<>=~&|^]+))?|(?:llvm|julia|compiler-rt|utf8proc)/[\w/-]+\.(?:cpp|c|h|inc|jl):[1-9]\d* [A-Za-z_]\w*!?(?:::[A-Za-z_]\w*)?|julia/src/[\w/-]+\.scm:[1-9]\d* [A-Za-z_][\w<>-]*\??)"
@quarantine pin"precedent(dart: pkg/dap_adapters/lib/src/utils.dart:73 _stackFrameLocationPattern)" "a citation of a dart checkout file found in prose by its path, line and symbol, read with one unanchored regex, as dart's debug adapter finds a location in a line of output; Julia differs: every citation of the prose is read, and each ends in the declared symbol where the pattern ends in a column" Base.var"@r_str" const REASON_PATH_RX = r"((?:pkg|sdk)/[\w/.-]+\.dart):([1-9]\d*)(?: ([A-Za-z_$][\w$]*(?:\.(?:[A-Za-z_$][\w$]*|\[\]=?|[-+*/%<>=~&|^]+))?))?"
@quarantine pin"precedent(dart: pkg/dap_adapters/lib/src/utils.dart:73 _stackFrameLocationPattern)" "a precedent found in prose by its ecosystem, file, line and symbol, read with one unanchored regex, as dart's debug adapter finds a location in a line of output; Julia differs: every precedent of the prose is read, and each ends in the declared symbol where the pattern ends in a column" Base.var"@r_str" const REASON_PRECEDENT_RX = r"precedent\(([\w+#.-]+): ([^\s():]+):([1-9]\d*)(?: ([A-Za-z_$][\w$]*!?(?:(?:\.|::)[A-Za-z_$][\w$]*)?))?"

# why a quarantine's reason pins no source, or nothing when it does: its precedents, each resolving at
# its ecosystem's pinned checkout, or an anchor that resolves at its pin's checkout (an anchor whose
# checkout is missing does not); `cpin` gives the LLVM, Julia and utf8proc checkouts
@quarantine unpinned "why a quarantine's reason pins no source: each citation its prose writes in WasmTarget's own forms (an anchor, a precedent, a dart path) resolved at its pin; a reader of WasmTarget's own citation formats, which no ecosystem defines" Base.eachmatch function _reason_unpinned(reason::AbstractString, sdk::Union{String,Nothing}, cpin::Function = _c_pin_checkout)::Union{String,Nothing}
    # every precedent resolves, or the reason pins nothing: an invented one never rides beside a real one.
    # A precedent resolves when its ecosystem has a pinned checkout (dart's at PIN, `sdk`; LLVM's, Julia's
    # and utf8proc's, `cpin(pin)`), its file lies under that checkout (a Julia file a unit of JULIA_FILES), and
    # its line declares its symbol as an anchor's does; any other ecosystem has no pin table
    local precedent_fault(m) = begin
        local eco, path, ln, sym = m.captures
        sym === nothing && return "it names no symbol for its line to declare"
        local anchor, pin = if eco == "dart"
            startswith(path, "pkg/") || startswith(path, "sdk/") || return "a dart precedent's file lies under the checkout's pkg/ or sdk/, not $path"
            (startswith(path, "pkg/") ? path[length("pkg/")+1:end] : path) * ":$ln $sym", :dart
        elseif eco == "llvm"
            startswith(path, "llvm/") || return "an LLVM precedent's file lies under llvm-project's llvm/, not $path"
            "$path:$ln $sym", :llvm
        elseif eco == "julia"
            "julia/$path:$ln $sym", :julia
        elseif eco == "utf8proc"
            "utf8proc/$path:$ln $sym", :utf8proc
        else
            return "no pin table holds the ecosystem $eco (dart, llvm, julia and utf8proc have pinned checkouts)"
        end
        local a = parse_anchor(anchor)
        a === nothing && return "$path:$ln $sym reads as no declaration of the $eco pin"
        a.pin === :julia && !(a.unit in JULIA_FILES) && return "$path is no unit of the Julia pin table JULIA_FILES"
        local dir = pin === :dart ? sdk : cpin(pin)
        dir === nothing && return pin === :dart ? "no dart-lang/sdk checkout" : _c_pin_missing(pin)
        return _anchor_fault(dir, anchor)
    end
    local cited = false
    for m in eachmatch(REASON_PRECEDENT_RX, reason)
        local f = precedent_fault(m)
        f === nothing || return "$(m.match)) does not resolve: $f"
        cited = true
    end
    # every anchor and path citation resolves too (A68S1): a second citation off by a line never rides
    # beside a first that resolves
    for m in eachmatch(REASON_ANCHOR_RX, reason)
        local a = parse_anchor(m.captures[1])
        a === nothing && return "$(m.captures[1]) reads as no anchor"
        local dir = a.pin === :dart ? sdk : cpin(a.pin)
        dir === nothing && return "$(m.captures[1]): " * (a.pin === :dart ? "no dart-lang/sdk checkout" : _c_pin_missing(a.pin))
        local f = _anchor_fault(dir, String(m.captures[1]))
        f === nothing || return "$(m.captures[1]) does not resolve: $f"
        cited = true
    end
    # a file of the dart checkout cited by its path (pkg/front_end/..., sdk/lib/...): the citation names a
    # symbol, and its line declares it as an anchor's does (_declares), never a line that merely holds it
    for m in eachmatch(REASON_PATH_RX, reason)
        local sym = m.captures[3]
        sym === nothing && return "$(m.captures[1]):$(m.captures[2]) names no symbol for its line to declare"
        sdk === nothing && return "$(m.captures[1]): no dart-lang/sdk checkout"
        local path = joinpath(sdk, m.captures[1])
        isfile(path) || return "the dart pin has no $(m.captures[1])"
        local f = _declares(get!(() -> readlines(path), _PIN_LINES, path), parse(Int, m.captures[2]), sym)
        f === nothing || return "$(m.captures[1]):$(m.captures[2]) $sym does not resolve: $f"
        cited = true
    end
    return cited ? nothing : "no pinned anchor and no precedent(<ecosystem>: <file>:<line> <symbol>)"
end

# a quarantined definition's key in the debt list: its file under `src` and its names, or, for a method
# of a function it does not bind (an extension of Base's), the API it names in brackets; where its file
# quarantines more than one method of that name (`count` of each such key), its file and its signature
# as written, its identity less the module and the form's head, so pinning one method never covers
# another of its name
@quarantine pin"julia/src/gf.c:3017 jl_method_table_insert" "a definition's key is its file and names, and a method is identified by its signature where its name has several, as Julia keys a method in its table by its signature (julia/src/gf.c:3017 jl_method_table_insert), as _identity does; Julia differs: the key is a line of a text list, its file beside the signature" Base.relpath function _quarantine_key(e, src::String, count::Union{Dict{String,Int},Nothing} = nothing)::String
    local file = replace(relpath(string(e.file), src), '\\' => '/')
    local n = file * " " * (isempty(e.names) ? "[" * e.api * "]" : join(string.(e.names), ","))
    count !== nothing && get(count, n, 0) > 1 || return n
    # the identity is `<module> <head> <signature>` for a method, `<module> <form> <names>` otherwise
    local form = split(chopprefix(e.identity, join(fullname(e.mod), ".") * " "), ' '; limit = 2)
    form[1] in ("function", "=", "macro") && occursin('(', form[2]) || return n
    return file * " " * form[2]
end

# the debt list's lines: one key each, comments and blank lines aside
@quarantine unpinned "the debt list is a text file beside the check, read when the package loads" Base.readlines function _quarantine_debt(path::String)::Vector{String}
    isfile(path) || return String[]
    return String[strip(l) for l in readlines(path) if !isempty(strip(l)) && !startswith(strip(l), "#")]
end

"""
    check_quarantine_pinned(mod, src, sdk, debt) -> Int

D45's check inside L213: every `@quarantine` definition of `mod` (its file under `src`) carries in its
reason a pinned anchor that resolves, or a `precedent(<ecosystem>: <file>:<line> <symbol>)` that resolves
in its ecosystem's pinned checkout, unless the debt list
`debt` names it; a debt line naming a definition now pinned or gone refuses too, so the list only
shrinks. Throws a `ConstructionViolation` listing each.

precedent(rust: unsafe with clippy's undocumented_unsafe_blocks, every block's SAFETY comment).
Julia's differs: no keyword marks Julia-only code, so the reason is read where the load checks it.
"""
@quarantine pin"pkg/analyzer/lib/src/dart/resolver/comment_reference_resolver.dart:29 CommentReferenceResolver.resolve" "every reason's citation resolves at its pin, as dart's analyzer resolves each reference written in a doc comment's prose to its declaration (pkg/analyzer/lib/src/dart/resolver/comment_reference_resolver.dart:29 CommentReferenceResolver.resolve); Julia differs: a citation names a declaration of a pinned checkout, not of the same program, and one that does not resolve refuses the load unless the debt list or the no-counterpart list names its definition, where dart reports nothing for an unresolved reference" Base.empty! function check_quarantine_pinned(mod::Module, src::String, sdk::Union{String,Nothing}, debt::Vector{String})::Int
    local unpinned = Dict{String,Int}()
    local why = Dict{String,String}()
    local entries = [e for e in REGISTRY if e isa QuarantineEntry && _within(e.mod, mod) && _inside(string(e.file), src)]
    local count = Dict{String,Int}()
    foreach(e -> (k = _quarantine_key(e, src); count[k] = get(count, k, 0) + 1), entries)
    for e in entries
        # a pin"…" holds exactly one citation, resolving at its pin; `unpinned` pins nothing; the old form's
        # citations are read from its necessity's prose (1.K)
        # (a citation two forms read, a precedent's path or a dart path holding an anchor, is one: overlapping
        # matches are counted once)
        local spans = sort!([(m.offset, m.offset + ncodeunits(m.match) - 1) for rx in (REASON_PRECEDENT_RX, REASON_ANCHOR_RX, REASON_PATH_RX)
                             for m in eachmatch(rx, e.pin)])
        local ncite, reach = 0, 0
        for (a, b) in spans
            a > reach && (ncite += 1)
            reach = max(reach, b)
        end
        local w = e.pin == "unpinned" ? "it is declared unpinned" :
            isempty(e.pin) ? _reason_unpinned(e.necessity, sdk) :
            ncite == 1 ? _reason_unpinned(e.pin, sdk) : "its pin\"$(e.pin)\" holds no single citation"
        w === nothing && continue
        local k = _quarantine_key(e, src, count)
        unpinned[k] = get(unpinned, k, 0) + 1
        why[k] = w
    end
    local listed = Dict{String,Int}()
    foreach(k -> listed[k] = get(listed, k, 0) + 1, debt)
    local out = String[]
    for (k, n) in unpinned
        n > get(listed, k, 0) && push!(out, "$k: its @quarantine pins no source ($(why[k])), and dev/quarantine_unpinned.txt does not list it")
    end
    for (k, n) in listed
        n > get(unpinned, k, 0) && push!(out, "dev/quarantine_unpinned.txt lists $k, which is now pinned or gone: delete the line")
    end
    empty!(_PIN_LINES)
    isempty(out) || throw(ConstructionViolation("check_quarantine_pinned", join(sort!(out), "; ")))
    return 0
end

# ---- the definitions no ecosystem has a counterpart for (A90E1, dev/LEDGER.md D20) -----------------------
# Its criterion, the lead's (A92E1): "lock machinery that reads only WasmTarget's own record formats (anchors,
# the debt list, this list), for which no ecosystem defines a counterpart", with _jl_rel, WasmTarget's own map
# from a pinned file to its port; a near-miss pin is no port. They are an exact allowlist, dev/quarantine_no_counterpart.txt, one line per
# definition, `<its debt-list key> — <why no counterpart exists>`: a line with no reason, a line naming no
# quarantined definition, one naming a definition whose reason pins a source (it has a counterpart, so it
# is pinned, never listed), a line written twice, and a key also on the debt list each refuse the load;
# the ratchet's L227 keeps the list shrink-only once it exists (the lead's ruling on A90E1).

# the keys the exemption list at `path` admits, one per definition, or a refusal listing each line that fails;
# its lines `<key> — <reason>` (the reason "" where a line gives none), comments and blank lines aside
@quarantine pin"pkg/analyzer/lib/src/dart/resolver/comment_reference_resolver.dart:164 CommentReferenceResolver._resolveSimpleIdentifier" "a listed definition is admitted only where its reason's citations resolve to nothing, as dart's analyzer resolves a doc comment's identifier and gives null where it resolves to no element (pkg/analyzer/lib/src/dart/resolver/comment_reference_resolver.dart:164 CommentReferenceResolver._resolveSimpleIdentifier); Julia differs: it reads WasmTarget's own list of such definitions, each line with its reason, and a listed definition whose reason resolves at its pin, a line naming none, written twice or also on the debt list refuses the load, where dart records the null and goes on" Base.readlines function check_no_counterpart(mod::Module, src::String, sdk::Union{String,Nothing}, path::String, debt::Vector{String})::Vector{String}
    local lines = Tuple{String,String}[]
    for l in (isfile(path) ? readlines(path) : String[])
        local t = strip(l)
        (isempty(t) || startswith(t, "#")) && continue
        local kr = split(t, " — "; limit = 2)
        push!(lines, (String(strip(kr[1])), length(kr) == 2 ? String(strip(kr[2])) : ""))
    end
    local entries = [e for e in REGISTRY if e isa QuarantineEntry && _within(e.mod, mod) && _inside(string(e.file), src)]
    local count = Dict{String,Int}()
    foreach(e -> (k = _quarantine_key(e, src); count[k] = get(count, k, 0) + 1), entries)
    local bykey = Dict{String,Vector{QuarantineEntry}}()
    foreach(e -> push!(get!(bykey, _quarantine_key(e, src, count), QuarantineEntry[]), e), entries)
    local out, admitted, seen = String[], String[], Set{String}()
    local list = "dev/quarantine_no_counterpart.txt"
    for (k, why) in lines
        k in seen && (push!(out, "$list lists $k twice"); continue)
        push!(seen, k)
        isempty(why) && (push!(out, "$list lists $k with no reason: `$k — <why no counterpart exists>`"); continue)
        k in debt && (push!(out, "$list lists $k, which dev/quarantine_unpinned.txt lists too: one list names a definition"); continue)
        local es = get(bykey, k, QuarantineEntry[])
        isempty(es) && (push!(out, "$list lists $k, which names no quarantined definition: delete the line"); continue)
        any(e -> e.pin != "unpinned" && _reason_unpinned(isempty(e.pin) ? e.necessity : e.pin, sdk) === nothing, es) &&
            (push!(out, "$list lists $k, whose reason pins a source: a definition with a counterpart is pinned, never listed; delete the line"); continue)
        append!(admitted, fill(k, length(es)))
    end
    empty!(_PIN_LINES)
    isempty(out) || throw(ConstructionViolation("check_no_counterpart", join(sort!(out), "; ")))
    return admitted
end

# each quarantined definition whose every citation is a Julia definition (a precedent or an anchor in a unit of
# Base or the compiler) of the other kind, a function citing only types or a type citing only functions: its
# counterpart is a near miss, a record cited for its parser (A90E1); a reason that cites one definition of
# its own kind, or a source whose kind is not read here (a dart, LLVM or C citation), cites a counterpart
# beside the records it names. Refused, listing each. A wider read was measured and rejected (A92S1): reading
# the kinds of dart, LLVM and C citations, and of constants and modules, refused 13 plausible ports at load
# (a table taken from the getter that returns it, a record of what a generator builds, a library entered at
# main), so kind alone cannot tell a near miss from a port where Julia differs; a pin's fit beyond
# function versus type is the audit's to read
@quarantine pin"pkg/analyzer/lib/src/dart/resolver/comment_reference_resolver.dart:204 CommentReferenceResolver._resolveSimpleIdentifierReference" "a citation names a definition of the kind its reference requires, as dart's analyzer requires a doc comment's `new X` to name a class whose constructor it resolves (pkg/analyzer/lib/src/dart/resolver/comment_reference_resolver.dart:204 CommentReferenceResolver._resolveSimpleIdentifierReference); Julia differs: a function whose every citation is a type, or a type whose every citation is a function, refuses the load, read from Julia's units by Julia's parser, where dart leaves a reference of the wrong kind unreported (its TODO)" Base.Meta.parse function check_precedent_kinds(mod::Module, src::String, cpin::Function = _c_pin_checkout)::Int
    local jl = cpin(:julia)
    jl === nothing && return 0
    local out = String[]
    for e in REGISTRY
        e isa QuarantineEntry && _within(e.mod, mod) && _inside(string(e.file), src) || continue
        local form = split(chopprefix(e.identity, join(fullname(e.mod), ".") * " "), ' '; limit = 2)
        local kind = form[1] in ("function", "macro") || (form[1] == "=" && occursin('(', form[2])) ? :function :
                     form[1] in ("struct", "abstract", "primitive") ? :type : nothing
        kind === nothing && continue
        # a citation whose kind is not read here (another ecosystem's, a C unit's, a dart path) may be the counterpart
        local cited = isempty(e.pin) ? e.necessity : e.pin     # a pin's one citation, or the old form's prose
        local unread = any(m -> m.captures[1] != "julia", eachmatch(REASON_PRECEDENT_RX, cited)) ||
                       !isempty(collect(eachmatch(REASON_PATH_RX, cited)))
        local cites = String[]
        for m in eachmatch(REASON_PRECEDENT_RX, cited)
            m.captures[1] == "julia" && m.captures[4] !== nothing && push!(cites, "$(m.captures[2]):$(m.captures[3])")
        end
        for m in eachmatch(REASON_ANCHOR_RX, cited)
            local a = parse_anchor(m.captures[1])
            a !== nothing && a.pin === :julia && endswith(a.file, ".jl") ? push!(cites, "$(a.file):$(a.line)") : (unread = true)
        end
        (unread || isempty(cites)) && continue
        local others = String[]
        local own = false
        for c in cites
            local path, ln = rsplit(c, ':'; limit = 2)
            local file = joinpath(jl, path)
            local lines = isfile(file) ? get!(() -> readlines(file), _PIN_LINES, file) : String[]
            local n = parse(Int, ln)
            n <= length(lines) || (own = true; break)      # unread here; check_quarantine_pinned refuses it
            local def = first(Meta.parse(join(lines[n:end], "\n"), 1; raise = false))
            while Meta.isexpr(def, :macrocall) && def.args[1] in _TRANSPARENT_MACROS
                def = def.args[end]
            end
            local ck = Meta.isexpr(def, (:function, :macro)) || (Meta.isexpr(def, :(=)) && _call(def.args[1]) !== nothing) ? :function :
                       Meta.isexpr(def, (:struct, :abstract, :primitive)) ? :type : nothing
            ck === nothing || ck === kind ? (own = true; break) : push!(others, "julia/$c, a $ck")
        end
        own || push!(out, "$(basename(string(e.file))):$(e.first) $(join(e.names, ",")): a $kind whose every citation is of the other kind ($(join(others, "; "))); a counterpart is a definition of its own kind, never a near miss (a record cited for its parser)")
    end
    empty!(_PIN_LINES)
    isempty(out) || throw(ConstructionViolation("check_precedent_kinds", join(sort!(out), " | ")))
    return 0
end

# how many inner constructors a struct's body defines: the function definitions in it named for the
# struct
@quarantine pin"julia/src/julia-syntax.scm:768 default-inner-ctor-body" "the inner constructors a struct's body defines, counted because Julia's lowering gives a struct with none its default inner constructor; Julia differs: a port must not lean on the default, so the definitions named for the struct are counted from its parsed body" Base.Meta.isexpr function _inner_constructors(def::Expr, name::Symbol)::Int
    local n = 0
    for st in def.args[3].args
        Meta.isexpr(st, :macrocall) && st.args[1] == GlobalRef(Core, Symbol("@doc")) && (st = st.args[end])
        (Meta.isexpr(st, :function) || Meta.isexpr(st, :(=))) || continue
        local c = _call(st.args[1])
        c === nothing && continue
        local f = c.args[1]
        local g = Meta.isexpr(f, :curly) ? f.args[1] : f
        g === name && (n += 1)
    end
    return n
end

# the rejection-only kind of each @parity anchor of `entries` (each with `anchor`, `ported` and `methods`),
# by which dev/src_progress.sh tells a port with a body from one that only rejects (A55S13, A64E2).
# Julia's inference answers whether a method returns: its own signature inferred unoptimized (the
# compiler's typeinf_frame), a return type of Union{} is no path returning, a call to a helper that only
# rejects among them; a return type of Nothing whose typed code calls nothing for an effect alone is a
# guard that rejects and otherwise does nothing (A72S1). Its kind is a gap (Unported, Unquarantined)
# where a reject! in its typed code takes one, Internal where one takes Internal and no path returns (or
# none shows and no path returns), Guard where one takes Internal and the method returns nothing past its
# guards (the guard rule, not inference's Union{}: A91S1), and a check's rejections alone a body; every
# other anchor is :body. dev/skeleton.jl's
# dart_kinds then reads each Internal one against dart's member (DartThrow, DartAbstract), the one dart
# reader (A74S1)
@quarantine pin"precedent(julia: Compiler/src/typeinfer.jl:1115 typeinf_frame)" "Julia's inference answers whether a method returns, a return type of Union{} none, precedent(julia: Compiler/src/typeinfer.jl:1115 typeinf_frame)" Core.Compiler.typeinf_frame function rejection_only_kinds(entries::AbstractVector)::Dict{String,Symbol}
    # a method's kind: :body when inference finds a return of a value or an effect, else the kind its
    # reject! calls take; the method itself is inferred over its own signature (its MethodMatch, never
    # dispatch's, which would take a subtype's override for it), unoptimized, by the compiler's
    # typeinf_frame, its return type and effects read from the frame
    # each kind of the closed sum Rejection named once, the table refused unless it names every kind and no
    # other, so a kind added to the sum cannot be read by omission (D8): a gap's, Internal's, or a check's
    local REJECTION_KINDS = (Unported => :Unported, Unquarantined => :Unquarantined, Internal => :Internal,
                             OutsideSubset => :check, ProgramError => :check, InvalidModule => :check)
    Set{Any}(first.(REJECTION_KINDS)) == Set{Any}(Base.uniontypes(Rejection)) && length(REJECTION_KINDS) == length(Base.uniontypes(Rejection)) ||
        throw(ConstructionViolation("rejection_only_kinds", "the kinds table names $(first.(REJECTION_KINDS)), not the closed sum Rejection's $(Base.uniontypes(Rejection))"))
    local interp = Core.Compiler.NativeInterpreter()
    local world = Base.get_world_counter()
    local method_kind(m::Method) = begin
        # no match of its own signature or no inference frame is a gap in the count, refused where it stands
        # (D9), never read as a body
        local at = "$(m.module).$(m.name) at $(m.file):$(m.line)"
        local matches = Base._methods_by_ftype(m.sig, -1, world)
        local i = matches === nothing ? nothing : findfirst(x -> x.method === m, matches)
        i === nothing && throw(ConstructionViolation("rejection_only_kinds", "$at: its own signature matches no method of its own"))
        local frame = Core.Compiler.typeinf_frame(interp, Core.Compiler.specialize_method(matches[i]), false)
        frame === nothing && throw(ConstructionViolation("rejection_only_kinds", "$at: Julia's inference gives no frame for its signature"))
        local ci = frame.src
        local rt = Core.Compiler.widenconst(frame.result.result)
        local resolve(x) = x isa Core.SSAValue ? resolve(ci.code[x.id]) :
            x isa GlobalRef ? (isdefined(x.mod, x.name) ? getglobal(x.mod, x.name) : nothing) : x
        # a method that returns only `nothing` and does nothing else (A72S1, output_target_table's form): in
        # its typed code every reachable call but reject! serves a guard, its value read only by a branch's
        # condition, a rejection's argument, a local no return reads, or another call that serves a guard;
        # a call whose value is returned or never read is made for its effect, and the method is a body. Julia's effect
        # analysis would also count a lazy field's first read, which no port of a guard means
        local only_guards() = begin
            local users = [Int[] for _ in ci.code]
            local mark(x, j) = x isa Core.SSAValue ? push!(users[x.id], j) : x isa Expr ? foreach(y -> mark(y, j), x.args) : nothing
            for (j, st) in enumerate(ci.code)
                st isa Core.GotoIfNot ? mark(st.cond, j) : st isa Core.ReturnNode ? (isdefined(st, :val) && mark(st.val, j)) : mark(st, j)
            end
            # the locals a return reads (the declared return type's conversion passes the value through one)
            local returned = Set{Any}()
            for st in ci.code
                st isa Core.ReturnNode && isdefined(st, :val) || continue
                local v = st.val isa Core.SSAValue ? ci.code[st.val.id] : st.val
                (v isa Core.SlotNumber || v isa Core.Argument) && push!(returned, v)
            end
            local serves = Dict{Int,Bool}()
            local is_reject(x) = Meta.isexpr(x, :call) && resolve(x.args[1]) === reject!
            # whether statement `j`, reading a value, serves a guard: a branch's condition, a rejection, a local
            # no return reads, or a call or a local's read that itself serves one
            local serves_user(j) = (local u = ci.code[j];
                u isa Core.GotoIfNot || is_reject(u) || (Meta.isexpr(u, :(=)) && !(u.args[1] in returned)) ||
                ((Meta.isexpr(u, :call) || u isa Core.SlotNumber) && guard(j)))
            local reads(x, slot) = x === slot || (x isa Core.GotoIfNot && x.cond === slot) ||
                (x isa Expr && !(Meta.isexpr(x, :(=)) && x.args[1] === slot && !reads(x.args[2], slot)) && any(a -> reads(a, slot), x.args))
            local guard(i) = get!(serves, i) do
                local st = ci.code[i]
                if Meta.isexpr(st, :(=))
                    # a call's value stored to a local: the local no return reads, and every read of it serves a guard
                    Meta.isexpr(st.args[2], :call) && !is_reject(st.args[2]) || return true
                    local slot = st.args[1]
                    slot in returned && return false
                    local readers = [j for j in eachindex(ci.code) if j != i && reads(ci.code[j], slot)]
                    return !isempty(readers) && all(j -> ci.code[j] isa Core.SlotNumber ? guard(j) : serves_user(j), readers)
                end
                Meta.isexpr(st, :call) && !is_reject(st) || st isa Core.SlotNumber || return true
                st isa Core.SlotNumber && st in returned && return true
                return !isempty(users[i]) && all(serves_user, users[i])
            end
            return all(i -> ci.ssavaluetypes[i] === Union{} || guard(i), eachindex(ci.code))
        end
        rt === Union{} || (rt === Nothing && only_guards()) || return :body
        local ks = Set{Symbol}()
        for st in ci.code
            local c = Meta.isexpr(st, :(=)) ? st.args[2] : st
            Meta.isexpr(c, :call) && length(c.args) >= 2 && resolve(c.args[1]) === reject! || continue
            local t = Core.Compiler.widenconst(Core.Compiler.argextype(c.args[2], ci, frame.sptypes))
            local k = findfirst(p -> p.first === t, REJECTION_KINDS)
            k === nothing && throw(ConstructionViolation("rejection_only_kinds", "$at: a reject! whose rejection's kind its typed code does not fix ($t)"))
            push!(ks, REJECTION_KINDS[k].second)
        end
        # a gap where a rejection is one; Internal where one is, or where none shows and no path returns (a
        # helper's rejection); a check's rejections alone (InvalidModule, OutsideSubset, ProgramError) a body.
        # A port of dart's runtime (the module Runtime, compiled into the program's module as dart compiles its
        # patch libraries) never rejects: one that never returns throws the program's value, as dart's member
        # of return type Never does (errors_patch.dart's Error._throw), Julia's throw (julia/src/task.c:785
        # jl_throw), so its body is a port, never a helper's rejection
        :Unported in ks && return :Unported
        :Unquarantined in ks && return :Unquarantined
        :Internal in ks && return rt === Union{} ? :Internal : :Guard
        return isempty(ks) && rt === Union{} && !_within(m.module, Runtime) ? :Internal : :body
    end
    local kinds = Dict{String,Symbol}()
    # of several kinds, a body wins (an anchor several definitions name is a port when any has a body),
    # then a gap, then a method that never returns over a guard
    local join_kinds(ks) = :body in ks ? :body : :Unported in ks ? :Unported : :Unquarantined in ks ? :Unquarantined :
                           :Internal in ks ? :Internal : :Guard
    for e in entries
        local k = e.ported && !isempty(e.methods) ? join_kinds(Symbol[method_kind(m) for m in e.methods]) : :body
        kinds[e.anchor] = haskey(kinds, e.anchor) ? join_kinds((k, kinds[e.anchor])) : k
    end
    return kinds
end

# the ParityEntry of one definition and the definition to evaluate (an @unported stub expanded), or
# a refusal at its line: the anchor's form and file, the file outside src/julia (and loaded by
# include_dart, in WasmTarget), the Julia name the rule admits, the anchor resolved at the pin.
# Its steps follow dart's OverrideVerifier, each visitor named below; visitMethodDeclaration checks
# `@override` where it is written, one to one: it finds the annotation
# (`element.metadata.hasOverride`, :70) where this reads @parity's anchor (`parse_anchor`); it
# resolves the member the annotation claims through the inheritance manager (`_isOverride`, :121)
# where this resolves the anchor in the pinned dart declarations (`_anchor_fault`, and `_form_fault`
# for a class's mirror); it reports a located diagnostic
# (`diag.overrideOnNonOverridingMethod.at(node.name)`, :73) where this refuses at the definition's line.
# Julia's differs: the anchor names a declaration of another language's source at a pinned commit, not
# an inherited member of the same program, so it is read from the pinned file's text. Its other steps:
# - the switch on the element's kind (:71, a diagnostic each for a method, a getter and a setter): no
#   counterpart; a Julia definition is one form, a method of a function, and one refusal names any;
# - `_isOverride`'s return on no enclosing class (:123): no counterpart; an anchor names its own file
#   and class, and an anchor no pinned line declares is refused by `_anchor_fault`;
# - `_isOverride`'s return on a nameless member (:131), a parse error already reported: the anchor
#   that reads as no anchor (`parse_anchor` nothing), refused here as dart's parser reports it;
# - `super.visitMethodDeclaration` (:86), the visitor's walk on: no counterpart; the macro checks each
#   definition where it is written, and the load checks every one, with no tree to walk;
# - here, the anchor a string literal: dart's annotation is a constant expression the analyzer
#   evaluates; Julia's macro sees the literal, and refuses any other expression;
# - here, an @unported stub expanded (`_unported`): no counterpart; dart has no stub of a declaration;
# - here, the resolution only for WasmTarget's own modules (`own`): dart's analyzer verifies the
#   library it analyzes, not its dependencies, the same scope;
# - here, WasmTarget's own file map and naming: the pin tables' membership, the file's place (outside
#   src/julia, loaded by include_dart), a ported struct's one inner constructor, and the naming rule
#   (`_admitted_names`): no counterpart in OverrideVerifier
# Its other visitors, each a declaration form @parity anchors too:
# - visitClassDeclaration (:25), visitEnumDeclaration (:32) and visitMixinDeclaration (:90) set the
#   `_currentClass` that `_isOverride` reads (:122): here `_declares` finds the declaration whose body
#   holds the anchored line (`_enclosing`), and an anchor `X.m` requires it to be X; dart carries the
#   class down the tree it walks, where this reads it from the pinned file's text;
# - visitFunctionDeclaration (:50), a top-level function's annotation, reported outright for a getter
#   or a setter, which no superinterface declares: here an anchor `X` resolves at column 0 of the
#   pinned file (`_declares`), a top-level function, variable or type; Julia's differs: the anchor
#   claims a declaration exists, not an override, so a top-level anchor is resolved as any other;
# - visitFieldDeclaration (:39) and `_checkField` (:110), a field's annotation, admitted when the
#   field's getter or setter overrides: here an anchor `X.m` naming a field resolves by `_declares`'s
#   member rule, which reads a field's line as its getter's and its setter's;
# - visitPrimaryConstructorDeclaration (:97), a declaring parameter's field: no counterpart; such a
#   field is declared in the class header, not at column 2 of its body, and `_declares` refuses an
#   anchor at any column but 0 and 2
@quarantine pin"pkg/analyzer/lib/src/error/override_verifier.dart:68 OverrideVerifier.visitMethodDeclaration" "dart's analyzer checks an annotation where it is written, as pkg/analyzer/lib/src/error/override_verifier.dart:68 OverrideVerifier.visitMethodDeclaration checks @override" Base.readlines function _parity_entry(mod::Module, source::LineNumberNode, anchor, def)::Tuple{ParityEntry,Any}
    local refuse(why) = throw(ConstructionViolation("@parity", "$(_at(source)): $why"))
    anchor isa String || refuse("the anchor is not a string literal")
    local a = parse_anchor(anchor)
    a === nothing &&
        refuse("the anchor $(repr(anchor)) reads neither \"<file>.dart:<line> <Symbol>\" nor \"llvm/<unit>.<cpp|h>:<line> <X or X::m>\" nor \"compiler-rt/<unit>.<c|h|inc>:<line> <X>\" nor \"julia/<unit>.<c|cpp|h>:<line> <X>\"")
    # utf8proc is Julia's C dependency, ported by an overlay's @quarantine (src/patch), never mirrored by a @parity
    a.pin === :utf8proc && refuse("the anchor $(repr(anchor)) names utf8proc, which no file include_dart loads ports: a port of utf8proc is a @quarantine overlay in src/patch, pinned by precedent(utf8proc: <file>.<c|h>:<line> <X>)")
    a.pin === :dart ? (a.unit in DART_FILES || a.unit in RUNTIME_FILES || refuse("the anchor's file $(a.unit) is no file of the pin tables DART_FILES and RUNTIME_FILES")) :
                      (a.unit in _c_pin_units(a.pin) || refuse("the anchor's unit $(a.unit) is no unit of the $(a.pin === :julia ? "Julia pin table JULIA_FILES" : "LLVM pin table LLVM_FILES")"))
    local file = string(something(source.file, :none))
    local own = _within(mod, @__MODULE__)
    _inside(file, joinpath(SRC, "julia")) && refuse("a definition in src/julia carries @quarantine, the Julia necessity that forces it")
    (_inside(file, SRC) || own) && !any(d -> _norm_path(_jl_path(d)) == _norm_path(file), INCLUDED) &&
        refuse("$file is not a file include_dart loaded")
    if _inside(file, SRC) || own
        local untyped = _return_fault(def)
        untyped === nothing || refuse(untyped)
    end
    local ported = !_is_macro(def, Symbol("@unported"))
    ported || (def = _unported(anchor, def.args[end], source))
    local names, name = _defines(def, source)
    if ported && Meta.isexpr(def, :struct)
        local n = _inner_constructors(def, name)
        n == 1 || refuse("a ported struct defines exactly one inner constructor, not $n: dart's constructors are its outer functions over it, and Julia's default constructors stand for none")
    end
    # the one naming rule reads an LLVM member X::m as dart's X.m
    local symbol = a.symbol
    local admitted = _admitted_names(symbol)
    name in admitted || refuse("the Julia name $name is not the rule's for $symbol: $(join(admitted, ", "))")
    # WasmTarget's own anchors resolve at their pin where its checkout exists (L213): an LLVM anchor at
    # the llvm pin; a dart anchor at dart's, a dart class's mirror in its form, a sealed class a
    # @closed sum, any other class a struct or abstract type
    if a.pin in (:llvm, :julia)
        local cdir = own ? _c_pin_checkout(a.pin) : nothing
        local lfault = cdir === nothing ? nothing : _anchor_fault(cdir, anchor)
        lfault === nothing || refuse("the anchor does not resolve at the $(a.pin) pin: $lfault")
    else
        local sdk = own ? _pin_sdk() : nothing
        local fault = sdk === nothing ? nothing : _anchor_fault(sdk, anchor)
        fault === nothing || refuse("the anchor does not resolve at the pin: $fault")
        if sdk !== nothing
            local lines = get!(() -> readlines(joinpath(sdk, a.file)), _PIN_LINES, joinpath(sdk, a.file))
            local pkgdir = a.unit[1:findfirst('/', a.unit)]   # the package of the anchor's file, dart2wasm/ or wasm_builder/
            local find(name) = begin
                for d in DART_FILES
                    startswith(d, pkgdir) || continue
                    local p = joinpath(sdk, "pkg", d)
                    local ls = get!(() -> readlines(p), _PIN_LINES, p)
                    local i = _class_line(ls, name)
                    i == 0 || return (ls, i)
                end
                nothing
            end
            local why = _form_fault(lines, a.line, def, find)
            why === nothing || refuse(why)
        end
    end
    local declares = Meta.isexpr(def, :struct) || Meta.isexpr(def, :abstract) || Meta.isexpr(def, :primitive) ||
        (Meta.isexpr(def, :macrocall) && def.args[1] in (Symbol("@enum"), Symbol("@closed")))
    return (ParityEntry(mod, anchor, ported, declares, names, Symbol(file), source.line, _last_line(def, source), UInt(0):UInt(0), Int32(0), Method[]), def)
end

"""
    @parity "<file>.dart:<line> <Symbol>" <definition>

Marks a definition outside src/julia with the dart definition it copies at the pinned commit:
the file a key of `DART_FILES`, the Julia name the one rule's for the symbol (`snake`), the file
loaded by `include_dart`, and, where the pinned checkout exists, the anchor's line declaring its
symbol at `PIN` (`check_anchors_resolve`); any other form refuses the load at this line.
`@parity "<anchor>" @unported <definition>` stands for a definition not yet ported: its body rejects
with the anchor.

precedent(rust: the deny missing_docs lint, every item documented or the crate does not build).
Julia's differs: nothing requires a definition to say where it comes from, so the macro checks it
where it is written and the totality check refuses any definition without it when the package loads.
"""
@quarantine pin"precedent(julia: base/docs/Docs.jl:639 docm)" "a macro attaches a record to the definition it precedes, as Julia's @doc attaches a docstring's; Julia differs: Julia has no lint that denies an unanchored item, so the record names the dart definition copied, resolved where it is written and when the package loads" Base.esc macro parity(anchor, def)
    local e, def2 = _parity_entry(__module__, __source__, anchor, def)
    return esc(_expansion(__source__, def2, e))
end

"""
    MIRROR_SAMPLES

The samples that verify the mirrors' claims: `(module, mirror, sample, convert)`, a value of the Julia
form a mirror names, built by Julia's own constructors, and the function converting such a form to its
mirror; and `MIRROR_SUMS`, the closed sums whose every kind a sample must cover. Registered by
`mirror_samples!` beside the converters.
"""
@quarantine pin"julia/Compiler/src/ssair/legacy.jl:22 inflate_ir!" "the samples that verify the mirrors, each a value of a Julia form and the function converting it, as Julia's compiler converts a CodeInfo into its IRCode; Julia differs: a mirror holds a projection, so its claim is checked by converting a sample built by Julia's own constructors when the package loads" Base.Vector const MIRROR_SAMPLES = Vector{Tuple{Module,Symbol,Any,Function}}()
@quarantine pin"pkg/_fe_analyzer_shared/lib/src/exhaustiveness/exhaustive.dart:435 expandSealedSubtypes" "the closed sums whose every kind a mirror sample must cover, as dart expands a sealed type into its subtypes; Julia differs: each sum is a Union recorded beside its samples, and a kind with no sample refuses the load" Base.Vector const MIRROR_SUMS = Vector{Tuple{Module,Symbol}}()

"""
    mirror_samples!(convert, sum, mirror => sample, ...)

Registers a sample of each mirror's Julia form and the function converting it (`convert(form, at)`),
and the closed sum `sum` (a Symbol in the mirrors' module) whose every kind must have a sample.
"""
@quarantine pin"julia/base/docs/Docs.jl:233 doc!" "the samples registered in a table the load reads, as Julia's doc! registers a record for a binding; Julia differs: each sample is a value of a Julia form with its converter, and the sum whose kinds they cover is registered beside them" Base.push! function mirror_samples!(convert::Function, sum::Symbol, pairs::Pair...)::Nothing
    local mod = parentmodule(first(first(pairs)))
    push!(MIRROR_SUMS, (mod, sum))
    for (T, sample) in pairs
        push!(MIRROR_SAMPLES, (parentmodule(T), nameof(T), sample, convert))
    end
    return nothing
end

"""
    check_mirrors(mod) -> Int

The mirrors' check: every mirror a quarantined declaration of `mod` claims has a sample of exactly the
form it names; every sample's mirror names its sample's type as its Julia API and comes back from
converting the sample, that mirror type itself; and every registered sum's kinds each have a sample.
Throws a `ConstructionViolation` listing the rest.

precedent(rust: a mirror type's `From<Form>` impl, its source type named in the impl and checked by the
compiler). Julia's differs: a mirror holds a projection of its form, not the form, so the claim is
checked by converting a sample of the form, built by Julia's own constructors, when the package loads.
"""
@quarantine pin"julia/Compiler/src/ssair/verify.jl:106 verify_ir" "each mirror checked against its Julia form by converting a sample, as Julia's compiler verifies the IR it converted; Julia differs: the conversion runs when the package loads, and a mirror whose sample does not come back as itself, or a sum kind with no sample, refuses the load" Core.typeof function check_mirrors(mod::Module)::Int
    local out = String[]
    local samples = [s for s in MIRROR_SAMPLES if _within(s[1], mod)]
    for (m, n, T) in MIRRORS
        _within(m, mod) || continue
        any(s -> s[1] === m && s[2] === n, samples) || push!(out, "the mirror $m.$n names $T, but no sample of $T converts to it")
    end
    for (m, n, sample, convert) in samples
        local api = nothing
        for e in REGISTRY
            e isa QuarantineEntry && e.mod === m && n in e.names && (api = _resolve_name(m, Meta.parse(e.api)))
        end
        (api !== nothing && something(api) === typeof(sample)) ||
            push!(out, "the mirror $m.$n names $(api === nothing ? "no Julia API" : something(api)), not its sample's form $(typeof(sample))")
        local r = try; Base.invokelatest(convert, sample, "the mirror check of $m.$n"); catch err; err; end
        typeof(r) === getglobal(m, n) || push!(out, "a sample of $m.$n's form $(typeof(sample)) converts to $(typeof(r)), not $m.$n")
    end
    for (m, sum) in MIRROR_SUMS
        _within(m, mod) || continue
        for T in Base.uniontypes(getglobal(m, sum))
            any(s -> s[1] === m && s[2] === nameof(T), samples) || push!(out, "$sum's kind $(nameof(T)) has no sample of the form it mirrors")
        end
    end
    isempty(out) || throw(ConstructionViolation("check_mirrors", join(out, "; ")))
    return 0
end
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the mirrors' assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics (pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints); Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, runs it over WasmTarget's records and whatever pinned checkout or Julia form that check reads, and the load stops at the first check that fails, its ConstructionViolation listing that check's faults, where dart loops over the enabled rules on each file's AST and its reporter collects every rule's diagnostics and goes on" Base.Val construction_check(::Val{:check_mirrors})::Int = check_mirrors(@__MODULE__)

"""
    anchor_of(f) -> String

The `@parity` anchor of the one definition that binds `f`, found by identity in REGISTRY (an entry
whose module binds one of its names to `f` itself), so a rejection can name the dart definition it
stands for without writing the anchor a second time. No entry, or more than one, refuses.
"""
@quarantine pin"julia/base/docs/Docs.jl:571 _doc" "a definition's record read by the object it binds, as Julia's Docs reads a binding's docstring; Julia differs: the record read is the definition's dart anchor, found in the registry by the object's identity" Core.getglobal function anchor_of(@nospecialize(f))::String
    local hits = ParityEntry[e for e in REGISTRY if e isa ParityEntry &&
                             any(n -> isdefined(e.mod, n) && getglobal(e.mod, n) === f, e.names)]
    length(hits) == 1 || throw(ConstructionViolation("anchor_of",
        "$f is bound by $(isempty(hits) ? "no @parity definition" : "$(length(hits)) @parity definitions"), not one"))
    return hits[1].anchor
end

"""
    @unported <definition>

Inside `@parity` only, which expands it: a definition not yet ported, its body
`reject!(Unported(<anchor>), <signature>)` with the enclosing `@parity`'s anchor.
"""
@quarantine pin"sdk/lib/core/errors.dart:595 UnimplementedError" "a stub stops the compile at itself, as dart throws UnimplementedError at a member not yet implemented; Julia differs: the stub's anchor is its @parity's, so the stub cannot name another" Base.throw macro unported(def)
    throw(ConstructionViolation("@unported", "$(_at(__source__)): @unported outside @parity, whose anchor is the stub's"))
end

# ---- totality: every method and binding a definition's (L211, L212) -------------------------------

# the modules under `mod`, itself first
@quarantine pin"julia/base/runtime_internals.jl:118 names" "a package's modules, found among their parents' bindings, as Julia's names lists a module's bindings; Julia differs: each binding that is a module defined in its parent is followed in turn" Base.names function _modules(mod::Module)::Vector{Module}
    local out = Module[mod]
    for n in names(mod; all = true)
        isdefined(mod, n) || continue
        local b = getglobal(mod, n)
        b isa Module && b !== mod && parentmodule(b) === mod && append!(out, _modules(b))
    end
    return out
end

"""
    _attribute!(mod) -> Vector{Method}

Matches each method `mod` or a module under it defines to the definition whose evaluation made it,
by identity: a method a definition's entry already holds is its; any other goes to the entry,
registered in this process, whose evaluation's worlds hold the method's `primary_world`, and is
pushed to it. The matching runs while the package loads (where each definition's methods are new
worlds), so the package image keeps each entry's methods; a definition evaluated later in a session
(by Revise) is matched the same way. Returns the methods no definition made.
"""
@quarantine pin"julia/base/runtime_internals.jl:1611 visit" "each method attributed to the definition whose evaluation made it, by the world it was defined at, as Julia's visit walks a method table's methods; Julia differs: a method's world is matched to the worlds a registry entry's evaluation spanned" Base.visit function _attribute!(mod::Module)::Vector{Method}
    local entries = RegistryEntry[e for e in REGISTRY if _within(e.mod, mod)]
    local held = IdSet{Method}(m for e in entries for m in e.methods)
    local here = RegistryEntry[e for e in entries if e.pid == getpid()]
    local orphans = Method[]
    Base.visit(Core.methodtable) do m
        (_within(m.module, mod) && !(m in held)) || return
        local i = findfirst(e -> m.primary_world in e.worlds, here)
        i === nothing ? push!(orphans, m) : push!(here[i].methods, m)
    end
    return orphans
end

# why a method a definition made does not lie in it, or nothing: in the definition's own file, a body
# Julia's lowering gives no location (a closure's or a generator's), or a method Julia's @enum writes
# for the enum the definition declares (in Base's Enums.jl, its signature naming that type)
@quarantine pin"julia/base/Enums.jl:144 enum" "whether a method lies in its definition's text, Julia's @enum writing its methods in Base's Enums.jl; Julia differs: every other method of a definition lies in its own lines, and one outside them is refused" Base.unwrap_unionall function _misplaced(m::Method, e::RegistryEntry, src::String)::Union{String,Nothing}
    local mods = Module[getglobal(e.mod, n) for n in e.names if isdefined(e.mod, n) && getglobal(e.mod, n) isa Module]
    if !isempty(mods)
        m.name in (:eval, :include) && m.module in mods && return nothing
        return "$(m.module).$(m.name) at $(m.file):$(m.line) lies in a module's body with no mark of its own"
    end
    (m.file === e.file || _norm_path(string(m.file)) == _norm_path(string(e.file))) && return nothing
    m.file === :none && startswith(string(m.name), '#') && return nothing
    if string(m.file) == "Enums.jl"
        local enums = Any[getglobal(e.mod, n) for n in e.names if isdefined(e.mod, n)]
        local mentions(t) = any(x -> x isa DataType && (t === x || (t isa DataType && t <: Type && t.parameters[1] === x)), enums)
        any(mentions, Base.unwrap_unionall(m.sig).parameters) && return nothing
    end
    return "$(m.module).$(m.name) at $(m.file):$(m.line) lies outside the definition that made it ($(relpath(string(e.file), src)):$(e.first))"
end

# the faults of `mod`'s definitions under one mark, in `src/julia` (`julia`, @quarantine) or
# elsewhere (@parity): each method made by no definition, or lying outside the one that made it, and
# each binding of `mod` or a module under it that no entry names
@quarantine pin"julia/base/runtime_internals.jl:119 unsorted_names" "a module's bindings and methods, as Julia's names lists its bindings; Julia differs: every definition WasmTarget makes is read and each not marked by @parity or @quarantine is returned" Base.names function _unmarked(mod::Module, src::String, julia::Bool)::Vector{String}
    local mark = julia ? "@quarantine" : "@parity"
    local jdir = joinpath(src, "julia")
    local side(file) = _inside(string(file), jdir) == julia
    local out = String[]
    for m in _attribute!(mod)
        local f = string(m.file)
        (_inside(f, src) ? side(f) : !julia) &&
            push!(out, "$(m.module).$(m.name) at $(_inside(f, src) ? relpath(f, src) : f):$(m.line) was made by no definition carrying $mark")
    end
    local entries = RegistryEntry[e for e in REGISTRY if _within(e.mod, mod)]
    for e in entries
        side(e.file) || continue
        for m in e.methods
            local why = _misplaced(m, e, src)
            why === nothing || push!(out, why)
        end
    end
    for sub in _modules(mod)
        local named = Set{Symbol}(n for e in entries if e.mod === sub for n in e.names)
        for n in names(sub; all = true)
            (startswith(string(n), '#') || n in (:eval, :include) || n === nameof(sub) || !isdefined(sub, n)) && continue
            (which(sub, n) === sub && !(n in named)) || continue
            local b = getglobal(sub, n)
            # a package's member function, declared by the loader and defined from another of its
            # modules (`WasmBuilder.f(...)` in an ir file): made by the marked definitions of its methods
            b isa Function && any(m -> any(e -> m in e.methods, entries), methods(b)) && continue
            local files = b isa Function || b isa Type ? String[string(m.file) for m in methods(b) if m.module === sub] : String[]
            (isempty(files) || any(side, files)) && push!(out, "the binding $sub.$n carries neither @parity nor @quarantine")
        end
    end
    return out
end

"""
    check_parity(mod, src) -> Int

The anchors' check: every method `mod` or a module under it defines outside `src/julia` was made by
an `@parity` definition's evaluation and lies in it, and every binding it owns is a marked
definition's; throws a `ConstructionViolation` listing the rest.
"""
@quarantine pin"julia/base/docs/Docs.jl:832 undocumented_names" "every definition of a port anchored, as Julia's Docs lists the names of a module with no docstring; Julia differs: a definition with no @parity refuses the load, read by reflection when the package loads" Core.throw function check_parity(mod::Module, src::String)::Int
    local out = _unmarked(mod, src, false)
    isempty(out) || throw(ConstructionViolation("parity", join(out, "; ")))
    return 0
end
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the anchors' assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics (pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints); Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, runs it over WasmTarget's records and whatever pinned checkout or Julia form that check reads, and the load stops at the first check that fails, its ConstructionViolation listing that check's faults, where dart loops over the enabled rules on each file's AST and its reporter collects every rule's diagnostics and goes on" Base.Val construction_check(::Val{:parity})::Int = check_parity(@__MODULE__, SRC)

"""
    check_quarantine(mod, src) -> Int

The quarantine's check: every method `mod` or a module under it defines in `src/julia` was made by a
`@quarantine` definition's evaluation and lies in it, and every binding it owns is a marked
definition's; throws a `ConstructionViolation` listing the rest. Each definition's Julia API was
checked where it was written: a qualified name that resolves and that the definition references.
"""
@quarantine pin"julia/base/docs/Docs.jl:832 undocumented_names" "every Julia-only definition quarantined, as Julia's Docs lists the names of a module with no docstring; Julia differs: a definition with no @quarantine refuses the load, read by reflection when the package loads" Core.throw function check_quarantine(mod::Module, src::String)::Int
    local out = _unmarked(mod, src, true)
    isempty(out) || throw(ConstructionViolation("quarantine", join(out, "; ")))
    return 0
end
"""
    check_package_declared(pkg, mod) -> Int

The interpreter package's check: the definitions `pkg` holds (each binding it owns, but Julia's
eval and include, its binding of itself and a name beginning `_`, the package's own helper) are exactly those `mod`
declares, each a `@quarantine` binding of `mod` whose API is the package's binding and whose value
is it (src/julia/interpreter.jl). Throws a `ConstructionViolation` naming a definition undeclared, a
declaration of no definition, and a declared binding holding another value.

precedent(gpucompiler: CUDA.jl names each GPUCompiler definition it takes). Julia's differs: a
package's bindings reach WasmTarget through `import` unmarked, so each is declared and the load
compares the two lists.
"""
@quarantine pin"julia/base/runtime_internals.jl:119 unsorted_names" "a package's definitions that reach WasmTarget through import, as Julia's names lists a module's imported bindings; Julia differs: the bindings reached are compared to the ones the package declares, and one undeclared refuses the load" Base.names function check_package_declared(pkg::Module, mod::Module)::Int
    local out = String[]
    local defined = Set{Symbol}(n for n in names(pkg; all = true) if !startswith(string(n), '#') && !startswith(string(n), '_') &&
                                n ∉ (:eval, :include) && isdefined(pkg, n) && which(pkg, n) === pkg && getglobal(pkg, n) !== pkg)
    local declared = Set{Symbol}()
    for e in REGISTRY
        e isa QuarantineEntry && e.mod === mod || continue
        local api = Meta.parse(e.api)
        Meta.isexpr(api, :., 2) || continue
        local owner = _resolve_name(mod, api.args[1])
        (owner !== nothing && something(owner) === pkg) || continue
        local n = api.args[2].value
        n in defined || push!(out, "$(e.file):$(e.first) declares $pkg.$n, no definition of the package")
        for b in e.names
            push!(declared, b)
            isdefined(mod, b) && isdefined(pkg, n) && getglobal(mod, b) === getglobal(pkg, n) ||
                push!(out, "$(e.file):$(e.first) binds $mod.$b, which does not hold $pkg.$n")
        end
    end
    for n in sort!(collect(setdiff(defined, declared)))
        push!(out, "$pkg.$n is a definition of the package WasmTarget does not declare")
    end
    isempty(out) || throw(ConstructionViolation("quarantine", join(out, "; ")))
    return 0
end
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the quarantine's assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics (pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints); Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, runs it over WasmTarget's records and whatever pinned checkout or Julia form that check reads, and the load stops at the first check that fails, its ConstructionViolation listing that check's faults, where dart loops over the enabled rules on each file's AST and its reporter collects every rule's diagnostics and goes on" Base.Val construction_check(::Val{:quarantine})::Int =
    check_quarantine(@__MODULE__, SRC) + check_package_declared(WasmInterpreterPackage, @__MODULE__)

# ---- every closed sum, enum and construction names its precedent (dev/CHARTER.md C0, MAP K0.3, L202) ---
# Val tags of construction_check(::Val{name}) that name a package-wide check or macro rather than a
# single binding defined in its module (L202): any other tag must resolve to a binding in c.module or
# one of mod's submodules, so a missing constant cannot silently skip its precedent check
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the check-only Val tags of construction_check that name a package-wide rule rather than a single binding, as dart's analyzer names each lint rule by its own code; Julia differs: most construction_check tags name a binding whose precedent is checked alongside the check, so only tags in this explicit list or prefixed check_ may omit a binding" Core.Symbol const _CHECK_ONLY_TAGS::Tuple{Vararg{Symbol}} = (
    :closed, :parity, :quarantine, :precedent,
    :heterogeneous_seams, :one_location_reader, :one_inference, :LoweredPrimitives,
)

"""
    check_precedents(mod, registry, sums, checks) -> Int

The precedent's construction (K0.3): every closed sum of `sums` (`CLOSED_SUMS`) and every `@enum` type
`mod` or a module under it defines, found by reflection over their bindings, is named by an entry of
`registry` whose `precedent_of` is a `precedent(<ecosystem>: <mechanism>)`; and so is every method of
`checks`, a construction's load-time assertion (`construction_check`), and the definition its tag
names where the tag is a binding. A raw `Base.@enum` or a `@closed` sum with no mark has no entry and
refuses the load; a marked one with no precedent was already refused at its line by @quarantine.
Throws a `ConstructionViolation` listing every fault.

precedent(rust: clippy's undocumented_unsafe_blocks, an unsafe block refused without its SAFETY
comment). Julia's differs: no keyword marks a sum, so the record its mark builds carries the precedent
and the load reflects over the modules for a sum or enum written without one.
"""
@quarantine pin"julia/base/runtime_internals.jl:119 unsorted_names" "every closed sum, enum and construction of WasmTarget found by reflection over its modules' bindings and construction_check's methods, as Julia's names lists a module's bindings; Julia differs: each found is matched to the registry entry naming it, whose record must name its precedent" Base.names function check_precedents(mod::Module, registry::AbstractVector = REGISTRY,
                                                                         sums::AbstractVector = CLOSED_SUMS,
                                                                         checks = methods(construction_check))::Int
    local out = String[]
    local need(m::Module, n::Symbol, what::String) = begin
        local i = findfirst(e -> e.mod === m && n in e.names, registry)
        if i === nothing
            push!(out, "$m.$n, $what, is written without @parity or @quarantine, so its record names no precedent")
        elseif precedent_of(registry[i]) === nothing
            push!(out, "$(registry[i].file):$(registry[i].first) $m.$n, $what, names no precedent(<ecosystem>: <mechanism>)")
        end
    end
    for (m, n) in sums
        _within(m, mod) && need(m, n, "a closed sum")
    end
    for m in _modules(mod), n in names(m; all = true)
        isdefined(m, n) || continue
        local b = getglobal(m, n)
        b isa DataType && b <: Enum && parentmodule(b) === m && nameof(b) === n && need(m, n, "an @enum")
    end
    for c in checks
        _within(c.module, mod) || continue
        local i = findfirst(e -> c in e.methods, registry)
        local tag = Base.unwrap_unionall(c.sig).parameters[end]
        local name = tag isa DataType && tag <: Val && tag.parameters[1] isa Symbol ? tag.parameters[1] : nothing
        if i === nothing
            push!(out, "construction_check at $(c.file):$(c.line) is made by no marked definition")
        elseif precedent_of(registry[i]) === nothing
            push!(out, "$(registry[i].file):$(registry[i].first) construction_check(::Val{:$name}) names no precedent(<ecosystem>: <mechanism>)")
        end
        name === nothing && continue
        if isdefined(c.module, name)
            local home = Base.binding_module(c.module, name)
            _within(home, mod) && need(home, name, "the definition construction_check(::Val{:$name}) asserts")
        else
            local subs = _modules(mod)
            local sub = findfirst(m -> isdefined(m, name) && Base.binding_module(m, name) === m, subs)
            if sub !== nothing
                need(subs[sub], name, "the definition construction_check(::Val{:$name}) asserts")
            elseif !(startswith(String(name), "check_") || name in _CHECK_ONLY_TAGS)
                push!(out, "construction_check(::Val{:$name}) at $(c.file):$(c.line) names no binding in $(c.module) or its submodules and is not a check-only tag")
            end
        end
    end
    isempty(out) || throw(ConstructionViolation("precedent", join(out, "; ")))
    return 0
end
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the precedents' assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics; Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, and the load stops at the first check that fails" Base.Val construction_check(::Val{:precedent})::Int = check_precedents(@__MODULE__)

# ---- typed signatures and fields (L214, L215) -----------------------------------------------------
# A ported dart definition is typed as dart types it: every parameter of its methods declared, no
# field holding Any, a field `nothing` may hold only where dart declares it `T?`. A quarantined
# definition is exempt: it carries a Julia API's own types (Julia's trim inference returns an untyped
# Vector{Any}), the named heterogeneous seam the charter allows (C4).

# the TypeVars bound by a parametric struct's own UnionAll wrapper (empty for a non-parametric struct)
@quarantine pin"julia/src/jltypes.c:273 jl_has_typevar" "the type variables a parametric struct's own UnionAll binds, walked as Julia's type machinery peels UnionAll layers" Core.UnionAll function _struct_tvars(@nospecialize(S))::Tuple{Vararg{TypeVar}}
    local vars = TypeVar[]
    local cur = S
    while cur isa UnionAll
        push!(vars, cur.var)
        cur = cur.body
    end
    return Tuple(vars)
end

# whether a type mentions Any: itself, an unbound TypeVar with upper bound Any (outside `struct_tvars`,
# the enclosing struct's own parameters), an unbound UnionAll whose parameter has upper bound Any
# (e.g. bare `Vector`, `Dict`, `Ref`, `GenericMemory`, except `Type` itself which is `Type{T} where T`),
# a member of a Union, a bare Vararg, or a parameter of a parametric DataType
@quarantine pin"julia/src/jltypes.c:273 jl_has_typevar" "whether a type mentions Any, its Unions, UnionAlls, TypeVars, parameters and Varargs walked, as Julia's jl_has_typevar walks a type for a variable; Julia differs: the walk looks for Any and unbound Any-bounded UnionAll containers, which a typed signature or field must not hold" Core.UnionAll function _mentions_any(@nospecialize(T), struct_tvars::Tuple{Vararg{TypeVar}} = ())::Bool
    T === Any && return true
    T === Type && return false
    if T isa TypeVar
        return T.ub === Any && !any(v -> v === T, struct_tvars)
    end
    T isa Union && return any(u -> _mentions_any(u, struct_tvars), Base.uniontypes(T))
    if T isa UnionAll
        T.var.ub === Any && return true
        return _mentions_any(T.body, (struct_tvars..., T.var))
    end
    T isa Core.TypeofVararg && return !isdefined(T, :T) || _mentions_any(T.T, struct_tvars)
    T isa DataType && return any(p -> (p isa Type || p isa TypeVar || p isa Core.TypeofVararg) && _mentions_any(p, struct_tvars), T.parameters)
    return false
end

"""
    check_typed_signatures(mod) -> Int

The typed signatures' check: every method of a ported `@parity` definition of `mod` (not an
`@unported` stub) declares each parameter, none untyped (`Any`), an unbounded type variable or a
bare `Vararg` (a ported struct's one inner constructor among them, @parity refusing Julia's default
constructors where it is written); throws a `ConstructionViolation` listing the rest. A parameter
is `Any` exactly where dart types it with its top type, `Object` or `Object?`, read by name from the
anchor's declaration in `sdk`, the pinned checkout, when there is one (`_dart_params`): Julia's top
type is the faithful port of dart's (the lead's ruling, 2026-10-29).

precedent(typescript: noImplicitAny; dart: the always_specify_types lint). Julia's differs: an
untyped parameter is `Any`, which Julia accepts, so the load reads each method's signature.
"""
@quarantine pin"pkg/linter/lib/src/rules/always_specify_types.dart:135 _Visitor.visitRegularFormalParameter" "every ported signature typed, as dart's always_specify_types lint reports an untyped parameter; Julia differs: Julia accepts an untyped parameter as Any, so the load reads every ported signature and refuses one that is Any where dart's declaration is typed" Base.unwrap_unionall function check_typed_signatures(mod::Module, sdk::Union{String,Nothing})::Int
    local out = String[]
    _attribute!(mod)
    for e in REGISTRY
        e isa ParityEntry && _within(e.mod, mod) && e.ported || continue
        for m in e.methods
            (!startswith(string(m.name), '#') && m.name !== :kwcall) || continue
            local ps = Base.unwrap_unionall(m.sig).parameters
            local names = Base.method_argnames(m)
            for i in 2:length(ps)
                local p = ps[i]
                # without the pin (a user's load) the dart type is unread and Any passes, as a nullable
                # field does in check_typed_fields; the landing gate loads with the pin
                local top = p === Any && (sdk === nothing || i <= length(names) &&
                    get(something(_dart_params(sdk, e.anchor), Dict{String,String}()), string(names[i]), "") in ("Object", "Object?"))
                local why = top ? nothing : p === Any ? "is untyped (Any)" :
                    p isa TypeVar && p.ub === Any ? "is an unbounded type variable" :
                    p isa Core.TypeofVararg && (!isdefined(p, :T) || p.T === Any) ? "is a bare Vararg" : nothing
                why === nothing || push!(out, "$(basename(string(m.file))):$(m.line) $(m.name)'s parameter $(i - 1) $why ($(e.anchor))")
            end
            local kwnames = Base.kwarg_decl(m)
            local bf = isempty(kwnames) ? nothing : Base.bodyfunction(m)
            if bf !== nothing
                local bms = methods(bf)
                if length(bms) == 1
                    local bm = only(bms)
                    local bps = Base.unwrap_unionall(bm.sig).parameters
                    local dart_ps = sdk === nothing ? nothing : _dart_params(sdk, e.anchor)
                    for (j, kwn) in enumerate(kwnames)
                        local kwstr = string(kwn)
                        local kidx = j + 1
                        kidx <= length(bps) || break
                        local p = bps[kidx]
                        local top = p === Any && (sdk === nothing ||
                            get(something(dart_ps, Dict{String,String}()), kwstr, "") in ("Object", "Object?"))
                        local why = endswith(kwstr, "...") ? "is an untyped keyword vararg" :
                            top ? nothing :
                            p === Any ? "is untyped (Any)" :
                            p isa TypeVar && p.ub === Any ? "is an unbounded type variable" : nothing
                        why === nothing || push!(out, "$(basename(string(m.file))):$(m.line) $(m.name)'s keyword parameter $kwstr $why ($(e.anchor))")
                    end
                end
            end
        end
    end
    empty!(_PIN_LINES)
    isempty(out) || throw(ConstructionViolation("check_typed_signatures", join(out, "; ")))
    return 0
end
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the typed signatures' assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics (pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints); Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, runs it over WasmTarget's records and whatever pinned checkout or Julia form that check reads, and the load stops at the first check that fails, its ConstructionViolation listing that check's faults, where dart loops over the enabled rules on each file's AST and its reporter collects every rule's diagnostics and goes on" Base.Val construction_check(::Val{:check_typed_signatures})::Int = check_typed_signatures(@__MODULE__, _pin_sdk())

"""
    check_typed_returns(mod, registry = REGISTRY) -> Int

The typed returns' check (C4, K4.1): every method definition `@parity` or `@quarantine` marks in `mod`
or a submodule declares its return type, `call::R`, read again by Julia's parser from the statement
at the definition's recorded line, the one its macro expanded (`_return_fault`, which the macros
refuse a definition by where it is written); throws a `ConstructionViolation` naming each one that
does not, at its file and line, and one whose recorded line no longer holds its marked definition.
A definition evaluated from an expression alone, with no file, was refused by its macro and is not
read again.

precedent(rust: an item's signature states its return type, never inferred from its body). Julia's
differs: a missing declaration is Any, inferred from the body, so the macros refuse it where it is
written and the load reads each marked definition's signature again.
"""
@quarantine pin"julia/src/julia-syntax.scm:1175 expand-function-def-" "every marked method declares its return type, read from its signature as Julia's lowering reads a definition's `::` declaration for the type each return converts to (julia/src/julia-syntax.scm:1175 expand-function-def-); Julia differs: a missing declaration is Any, so the load parses each marked definition's statement at its recorded line again and refuses one with none or an unlisted Any" Base.Meta.parse function check_typed_returns(mod::Module, registry::Vector{RegistryEntry} = REGISTRY,
                                     allow::Tuple = (mod === (@__MODULE__) && isdefined(@__MODULE__, :HETEROGENEOUS_RETURNS)) ? getglobal(@__MODULE__, :HETEROGENEOUS_RETURNS) : ())::Int
    local out = String[]
    local seen_allow = Set{Tuple{String,String,String}}()
    for e in registry
        _within(e.mod, mod) || continue
        local file = string(e.file)
        isfile(file) || continue
        local text, starts = _source_text(file)
        local at = "$(basename(file)):$(e.first)"
        if !(1 <= e.first <= length(starts))
            push!(out, "$at: the file has no line $(e.first), where its definition was recorded")
            continue
        end
        local st, _ = Meta.parse(text, starts[e.first]; raise = false)
        if !(Meta.isexpr(st, :macrocall) && (_is_macro(st, Symbol("@parity")) || _is_macro(st, Symbol("@quarantine"))))
            push!(out, "$at: the line holds no @parity or @quarantine definition, where one was recorded")
            continue
        end
        local def = st.args[end]
        local key = _any_return_key(def, file)
        local allow_any = false
        if e isa QuarantineEntry && key !== nothing
            if any(r -> r[1] == key[1] && r[2] == key[2] && r[3] == key[3], allow)
                push!(seen_allow, key)
                allow_any = true
            end
        end
        local why = _return_fault(def; allow_any = allow_any)
        why === nothing || push!(out, "$at: $why")
    end
    for (rel, fn, param, reason, pin) in allow
        local k = (rel, fn, param)
        local label = isempty(param) ? "$rel $fn()" : "$rel $fn($param, ...)"
        count(r -> r[1] == rel && r[2] == fn && r[3] == param, allow) > 1 &&
            push!(out, "HETEROGENEOUS_RETURNS: duplicate row for $label")
        k in seen_allow ||
            push!(out, "HETEROGENEOUS_RETURNS: stale row $label matches no @quarantine method declaring ::Any")
        isempty(strip(reason)) && push!(out, "HETEROGENEOUS_RETURNS: row $label gives no reason")
        _cited_precedent(pin) === nothing && push!(out, "HETEROGENEOUS_RETURNS: row $label's pin $(repr(pin)) names no precedent(<ecosystem>: <mechanism>)")
    end
    _SOURCE[] = ("", "", Int[])
    isempty(out) || throw(ConstructionViolation("check_typed_returns", join(unique!(out), "; ")))
    return 0
end
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the typed returns' assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics (pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints); Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, runs it over WasmTarget's records and whatever pinned checkout or Julia form that check reads, and the load stops at the first check that fails, its ConstructionViolation listing that check's faults, where dart loops over the enabled rules on each file's AST and its reporter collects every rule's diagnostics and goes on" Base.Val construction_check(::Val{:check_typed_returns})::Int = check_typed_returns(@__MODULE__)

# the parameters of the dart declaration at `anchor`, each Julia's snake name => dart's type as
# written, read from the pinned source: the list that opens after the member's name on the anchor's
# line, split at its top-level commas (a named or optional section's brackets, a default and a
# modifier dropped); nothing for an anchor of no dart declaration with a parameter list
@quarantine pin"pkg/_fe_analyzer_shared/lib/src/parser/parser_impl.dart:1916 Parser.parseFormalParameters" "a dart declaration's parameter types, as dart's parser reads its formal parameters; Julia differs: the parameters are read from the pinned declaration's text, each name with its type" Base.readlines function _dart_params(sdk::String, anchor::String)::Union{Dict{String,String},Nothing}
    local a = parse_anchor(anchor)
    a === nothing || a.pin === :dart || return nothing
    local path = joinpath(sdk, a.file)
    isfile(path) || return nothing
    local lines = get!(() -> readlines(path), _PIN_LINES, path)
    1 <= a.line <= length(lines) || return nothing
    local name = last(split(a.symbol, '.'))
    local paren = findfirst(Regex("\\b\\Q$(name)\\E\\s*(?:<[^()]*>)?\\("), lines[a.line])
    paren === nothing && return nothing
    local text = join(lines[a.line:min(a.line + 40, length(lines))], "\n")[last(paren)+1:end]
    local out = Dict{String,String}()
    local depth = 0
    local start = 1
    local add(piece) = begin
        local ts = filter(t -> !(t in ("required", "covariant", "final", "const")), split(first(split(piece, '=')), r"[\s{}\[\]]+"; keepempty = false))
        length(ts) >= 2 && (out[snake(ts[end])] = join(ts[1:end-1], " "))
    end
    for (i, c) in pairs(text)
        if c in ('(', '<', '[', '{')
            depth += 1
        elseif c in (')', '>', ']', '}')
            depth == 0 && c == ')' && (add(text[start:prevind(text, i)]); return out)
            depth -= 1
        elseif c == ',' && depth == 0
            add(text[start:prevind(text, i)])
            start = nextind(text, i)
        end
    end
    return nothing
end

# ---- the two translators (L216) ----------------------------------------------------------------------

"""
    check_translators(mod, sdk) -> Int

The translators' check (L216). dart decides a type's wasm representation in Translator.translateType and
Translator.translateStorageType (dart2wasm/lib/translator.dart:1044, :1067); every other dart method that
answers a wasm type from a dart type is dart's own, a Translator method or one taking a DartType or Class,
or a code generator's, which answers the type of the value it pushed. A method of `mod` from a Julia type
to a wasm type (one taking a Julia type as a value, `Type`, `DataType`, `Union`, `UnionAll` or `Type{X}`, and
answering a wasm storage or heap type: the return type it declares, read from its lowered code, where
Julia's lowering stores each return through `Core.typeassert(Base.convert(R, v), R)`, else the one Julia's
inference gives its signature) is one of:
- `translate_type` or `translate_storage_type`, anchored at Translator.translateType or
  Translator.translateStorageType, the two that decide;
- a port of dart's own method of that kind: its anchor's pinned declaration answers a wasm type (`w.…`) as a
  method of dart's Translator or of a DartType, InterfaceType or Class parameter (read from `sdk`, the pinned
  checkout, when there is one); a closure, a local function of that declaration of its own name, declared so;
- a code generator: a method taking an AstCodeGenerator, Intrinsifier or InstructionsBuilder, or a closure
  defined in one.
A quarantined definition is never of the kind: Julia-only code maps no Julia type to a wasm type. A method
taking a Julia type whose answer cannot be read refuses (D9). Both translators must exist. Throws a
`ConstructionViolation` listing the rest. The wasm builder's own definitions see no Julia type and are not
read.

precedent(rust: the orphan rule, E0117, an impl of a foreign trait for a foreign type refused where it is
written, so one crate owns each conversion). Julia's differs: no trait owns the mapping and a method may be
written anywhere, so the load reads each method's signature and answer, and the anchor's pinned
declaration licenses a port of dart's own.
"""
@quarantine pin"dart2wasm/lib/translator.dart:1044 Translator.translateType" "dart decides a type's wasm representation in Translator.translateType and translateStorageType alone (dart2wasm/lib/translator.dart:1044 Translator.translateType); Julia lets any method answer a wasm type from a Julia type, so the load reads every recorded method's signature and answer" Base.code_typed_by_type function check_translators(mod::Module, sdk::Union{String,Nothing})::Int
    local out = String[]
    local seen = Set{Symbol}()
    # a parameter holding a Julia type as its value; a code generator's parameter; a wasm type answered
    local type_of_types(@nospecialize(p)) = p isa Type && p !== Union{} && p <: Type
    local emitter(@nospecialize(p)) = p isa Type && p !== Union{} &&
        p <: Union{Dart2Wasm.AstCodeGenerator, Dart2Wasm.Intrinsifier, WasmBuilder.InstructionsBuilder}
    local answers_wasm(@nospecialize(R)) = R isa Type && R !== Union{} &&
        any(T -> T !== Union{} && T !== Nothing && (T <: WasmBuilder.IR.StorageType || T <: WasmBuilder.IR.HeapType), Base.uniontypes(R))
    # the return type a method declares, from its lowered code: each return reads a local stored through
    # Core.typeassert(_, R); nothing where it declares none or leaves R unevaluated (a static parameter)
    local declared(m::Method) = begin
        local ci = try; Base.uncompressed_ast(m); catch; nothing; end
        ci === nothing && return nothing
        local resolve(x) = x isa Core.SSAValue ? resolve(ci.code[x.id]) :
            x isa GlobalRef ? (isdefined(x.mod, x.name) ? getglobal(x.mod, x.name) : nothing) :
            x isa QuoteNode ? x.value :
            Meta.isexpr(x, :call) ? (local f = resolve(x.args[1]); local a = Any[resolve(y) for y in x.args[2:end]];
                any(y -> y === nothing, a) ? nothing : f === Base.getproperty ? getproperty(a...) :
                f === Core.apply_type ? Core.apply_type(a...) : nothing) :
            x isa Expr ? nothing : x
        local found = Set{Any}()
        for st in ci.code
            st isa Core.ReturnNode && isdefined(st, :val) || continue
            local v = st.val isa Core.SSAValue ? ci.code[st.val.id] : st.val
            v isa Core.SlotNumber || return nothing
            local stored = false
            for a in ci.code
                Meta.isexpr(a, :(=)) && a.args[1] == v || continue
                local r = a.args[2] isa Core.SSAValue ? ci.code[a.args[2].id] : a.args[2]
                Meta.isexpr(r, :call) && resolve(r.args[1]) === Core.typeassert || continue
                local t = try; resolve(r.args[3]); catch; nothing; end
                t isa Type || return nothing
                push!(found, t); stored = true
            end
            stored || return nothing
        end
        length(found) == 1 ? only(found) : nothing
    end
    local answer(m::Method) = something(declared(m), try
        local r = only(Base.code_typed_by_type(m.sig; optimize = false))[2]
        r isa Type ? r : nothing
    catch
        nothing
    end, Some(nothing))
    # the dart declaration at an anchor: its return type and its parameters' types, read at the pin
    local dart_signature(anchor::String) = begin
        local a = parse_anchor(anchor)
        (a === nothing || a.pin !== :dart) && return nothing
        local path = joinpath(sdk, a.file)
        isfile(path) || return nothing
        local lines = get!(() -> readlines(path), _PIN_LINES, path)
        1 <= a.line <= length(lines) || return nothing
        local name = last(split(a.symbol, '.'))
        local k = match(Regex("^\\s*(?:@\\w+\\s+)*(?:static\\s+|external\\s+)*(\\S.*?)\\s+(?:get\\s+)?\\Q$(name)\\E\\s*(?:<[^()]*>)?\\("), lines[a.line])
        k === nothing && return nothing
        (String(k[1]), collect(String, values(something(_dart_params(sdk, anchor), Dict{String,String}()))))
    end
    # a local function of the dart declaration at an anchor, by its Julia name: the declaration `w.X name(...)`
    # in its body (to the brace closing it at the declaration's indentation), its return type and parameters' text
    local dart_local(anchor::String, name::Symbol) = begin
        local a = parse_anchor(anchor)
        (a === nothing || a.pin !== :dart) && return nothing
        local path = joinpath(sdk, a.file)
        isfile(path) || return nothing
        local lines = get!(() -> readlines(path), _PIN_LINES, path)
        1 <= a.line <= length(lines) || return nothing
        local close = " "^(length(lines[a.line]) - length(lstrip(lines[a.line]))) * "}"
        for i in a.line+1:length(lines)
            rstrip(lines[i]) == close && break
            local k = match(r"^\s+(w\.[\w.?<>]+)\s+(\w+)\(([^)]*)\)", lines[i])
            k !== nothing && snake(k[2]) == string(name) && return (String(k[1]), [String(k[3])])
        end
        nothing
    end
    _attribute!(mod)
    for e in REGISTRY
        (e isa ParityEntry || e isa QuarantineEntry) && _within(e.mod, mod) && !_within(e.mod, WasmBuilder) || continue
        e isa ParityEntry && !e.ported && continue
        # a method is the definition's own (its function's, or a keyword method's body `#f#N`) or a closure in it
        local own(m) = (local c = Base.unwrap_unionall(m.sig).parameters[1];
            isdefined(m.module, m.name) && typeof(getfield(m.module, m.name)) === c)
        # its parameters past the callee, a keyword body's callee (its function or type) dropped
        local params(m) = begin
            local ps = Any[Base.unwrap_unionall(m.sig).parameters[2:end]...]
            local kw = match(r"^#([^#]+)#\d+$", string(m.name))
            if kw !== nothing && isdefined(m.module, Symbol(kw[1]))
                local F = getfield(m.module, Symbol(kw[1]))
                local k = findfirst(p -> p === typeof(F) || p === Type{F}, ps)
                k === nothing || deleteat!(ps, k)
            end
            ps
        end
        local entry_emits = any(m -> own(m) && any(emitter, params(m)), e.methods)
        for m in e.methods
            # a keyword call's sorter answers its body's answer, the `#f#N` method read here
            (m.name === :kwcall || Base.unwrap_unionall(m.sig).parameters[1] === typeof(Core.kwcall)) && continue
            local ps = params(m)
            any(type_of_types, ps) || continue
            (own(m) ? any(emitter, ps) : entry_emits) && continue
            local R = answer(m)
            local at = "$(basename(string(m.file))):$(m.line) $(m.name)"
            if R === nothing
                push!(out, "$at takes a Julia type and its answer cannot be read (no declared return type, no inferred one)")
                continue
            end
            answers_wasm(R) || continue
            if e isa QuarantineEntry
                push!(out, "$at answers $R from a Julia type in Julia-only code: a Julia type's wasm type is translate_type's or translate_storage_type's")
                continue
            end
            local name = Symbol(match(r"^#?([^#]+)", string(m.name))[1])
            local core = name === :translate_type ? "Translator.translateType" : name === :translate_storage_type ? "Translator.translateStorageType" : nothing
            if core !== nothing && own(m)
                endswith(e.anchor, " " * core) || push!(out, "$at is a translator not anchored at dart's $core ($(e.anchor))")
                push!(seen, name)
                continue
            end
            sdk === nothing && continue
            # a closure ports a local function of its definition's dart declaration, the one of its name
            local sig = own(m) ? dart_signature(e.anchor) : dart_local(e.anchor, m.name)
            local licensed = sig !== nothing && startswith(sig[1], "w.") &&
                (startswith(last(split(e.anchor, ' ')), "Translator.") || any(t -> occursin(r"\b(DartType|InterfaceType|Class)\b", t), sig[2]))
            licensed || push!(out, "$at answers $R from a Julia type, and its anchor's dart declaration ($(e.anchor)$(own(m) ? "" : ", its local function $(m.name)"), $(sig === nothing ? "none read" : "answering " * sig[1])) is no dart method answering a wasm type from a dart type")
        end
    end
    for name in (:translate_type, :translate_storage_type)
        name in seen || push!(out, "no $name: a Julia type's wasm type is translate_type's and translate_storage_type's")
    end
    empty!(_PIN_LINES)
    isempty(out) || throw(ConstructionViolation("check_translators", join(out, "; ")))
    return 0
end
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the translators' assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics (pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints); Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, runs it over WasmTarget's records and the pinned checkout, and the load stops at the first check that fails, its ConstructionViolation listing that check's faults, where dart loops over the enabled rules on each file's AST and its reporter collects every rule's diagnostics and goes on" Base.Val construction_check(::Val{:check_translators})::Int = check_translators(@__MODULE__, _pin_sdk())

# why the dart class at `anchor` does not declare `field` (a Julia field name) nullable, or nothing
# when it does: a member at column 2 of the class's body, or of a class it extends or mixes in (a
# struct holds its dart superclasses' fields), declaring the field whose snake name it is, its type
# ending in `?`
@quarantine pin"pkg/analyzer/lib/src/dart/element/type_system.dart:1239 TypeSystemImpl.isNullable" "whether a dart field is nullable, its type T?, as dart's type system answers it; Julia differs: the field's type is read from the pinned class body's text" Base.readlines function _dart_nullable(sdk::String, anchor::String, field::Symbol)::Union{String,Nothing}
    local a = something(parse_anchor(anchor))
    local path = joinpath(sdk, a.file)
    isfile(path) || return "the pin has no $(a.file)"
    local lines = get!(() -> readlines(path), _PIN_LINES, path)
    local pkgdir = a.unit[1:findfirst('/', a.unit)]
    # a class or mixin of the anchor's package, by name (a mixin's fields are its holders'): its
    # file's lines and declaration line, or nothing
    local decl_line(ls, name) = something(findfirst(l -> (local d = match(DART_DECL_RX, l); d !== nothing && d[1] == name &&
                                                         occursin(r"\b(?:class|mixin)\b", l)), ls), 0)
    local find(name) = begin
        local i = decl_line(lines, name)
        i == 0 || return (lines, i)
        for d in DART_FILES
            startswith(d, pkgdir) || continue
            local p = joinpath(sdk, "pkg", d)
            local ls = get!(() -> readlines(p), _PIN_LINES, p)
            local k = decl_line(ls, name)
            k == 0 || return (ls, k)
        end
        nothing
    end
    local declared(ls, ln, depth) = begin
        for j in ln+1:length(ls)
            local l = ls[j]
            startswith(l, "}") && break
            startswith(l, "  ") && !startswith(l, "   ") || continue
            # dart-format breaks a field whose type is long before its name: the name alone on its line,
            # the type ending on the line above (code_generator.dart:5208 SwitchInfo.dynamicTypeGuard)
            local bare = match(r"^  ([A-Za-z_$][\w$]*)\s*(?:;|=(?![=>]))", l)
            if bare !== nothing && snake(bare[1]) == string(field)
                return endswith(rstrip(ls[j-1]), "?") ? nothing : "dart declares $(bare[1]) after $(strip(ls[j-1])), not nullable (line $j)"
            end
            for d in eachmatch(r"([^\s(]+)\s+([A-Za-z_$][\w$]*)\s*(?:;|=(?![=>]))", l)
                snake(d[2]) == string(field) || continue
                return endswith(d[1], "?") ? nothing : "dart declares $(d[2]) as $(d[1]), not nullable (line $j)"
            end
        end
        depth < 8 || return "the dart class declares no field $(field)"
        for sup in _dart_supers(ls, ln)
            local w = find(sup)
            w === nothing && continue
            local why = declared(w[1], w[2], depth + 1)
            why == "the dart class declares no field $(field)" || return why
        end
        return "the dart class declares no field $(field)"
    end
    return declared(lines, a.line, 0)
end

# why the C++ class at an LLVM `anchor` does not declare `field` (a Julia field name) a pointer, or
# nothing when it does: a member at column 2 of the class's body declaring the field whose snake name
# it is, `T *Name`, the one C++ type that may be null
@quarantine pin"llvm/lib/CodeGen/MachineBasicBlock.cpp:1007 MachineBasicBlock::getFallThrough" "whether a C++ member may be null, a pointer type, as getFallThrough returns a null pointer where there is no fall-through; Julia differs: the member's type is read from the pinned class body's text" Base.readlines function _cpp_nullable(llvm::String, anchor::String, field::Symbol)::Union{String,Nothing}
    local c = something(parse_anchor(anchor))
    local path = joinpath(llvm, c.file)
    isfile(path) || return "the llvm pin has no $(c.file)"
    local lines = get!(() -> readlines(path), _PIN_LINES, path)
    for j in c.line+1:length(lines)
        local l = lines[j]
        startswith(l, "};") && break
        startswith(l, "  ") && !startswith(l, "   ") || continue
        local d = match(r"^\s+(?:const\s+)?[\w:<>, ]+?(\*?)\s*\b([A-Za-z_]\w*)\s*(?:;|=[^=])", l)
        d !== nothing && snake(d[2]) == string(field) || continue
        return d[1] == "*" ? nothing : "C++ declares $(d[2]) a value, not a pointer (line $j)"
    end
    return "the C++ class declares no field $field"
end

"""
    check_typed_fields(mod, sdk) -> Int

The typed fields' check: no field of a struct a `@parity` definition of `mod` declares holds `Any`,
anywhere in its type; a field that may hold `nothing` is one the dart class declares `T?`, read from
`sdk`, the pinned checkout, when there is one. Throws a `ConstructionViolation` listing the rest.

precedent(typescript: strictNullChecks; dart: sound null safety). Julia's differs: a field may hold
Any or nothing by its declared type alone, so the load reads each field type and the pinned class.
"""
@quarantine pin"pkg/linter/lib/src/rules/type_annotate_public_apis.dart:62 _Visitor.visitFieldDeclaration" "every ported struct's field typed, as dart's type_annotate_public_apis lint reports an untyped field; Julia differs: Julia's field types may hold Any or nothing, so the load reads every ported struct and refuses a field whose type dart's declaration does not give" Base.fieldcount function check_typed_fields(mod::Module, sdk::Union{String,Nothing})::Int
    local out = String[]
    for e in REGISTRY
        e isa ParityEntry && e.declares && _within(e.mod, mod) || continue
        for n in e.names
            isdefined(e.mod, n) || continue
            local S = getglobal(e.mod, n)
            local tvars = _struct_tvars(S)
            local T = Base.unwrap_unionall(S)
            T isa DataType && isstructtype(T) && !isabstracttype(T) || continue
            # by index, one loop for every struct: zipping each struct's field-type tuple compiled a
            # specialization per struct, 5.5 s of compilation over the skeleton's 561 declarations
            for i in 1:fieldcount(T)
                local f = fieldname(T, i)::Symbol
                local F = fieldtype(T, i)
                _mentions_any(F, tvars) && push!(out, "$n.$f holds Any ($F; $(e.anchor))")
                local cpin = something(parse_anchor(e.anchor)).pin
                local isllvm = cpin in (:llvm, :julia)
                local llvm = isllvm ? _c_pin_checkout(cpin) : nothing
                if F isa Union && Nothing <: F && (isllvm ? llvm !== nothing : sdk !== nothing)
                    local why = isllvm ? _cpp_nullable(something(llvm), e.anchor, f) : _dart_nullable(sdk, e.anchor, f)
                    why === nothing || push!(out, "$n.$f may hold nothing, but $why ($(e.anchor))")
                end
            end
        end
    end
    empty!(_PIN_LINES)
    isempty(out) || throw(ConstructionViolation("check_typed_fields", join(out, "; ")))
    return 0
end
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the typed fields' assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics (pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints); Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, runs it over WasmTarget's records and whatever pinned checkout or Julia form that check reads, and the load stops at the first check that fails, its ConstructionViolation listing that check's faults, where dart loops over the enabled rules on each file's AST and its reporter collects every rule's diagnostics and goes on" Base.Val construction_check(::Val{:check_typed_fields})::Int = check_typed_fields(@__MODULE__, _pin_sdk())
