# ---- each model instance names the src definitions it models (dev/CHARTER.md C8, K8.2) -------------------
# A dev/formal/MC*.tla names each definition it models on a line of its own at column 0,
# `\* implements: src/julia/nir.jl build_nir`: a TLA+ comment, the path of a file under the repository, a space and
# a binding one of that file's checked definitions makes (the names @parity and @quarantine record, src/julia/
# parity.jl _defines). K8.1 (check_formal_anchors, src/julia/parity.jl) reads each anchor from src to its model; this
# reads the other way, from the model to src, so a model of nothing, or of a definition since renamed, moved or
# deleted, refuses the load at its line. An instance that models code src does not hold yet is listed in
# dev/formal/implements_unported.txt, exactly: its lines name the definition it was written against (WT1's, under
# legacy/), and the list only shrinks.

# the definitions an MC module names, read from its text: each `\* implements: <file> <name>` line as its file, name
# and line number; a line that begins as one (a `\*` comment whose first word is `implements`) but does not read so
# as its text and line number
@quarantine pin"pkg/analyzer/lib/src/ignore_comments/ignore_info.dart:86 IgnoreInfo" "an instance's implements lines are read from its comments, as dart's analyzer reads each `// ignore:` comment of a unit into its IgnoreInfo (pkg/analyzer/lib/src/ignore_comments/ignore_info.dart:86 IgnoreInfo); Julia differs: the unit is a TLA+ module of dev/formal read as text line by line, a comment is TLA+'s `\\*` to the line's end, and a comment that begins as an implements line but does not read as one is returned to be refused, where dart drops an ignore comment it cannot read" Base.eachline function _tla_implements(path::String)::Tuple{Vector{Tuple{String,String,Int}},Vector{Tuple{String,Int}}}
    local good = Tuple{String,String,Int}[]
    local bad = Tuple{String,Int}[]
    for (ln, line) in enumerate(eachline(path))
        occursin(r"^\s*\\\*\s*implements\b", line) || continue
        local m = match(r"^\\\* implements: ([A-Za-z0-9_][A-Za-z0-9_./-]*\.[A-Za-z]+) ([A-Za-z_][A-Za-z0-9_!]*)$", line)
        m === nothing ? push!(bad, (line, ln)) : push!(good, (String(m.captures[1]), String(m.captures[2]), ln))
    end
    return (good, bad)
end

# the names the checked definitions of `mod` and its submodules bind, by the path of their file under the
# repository `root` (`/`-separated): REGISTRY's own record of each @parity and @quarantine definition, the one
# place src's definitions are listed with their files
@quarantine pin"julia/base/docs/Docs.jl:77 meta" "the bindings each file's checked definitions make, read from the registry of checked definitions, as Julia's Docs keeps each module's table of documented bindings; Julia differs: the table is keyed by the definition's file under the repository, the path a model's implements line names, where Docs keys a binding by its module" Base.relpath function _checked_bindings(mod::Module, root::String)::Dict{String,Set{Symbol}}
    local out = Dict{String,Set{Symbol}}()
    for e in REGISTRY
        _within(e.mod, mod) || continue
        local rel = replace(relpath(string(e.file), root), '\\' => '/')
        union!(get!(Set{Symbol}, out, rel), e.names)
    end
    return out
end

"""
    check_formal_implements(src, defined, unported) -> Int

C8's K8.2: every model instance of the repository at `dirname(src)`, each `dev/formal/MC*.tla`, names the
definitions it models, one `\\* implements: <file> <name>` line each (_tla_implements), and each resolves: `<file>`
lies under src and `<name>` is a binding one of its checked definitions makes (`defined`, by file:
_checked_bindings). An instance `unported` lists (dev/formal/implements_unported.txt) still names its definitions,
but where src does not hold them yet, so its lines are not resolved; it refuses once every line resolves, as does a
listed instance dev/formal no longer holds, so the list only shrinks (D20). A line that begins as an implements line
but does not read as one refuses too. Throws a `ConstructionViolation` listing each, at its file and line.

precedent(rust: kani's `#[kani::proof_for_contract(f)]`, the proof harness naming the function it verifies, which the
compiler resolves, so a harness of a function since deleted fails to build; dart: the analyzer resolves every
reference written in a doc comment to its declaration). Julia differs: the harness is a TLA+ module, which no Julia
tool reads, so the load reads its comment and resolves the name in the registry of checked definitions.
"""
@quarantine pin"pkg/analyzer/lib/src/dart/resolver/comment_reference_resolver.dart:29 CommentReferenceResolver.resolve" "every model instance's implements line resolves in src, as dart's analyzer resolves each reference written in a doc comment to its declaration (pkg/analyzer/lib/src/dart/resolver/comment_reference_resolver.dart:29 CommentReferenceResolver.resolve); Julia differs: the reference is written in a TLA+ module of dev/formal and names a file and a binding of src, resolved in the registry of checked definitions, and one that does not resolve refuses the load where dart reports nothing" Base.readdir function check_formal_implements(src::String, defined::Dict{String,Set{Symbol}}, unported::Vector{String})::Int
    local root = dirname(rstrip(src, ['/', '\\']))
    local dir = joinpath(root, "dev", "formal")
    isdir(dir) || throw(ConstructionViolation("check_formal_implements", "dev/formal: no directory of models beside src, whose instances name the definitions they model"))
    local mods = sort!(String[f[1:end-4] for f in readdir(dir) if startswith(f, "MC") && endswith(f, ".tla")])
    local out = String[]
    for u in unported
        u in mods || push!(out, "dev/formal/implements_unported.txt $u: dev/formal holds no $u.tla; delete its line")
    end
    for m in mods
        local lines, bad = _tla_implements(joinpath(dir, m * ".tla"))
        for (text, ln) in bad
            push!(out, "dev/formal/$m.tla:$ln $(repr(first(text, 60))): no implements line, `\\* implements: <file> <name>` at column 0, a file of the repository and a binding its checked definitions make")
        end
        if isempty(lines)
            isempty(bad) && push!(out, "dev/formal/$m.tla: names no definition it models, no `\\* implements: <file> <name>` line")
            continue
        end
        local faults = Tuple{Int,String,String,Union{String,Nothing}}[(ln, f, n,
            !startswith(f, "src/") ? "$f is no file under src" :
            !haskey(defined, f) ? "src has no checked definition in $f" :
            Symbol(n) in defined[f] ? nothing : "no checked definition of $f binds $n") for (f, n, ln) in lines]
        if m in unported
            all(x -> x[4] === nothing, faults) &&
                push!(out, "dev/formal/$m.tla: every implements line resolves in src, so dev/formal/implements_unported.txt lists it no longer; delete its line")
        else
            for (ln, f, n, why) in faults
                why === nothing || push!(out, "dev/formal/$m.tla:$ln $f $n: $why")
            end
        end
    end
    isempty(out) || throw(ConstructionViolation("check_formal_implements", join(out, "; ")))
    return 0
end

# the model instances' assertion (C8, K8.2): run at every load, the models being files of this repository, not of a
# pinned checkout, so no pin gates it; each instance and the list are include dependencies, so a model edited, added
# or removed makes the package image stale and the check runs again. precedent(rust: kani's
# #[kani::proof_for_contract(f)], the harness naming the function the compiler resolves). Julia differs: no attribute
# names a model's definition, so the instance's comment is read at load and resolved in the registry
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the model instances' assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics (pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints); Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, runs it over WasmTarget's records and whatever pinned checkout or Julia form that check reads, and the load stops at the first check that fails, its ConstructionViolation listing that check's faults, where dart loops over the enabled rules on each file's AST and its reporter collects every rule's diagnostics and goes on" Base.include_dependency function construction_check(::Val{:check_formal_implements})::Int
    local root = dirname(rstrip(SRC, ['/', '\\']))
    local dir = joinpath(root, "dev", "formal")
    local list = joinpath(dir, "implements_unported.txt")
    if isdir(dir)
        include_dependency(dir; track_content = true)
        for f in readdir(dir)
            (startswith(f, "MC") && endswith(f, ".tla")) && include_dependency(joinpath(dir, f); track_content = true)
        end
        isfile(list) && include_dependency(list; track_content = true)
    end
    return check_formal_implements(SRC, _checked_bindings(@__MODULE__, root), _quarantine_debt(list))
end
