# ---- each model instance names the definitions it models (dev/CHARTER.md C8, K8.2) -----------------------
# A dev/formal/MC*.tla names each definition it models on a line of its own at column 0,
# `\* implements: src/julia/nir.jl build_nir` (or `dev/climb/measure.py julia_slot` for a live climb-driver
# model): a TLA+ comment, the path of a file under the repository, a space and a binding one of that file's
# checked definitions makes (the names @parity and @quarantine record, src/julia/parity.jl _defines) or a Python
# `def <name>` of dev/climb/<file>.py. K8.1 (check_formal_anchors, src/julia/parity.jl) reads each anchor from
# src to its model; this reads the other way, from the model to src/dev/climb, and checks that every base *.tla
# model has at least one *Broken.cfg variant, so a model of nothing, of a renamed/deleted definition, or with no
# Broken variant refuses the load at its line.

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

# Python `def <name>(` declarations in a dev/climb/*.py file, used to resolve live driver models (e.g. MeasureLocks)
@quarantine pin"pkg/analyzer/lib/src/ignore_comments/ignore_info.dart:86 IgnoreInfo" "a dev/climb Python driver file's function names are scanned from its text so live driver models resolve without an allowlist, as dart's analyzer scans comment directives line by line (pkg/analyzer/lib/src/ignore_comments/ignore_info.dart:86 IgnoreInfo); Julia differs: the target file is Python, which no Julia parser reads, so each `def <name>(` line is extracted directly" Base.eachline function _py_defs(path::String)::Set{String}
    local out = Set{String}()
    for line in eachline(path)
        local m = match(r"^\s*def\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(", line)
        m === nothing || push!(out, String(m.captures[1]))
    end
    return out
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
    check_formal_implements(src, defined) -> Int

C8's K8.2: every model instance of the repository at `dirname(src)`, each `dev/formal/MC*.tla`, names the
definitions it models, one `\\* implements: <file> <name>` line each (_tla_implements), and each resolves with no
allowlist: either `<file>` lies under `src/` and `<name>` is a binding one of its checked definitions makes
(`defined`, by file: _checked_bindings), or `<file>` is a live driver file `dev/climb/<file>.py` that exists on disk
and defines `def <name>(`. Every base `dev/formal/*.tla` model (non-`MC*.tla`) must also be covered by at least one
`dev/formal/MC*Broken.cfg` variant (paired by `dev/formal/run_tlc.sh`'s rule and transitive `EXTENDS`). A line that
begins as an implements line but does not read as one refuses too. Throws a `ConstructionViolation` listing each, at
its file and line.

precedent(rust: kani's `#[kani::proof_for_contract(f)]`, the proof harness naming the function it verifies, which the
compiler resolves, so a harness of a function since deleted fails to build; dart: the analyzer resolves every
reference written in a doc comment to its declaration). Julia differs: the harness is a TLA+ module, which no Julia
tool reads, so the load reads its comment and resolves the name in the registry of checked definitions (or on disk
for a dev/climb Python driver).
"""
@quarantine pin"pkg/analyzer/lib/src/dart/resolver/comment_reference_resolver.dart:29 CommentReferenceResolver.resolve" "every model instance's implements line resolves in src or dev/climb and every base model has a Broken cfg, as dart's analyzer resolves each reference written in a doc comment to its declaration (pkg/analyzer/lib/src/dart/resolver/comment_reference_resolver.dart:29 CommentReferenceResolver.resolve); Julia differs: the reference is written in a TLA+ module of dev/formal and names a file and a binding of src (resolved in the registry of checked definitions) or a def of dev/climb/*.py (resolved on disk), and one that does not resolve or a base model lacking a Broken cfg refuses the load where dart reports nothing" Base.readdir function check_formal_implements(src::String, defined::Dict{String,Set{Symbol}})::Int
    local root = dirname(rstrip(src, ['/', '\\']))
    local dir = joinpath(root, "dev", "formal")
    isdir(dir) || throw(ConstructionViolation("check_formal_implements", "dev/formal: no directory of models beside src, whose instances name the definitions they model"))
    local files = sort!(readdir(dir))
    local mods = String[f[1:end-4] for f in files if startswith(f, "MC") && endswith(f, ".tla")]
    local bases = String[f[1:end-4] for f in files if !startswith(f, "MC") && endswith(f, ".tla")]
    local out = String[]
    local py_cache = Dict{String,Set{String}}()
    for m in mods
        local lines, bad = _tla_implements(joinpath(dir, m * ".tla"))
        for (text, ln) in bad
            push!(out, "dev/formal/$m.tla:$ln $(repr(first(text, 60))): no implements line, `\\* implements: <file> <name>` at column 0, a file of the repository and a binding its checked definitions make")
        end
        if isempty(lines)
            isempty(bad) && push!(out, "dev/formal/$m.tla: names no definition it models, no `\\* implements: <file> <name>` line")
            continue
        end
        for (f, n, ln) in lines
            local why::Union{String,Nothing} = if startswith(f, "src/")
                !haskey(defined, f) ? "src has no checked definition in $f" :
                Symbol(n) in defined[f] ? nothing : "no checked definition of $f binds $n"
            elseif startswith(f, "dev/climb/") && endswith(f, ".py")
                local py = joinpath(root, f)
                if !isfile(py)
                    "$f does not exist"
                else
                    local defs = get!(() -> _py_defs(py), py_cache, f)
                    n in defs ? nothing : "$f defines no def $n"
                end
            else
                "$f is no file under src or dev/climb"
            end
            why === nothing || push!(out, "dev/formal/$m.tla:$ln $f $n: $why")
        end
    end
    # every base *.tla model has at least one *Broken.cfg variant (paired by run_tlc.sh's rule and transitive EXTENDS)
    local broken_covered = Set{String}()
    for f in files
        (startswith(f, "MC") && endswith(f, "Broken.cfg")) || continue
        local name = f[1:end-4]
        local inst = name[1:end-6]
        if !(inst in mods)
            local pre = filter(m -> startswith(inst, m), mods)
            inst = isempty(pre) ? "" : pre[argmax(length.(pre))]
        end
        inst in mods || continue
        local seen = Set{String}()
        _tla_definitions(dir, inst, seen)
        union!(broken_covered, seen)
    end
    for b in bases
        b in broken_covered || push!(out, "dev/formal/$b.tla: has no *Broken.cfg variant")
    end
    isempty(out) || throw(ConstructionViolation("check_formal_implements", join(out, "; ")))
    return 0
end

# the model instances' assertion (C8, K8.2): run at every load, the models being files of this repository, not of a
# pinned checkout, so no pin gates it; every dev/formal/*.tla, dev/formal/MC*.cfg, and referenced dev/climb/*.py is an
# include dependency, so a model, cfg, or driver file edited, added or removed makes the package image stale and the
# check runs again. precedent(rust: kani's #[kani::proof_for_contract(f)], the harness naming the function the compiler
# resolves). Julia differs: no attribute names a model's definition, so the instance's comment is read at load and
# resolved in the registry (or on disk for dev/climb/*.py)
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the model instances' assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics (pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints); Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, runs it over WasmTarget's records and whatever pinned checkout or Julia form that check reads, and the load stops at the first check that fails, its ConstructionViolation listing that check's faults, where dart loops over the enabled rules on each file's AST and its reporter collects every rule's diagnostics and goes on" Base.include_dependency function construction_check(::Val{:check_formal_implements})::Int
    local root = dirname(rstrip(SRC, ['/', '\\']))
    local dir = joinpath(root, "dev", "formal")
    if isdir(dir)
        include_dependency(dir; track_content = true)
        for f in readdir(dir)
            if endswith(f, ".tla") || (startswith(f, "MC") && endswith(f, ".cfg"))
                local path = joinpath(dir, f)
                include_dependency(path; track_content = true)
                if startswith(f, "MC") && endswith(f, ".tla")
                    local lines, _ = _tla_implements(path)
                    for (rel, _, _) in lines
                        if startswith(rel, "dev/climb/") && endswith(rel, ".py")
                            local py = joinpath(root, rel)
                            isfile(py) && include_dependency(py; track_content = true)
                        end
                    end
                end
            end
        end
    end
    return check_formal_implements(SRC, _checked_bindings(@__MODULE__, root))
end
