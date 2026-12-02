# ============================================================================
# parity_ratchet.jl — the machine checks of dev/CHARTER.md, the definition of done: every
# lock and ratchet, and the per-clause status the run prints last.
#
# Makes "clean up as you go" MECHANICAL: every structural-disease metric from the
# 2026-07-01 census is counted here with a precise pattern and compared against the
# committed baseline (dev/parity_baseline.toml).
#
#   RATCHET metrics may only go DOWN.  count > baseline  ⇒  FAIL.
#   LOCKS pass only at 0.               count != 0       ⇒  FAIL (A3P9).
#   The baseline holds exactly the ratchets: a ratchet with no baseline line, or a
#   baseline key that names no ratchet                   ⇒  FAIL (A12P5).
#
# When a commit legitimately lowers a count, tighten the baseline IN THE SAME COMMIT:
#     WT_RATCHET_UPDATE=1 julia --project=. test/parity_ratchet.jl
# (update mode still FAILS on any increase — a ratchet never loosens; a ratchet at 0 becomes a
# lock by moving its definition from METRICS to LOCKS, and the baseline records ratchets only:
# update mode rewrites it with every ratchet's count, recording a new one and dropping a key
# that names none, a reviewable diff).
#
# Run standalone (seconds, exit 0/1):   julia --project=. test/parity_ratchet.jl
# Also included by runtests.jl as a @testset, on the shard its _wt_qa dealing gives it.
# ============================================================================
module ParityRatchet

# NO deps (not even stdlib TOML — the test env doesn't declare it; a `using TOML` here
# LoadError'd shard 0 inside Pkg.test). The baseline is a flat TOML-shaped file of
# `[section]` + `key = int` lines; the two 10-line helpers below read/write exactly that.

const ROOT = normpath(joinpath(@__DIR__, ".."))
# test/corpus_loader.jl, the one reader of the corpus's groups and labels (dev/climb/HILL.md, the corpus): its module
# CorpusLoader, defined here as the ratchet loads (it runs nothing at include)
include(joinpath(ROOT, "test", "corpus_loader.jl"))
# this julia's header for dev/cache_key.sh, its one definition (julia_header): every verdict the ratchet keys
# its own process computes, so it passes its header as the script's argument, one julia start saved per key
# (~0.3 s each), never through the environment (A83S8)
include(joinpath(ROOT, "dev", "julia_header.jl"))
const SRC = joinpath(ROOT, "src")
const BASELINE_PATH = joinpath(ROOT, "dev", "parity_baseline.toml")


# Each file is read once per run: the locks read the tree as it is when the run starts, and ~200
# of them walking src/ line by line read every file ~40 times (the landing check's minute, dev/check.sh).
const _LINES = Dict{String,Vector{String}}()
_file_lines(path::AbstractString)::Vector{String} = get!(() -> readlines(path), _LINES, String(path))

# Minimal reader for the baseline's `[section]` / `key = int` shape (TOML-compatible subset).
function _read_baseline(path::String)::Dict{String,Dict{String,Int}}
    out = Dict{String,Dict{String,Int}}()
    isfile(path) || return out
    section = ""
    for line in eachline(path)
        s = strip(line)
        (isempty(s) || startswith(s, "#")) && continue
        if (m = match(r"^\[(\w+)\]$", s)) !== nothing
            section = m.captures[1]
            out[section] = get(out, section, Dict{String,Int}())
        # Accept TOML inline comments.  Without this, an annotated baseline entry is
        # omitted and its ratchet reported MISSING. A key before any `[section]` is kept
        # under "" so that run() reports it as naming no ratchet (A12P5).
        elseif (m = match(r"^(\w+)\s*=\s*(\d+)(?:\s+#.*)?$", s)) !== nothing
            local d = get!(out, section, Dict{String,Int}())
            # a key twice would keep its last line, so a second, larger line would loosen its
            # ratchet silently (TOML forbids it): refused, as the run refuses a STRAY key (A13P18)
            haskey(d, m.captures[1]) && error("$(path): [$(section)] $(m.captures[1]) appears twice; delete one line")
            d[m.captures[1]] = parse(Int, m.captures[2])
        end
    end
    return out
end

# the ratchets' values only: a lock's value is 0 by definition (A3P9), so none is recorded
function _write_baseline(path::String, metrics::Dict{String,Int})
    open(path, "w") do io
        println(io, "# dev/parity_baseline.toml — enforced by test/parity_ratchet.jl.")
        println(io, "# RATCHETS only: counts may only DECREASE. A lock passes only at 0 and is not recorded.")
        println(io, "# Tighten via: WT_RATCHET_UPDATE=1 julia --project=. test/parity_ratchet.jl")
        for (name, d) in (("metrics", metrics),)
            println(io, "\n[", name, "]")
            for k in sort!(collect(keys(d)))
                println(io, k, " = ", d[k])
            end
        end
    end
end


# ---- R30/R31 (Phase 12.I): parser-based, not regex-based ---------------------
# Both walk Meta.parseall's AST rather than grep patterns: a return-type
# annotation or a field's declared type can span lines, hide behind a `where`
# clause, or sit inside a macrocall — none of which a line-oriented regex sees
# reliably. Shared by R30 and R31 below.


# Prose files are read line-ending-agnostic: a Windows checkout may carry CRLF, and a check
# that silently parses nothing there is a check that silently passes or fails by platform.
_text(path::String)::String = replace(read(path, String), "\r\n" => "\n")
_lines(path::String)::Vector{String} = String.(split(chomp(_text(path)), '\n'))
# the smoke cases as the locks read them: the driver, test/smoke.jl, and its corpus, test/smoke_corpus.jl
_smoke_text()::String = _text(joinpath(ROOT, "test", "smoke.jl")) * "\n" * _text(joinpath(ROOT, "test", "smoke_corpus.jl"))

# ---- dev/CHARTER.md support --------------------------------------------------
const CHARTER_PATH = joinpath(ROOT, "dev", "CHARTER.md")


"""
    unconsumed_files_outside_src() -> Vector{String}

Tracked files outside `src/` that nothing consumes (dev/CHARTER.md C9): a file is consumed
when a tracked file that is not prose names it (a `.md` only by its full path; the plan,
the history and the changelog name files without consuming them), when a loader walks its
directory, or when it is a repository convention file or a directory's README.
"""
function unconsumed_files_outside_src()::Vector{String}
    local files = String.(split(readchomp(Cmd(`git ls-files`; dir=ROOT)), '\n'))
    local texts = Dict(f => _text(joinpath(ROOT, f)) for f in files if isfile(joinpath(ROOT, f)))
    return unconsumed_files(files, texts)
end

# L130's rule over a file list and the files' texts: the files outside src/ that nothing consumes
function unconsumed_files(files::AbstractVector{<:AbstractString}, texts::AbstractDict)::Vector{String}
    convention = Set(["Project.toml", "LICENSE.md", "CHANGELOG.md", "AGENTS.md",
        ".gitignore", ".gitattributes", "release-please-config.json",
        ".release-please-manifest.json", "docs/Project.toml", "docs/input.css"])
    # directories a loader walks, each with the files that loader consumes: run_tlc.sh (the
    # models and their instances), the docs site's file routing, Pkg's [extensions], GitHub Actions,
    # test/src_tests.jl (every test of ported code), test/corpus_loader.jl (every unit a landing added,
    # test/corpus/<slug>.jl, in git's order: no file names a unit),
    # and Pkg's loading of legacy/, WT1 as its own package (its module file, its [extensions]). Anything else in them is consumed by nothing.
    walked = ("dev/formal/" => r"\.(tla|cfg)$", "docs/src/" => r"", "ext/" => r"\.jl$", ".github/workflows/" => r"\.ya?ml$",
              "test/src/" => r"\.jl$", "test/corpus/" => r"\.jl$", "legacy/" => r"")
    not_consumers = Set(["dev/MARCH.md", "dev/HISTORY.md", "CHANGELOG.md"])
    local consumers = [(g, t) for (g, t) in texts if !(g in not_consumers)]
    bad = String[]
    for f in files
        startswith(f, "src/") && continue
        (f in convention || basename(f) == "README.md" ||
         any(((d, rx),) -> startswith(f, d) && occursin(rx, f), walked)) && continue
        needle = endswith(f, ".md") ? f : basename(f)
        any(((g, t),) -> g != f && !endswith(g, ".md") && occursin(needle, t), consumers) || push!(bad, f)
    end
    return bad
end

# L130's negative test: planted file lists and texts each answer as stated
function unconsumed_negatives_missed()::Vector{String}
    local cases = [("a file a script names", ["dev/a.sh", "dev/data.txt"], Dict("dev/a.sh" => "cat dev/data.txt\n# names a.sh too: a.sh", "dev/data.txt" => "x"), 1),
                   ("a file nothing names", ["dev/orphan.txt", "dev/a.sh"], Dict("dev/orphan.txt" => "x", "dev/a.sh" => "echo"), 2),
                   ("a .md named by its basename only", ["dev/NOTES.md", "dev/a.sh", "dev/b.sh"], Dict("dev/NOTES.md" => "n", "dev/a.sh" => "see NOTES.md; b.sh", "dev/b.sh" => "a.sh"), 1),
                   ("a .md named by its path", ["dev/NOTES.md", "dev/a.sh", "dev/b.sh"], Dict("dev/NOTES.md" => "n", "dev/a.sh" => "see dev/NOTES.md; b.sh", "dev/b.sh" => "a.sh"), 0),
                   ("a file named only by the plan", ["dev/x.txt", "dev/MARCH.md"], Dict("dev/x.txt" => "x", "dev/MARCH.md" => "x.txt"), 2),
                   ("a file named only by prose", ["dev/x.txt", "dev/P.md"], Dict("dev/x.txt" => "x", "dev/P.md" => "x.txt"), 2),
                   ("walked, convention, README and src", ["test/src/t.jl", "dev/formal/M.tla", "Project.toml", "docs/README.md", "src/a.jl"], Dict{String,String}(), 0),
                   ("a walked directory's other file", ["test/src/notes.txt"], Dict{String,String}(), 1)]
    local out = String[]
    for (what, files, texts, want) in cases
        length(unconsumed_files(files, texts)) == want || push!(out, "negative missed: $what")
    end
    return out
end


"""
Why AGENTS.md is not current and lean — dev/CHARTER.md C0. It is the one agent-instructions
file (a CLAUDE.md beside it is a second, drifting copy); it holds only timeless rules and
pointers, so it is short, everything it names exists, and it carries no status vocabulary
(dates, phase names, "currently"/"as of"/"remaining" — status lives in dev/MARCH.md and in
this harness's output, where it is measured instead of remembered).
"""
# AGENTS.md's size (A33E6): its hand-written lines, the ledger block's two markers among them, at most
# AGENTS_HAND_CAP; the block at most one line per requirement of dev/LEDGER.md; so the whole at
# most AGENTS_HAND_CAP plus one line per requirement, a bound that grows with the ledger and still
# shows a stale or duplicated row
const AGENTS_HAND_CAP = 60
function agents_size_faults(lines::AbstractVector{<:AbstractString}, live::Int)::Vector{String}
    local out = String[]
    local b = findfirst(==(AGENTS_LEDGER_BEGIN), lines)
    local e = findfirst(==(AGENTS_LEDGER_END), lines)
    local block = (b === nothing || e === nothing || e < b) ? 0 : e - b - 1
    local hand = length(lines) - block
    hand <= AGENTS_HAND_CAP || push!(out, "AGENTS.md has $hand hand-written lines (cap $AGENTS_HAND_CAP)")
    block <= live || push!(out, "AGENTS.md's ledger block has $block lines for $live requirements: one line each")
    length(lines) <= AGENTS_HAND_CAP + live ||
        push!(out, "AGENTS.md has $(length(lines)) lines, past $AGENTS_HAND_CAP plus one per requirement ($live)")
    return out
end

# L128's negative test: planted files each answer as stated
function agents_size_negatives_missed()::Vector{String}
    local file(h, n) = vcat(fill("h", h), n < 0 ? String[] : vcat([AGENTS_LEDGER_BEGIN], ["- **D$i** r" for i in 1:n], [AGENTS_LEDGER_END]))
    local cases = [("the hand-written cap with one line per requirement", file(58, 5), 5, 0),
                   ("one hand-written line too many", file(59, 5), 5, 2),
                   ("a duplicated requirement line", file(50, 6), 5, 1),
                   ("no block, past the cap", file(61, -1), 5, 1),
                   ("the bound growing with the ledger", file(40, 30), 30, 0)]
    local out = String[]
    for (what, lines, live, want) in cases
        length(agents_size_faults(lines, live)) == want || push!(out, "negative missed: $what")
    end
    return out
end

function agents_md_violations()::Vector{String}
    v = String[]
    isfile(joinpath(ROOT, "CLAUDE.md")) && push!(v, "CLAUDE.md exists — AGENTS.md is the one instructions file")
    path = joinpath(ROOT, "AGENTS.md")
    isfile(path) || return push!(v, "AGENTS.md is missing")
    lines = _lines(path)
    local live = length(first(ledger_rows(isfile(LEDGER_PATH) ? _text(LEDGER_PATH) : "")))
    append!(v, agents_size_faults(lines, live))
    for (i, l) in enumerate(lines)
        length(l) <= 100 || push!(v, "AGENTS.md:$i is $(length(l)) chars (cap 100)")
        for m in eachmatch(r"\b20\d\d-\d\d\b|\bPhase \d+|\b(?:currently|as of|remaining|so far|recently|TODO|FIXME)\b"i, l)
            push!(v, "AGENTS.md:$i status vocabulary: \"$(m.match)\"")
        end
    end
    txt = _text(path)
    for m in eachmatch(r"(?<![\w/.])((?:src|test|dev|ext|docs|\.github)/[\w./*-]*[\w/])", txt)
        p = m.captures[1]
        occursin('*', p) && continue
        (isfile(joinpath(ROOT, p)) || isdir(joinpath(ROOT, p))) || push!(v, "AGENTS.md names $p, which does not exist")
    end
    ids = Set(_short_id(first(q)) for q in vcat(METRICS, LOCKS))
    for m in eachmatch(r"\b([LR]\d+[a-z]?)\b", txt)
        m.captures[1] in ids || push!(v, "AGENTS.md cites $(m.captures[1]), which is no check")
    end
    corpus = join((read(joinpath(d, f), String) for root in (SRC, joinpath(ROOT, "test"), joinpath(ROOT, "dev"))
                   for (d, _, fs) in walkdir(root) for f in fs if endswith(f, ".jl") || endswith(f, ".sh")), "\n")
    for m in eachmatch(r"\b(WT_[A-Z_]+)\b", txt)
        occursin(m.captures[1], corpus) || push!(v, "AGENTS.md names $(m.captures[1]), which nothing reads")
    end
    pm = match(r"\b([0-9a-f]{40})\b", _text(joinpath(ROOT, "dev", "PARITY_MASTER.md")))
    for m in eachmatch(r"\b([0-9a-f]{40})\b", txt)
        (pm !== nothing && m.captures[1] == pm.captures[1]) || push!(v, "AGENTS.md pins $(m.captures[1][1:8]), dev/PARITY_MASTER.md does not")
    end
    return v
end

"""The clauses of dev/CHARTER.md: clause id => (text, cited short check ids like "L110"/"R29a")."""
function charter_clauses()::Vector{Pair{String,Tuple{String,Vector{String}}}}
    out = Pair{String,Tuple{String,Vector{String}}}[]
    isfile(CHARTER_PATH) || return out
    txt = _text(CHARTER_PATH)
    sec = match(r"## The clauses\n(.*?)\n## "s, txt)
    sec === nothing && return out
    for m in eachmatch(r"^- \*\*(C\d+) ·(.*?)(?=^- \*\*C\d+ ·|\z)"ms, sec.captures[1])
        body = m.captures[2]
        push!(out, m.captures[1] => (body, [c.captures[1] for c in eachmatch(r"`([LR]\d+[a-z]?)`", body)]))
    end
    return out
end

_short_id(id::AbstractString) = (m = match(r"^([LR]\d+[a-z]?)_", id); m === nothing ? String(id) : String(m.captures[1]))


# ---- strict means by construction (dev/CHARTER.md C0, L201) --------------------------------------
# The clauses whose checks the standard classifies: the compiler's code and its models, and the
# charter's own clause, C0, which reads CLOSED only on constructions like the others (A29S2).
const STRICT_SCOPE = ("C0", "C1", "C2", "C3", "C4", "C5", "C6", "C7", "C8")
# The clauses whose every cited lock is classified (2026-10-21); C1 to C3 classify theirs before
# they close, since L201 reads an unclassified lock in a clause with no Planned text as a violation.
const STRICT_CLASSIFIED = ("C0", "C2", "C3", "C4", "C5", "C6", "C7", "C8")
# Every lock a classified clause cites, by what decides it, and for a construction the definition in
# src that is the construction. :construction: that definition makes the wrong choice inexpressible
# through WT's interfaces, and its assertion lives in src beside it, the load-time check the definition
# registers (`construction_check(::Val{<definition>})`); the lock is `ConstructionLock(:<definition>)`,
# which only calls that check, so no lock of a construction reads any text (L201 checks the lock's type
# and name in this table, by reflection). :behavior: a run decides
# it (the differential lanes, a test of an algorithm). :stopgap: the lock finds the wrong choice by
# reading WT's source, an allowlist or a count, so it can still be written and compiled, whatever
# definition holds the rule. A ratchet (an R check, a lock or not) is a stopgap by its kind and has no
# entry. Neither behavior nor a stopgap closes a clause.
const STRICT_KINDS = Dict{String,Tuple{Symbol,String}}(
    # C0: the charter holds. Each check reads text: the charter, this file, AGENTS.md, the plan, the
    # audit log or src (A29S2); none is a construction, so C0 reads OPEN with its Planned text
    "L125" => (:stopgap, ""), "L126" => (:stopgap, ""), "L128" => (:stopgap, ""), "L148" => (:stopgap, ""),
    "L154" => (:stopgap, ""), "L201" => (:stopgap, ""), "L202" => (:stopgap, ""), "L203" => (:stopgap, ""),
    # the ledger's (L204 to L207): each reads the ledger, the charter, the plan, AGENTS.md or this file
    "L204" => (:stopgap, ""), "L205" => (:stopgap, ""), "L206" => (:stopgap, ""), "L207" => (:stopgap, ""),
    "L208" => (:stopgap, ""), "L209" => (:behavior, ""),
    # the rebuild's first constructions (dev/MARCH.md 1.A2c): the rejections a closed sum (C6), and
    # no open abstract type passing for a closed one (C5, A33S1); C4, C7 and C8's arrive with theirs
    "L218" => (:construction, "Rejection"), "L219" => (:construction, "check_no_open_abstract"),
    # the file map, the anchors and the quarantine (C2): src/julia/parity.jl
    "L210" => (:construction, "include_dart"), "L211" => (:construction, "parity"), "L212" => (:construction, "quarantine"),
    # the strict subset's typestate (C6, dev/MARCH.md 1.A7): src/julia/subset.jl
    "L220" => (:construction, "ClosedWorld"), "L224" => (:stopgap, ""),
    # NIR's closed sums (C5, dev/MARCH.md 1.A10): src/julia/nir.jl
    "L221" => (:construction, "NirStmt"), "L222" => (:construction, "NirValue"),
    "L213" => (:construction, "check_anchors_resolve"),
    # each mirror of a Julia form names the form, verified by converting a sample (C3, A39S1)
    "L225" => (:construction, "check_mirrors"),
    # dart2wasm's test set mapped (C2, dev/LEDGER.md D41): a check over test/dart_tests.toml
    "L226" => (:stopgap, ""),
    # the closed sums matched exhaustively (C5) and the typed signatures and fields (C4)
    "L217" => (:construction, "closed"), "L214" => (:construction, "check_typed_signatures"),
    "L215" => (:construction, "check_typed_fields"),
)


# Each :construction's precedent, the mechanism another language holds it by (`<ecosystem>: <mechanism>[,
# <anchor>]`: Rust's sealed enums and exhaustive match, dart's sealed classes and switches, wasm's
# types), and how Julia's differs; L201 refuses a construction without both, and a precedent for any
# other entry. A construction with no precedent anywhere is an invention and waits for Dale.
const STRICT_PRECEDENTS = Dict{String,Tuple{String,String}}(
    "L218" => ("rust: enum + exhaustive match; dart: sealed class + exhaustive switch",
               "a Union of concrete structs that subtype nothing, its every kind handled and nothing else, checked when the package loads, since Julia checks no match at compile time"),
    "L219" => ("dart: sealed class against abstract class; rust: enum against trait",
               "Julia's abstract types are open by language, so an abstract type that is neither a registered construction nor a dart abstract class's mirror refuses the package's load"),
    "L210" => ("dart: part/part of, a library naming each file it holds; rust: mod, a crate's files reachable only through its declarations",
               "Julia's include takes any path, so include_dart admits the pin table's files alone and the files it loaded are checked against the directory listing when the package loads"),
    "L211" => ("rust: the deny missing_docs lint, every item documented or the crate does not build",
               "nothing in Julia requires a definition to say where it comes from, so @parity checks the anchor and the name where it is written and the totality check refuses, by reflection over the method table and the bindings, any definition outside src/julia no @parity spans when the package loads"),
    "L221" => ("rust: enum + exhaustive match; dart: sealed class + exhaustive switch",
               "a Union of concrete structs, one per form of Julia's optimized IR, that subtype nothing, @closed, stmt_form an @exhaustive match over it, checked where it is written and when the package loads, since Julia checks no match at compile time"),
    "L222" => ("rust: enum + exhaustive match; dart: sealed class + exhaustive switch",
               "a Union of the four concrete operand forms of Julia's optimized IR, a literal held as Julia's own Core.Const, @closed, value_form an @exhaustive match over it, checked where it is written and when the package loads"),
    "L220" => ("rust: typestate with a private constructor, the value made by one function of its module",
               "Julia has no private constructors, so ClosedWorld's sole constructor takes a token only subset.jl holds, and both constructors' method tables are checked by reflection when the package loads"),
    "L213" => ("dart: the analyzer resolves every identifier to its declaration or the program does not compile; rust: rustdoc denies broken intra-doc links",
               "nothing in Julia resolves a name in another language's source, so @parity reads the pinned dart line where the anchor is written and the load checks every anchor, both where the pinned checkout exists, and the lock requires the checkout"),
    "L217" => ("rust: enum + match, its missing arm error E0004; dart: sealed class + exhaustive switch",
               "Julia has neither a match statement nor an exhaustiveness check, and marks no Union as a sum: @closed checks a sum's kinds where it is written, @exhaustive checks a match's arms against them there, and the load refuses a Union binding without @closed and re-checks every match"),
    "L214" => ("typescript: noImplicitAny; dart: the always_specify_types lint",
               "Julia accepts an untyped parameter as Any, so the load reads every method signature of each ported @parity definition"),
    "L215" => ("typescript: strictNullChecks; dart: sound null safety",
               "Julia's field types may hold Any or nothing by declaration alone, so the load reads each ported struct's field types, and a field holding nothing against the pinned dart class's T? where the checkout exists"),
    "L225" => ("rust: a mirror type's From<Form> impl, its source type named in the impl and checked by the compiler",
               "a mirror holds a projection of its Julia form, not the form, so the form it names is checked by converting a sample of that form, built by Julia's own constructors, when the package loads"),
    "L212" => ("rust: unsafe with clippy's undocumented_unsafe_blocks, every block saying why",
               "Julia has no keyword marking Julia-only code, so @quarantine checks the necessity and resolves the Julia API where it is written and the totality check refuses any src/julia definition no @quarantine spans when the package loads"),
)

# whether a precedent reads `<ecosystem>: <mechanism>`, the ecosystem lowercase
strict_precedent_ok(p::AbstractString)::Bool = occursin(r"^[a-z][a-z0-9+_-]*: \S", p)

# a :construction's lock: it holds the definition's name and only calls the check src registers beside
# that definition, construction_check(::Val{<definition>}) (the construction's macro defines it there;
# loading WasmTarget is the price of the first construction). A missing check is a MethodError, loud.
# precedent(rust: `const _: () = assert!(..)` and `#[derive]` checks live with the item; dart: the
# analyzer checks a sealed class's switches where it is declared)
struct ConstructionLock
    definition::Symbol
end
function (c::ConstructionLock)()::Int
    local wt = Base.require(Base.PkgId(Base.UUID("9f3a1415-1112-405b-ae89-c61daf9872bd"), "WasmTarget"))
    local n = Base.invokelatest(getfield(wt, :construction_check), Val(c.definition))
    local missed = construction_negatives_missed(wt, c.definition)
    foreach(x -> println("    ✗ ", x), missed)
    return n + length(missed)
end

# why JULIA_PIN disagrees with dev/PARITY_MASTER.md's text `master` or with the julia running, `version` at
# `commit`: the master pins JuliaLang/julia at the pin with its version, `**`<pin>`** (v<x.y.z>)`, and a
# julia of that version's minor series runs the pinned commit, so a 1.12.x past the pin fails until the pin
# moves with it; a julia of another series (1.13, CI's second ratchet lane) runs no pinned source to compare
function julia_pin_faults(pin::AbstractString, master::AbstractString, version::VersionNumber, commit::AbstractString)::Vector{String}
    local m = match(Regex("JuliaLang/julia \\*\\*`\\Q" * pin * "\\E`\\*\\* \\(v(\\d+\\.\\d+\\.\\d+)\\)"), master)
    m === nothing && return ["src/julia/parity.jl's JULIA_PIN $pin is not the commit dev/PARITY_MASTER.md pins for JuliaLang/julia, with its version"]
    local pv = VersionNumber(m[1])
    (version.major, version.minor) == (pv.major, pv.minor) && commit != pin &&
        return ["this julia $version (commit $commit) is not the pinned $pv at JULIA_PIN $pin: move JULIA_PIN, dev/PARITY_MASTER.md and the checkout (dev/fetch_julia.sh) with it"]
    return String[]
end

# the utf8proc pin is derived from the julia pin (dev/LEDGER.md D42, D45): `version` the text of deps/utf8proc.version in
# the julia checkout at JULIA_PIN, `master` dev/PARITY_MASTER.md, which records the commit read from its UTF8PROC_SHA1
# line as JuliaStrings/utf8proc **`<sha>`**; a version file naming no commit, and a record of another, are faults
function utf8proc_pin_faults(version::AbstractString, master::AbstractString)::Vector{String}
    local v = match(r"^UTF8PROC_SHA1=([0-9a-f]{40})$"m, version)
    v === nothing && return ["deps/utf8proc.version at JULIA_PIN names no UTF8PROC_SHA1: the utf8proc pin cannot be derived"]
    occursin(Regex("JuliaStrings/utf8proc\\s+\\*\\*`\\Q" * v[1] * "\\E`\\*\\*"), master) ||
        return ["dev/PARITY_MASTER.md does not record JuliaStrings/utf8proc **`$(v[1])`**, the commit deps/utf8proc.version names at JULIA_PIN"]
    return String[]
end

# a construction's always-run negative (L207): plants its src check must refuse, each run through
# that check, and the definitions it must pass; a construction with no plants here is a fault
function construction_negatives_missed(wt::Module, definition::Symbol)::Vector{String}
    local out = String[]
    local V = getfield(wt, :ConstructionViolation)
    local refuses(f) = try; Base.invokelatest(f); false; catch e; e isa V; end
    local passes(f) = try; Base.invokelatest(f) == 0; catch; false; end
    if definition in (:Rejection, :NirStmt, :NirValue, :closed, :check_typed_signatures, :check_typed_fields)
        append!(out, sum_negatives_missed(wt, definition, refuses, passes))
    elseif definition === :check_no_open_abstract
        local noopen = getfield(wt, :check_no_open_abstract)
        local bad = Module(:OpenPlant); Core.eval(bad, :(abstract type Bad end))
        local good = Module(:MirrorPlant)
        Core.eval(good, Meta.parse("import WasmTarget: @parity"))
        Base.include_string(good, "@parity \"wasm_builder/lib/src/ir/type.dart:12 ValueType\" abstract type ValueType end", "/plant/src/wasm_builder/ir/type.jl")
        local sub = Module(:SubPlant); Core.eval(sub, Expr(:toplevel, :(module Sub; abstract type Hidden end; end)))
        refuses(() -> noopen(bad)) || push!(out, "negative missed: an open abstract type passes")
        passes(() -> noopen(good)) || push!(out, "negative missed: a dart abstract class's mirror carrying @parity fails")
        local doc = Module(:DocPlant)
        Core.eval(doc, :(Core.@doc "parity(wasm_builder/lib/src/ir/type.dart:12 ValueType) the dart class" abstract type ValueType end))
        refuses(() -> noopen(doc)) || push!(out, "negative missed: a docstring naming a parity anchor exempts an open abstract type")
        # A34S4's sealed half: a dart sealed class's mirror is a @closed sum, never an open abstract type
        local form(line, def) = Base.invokelatest(getfield(wt, :_form_fault), [line], 1, def) === nothing
        form("sealed class ElementSegment implements Serializable {}", :(abstract type ElementSegment end)) &&
            push!(out, "negative missed: an open abstract type mirrors a dart sealed class")
        form("sealed class ElementSegment implements Serializable {}", :(@closed const ElementSegment = Union{A, B})) ||
            push!(out, "negative missed: a @closed sum mirroring a dart sealed class is refused")
        form("abstract class ValueType {", :(@closed const ValueType = Union{A, B})) &&
            push!(out, "negative missed: a @closed sum mirrors a dart class that is not sealed")
        form("abstract class ValueType {", :(abstract type ValueType end)) || push!(out, "negative missed: an abstract dart class's mirror is refused")
        # ruling (a): an abstract kind of a sealed sum, directly or through another, is a @closed sum
        # of its subclasses; an abstract class with no sealed ancestor, or a concrete kind, is not
        local hier = ["sealed class R {}", "abstract class D extends R {}", "abstract class Q {}",
                      "abstract class E extends D {}", "class F extends R {}"]
        local hform(ln) = Base.invokelatest(getfield(wt, :_form_fault), hier, ln, :(@closed const X = Union{A, B})) === nothing
        (hform(2) && hform(4)) || push!(out, "negative missed: a @closed sum at an abstract kind of a sealed sum is refused")
        hform(3) && push!(out, "negative missed: a @closed sum at an abstract class with no sealed ancestor passes")
        hform(5) && push!(out, "negative missed: a @closed sum at a concrete kind of a sealed sum passes")
        refuses(() -> noopen(sub)) || push!(out, "negative missed: an open abstract type in a submodule passes")
        local par = Module(:ParamPlant); Core.eval(par, :(abstract type Open{T} end))
        refuses(() -> noopen(par)) || push!(out, "negative missed: a parametric open abstract type (a UnionAll binding) passes")
    elseif definition === :ClosedWorld
        local sole = getfield(wt, :check_sole_constructor)
        local f = "/plant/src/julia/typestate.jl"
        local plant(code) = (local m = Module(:TypestatePlant); Base.include_string(m, code, f); m)
        local base = "struct Tok; Tok() = new(); end\nstruct W; x::Int; W(::Tok, x::Int) = new(x); end\n"
        local good = plant(base)
        passes(() -> sole(good.W, good.Tok, f)) || push!(out, "negative missed: a sole constructor taking the file's token fails")
        local outer = plant(base * "W(x::Int) = W(Tok(), x)\n")
        refuses(() -> sole(outer.W, outer.Tok, f)) || push!(out, "negative missed: a second constructor, one any caller can use, passes")
        local notok = plant("struct Tok; Tok() = new(); end\nstruct W; x::Int; W(x::Int) = new(x); end\n")
        refuses(() -> sole(notok.W, notok.Tok, f)) || push!(out, "negative missed: a constructor that takes no token passes")
        refuses(() -> sole(good.W, good.Tok, "/plant/src/julia/elsewhere.jl")) || push!(out, "negative missed: a constructor defined in another file passes")
        local tok2 = plant(base * "Tok(::Int) = Tok()\n")
        refuses(() -> sole(tok2.W, tok2.Tok, f)) || push!(out, "negative missed: a token with a second constructor passes")
        # the runtime's roots: a root naming no function, one whose function has two methods and one along
        # a module path that does not exist each refused; a root naming one method and the runtime's own
        # roots passed; and the generator roots a port whose anchored dart declaration carries
        # @pragma('wasm:entry-point'), never a port without it (dev/skeleton.jl entry_point_ports)
        local check = getfield(wt, :check_runtime_roots)
        local roots = getfield(wt, :RUNTIME_ROOTS)
        local rplant = Module(:RuntimeRootsPlant)
        Core.eval(rplant, :(module Runtime; thrower(x::Exception) = throw(x); twice(x::Int) = x; twice(x::String) = x; end))
        passes(() -> check(rplant, (((:Runtime,), :thrower),))) || push!(out, "negative missed: a root naming one method fails")
        refuses(() -> check(rplant, (((:Runtime,), :missing_thrower),))) || push!(out, "negative missed: a root naming no function passes")
        refuses(() -> check(rplant, (((:Runtime,), :twice),))) || push!(out, "negative missed: a root whose function has two methods passes")
        refuses(() -> check(rplant, (((:Elsewhere,), :thrower),))) || push!(out, "negative missed: a root along a module path that does not exist passes")
        passes(() -> check(wt, roots)) || push!(out, "negative missed: the runtime's own roots fail")
        local ports = [("rooted", "sdk/lib/_internal/wasm/x.dart:10 A.rooted"), ("plain", "sdk/lib/_internal/wasm/x.dart:20 A.plain")]
        local pragma(path, line) = line == 10 ? ["wasm:entry-point", "wasm:never-inline"] : ["wasm:never-inline"]
        skeleton_call(:entry_point_ports, ports, pragma) == ["rooted"] || push!(out, "negative missed: a port without the entry-point pragma is rooted, or one with it is not")
        # a new function of Julia's runtime in rtutils.jl's section, the block not regenerated: packages.jl
        # differs from what the generator writes, which L210's no-diff check refuses; one outside the
        # section is no root
        local rt = joinpath(ROOT, "src", "julia", "runtime", "rtutils.jl")
        local endmark = "# ---- end of Julia's runtime ----"
        local planted(path) = path == rt ? replace(read(path, String), endmark => "@noinline jl_planted_error()::Union{} = error(\"planted\")\n" * endmark) * "\n@noinline jl_outside(x::Int) = x\n" : read(path, String)
        local regenerated = skeleton_call(:packages_text, planted)
        (regenerated != read(joinpath(ROOT, "src", "julia", "packages.jl"), String) && occursin(":jl_planted_error", regenerated)) ||
            push!(out, "negative missed: a new function of Julia's runtime in rtutils.jl leaves the generated roots unchanged")
        occursin(":jl_outside", regenerated) && push!(out, "negative missed: a function outside rtutils.jl's section of Julia's runtime is rooted")
    elseif definition === :check_mirrors
        append!(out, mirror_negatives_missed(wt, refuses, passes))
    elseif definition in (:include_dart, :parity, :quarantine, :check_anchors_resolve)
        append!(out, parity_negatives_missed(wt, definition, refuses, passes))
    else
        push!(out, "the construction $definition has no plants in construction_negatives_missed")
    end
    return out
end

# L224's negative: plants written as real methods, whose lowered code is what Julia produces, each
# making a W or reaching the token by another road than the maker (A36S3, A37S1, A38), and a clean
# package passed; the maker is its one Method, captured before a second method joins its function
function closed_world_makers_negatives_missed(wt::Module)::Vector{String}
    local out = String[]
    local V = getfield(wt, :ConstructionViolation)
    local maker = getfield(wt, :check_sole_maker)
    local base = "struct Tok; Tok() = new(); end\nstruct W; x::Int; W(::Tok, x::Int) = new(x); end\nmake(x::Int)::W = W(Tok(), x)\nuse(w::W)::Int = w isa W ? (w::W).x : 0\n"
    local plant(extra, defs) = (local m = Module(:MakersPlant); Base.include_string(m, base * extra, "/plant/src/julia/makers.jl"); foreach(d -> Core.eval(m, d), defs); m)
    local verdict(m, mk) = try; Base.invokelatest(maker, m, Base.invokelatest(getglobal, m, :W), Base.invokelatest(getglobal, m, :Tok), (mk,), (), ()); :passes; catch e; e isa V ? :refused : :other; end
    local clean = plant("", Expr[])
    verdict(clean, only(methods(Base.invokelatest(getglobal, clean, :make)))) === :passes || push!(out, "negative missed: the maker alone making a W, W named as a type elsewhere, fails")
    for (what, extra, defs) in [
            ("a call of the token and W beside the maker", "s() = W(Tok(), 1)\n", Expr[]),
            ("M.W(M.Tok(), ...), lowered as getproperty", "a() = (@__MODULE__).W((@__MODULE__).Tok(), 1)\n", Expr[]),
            ("getfield with literal names", "b() = getfield(@__MODULE__, :W)(getfield(@__MODULE__, :Tok)(), 1)\n", Expr[]),
            ("eval splatted through _apply_iterate", "c() = Core.eval((@__MODULE__, :(W(Tok(), 1)))...)\n", Expr[]),
            ("eval as invokelatest's argument", "d() = Base.invokelatest(Core.eval, @__MODULE__, :(W(Tok(), 1)))\n", Expr[]),
            ("the token by a computed name", "e() = getfield(@__MODULE__, Symbol(\"To\", \"k\"))()\n", Expr[]),
            ("a jl_new_struct foreigncall", "f() = ccall(:jl_new_struct, Any, (Any, Any...), W, 1)\n", Expr[]),
            ("a real :new, its type in its own statement", "", [:(g() = $(Expr(:new, :W, 1)))]),
            ("a real :splatnew", "", [:(h(t) = $(Expr(:splatnew, :W, :t)))])]
        local m = plant(extra, defs)
        verdict(m, only(methods(Base.invokelatest(getglobal, m, :make)))) === :refused || push!(out, "negative missed: $what passes")
    end
    local two = plant("", Expr[])
    local m1 = only(methods(Base.invokelatest(getglobal, two, :make)))
    Base.include_string(two, "make(x::String)::W = W(Tok(), 2)\n", "/plant/src/julia/makers.jl")
    verdict(two, m1) === :refused || push!(out, "negative missed: a second method added to the maker's function passes")
    return out
end

# ---- L210's file map made exact: src outside src/julia is what dev/skeleton.jl writes ------------
# The generator, loaded once into its own module: its two dart readers agree on every in-scope file,
# every in-scope src file is exactly what `write` writes from the pin (each stub regenerated in place,
# each filled definition kept), and no KERNEL_TYPES row is stale. A port that deletes a stub, edits
# one by hand or drifts from the generator fails the landing (A46S2).
# loaded as dev/SkeletonImage, a package whose image Julia keeps across processes (its compiled reader, ~30
# CPU-s of every fresh process's compile before), rebuilt when dev/skeleton.jl or the julia changes
const _SKELETON = Module[]
function skeleton_module()::Module
    isempty(_SKELETON) || return _SKELETON[1]
    local env = joinpath(ROOT, "dev", "SkeletonImage")
    env in LOAD_PATH || push!(LOAD_PATH, env)
    local m = Base.require(Base.PkgId(Base.UUID("c705a088-e6fb-4dc7-9eb7-2981c2d8aed6"), "SkeletonImage"))
    push!(_SKELETON, Base.invokelatest(getglobal, m, :Skeleton))
    # a load holds none of the build's rows (A79E1)
    local filled = Base.invokelatest(getglobal(_SKELETON[1], :lazy_tables_filled))
    isempty(filled) || error("L210: the generator's image loaded with its build's rows in $(join(filled, ", "))")
    return _SKELETON[1]
end
skeleton_call(f::Symbol, args...; kw...) = Base.invokelatest(getglobal(skeleton_module(), f), args...; kw...)

# where the merge driver (`driver`, its blank run through git's merge-file on three copies of `text`) and the
# debt-body rule's GENERATED_IMPORTS_RX read packages.jl's generated blocks otherwise than the generator does,
# a sentence each (A92S3): the driver keeps every line but those inside a block, each block's markers kept
function block_grammar_faults(text::AbstractString, driver::AbstractString)::Vector{String}
    local out = String[]
    local rxs = Any[skeleton_call(:BLOCK_RX, m) for (m, _) in getglobal(skeleton_module(), :PACKAGE_MODULES)]
    local roots = getglobal(skeleton_module(), :ROOTS_RX)
    local expected = text
    for rx in (rxs..., roots)
        local n = length(collect(eachmatch(rx, text)))
        n == 1 || push!(out, "the generator's grammar finds $n blocks for one marker in packages.jl")
        expected = replace(expected, rx => s -> (local mm = match(rx, s); mm[1] * mm[2]))
    end
    mktempdir() do d
        local o, a, b = joinpath(d, "o"), joinpath(d, "a"), joinpath(d, "b")
        foreach(f -> write(f, text), (o, a, b))
        local p = Base.run(pipeline(ignorestatus(`bash $driver $o $a $b`); stdout = devnull, stderr = devnull))
        p.exitcode == 0 || push!(out, "dev/merge_packages.sh exits $(p.exitcode) on three copies of packages.jl")
        read(a, String) == expected ||
            push!(out, "dev/merge_packages.sh blanks other lines than the generator's blocks hold (its marker grammar no longer the generator's)")
    end
    local imports = Set(m.match for m in eachmatch(GENERATED_IMPORTS_RX, text))
    imports == Set(match(rx, text).match for rx in rxs if occursin(rx, text)) ||
        push!(out, "the debt-body rule's GENERATED_IMPORTS_RX finds other blocks than the generator's import blocks")
    return out
end

# the inputs every file's verdict shares (dev/cache_key.sh's pathspecs): the generator, its scope, its image,
# the src files it reads for every file (kernel.jl's KERNEL_TYPES, parity.jl's snake, DART_BASE, DART_MODULES:
# A79E2), this lock's code (this file) and the key itself; the pinned checkouts' heads and the julia build are in every
# key. Each in-scope file's verdict adds its own src file's content and the src anchors that touch it
# (diff_faults' `inputs`), as Base keys an image per include (stale_cachefile), so a one-file port
# recomputes one file
const SKELETON_INPUTS = ("dev/skeleton.jl", "dev/skeleton_scope.toml", "dev/SkeletonImage", "src/julia/kernel.jl", "src/julia/parity.jl",
                         "test/parity_ratchet.jl", "dev/cache_key.sh")
skeleton_cache_key(root::AbstractString)::String = readchomp(Cmd(`bash dev/cache_key.sh --header $(julia_header()) $SKELETON_INPUTS`; dir = root))
# Julia's own 128 bits of a text, two seeds of Base.hash (the test env declares no SHA; the julia build is in the
# shared key, so the hash is one function across the runs it is compared between)
hash128(x::AbstractString)::String = string(hash(x, UInt(1)); base = 16, pad = 16) * string(hash(x, UInt(2)); base = 16, pad = 16)
skeleton_file_key(base::AbstractString, path::AbstractString, inputs::Vector{String})::String =
    hash128(string(base, "\n", isfile(path) ? hash128(read(path, String)) : "missing", "\n", join(inputs, "\n")))

# the generator's verdict on the tree (the lead's ruling: L210's run of the generator was 92 of the ratchet's
# 202 G): its two readers' agreement kept under the shared key (it reads the pin alone), each file's diff kept
# under its own key, the joins across files (the scope, the Kernel rows, the generated imports) computed each
# run; its plants are never read from the cache (skeleton_negatives_missed runs each time)
function skeleton_faults_here()::Vector{String}
    local base = skeleton_cache_key(ROOT)
    local dir = joinpath(readchomp(`git -C $ROOT rev-parse --path-format=absolute --git-common-dir`), "wt-skeleton-faults")
    mkpath(dir)
    local keep(key, compute) = begin
        local cache = joinpath(dir, key * ".txt")
        isfile(cache) && return (String[l for l in eachline(cache) if !isempty(l)], true)
        local v = compute()
        local tmp = cache * ".$(getpid())"
        write(tmp, join(v, "\n")); mv(tmp, cache; force = true)
        return (v, false)
    end
    local hits = Ref(0)
    local files = Ref(0)
    local agree, agree_hit = keep(base * "-readers", () -> skeleton_call(:check_faults))
    local S = skeleton_call(:read_scope)
    local memo(f, inputs, compute) = begin
        files[] += 1
        local v, hit = keep(skeleton_file_key(base, skeleton_call(:jl_file, f), inputs), () -> (local x = compute(); x === nothing ? String[] : [x]))
        hits[] += hit
        isempty(v) ? nothing : only(v)
    end
    local diff = skeleton_call(:diff_faults, S; fields = false, memo = memo)
    local old = sort!(filter(f -> endswith(f, ".txt"), readdir(dir; join = true)); by = mtime, rev = true)
    foreach(rm, old[4097:end])
    println("    · the generator's verdict (", first(base, 12), "): the readers' agreement ", agree_hit ? "a hit" : "a miss",
            ", ", hits[], " of ", files[], " files' diffs hits")
    return ["the tree: " * x for x in vcat(agree, diff)]
end

# its plants, each the generator's own check on a planted text of src/translator.jl, a file holding
# stubs and filled definitions: a hand-edited stub, a deleted stub and a stale KERNEL_TYPES row each
# refused, an edited filled definition passed
function skeleton_negatives_missed()::Vector{String}
    local out = String[]
    # the image's tables: a row filled is reported, so a load holding the build's rows refuses (A79E1)
    local skm = skeleton_module()
    local kused = getglobal(skm, :KERNEL_USED)
    push!(kused, ("planted.dart", "Planted"))
    :KERNEL_USED in Base.invokelatest(getglobal(skm, :lazy_tables_filled)) || push!(out, "negative missed: a filled lazy table is not reported")
    delete!(kused, ("planted.dart", "Planted"))
    # a table outside today's list, declared in the module, is one by construction (A80S4)
    Core.eval(skm, :(const PLANTED_LAZY_TABLE = Dict{String,Int}()))
    local planted_t = getglobal(skm, :PLANTED_LAZY_TABLE)
    planted_t["planted"] = 1
    :PLANTED_LAZY_TABLE in Base.invokelatest(getglobal(skm, :lazy_tables_filled)) || push!(out, "negative missed: a new lazy table outside the list is not reported")
    empty!(planted_t)
    # the verdict's key: an edit only to the generator, or only to this lock's code, misses the cache
    mktempdir() do t
        local g = (args...) -> Base.run(pipeline(`git -C $t -c user.email=l@l -c user.name=l -c commit.gpgsign=false $args`; stdout = devnull, stderr = devnull))
        g("init", "-q"); foreach(d -> mkpath(joinpath(t, d)), ("src", "dev", "test"))
        cp(joinpath(ROOT, "dev", "cache_key.sh"), joinpath(t, "dev", "cache_key.sh"))
        local w(f, x) = write(joinpath(t, f), x)
        mkpath(joinpath(t, "src", "julia"))
        w("src/a.jl", "f() = 1\n"); w("src/b.jl", "g() = 1\n"); w("dev/skeleton.jl", "# generator\n"); w("dev/skeleton_scope.toml", "\n"); w("test/parity_ratchet.jl", "# lock\n")
        w("src/julia/kernel.jl", "const KERNEL_TYPES = (\n)\n"); w("src/julia/parity.jl", "snake(s) = s\n")
        g("add", "-A"); g("commit", "-qm", "k0")
        local k0 = skeleton_cache_key(t)
        # a file's own key: its content and the anchors touching it; another file's edit keeps it
        local fk() = skeleton_file_key(k0, joinpath(t, "src", "a.jl"), ["a=1"])
        local f0 = fk()
        w("src/b.jl", "g() = 2\n"); fk() == f0 || push!(out, "negative missed: an edit to another file changes a file's verdict key")
        w("src/a.jl", "f() = 2\n"); fk() == f0 && push!(out, "negative missed: an edit to a file keeps its verdict key")
        skeleton_file_key(k0, joinpath(t, "src", "a.jl"), ["a=2"]) == fk() && push!(out, "negative missed: a changed anchor touching a file keeps its verdict key")
        w("src/a.jl", "f() = 1\n"); w("src/b.jl", "g() = 1\n")
        skeleton_cache_key(t) == k0 || push!(out, "negative missed: the generator's verdict has two keys for one tree")
        w("dev/skeleton.jl", "# generator, changed\n"); skeleton_cache_key(t) == k0 && push!(out, "negative missed: an edit only to the generator keeps its verdict's key")
        w("dev/skeleton.jl", "# generator\n"); w("test/parity_ratchet.jl", "# lock, changed\n")
        skeleton_cache_key(t) == k0 && push!(out, "negative missed: an edit only to this lock's code keeps the generator's verdict's key")
        w("test/parity_ratchet.jl", "# lock\n"); w("src/julia/kernel.jl", "const KERNEL_TYPES = (\n    (\"a\", \"B\") => C,\n)\n")
        skeleton_cache_key(t) == k0 && push!(out, "negative missed: an edit only to KERNEL_TYPES keeps the generator's verdict's key")
    end
    local sk = skeleton_module()
    local S = skeleton_call(:read_scope)
    # the plants need a file holding both a stub and a filled definition: the first in-scope file that
    # does (src/translator.jl held the plants until it held no stub), else a planted one
    local stub_re = r"\n(@parity \"[^\"]+\" @unported function [^\n]*\((?:[^\n]*)\) end)\n"
    local filled_re = r"\n(@parity \"[^\"]+\" function [^\n]*\n)(?=    )"
    local holds(k) = (p = skeleton_call(:jl_file, k); isfile(p) && (t = read(p, String); occursin(stub_re, t) && occursin(filled_re, t)))
    local keys = sort(skeleton_call(:scope))
    local i = findfirst(holds, keys)
    local bykey = skeleton_call(:by_anchor, S)
    local hook = getglobal(sk, :SRC_READ)
    local anchors = skeleton_call(:src_anchors)
    local with_text(g, path, text) = begin
        local old = hook[]
        hook[] = p -> p == path ? text : read(p, String)
        try g() finally hook[] = old end
    end
    local f, path, real
    if i !== nothing
        f = keys[i]; path = skeleton_call(:jl_file, f); real = read(path, String)
    else
        # every in-scope definition has a body: the plants run on a planted tree holding one stub, the
        # stub the generator writes for a one-line filled definition of the first file holding one, with
        # no docstring or comment above it, deleted, its anchor defined nowhere else
        local one_line = r"\n\n(@parity \"([^\"]+)\" (?!@unported)[^\n]*[^=\n])\n(?=\n)"
        # a method's or function's, whose stub the generator writes as `@unported function` (a field's
        # it never stubs)
        local stubbed(x) = (a = skeleton_call(:canonical_anchor, x[2], Set(keys)); haskey(bykey, a) && bykey[a][2].kind in (:method, :function))
        local pick = nothing
        for k in keys
            local p = skeleton_call(:jl_file, k)
            isfile(p) || continue
            local x = findfirst(stubbed, collect(eachmatch(one_line, read(p, String))))
            x === nothing || (pick = (k, collect(eachmatch(one_line, read(p, String)))[x]); break)
        end
        pick === nothing && return ["no in-scope src file holds a stub, nor a one-line filled method or function to plant one from"]
        f = pick[1]; path = skeleton_call(:jl_file, f)
        local m = pick[2]
        delete!(anchors, skeleton_call(:canonical_anchor, m[2], Set(keys)))
        local without = replace(read(path, String), "\n\n" * m[1] * "\n" => "\n"; count = 1)
        real = with_text(() -> skeleton_call(:generate, f, S, anchors, bykey), path, without)
        occursin(stub_re, real) || return ["the generator wrote no stub for $(m[2]) deleted from $(relpath(path, ROOT)); its plants cannot run"]
    end
    local fault(text) = with_text(() -> skeleton_call(:file_fault, f, S, anchors, bykey) !== nothing, path, text)
    fault(real) && return ["the tree's $(relpath(path, ROOT)) differs from what the generator writes; its plants cannot run"]
    local stub = match(r"\n(@parity \"[^\"]+\" @unported function [^\n]*\((?:[^\n]*)\) end)\n", real)
    stub === nothing && return ["$(relpath(path, ROOT)) holds no stub to plant"]
    fault(replace(real, stub[1] => replace(stub[1], ") end" => ", planted) end"); count = 1)) ||
        push!(out, "negative missed: a hand-edited stub passes")
    fault(replace(real, "\n" * stub[1] * "\n" => "\n"; count = 1)) || push!(out, "negative missed: a deleted stub passes")
    local filled = match(r"\n(@parity \"[^\"]+\" function [^\n]*\n)(?=    )", real)
    filled === nothing && return vcat(out, ["$(relpath(path, ROOT)) holds no filled definition to plant"])
    fault(replace(real, filled[1] => filled[1] * "    # planted\n"; count = 1)) && push!(out, "negative missed: an edited filled definition fails")
    # packages.jl's generated imports: a block missing a name its module's files use, a hand-added import inside
    # a block, and a hand import outside every block (which a rebase that regenerates the file drops), each
    # refused; the generator's own text passed
    local pk = skeleton_call(:PACKAGES_PATH)
    local pkreal = read(pk, String)
    local pkfault(text) = skeleton_call(:packages_text, p -> p == pk ? text : read(p, String)) != text ||
                          !isempty(skeleton_call(:imports_outside_blocks, text))
    pkfault(pkreal) && push!(out, "the tree's src/julia/packages.jl differs from what the generator writes; its plants cannot run")
    local llvm_end = "# ---- end of LLVM's imports ----\nend\n"
    occursin(llvm_end, pkreal) ? (pkfault(replace(pkreal, llvm_end => "# ---- end of LLVM's imports ----\nimport ..Runtime\nend\n"; count = 1)) ||
                                  push!(out, "negative missed: a hand import outside every generated block passes")) :
        push!(out, "src/julia/packages.jl holds no generated LLVM block to plant beside")
    local first_import = match(r"(# ---- Dart2Wasm's imports, written by dev/skeleton\.jl write ----\n)import \.\.([^,\s]+), ", pkreal)
    if first_import === nothing
        push!(out, "src/julia/packages.jl holds no generated Dart2Wasm block to plant")
    else
        pkfault(replace(pkreal, first_import.match => first_import[1] * "import "; count = 1)) || push!(out, "negative missed: a generated import block missing a name passes")
        pkfault(replace(pkreal, first_import[1] => first_import[1] * "import ..planted_by_hand\n"; count = 1)) || push!(out, "negative missed: a hand-added import in a generated block passes")
    end
    # the blocks' grammar lives in three readers: the generator's (BLOCK_RX, ROOTS_RX), the merge driver's awk
    # (dev/merge_packages.sh blank) and the debt-body rule's (GENERATED_IMPORTS_RX, above): the driver blanks
    # exactly the lines inside the blocks the generator finds, the import blocks and the runtime's roots, and the
    # debt-body rule finds exactly the generator's import blocks (A92S3); a driver whose marker does not follow
    # the generator's is refused
    append!(out, block_grammar_faults(pkreal, joinpath(ROOT, "dev", "merge_packages.sh")))
    mktempdir() do d
        local bad = joinpath(d, "merge_packages.sh")
        write(bad, replace(read(joinpath(ROOT, "dev", "merge_packages.sh"), String), "written by" => "generated by"))
        isempty(block_grammar_faults(pkreal, bad)) && push!(out, "negative missed: a merge driver whose marker does not follow the generator's passes")
    end
    local kernel = skeleton_call(:kernel_types)
    kernel[("kernel/lib/ast.dart", "PlantedNode")] = "NoCounterpart"
    try
        any(r -> occursin("PlantedNode", r), skeleton_call(:unused_kernel_rows, S)) || push!(out, "negative missed: a stale KERNEL_TYPES row passes")
    finally
        delete!(kernel, ("kernel/lib/ast.dart", "PlantedNode"))
    end
    return out
end

# the file map's, the anchors' and the quarantine's plants (src/julia/parity.jl): fixed source each
# check or macro must refuse or pass, loaded into fresh modules under /plant/src (outside WT's src, so
# only the plants' own rules apply) or, for the location rules, under WT's own src/julia and src/
# the overlay table's plants (PATCH_FILES, src/julia/parity.jl): its file map as RUNTIME_FILES's, a
# file outside the table refused by include_patch, a listed file with no source and an unlisted source
# each failing check_include_patch; each overlay of a planted table refused outside the patch directory
# and under no @quarantine naming the function it replaces, one under its @quarantine passed, and
# WasmTarget's own overlays passed
function patch_negatives_missed(wt::Module, refuses::Function, passes::Function)::Vector{String}
    local out = String[]
    local check_files = getfield(wt, :check_include_patch)
    local check = getfield(wt, :check_patch)
    refuses(() -> getfield(wt, :include_patch)("patch/no_such_file.jl")) || push!(out, "negative missed: an overlay file outside PATCH_FILES includes")
    local dir = mktempdir()
    mkpath(joinpath(dir, "patch"))
    passes(() -> check_files(dir, String[])) || push!(out, "negative missed: an empty overlay directory fails")
    refuses(() -> check_files(dir, ["patch/string.jl"])) || push!(out, "negative missed: an included overlay file with no source passes")
    write(joinpath(dir, "patch", "string.jl"), "\n")
    refuses(() -> check_files(dir, String[])) || push!(out, "negative missed: an overlay source no include loaded passes")
    passes(() -> check_files(dir, ["patch/string.jl"])) || push!(out, "negative missed: an overlay source its include loaded fails")
    # planted overlay tables, each overlay in its own file: one under the @quarantine naming its
    # function, one under a @quarantine naming another, one under none, one outside the patch directory
    local host = Core.eval(Main, :(module PatchPlant
        import WasmTarget: @quarantine
        using Base.Experimental: @consistent_overlay, @overlay
        Base.Experimental.@MethodTable Named
        Base.Experimental.@MethodTable Plain
        Base.Experimental.@MethodTable Other
        Base.Experimental.@MethodTable Bare
        Base.Experimental.@MethodTable Outside
        struct P; v::Vector{Int}; end
    end))
    local P = joinpath(dir, "patch")
    local overlay(name, code) = (local p = joinpath(P, name); write(p, code); Base.include(host, p))
    overlay("named.jl", "@quarantine \"a planted overlay\" Base.sizeof @consistent_overlay Named Base.sizeof(p::P) = 8\n")
    overlay("other.jl", "@quarantine \"a planted overlay\" Base.length @consistent_overlay Other Base.sizeof(p::P) = Base.length(p.v)\n")
    overlay("bare.jl", "@consistent_overlay Bare Base.sizeof(p::P) = 8\n")
    overlay("plain.jl", "@quarantine \"a planted overlay\" Base.sizeof @overlay Plain Base.sizeof(p::P) = 8\n")
    Core.eval(host, :(@consistent_overlay Outside Base.sizeof(p::P) = 8))
    passes(() -> check(host.Named, P)) || push!(out, "negative missed: an overlay under the @quarantine naming its function fails")
    passes(() -> check(host.Plain, P)) || push!(out, "negative missed: a plain overlay (no consistency claimed) under the @quarantine naming its function fails")
    refuses(() -> check(host.Other, P)) || push!(out, "negative missed: an overlay under a @quarantine naming another function passes")
    refuses(() -> check(host.Bare, P)) || push!(out, "negative missed: an overlay under no @quarantine passes")
    refuses(() -> check(host.Outside, P)) || push!(out, "negative missed: an overlay outside the patch directory passes")
    rm(dir; recursive = true)
    passes(() -> check(getfield(wt, :METHOD_TABLE), joinpath(getfield(wt, :SRC), "patch"))) ||
        push!(out, "negative missed: WasmTarget's own overlays fail")
    # the overlays' agreement (A69S3): an overlay whose helper's native body calls Base's method, the
    # overlay's own, a cycle Julia infers as Union{} over the table (wasm_memory_copy!'s fault), refused;
    # one whose overlay answers as Base does passed (WasmTarget's own overlays and wasm_array.jl's
    # operations pass at every load, construction_check). Each is planted in WasmTarget's own table,
    # inferred by its own interpreter (already compiled; a planted interpreter type costs Julia's whole
    # inference compiled again), and deleted after
    local agree = getfield(wt, :check_overlays_agree)
    local table = getfield(wt, :METHOD_TABLE)
    local cyc = Core.eval(Main, :(module OverlayCyclePlant
        struct P; v::Vector{Int}; end
        struct Q; v::Vector{Int}; end
        @noinline helper(p::P)::Int = Base.sizeof(p)
    end))
    local interp() = getfield(wt, :WasmInterpreter)(Base.get_world_counter(); inf_params = Core.Compiler.InferenceParams())
    local planted(f, code) = begin
        local before = Method[]
        Base.visit(m -> push!(before, m), table)
        Core.eval(cyc, code)
        local added = Method[]
        Base.visit(m -> m in before || push!(added, m), table)
        try
            f()
        finally
            foreach(Base.delete_method, added)
        end
    end
    planted(() -> refuses(() -> agree(interp(), table, collect(Method, methods(cyc.helper)))),
            :(Base.Experimental.@consistent_overlay $table Base.sizeof(p::P) = helper(p))) ||
        push!(out, "negative missed: an overlay whose helper's native body calls the overlay's own method, a cycle answering Union{}, passes")
    planted(() -> passes(() -> agree(interp(), table, collect(Method, methods(cyc.helper)))),
            :(Base.Experimental.@consistent_overlay $table Base.sizeof(q::Q) = Core.sizeof(q))) ||
        push!(out, "negative missed: an overlay answering as Base does fails")
    # an effects claim (A75S6): an overlay keeping its Base method's claim passes, one claiming effects its Base
    # method does not is refused, one claiming a part of its Base method's claim passes only where its
    # @quarantine states each effect it drops (`<effect>: <why>`), and a claim on a method outside any overlay is
    # refused
    local eb = Core.eval(Main, :(module OverlayEffectsBase
        struct R; end
        Base.@assume_effects :total ef(r::R) = 1
        Base.@assume_effects :nothrow eg(r::R) = 1
    end))
    planted(() -> passes(() -> agree(interp(), table, Method[], cyc)),
            :(Base.Experimental.@consistent_overlay $table Base.@assume_effects :total $(eb).ef(r::$(eb).R) = 1)) ||
        push!(out, "negative missed: an overlay keeping its Base method's effects claim fails")
    # (a passing plant runs before the refusing ones: the table still lists a plant deleted after its check,
    # which refuses on its own, so each refusing plant after is read by its own words)
    local sdir = mktempdir()
    local stated_host = Core.eval(Main, :(module OverlayEffectsStatedPlant
        import WasmTarget: @quarantine
        using Base.Experimental: @consistent_overlay
        using Base: @assume_effects
        const T = $table
        const EB = $eb
    end))
    local stated_file = joinpath(sdir, "stated.jl")
    write(stated_file, "@quarantine \"a planted overlay claiming its Base method's effects but one, nothrow: a planted reason\" Base.identity @consistent_overlay T @assume_effects :foldable :notaskstate :inaccessiblememonly EB.ef(r::EB.R) = identity(1)\n")
    planted(() -> passes(() -> agree(interp(), table, Method[], cyc)), :(Base.include($stated_host, $stated_file))) ||
        push!(out, "negative missed: an overlay dropping an effect of its Base method's claim, its reason stated at its @quarantine, fails")
    rm(sdir; recursive = true)
    planted(() -> refuses(() -> agree(interp(), table, Method[], cyc)),
            :(Base.Experimental.@consistent_overlay $table Base.@assume_effects :total $(eb).eg(r::$(eb).R) = 1)) ||
        push!(out, "negative missed: an overlay claiming effects its Base method does not passes")
    local said_now(f) = try; Base.invokelatest(f); ""; catch e; e isa getfield(wt, :ConstructionViolation) ? sprint(showerror, e) : rethrow(); end
    planted(() -> occursin("drops its Base method's nothrow claim without stating it", said_now(() -> agree(interp(), table, Method[], cyc))),
            :(Base.Experimental.@consistent_overlay $table Base.@assume_effects :foldable :notaskstate :inaccessiblememonly $(eb).ef(r::$(eb).R) = 1)) ||
        push!(out, "negative missed: an overlay dropping an effect of its Base method's claim with no reason stated at its @quarantine passes")
    local ne = Core.eval(Main, :(module EffectsOutsidePlant
        Base.@assume_effects :total g(x::Int) = x
    end))
    # a call-site claim and an @ccall's claim (A78E2), each refused
    local only_one(name) = Core.eval(Main, Expr(:module, true, Symbol("EffectsCallSite", name), Expr(:block,
        name === :f ? :(f(x::Float64) = Base.@assume_effects :nothrow sin(x)) : :(g(s::String) = Base.@assume_effects :total @ccall strlen(s::Cstring)::Csize_t))))
    # read by the refusal's own words: the table still lists the plants deleted above, which refuse on their own
    local said(f) = try; Base.invokelatest(f); ""; catch e; e isa getfield(wt, :ConstructionViolation) ? sprint(showerror, e) : rethrow(); end
    occursin("outside an overlay", said(() -> agree(interp(), table, Method[], ne))) ||
        push!(out, "negative missed: an effects claim on a method outside any overlay passes")
    occursin("writes an @assume_effects on a call", said(() -> agree(interp(), table, Method[], only_one(:f)))) ||
        push!(out, "negative missed: an @assume_effects on a call passes")
    occursin("writes an @ccall's effects claim", said(() -> agree(interp(), table, Method[], only_one(:g)))) ||
        push!(out, "negative missed: an @ccall's effects claim passes")
    return out
end

function parity_negatives_missed(wt::Module, definition::Symbol, refuses::Function, passes::Function)::Vector{String}
    local out = String[]
    local V = getfield(wt, :ConstructionViolation)
    local src = getfield(wt, :SRC)
    local plant(name) = (local p = Module(name); Core.eval(p, Meta.parse("import WasmTarget: @parity, @quarantine, @unported")); p)
    # a load the macros refuse at its line: the LoadError Julia wraps the refusal in, unwrapped
    local refused_load(code, file) = try
        Base.include_string(plant(:LoadPlant), code, file); false
    catch e
        while e isa LoadError; e = e.error; end
        e isa V
    end
    if definition === :include_dart
        # the file map made exact (the lead's ruling on M2, A46S2): src is what dev/skeleton.jl writes
        append!(out, skeleton_faults_here())
        append!(out, skeleton_negatives_missed())
        local dir = mktempdir()
        mkpath(joinpath(dir, "julia")); mkpath(joinpath(dir, "wasm_builder", "ir"))
        foreach(f -> write(joinpath(dir, f), "\n"), ("translator.jl", "WasmTarget.jl", joinpath("julia", "x.jl"), joinpath("wasm_builder", "ir", "type.jl")))
        local check = getfield(wt, :check_include_dart)
        passes(() -> check(dir, ["dart2wasm/lib/translator.dart", "wasm_builder/lib/src/ir/type.dart"])) || push!(out, "negative missed: the directory's files, each included, fail")
        refuses(() -> check(dir, ["dart2wasm/lib/translator.dart"])) || push!(out, "negative missed: a file loaded other than by include_dart passes")
        Base.invokelatest(getfield(wt, :_jl_rel), "llvm/lib/Target/WebAssembly/WebAssemblyCFGSort") == "llvm/cfg_sort.jl" ||
            push!(out, "negative missed: an LLVM unit's port is not src/llvm/<its name, snake_case>.jl")
        Base.invokelatest(getfield(wt, :_jl_rel), "compiler-rt/lib/builtins/multi3") == "llvm/compiler_rt/multi3.jl" ||
            push!(out, "negative missed: a compiler-rt unit's port is not src/llvm/compiler_rt/<its name>.jl")
        refuses(() -> check(dir, ["dart2wasm/lib/translator.dart", "wasm_builder/lib/src/ir/type.dart", "dart2wasm/lib/types.dart"])) || push!(out, "negative missed: an included dart file with no source passes")
        refuses(() -> getfield(wt, :include_dart)("dart2wasm/lib/dart2wasm.dart")) || push!(out, "negative missed: a dart file outside the pin table includes")
        # the runtime's files, RUNTIME_FILES: a port at src/runtime/<its path under sdk/lib/_internal/wasm>,
        # a runtime file outside the table refused, a listed one with no source and an unlisted source each
        # failing the directory's check
        local rt = "sdk/lib/_internal/wasm/common/errors_patch.dart"
        Base.invokelatest(getfield(wt, :_jl_rel), rt) == "runtime/common/errors_patch.jl" ||
            push!(out, "negative missed: a runtime file's port is not src/runtime/<its path under sdk/lib/_internal/wasm>.jl")
        refuses(() -> getfield(wt, :include_dart)("sdk/lib/_internal/wasm/common/list.dart")) || push!(out, "negative missed: a runtime file outside RUNTIME_FILES includes")
        refuses(() -> check(dir, ["dart2wasm/lib/translator.dart", "wasm_builder/lib/src/ir/type.dart", rt])) || push!(out, "negative missed: an included runtime file with no source passes")
        mkpath(joinpath(dir, "runtime", "common")); write(joinpath(dir, "runtime", "common", "errors_patch.jl"), "\n")
        refuses(() -> check(dir, ["dart2wasm/lib/translator.dart", "wasm_builder/lib/src/ir/type.dart"])) || push!(out, "negative missed: a runtime source no include loaded passes")
        passes(() -> check(dir, ["dart2wasm/lib/translator.dart", "wasm_builder/lib/src/ir/type.dart", rt])) || push!(out, "negative missed: a runtime source its include loaded fails")
        rm(dir; recursive = true)
        append!(out, patch_negatives_missed(wt, refuses, passes))
        # two passes: a method naming a type a later file declares loads; two declarations that need
        # each other refuse; one name in two modules (dart's import prefixes) loads in both
        local two = getfield(wt, :_load_two_pass!)
        local files = mktempdir()
        local file(name, code) = (local p = joinpath(files, name); write(p, code); p)
        local a = file("a.jl", "@parity \"dart2wasm/lib/translator.dart:1 Translator.useB\" use_b(b::B)::Int = 1\n")
        local b = file("b.jl", "@parity \"dart2wasm/lib/types.dart:1 B\" struct B\n    c::C\n    B(c::C) = new(c)\nend\n@parity \"dart2wasm/lib/types.dart:9 C\" struct C\n    C() = new()\nend\n")
        local fwd = plant(:ForwardPlant)
        passes(() -> (two(Tuple{Module,String}[(fwd, a), (fwd, b)]); Base.invokelatest(() -> fwd.use_b(fwd.B(fwd.C())))) == 1 ? 0 : 1) ||
            push!(out, "negative missed: a method naming a type a later file declares does not load")
        # a method an earlier file adds to a function a later file's marked definition binds loads
        local impl = file("impl.jl", "@parity \"dart2wasm/lib/types.dart:3 C.serialize\" Main.ForwardFnPlant.serialize(c::Main.ForwardFnPlant.C)::Int = 2\n")
        local decl = file("decl.jl", "@parity \"dart2wasm/lib/types.dart:9 C\" struct C\n    C() = new()\nend\n@parity \"dart2wasm/lib/translator.dart:5 Translator.serialize\" serialize(x::Int)::Int = 1\n")
        local fwdfn = Core.eval(Main, :(module ForwardFnPlant; import WasmTarget: @parity, @unported; end))
        passes(() -> (two(Tuple{Module,String}[(fwdfn, impl), (fwdfn, decl)]); Base.invokelatest(() -> fwdfn.serialize(fwdfn.C())) == 2 ? 0 : 1)) ||
            push!(out, "negative missed: a method an earlier file adds to a function a later file binds does not load")
        # a package's member function defined only from its prefixed library (`WasmBuilder.f` in an ir
        # file): declared in the package module, loaded, and counted as made by its marked definition
        local host = Module(:PackageHostPlant)
        Core.eval(host, Meta.parse("import WasmTarget: @parity, @quarantine, @unported"))
        Base.include_string(host, "@quarantine \"a package\" Core.Module module PkgQ\nimport WasmTarget: @parity, @unported, @quarantine\n" *
            "@quarantine \"a prefixed library\" Core.Module module IR\nimport WasmTarget: @parity, @unported\nimport ..PkgQ\nend\nend\n", "/plant/src/julia/pk.jl")
        local pkgq = Base.invokelatest(getproperty, host, :PkgQ)
        local irf = file("ir_member.jl", "@parity \"wasm_builder/lib/src/ir/types.dart:1 Types.serializeIr\" PkgQ.serialize_ir(x::Int)::Int = 1\n")
        passes(() -> (two(Tuple{Module,String}[(pkgq.IR, irf)]); Base.invokelatest(() -> pkgq.serialize_ir(1)) == 1 ? Base.invokelatest(getfield(wt, :check_parity), pkgq, files) : 1)) ||
            push!(out, "negative missed: a package member defined only from its prefixed library does not load or is counted unmarked")
        # a mutable struct's `const f::T` field orders its declaration after T's
        local mut = file("mut.jl", "@parity \"dart2wasm/lib/types.dart:1 B\" mutable struct B\n    const c::C\n    B(c::C) = new(c)\nend\n@parity \"dart2wasm/lib/types.dart:9 C\" struct C\n    C() = new()\nend\n")
        local mutp = plant(:MutableConstPlant)
        passes(() -> (two(Tuple{Module,String}[(mutp, mut)]); Base.invokelatest(() -> mutp.B(mutp.C()).c isa mutp.C) ? 0 : 1)) ||
            push!(out, "negative missed: a mutable struct's const field does not order its declaration after the field's type")
        local cyc = file("c.jl", "@parity \"dart2wasm/lib/types.dart:1 B\" struct B\n    c::C\n    B(c::C) = new(c)\nend\n@parity \"dart2wasm/lib/types.dart:9 C\" struct C\n    b::B\n    C(b::B) = new(b)\nend\n")
        refuses(() -> two(Tuple{Module,String}[(plant(:CyclePlant), cyc)])) || push!(out, "negative missed: two declarations that need each other load")
        local pkg = plant(:PackagePlant)
        Core.eval(pkg, :(module IR; import WasmTarget: @parity, @unported; end))
        local outer = file("o.jl", "@parity \"wasm_builder/lib/src/builder/instructions.dart:1 TryTableCatch\" struct TryTableCatch\n    ir::IR.TryTableCatch\n    TryTableCatch(ir::IR.TryTableCatch) = new(ir)\nend\n")
        local inner = file("i.jl", "@parity \"wasm_builder/lib/src/ir/instruction.dart:1 TryTableCatch\" struct TryTableCatch\n    TryTableCatch() = new()\nend\n")
        passes(() -> (two(Tuple{Module,String}[(pkg, outer), (pkg.IR, inner)]); Base.invokelatest(() -> fieldtype(pkg.TryTableCatch, 1) === pkg.IR.TryTableCatch) ? 0 : 1)) ||
            push!(out, "negative missed: one name in a package and its prefixed library's module does not load in both")
        rm(files; recursive = true)
        local modof(k) = Base.invokelatest(getfield(wt, :_module_of), k)
        (modof("wasm_builder/lib/src/ir/type.dart") === wt.WasmBuilder.IR && modof("wasm_builder/lib/src/builder/module.dart") === wt.WasmBuilder &&
         modof("dart2wasm/lib/util.dart") === wt.Dart2Wasm.Util && modof("dart2wasm/lib/js/runtime_generator.dart") === wt.Dart2Wasm.JS &&
         modof("dart2wasm/lib/target.dart") === wt.Dart2Wasm) || push!(out, "negative missed: a dart file loads into another module than its package's or prefixed library's")
    elseif definition === :parity
        local m = plant(:ParityPlant)
        Base.include_string(m, """
            @parity "dart2wasm/lib/translator.dart:10 Translator" struct Translator; Translator() = new(); end
            @parity "dart2wasm/lib/translator.dart:20 Translator.translateType" @unported function translate_type(t::Translator, n::Int) end
            @parity "dart2wasm/lib/translator.dart:30 Translator.isStruct" is_struct(t::Translator)::Bool = (local f = () -> true; f())
            """, "/plant/src/translator.jl")
        passes(() -> getfield(wt, :check_parity)(m, "/plant/src")) || push!(out, "negative missed: definitions each carrying @parity fail")
        local stub = try; Base.invokelatest(() -> m.translate_type(m.Translator(), 1)); nothing; catch e; e; end
        (stub isa getfield(wt, :RejectionError) && Base.invokelatest(==, stub.rejection, Base.invokelatest(getfield(wt, :Unported), "dart2wasm/lib/translator.dart:20 Translator.translateType"))) ||
            push!(out, "negative missed: an @unported stub does not reject with its @parity's anchor")
        # an @unported struct has no value: no singleton instance, and its one constructor rejects
        local ss = plant(:StubStructPlant)
        Base.include_string(ss, "@parity \"dart2wasm/lib/translator.dart:10 Translator\" @unported struct Translator end\n", "/plant/src/translator.jl")
        local made = try; Base.invokelatest(() -> ss.Translator()); nothing; catch e; e; end
        (!isdefined(ss.Translator, :instance) && made isa getfield(wt, :RejectionError)) ||
            push!(out, "negative missed: an @unported struct has a value (a singleton instance, or a constructor that returns)")
        local bare = plant(:BarePlant)
        Base.include_string(bare, "@parity \"dart2wasm/lib/types.dart:5 isNullable\" is_nullable(x::Int) = x\nhelper(x::Int) = x\n", "/plant/src/types.jl")
        refuses(() -> getfield(wt, :check_parity)(bare, "/plant/src")) || push!(out, "negative missed: a method with no @parity passes")
        local root = plant(:RootPlant)
        Base.include_string(root, "const ROOT = 1\n", "/plant/src/WasmTarget.jl")
        refuses(() -> getfield(wt, :check_parity)(root, "/plant/src")) || push!(out, "negative missed: a binding no definition marks passes")
        refused_load("@parity \"dart2wasm/lib/dart2wasm.dart:1 main\" main() = 0", "/plant/src/x.jl") || push!(out, "negative missed: an anchor outside the pin table loads")
        refused_load("@parity \"dart2wasm/lib/translator.dart Translator\" struct Translator; Translator() = new(); end", "/plant/src/x.jl") || push!(out, "negative missed: an anchor with no line loads")
        refused_load("@parity \"dart2wasm/lib/translator.dart:9 Translator.translateType\" translateType(x::Int) = x", "/plant/src/x.jl") || push!(out, "negative missed: a name not the rule's loads")
        refused_load("@parity \"dart2wasm/lib/translator.dart:9 Translator\" struct Translator; Translator() = new(); end", joinpath(src, "julia", "plant.jl")) || push!(out, "negative missed: @parity in src/julia loads")
        refused_load("@parity \"dart2wasm/lib/translator.dart:9 Translator\" struct Translator; Translator() = new(); end", joinpath(src, "plant.jl")) || push!(out, "negative missed: @parity in a src file include_dart did not load loads")
        refused_load("@unported f(x::Int) = nothing", "/plant/src/x.jl") || push!(out, "negative missed: @unported outside @parity loads")
        refused_load("@parity \"dart2wasm/lib/translator.dart:9 Translator.foo\" @unported foo(x::Int) = x", "/plant/src/x.jl") || push!(out, "negative missed: an @unported stub with a body loads")
        # identity: a Base method written on the line of a marked definition is made by no definition
        local sameline = plant(:SameLinePlant)
        Base.include_string(sameline, "@parity \"dart2wasm/lib/translator.dart:1 Translator\" struct Translator; Translator() = new(); end; Base.length(t::Translator) = 0\n", "/plant/src/translator.jl")
        refuses(() -> getfield(wt, :check_parity)(sameline, "/plant/src")) || push!(out, "negative missed: a method on a marked definition's line, made by none, passes")
        # @enum: the methods Julia writes for a registered enum are its; an unregistered one refuses
        local enum = plant(:EnumPlant)
        Base.include_string(enum, "@parity \"dart2wasm/lib/translator.dart:1 Kind\" @enum Kind kind_a kind_b\n", "/plant/src/translator.jl")
        passes(() -> getfield(wt, :check_parity)(enum, "/plant/src")) || push!(out, "negative missed: a registered @enum's own methods fail")
        local bare_enum = plant(:BareEnumPlant)
        Base.include_string(bare_enum, "@enum Kind kind_a kind_b\n", "/plant/src/translator.jl")
        refuses(() -> getfield(wt, :check_parity)(bare_enum, "/plant/src")) || push!(out, "negative missed: an unregistered @enum passes")
        # names: a dart keyword name is var"<name>", Object's toString and hashCode are Base.show and Base.hash
        local keyword = plant(:KeywordPlant)
        Base.include_string(keyword, "@parity \"wasm_builder/lib/src/builder/exports.dart:1 ExportsBuilder.export\" var\"export\"(x::Int) = x\n" *
            "@parity \"dart2wasm/lib/translator.dart:1 Translator\" struct Translator; Translator() = new(); end\n" *
            "@parity \"dart2wasm/lib/translator.dart:2 Translator.toString\" Base.show(io::IO, t::Translator) = print(io, 0)\n" *
            "@parity \"dart2wasm/lib/translator.dart:3 Translator.hashCode\" Base.hash(t::Translator, h::UInt) = h\n", "/plant/src/x.jl")
        refused_load("@parity \"wasm_builder/lib/src/builder/exports.dart:1 ExportsBuilder.export\" export_(x::Int) = x", "/plant/src/x.jl") ||
            push!(out, "negative missed: a keyword name spelled with a trailing _ loads")
        refused_load("@parity \"dart2wasm/lib/translator.dart:2 Translator.toString\" to_string(x::Int) = x", "/plant/src/x.jl") ||
            push!(out, "negative missed: toString spelled to_string, not Base.show, loads")
        # anchor_of: a definition's anchor read from the registry by the object it binds, one or none
        local anchor_of(f) = Base.invokelatest(getfield(wt, :anchor_of), f)
        (try; anchor_of(Base.invokelatest(getproperty, m, :translate_type)) == "dart2wasm/lib/translator.dart:20 Translator.translateType"; catch; false; end) ||
            push!(out, "negative missed: anchor_of does not read a definition's anchor from the registry")
        refuses(() -> anchor_of(Base.sin)) || push!(out, "negative missed: anchor_of answers for a function no @parity defines")
        local snake(s) = Base.invokelatest(getfield(wt, :snake), s)
        (snake("toJSON") == "to_json" && snake("i32Const") == "i32_const" && snake("_translateType") == "_translate_type" && snake("HTMLParser") == "html_parser") ||
            push!(out, "negative missed: the snake rule")
    elseif definition === :check_anchors_resolve
        # a dart file at a planted pin: each declaration form, and lines that declare something else
        local dart = """
            class Translator {
              Translator(this.x);
              final int x;
              int translateType(int t) => t;
              bool get isStruct => true;
              bool operator ==(Object o) => true;
              Translator.named();
            }

            extension on Translator {
              void helper() {}
            }

            // translateType, in a comment
            int topLevel(int x) => x;
            """
        local lines = split(chomp(dart), '\n'; keepempty = true) .|> String
        local declares(ln, s) = Base.invokelatest(getfield(wt, :_declares), lines, ln, s) === nothing
        (declares(1, "Translator") && declares(2, "Translator") && declares(3, "Translator.x") && declares(4, "Translator.translateType") &&
         declares(5, "Translator.isStruct") && declares(6, "Translator.==") && declares(7, "Translator.named") && declares(11, "helper") &&
         declares(15, "topLevel")) || push!(out, "negative missed: a dart declaration form does not resolve")
        declares(5, "Translator.translateType") && push!(out, "negative missed: an anchor moved a line resolves")
        declares(11, "Translator.translateType") && push!(out, "negative missed: an anchor in another declaration's body resolves")
        declares(14, "translateType") && push!(out, "negative missed: an anchor at a comment resolves")
        declares(40, "topLevel") && push!(out, "negative missed: an anchor past the file's end resolves")
        declares(4, "Translator") && push!(out, "negative missed: a member's line resolves as its class")
        local sdk = mktempdir()
        mkpath(joinpath(sdk, "pkg", "dart2wasm", "lib")); write(joinpath(sdk, "pkg", "dart2wasm", "lib", "translator.dart"), dart)
        mkpath(joinpath(sdk, ".git")); write(joinpath(sdk, ".git", "HEAD"), "0123456789012345678901234567890123456789\n")
        local good = plant(:ResolvePlant)
        Base.include_string(good, "@parity \"dart2wasm/lib/translator.dart:4 Translator.translateType\" @unported function translate_type(t::Int) end\n", "/plant/src/translator.jl")
        local moved = plant(:MovedPlant)
        Base.include_string(moved, "@parity \"dart2wasm/lib/translator.dart:5 Translator.translateType\" @unported function translate_type(t::Int) end\n", "/plant/src/translator.jl")
        local check = getfield(wt, :check_anchors_resolve)
        passes(() -> check(good, sdk)) || push!(out, "negative missed: an anchor that resolves fails")
        refuses(() -> check(moved, sdk)) || push!(out, "negative missed: an anchor moved a line passes the load's check")
        Base.invokelatest(getfield(wt, :_head_commit), sdk) == "0123456789012345678901234567890123456789" ||
            push!(out, "negative missed: a checkout's HEAD is misread")
        rm(sdk; recursive = true)
        local pm = match(r"\b([0-9a-f]{40})\b", _text(joinpath(ROOT, "dev", "PARITY_MASTER.md")))
        (pm !== nothing && pm.captures[1] == getfield(wt, :PIN)) || push!(out, "src/julia/parity.jl's PIN is not the commit dev/PARITY_MASTER.md pins")
        # an LLVM source at a planted llvm pin (D42): each C++ declaration form, and lines that declare
        # something else
        local cpp = """
            namespace {
            class WebAssemblyCFGStackify final : public MachineFunctionPass {
              SmallVector<MachineBasicBlock *, 8> ScopeTops;
              void updateScopeTops(MachineBasicBlock *Begin, MachineBasicBlock *End) {
                int BeginNo = Begin->getNumber();
              }
            public:
              WebAssemblyCFGStackify() : MachineFunctionPass(ID) {}
            };
            } // end anonymous namespace

            // sortBlocks, in a comment
            static void sortBlocks(MachineFunction &MF,
                                   const MachineLoopInfo &MLI) {
            }
            void WebAssemblyCFGStackify::placeBlockMarker(MachineBasicBlock &MBB) {
            }
            void LoopInfoBase<BlockT, LoopT>::analyze(const DomTreeBase<BlockT> &DomTree) {
            """
        local clines = split(chomp(cpp), '\n'; keepempty = true) .|> String
        local cdeclares(ln, s) = Base.invokelatest(getfield(wt, :_cpp_declares), clines, ln, s) === nothing
        (cdeclares(2, "WebAssemblyCFGStackify") && cdeclares(3, "WebAssemblyCFGStackify::ScopeTops") &&
         cdeclares(4, "WebAssemblyCFGStackify::updateScopeTops") && cdeclares(8, "WebAssemblyCFGStackify::WebAssemblyCFGStackify") &&
         cdeclares(13, "sortBlocks") && cdeclares(16, "WebAssemblyCFGStackify::placeBlockMarker") && cdeclares(18, "LoopInfoBase::analyze")) ||
            push!(out, "negative missed: a C++ declaration form does not resolve")
        cdeclares(5, "WebAssemblyCFGStackify::updateScopeTops") && push!(out, "negative missed: an LLVM anchor moved a line resolves")
        cdeclares(5, "WebAssemblyCFGStackify::getNumber") && push!(out, "negative missed: a call in a member's body resolves as a member")
        cdeclares(12, "sortBlocks") && push!(out, "negative missed: an LLVM anchor at a comment resolves")
        cdeclares(14, "sortBlocks") && push!(out, "negative missed: a continued parameter line resolves as its function")
        cdeclares(40, "sortBlocks") && push!(out, "negative missed: an LLVM anchor past the file's end resolves")
        cdeclares(3, "WebAssemblyCFGStackify") && push!(out, "negative missed: a member's line resolves as its class")
        cdeclares(16, "SortRegionInfo::placeBlockMarker") && push!(out, "negative missed: another class's out-of-line member resolves")
        cdeclares(13, "WebAssemblyCFGStackify::sortBlocks") && push!(out, "negative missed: a free function resolves as a member")
        local llvm = mktempdir()
        mkpath(joinpath(llvm, "llvm", "lib", "Target", "WebAssembly"))
        write(joinpath(llvm, "llvm", "lib", "Target", "WebAssembly", "WebAssemblyCFGStackify.cpp"), cpp)
        local fault(a) = Base.invokelatest(getfield(wt, :_anchor_fault), llvm, a)
        fault("llvm/lib/Target/WebAssembly/WebAssemblyCFGStackify.cpp:4 WebAssemblyCFGStackify::updateScopeTops") === nothing ||
            push!(out, "negative missed: an LLVM anchor that resolves in the planted checkout fails")
        fault("llvm/lib/Target/WebAssembly/WebAssemblyCFGStackify.cpp:5 WebAssemblyCFGStackify::updateScopeTops") === nothing &&
            push!(out, "negative missed: an LLVM anchor moved a line passes the load's check")
        fault("llvm/lib/Target/WebAssembly/WebAssemblyCFGStackify.h:4 WebAssemblyCFGStackify::updateScopeTops") === nothing &&
            push!(out, "negative missed: an LLVM anchor in a file the llvm pin lacks passes")
        rm(llvm; recursive = true)
        refused_load("@parity \"llvm/lib/Target/WebAssembly/WebAssemblyNoSuchPass.cpp:1 noSuchPass\" no_such_pass(x::Int) = x", "/plant/src/x.jl") ||
            push!(out, "negative missed: an LLVM anchor outside the LLVM pin table loads")
        # one parser for both pins: each form's parts, and a symbol of the other pin's form refused
        local parse(x) = Base.invokelatest(getfield(wt, :parse_anchor), x)
        local pa = parse("llvm/lib/Target/WebAssembly/WebAssemblyCFGSort.cpp:183 WebAssemblyCFGStackify::placeMarkers")
        (pa !== nothing && pa.pin === :llvm && pa.unit == "llvm/lib/Target/WebAssembly/WebAssemblyCFGSort" && pa.line == 183 &&
         pa.symbol == "WebAssemblyCFGStackify.placeMarkers" && pa.file == "llvm/lib/Target/WebAssembly/WebAssemblyCFGSort.cpp") ||
            push!(out, "negative missed: an LLVM anchor's parts misread")
        local pd = parse("dart2wasm/lib/translator.dart:4 Translator.translateType")
        (pd !== nothing && pd.pin === :dart && pd.unit == "dart2wasm/lib/translator.dart" && pd.file == "pkg/dart2wasm/lib/translator.dart") ||
            push!(out, "negative missed: a dart anchor's parts misread")
        parse("dart2wasm/lib/translator.dart:4 Translator::translateType") === nothing || push!(out, "negative missed: a dart anchor with a C++ member reads")
        parse("llvm/lib/Target/WebAssembly/WebAssemblyCFGSort.cpp:183 X.m") === nothing || push!(out, "negative missed: an LLVM anchor with a dart member reads")
        # compiler-rt's builtins, C at the llvm pin: a unit of LLVM_FILES, its file the .c
        local pc = parse("compiler-rt/lib/builtins/multi3.c:40 __multi3")
        (pc !== nothing && pc.pin === :llvm && pc.unit == "compiler-rt/lib/builtins/multi3" && pc.line == 40 &&
         pc.symbol == "__multi3" && pc.file == "compiler-rt/lib/builtins/multi3.c") ||
            push!(out, "negative missed: a compiler-rt anchor's parts misread")
        parse("compiler-rt/lib/builtins/multi3.cpp:40 __multi3") === nothing || push!(out, "negative missed: a compiler-rt anchor on a .cpp file reads")
        local pi = parse("compiler-rt/lib/builtins/int_div_impl.inc:73 __divXi3")
        (pi !== nothing && pi.pin === :llvm && pi.file == "compiler-rt/lib/builtins/int_div_impl.inc") ||
            push!(out, "negative missed: a compiler-rt anchor on the .inc its units include misread")
        parse("llvm/lib/CodeGen/SelectionDAG/LegalizeIntegerTypes.inc:1 X") === nothing || push!(out, "negative missed: an LLVM anchor on a .inc file reads")
        occursin(getfield(wt, :LLVM_PIN), _text(joinpath(ROOT, "dev", "PARITY_MASTER.md"))) ||
            push!(out, "src/julia/parity.jl's LLVM_PIN is not the commit dev/PARITY_MASTER.md pins for llvm-project")
        # the Julia pin (D45): Julia's own C sources at a planted julia checkout, each C form its anchors
        # name (a function, a struct's closing typedef, a tag's typedef, a macro, a builtin's
        # JL_CALLABLE), a moved line, a file the pin lacks and a unit outside JULIA_FILES refused
        local csrc = """
            typedef struct _jl_value_t jl_value_t;
            #define jl_typeof(v) (_jl_typeof((jl_value_t*)(v)))
            typedef struct {
                size_t length;
            } jl_genericmemory_t;
            JL_DLLEXPORT jl_genericmemory_t *jl_alloc_genericmemory(jl_value_t *mtype, size_t nel)
            {
                return NULL;
            }
            JL_CALLABLE(jl_f_memoryrefnew)
            {
            }
            """
        local jl = mktempdir()
        mkpath(joinpath(jl, "src"))
        write(joinpath(jl, "src", "genericmemory.c"), csrc)
        local jfault(a) = Base.invokelatest(getfield(wt, :_anchor_fault), jl, a)
        (jfault("julia/src/genericmemory.c:1 jl_value_t") === nothing && jfault("julia/src/genericmemory.c:2 jl_typeof") === nothing &&
         jfault("julia/src/genericmemory.c:5 jl_genericmemory_t") === nothing && jfault("julia/src/genericmemory.c:6 jl_alloc_genericmemory") === nothing &&
         jfault("julia/src/genericmemory.c:10 jl_f_memoryrefnew") === nothing) ||
            push!(out, "negative missed: a C declaration form of Julia's sources does not resolve")
        jfault("julia/src/genericmemory.c:7 jl_alloc_genericmemory") === nothing && push!(out, "negative missed: a Julia anchor moved a line passes the load's check")
        jfault("julia/src/genericmemory.c:5 jl_value_t") === nothing && push!(out, "negative missed: a Julia anchor naming another typedef passes")
        jfault("julia/src/codegen.cpp:6 jl_alloc_genericmemory") === nothing && push!(out, "negative missed: a Julia anchor in a file the julia pin lacks passes")
        # the femtolisp parser's Scheme (julia/src/julia-parser.scm, a unit of JULIA_FILES): a column-0 `(define name` or
        # `(define (name` declares name; a define of another name, a line that is no top-level define and a femtolisp name
        # in a C unit refused, each by its words
        write(joinpath(jl, "src", "julia-parser.scm"), """
            (define (add-dots ops) (append! ops ops))
            (define prec-pair (add-dots '(=>)))
            ;; a comment
              (define indented 1)
            (define operator? (SuffSet operators))
            """)
        (jfault("julia/src/julia-parser.scm:1 add-dots") === nothing && jfault("julia/src/julia-parser.scm:2 prec-pair") === nothing &&
         jfault("julia/src/julia-parser.scm:5 operator?") === nothing) ||
            push!(out, "negative missed: a femtolisp define of the parser's does not resolve")
        occursin("defines prec-pair, not operator?", something(jfault("julia/src/julia-parser.scm:2 operator?"), "")) ||
            push!(out, "negative missed: a Scheme anchor whose (define names another definition passes, or is refused by other words")
        occursin("no top-level (define", something(jfault("julia/src/julia-parser.scm:3 operator?"), "")) ||
            push!(out, "negative missed: a Scheme anchor on a comment line passes, or is refused by other words")
        occursin("no top-level (define", something(jfault("julia/src/julia-parser.scm:4 indented"), "")) ||
            push!(out, "negative missed: a Scheme anchor on an indented define passes, or is refused by other words")
        parse("julia/src/genericmemory.c:1 prec-pair") === nothing ||
            push!(out, "negative missed: a femtolisp name in a C unit reads as an anchor")
        # a unit of Julia's compiler in Julia (julia/Compiler/src/typeinfer): the line begins a definition of the
        # symbol, read by Julia's parser; a call in a body, a comment and another definition's name refused
        mkpath(joinpath(jl, "Compiler", "src"))
        write(joinpath(jl, "Compiler", "src", "typeinfer.jl"),
              "# the compiler's entry\nfunction typeinf_code(interp, mi, run_optimizer::Bool)\n    return typeinf_frame(interp, mi, run_optimizer)\nend\ntypeinf_type(interp, match) = nothing\n")
        (jfault("julia/Compiler/src/typeinfer.jl:2 typeinf_code") === nothing && jfault("julia/Compiler/src/typeinfer.jl:5 typeinf_type") === nothing) ||
            push!(out, "negative missed: a Julia definition in a unit of Julia's compiler does not resolve")
        jfault("julia/Compiler/src/typeinfer.jl:3 typeinf_frame") === nothing && push!(out, "negative missed: a Julia anchor at a call in a body passes")
        jfault("julia/Compiler/src/typeinfer.jl:1 typeinf_code") === nothing && push!(out, "negative missed: a Julia anchor at a comment passes")
        jfault("julia/Compiler/src/typeinfer.jl:2 typeinf_type") === nothing && push!(out, "negative missed: a Julia anchor naming another definition passes")
        parse("llvm/lib/Target/WebAssembly/WebAssemblyCFGSort.jl:1 X") === nothing || push!(out, "negative missed: an LLVM anchor on a .jl file reads")
        # a unit of Base in Julia (julia/base/array): each definition form, Julia's parser reading the line
        mkpath(joinpath(jl, "base"))
        write(joinpath(jl, "base", "array.jl"),
              "const DIMS = 3\nmacro bounds(x)\n    x\nend\nmutable struct Holder\n    x::Int\nend\nlength(a::Holder) = 1\nfunction setindex!(a::Holder, v, i::Int)\n    a.x = v\nend\n")
        all(a -> jfault(a) === nothing, ("julia/base/array.jl:1 DIMS", "julia/base/array.jl:2 bounds", "julia/base/array.jl:5 Holder",
                                         "julia/base/array.jl:8 length", "julia/base/array.jl:9 setindex!")) ||
            push!(out, "negative missed: a definition form of Base's Julia (const, macro, struct, short and long function) does not resolve")
        jfault("julia/base/array.jl:6 x") === nothing && push!(out, "negative missed: a Julia anchor at a struct's field passes")
        jfault("julia/base/array.jl:10 setindex!") === nothing && push!(out, "negative missed: a Julia anchor at an assignment in a body passes")
        rm(jl; recursive = true)
        refused_load("@parity \"julia/src/nosuchfile.c:1 jl_nothing\" jl_nothing(x::Int) = x", "/plant/src/x.jl") ||
            push!(out, "negative missed: a Julia anchor outside the Julia pin table loads")
        local pj = parse("julia/src/genericmemory.c:75 jl_alloc_genericmemory")
        (pj !== nothing && pj.pin === :julia && pj.unit == "julia/src/genericmemory" && pj.file == "src/genericmemory.c" && pj.line == 75 &&
         pj.symbol == "jl_alloc_genericmemory") || push!(out, "negative missed: a Julia anchor's parts misread")
        parse("llvm/lib/Target/WebAssembly/WebAssemblyCFGSort.c:183 X") === nothing || push!(out, "negative missed: an LLVM anchor on a .c file reads")
        # JULIA_PIN is the commit dev/PARITY_MASTER.md pins, with its version; a julia of that version's
        # series (1.12.x) runs that commit, or the pin moves with it (A66E3)
        append!(out, julia_pin_faults(getfield(wt, :JULIA_PIN), _text(joinpath(ROOT, "dev", "PARITY_MASTER.md")), VERSION, Base.GIT_VERSION_INFO.commit))
        local jpin = "6d172b025e4befc4d274d9fbc9339917a8a86b65"
        local jpm = "julia WasmTarget runs, JuliaLang/julia **`$jpin`** (v1.12.7),"
        isempty(julia_pin_faults(jpin, jpm, v"1.12.7", jpin)) || push!(out, "negative missed: the pinned julia at its commit fails")
        isempty(julia_pin_faults(jpin, jpm, v"1.13.1", "0"^40)) || push!(out, "negative missed: a julia of another series compared with the pin")
        isempty(julia_pin_faults(jpin, jpm, v"1.12.8", "0"^40)) && push!(out, "negative missed: a julia of the pinned series at another commit passes")
        isempty(julia_pin_faults(jpin, jpm, v"1.12.7", "0"^40)) && push!(out, "negative missed: the pinned version at another commit passes")
        isempty(julia_pin_faults(jpin, replace(jpm, jpin => "0"^40), v"1.12.7", jpin)) && push!(out, "negative missed: a JULIA_PIN dev/PARITY_MASTER.md does not pin passes")
        isempty(julia_pin_faults(jpin, replace(jpm, " (v1.12.7)" => ""), v"1.12.7", jpin)) && push!(out, "negative missed: a Julia pin dev/PARITY_MASTER.md gives no version passes")
        # D45's pinned sources, read against planted checkouts: a dart file of the sdk (a front_end file
        # cited by its path) and Julia's C sources
        local fe = mktempdir()
        mkpath(joinpath(fe, "pkg", "front_end", "lib", "src", "kernel"))
        write(joinpath(fe, "pkg", "front_end", "lib", "src", "kernel", "late_lowering.dart"),
              "// Copyright (c) 2016, the Dart project authors.\nIsSetEncoding computeIsSetEncoding(DartType type, IsSetStrategy isSetStrategy) {\n" *
              "  return computeIsSetEncoding(type, isSetStrategy);\n}\nclass WasmArray<T> {\n  external factory WasmArray(int length);\n" *
              "  external void operator []=(int index, T value);\n}\n")
        local jq = mktempdir()
        mkpath(joinpath(jq, "src"))
        write(joinpath(jq, "src", "genericmemory.c"), csrc)
        mkpath(joinpath(jq, "Compiler", "src"))
        write(joinpath(jq, "Compiler", "src", "typeinfer.jl"), "function typeinf_code(interp, mi, run_optimizer::Bool)\n    return nothing\nend\n")
        local cpin(p) = p === :julia ? jq : nothing
        # a @quarantine reason with a resolving precedent passes, one with none (or an invented one) must be
        # on the exact debt list, and a debt line naming a definition now pinned or gone refuses
        local qp = plant(:QuarantinePinPlant)
        Base.include_string(qp, "@quarantine \"Julia's vectors\" Base.Vector qf(x::Vector{Int}) = x\n" *
            "@quarantine \"Julia's vectors, precedent(rust: library/alloc/src/vec/mod.rs:400 Vec)\" Base.Vector qg(x::Vector{Int}) = x\n" *
            "@quarantine \"Julia's vectors, as dart2wasm/lib/translator.dart:1 Translator\" Base.Vector qh(x::Vector{Int}) = x\n" *
            "@quarantine \"Julia's late fields, precedent(dart: pkg/front_end/lib/src/kernel/late_lowering.dart:2 computeIsSetEncoding)\" Base.Vector qk(x::Vector{Int}) = x\n" *
            "@quarantine \"Julia's vectors\" Base.Vector qm(x::Vector{Int}) = x\n" *
            "@quarantine \"Julia's late fields, precedent(dart: pkg/front_end/lib/src/kernel/late_lowering.dart:2 computeIsSetEncoding)\" Base.Vector qm(x::Vector{String}) = x\n", "/plant/src/julia/q.jl")
        # qm's two methods, one unpinned: its line names it by its signature, the name alone covering neither
        local qm = "julia/q.jl qm(x::Vector{Int})"
        local qcheck(debt, m = [qm]) = getfield(wt, :check_quarantine_pinned)(qp, "/plant/src", fe, vcat(debt, m))
        local qlisted = ["julia/q.jl qf", "julia/q.jl qg", "julia/q.jl qh"]
        refuses(() -> qcheck(qlisted, ["julia/q.jl qm"])) || push!(out, "negative missed: a debt line naming a function of several methods by its name alone passes")
        refuses(() -> qcheck(qlisted, ["julia/q.jl qm(x::Vector{String})"])) ||
            push!(out, "negative missed: a debt line naming a pinned method stands for its unpinned sibling of one name")
        passes(() -> qcheck(["julia/q.jl qf", "julia/q.jl qg", "julia/q.jl qh"])) || push!(out, "negative missed: the unpinned definitions, each listed, fail")
        refuses(() -> qcheck(["julia/q.jl qf", "julia/q.jl qh"])) || push!(out, "negative missed: an invented precedent (an ecosystem no pin table holds) pins a @quarantine")
        refuses(() -> qcheck(["julia/q.jl qg", "julia/q.jl qh"])) || push!(out, "negative missed: an unpinned @quarantine the debt list does not name passes")
        refuses(() -> qcheck(["julia/q.jl qf", "julia/q.jl qg"])) || push!(out, "negative missed: an anchor that cannot be resolved (a file the pin lacks) pins a @quarantine")
        refuses(() -> qcheck(["julia/q.jl qf", "julia/q.jl qg", "julia/q.jl qh", "julia/q.jl qk"])) || push!(out, "negative missed: a debt line naming a pinned definition passes")
        refuses(() -> qcheck(["julia/q.jl qf", "julia/q.jl qg", "julia/q.jl qh", "julia/q.jl gone"])) || push!(out, "negative missed: a debt line naming a definition that is gone passes")
        # the pin form (1.K): a pin"…" of one citation that resolves pins its definition; one of two citations,
        # one that does not resolve, and `unpinned` unlisted are refused; `unpinned` listed passes; a pin that is
        # neither a pin literal nor `unpinned` refused where it is written
        local qf = plant(:PinFormPlant)
        Base.include_string(qf, "@quarantine pin\"pkg/front_end/lib/src/kernel/late_lowering.dart:2 computeIsSetEncoding\" \"Julia's late fields\" Base.Vector fa(x::Vector{Int}) = x\n" *
            "@quarantine pin\"pkg/front_end/lib/src/kernel/late_lowering.dart:2 computeIsSetEncoding, pkg/front_end/lib/src/kernel/late_lowering.dart:2 computeIsSetEncoding\" \"two\" Base.Vector fb(x::Vector{Int}) = x\n" *
            "@quarantine pin\"pkg/front_end/lib/src/kernel/late_lowering.dart:1 computeIsSetEncoding\" \"moved\" Base.Vector fc(x::Vector{Int}) = x\n" *
            "@quarantine unpinned \"Julia's vectors\" Base.Vector fd(x::Vector{Int}) = x\n", "/plant/src/julia/f.jl")
        local fcheck(debt) = getfield(wt, :check_quarantine_pinned)(qf, "/plant/src", fe, debt)
        passes(() -> fcheck(["julia/f.jl fb", "julia/f.jl fc", "julia/f.jl fd"])) || push!(out, "negative missed: a pin of one resolving citation, with the rest listed, fails")
        refuses(() -> fcheck(["julia/f.jl fc", "julia/f.jl fd"])) || push!(out, "negative missed: a pin of two citations pins its definition")
        refuses(() -> fcheck(["julia/f.jl fb", "julia/f.jl fd"])) || push!(out, "negative missed: a pin at a moved line pins its definition")
        refuses(() -> fcheck(["julia/f.jl fb", "julia/f.jl fc"])) || push!(out, "negative missed: `unpinned` with no debt line passes")
        refuses(() -> fcheck(["julia/f.jl fa", "julia/f.jl fb", "julia/f.jl fc", "julia/f.jl fd"])) || push!(out, "negative missed: a debt line naming a definition its pin pins passes")
        (try; Base.include_string(plant(:BadPinPlant), "@quarantine 42 \"x\" Base.Vector fe(x::Vector{Int}) = x\n", "/plant/src/julia/g.jl"); false
         catch e; occursin("is neither a pin", sprint(showerror, e)); end) ||
            push!(out, "negative missed: a pin that is neither a pin literal nor `unpinned` is admitted")
        # the no-counterpart list (A90E1): a line with its reason admits an unpinned definition; one with no reason,
        # one naming a definition with a counterpart (its reason pins a source), one naming none, a line written
        # twice and a key on the debt list too each refused
        local qn = plant(:NoCounterpartPlant)
        Base.include_string(qn, "@quarantine \"WasmTarget's own format\" Base.Vector na(x::Vector{Int}) = x\n" *
            "@quarantine \"Julia's late fields, precedent(dart: pkg/front_end/lib/src/kernel/late_lowering.dart:2 computeIsSetEncoding)\" Base.Vector nb(x::Vector{Int}) = x\n", "/plant/src/julia/n.jl")
        local nlist = joinpath(fe, "no_counterpart.txt")
        local ncheck(text, debt = String[]) = (write(nlist, text); Base.invokelatest(getfield(wt, :check_no_counterpart), qn, "/plant/src", fe, nlist, debt))
        local own = "julia/n.jl na — WasmTarget's own format\n"
        (try ncheck("# the list\n" * own) == ["julia/n.jl na"] catch; false end) || push!(out, "negative missed: an unpinned definition on the no-counterpart list with its reason is refused")
        refuses(() -> ncheck("julia/n.jl na\n")) || push!(out, "negative missed: a no-counterpart line with no reason passes")
        refuses(() -> ncheck(own * "julia/n.jl nb — no counterpart\n")) || push!(out, "negative missed: a no-counterpart line naming a definition with a counterpart passes")
        refuses(() -> ncheck(own * "julia/n.jl gone — no counterpart\n")) || push!(out, "negative missed: a no-counterpart line naming no definition passes")
        refuses(() -> ncheck(own * own)) || push!(out, "negative missed: a no-counterpart line written twice passes")
        refuses(() -> ncheck(own, ["julia/n.jl na"])) || push!(out, "negative missed: a key on both the no-counterpart list and the debt list passes")
        # a near-miss pin, a function whose every citation is a struct (a record cited for its parser, 32dbc45d's
        # StackFrame), is refused at load (check_precedent_kinds); a function citing a function passes, and so does
        # one citing a function beside a struct it names
        mkpath(joinpath(jq, "base"))
        write(joinpath(jq, "base", "stacktraces.jl"), "struct StackFrame\n    func::Symbol\nend\n")
        local qk = plant(:PrecedentKindPlant)
        Base.include_string(qk, "@quarantine \"an anchor's parser, precedent(julia: base/stacktraces.jl:1 StackFrame)\" Base.Vector kc(x::Vector{Int}) = x\n" *
            "@quarantine \"a reader, precedent(julia: Compiler/src/typeinfer.jl:1 typeinf_code)\" Base.Vector kd(x::Vector{Int}) = x\n" *
            "@quarantine \"a reader, precedent(julia: Compiler/src/typeinfer.jl:1 typeinf_code), over julia/base/stacktraces.jl:1 StackFrame\" Base.Vector ke(x::Vector{Int}) = x\n", "/plant/src/julia/k.jl")
        local kinds_msg = try
            Base.invokelatest(getfield(wt, :check_precedent_kinds), qk, "/plant/src", cpin); ""
        catch err
            sprint(showerror, err)
        end
        occursin(r"k\.jl:\d+ kc: a function whose every citation is of the other kind \(julia/base/stacktraces\.jl:1, a type\)", kinds_msg) ||
            push!(out, "negative missed: a function citing a struct (a near-miss pin) passes")
        occursin(r"k\.jl:\d+ kd:", kinds_msg) && push!(out, "negative missed: a function citing a function is refused as a near miss")
        occursin(r"k\.jl:\d+ ke:", kinds_msg) && push!(out, "negative missed: a function citing a function beside a struct it names is refused as a near miss")
        # a precedent resolves as an anchor does, in its ecosystem's pinned checkout, or it pins nothing
        local unp(r) = Base.invokelatest(getfield(wt, :_reason_unpinned), r, fe, cpin)
        unp("as precedent(julia: src/genericmemory.c:6 jl_alloc_genericmemory)") === nothing ||
            push!(out, "negative missed: a Julia precedent that resolves pins nothing")
        unp("as precedent(julia: Compiler/src/typeinfer.jl:1 typeinf_code)") === nothing ||
            push!(out, "negative missed: a precedent in a unit of Julia's compiler that resolves pins nothing")
        unp("as precedent(julia: Compiler/src/typeinfer.jl:2 typeinf_code)") === nothing &&
            push!(out, "negative missed: a precedent in a unit of Julia's compiler at a line that declares nothing pins a @quarantine")
        unp("as precedent(dart: pkg/front_end/lib/src/kernel/late_lowering.dart:1 computeIsSetEncoding)") === nothing &&
            push!(out, "negative missed: a dart precedent at a moved line pins a @quarantine")
        unp("as precedent(dart: pkg/front_end/lib/src/kernel/no_such_file.dart:2 computeIsSetEncoding)") === nothing &&
            push!(out, "negative missed: a dart precedent at a file the pin lacks pins a @quarantine")
        unp("as precedent(dart: pkg/front_end/lib/src/kernel/late_lowering.dart:2)") === nothing &&
            push!(out, "negative missed: a precedent naming no symbol pins a @quarantine")
        unp("as precedent(julia: src/genericmemory.c:7 jl_alloc_genericmemory)") === nothing &&
            push!(out, "negative missed: a Julia precedent at a moved line pins a @quarantine")
        unp("as precedent(julia: Compiler/src/verifytrim.jl:56 mapssavaluetypes)") === nothing &&
            push!(out, "negative missed: a Julia precedent outside JULIA_FILES pins a @quarantine")
        unp("as precedent(llvm: llvm/lib/Target/WebAssembly/WebAssemblyCFGSort.cpp:1 X)") === nothing &&
            push!(out, "negative missed: an LLVM precedent with no LLVM checkout pins a @quarantine")
        unp("julia/src/genericmemory.c:6 jl_alloc_genericmemory, precedent(go: src/runtime/slice.go:1 makeslice)") === nothing &&
            push!(out, "negative missed: an invented precedent beside a resolving anchor pins a @quarantine")
        # every anchor and path citation of a reason resolves, a second one off by a line refused beside a
        # first that resolves (A68S1)
        unp("julia/src/genericmemory.c:6 jl_alloc_genericmemory, as julia/src/genericmemory.c:5 jl_genericmemory_t") === nothing ||
            push!(out, "negative missed: a reason whose two anchors resolve pins nothing")
        unp("julia/src/genericmemory.c:6 jl_alloc_genericmemory, as julia/src/genericmemory.c:7 jl_alloc_genericmemory") === nothing &&
            push!(out, "negative missed: a second anchor off by a line beside one that resolves pins a @quarantine")
        unp("as pkg/front_end/lib/src/kernel/late_lowering.dart:2 computeIsSetEncoding, and pkg/front_end/lib/src/kernel/late_lowering.dart:3 computeIsSetEncoding") === nothing &&
            push!(out, "negative missed: a second path citation off by a line beside one that resolves pins a @quarantine")
        # a citation of any file of the dart checkout by its path (a front_end file): a line of code resolves,
        # a moved line (a comment) does not
        unp("Julia's late fields, as pkg/front_end/lib/src/kernel/late_lowering.dart:2 computeIsSetEncoding") === nothing ||
            push!(out, "negative missed: a front_end citation that resolves pins nothing")
        unp("Julia's late fields, as pkg/front_end/lib/src/kernel/late_lowering.dart:1 computeIsSetEncoding") === nothing &&
            push!(out, "negative missed: a front_end citation at a moved line pins a @quarantine")
        # the cited line declares its symbol (A66S3): an external factory and an operator member resolve; a
        # line that only holds the symbol (a call in a body) and a citation naming no symbol pin nothing
        (unp("as pkg/front_end/lib/src/kernel/late_lowering.dart:6 WasmArray") === nothing &&
         unp("as pkg/front_end/lib/src/kernel/late_lowering.dart:7 WasmArray.[]=") === nothing) ||
            push!(out, "negative missed: a citation of an external factory or an operator member does not resolve")
        unp("as pkg/front_end/lib/src/kernel/late_lowering.dart:3 computeIsSetEncoding") === nothing &&
            push!(out, "negative missed: a citation whose line only holds its symbol (a call) pins a @quarantine")
        unp("as pkg/front_end/lib/src/kernel/late_lowering.dart:2, its line") === nothing &&
            push!(out, "negative missed: a citation naming no symbol pins a @quarantine")
        unp("as pkg/front_end/lib/src/kernel/late_lowering.dart:7 WasmArray.length") === nothing &&
            push!(out, "negative missed: a citation of a member its line does not declare pins a @quarantine")
        rm(fe; recursive = true)
        rm(jq; recursive = true)
        # every unit of JULIA_FILES resolves to a file of the real checkout, where it exists: C or C++, Julia, or the
        # femtolisp parser's Scheme (julia/src/julia-parser.scm, whose operator tables jl_is_operator reads, ast.c:992)
        local jdir = Base.invokelatest(getfield(wt, :_pin_julia))
        if jdir !== nothing
            for u in getfield(wt, :JULIA_FILES)
                any(e -> isfile(joinpath(jdir, u[length("julia/")+1:end] * e)), (".h", ".c", ".cpp", ".jl", ".scm")) ||
                    push!(out, "JULIA_FILES' unit $u has no source at the julia pin")
            end
        end
        # the utf8proc pin, derived from the julia pin (D42, D45): an anchor's parts, a C file of a planted utf8proc
        # checkout resolving at its line, a moved line, another function's name, a file the pin lacks, a .cpp file and a
        # C++ member refused; a precedent(utf8proc: ...) resolving at the checkout `cpin` gives, refused at a moved line,
        # at another name and, located, where there is no checkout; a @parity naming utf8proc refused at load
        local pu = parse("utf8proc/utf8proc.c:242 utf8proc_get_property")
        (pu !== nothing && pu.pin === :utf8proc && pu.unit == "utf8proc/utf8proc" && pu.file == "utf8proc.c" && pu.line == 242 &&
         pu.symbol == "utf8proc_get_property") || push!(out, "negative missed: a utf8proc anchor's parts misread")
        parse("utf8proc/utf8proc.cpp:242 utf8proc_get_property") === nothing || push!(out, "negative missed: a utf8proc anchor on a .cpp file reads")
        parse("utf8proc/utf8proc.c:242 utf8proc::get_property") === nothing || push!(out, "negative missed: a utf8proc anchor with a C++ member reads")
        local u8 = mktempdir()
        write(joinpath(u8, "utf8proc.c"), "static const utf8proc_property_t *unsafe_get_property(utf8proc_int32_t uc) {\n  return utf8proc_properties;\n}\n" *
              "UTF8PROC_DLLEXPORT const utf8proc_property_t *utf8proc_get_property(utf8proc_int32_t uc) {\n" *
              "  return uc < 0 || uc >= 0x110000 ? utf8proc_properties : unsafe_get_property(uc);\n}\n")
        local ufault(a) = Base.invokelatest(getfield(wt, :_anchor_fault), u8, a)
        (ufault("utf8proc/utf8proc.c:4 utf8proc_get_property") === nothing && ufault("utf8proc/utf8proc.c:1 unsafe_get_property") === nothing) ||
            push!(out, "negative missed: a utf8proc function does not resolve at the utf8proc pin")
        ufault("utf8proc/utf8proc.c:5 utf8proc_get_property") === nothing && push!(out, "negative missed: a utf8proc anchor moved a line (a call in a body) passes")
        ufault("utf8proc/utf8proc.c:4 unsafe_get_property") === nothing && push!(out, "negative missed: a utf8proc anchor naming another function passes")
        ufault("utf8proc/utf8proc_data.c:4 utf8proc_get_property") === nothing && push!(out, "negative missed: a utf8proc anchor in a file the utf8proc pin lacks passes")
        local uunp(r, c = p -> p === :utf8proc ? u8 : nothing) = Base.invokelatest(getfield(wt, :_reason_unpinned), r, nothing, c)
        uunp("ports precedent(utf8proc: utf8proc.c:4 utf8proc_get_property)") === nothing ||
            push!(out, "negative missed: a utf8proc precedent that resolves pins nothing")
        uunp("ports utf8proc/utf8proc.c:4 utf8proc_get_property") === nothing || push!(out, "negative missed: a utf8proc anchor in a reason that resolves pins nothing")
        uunp("ports precedent(utf8proc: utf8proc.c:5 utf8proc_get_property)") === nothing && push!(out, "negative missed: a utf8proc precedent at a moved line pins a @quarantine")
        uunp("ports precedent(utf8proc: utf8proc.c:4 utf8proc_category)") === nothing && push!(out, "negative missed: a utf8proc precedent naming another function pins a @quarantine")
        uunp("ports precedent(utf8proc: utf8proc.cpp:4 utf8proc_get_property)") === nothing && push!(out, "negative missed: a utf8proc precedent on a .cpp file pins a @quarantine")
        local unone = uunp("ports precedent(utf8proc: utf8proc.c:4 utf8proc_get_property)", p -> nothing)
        (unone !== nothing && occursin("deps/utf8proc.version", unone) && occursin("dev/fetch_julia.sh", unone)) ||
            push!(out, "negative missed: a utf8proc precedent with no utf8proc checkout pins a @quarantine, or is refused without naming how the pin is made")
        rm(u8; recursive = true)
        (try; Base.include_string(plant(:Utf8procParityPlant), "@parity \"utf8proc/utf8proc.c:242 utf8proc_get_property\" utf8proc_get_property(x::Int) = x", "/plant/src/x.jl"); false
         catch e; while e isa LoadError; e = e.error; end; occursin("names utf8proc", sprint(showerror, e)); end) ||
            push!(out, "negative missed: a @parity naming utf8proc loads")
        # the record of the derived pin: dev/PARITY_MASTER.md names the commit deps/utf8proc.version names at JULIA_PIN,
        # read where the julia checkout holds the file (dev/fetch_julia.sh's sparse list), and the planted records
        local u8sha = "a1b99daa2a3393884220264c927a48ba1251a9c6"
        local u8v = "UTF8PROC_BRANCH=v2.10.0\nUTF8PROC_SHA1=$u8sha\n"
        isempty(utf8proc_pin_faults(u8v, "reads JuliaStrings/utf8proc\n**`$u8sha`** (v2.10.0)")) || push!(out, "negative missed: the recorded utf8proc pin fails")
        isempty(utf8proc_pin_faults(u8v, "reads JuliaStrings/utf8proc **`$("0"^40)`**")) && push!(out, "negative missed: a utf8proc record of another commit passes")
        isempty(utf8proc_pin_faults("UTF8PROC_BRANCH=v2.10.0\n", "JuliaStrings/utf8proc **`$u8sha`**")) && push!(out, "negative missed: a deps/utf8proc.version naming no commit passes")
        if jdir !== nothing && isfile(joinpath(jdir, "deps", "utf8proc.version"))
            append!(out, utf8proc_pin_faults(read(joinpath(jdir, "deps", "utf8proc.version"), String), _text(joinpath(ROOT, "dev", "PARITY_MASTER.md"))))
        end
    else
        local m = plant(:QuarantinePlant)
        Base.include_string(m, "@quarantine \"Julia's vectors\" Base.Vector f(x::Vector{Int}) = [y for y in x]\n", "/plant/src/julia/q.jl")
        passes(() -> getfield(wt, :check_quarantine)(m, "/plant/src")) || push!(out, "negative missed: definitions each carrying @quarantine fail")
        Base.include_string(m, "g(x::Int) = x\n", "/plant/src/julia/r.jl")
        refuses(() -> getfield(wt, :check_quarantine)(m, "/plant/src")) || push!(out, "negative missed: a src/julia method with no @quarantine passes")
        refused_load("@quarantine \"why\" Base.no_such_api h(x::Int) = x", "/plant/src/julia/q.jl") || push!(out, "negative missed: an API that does not resolve loads")
        refused_load("@quarantine \"why\" push! h(x::Int) = x", "/plant/src/julia/q.jl") || push!(out, "negative missed: an unqualified API loads")
        refused_load("@quarantine \" \" Base.push! h(x::Vector{Int}) = push!(x, 1)", "/plant/src/julia/q.jl") || push!(out, "negative missed: an empty necessity loads")
        refused_load("@quarantine \"why\" Base.push! h(x::Vector{Int}) = push!(x, 1)", joinpath(src, "plant.jl")) || push!(out, "negative missed: @quarantine outside src/julia loads")
        refused_load("@quarantine \"why\" Base.push! h(x::Vector{Int}) = length(x)", "/plant/src/julia/q.jl") || push!(out, "negative missed: an API the definition does not reference loads")
        local body = plant(:ModuleBodyPlant)
        Base.include_string(body, "@quarantine \"a type\" Core.DataType struct T end\n@quarantine \"a module\" Core.Module module Sub\nimport ..T\nBase.length(x::T) = 0\nend\n", "/plant/src/julia/q.jl")
        refuses(() -> getfield(wt, :check_quarantine)(body, "/plant/src")) || push!(out, "negative missed: an unmarked method in a marked module's body passes")
        # the interpreter package's definitions each declared (check_package_declared): a planted package
        # of two definitions and a helper, and hosts declaring them
        local declared = getfield(wt, :check_package_declared)
        local pkg = Module(:PackagePlant)
        Core.eval(pkg, :(const A = 1; f(x::Int) = x; _helper() = 0))
        # each host a module of its own name, since a definition's identity is its module's name and its form
        local host(name, code) = (local h = plant(name); Core.eval(h, :(const P = $pkg)); Base.include_string(h, code, "/plant/src/julia/d.jl"); h)
        local both = "@quarantine \"a\" P.A const A = P.A\n@quarantine \"f\" P.f const f = P.f\n"
        # each host is made before its check runs, so the check's world holds the host's bindings
        local all_declared, one_undeclared = host(:AllDeclaredPlant, both), host(:OneUndeclaredPlant, "@quarantine \"a\" P.A const A = P.A\n")
        local helper_declared = host(:HelperDeclaredPlant, both * "@quarantine \"h\" P._helper const helper = P._helper\n")
        local other_value = host(:OtherValuePlant, "@quarantine \"a\" P.A const A = P.A + 1\n@quarantine \"f\" P.f const f = P.f\n")
        passes(() -> declared(pkg, all_declared)) || push!(out, "negative missed: a package whose every definition is declared fails")
        refuses(() -> declared(pkg, one_undeclared)) || push!(out, "negative missed: a package definition no binding declares passes")
        refuses(() -> declared(pkg, helper_declared)) || push!(out, "negative missed: a declaration of the package's helper passes")
        refuses(() -> declared(pkg, other_value)) || push!(out, "negative missed: a declared binding holding another value passes")
        passes(() -> declared(getfield(wt, :WasmInterpreterPackage), wt)) || push!(out, "negative missed: WasmTarget's own declarations of its interpreter package fail")
    end
    return out
end

# the closed sums', the exhaustive matches' and the typed definitions' plants (src/julia/construction.jl
# and parity.jl): fixed source each macro or check must refuse or pass, loaded into fresh modules
function sum_negatives_missed(wt::Module, definition::Symbol, refuses::Function, passes::Function)::Vector{String}
    local out = String[]
    local V = getfield(wt, :ConstructionViolation)
    local plant(code, file = "/plant/src/julia/sums.jl") = begin
        local m = Module(:SumPlant)
        Core.eval(m, Meta.parse("import WasmTarget: @parity, @quarantine, @unported, @closed, @exhaustive"))
        Base.include_string(m, code, file)
        m
    end
    local refused_load(code, file = "/plant/src/julia/sums.jl") = try
        plant(code, file); false
    catch e
        while e isa LoadError; e = e.error; end
        e isa V
    end
    local kinds = "struct A; x::Int; end\nstruct B; end\nstruct C; end\n"
    if definition in (:Rejection, :NirStmt, :NirValue)
        # each is a @closed sum with its @exhaustive match: the plants are @closed's
        local good = plant(kinds * "@closed const S = Union{A, B}\n")
        Base.invokelatest(() -> (good, :S) in getfield(wt, :CLOSED_SUMS)) || push!(out, "negative missed: a @closed sum is not recorded")
        refused_load("abstract type Open end\nstruct D <: Open end\n" * kinds * "@closed const S = Union{A, D}\n") || push!(out, "negative missed: a kind subtyping an open abstract type passes")
        refused_load("abstract type Open end\nstruct D <: Open end\n@closed const S = Union{Open, D}\n") || push!(out, "negative missed: an abstract kind passes")
        refused_load(kinds * "@closed const S = Union{A, Undefined}\n") || push!(out, "negative missed: an undefined kind passes")
        refused_load(kinds * "@closed const S = A\n") || push!(out, "negative missed: a sum that is no Union passes")
        refused_load(kinds * "@closed const S = Union{A}\n") || push!(out, "negative missed: a sum of one kind passes")
    elseif definition === :closed
        local sum = kinds * "@closed const S = Union{A, B, C}\n"
        local good = plant(sum * "f(s::S) = @exhaustive s::S begin\n (a::A) => a.x\n B => -1\n C => -2\nend\n")
        (Base.invokelatest(() -> (good.f(good.A(7)), good.f(good.B()), good.f(good.C()))) == (7, -1, -2)) ||
            push!(out, "negative missed: an exhaustive match does not take each kind's arm")
        passes(() -> getfield(wt, :check_closed)(good)) || push!(out, "negative missed: a closed sum with its exhaustive match fails")
        refused_load(sum * "f(s::S) = @exhaustive s::S begin\n A => 1\n B => 2\nend\n") || push!(out, "negative missed: a match missing an arm loads")
        refused_load(sum * "f(s::S) = @exhaustive s::S begin\n A => 1\n B => 2\n C => 3\n _ => 4\nend\n") || push!(out, "negative missed: a wildcard arm loads")
        refused_load(sum * "f(s::S) = @exhaustive s::S begin\n A => 1\n B => 2\n x => 3\nend\n") || push!(out, "negative missed: an arm naming no kind loads")
        refused_load(sum * "f(s::S) = @exhaustive s::S begin\n A => 1\n B => 2\n C => 3\n A => 4\nend\n") || push!(out, "negative missed: a kind with two arms loads")
        refused_load(sum * "f(s::S) = @exhaustive s::S begin\n (a) => 1\nend\n") || push!(out, "negative missed: an untyped binder loads")
        refused_load(kinds * "const U = Union{A, B}\nf(s::U) = @exhaustive s::U begin\n A => 1\n B => 2\nend\n") || push!(out, "negative missed: a match over an unclosed Union loads")
        local nested_ok = try
            local nested = plant(kinds * "@closed const In = Union{A, B}\n@closed const Out = Union{In, C}\ng(s::Out) = @exhaustive s::Out begin\n A => 1\n B => 2\n C => 3\nend\n")
            Base.invokelatest(() -> (nested.g(nested.B()), nested.g(nested.C()))) == (2, 3)
        catch
            false
        end
        nested_ok || push!(out, "negative missed: a closed sum holding a sealed subclass's closed sum does not match its leaves")
        local open_ = plant(kinds * "const U = Union{A, B}\n")
        refuses(() -> getfield(wt, :check_closed)(open_)) || push!(out, "negative missed: a Union binding no @closed declares passes")
        local stale = plant(sum)
        Base.invokelatest(() -> push!(getfield(wt, :MATCHES), (stale, :S, [:A, :B], "plant:1")))
        refuses(() -> getfield(wt, :check_closed)(stale)) || push!(out, "negative missed: a recorded match short of its sum's kinds passes")
    elseif definition === :check_typed_signatures
        local f = "/plant/src/translator.jl"
        local sdk = mktempdir()
        mkpath(joinpath(sdk, "pkg", "dart2wasm", "lib"))
        write(joinpath(sdk, "pkg", "dart2wasm", "lib", "translator.dart"),
              "class Translator {\n  void throwAs(Object? operand, Type? type) {}\n  void cast(Object value, int count) {}\n}\n")
        local check(m) = getfield(wt, :check_typed_signatures)(m, sdk)
        local typed = plant("@parity \"dart2wasm/lib/translator.dart:10 Translator.translateType\" translate_type(t::Int, v::Vector{Int}) = t\n" *
                            "@parity \"dart2wasm/lib/translator.dart:20 Translator.isStruct\" @unported function is_struct(t) end\n", f)
        passes(() -> check(typed)) || push!(out, "negative missed: a ported method with every parameter typed fails")
        (try; plant("@parity \"dart2wasm/lib/translator.dart:1 Translator\" struct Translator\n    n::Int\nend\n", f); false; catch e; while e isa LoadError; e = e.error; end; e isa V; end) ||
            push!(out, "negative missed: a ported struct leaning on Julia's default constructors loads")
        (try; plant("@parity \"dart2wasm/lib/translator.dart:1 Translator\" struct Translator\n    n::Int\n    Translator(n::Int) = new(n)\n    Translator() = new(0)\nend\n", f); false; catch e; while e isa LoadError; e = e.error; end; e isa V; end) ||
            push!(out, "negative missed: a ported struct with two inner constructors loads")
        passes(() -> check(plant("@parity \"dart2wasm/lib/translator.dart:1 Translator\" struct Translator\n    n::Int\n    Translator(n::Int) = new(n)\nend\n", f))) ||
            push!(out, "negative missed: a ported struct with its one typed inner constructor fails")
        refuses(() -> check(plant("@parity \"dart2wasm/lib/translator.dart:1 Translator\" struct Translator\n    n::Int\n    Translator(n) = new(n)\nend\n", f))) ||
            push!(out, "negative missed: an untyped constructor written in a struct's body passes")
        refuses(() -> check(plant("@parity \"dart2wasm/lib/translator.dart:10 Translator.translateType\" translate_type(t, v::Int) = t\n", f))) ||
            push!(out, "negative missed: an untyped parameter passes")
        refuses(() -> check(plant("@parity \"dart2wasm/lib/translator.dart:10 Translator.translateType\" translate_type(t::T) where {T} = t\n", f))) ||
            push!(out, "negative missed: an unbounded type variable passes")
        refuses(() -> check(plant("@parity \"dart2wasm/lib/translator.dart:10 Translator.translateType\" translate_type(t::Int, rest...) = t\n", f))) ||
            push!(out, "negative missed: a bare Vararg passes")
        # Any is dart's top type's port, admitted exactly where the pinned dart parameter is Object or Object?
        passes(() -> check(plant("@parity \"dart2wasm/lib/translator.dart:2 Translator.throwAs\" throw_as(operand, type::Type) = operand\n", f))) ||
            push!(out, "negative missed: Any where the pinned dart parameter is Object? fails")
        passes(() -> check(plant("@parity \"dart2wasm/lib/translator.dart:3 Translator.cast\" cast(value, count::Int) = count\n", f))) ||
            push!(out, "negative missed: Any where the pinned dart parameter is Object fails")
        refuses(() -> check(plant("@parity \"dart2wasm/lib/translator.dart:2 Translator.throwAs\" throw_as(operand, type) = operand\n", f))) ||
            push!(out, "negative missed: Any where the pinned dart parameter is Type? passes")
        refuses(() -> check(plant("@parity \"dart2wasm/lib/translator.dart:3 Translator.cast\" cast(value::Any, n) = value\n", f))) ||
            push!(out, "negative missed: Any on a parameter the pinned dart declaration does not name passes")
        rm(sdk; recursive = true)
    else
        local check = getfield(wt, :check_typed_fields)
        local f = "/plant/src/translator.jl"
        local sdk = mktempdir()
        mkpath(joinpath(sdk, "pkg", "dart2wasm", "lib"))
        write(joinpath(sdk, "pkg", "dart2wasm", "lib", "translator.dart"), "class Translator {\n  final int? maybeCount;\n  final int count;\n}\n")
        local struct_(fields) = plant("@parity \"dart2wasm/lib/translator.dart:1 Translator\" struct Translator\n$fields\n    Translator(x...) = new(x...)\nend\n", f)
        passes(() -> check(struct_("    maybe_count::Union{Nothing,Int}\n    count::Int"), sdk)) || push!(out, "negative missed: typed fields, the nullable one dart's T?, fail")
        refuses(() -> check(struct_("    count::Any"), sdk)) || push!(out, "negative missed: a field holding Any passes")
        refuses(() -> check(struct_("    count::Vector{Any}"), sdk)) || push!(out, "negative missed: a field holding Any as a parameter passes")
        refuses(() -> check(struct_("    count::Union{Nothing,Int}"), sdk)) || push!(out, "negative missed: a field holding nothing that dart declares non-nullable passes")
        refuses(() -> check(struct_("    other::Union{Nothing,Int}"), sdk)) || push!(out, "negative missed: a nullable field dart does not declare passes")
        # the class's own entry alone: an outer constructor anchored at another dart line names the type too
        write(joinpath(sdk, "pkg", "dart2wasm", "lib", "translator.dart"), "class Translator {\n  final int? maybeCount;\n  final int count;\n  Translator(this.maybeCount, this.count);\n}\n")
        local withctor = plant("@parity \"dart2wasm/lib/translator.dart:1 Translator\" struct Translator\n    maybe_count::Union{Nothing,Int}\n    count::Int\n    Translator(x...) = new(x...)\nend\n" *
                               "@parity \"dart2wasm/lib/translator.dart:4 Translator\" Translator(count::Int) = Translator(nothing, count)\n", f)
        passes(() -> check(withctor, sdk)) || push!(out, "negative missed: a struct's fields are read against its constructor's anchor, not its class's")
        rm(sdk; recursive = true)
    end
    return out
end

# the mirrors' plants (src/julia/parity.jl check_mirrors): two quarantined mirrors of Julia forms in a
# fresh module, a converter and their samples; each fault planted alone must refuse
function mirror_negatives_missed(wt::Module, refuses::Function, passes::Function)::Vector{String}
    local out = String[]
    local plant(ssa_api, conv_ssa, samples, extra = "") = begin
        local m = Module(:MirrorPlant)
        Core.eval(m, Meta.parse("import WasmTarget: @parity, @quarantine, @unported, @closed, @exhaustive"))
        Core.eval(m, :(import WasmTarget))
        Base.include_string(m, """
            @quarantine "a mirror" $ssa_api struct MSSA
                id::Int
            end
            @quarantine "a mirror" Core.Argument struct MArg
                n::Int
            end
            @quarantine "a sum" Core.Union @closed const MVal = Union{MSSA, MArg}
            @quarantine "a converter" Core.SSAValue function conv(x, at::String)::MVal
                x isa Core.SSAValue && return $conv_ssa
                return MArg(x.n)
            end
            WasmTarget.mirror_samples!(conv, :MVal, $samples)
            $extra
            """, "/plant/src/julia/mirrors.jl")
        m
    end
    local check(m) = getfield(wt, :check_mirrors)(m)
    local both = "MSSA => Core.SSAValue(1), MArg => Core.Argument(2)"
    passes(() -> check(plant("Core.SSAValue", "MSSA(x.id)", both))) || push!(out, "negative missed: mirrors naming their forms, each converting back, fail")
    refuses(() -> check(plant("Core.Argument", "MSSA(x.id)", both))) || push!(out, "negative missed: a mirror naming the wrong form passes")
    refuses(() -> check(plant("Core.SSAValue", "MArg(x.id)", both))) || push!(out, "negative missed: a sample converting to another mirror passes")
    refuses(() -> check(plant("Core.SSAValue", "MSSA(x.id)", both, "@quarantine \"a mirror\" Core.GotoNode struct MGoto\n    label::Int\nend"))) ||
        push!(out, "negative missed: a mirror's claim with no sample passes")
    return out
end

# the thunk of lock `id` in LOCKS, or nothing
function strict_lock_thunk(id::AbstractString)
    for (k, (_, f)) in LOCKS
        _short_id(k) == id && return f
    end
    return nothing
end

# what a check is under the standard: a ratchet is a stopgap; a lock is what STRICT_KINDS says, or
# :unclassified
_strict_kind(id::AbstractString, kinds::Dict{String,Tuple{Symbol,String}})::Symbol =
    startswith(id, "R") ? :stopgap : haskey(kinds, id) ? first(kinds[id]) : :unclassified

# each check that a clause of STRICT_SCOPE with no Planned text (one the charter block reads CLOSED)
# cites and that is not a construction, as "<clause> cites <check> (<kind>)"
# why a clause is OPEN (none: CLOSED), given the ratchets' and the locks' counts by full id: a check it
# cites that is missing, a ratchet (at 0 too, until it is a lock), a broken lock, a stopgap or behavior
# check of a clause the standard classifies, its Planned text, and no check at all: a clause citing
# nothing is never CLOSED, since "every check it cites holds" holds of none (A32S2)
function clause_open_reasons(cid::AbstractString, body::AbstractString, ids::AbstractVector{<:AbstractString},
                             current_m::AbstractDict{String,Int}, current_l::AbstractDict{String,Int})::Vector{String}
    local byshort = Dict(_short_id(k) => k for k in vcat(collect(keys(current_m)), collect(keys(current_l))))
    local open_ = String[]
    isempty(ids) && push!(open_, "no check")
    for i in ids
        local k = get(byshort, i, nothing)
        k === nothing && (push!(open_, "$i?"); continue)
        haskey(current_m, k) && push!(open_, current_m[k] > 0 ? "$i=$(current_m[k])" : "$i (at 0, not yet a lock)")
        haskey(current_l, k) && current_l[k] != 0 && push!(open_, "$i BROKEN")
    end
    if cid in STRICT_SCOPE
        for i in ids
            local sk = startswith(i, "L") ? _strict_kind(i, STRICT_KINDS) : :construction
            (sk === :stopgap || sk === :behavior) && push!(open_, "$i $sk")
        end
    end
    occursin("Planned:", body) && push!(open_, "planned check")
    return open_
end

function strict_violations(clauses, kinds::Dict{String,Tuple{Symbol,String}})::Vector{String}
    out = String[]
    for (cid, (body, ids)) in clauses
        (cid in STRICT_SCOPE && !occursin("Planned:", body)) || continue
        for i in ids
            local k = _strict_kind(i, kinds)
            k === :construction || push!(out, "$cid cites $i ($k)")
        end
    end
    return out
end

# the table's own faults: a lock a classified clause cites with no entry, an entry no classified
# clause cites, an entry for a ratchet, a kind other than the three, a construction whose lock is not
# ConstructionLock of the definition it names, and a stopgap or behavior naming one (a name is a
# construction's alone)
function strict_table_faults(clauses, kinds::Dict{String,Tuple{Symbol,String}};
                             lock::Function=strict_lock_thunk,
                             precedents::Dict{String,Tuple{String,String}}=STRICT_PRECEDENTS)::Vector{String}
    out = String[]
    local cited = Set{String}()
    for (cid, (_, ids)) in clauses
        cid in STRICT_CLASSIFIED || continue
        for i in ids
            push!(cited, i)
            startswith(i, "L") && !haskey(kinds, i) && push!(out, "$cid cites $i, which STRICT_KINDS does not classify")
        end
    end
    for (k, (v, name)) in kinds
        k in cited || push!(out, "STRICT_KINDS classifies $k, which no clause of $(join(STRICT_CLASSIFIED, ' ')) cites")
        startswith(k, "R") && push!(out, "STRICT_KINDS classifies the ratchet $k, a stopgap by its kind")
        v in (:construction, :behavior, :stopgap) || push!(out, "STRICT_KINDS gives $k the kind $v")
        if v === :construction
            local f = lock(k)
            (f isa ConstructionLock && !isempty(name) && f.definition === Symbol(name)) ||
                push!(out, "$k is a construction whose lock is not ConstructionLock(:$name): a construction's lock only calls its definition's check")
        end
        if v === :construction
            local pr = get(precedents, k, ("", ""))
            strict_precedent_ok(pr[1]) || push!(out, "$k is a construction with no precedent `<ecosystem>: <mechanism>`")
            isempty(strip(pr[2])) && push!(out, "$k is a construction that does not say how Julia's differs from its precedent")
        end
        v !== :construction && !isempty(name) && push!(out, "$k is $v and names `$name`: only a construction names one")
    end
    for k in keys(precedents)
        (haskey(kinds, k) && first(kinds[k]) === :construction) ||
            push!(out, "STRICT_PRECEDENTS gives $k a precedent, but it is no construction")
    end
    return out
end

# L201's negative test, run with it: planted clauses each verdict must answer as stated, and a
# planted table whose eight faults it must find
function strict_negatives_missed()::Vector{String}
    local k = Dict{String,Tuple{Symbol,String}}("L1" => (:construction, "_emit!"), "L2" => (:stopgap, ""),
                                                "L3" => (:behavior, ""))
    plant(cid, body, ids) = Pair{String,Tuple{String,Vector{String}}}[cid => (body, String[ids...])]
    local cases = [
        ("a stopgap lock in a clause with no Planned text", plant("C4", " T. Checks: ", ["L1", "L2"]), 1),
        ("a behavior check in a clause with no Planned text", plant("C8", " T. Checks: ", ["L1", "L3"]), 1),
        ("a ratchet in a clause with no Planned text", plant("C7", " T. Checks: ", ["L1", "R9"]), 1),
        ("an unclassified lock in a clause with no Planned text", plant("C1", " T. Checks: ", ["L4"]), 1),
        ("a stopgap in a clause with Planned text", plant("C5", " T. Checks: Planned: 13.1", ["L2", "R9"]), 0),
        ("constructions alone", plant("C6", " T. Checks: ", ["L1"]), 0),
        ("a clause outside the scope", plant("C9", " T. Checks: ", ["L2", "R9"]), 0),
        # a clause citing nothing is no violation here: clause_open_reasons, the one verdict, reads it OPEN
        ("a clause with no Planned text that cites nothing", plant("C4", " T. Checks: ", String[]), 0),
    ]
    local out = String[]
    for (what, cl, want) in cases
        length(strict_violations(cl, k)) == want || push!(out, "negative missed: $what")
    end
    # L5 unclassified; L6, R2, L1x, L7 and L8 uncited; R2 a ratchet; L1x a kind other than the three;
    # L7 a construction whose lock is a function that may read anything; L8 a stopgap that names one.
    # L1's lock is ConstructionLock(:_emit!).
    local planted_lock(id) = id == "L1" ? ConstructionLock(:_emit!) : () -> 0
    # precedents: L1's is whole; L7 has none (two faults: no precedent, no Julia difference); L6, a
    # stopgap, is given one (a fault)
    local planted_precedents = Dict{String,Tuple{String,String}}(
        "L1" => ("rust: sealed enum + exhaustive match", "Julia checks the match when the package loads"),
        "L6" => ("rust: enum", "none"))
    local tf = strict_table_faults(plant("C4", " T.", ["L1", "L5"]),
                                   Dict{String,Tuple{Symbol,String}}("L1" => (:construction, "_emit!"),
                                        "L6" => (:stopgap, ""), "R2" => (:stopgap, ""), "L1x" => (:strict, ""),
                                        "L7" => (:construction, "no_definition_has_this_name!"),
                                        "L8" => (:stopgap, "_emit!")); lock=planted_lock,
                                   precedents=planted_precedents)
    length(tf) == 13 || push!(out, "negative missed: the table's faults ($(length(tf)) of 13)")
    (strict_precedent_ok("dart: sealed class + switch, constants.dart:30") && !strict_precedent_ok("Rust enum") &&
     !strict_precedent_ok("")) || push!(out, "negative missed: a precedent's form")
    # a construction's lock naming another definition is refused too
    local other = strict_table_faults(plant("C4", " T.", ["L1"]), Dict{String,Tuple{Symbol,String}}("L1" => (:construction, "WasmValType"));
                                      lock=planted_lock, precedents=Dict("L1" => ("rust: newtype", "a struct")))
    length(other) == 1 || push!(out, "negative missed: a ConstructionLock naming another definition")
    # the verdict: a clause whose Planned text is dropped and that cites no check stays OPEN; one citing
    # a passing lock closes; one citing a broken lock or a ratchet stays OPEN (A32S2)
    local m0 = Dict{String,Int}("R9_x" => 0)
    local l0 = Dict{String,Int}("L1_x" => 0, "L2_x" => 1)
    local dropped = replace(" T. Checks: none yet. Planned: 1.S.", "Planned:" => "")
    (!isempty(clause_open_reasons("C9", dropped, String[], m0, l0)) &&
     isempty(clause_open_reasons("C9", " T. Checks: ", ["L1"], m0, l0)) &&
     !isempty(clause_open_reasons("C9", " T. Checks: ", ["L2"], m0, l0)) &&
     !isempty(clause_open_reasons("C9", " T. Checks: ", ["R9"], m0, l0))) ||
        push!(out, "negative missed: the clause verdict (a clause citing nothing reads CLOSED)")
    return out
end

# ---- L202: every closed sum or construction in src carries its precedent (dev/CHARTER.md C0) -----
const PRECEDENT_RX = r"precedent\([a-z][a-z0-9+_-]*: [^()]+\)"

# the text that documents the definition at line `i`: the line itself, a docstring directly above it,
# and the contiguous comment lines above that
function precedent_block(lines::AbstractVector{<:AbstractString}, i::Int)::String
    local block = String[lines[i]]
    local j = i - 1
    if j >= 1 && endswith(rstrip(lines[j]), "\"\"\"")
        local k = strip(lines[j]) == "\"\"\"" ? j - 1 : j
        while k >= 1 && !startswith(lstrip(lines[k]), "\"\"\"")
            k -= 1
        end
        k >= 1 || return join(block, '\n')
        append!(block, lines[k:j])
        j = k - 1
    end
    while j >= 1 && startswith(lstrip(lines[j]), "#")
        push!(block, lines[j])
        j -= 1
    end
    return join(block, '\n')
end

# the definitions in one file L202 asks a precedent of, as "<file>:<line> <name>" with no precedent:
# every closed sum (an @enum, a `@closed` sum) and every definition a construction names; an abstract
# type is an open hierarchy, neither, and carries its parity(...) alone
function precedent_missing(path::AbstractString, lines::AbstractVector{<:AbstractString},
                           names::AbstractVector{<:AbstractString})::Vector{String}
    local out = String[]
    local named = [Regex("^\\s*(?:@quarantine\\s+\"[^\"]*\"\\s+\\S+\\s+|@parity\\s+\"[^\"]*\"\\s+)?(?:@inline\\s+)*(?:function|macro|struct|mutable struct|const)\\s+\\Q" * n * "\\E(?![\\w!])") for n in names]
    for (i, l) in enumerate(lines)
        local m = match(r"^\s*(?:@enum\s+(\w+)|@closed\s+(?:abstract type\s+|(?:mutable\s+)?struct\s+|const\s+)?(\w+))", l)
        local name = m === nothing ? nothing : something(m[1], m[2])
        if name === nothing
            local hit = findfirst(rx -> occursin(rx, l), named)
            hit === nothing || (name = names[hit])
        end
        name === nothing && continue
        occursin(PRECEDENT_RX, precedent_block(lines, i)) || push!(out, "$path:$i $name")
    end
    return out
end

# every closed sum or construction in src without its precedent
function precedent_missing_in_src()::Vector{String}
    local names = String[d for (k, (v, d)) in STRICT_KINDS if v === :construction]
    local out = String[]
    for (dir, _, files) in walkdir(SRC), f in files
        endswith(f, ".jl") || continue
        local path = joinpath(dir, f)
        append!(out, precedent_missing(relpath(path, ROOT), split(_text(path), '\n'), names))
    end
    return out
end

# L202's negative test: planted definitions each answer as stated
function precedent_negatives_missed()::Vector{String}
    local cases = [
        ("an @enum with its precedent in its docstring", "\"\"\"\n    K\n\nprecedent(rust: enum)\n\"\"\"\n@enum K A B", 0),
        ("an @enum without one", "\"\"\"\n    K\n\nparity(quarantine: x)\n\"\"\"\n@enum K A B", 1),
        ("a @closed sum with a trailing precedent", "@closed abstract type T end  # precedent(dart: sealed class, misc.dart:57)", 0),
        ("a @closed sum without one", "@closed abstract type T end", 1),
        ("an open abstract type, asked nothing", "abstract type T end", 0),
        ("a named construction with its precedent in a comment above", "# precedent(rust: typestate builder)\nfunction mk!(x)", 0),
        ("a named construction without one", "function mk!(x)", 1),
        ("a precedent with no ecosystem", "@enum K A B  # precedent(sealed classes)", 1),
    ]
    local out = String[]
    for (what, text, want) in cases
        length(precedent_missing("t.jl", split(text, '\n'), ["mk!"])) == want || push!(out, "negative missed: $what")
    end
    return out
end

# ---- L203: an audit entry over src asks "stopgap in disguise" and "precedent" (dev/CHARTER.md C0) -
# the first dev/AUDIT.md entry the rule binds (the entries before it predate it)
const L203_FIRST_ENTRY = 30

# the entries from L203_FIRST_ENTRY on whose range changes src and that lack either line, by number
function audit_lines_missing(entries::AbstractVector{<:AbstractString}; touches_src::Function)::Vector{String}
    local out = String[]
    for (n, e) in enumerate(entries)
        n >= L203_FIRST_ENTRY || continue
        local r = match(r"\(([0-9a-f]{7,40})(?:~1)?\.\.([0-9a-f]{7,40})", e)
        r === nothing && (push!(out, "entry $n names no range"); continue)
        touches_src(r.captures[1], r.captures[2]) || continue
        occursin(r"(?m)^\s*(?:- )?stopgap in disguise:", e) || push!(out, "entry $n has no `stopgap in disguise:` line")
        occursin(r"(?m)^\s*(?:- )?precedent:", e) || push!(out, "entry $n has no `precedent:` line")
    end
    return out
end

# whether git's range a..b changes src or ext (no git history fails, never skips: true)
function audit_range_touches_src(a::AbstractString, b::AbstractString)::Bool
    local cmd = `git -C $ROOT log --format=%H $a..$b -- src ext`
    local o = try
        readchomp(cmd)
    catch
        return true
    end
    return !isempty(o)
end

# L203's negative test: planted entries each answer as stated
function audit_lines_negatives_missed()::Vector{String}
    local pad = fill("## entry (aaaaaaa..bbbbbbb)", L203_FIRST_ENTRY - 1)
    local good = "## e (aaaaaaa..bbbbbbb)\n- stopgap in disguise: none\n- precedent: rust: enum"
    local cases = [
        ("an entry over src with both lines", vcat(pad, good), true, 0),
        ("an entry over src missing both", vcat(pad, "## e (aaaaaaa..bbbbbbb)\nResolution: x"), true, 2),
        ("an entry over src missing the precedent line", vcat(pad, "## e (aaaaaaa..bbbbbbb)\nstopgap in disguise: none"), true, 1),
        ("an entry that changes no src", vcat(pad, "## e (aaaaaaa..bbbbbbb)"), false, 0),
        ("an entry before the rule", vcat(pad[1:end-1], "## e (aaaaaaa..bbbbbbb)"), true, 0),
    ]
    local out = String[]
    for (what, entries, src, want) in cases
        length(audit_lines_missing(entries; touches_src=(a, b) -> src)) == want || push!(out, "negative missed: $what")
    end
    return out
end

# ---- L154's findings: an open finding sits on its row (dev/CHARTER.md C0, A32E3) ---------------------
# the findings an audit entry's Resolution leaves open, each with the row it names: in each sentence or
# `;` clause naming `on <row>` (a MARCH row 1.<x> or a ledger row D<n>), every finding ID it holds
function open_findings(entry::AbstractString)::Vector{Tuple{String,String}}
    local out = Tuple{String,String}[]
    local i = findfirst("Resolution:", entry)
    i === nothing && return out
    for seg in split(entry[first(i):end], r"(?<=[;.])\s+")
        local r = match(r"\bon (?:MARCH )?(1\.[A-Za-z0-9]+|D\d+)\b", seg)
        r === nothing && continue
        for f in eachmatch(r"\b(A\d+[A-Z]\d+)\b", seg)
            push!(out, (String(f[1]), String(r[1])))
        end
    end
    return out
end

# the faults: a finding not on the row its entry names, unless a later commit's `Fixes:` line names it,
# and a row named that does not exist
function findings_off_row(pairs::Vector{Tuple{String,String}}, rows::AbstractDict{String,String},
                          fixed::AbstractSet{String})::Vector{String}
    local out = String[]
    for (f, r) in pairs
        # a finding a commit fixes is closed, its row free to leave with it
        f in fixed && continue
        haskey(rows, r) || (push!(out, "$f is left open on $r, which is no row"); continue)
        occursin(Regex("\\b" * f * "\\b"), rows[r]) ||
            push!(out, "$f is left open on $r, which does not hold it, and no commit's Fixes: line names it")
    end
    return out
end

# the findings the latest dev/AUDIT.md entry leaves open, off their rows: the rows of dev/MARCH.md and
# dev/LEDGER.md, the fixes the `Fixes:` lines of the commits after the entry's own (no history: a fault)
function findings_off_row_here()::Vector{String}
    local audit = joinpath(ROOT, "dev", "AUDIT.md")
    isfile(audit) || return String[]
    local entries = split(_text(audit), r"\n(?=## )")
    length(entries) < 2 && return String[]
    local rows = Dict{String,String}()
    for f in ("MARCH.md", "LEDGER.md"), l in split(_text(joinpath(ROOT, "dev", f)), '\n')
        local m = match(r"^\| (1\.[A-Za-z0-9]+|D\d+) \|", l)
        m === nothing || (rows[String(m[1])] = String(l))
    end
    local fixed = audit_fixes(ROOT, first(split(last(entries), '\n')))
    fixed === nothing && return ["no git history: the findings' fixes cannot be read"]
    return findings_off_row(open_findings(last(entries)), rows, fixed)
end

# the findings the `Fixes:` lines of the commits after an entry's own name: its own the commit that
# added its heading to dev/AUDIT.md, not the last to touch the file, so a later edit elsewhere in the
# log hides no fix (2026-10-28: a header edit hid A40E1's); an entry not yet committed has no fix
# after it; nothing when there is no history
function audit_fixes(root::AbstractString, heading::AbstractString)::Union{Nothing,Set{String}}
    local fixed = Set{String}()
    try
        local c = readchomp(`git -C $root log -1 --format=%H -S$heading -- dev/AUDIT.md`)
        isempty(c) && return fixed
        for l in split(readchomp(`git -C $root log $c..HEAD --format=%B`), '\n')
            # a line listing IDs alone (dev/hooks/commit-msg refuses any other); a `Narrows:` line frees nothing (A81S3)
            occursin(r"^Fixes: A\d+[A-Z]\d+(, A\d+[A-Z]\d+)*$", l) && union!(fixed, String[x.match for x in eachmatch(r"\bA\d+[A-Z]\d+\b", l)])
        end
    catch
        return nothing
    end
    return fixed
end

# L154's negative test: planted entries, rows and fixes each answer as stated
function findings_negatives_missed()::Vector{String}
    local entry = "## e (a..b)\nA1B1 x.\n\nResolution: this entry and A9Z9's fix land as one. A1B1 and A1B2 are open on MARCH 1.S; A1B3 on 1.L, with A0B4; A1B5 on D3."
    local rows = Dict("1.S" => "| 1.S | C0 | A1B1 A1B2 |", "1.L" => "| 1.L | C10 | A1B3 A0B4 |", "D3" => "| D3 | A1B5 |")
    local cases = [("every finding on its row", rows, Set{String}(), 0),
                   ("a finding off its row", merge(rows, Dict("1.S" => "| 1.S | C0 | A1B1 |")), Set{String}(), 1),
                   ("a finding off its row that a commit fixes", merge(rows, Dict("1.S" => "| 1.S | C0 | A1B1 |")), Set(["A1B2"]), 0),
                   ("a row that does not exist", Dict(k => v for (k, v) in rows if k != "D3"), Set{String}(), 1),
                   ("a fixed finding whose row left with it", Dict(k => v for (k, v) in rows if k != "D3"), Set(["A1B5"]), 0)]
    local out = String[]
    length(open_findings(entry)) == 5 || push!(out, "negative missed: the open findings read ($(length(open_findings(entry))) of 5)")
    for (what, r, fx, want) in cases
        length(findings_off_row(open_findings(entry), r, fx)) == want || push!(out, "negative missed: $what")
    end
    # the fixes after an entry, on a scratch repository: a fix lands after the entry, then an edit of the
    # log's header; the fix is still read, and one before the entry is not
    mktempdir() do t
        local g = (args...) -> Base.run(pipeline(`git -C $t -c user.email=l@l -c user.name=l -c commit.gpgsign=false $args`; stdout = devnull, stderr = devnull))
        local log = joinpath(t, "dev", "AUDIT.md")
        g("init", "-q"); mkpath(dirname(log))
        write(log, "# log\n"); g("add", "dev/AUDIT.md"); g("commit", "-qm", "c0\n\nFixes: A0B9")
        write(log, "# log\n\n## e1 (a..b)\n"); g("commit", "-qam", "entry")
        write(joinpath(t, "f"), "x"); g("add", "f"); g("commit", "-qm", "fix\n\nFixes: A1B2")
        write(log, "# the log\n\n## e1 (a..b)\n"); g("commit", "-qam", "header")
        write(joinpath(t, "f"), "y"); g("commit", "-qam", "partial\n\nFixes: A1B3 (interim, step one)\nNarrows: A1B4 — its first half")
        audit_fixes(t, "## e1 (a..b)") == Set(["A1B2"]) || push!(out, "negative missed: a fix after the entry, then a header edit, or a partial fix read as one")
        audit_fixes(t, "## e2 (b..c)") == Set{String}() || push!(out, "negative missed: an entry not yet committed")
    end
    return out
end

# ---- L204, the climb's part: dev/climb/HILL.md states the numbers its driver uses (dev/LEDGER.md D47, council A1) ----
# dev/climb/defaults.py's verdict on a HILL.md text: "" when its generated paragraph is DEFAULTS', else why
function hill_faults_of(text::String)::String
    local f = tempname()
    write(f, text)
    local out = IOBuffer()
    local ok = success(pipeline(`python3 -I $(joinpath(ROOT, "dev", "climb", "defaults.py")) check $f`; stdout = out, stderr = out))
    rm(f; force = true)
    return ok ? "" : strip(String(take!(out)))
end

# L204's negative test for HILL.md: as it is it passes; a number changed, the paragraph gone, and a value added refused
function hill_negatives_missed()::Vector{String}
    local out = String[]
    local t = read(joinpath(ROOT, "dev", "climb", "HILL.md"), String)
    isempty(hill_faults_of(t)) || push!(out, "negative missed: HILL.md as generated is refused")
    local m = match(r"`slots` (\d+)", t)
    m === nothing && return push!(out, "negative missed: HILL.md's paragraph names no `slots`")
    isempty(hill_faults_of(replace(t, m.match => "`slots` $(parse(Int, m[1]) + 1)"; count = 1))) &&
        push!(out, "negative missed: a number changed by hand in HILL.md passes")
    isempty(hill_faults_of(replace(t, "<!-- defaults:begin -->" => ""))) && push!(out, "negative missed: HILL.md with no paragraph passes")
    isempty(hill_faults_of(replace(t, "<!-- defaults:end -->" => "`planted_s` 1.\n<!-- defaults:end -->"))) &&
        push!(out, "negative missed: a value DEFAULTS does not hold passes")
    return out
end

# the climb's driver imports, under a scratch state, from a copy of dev/climb at `dir` (O5-9: a hand-landed driver
# change that fails to import kills every loop, and the alarms live in the modules that fail): "" or the error's tail
function climb_import_fault(dir::String)::String
    local st = mktempdir()
    local out = IOBuffer()
    local ok = success(pipeline(addenv(`python3 -I -c "import sys; sys.path.insert(0, sys.argv[1]); import climb" $dir`,
                                       "WT_CLIMB_STATE" => st, "PYTHONDONTWRITEBYTECODE" => "1"); stdout = out, stderr = out))
    rm(st; recursive = true, force = true)
    return ok ? "" : last(strip(String(take!(out))), 300)
end

# L204's negative test for the driver's import: a copy as it is imports, the same copy with a syntax error planted does not
function climb_import_negatives_missed()::Vector{String}
    local out = String[]
    local d = joinpath(ROOT, ".wtd", "climb-import-$(getpid())", "dev", "climb")   # inside the tree, as ROOT's own
    mkpath(d)
    try
        for f in readdir(joinpath(ROOT, "dev", "climb")); endswith(f, ".py") && cp(joinpath(ROOT, "dev", "climb", f), joinpath(d, f)); end
        isempty(climb_import_fault(d)) || push!(out, "negative missed: a copy of dev/climb as it is does not import")
        write(joinpath(d, "core.py"), read(joinpath(d, "core.py"), String) * "\ndef planted(:\n")
        isempty(climb_import_fault(d)) && push!(out, "negative missed: a driver with a syntax error imports")
    finally
        rm(dirname(dirname(d)); recursive = true, force = true)
    end
    return out
end

# L204's negative test for the driver's boot (MAP X3: door.py read kern.boottime alone, so the driver failed to import on
# hpc3's Linux nodes): the branch this host takes reads this boot, the other platform's text parses to its seconds, and an
# unreadable text of either and an unknown platform are each refused; one line per miss, from dev/climb/door.py itself
function boot_negatives_missed()::Vector{String}
    local py = """
import sys; sys.path.insert(0, sys.argv[1]); import door
def refused(f, *a, **k):
    try: f(*a, **k)
    except door.DoorError: return True
    return False
SYSCTL = "{ sec = 1764100000, usec = 500579 } Wed Nov 26 00:00:00 2025\\n"
STAT = "cpu  1 2 3 4\\nintr 7\\nctxt 9\\nbtime 1764100000\\nprocesses 5\\n"
host = "darwin" if sys.platform == "darwin" else "linux" if sys.platform.startswith("linux") else None
if host is None: print("the host's platform", sys.platform, "is neither branch")
elif not (isinstance(door.BOOT, int) and door.BOOT > 0 and door.boot_time(host) == door.BOOT): print("the host's branch", host, "does not read this boot")
if door.boot_time("darwin", sysctl=lambda: SYSCTL, proc_stat=lambda: "") != 1764100000: print("macOS's branch does not read kern.boottime's seconds")
if door.boot_time("linux", sysctl=lambda: "", proc_stat=lambda: STAT) != 1764100000: print("Linux's branch does not read /proc/stat's btime")
if not refused(door.boot_time, "darwin", sysctl=lambda: ""): print("an empty kern.boottime passes")
if not refused(door.boot_time, "linux", proc_stat=lambda: "cpu  1 2 3 4\\nbtimes 5\\nprocesses 5\\n"): print("a /proc/stat without btime passes")
if not refused(door.boot_time, "win32"): print("an unknown platform passes")
"""
    local out = IOBuffer()
    local ok = success(pipeline(addenv(`python3 -I -c $py $(joinpath(ROOT, "dev", "climb"))`, "PYTHONDONTWRITEBYTECODE" => "1");
                                stdout = out, stderr = out))
    local lines = filter(!isempty, split(strip(String(take!(out))), '\n'))
    ok || return ["negative missed: dev/climb/door.py's boot plants did not run: " * last(join(lines, " "), 300)]
    return ["negative missed: " * l for l in lines]
end

# the climb's build users named once on each side of sudo: dev/climb/setup-users.sh's USERS (what root made) and
# dev/climb/door.py's ROLES (what the driver runs as) hold the same users, or "" (D5: a user one side forgot is a door
# that fails at run time, or a user with sudo rights no role uses)
function door_users_fault(setup::String, door::String)::String
    local m = match(r"\nUSERS=\(([^)]*)\)", setup)
    m === nothing && return "dev/climb/setup-users.sh names no USERS=(...)"
    local made = Set(first.(split.(split(m[1]), ':')))
    local r = match(r"\nROLES = \{(.*?)\}"s, door)   # the dict spans lines
    r === nothing && return "dev/climb/door.py names no ROLES"
    local used = Set(String(x[1]) for x in eachmatch(r"\"(_wt\w+)\"", r[1]))
    return made == used ? "" : "setup-users.sh makes $(sort(collect(setdiff(made, used)))) no role runs as, and door.py runs as $(sort(collect(setdiff(used, made)))) setup-users.sh does not make"
end

# the judge's modules named once (spec v17 Y6): CorpusLoader.JUDGE_MODULES, the list test/smoke_judge.jl hands the
# loader (no unit adds a method to a function of one), is exactly the modules the judge's Julia files define
# (dev/climb/core.py's JUDGE_WRITE and JUDGE_READ, each file's `module <Name>` lines) and WasmTarget, the compiler's;
# "" or what differs
function judge_modules_fault(core::String, text_of, names)::String
    local m = [match(Regex("\n" * k * raw" = \(([^)]*)\)", "s"), core) for k in ("JUDGE_WRITE", "JUDGE_READ")]
    any(isnothing, m) && return "dev/climb/core.py names no JUDGE_WRITE or no JUDGE_READ"
    local files = [String(x[1]) for mm in m for x in eachmatch(r"\"([^\"]+\.jl)\"", mm[1])]
    local want = Set{Symbol}([:WasmTarget; [Symbol(x[1]) for f in files for x in eachmatch(r"(?m)^module (\w+)\s*$", text_of(f))]])
    local have = Set{Symbol}(names)
    return have == want ? "" : "CorpusLoader.JUDGE_MODULES names $(sort(collect(setdiff(have, want)))) no judge file defines, " *
        "and omits $(sort(collect(setdiff(want, have)))) a judge file defines"
end

function judge_modules_negatives_missed()::Vector{String}
    local out = String[]
    local core = read(joinpath(ROOT, "dev", "climb", "core.py"), String)
    local text_of(f) = read(joinpath(ROOT, f), String)
    local names = _corpus_loader().JUDGE_MODULES
    isempty(judge_modules_fault(core, text_of, names)) || push!(out, "negative missed: the list as it is disagrees with the judge's files")
    isempty(judge_modules_fault(core, text_of, filter(!=(:WTVerdict), names))) &&
        push!(out, "negative missed: a list without the verdict's module passes")
    isempty(judge_modules_fault(core, text_of, (names..., :WTNoJudgeFile))) &&
        push!(out, "negative missed: a list naming a module no judge file defines passes")
    return out
end

function door_users_negatives_missed()::Vector{String}
    local out = String[]
    local setup, door = (read(joinpath(ROOT, "dev", "climb", f), String) for f in ("setup-users.sh", "door.py"))
    isempty(door_users_fault(setup, door)) || push!(out, "negative missed: the two lists as they are disagree")
    isempty(door_users_fault(replace(setup, "_wtdep:470" => "_wtdep:470 _wtextra:471"), door)) &&
        push!(out, "negative missed: a user setup-users.sh makes and no role runs as passes")
    isempty(door_users_fault(setup, replace(door, "\"deps\": \"_wtdep\"" => "\"deps\": \"_wtdeps\""))) &&
        push!(out, "negative missed: a role run as a user setup-users.sh does not make passes")
    return out
end

# ---- L209: one Co-Authored-By trailer per commit (dev/LEDGER.md D24, A35E4) ----------------------
# the hook's verdict on a planted message: true when dev/hooks/commit-msg accepts it
function hook_accepts(message::String)::Bool
    local f = tempname()
    write(f, message)
    local ok = success(pipeline(`sh $(joinpath(ROOT, "dev", "hooks", "commit-msg")) $f`; stderr = devnull))
    rm(f; force = true)
    return ok
end

# L209's negative test: the hook refuses two trailers (one indented), accepts one
function trailer_negatives_missed()::Vector{String}
    local out = String[]
    local base = "fix(hooks): a planted subject that says what it does\n\nCharter: C0 (x)\nCo-Authored-By: A <a@b>\n"
    hook_accepts(base) || push!(out, "negative missed: the hook refuses a message with one Co-Authored-By trailer")
    # the Charter line is a trailer git reads, in the last paragraph: a blank line before Co-Authored-By leaves it prose (A93S6)
    hook_accepts("fix(hooks): a planted subject that says what it does\n\nCharter: C0 (x)\n\nCo-Authored-By: A <a@b>\n") &&
        push!(out, "negative missed: the hook accepts a Charter line outside the trailer block")
    hook_accepts(base * "    Co-Authored-By: A <a@b>\n") && push!(out, "negative missed: the hook accepts an indented second trailer")
    hook_accepts(base * "Co-authored-by: B <c@d>\n") && push!(out, "negative missed: the hook accepts a second trailer in another case")
    # a Fixes: line lists IDs alone; a partial fix is Narrows: (A81S3)
    hook_accepts(base * "Fixes: A1B1, A1B2\n") || push!(out, "negative missed: the hook refuses a Fixes: line of IDs")
    hook_accepts(base * "Fixes: A1B1 (interim)\n") && push!(out, "negative missed: the hook accepts a Fixes: line with a parenthetical")
    hook_accepts(base * "Narrows: A1B1 — step one\n") || push!(out, "negative missed: the hook refuses a Narrows: line")
    return out
end

# ---- L208: the rebuild's src progress, printed after every landing (dev/LEDGER.md D40) ---------------
# dev/src_progress.sh's output for planted numbers, or for this tree with none
src_progress(args::String...)::String = read(`bash $(joinpath(ROOT, "dev", "src_progress.sh")) $args`, String)

# this tree's line, its counts read in this process, which has WasmTarget and the generator loaded
# (progress_counts, the one reading src_progress.sh's own julia shares), and the rest by the program: a second
# julia loading WasmTarget again was most of L208's children's CPU (wt3-latency's table); with the kinds
# cache's file, whose record L208 reads
function src_progress_here()::Tuple{String,String}
    local cache = String(readchomp(`bash $(joinpath(ROOT, "dev", "src_progress.sh")) key --header $(julia_header())`))
    local m = progress_kinds_module()
    local c = Base.invokelatest(getglobal(m, :progress_counts), Base.invokelatest(getglobal(getglobal(m, :Skeleton), :read_scope)), cache)
    return src_progress("line", string.(c)..., cache), cache
end

# dev/progress_kinds.jl loaded once, beside WasmTarget and the generator (its line's reading and L208's plants)
const PROGRESS_KINDS_MODULE = Ref{Union{Nothing,Module}}(nothing)
function progress_kinds_module()::Module
    PROGRESS_KINDS_MODULE[] === nothing || return PROGRESS_KINDS_MODULE[]
    local wt = Base.require(Base.PkgId(Base.UUID("9f3a1415-1112-405b-ae89-c61daf9872bd"), "WasmTarget"))
    local sk = skeleton_module()
    local m = Module(:ProgressCounts)
    Core.eval(m, :(const Skeleton = $sk)); Core.eval(m, :(const WasmTarget = $wt))
    Base.include(m, joinpath(ROOT, "dev", "progress_kinds.jl"))
    return PROGRESS_KINDS_MODULE[] = m
end

# the line of dev/ship.sh that prints, after its push, the src progress line its check's ratchet printed
const SHIP_SRC_LINE = raw"    grep -E '^ *· src:' .wtd/ratchet.out | sed 's/^ *· //'; exit 0"

# L208's negative test: four src-less landings print no note, five print it, the line keeps its form
function src_progress_negatives_missed()::Vector{String}
    local out = String[]
    occursin("note:", src_progress("10", "2", "4")) && push!(out, "negative missed: four src-less landings printed the note")
    occursin("note:", src_progress("10", "2", "5")) || push!(out, "negative missed: five src-less landings printed no note")
    startswith(src_progress("10", "2", "0"), "src: 2 of 10 anchored dart definitions ported") || push!(out, "negative missed: the line's form")
    # A64E2: a definition only rejects when Julia's inference finds it never returns (a guard and then a rejection,
    # and a call to a helper that only rejects, among them), its kind a gap where a reject! in its typed code takes
    # one; an Internal one whose dart member throws first is DartThrow, naming the throw's line, and one that is
    # abstract DartAbstract, naming its declaration; a dart body and a bodiless constructor are neither
    local wt = Base.require(Base.PkgId(Base.UUID("9f3a1415-1112-405b-ae89-c61daf9872bd"), "WasmTarget"))
    local rp = Module(:RejectPlant)
    Core.eval(rp, :(import WasmTarget: reject!, Internal, Unported, InvalidModule, Rejection))
    Base.include_string(rp, """
        single(x::Int) = reject!(Internal("single"), "at")
        guarded(x::Int) = (x > 0 || reject!(Unported("guard"), "at"); reject!(Internal("after"), "at"))
        either(x::Int) = x > 0 ? x : reject!(Internal("else"), "at")
        helper(at::String)::Union{} = reject!(Internal("helper"), at)
        through(x::Int) = helper("at")
        guard_only(v::Vector{Int})::Nothing = (isempty(v) || reject!(Internal("guard"), "at"); return nothing)
        checks(v::Vector{Int})::Nothing = (isempty(v) || reject!(InvalidModule("check"), "at"); return nothing)
        effect(v::Vector{Int})::Nothing = (isempty(v) || reject!(Internal("effect"), "at"); push!(v, 1); return nothing)
        sink(v::Vector{Int})::Nothing = (empty!(v); nothing)
        returned(v::Vector{Int})::Nothing = (isempty(v) || reject!(Internal("returned"), "at"); return sink(v))
        stored(v::Vector{Int})::Nothing = (n = length(v); n > 0 || reject!(Internal("stored"), "at"); return nothing)
        loose(r::Rejection) = reject!(r, "at")
        hidden(v::Vector{Int})::Nothing = (isempty(v) || reject!(Internal("hidden"), "at"); x = push!(v, 1); return nothing)
        """, "/plant/src/rp.jl")
    local ms(f) = collect(methods(getglobal(rp, f)))
    local pe(a, f) = (anchor = a, ported = true, methods = ms(f))
    local rk = Base.invokelatest(getfield(wt, :rejection_only_kinds), Any[
        pe("a/single", :single), pe("a/guarded", :guarded), pe("a/either", :either), pe("a/through", :through),
        pe("a/guard_only", :guard_only), pe("a/checks", :checks), pe("a/effect", :effect), pe("a/returned", :returned),
        pe("a/stored", :stored), pe("a/hidden", :hidden)])
    get(rk, "a/single", nothing) === :Internal || push!(out, "negative missed: a body of one Internal rejection counts as a body")
    get(rk, "a/guarded", nothing) === :Unported || push!(out, "negative missed: a guard and then a rejection counts as a body, or its gap reads Internal")
    get(rk, "a/either", nothing) === :body || push!(out, "negative missed: a body with a path that returns a value counts as a rejection")
    get(rk, "a/through", nothing) === :Internal || push!(out, "negative missed: a call to a helper that only rejects counts as a body")
    # A72S1: a guard, a rejection and a return of nothing is a rejection; a check's rejection, a call made for
    # its effect, and a call whose value a return reads, are bodies
    # a guard's kind is Guard, its own category beside Internal (A91S1): the guard rule, not inference's Union{}
    get(rk, "a/guard_only", nothing) === :Guard || push!(out, "negative missed: a guard that rejects and returns nothing otherwise counts as a body, or as a method that never returns")
    get(rk, "a/checks", nothing) === :body || push!(out, "negative missed: a check whose rejection is InvalidModule counts as a rejection-only stub")
    get(rk, "a/effect", nothing) === :body || push!(out, "negative missed: a guard followed by a call made for its effect counts as a rejection")
    get(rk, "a/returned", nothing) === :body || push!(out, "negative missed: a guard followed by a call whose value a return reads counts as a rejection")
    get(rk, "a/stored", nothing) === :Guard || push!(out, "negative missed: a guard whose value is stored to a local no return reads counts as a body, or as a method that never returns")
    get(rk, "a/hidden", nothing) === :body || push!(out, "negative missed: a call made for its effect, its value stored to a local never read, counts as a rejection")
    # A74S2: a rejection whose kind the typed code does not fix is refused, never read as Internal or a body
    local V = getfield(wt, :ConstructionViolation)
    (try; Base.invokelatest(getfield(wt, :rejection_only_kinds), Any[pe("a/loose", :loose)]); false; catch e; e isa V; end) ||
        push!(out, "negative missed: a reject! of a rejection whose kind is not fixed is read as a kind")
    # a method whose own signature matches no method of its own (deleted after its entry was taken) is refused,
    # never read as a body (A75E3)
    Core.eval(rp, :(gone(x::Int) = reject!(Internal("gone"), "at")))
    local gm = Base.invokelatest(() -> collect(methods(getglobal(rp, :gone))))
    Base.delete_method(only(gm))
    (try; Base.invokelatest(getfield(wt, :rejection_only_kinds), Any[(anchor = "a/gone", ported = true, methods = gm)]); false
     catch e; e isa V && occursin("matches no method of its own", sprint(showerror, e)); end) ||
        push!(out, "negative missed: a method whose signature matches no method of its own is read as a kind")
    # a method Julia's inference gives no frame (a generator that throws, which inference swallows: A78S1) is
    # refused, never read as a body
    Core.eval(rp, :(@generated noframe(x::Int) = error("no body")))
    (try; Base.invokelatest(getfield(wt, :rejection_only_kinds), Any[(anchor = "a/noframe", ported = true, methods = collect(methods(getglobal(rp, :noframe))))]); false
     catch e; e isa V && occursin("no frame", sprint(showerror, e)); end) ||
        push!(out, "negative missed: a method inference gives no frame is read as a kind")
    # NoCounterpart (the lead's ruling, 2026-11-26): a definition whose own signature holds a type a NoCounterpart table
    # registers, a struct no value inhabits named by a table's row, is unreachable by construction, its line the row's
    # reason (the one row registering the type, or the rows its dart declaration's parameters name where several do);
    # a reject! with no such parameter, one taking a struct that only shares a registered type's name, one taking an
    # uninhabited struct no table registers, one taking an inhabited row's type, and an anchor with one method lacking
    # it, each still Internal; a body taking the type a body; and the real tables register every KERNEL_TYPES row
    # naming NoCounterpart
    local pk = progress_kinds_module()
    local np = Module(:NoCounterpartPlant)
    Core.eval(np, :(import WasmTarget: reject!, Internal))
    Base.include_string(np, """
        struct NoWay; _never::Union{}; NoWay(args...) = reject!(Internal("NoWay has no value"), "NoWay"); end
        struct NoPath; _never::Union{}; NoPath(args...) = reject!(Internal("NoPath has no value"), "NoPath"); end
        struct Shadow; _never::Union{}; Shadow(args...) = reject!(Internal("Shadow has no value"), "Shadow"); end
        module Decoy
            struct NoWay; _never::Union{}; NoWay(args...) = error("no value"); end
        end
        const PLANT_TABLE = (("plant/lib", "Way") => ("NoWay", "no counterpart: the planted way"),
                             ("plant/lib", "Count") => ("Int64", "a count is an Int64"),
                             ("plant/lib", "PathA") => ("NoPath", "no counterpart: path A"),
                             ("plant/lib", "PathB") => ("NoPath", "no counterpart: path B"))
        typed(self::Int, x::NoWay)::Union{} = reject!(Internal("typed"), "at")
        plain(x::Int) = reject!(Internal("plain"), "at")
        decoy(x::Decoy.NoWay) = reject!(Internal("decoy"), "at")
        shadow(x::Shadow) = reject!(Internal("shadow"), "at")
        mixed(x::NoWay) = reject!(Internal("mixed"), "at")
        mixed(x::String) = reject!(Internal("mixed"), "at")
        returns(x::NoWay) = 1
        path(self::Int, p::NoPath) = reject!(Internal("path"), "at")
        """, "/plant/src/np.jl")
    local nms(f) = collect(methods(getglobal(np, f)))
    local npe = Any[(anchor = "n/$f", ported = true, methods = nms(f)) for f in (:typed, :plain, :decoy, :shadow, :mixed, :returns, :path)]
    local nk = Base.invokelatest(getfield(wt, :rejection_only_kinds), npe)
    local ntab = Base.invokelatest(getglobal(pk, :no_counterpart_tables), np)
    local Skm = getglobal(pk, :Skeleton)
    local tok(t) = Base.invokelatest(getfield(Skm, :Tok), :ident, t, 2, 0)
    local pdecl = Base.invokelatest(getfield(Skm, :Decl), :method, "P.path", 2, String[], "", [tok("PathB"), tok("p")], typeof(tok("p"))[])
    local nkk, nkl = Base.invokelatest(getglobal(pk, :no_counterpart_kinds), nk, Dict{String,String}(), npe, Dict("n/path" => pdecl), ntab)
    get(nkk, "n/typed", nothing) === :NoCounterpart || push!(out, "negative missed: a definition whose signature holds a type a NoCounterpart table registers does not count NoCounterpart")
    occursin("PLANT_TABLE Way: no counterpart: the planted way", get(nkl, "n/typed", "")) || push!(out, "negative missed: a NoCounterpart definition's line does not name its table row's reason")
    get(nkk, "n/plain", nothing) === :Internal || push!(out, "negative missed: a reject! with no uninhabited parameter does not count Internal")
    get(nkk, "n/decoy", nothing) === :Internal || push!(out, "negative missed: a definition taking a struct that only shares a registered type's name, in no table, does not count Internal")
    get(nkk, "n/shadow", nothing) === :Internal || push!(out, "negative missed: a definition taking an uninhabited struct no table registers does not count Internal")
    get(nkk, "n/mixed", nothing) === :Internal || push!(out, "negative missed: an anchor one of whose methods takes no registered type counts NoCounterpart")
    get(nkk, "n/returns", nothing) === :body || push!(out, "negative missed: a body taking a registered type does not count a body")
    (get(nkk, "n/path", nothing) === :NoCounterpart && occursin("PathB: no counterpart: path B", get(nkl, "n/path", "")) &&
     !occursin("path A", get(nkl, "n/path", ""))) || push!(out, "negative missed: a type several rows register is not read by the row its dart declaration names")
    any(r -> r.name == "Count", ntab) && push!(out, "negative missed: a row naming an inhabited type registers it")
    local kt = getfield(wt, :KERNEL_TYPES)
    local real = Base.invokelatest(getglobal(pk, :no_counterpart_tables), wt)
    count(r -> r.table == "WasmTarget.KERNEL_TYPES" && r.type === getfield(wt, :NoCounterpart), real) == count(r -> r.second[1] == "NoCounterpart", kt) > 0 ||
        push!(out, "negative missed: the tables read do not register every KERNEL_TYPES row naming NoCounterpart")
    # the line: a NoCounterpart definition beside DartAbstract, never in the headline, and in the sum
    startswith(src_progress("line", "10", "9", "1", "0", "0", "1", "0", "2", "hit", joinpath(ROOT, "plant.tsv")), "src: 5 of 10 anchored dart definitions ported with a body") ||
        push!(out, "negative missed: a NoCounterpart definition counted ported")
    occursin("1 in place of a dart abstract declaration (no body to port) and 2 unreachable by construction", src_progress("line", "10", "9", "1", "0", "0", "1", "0", "2", "hit", joinpath(ROOT, "plant.tsv"))) ||
        push!(out, "negative missed: the line does not report NoCounterpart's count beside DartAbstract's")
    # dart's members read by dev/skeleton.jl's reader, the one dart reader (A74S1): an Internal rejection porting a
    # throwing body is DartThrow at the throw's line, one in place of an abstract declaration DartAbstract at
    # its line; a dart body, a bodiless constructor and an enum (its values parts of it) are neither
    local sk = Module(:SkelKinds)
    Base.include(sk, joinpath(ROOT, "dev", "skeleton.jl"))
    local Sk = getfield(sk, :Skeleton)
    local dfile = "dart2wasm/lib/plant.dart"
    local dtext = "abstract class P {\n  int get size;\n  void thrower() {\n    // the reason\n    throw StateError('no');\n  }\n" *
                  "  void bodied() {\n    print(1);\n  }\n  P(this.x);\n}\nenum E {\n  one,\n  two\n}\n"
    local dl = Base.invokelatest(() -> Vector{getfield(Sk, :Decl)}())
    Base.invokelatest(getfield(Sk, :declarations), Base.invokelatest(getfield(Sk, :lex), dtext, dfile), 1,
                      length(Base.invokelatest(getfield(Sk, :lex), dtext, dfile)) + 1, "", dfile, dl)
    local byanchor = Dict(Base.invokelatest(getfield(Sk, :anchor), dfile, d) => d for d in dl)
    local internal = Dict(a => :Internal for a in keys(byanchor))
    local dk, dln = Base.invokelatest(getfield(Sk, :dart_kinds), internal, byanchor)
    local kind_of(sym) = (local a = findfirst(k -> endswith(k, " " * sym), collect(keys(dk))); a === nothing ? nothing : (dk[collect(keys(dk))[a]], get(dln, collect(keys(dk))[a], nothing)))
    kind_of("P.thrower") == (:DartThrow, "pkg/dart2wasm/lib/plant.dart:5") ||
        push!(out, "negative missed: a rejection porting a dart body that throws is not DartThrow at the throw's line")
    kind_of("P.size") == (:DartAbstract, "pkg/dart2wasm/lib/plant.dart:2") ||
        push!(out, "negative missed: a rejection in place of a dart abstract declaration is not DartAbstract at its line")
    (kind_of("P.bodied") == (:Internal, nothing) && kind_of("P") == (:Internal, nothing) && kind_of("E") == (:Internal, nothing)) ||
        push!(out, "negative missed: a rejection porting a dart body, a bodiless constructor or an enum reads DartThrow or DartAbstract")
    # the kinds cache's key (dev/cache_key.sh, Base's staleness rule, A76E1): the same inputs give the same key;
    # an edit only to the dart reader, only to the program, only to a pin, or a text moved between two files,
    # each gives another
    mktempdir() do t
        local g = (args...) -> Base.run(pipeline(`git -C $t -c user.email=l@l -c user.name=l -c commit.gpgsign=false $args`; stdout = devnull, stderr = devnull))
        g("init", "-q"); mkpath(joinpath(t, "src", "julia")); mkpath(joinpath(t, "dev"))
        cp(joinpath(ROOT, "dev", "cache_key.sh"), joinpath(t, "dev", "cache_key.sh"))
        local w(f, x) = write(joinpath(t, f), x)
        w("src/julia/parity.jl", "const PIN = \"aaaa\"\nf() = 1\n"); w("src/b.jl", "g() = 2\n")
        w("dev/skeleton.jl", "# reader\n"); w("dev/src_progress.sh", "# program\n"); g("add", "-A"); g("commit", "-qm", "k0")
        local key() = readchomp(Cmd(`bash dev/cache_key.sh --header $(julia_header()) src dev/skeleton.jl dev/src_progress.sh`; dir = t))
        local k0 = key()
        key() == k0 || push!(out, "negative missed: the same inputs give two keys")
        local differs(what, f, x) = (local old = read(joinpath(t, f), String); w(f, x); local k = key(); w(f, old); k == k0 && push!(out, "negative missed: $what keeps the kinds cache's key"))
        differs("an edit only to the dart reader", "dev/skeleton.jl", "# reader, changed\n")
        differs("an edit only to the program", "dev/src_progress.sh", "# program, changed\n")
        differs("an edit only to a pin", "src/julia/parity.jl", "const PIN = \"bbbb\"\nf() = 1\n")
        w("src/julia/parity.jl", "const PIN = \"aaaa\"\n"); w("src/b.jl", "f() = 1\ng() = 2\n")
        key() == k0 && push!(out, "negative missed: a text moved between two files keeps the kinds cache's key")
        # a directory named last reads its files too (a pathspec that names no file is no failure of the key)
        local lastdir() = readchomp(Cmd(`bash dev/cache_key.sh --header $(julia_header()) dev/skeleton.jl src`; dir = t))
        local d0 = lastdir()
        w("src/b.jl", "f() = 1\ng() = 3\n")
        lastdir() == d0 && push!(out, "negative missed: an edit under a directory named last keeps the kinds cache's key")
        # a key past a failed input is refused (A78E1): a tracked input missing, and a julia whose header fails
        local refused(cmd) = !success(pipeline(cmd; stdout = devnull, stderr = devnull))
        rm(joinpath(t, "src", "b.jl"))
        refused(Cmd(`bash dev/cache_key.sh --header $(julia_header()) src dev/skeleton.jl`; dir = t)) || push!(out, "negative missed: a key computed with a tracked input missing")
        w("src/b.jl", "f() = 1\ng() = 3\n")
        local fake = mktempdir()
        write(joinpath(fake, "julia"), "#!/bin/sh\nexit 1\n"); chmod(joinpath(fake, "julia"), 0o755)
        refused(setenv(Cmd(`bash dev/cache_key.sh src dev/skeleton.jl`; dir = t), "PATH" => fake * ":" * ENV["PATH"], "HOME" => homedir(), "WT_JULIA_HEADER" => julia_header())) ||
            push!(out, "negative missed: a key computed with the julia's header failing")
        rm(fake; recursive = true)
        # a pinned checkout's head moved gives another key (A78S2): HOME's dart-sdk checkout, moved by a commit
        mktempdir() do h
            local co = joinpath(h, ".cache", "wasmtarget", "dart-sdk"); mkpath(co)
            local gh = (args...) -> Base.run(pipeline(`git -C $co -c user.email=l@l -c user.name=l -c commit.gpgsign=false $args`; stdout = devnull, stderr = devnull))
            gh("init", "-q"); gh("commit", "-q", "--allow-empty", "-m", "a")
            local hk() = readchomp(setenv(Cmd(`bash dev/cache_key.sh --header $(julia_header()) src dev/skeleton.jl`; dir = t), "PATH" => ENV["PATH"], "HOME" => h))
            local h0 = hk()
            gh("commit", "-q", "--allow-empty", "-m", "b")
            hk() == h0 && push!(out, "negative missed: a pinned checkout's head moved keeps the kinds cache's key")
        end
        # a cache that records its inputs (dev/progress_kinds.jl) is read again only while each is unchanged (`--fresh`,
        # Base's any_includes_stale): fresh as written, stale past an edit or a removal, refused recording none
        local rec = joinpath(t, "rec.tsv")
        local ids = readlines(pipeline(Cmd(`bash dev/cache_key.sh --ids`; dir = t); stdin = IOBuffer("src/b.jl\ndev/skeleton.jl\nsrc/julia\n")))
        write(rec, join(("#input\t" * r * "\n" for r in ids)) * "k\tInternal\n")
        local fresh() = Base.run(pipeline(ignorestatus(Cmd(`bash dev/cache_key.sh --fresh $rec`; dir = t)); stdout = devnull, stderr = devnull)).exitcode
        fresh() == 0 || push!(out, "negative missed: a cache whose recorded inputs are unchanged is not fresh")
        # a directory recorded (an image's include_dependency on a directory) by its listing, Base's content for it
        w("src/julia/new.jl", "h() = 5\n")
        fresh() == 1 || push!(out, "negative missed: a cache whose recorded directory gained a file is fresh")
        rm(joinpath(t, "src", "julia", "new.jl"))
        w("src/b.jl", "f() = 1\ng() = 4\n")
        fresh() == 1 || push!(out, "negative missed: a cache whose recorded input changed is fresh")
        rm(joinpath(t, "src", "b.jl"))
        fresh() == 1 || push!(out, "negative missed: a cache whose recorded input was removed is fresh")
        w("src/b.jl", "f() = 1\ng() = 3\n"); fresh() == 0 || push!(out, "negative missed: a cache whose input was restored is not fresh")
        write(rec, "k\tInternal\n")
        fresh() == 2 || push!(out, "negative missed: a cache recording no input is not refused")
    end
    # dev/ship.sh's port class (A66E4): a change to src/'s code, never a comment, a blank line or a file outside src/
    mktempdir() do t
        local g = (args...) -> Base.run(pipeline(`git -C $t -c user.email=l@l -c user.name=l -c commit.gpgsign=false $args`; stdout = devnull, stderr = devnull))
        g("init", "-q"); mkpath(joinpath(t, "src"))
        local a = joinpath(t, "src", "a.jl")
        write(a, "f(x) = x\n# a note\n"); write(joinpath(t, "README"), "d\n"); g("add", "-A"); g("commit", "-qm", "c0")
        local c0 = readchomp(`git -C $t rev-parse HEAD`)
        local code(base = c0) = Base.run(pipeline(Cmd(`bash $(joinpath(ROOT, "dev", "src_progress.sh")) code $base HEAD`; dir = t, ignorestatus = true);
                                                  stdout = devnull, stderr = devnull)).exitcode
        write(a, "f(x) = x\n# a note, reworded\n\n    # an indented note\n"); write(joinpath(t, "README"), "e\n"); g("commit", "-qam", "notes")
        code() == 1 || push!(out, "negative missed: a change to src/'s comments and blank lines and a file outside src/ ranks as port work")
        write(a, "f(x) = x + 1\n# a note\n"); g("commit", "-qam", "code")
        code() == 0 || push!(out, "negative missed: a changed line of src/'s code does not rank as port work")
        g("reset", "-q", "--hard", c0); write(a, "# a note\n"); g("commit", "-qam", "removal")
        code() == 0 || push!(out, "negative missed: a removed line of src/'s code does not rank as port work")
        code("nosuchref") == 2 || push!(out, "negative missed: a base that names no commit")
        # a diff past a pipe's buffer: the class stops reading at its first line of code, which is no error
        g("reset", "-q", "--hard", c0); write(a, join(("g$i(x) = x + $i" for i in 1:20000), "\n")); g("commit", "-qam", "large")
        code() == 0 || push!(out, "negative missed: a large change to src/'s code does not rank as port work")
    end
    # a rejection-only body is never counted ported (Dale 2026-10-29: "DO NOT allow stubs to be clalled complete")
    startswith(src_progress("10", "8", "0", "2", "1"), "src: 5 of 10 anchored dart definitions ported with a body") ||
        push!(out, "negative missed: rejection-only bodies counted as ported")
    return out
end

# ---- L226: dart2wasm's test set, ported with Julia as the ground truth (dev/LEDGER.md D41) ----------
# test/dart_tests.toml gives every .dart file under the three test roots at the pin one entry: behavior
# (the smoke cases porting it), structural (the property its golden pins), not portable (why) or a
# helper (the entries it serves); the files are read from the pinned commit's tree in the checkout
# L213 reads, so a file added at the pin or an entry dropped fails
const DART_TESTS_PATH = joinpath(ROOT, "test", "dart_tests.toml")
const DART_TEST_ROOTS = ("pkg/dart2wasm/test/", "tests/web/wasm/", "tests/language/")
# each kind's fields besides `kind`, exactly
const DART_TEST_FIELDS = Dict("behavior" => ["what", "cases"], "structural" => ["what", "property", "cases"],
                              "not_portable" => ["what", "reason"], "helper" => ["what", "of"])
const DartTestEntry = Pair{String,Dict{String,Union{String,Vector{String}}}}
# the exclusions of dev/PARITY_MASTER.md's Scope, by its own words (each must stand in that section): a
# directory is not portable only by one of them, every file under it then outside WT's scope; any other
# directory is split by file, its runtime files ported and each static one not portable by its own reason
const DART_SCOPE_EXCLUSIONS = ["reflection", "eval", "world-age mutation", "runtime method definition", "async", "tasks",
                               "threads", "atomics", "deferred loading", "ccall", "dlopen", "filesystem", "sockets"]
# a hedged reason admits portable files under it (dev/AUDIT.md A41E6)
const DART_HEDGE = r"\b(mostly|largely|mainly|partly|ported under)\b"i
_dart_names(text::AbstractString, term::AbstractString) = occursin(Regex("\\b" * replace(term, "-" => "\\-") * "\\b", "i"), text)

# the entries of a map's text in order, and its faults as a text: a line that is no header, field,
# comment or blank, a value that is no one-line string or list of strings, a header or field twice
function dart_test_entries(text::AbstractString)::Tuple{Vector{DartTestEntry},Vector{String}}
    local entries = DartTestEntry[]
    local faults = String[]
    local seen = Set{String}()
    for (i, l) in enumerate(split(text, '\n'))
        local s = strip(l)
        (isempty(s) || startswith(s, '#')) && continue
        local h = match(r"^\[\"([^\"]+)\"\]$", s)
        if h !== nothing
            h[1] in seen && push!(faults, "test/dart_tests.toml:$i: [\"$(h[1])\"] appears twice")
            push!(seen, h[1])
            push!(entries, String(h[1]) => Dict{String,Union{String,Vector{String}}}())
            continue
        end
        local f = match(r"^(\w+) = (.*)$", s)
        if f === nothing || isempty(entries)
            push!(faults, "test/dart_tests.toml:$i: neither a header, a field of an entry, a comment nor blank: $s")
            continue
        end
        local d = last(entries[end])
        haskey(d, f[1]) && push!(faults, "test/dart_tests.toml:$i: $(f[1]) appears twice in [\"$(first(entries[end]))\"]")
        if (sv = match(r"^\"([^\"]*)\"$", f[2])) !== nothing
            d[f[1]] = String(sv[1])
        elseif occursin(r"^\[(?:\s*\"[^\"]*\"\s*(?:,\s*\"[^\"]*\"\s*)*)?\]$", f[2])
            d[f[1]] = String[String(m[1]) for m in eachmatch(r"\"([^\"]*)\"", f[2])]
        else
            push!(faults, "test/dart_tests.toml:$i: $(f[1]) is no one-line string or list of strings")
        end
    end
    return entries, faults
end

# the faults of a map against the .dart files at the pin and the smoke corpus's case keys
function dart_test_faults(entries::AbstractVector{DartTestEntry}, files::AbstractVector{String},
                          cases::AbstractSet{String}, exclusions::AbstractVector{String} = DART_SCOPE_EXCLUSIONS)::Vector{String}
    local out = String[]
    local named = Set{String}(first.(entries))
    for (key, d) in entries
        local at = "[\"$key\"]"
        any(r -> startswith(key, r), DART_TEST_ROOTS) || push!(out, "$at is under no dart test root ($(join(DART_TEST_ROOTS, ", ")))")
        if endswith(key, "/")
            any(f -> startswith(f, key), files) || push!(out, "$at names no directory of .dart files at the pin")
        elseif !(key in files)
            push!(out, "$at names no .dart file at the pin")
        end
        local kind = get(d, "kind", "")
        if !(kind isa String) || !haskey(DART_TEST_FIELDS, kind)
            push!(out, "$at has the kind $(repr(kind)), not one of $(join(sort!(collect(keys(DART_TEST_FIELDS))), ", "))")
            continue
        end
        local want = DART_TEST_FIELDS[kind]
        for k in sort!(collect(keys(d)))
            k == "kind" || k in want || push!(out, "$at, $kind, carries $k")
        end
        for k in want
            local v = get(d, k, nothing)
            local list = k in ("cases", "of")
            if v === nothing || (list ? !(v isa Vector{String}) : !(v isa String) || isempty(strip(v)))
                push!(out, "$at, $kind, has no $(list ? "list" : "text") $k")
            elseif k == "reason"
                occursin(DART_HEDGE, v) && push!(out, "$at, not portable, gives a hedged reason ($(match(DART_HEDGE, v).match)): split it by file")
                endswith(key, "/") && !any(t -> _dart_names(v, t), exclusions) &&
                    push!(out, "$at, a directory not portable, names no scope exclusion of dev/PARITY_MASTER.md ($(join(exclusions, ", "))): split it by file")
            elseif k == "cases"
                foreach(c -> c in cases || push!(out, "$at names the smoke case $c, which test/smoke_corpus.jl does not hold"), v)
            elseif k == "of"
                isempty(v) && push!(out, "$at, a helper, serves no entry")
                foreach(e -> (e in named && e != key) || push!(out, "$at serves $e, which is no other entry"), v)
            end
        end
    end
    # each file covered by exactly one entry: its own path, or a directory's holding it
    for f in files
        local by = [k for k in named if k == f || (endswith(k, "/") && startswith(f, k))]
        length(by) == 1 || push!(out, isempty(by) ? "$f, a dart test file at the pin, has no entry in test/dart_tests.toml" :
                                                      "$f is covered by $(length(by)) entries: $(join(sort!(by), ", "))")
    end
    return out
end

# the .dart files under the three roots at the pin, read from the pinned commit's tree in the checkout of
# dart-lang/sdk at ~/.cache/wasmtarget/dart-sdk (dev/fetch_dart_sdk.sh; a blob-less fetch holds the tree),
# or nothing when that checkout holds no such commit
function dart_test_files_at_pin()::Union{Vector{String},Nothing}
    local pm = match(r"\b([0-9a-f]{40})\b", _text(joinpath(ROOT, "dev", "PARITY_MASTER.md")))
    pm === nothing && return nothing
    local dir = joinpath(homedir(), ".cache", "wasmtarget", "dart-sdk")
    isdir(dir) || return nothing
    local io = IOBuffer()
    success(pipeline(`git -C $dir ls-tree -r --name-only $(pm[1]) -- $DART_TEST_ROOTS`; stdout = io, stderr = devnull)) || return nothing
    return sort!(filter(f -> endswith(f, ".dart"), String.(split(String(take!(io)), '\n'; keepempty = false))))
end

# a smoke corpus's case keys, `<group>/<case>`: each `_c("<key>"` line, each case `("<name>",` of a
# `_g`/`_xf` group, and `<group>/*` for a group its generator file builds (`_lazy_g`/`_lazy_xf`)
function corpus_case_keys(text::AbstractString)::Set{String}
    local keys = Set{String}()
    local group = ""
    for l in eachline(IOBuffer(text))
        local p = match(r"^\s*_c\(\s*\"([^\"]+)\"", l)
        p === nothing || (push!(keys, p[1]); continue)
        local lz = match(r"^\s*_lazy_(?:g|xf)\(\s*\"([^\"]+)\"", l)
        lz === nothing || (push!(keys, lz[1] * "/*"); group = ""; continue)
        local g = match(r"^\s*_(?:g|xf)\(\s*\"([^\"]+)\"", l)
        g === nothing || (group = g[1]; continue)
        local c = match(r"^\s*\(\s*\"([^\"]+)\"\s*,", l)
        c === nothing || isempty(group) || push!(keys, group * "/" * c[1])
    end
    return keys
end
# the smoke corpus's labels, the snapshot's and every unit's, by the corpus loader's one reader of a registration
smoke_case_keys()::Set{String} = Set{String}("$g/$c" for p in _corpus_loader().corpus_files(ROOT)
                                             for (_, g, c) in _corpus_loader().registered(_text(joinpath(ROOT, p)); filename = p))
_corpus_loader() = CorpusLoader

# this tree's faults, and its counts printed
function dart_tests_faults_here()::Vector{String}
    isfile(DART_TESTS_PATH) || return ["test/dart_tests.toml is missing"]
    local entries, out = dart_test_entries(_text(DART_TESTS_PATH))
    local files = dart_test_files_at_pin()
    files === nothing && return vcat(out, ["no checkout of dart-lang/sdk holding the pinned commit at ~/.cache/wasmtarget/dart-sdk: bash dev/fetch_dart_sdk.sh"])
    local scope = something(match(r"^## Scope\n(.*?)(?=^## |\z)"ms, _text(joinpath(ROOT, "dev", "PARITY_MASTER.md"))), (nothing,))[1]
    for t in DART_SCOPE_EXCLUSIONS
        scope !== nothing && _dart_names(replace(scope, r"\s+" => " "), t) || push!(out, "the scope exclusion \"$t\" stands in no Scope section of dev/PARITY_MASTER.md")
    end
    append!(out, dart_test_faults(entries, files, smoke_case_keys()))
    # the counts by file, each file under the entry covering it
    local by = Dict{String,DartTestEntry}()
    for e in entries
        by[first(e)] = e
    end
    local state = Dict{String,Int}()
    for f in files
        local e = get(by, f, nothing)
        if e === nothing
            local d = dirname(f) * "/"
            while !haskey(by, d) && length(d) > 1
                d = dirname(d[1:end-1]) * "/"
            end
            e = get(by, d, nothing)
        end
        e === nothing && continue
        local k = get(last(e), "kind", "")
        k isa String || continue
        k in ("behavior", "structural") && (k *= isempty(get(last(e), "cases", String[])) ? " pending" : " ported")
        state[k] = get(state, k, 0) + 1
    end
    local s(k) = get(state, k, 0)
    println("    · dart tests at the pin, by file: $(length(files)) files in $(length(entries)) entries: behavior $(s("behavior ported")) ported, ",
            "$(s("behavior pending")) pending; structural $(s("structural ported")) ported, $(s("structural pending")) pending; ",
            "$(s("not_portable")) not portable; $(s("helper")) helpers")
    return out
end

# L226's negative test: a planted map, its files and cases, and each plant answering as stated
function dart_tests_negatives_missed()::Vector{String}
    local files = ["pkg/dart2wasm/test/a_test.dart", "tests/language/d/x_test.dart", "tests/language/d/y_test.dart", "tests/web/wasm/h.dart"]
    local cases = Set(["dart_web/a"])
    local base = """
        # a planted map
        ["pkg/dart2wasm/test/a_test.dart"]
        kind = "behavior"
        what = "w"
        cases = ["dart_web/a"]

        ["tests/language/d/"]
        kind = "not_portable"
        what = "w"
        reason = "deferred loading, outside dev/PARITY_MASTER.md's scope"

        ["tests/web/wasm/h.dart"]
        kind = "helper"
        of = ["pkg/dart2wasm/test/a_test.dart"]
        what = "w"
        """
    local faults(text, fs = files) = (r = dart_test_entries(text); length(r[2]) + length(dart_test_faults(r[1], fs, cases)))
    local plants = [
        ("a whole map", base, files, 0),
        ("a dart test file at the pin with no entry", base, vcat(files, "tests/web/wasm/new_test.dart"), 1),
        ("an entry naming no file at the pin", base * "[\"tests/web/wasm/gone_test.dart\"]\nkind = \"not_portable\"\nwhat = \"w\"\nreason = \"r\"\n", files, 1),
        ("a file covered by its own entry and its directory's", base * "[\"tests/language/d/x_test.dart\"]\nkind = \"not_portable\"\nwhat = \"w\"\nreason = \"r\"\n", files, 1),
        ("a ported entry naming a case the corpus does not hold", replace(base, "[\"dart_web/a\"]" => "[\"dart_web/zzz\"]"), files, 1),
        ("a not portable entry with no reason", replace(base, r"reason = .*\n" => ""), files, 1),
        ("a directory not portable naming no scope exclusion", replace(base, "deferred loading, outside" => "dart syntax, outside"), files, 1),
        ("a directory not portable by an exclusion as a word only", replace(base, "deferred loading, outside" => "dart's evaluation, outside"), files, 1),
        ("a hedged reason", replace(base, "deferred loading, outside" => "deferred loading, mostly outside"), files, 1),
        ("a file not portable by a hedged reason", base * "[\"tests/web/wasm/gone_test.dart\"]\nkind = \"not_portable\"\nwhat = \"w\"\nreason = \"largely static\"\n", vcat(files, "tests/web/wasm/gone_test.dart"), 1),
        ("a structural entry with no property", replace(base, "kind = \"behavior\"" => "kind = \"structural\""), files, 1),
        ("an unknown kind", replace(base, "kind = \"behavior\"" => "kind = \"ported\""), files, 1),
        ("a helper serving no entry", replace(base, "of = [\"pkg/dart2wasm/test/a_test.dart\"]" => "of = [\"tests/web/wasm/x_test.dart\"]"), files, 1),
        ("a line that is no field", base * "kind behavior\n", files, 1),
        ("a header twice", base * "[\"tests/web/wasm/h.dart\"]\n", files, 2),
        ("a field the kind does not carry", replace(base, "what = \"w\"\nreason" => "what = \"w\"\ncases = []\nreason"), files, 1),
        ("an entry under no root", base * "[\"tests/corelib/z_test.dart\"]\nkind = \"not_portable\"\nwhat = \"w\"\nreason = \"r\"\n", vcat(files, "tests/corelib/z_test.dart"), 1),
    ]
    local out = String[]
    for (what, text, fs, want) in plants
        local got = faults(text, fs)
        got == want || push!(out, "negative missed: $what gives $got faults, not $want")
    end
    local e = first(dart_test_entries(base))
    (length(e) == 3 && last(e[1])["cases"] == ["dart_web/a"] && startswith(last(e[2])["reason"], "deferred loading")) ||
        push!(out, "negative missed: the planted map's entries read back")
    return out
end

# ---- the requirements ledger (L204 L205 L206): Dale's requirements, dev/LEDGER.md's rows, each tied
# to the checks that enforce it (dev/CHARTER.md C0) ---------------------------------------------------
const LEDGER_PATH = joinpath(ROOT, "dev", "LEDGER.md")
const LedgerRow = NamedTuple{(:id, :n, :words, :date, :why, :by, :band, :rule),
                             Tuple{String,Int,String,String,String,String,String,String}}

# the ledger's rows in order, and the table lines that do not split into its seven cells
function ledger_rows(text::AbstractString)::Tuple{Vector{LedgerRow},Vector{String}}
    local rows = LedgerRow[]
    local faults = String[]
    for l in split(text, '\n')
        local m = match(r"^\| (D(\d+)) \| (.*) \|\s*$", l)
        m === nothing && continue
        local c = split(m[3], " | ")
        length(c) == 6 || (push!(faults, "$(m[1]) has $(length(c) + 1) cells, not 7 (no cell holds ` | `)"); continue)
        push!(rows, LedgerRow((String(m[1]), parse(Int, m[2]), String(c[1]), String(c[2]), String(c[3]),
                               String(c[4]), String(c[5]), String(c[6]))))
    end
    return rows, faults
end

# a number with its unit (seconds, minutes, lines, chars, a percentage, commits, landings, jobs,
# times): a budget, a target, a cap or a limit, which states its intent and band (L205)
const QUANT_RX = r"(?<![\w.])(?:[1-9]\d*(?:\.\d+)?|0\.\d+)(?:\s|-)?(?:s|seconds?|minutes?|min|ms|lines?|chars?|%|commits?|landings?|jobs?|times)(?!\w)"
has_intent_and_band(s::AbstractString)::Bool = occursin(r"\bintent: \S", s) && occursin(r"\bband: \S", s)

# the ledger's faults, given this file's checks (short ids), the charter's clauses (id => the checks
# each cites), whether a path exists, and dev/MARCH.md's row numbers
function ledger_faults(rows::Vector{LedgerRow}, checks::AbstractSet{String}, clauses::AbstractDict{String,Vector{String}},
                       path_ok::Function, march::AbstractSet{String})::Vector{String}
    local out = String[]
    isempty(rows) && return push!(out, "dev/LEDGER.md holds no row")
    local served = Set{String}()
    for (i, r) in enumerate(rows)
        # a replaced or dropped requirement leaves with its row (Dale 2026-11-04: "do NOT keep stale bloated rules
        # around -- delete and do not mark superseded"); the IDs still only increase, so none is ever reused
        i == 1 || r.n > rows[i-1].n || push!(out, "row $i is $(r.id) after $(rows[i-1].id): the IDs only increase, none reused or renumbered")
        occursin(r"[\"“]", r.words) || push!(out, "$(r.id): Dale's words are not quoted")
        occursin(r"^20\d\d-\d\d-\d\d(?:, 20\d\d-\d\d-\d\d)*$", r.date) || push!(out, "$(r.id): its date `$(r.date)` is not YYYY-MM-DD[, …]")
        strip(r.why) in ("", "—") && push!(out, "$(r.id) says no why")
        local n = 0
        for t in eachmatch(r"`([^`]+)`", r.by)
            local k = String(t[1])
            startswith(k, "planned: ") && continue
            startswith(k, "superseded: ") && (push!(out, "$(r.id) is marked superseded: a replaced requirement is deleted, never kept"); continue)
            n += 1
            if occursin(r"^[LR]\d+[a-z]?$", k)
                k in checks ? push!(served, k) :
                    push!(out, "$(r.id) cites $k, which is no check of test/parity_ratchet.jl")
            elseif occursin(r"^C\d+$", k)
                haskey(clauses, k) ? union!(served, clauses[k]) :
                    push!(out, "$(r.id) cites $k, which is no clause of dev/CHARTER.md")
            elseif occursin('/', k) && !endswith(k, ".md")
                path_ok(k) || push!(out, "$(r.id) cites $k, which does not exist")
            else
                push!(out, "$(r.id) cites `$k`, neither a check, a clause nor a test, hook, script or workflow")
            end
        end
        for p in eachmatch(r"planned: (\d+\.[0-9A-Za-z]+)", r.by)
            n += 1
            String(p[1]) in march || push!(out, "$(r.id) is planned on dev/MARCH.md $(p[1]), which is no row")
        end
        n == 0 && push!(out, "$(r.id) names no check and no `planned: <MARCH row>`")
        strip(r.rule) in ("", "—") && push!(out, "$(r.id) has no rule for agents")
        occursin(QUANT_RX, r.words * " " * r.rule) && !has_intent_and_band(r.band) &&
            push!(out, "$(r.id) states a number without its intent and band")
    end
    for k in sort!(collect(checks))
        k in served || push!(out, "$k serves no requirement: no row of dev/LEDGER.md cites it or a clause that cites it")
    end
    return out
end

# the ledger as the repository holds it: its faults, the charter naming it
function ledger_faults_here()::Vector{String}
    local text = isfile(LEDGER_PATH) ? _text(LEDGER_PATH) : ""
    local rows, out = ledger_rows(text)
    occursin("dev/LEDGER.md", _text(CHARTER_PATH)) || push!(out, "dev/CHARTER.md does not name dev/LEDGER.md")
    local checks = Set{String}(_short_id(first(p)) for p in vcat(METRICS, LOCKS))
    local clauses = Dict{String,Vector{String}}(c => ids for (c, (_, ids)) in charter_clauses())
    local march = Set{String}(String(m[1]) for m in eachmatch(r"^\| (\d+\.[0-9A-Za-z]+) \|"m, _text(joinpath(ROOT, "dev", "MARCH.md"))))
    append!(out, ledger_faults(rows, checks, clauses, p -> ispath(joinpath(ROOT, p)), march))
    return out
end

# L204's negative test: planted ledgers each answer as stated
function ledger_negatives_missed()::Vector{String}
    local head = "| ID | w | d | y | e | b | r |\n|---|---|---|---|---|---|---|\n"
    local row(id, by; words = "\"x\"", date = "2026-10-21", why = "y", band = "—", rule = "do x.") =
        "| $id | $words | $date | $why | $by | $band | $rule |"
    local base = [row("D1", "`L1` `C1`"), row("D2", "`C2` `test/smoke.jl`")]
    local function faults(lines)
        local r, f = ledger_rows(head * join(lines, '\n'))
        return length(f) + length(ledger_faults(r, Set(["L1", "L2", "R3"]), Dict("C1" => ["L2"], "C2" => ["R3"]),
                                                p -> p == "test/smoke.jl", Set(["13.28"])))
    end
    local cases = [
        ("a whole ledger, a planned row among it, a deleted row's ID left as a gap",
         vcat(base, row("D3", "`planned: 13.28`"), row("D5", "`L1`")), 0),
        ("a row citing no check of this file", vcat(base, row("D3", "`L9`")), 1),
        ("a row citing no clause", vcat(base, row("D3", "`C7`")), 1),
        ("a row citing a missing file", vcat(base, row("D3", "`test/none.jl`")), 1),
        ("a row citing prose", vcat(base, row("D3", "`dev/MARCH.md`")), 1),
        ("a row planned on no MARCH row", vcat(base, row("D3", "`planned: 13.99`")), 1),
        ("a row marked superseded", vcat(base, row("D3", "`L1` `superseded: D1`")), 1),
        ("a row that names nothing", vcat(base, row("D3", "noted")), 1),
        ("a reused ID", vcat(base, row("D2", "`L1`")), 1),
        ("IDs out of order", vcat(base, row("D4", "`L1`"), row("D3", "`L1`")), 1),
        ("unquoted words", vcat(base, row("D3", "`L1`"; words = "x")), 1),
        ("a date in no form", vcat(base, row("D3", "`L1`"; date = "Oct 21")), 1),
        ("a row with no rule for agents", vcat(base, row("D3", "`L1`"; rule = "—")), 1),
        ("a number without its band", vcat(base, row("D3", "`L1`"; words = "\"60 s TOPS\"")), 1),
        ("a number with its band", vcat(base, row("D3", "`L1`"; words = "\"60 s TOPS\"", band = "intent: minutes; band: 120 s")), 0),
        ("a check that serves no row", base[1:1], 1),
        ("a table line of six cells", vcat(base, "| D3 | \"x\" | 2026-10-21 | y | `L1` | — |"), 1),
    ]
    local out = String[]
    for (what, lines, want) in cases
        faults(lines) == want || push!(out, "negative missed: $what")
    end
    isempty(first(ledger_rows(""))) && length(ledger_faults(LedgerRow[], Set{String}(), Dict{String,Vector{String}}(), p -> true, Set{String}())) == 1 ||
        push!(out, "negative missed: an empty ledger")
    return out
end

# the checks whose description states a number with its unit but not its intent and band (L205)
quantities_without_band(descs)::Vector{String} = String[id for (id, d) in descs if occursin(QUANT_RX, d) && !has_intent_and_band(d)]

# L205's negative test: planted descriptions each answer as stated
function quantity_negatives_missed()::Vector{String}
    local cases = [("a budget with no intent or band", "the run takes at most 60 s", 1),
                   ("a budget with both", "the run takes at most 60 s; intent: minutes; band: red past 120 s", 0),
                   ("a cap with only its intent", "at most 90 lines; intent: lean", 1),
                   ("a percentage with no band", "more than 15% slower fails", 1),
                   ("a zero count", "asks inference 0 times", 0),
                   ("no number", "every lock is cited", 0),
                   ("a number with no unit", "the 41 probes", 0)]
    local out = String[]
    for (what, d, want) in cases
        length(quantities_without_band(["X" => d])) == want || push!(out, "negative missed: $what")
    end
    return out
end

# AGENTS.md's ledger block: the lines between its markers, each row's rule for agents in order
const AGENTS_LEDGER_BEGIN = "<!-- ledger:begin -->"
const AGENTS_LEDGER_END = "<!-- ledger:end -->"
ledger_agents_lines(rows::Vector{LedgerRow})::Vector{String} = String["- **$(r.id)** $(r.rule)" for r in rows]

# whether AGENTS.md's ledger block is exactly the ledger's rules (L206): its faults, the block it
# should hold printed when it differs
function agents_ledger_faults(agents::AbstractString, rows::Vector{LedgerRow})::Vector{String}
    local ls = split(agents, '\n')
    local i = findfirst(==(AGENTS_LEDGER_BEGIN), ls)
    local j = findfirst(==(AGENTS_LEDGER_END), ls)
    (i === nothing || j === nothing || j < i) && return ["AGENTS.md has no `$AGENTS_LEDGER_BEGIN` … `$AGENTS_LEDGER_END` block"]
    local want = ledger_agents_lines(rows)
    String.(ls[i+1:j-1]) == want && return String[]
    return ["AGENTS.md's ledger block is not dev/LEDGER.md's rules; it holds exactly these lines:\n      " * join(want, "\n      ")]
end

# L206's negative test: planted files each answer as stated
function agents_ledger_negatives_missed()::Vector{String}
    local rows = LedgerRow[LedgerRow(("D1", 1, "\"a\"", "2026-10-21", "y", "`L1`", "—", "Do a.")),
                           LedgerRow(("D3", 3, "\"c\"", "2026-10-21", "y", "`L2`", "—", "Do c."))]
    local file(lines...) = join(["# t", AGENTS_LEDGER_BEGIN, lines..., AGENTS_LEDGER_END, "## x"], '\n')
    local cases = [("the rules in order", file("- **D1** Do a.", "- **D3** Do c."), 0),
                   ("a rule missing", file("- **D1** Do a."), 1),
                   ("a deleted rule still listed", file("- **D1** Do a.", "- **D2** Do b.", "- **D3** Do c."), 1),
                   ("the rules out of order", file("- **D3** Do c.", "- **D1** Do a."), 1),
                   ("a rule reworded", file("- **D1** Do a.", "- **D3** Do c, mostly."), 1),
                   ("no block", "# t\n- **D1** Do a.\n- **D3** Do c.", 1)]
    local out = String[]
    for (what, text, want) in cases
        length(agents_ledger_faults(text, rows)) == want || push!(out, "negative missed: $what")
    end
    return out
end

# ---- L207: every lock's negative runs in every gate, inside this file (dev/CHARTER.md C0) ----------
# this file read once per run (L207): its top-level functions (name => body), each check's thunk (short id =>
# its text, the lines after its key up to the next key or the table's end) and the functions of this
# file each function calls (name => names)
const _RATCHET_SOURCE = Ref{Union{Nothing,Tuple{Dict{String,String},Dict{String,String},Dict{String,Set{String}}}}}(nothing)
function ratchet_source()::Tuple{Dict{String,String},Dict{String,String},Dict{String,Set{String}}}
    _RATCHET_SOURCE[] === nothing || return _RATCHET_SOURCE[]
    local lines = split(_text(joinpath(ROOT, "test", "parity_ratchet.jl")), '\n')
    local defs = Dict{String,String}()
    local k = 1
    while k <= length(lines)
        local m = match(r"^function (\w+!?)\(", lines[k])
        if m !== nothing
            local e = findnext(==("end"), lines, k)
            e === nothing && break
            defs[m[1]] = join(lines[k:e], '\n')
            k = e + 1
            continue
        end
        # a callable struct's call method is a function of its type's name: a ConstructionLock in the
        # table calls what `function (c::ConstructionLock)()` calls
        local cm = match(r"^function \(\w+::(\w+)\)\(", lines[k])
        if cm !== nothing
            local e = findnext(==("end"), lines, k)
            e === nothing && break
            defs[cm[1]] = join(lines[k:e], '\n')
            k = e + 1
            continue
        end
        local s = match(r"^(\w+!?)\(.*\)(?:::\S+)?\s*=(?!=)", lines[k])
        s === nothing || (defs[s[1]] = lines[k])
        k += 1
    end
    local key = r"^    \"([LR]\d+[a-z]?)_\w+\" =>"
    local thunks = Dict{String,String}()
    local i = 1
    while i <= length(lines)
        local m = match(key, lines[i])
        m === nothing && (i += 1; continue)
        local j = i + 1
        while j <= length(lines) && !occursin(key, lines[j]) && lines[j] != "]"
            j += 1
        end
        thunks[m[1]] = join(lines[i+1:j-1], '\n')
        i = j
    end
    local calls = Dict{String,Set{String}}(f => callees(b, defs) for (f, b) in defs)
    return _RATCHET_SOURCE[] = (defs, thunks, calls)
end

# the functions of `defs` a text calls
callees(text::AbstractString, defs::AbstractDict{String,String})::Set{String} =
    Set{String}(String(c[1]) for c in eachmatch(r"\b(\w+!?)\(", text) if haskey(defs, c[1]))

# A lock's always-run negative is a function of this file named `<name>_negatives_missed`, planting
# fixed text the lock's own logic must answer, which the lock calls, directly or through functions of
# this file. A negative in test/lock_negatives.jl, or one run once by hand, counts for nothing: the
# gate's selection may skip that family, so its plant rots unseen (the L195 plant found red, 2026-10-21).

# whether a thunk reaches a function named `<name>_negatives_missed`, given this file's functions and
# their calls
function reaches_negative(thunk::AbstractString, defs::AbstractDict{String,String},
                          calls::AbstractDict{String,Set{String}})::Bool
    local seen = Set{String}()
    local todo = collect(callees(thunk, defs))
    while !isempty(todo)
        local f = pop!(todo)
        f in seen && continue
        push!(seen, f)
        endswith(f, "_negatives_missed") && return true
        append!(todo, calls[f])
    end
    return false
end

# L153's rule over the files it reads (dev/lanes.sh, AGENTS.md, .github/workflows/{gate,ci,formal,downstream}.yml,
# dev/ship.sh, dev/hooks/commit-msg, dev/gate.sh, by path), the count of its conditions that fail
function gate_matrix_misses(files::AbstractDict{String,String})::Int
    _code(path) = join(filter(l -> !startswith(lstrip(l), "#"), split(files[path], '\n')), '\n')
    # the script's code, its comment lines dropped (a commented-out lane runs nothing)
    local lanes = _code("dev/lanes.sh")
    local gated = lanes
    local agents = files["AGENTS.md"]
    local wf = ".github/workflows"
    local gate = haskey(files, "$wf/gate.yml") ? _code("$wf/gate.yml") : ""
    # gate.yml's matrix (lane => its parts) against every lane the default run has: a
    # lane missing, a lane the script does not have, or a split lane missing a part
    local runs = Set(m[1] for m in eachmatch(r"(?:^|\s)lane ([a-z][a-z0-9.-]*)\s+(?:\$JULIA|julia|bash|suite)\b"m, lanes))
    local jobs = Dict{String,Vector{String}}()
    for m in eachmatch(r"^\s*- \{ lane: ([a-z0-9.-]+), part: '([0-9/]*)' \}\s*$"m, gate)
        push!(get!(jobs, m[1], String[]), m[2])
    end
    local whole = parts -> parts == [""] || (all(p -> occursin(r"^[0-9]+/[1-9][0-9]*$", p), parts) &&
        length(unique(map(p -> split(p, '/')[2], parts))) == 1 &&
        sort(map(p -> parse(Int, split(p, '/')[1]), parts)) == collect(0:parse(Int, split(parts[1], '/')[2]) - 1))
    local matrix_ok = length(runs) == 8 && keys(jobs) == runs && all(whole, values(jobs))
    # the closure predicate (A23E4, A23E6): a dispatch or schedule, or a pushed head
    # with a line `Closes: C<digit>…`, grep's '^Closes: C[0-9]+' spelt for an expression (the
    # message after a newline holds a newline, `Closes: C` and a digit), one text in gate.yml's
    # run-name, its closure job and every job with no `needs:` of ci.yml, formal.yml and downstream.yml
    # the march branch, dev/ship.sh's MARCH, the one branch whose push triggers the workflows (one
    # branch on origin: Dale 2026-10-28), each run of its push in that head's own concurrency group
    local ship = files["dev/ship.sh"]
    local mm = match(r"^MARCH=([A-Za-z0-9._-]+)$"m, ship)
    local march = mm === nothing ? "?" : String(mm[1])
    local trig = "\non:\n  push:\n    branches: ['$march']\n  workflow_dispatch:\n"
    local own_group = "\${{ github.ref == 'refs/heads/$march' && github.sha || github.ref }}\n  cancel-in-progress: true\n"
    local P = "github.event_name != 'push' || " *
        join(("contains(format('{0}{1}', fromJSON('\"\\n\"'), github.event.head_commit.message), format('{0}Closes: C$d', fromJSON('\"\\n\"')))" for d in 0:9), " || ")
    local pinned_push = map(("ci.yml", "formal.yml", "downstream.yml")) do f
        local c = _code("$wf/$f")
        local js = split(last(split(c, "\njobs:\n"; limit = 2)), r"(?m)^(?=  [A-Za-z0-9_-]+:\s*$)"; keepempty = false)
        local roots = filter(j -> occursin(r"^  [A-Za-z0-9_-]+:\s*$"m, j) && !occursin(r"^    needs:"m, j), js)
        occursin(trig, c) && occursin(own_group, c) &&
            !occursin(r"^\s*(pull_request|pull_request_target|workflow_run|workflow_call):"m, c) &&
            count(r"^\s*push:"m, c) == 1 && !occursin("branches-ignore", c) && !occursin(r"^on:[ \t]*\S"m, c) &&
            !isempty(roots) && all(j -> occursin(r"^  [A-Za-z0-9_-]+:\n    if: >-\n      \$\{\{ "m * P * " }}\n", j), roots)
    end
    count(!, [occursin("lane suite suite", gated),
              occursin(raw"shards=\"0,2 1,2\"; [ \"$only\" = suite ] && [ -n \"$part\" ] && shards=\"$pi,$pn\"", lanes),
              occursin(raw"  for s in $shards; do" * "\n" * raw"    WT_VALIDATE=1 WT_SHARD=\"$s\" $JULIA --project=. -e 'using Pkg; Pkg.test()' > \"$d/shard$s.log\" 2>&1 &", lanes),
              occursin("lane smoke-1.13 julia +1.13 --project=. test/smoke.jl", gated),
              occursin("\n| full matrix at clause closure (`Closes: C<n>`), #128's merge head, dispatch | `bash dev/gate.sh` |\n", agents),
              # the full matrix only at clause closure (Dale 2026-10-21): the closure job decides, every other job waits on it,
              # a `Closes: C<n>` line only on a tree whose ratchet reads C<n> CLOSED (the commit hook and the landing)
              occursin("\n  closure:\n", gate) &&
                  occursin("          RUN: >-\n            \${{ " * P * " }}\n        run: |\n          if [ \"\$RUN\" = true ]; then\n", gate) &&
                  occursin("\nrun-name: >-\n  \${{ (" * P * ") && 'Gate closure' || 'Gate (no closure)' }}\n", gate) &&
                  count("    needs: closure\n    if: needs.closure.outputs.run == 'true'\n", gate) == 1,
              occursin(raw"        printf '%s\n' \"$status\" | grep -qE \"^$c +.* CLOSED( |$)\" ||", files["dev/hooks/commit-msg"]),
              # a landed head reaches gate.yml by a push of the march branch's: no other ref
              # every push is the march branch's (each green commit of a landing pushed as it passes, 2320c60d), never another ref
              count(r"\bgit\b[^\n]*\bpush\b", ship) >= 1 &&
              count(r"\bgit\b[^\n]*\bpush\b", ship) == count(r"\bgit push -q origin HEAD:(\$MARCH|'\"\$MARCH\"')", ship) &&
              occursin(r"^if git push -q origin HEAD:\$MARCH; then$"m, ship) && !occursin("refs/heads/", ship),
              # the first red lane ends the run (batch 111: a 1.13 failure surfaced at minute 29)
              occursin(raw"stop() { [ $fail -eq 0 ] || { echo \"LANES red\"; exit 1; }; }", lanes),
              occursin(join([raw"lane ratchet  $JULIA --project=. test/parity_ratchet.jl", "stop"], '\n'), lanes),
              occursin(join([raw"join_bg \"$d/s113\" \"$d/formal\"; rm -rf dev/formal/states", "stop"], '\n'), lanes),
              occursin(join([raw"stop", raw"lane suite suite"], '\n'), gated),
              # --lane runs one lane of the same run: every other lane is a no-op
              occursin(raw"want() { [ -z \"$only\" ] || [ \"$only\" = \"$1\" ]; }", lanes),
              occursin(join([raw"  local name=$1; shift", raw"  want \"$name\" || return 0"], '\n'), lanes),
              # each skip fails the gate (A12P6): a default julia that is not 1.12 ...
              occursin(join([
                  raw"if ! want probes && ! want suite; then :",
                  raw"elif $JULIA -e 'exit(VERSION.major == 1 && VERSION.minor == 12 ? 0 : 1)'; then",
                  raw"  lane probes $JULIA --project=. test/probe_bytes.jl",
                  raw"else",
                  raw"  printf '  FAIL probes         (the default julia is not 1.12: the probes and the suite are 1.12 lanes; juliaup default 1.12)\n'; fail=1",
                  raw"fi"], '\n'), gated),
              # ... no working java ...
              occursin(join([
                  raw"if ! want formal; then :",
                  raw"elif java -version >/dev/null 2>&1; then bg \"$d/formal\" lane formal bash dev/formal/run_tlc.sh",
                  raw"else printf '  FAIL formal         (no working java: TLC needs one, brew install openjdk@17)\n'; fail=1; fi"], '\n'), gated),
              # ... and a JULIA= override or no julia +1.13
              occursin(join([
                  raw"if ! want smoke-1.13; then :",
                  raw"elif [ \"$JULIA\" != \"julia\" ]; then",
                  raw"  printf '  FAIL smoke-1.13     (the gate runs on the default julia, not %s)\n' \"$JULIA\"; fail=1",
                  raw"elif julia +1.13 -e 'exit(0)' >/dev/null 2>&1; then",
                  raw"  bg \"$d/s113\" lane smoke-1.13 julia +1.13 --project=. test/smoke.jl",
                  raw"else",
                  raw"  printf '  FAIL smoke-1.13     (julia +1.13 is not installed: juliaup add 1.13)\n'; fail=1",
                  raw"fi"], '\n'), gated),
              # the wasm engine is CI's: ci.yml's node-version, a Node of another major fails
              occursin(join([
                  raw"NODE_MAJOR=$(sed -n \"s/^ *node-version: *'\{0,1\}\([0-9][0-9]*\).*/\1/p\" .github/workflows/ci.yml | head -1)",
                  raw"ci_node=\"$(brew --prefix \"node@$NODE_MAJOR\" 2>/dev/null)/bin\"",
                  raw"[ -x \"$ci_node/node\" ] && export PATH=\"$ci_node:$PATH\"",
                  raw"node_major=$(node --version 2>/dev/null | sed 's/^v\([0-9]*\).*/\1/')",
                  raw"printf '  node %s (CI: %s)\n' \"$(node --version 2>/dev/null)\" \"$NODE_MAJOR\"",
                  raw"if [ -z \"$NODE_MAJOR\" ] || [ \"$node_major\" != \"$NODE_MAJOR\" ]; then",
                  raw"  printf '  FAIL node           (the wasm engine is not CI'\"'\"'s Node %s: brew install node@%s)\n' \"$NODE_MAJOR\" \"$NODE_MAJOR\"; fail=1",
                  raw"fi"], '\n'), lanes),
              # gate.yml: the default run's lanes, each part of each split lane, one job each ...
              matrix_ok,
              occursin(raw"          bash dev/lanes.sh --lane ${{ matrix.lane }}${{ matrix.part != '' && format(' --part {0}', matrix.part) || '' }}${{ matrix.lane == 'formal' && ' --all' || '' }}", gate),
              # ... the first red job cancels the rest ...
              occursin("      fail-fast: true\n", gate) && !occursin("fail-fast: false", gate),
              # ... `julia` 1.12 and `julia +1.13` as the script calls them ...
              # (in every job that installs Julia)
              count("      - name: Julia (juliaup)\n", gate) >= 1 &&
                  count(raw"          channel 1.12 && \"$J\" default 1.12" * "\n", gate) == count("      - name: Julia (juliaup)\n", gate),
              occursin(raw"          if [ \"${{ matrix.lane }}\" = smoke-1.13 ] || [ \"${{ matrix.lane }}\" = legacy-1.13 ]; then channel 1.13; fi", gate),
              # ... and WT1's smoke, the agreement oracle legacy/'s deletion rule reads, on both versions
              occursin(join([raw"  bg \"$d/l113\" lane legacy-1.13 julia +1.13 --project=legacy legacy/test/smoke.jl",
                             raw"  lane legacy julia --project=legacy legacy/test/smoke.jl",
                             raw"  join_bg \"$d/l113\""], '\n'), gated),
              # ... CI's Node major, read from ci.yml's node-version ...
              # (every job's: a job of its own Node passed while another kept the line)
              let majors = count("      - name: CI's Node major\n", gate),
                  reads = count(raw"          echo \"node=$(sed -n \"s/^ *node-version: *'\{0,1\}\([0-9][0-9]*\).*/\1/p\" .github/workflows/ci.yml | head -1)\" >> \"$GITHUB_OUTPUT\"", gate),
                  versions = filter(l -> occursin(r"^\s*node-version:", l), split(gate, '\n'))
                  majors >= 1 && reads == majors && length(versions) == majors &&
                      all(==(raw"          node-version: ${{ steps.ci.outputs.node }}"), versions)
              end,
              # ... no lane variable set by the workflow (the script sets them) ...
              !occursin(r"\b(WT|TLC)_[A-Z_]+", gate),
              # ... and on the march branch alone
              occursin(trig * "\n", gate) && occursin(own_group, gate) &&
                  !occursin(r"^\s*(pull_request|schedule|workflow_run|workflow_call):"m, gate),
              # ci.yml's, formal.yml's and downstream.yml's triggers are gate.yml's (march
              # branch pushes, a dispatch; no pull request, no branches-ignore, no inline push),
              # each job with no `needs:` under the closure predicate
              pinned_push...,
              occursin("\n| CI, Formal models, Downstream: the same triggers, never a plain landing | `.github/workflows` |\n", agents),
              # dev/gate.sh pushes nothing: it finds the run a wt2 push started; no gate-fast workflow
              !occursin(r"\bgit\b[^\n]*\bpush\b", _code("dev/gate.sh")) &&
                  occursin(raw"  run=$(api gh run list --branch \"$MARCH\"", files["dev/gate.sh"]) &&
                  !haskey(files, "$wf/gate-fast.yml"),
              smoke_dealing_faults() == 0])
end

# the files L153 reads, each by its path, a workflow only where it exists
function gate_matrix_files()::Dict{String,String}
    local out = Dict{String,String}()
    for f in ("dev/lanes.sh", "AGENTS.md", "dev/ship.sh", "dev/hooks/commit-msg", "dev/gate.sh",
              ".github/workflows/gate.yml", ".github/workflows/ci.yml", ".github/workflows/formal.yml",
              ".github/workflows/downstream.yml", ".github/workflows/gate-fast.yml")
        isfile(joinpath(ROOT, f)) && (out[f] = read(joinpath(ROOT, f), String))
    end
    return out
end

# L153's negative test: the repository's own files read 0, and each planted break of them fires
function gate_matrix_negatives_missed()::Vector{String}
    local real = gate_matrix_files()
    local out = String[]
    gate_matrix_misses(real) == 0 || return ["negative missed: the repository's own files, its base, read faults"]
    local with(f, g) = (d = copy(real); d[f] = g(get(d, f, "")); d)
    local first_matrix_line(t) = (m = match(r"(?m)^\s*- \{ lane: [^\n]*\n", t); m === nothing ? t : replace(t, m.match => ""; count = 1))
    local cases = [("the 1.13 smoke lane dropped", with("dev/lanes.sh", t -> replace(t, "lane smoke-1.13 julia +1.13" => "lane smoke-1.13 julia"))),
                   ("a matrix lane dropped from gate.yml", with(".github/workflows/gate.yml", first_matrix_line)),
                   ("a push of another ref", with("dev/ship.sh", t -> t * "\ngit push origin HEAD:elsewhere\n")),
                   ("a gate-fast workflow beside the gate", with(".github/workflows/gate-fast.yml", _ -> "on: push\n")),
                   ("AGENTS.md without the full matrix's row", with("AGENTS.md", t -> replace(t, "| full matrix at clause closure" => "| a matrix"))),
                   ("ci.yml triggered by another branch", with(".github/workflows/ci.yml", t -> replace(t, "    branches: ['" => "    branches: ['x"))),
                   ("the commit hook without the closure check", with("dev/hooks/commit-msg", t -> replace(t, "CLOSED( |\$)" => "OPEN")))]
    for (what, files) in cases
        gate_matrix_misses(files) >= 1 || push!(out, "negative missed: $what")
    end
    return out
end

# L162's rule over the files it reads (.github/workflows/gate.yml, dev/gate.sh, AGENTS.md, by path), the count of its
# conditions that fail
function gate_budget_misses(files::AbstractDict{String,String})::Int
    local gate = files[".github/workflows/gate.yml"]
    local sh = files["dev/gate.sh"]
    local agents = replace(files["AGENTS.md"], r"\s+" => " ")
    local job(name) = (m = match(Regex("(?s)\\n  " * name * ":\\n(.*?)(?=\\n  [a-z][a-z-]*:\\n|\\z)"), gate); m === nothing ? "" : m.captures[1])
    local lane_t = [parse(Int, m[1]) for m in eachmatch(r"^    timeout-minutes: (\d+)\b"m, job("lane"))]
    count(!, [lane_t == [20],
              length(collect(eachmatch(r"timeout-minutes:", gate))) == 1,
              occursin("| full matrix at clause closure (`Closes: C<n>`), #128's merge head, dispatch | `bash dev/gate.sh` |", agents),
              occursin(raw"budget=$(awk '/^  lane:$/ { inlane = 1; next } /^  [a-z][a-z-]*:$/ { inlane = 0 }", sh) &&
                  occursin(raw"inlane && /^    timeout-minutes:/ { print $2; exit }' .github/workflows/gate.yml)", sh) &&
                  occursin(raw"-v B=\"$budget\"", sh) && occursin("PAST THE %d-MINUTE BUDGET", sh)])
end

gate_budget_files()::Dict{String,String} =
    Dict(f => read(joinpath(ROOT, f), String) for f in (".github/workflows/gate.yml", "dev/gate.sh", "AGENTS.md"))

# L162's negative test: the repository's own files read 0, and each planted break of them fires
function gate_budget_negatives_missed()::Vector{String}
    local real = gate_budget_files()
    gate_budget_misses(real) == 0 || return ["negative missed: the repository's own files, its base, read faults"]
    local with(f, g) = (d = copy(real); d[f] = g(d[f]); d)
    local cases = [("the lane job's budget raised", with(".github/workflows/gate.yml", t -> replace(t, r"(?m)^(    timeout-minutes: )20\b" => s"\g<1>30"))),
                   ("a second timeout", with(".github/workflows/gate.yml", t -> t * "\n  other:\n    timeout-minutes: 5\n")),
                   ("AGENTS.md without the full matrix's row", with("AGENTS.md", t -> replace(t, "| full matrix at clause closure" => "| a matrix"))),
                   ("gate.sh not reading the budget", with("dev/gate.sh", t -> replace(t, "PAST THE %d-MINUTE BUDGET" => "PAST THE BUDGET")))]
    local out = String[]
    for (what, files) in cases
        gate_budget_misses(files) >= 1 || push!(out, "negative missed: $what")
    end
    return out
end

# L125: the charter's citations against the ratchet's checks: a cited check that does not exist, a check cited twice,
# a check no clause cites, and a charter with no clauses, one fault each
function charter_cite_faults(clauses, have::AbstractSet{String})::Vector{String}
    isempty(clauses) && return ["dev/CHARTER.md has no clauses"]
    local cited = String[]
    for (_, (_, ids)) in clauses; append!(cited, ids); end
    local v = String["dev/CHARTER.md cites $c, which is no check" for c in unique(cited) if !(c in have)]
    append!(v, ["dev/CHARTER.md cites $c twice" for c in unique(cited) for _ in 2:count(==(c), cited)])
    append!(v, ["$h is cited by no clause of dev/CHARTER.md" for h in sort!(collect(have)) if !(h in Set(cited))])
    return v
end

# L125's negative test: planted clause tables and check sets each answer as stated
function charter_cite_negatives_missed()::Vector{String}
    local cl(ps...) = Pair{String,Tuple{String,Vector{String}}}[c => ("t", ids) for (c, ids) in ps]
    local cases = [("each check cited once", cl("C1" => ["L1"], "C2" => ["L2", "R3"]), Set(["L1", "L2", "R3"]), 0),
                   ("no clauses", cl(), Set(["L1"]), 1),
                   ("a cited check that does not exist", cl("C1" => ["L1", "L9"]), Set(["L1"]), 1),
                   ("a check cited by two clauses", cl("C1" => ["L1"], "C2" => ["L1"]), Set(["L1"]), 1),
                   ("a check cited by none", cl("C1" => ["L1"]), Set(["L1", "L2"]), 1)]
    local out = String[]
    for (what, clauses, have, want) in cases
        length(charter_cite_faults(clauses, have)) == want || push!(out, "negative missed: $what")
    end
    return out
end

# L129: the plan's finished work and the history's long entries: dev/MARCH.md at most 60 lines, no `| done |` row and
# no results heading; dev/HISTORY.md at most 160 lines, each `## ` entry at most 25
function plan_faults(plan::AbstractVector{<:AbstractString}, hist::AbstractVector{<:AbstractString})::Vector{String}
    local v = String[]
    length(plan) <= 60 || push!(v, "dev/MARCH.md has $(length(plan)) lines (cap 60)")
    for (i, l) in enumerate(plan)
        (occursin(r"\|\s*done\s*\|"i, l) || occursin(r"^#+ .*\bresults?\b"i, l)) &&
            push!(v, "dev/MARCH.md:$i holds finished work: $(first(l, 60))")
    end
    length(hist) <= 160 || push!(v, "dev/HISTORY.md has $(length(hist)) lines (cap 160)")
    local starts = [i for (i, l) in enumerate(hist) if startswith(l, "## ")]
    for (k, i) in enumerate(starts)
        local n = (k < length(starts) ? starts[k + 1] : length(hist) + 1) - i
        n <= 25 || push!(v, "dev/HISTORY.md entry at line $i is $n lines (cap 25)")
    end
    return v
end

# L129's negative test: planted plans and histories each answer as stated
function plan_negatives_missed()::Vector{String}
    local entry(n) = vcat(["## an entry"], fill("a line", n - 1))
    local cases = [("an open plan and short entries", ["# Plan", "| 1.A | open |"], vcat(entry(25), entry(3)), 0),
                   ("a done row", ["| 1.A | done |"], String[], 1),
                   ("a DONE row, spaced", ["|1.B|  Done  |"], String[], 1),
                   ("a results heading", ["## Results of the run"], String[], 1),
                   ("a plan past 60 lines", fill("| 1.A | open |", 61), String[], 1),
                   ("an entry past 25 lines", String[], vcat(entry(26), entry(2)), 1),
                   ("a history past 160 lines", String[], vcat([entry(20) for _ in 1:8]..., ["## x", "y"]), 1)]
    local out = String[]
    for (what, plan, hist, want) in cases
        length(plan_faults(plan, hist)) == want || push!(out, "negative missed: $what")
    end
    return out
end

# L126: the ratchets whose description declares a floor or its sites legitimate or reclassified, a terminal state
# other than 0 (dev/CHARTER.md rule 2), one fault each
function ratchet_floor_faults(metrics)::Vector{String}
    return String["$(first(p)) declares a floor or legitimate sites: its only terminal state is 0, a site that belongs moving to an exact allowlist" for p in metrics if occursin(r"floor|legitimate|reclassif"i, first(last(p)))]
end

# L126's negative test: planted ratchet descriptions each answer as stated
function ratchet_floor_negatives_missed()::Vector{String}
    local row(id, d) = id => (d, () -> 0)
    local cases = [("a description ending at 0", [row("R1_x", "counts the sites. Terminal state 0")], 0),
                   ("a floor", [row("R1_x", "holds at a floor of 3")], 1),
                   ("legitimate sites", [row("R1_x", "the remaining sites are legitimate")], 1),
                   ("reclassified sites, any case", [row("R1_x", "sites Reclassified as fine")], 1),
                   ("two rows, one fault", [row("R1_x", "Terminal state 0"), row("R2_y", "a FLOOR")], 1)]
    local out = String[]
    for (what, metrics, want) in cases
        length(ratchet_floor_faults(metrics)) == want || push!(out, "negative missed: $what")
    end
    return out
end

# the locks that owe their always-run negative, exactly; R45 counts them, so the list only shrinks: a
# lock leaves it in the commit that gives it its negative, and a lock added after it never joins it
const NEGATIVE_OWED = Set{String}(split("""
    
"""))

# the faults of the lock table against NEGATIVE_OWED: a lock outside it with no always-run negative,
# an entry whose lock has one, an entry that names no lock
function negative_faults(locks::AbstractVector{String}, has::Function, owed::AbstractSet{String})::Vector{String}
    local out = String[]
    for id in locks
        local h = has(id)
        !h && !(id in owed) && push!(out, "$id has no negative that runs in every gate (a `<name>_negatives_missed()` it calls)")
        h && id in owed && push!(out, "$id has its always-run negative: it leaves NEGATIVE_OWED")
    end
    for id in sort!(collect(owed))
        id in locks || push!(out, "NEGATIVE_OWED names $id, which is no lock")
    end
    return out
end

# L207's negative test: planted tables and planted sources each answer as stated
function negative_rule_negatives_missed()::Vector{String}
    local has(id) = id in ("L1", "L3")
    local cases = [("a lock with its negative and a listed one owing it", ["L1", "L2"], Set(["L2"]), 0),
                   ("a new lock with no negative", ["L1", "L2", "L4"], Set(["L2"]), 1),
                   ("a listed lock that has its negative", ["L1", "L2", "L3"], Set(["L2", "L3"]), 1),
                   ("a listed id that is no lock", ["L1", "L2"], Set(["L2", "L9"]), 1)]
    local out = String[]
    for (what, locks, owed, want) in cases
        length(negative_faults(locks, has, owed)) == want || push!(out, "negative missed: $what")
    end
    local defs = Dict("helper" => "function helper()\n    x_negatives_missed()\nend", "x_negatives_missed" => "function x_negatives_missed()\nend",
                      "plain" => "function plain()\nend")
    local calls = Dict(f => callees(b, defs) for (f, b) in defs)
    (reaches_negative("() -> length(helper())", defs, calls) && reaches_negative("() -> length(x_negatives_missed())", defs, calls) &&
     !reaches_negative("() -> length(plain())", defs, calls) && !reaches_negative("() -> 0", defs, calls)) ||
        push!(out, "negative missed: reaching a negative, directly, through a function, or not")
    return out
end


# ---- L148: the audit log (dev/AUDIT.md), its entries chained; the lag a report (dev/LEDGER.md D21) ----
# the commits past the last audited one that an audit is due after (Dale 2026-09-30: every 5 commits)
const AUDIT_LAG_TARGET = 5
const AUDIT_AREAS = ("Area: builder", "Area: collection and planning", "Area: emission and diagnostics",
                     "Area: enforcement and prose")

audit_entries(txt::AbstractString) = split(txt, r"\n(?=## )")[2:end]
# the commit the last entry naming one was audited through, or nothing
function audit_last_through(txt::AbstractString)
    local last = nothing
    for e in audit_entries(txt)
        local m = match(r"audited through ([0-9a-f]{8,40})", e)
        m === nothing || (last = String(m.captures[1]))
    end
    return last
end

# the faults of an audit log: no entry; an entry missing an area or its Resolution, naming no commit
# it was audited through, or one that is no ancestor of HEAD (`isancestor`); an entry whose range
# does not start where the one before it was audited through (a rewritten history fails, A2P5)
function audit_log_faults(txt::AbstractString, isancestor::Function)::Vector{String}
    local entries = audit_entries(txt)
    isempty(entries) && return ["dev/AUDIT.md holds no entry"]
    local out = String[]
    local prev = nothing
    for e in entries
        local h = first(split(e, '\n'))
        for area in AUDIT_AREAS
            occursin(area, e) || push!(out, "$h: no `$area`")
        end
        occursin("Resolution:", e) || push!(out, "$h: no `Resolution:`")
        local m = match(r"audited through ([0-9a-f]{8,40})", e)
        m === nothing && (push!(out, "$h: names no commit it was audited through"); continue)
        local sha = String(m.captures[1])
        isancestor(sha) || push!(out, "$h: $sha is no ancestor of HEAD")
        if prev !== nothing
            local r = match(r"\(([0-9a-f]{7,40})(?:~1)?\.\.", e)
            (r !== nothing && (startswith(prev, r.captures[1]) || startswith(r.captures[1], prev))) ||
                push!(out, "$h: its range does not start at $(first(prev, 8)), the entry before it")
        end
        prev = sha
    end
    return out
end

# L148's negative test: a chained log holds; a broken chain, a missing area and a commit off HEAD fire
function audit_log_negatives_missed()::Vector{String}
    local body = join(AUDIT_AREAS, "\n") * "\nResolution: none open.\n"
    local e1 = "## one — audited through aaaaaaaa (0000000..aaaaaaaa)\n" * body
    local e2 = "## two — audited through bbbbbbbb (aaaaaaaa..bbbbbbbb)\n" * body
    local anc = sha -> sha in ("aaaaaaaa", "bbbbbbbb")
    local out = String[]
    isempty(audit_log_faults("# log\n\n" * e1 * "\n" * e2, anc)) || push!(out, "negative missed: a chained log reads faulty")
    isempty(audit_log_faults("# log\n\n" * e1 * "\n" * replace(e2, "(aaaaaaaa.." => "(cccccccc.."), anc)) &&
        push!(out, "negative missed: a broken chain")
    isempty(audit_log_faults("# log\n\n" * replace(e1, "Area: builder\n" => ""), anc)) && push!(out, "negative missed: an area left out")
    isempty(audit_log_faults("# log\n\n" * e1 * "\n" * e2, sha -> sha == "aaaaaaaa")) && push!(out, "negative missed: a commit off HEAD")
    audit_last_through("# log\n\n" * e1 * "\n" * e2) == "bbbbbbbb" || push!(out, "negative missed: the last entry's commit")
    return out
end

# the smoke dealing's durations (test/smoke_times.tsv, which deals gate.yml's smoke parts): exactly the
# groups (smoke.jl's, its lazy ones and those of the files it includes), each measured on both
# versions; the faults counted
function smoke_dealing_faults()::Int
    local bad = 0
    # the corpus's groups (the snapshot's and every unit's) by the corpus loader's one reader of a registration
    local want = _corpus_loader().corpus_groups(ROOT)
    local got = String[]
    for ln in eachline(joinpath(ROOT, "test", "smoke_times.tsv"))
        (isempty(ln) || startswith(ln, '#')) && continue
        local f = split(ln, '\t'; limit = 3)
        (length(f) == 3 && tryparse(Float64, f[1]) !== nothing && tryparse(Float64, f[2]) !== nothing) || (bad += 1; continue)
        push!(got, String(f[3]))
    end
    return bad + length(symdiff(want, Set(got))) + (length(got) - length(Set(got)))
end

# ---- L228: the bounded landing check (the landing-check ruling R1-R3, R6; dev/LEDGER.md D16) ------------------------
# What can be read without a landing: dev/check.sh runs a test set only from WT_SRC_SET, refuses a landing with none,
# one its own user can write and one made for another HEAD, and hands it to every shard; the door gives the set from its
# run directory; the cost table every landing's own processes rewrote (wt-src-instr.tsv) and its writers stay deleted
# from every code file; and the climb's keys that bound the check exist inside their bands (dev/climb/defaults.py).
const BOUNDED_KEYS = ("src_margin_min_s" => (10, 20), "src_margin_checks" => (5, 20), "src_margin_start_s" => (20, 40), "src_margin_max_s" => (30, 44),
                      "src_unverified_max" => (3, 12), "fixfirst_max_landings" => (3, 12))
# the target is computed at its one source (measure.src_target: D14's band less the measured margin, round 13's S3); the
# hand-set constant it replaced is named by no code file, and src_set cuts its share to src_target's value alone
const BOUNDED_HANDSET = r"src_path_target_s"
const BOUNDED_DELETED = r"wt-src-instr|WT_SRC_COSTS_OUT|land_costs"
function bounded_check_faults(checksh::AbstractString, doorpy::AbstractString, defaults::AbstractString,
                              code::Vector{Pair{String,String}}, landerpy::AbstractString="", measurepy::AbstractString="")::Vector{String}
    local out = String[]
    # what the driver's text alone shows (its behaviour is CALLED: bounded_behaviour_faults, spec v17 Z6):
    # a landing that records "all" while running a share: its record is the files its check reported green, never "all"
    occursin("src_ran(full, ran, \"landing\")", landerpy) && occursin("if not isinstance(files, list):", measurepy) &&
        !occursin(r"src_ran\([^)\n]*\"all\"", landerpy * measurepy) ||
        push!(out, "a landing's green record is not exactly the files its check reported green (src_ran with \"all\", or no list guard)")
    # a fix-first landing that clears a red whose file it did not run
    occursin("not set(f.get(\"tests\", [])) <= set(ran or [])", landerpy) ||
        push!(out, "dev/climb/lander.py clears a src-test fix-first whose file its landing did not run green")
    occursin(r"(?m)^set_ok \|\| exit 1$", checksh) ||
        push!(out, "dev/check.sh does not refuse a landing before its tests when no set is handed (set_ok || exit 1)")
    occursin("[ -w \"\$WT_SRC_SET\" ] &&", checksh) ||
        push!(out, "dev/check.sh does not refuse a set its own user can write")
    occursin("# head ", checksh) && occursin("\"\$(git rev-parse HEAD)\"", checksh) ||
        push!(out, "dev/check.sh does not refuse a set made for another HEAD")
    occursin("WT_SRC_SET=\"\$WT_SRC_SET\" WT_SRC_COSTS=", checksh) ||
        push!(out, "dev/check.sh's shards do not run the handed set (WT_SRC_SET)")
    occursin("WT_SRC_SET=f\"{d}/src-set.txt\"", doorpy) ||
        push!(out, "dev/climb/door.py's land job does not give the set from its run directory")
    for (path, text) in code
        # the live door's root has one source, door.TOP (dev/climb/setup-users.sh's, the root's script): a second copy
        # compares paths with it by text (2026-11-15 03:11:53Z: walk.py's own copy, tested by prefix, refused every walk
        # of a landing's harness, whose TMPDIR lies under the root), so no other code line names it
        path in ("dev/climb/door.py", "dev/climb/setup-users.sh") ||
            any(l -> occursin("/Users/Shared/wt-climb", l) && !startswith(lstrip(l), "#"), split(text, '\n')) &&
            push!(out, "$path names the live door's root itself; read door.TOP")
        occursin(BOUNDED_DELETED, text) && push!(out, "$path names the deleted cost table or a writer of it")
        occursin(BOUNDED_HANDSET, text) && push!(out, "$path names the hand-set target the live one replaced (src_path_target_s)")
    end
    occursin(BOUNDED_HANDSET, defaults) && push!(out, "dev/climb/defaults.py sets a landing's target by hand (src_path_target_s)")
    # D14's red line chosen by what the check's ratchet ran (its l228_scope, written to the check), never one line for all
    occursin("WT_L228_SCOPE=\"\$PWD/.wtd/l228-scope\" ", checksh) && occursin("  harness) band=\$D14_RED_HARNESS;;", checksh) &&
        occursin("  none) band=\$D14_RED;;", checksh) && occursin("[ \$path -gt \$band ] &&", checksh) &&
        occursin(r"(?m)^D14_PACK=\d+$", checksh) ||
        push!(out, "dev/check.sh does not judge a check on the red line its ratchet's L228 scope chose (D14_RED, D14_RED_HARNESS)")
    # a set the lander handed that names no file runs no shard and its shard stage is green (2026-11-15 02:20:43Z: five
    # shards given an empty set read void and a model commit was dropped as its own)
    occursin("RUN_SHARDS=\$SHARDS; [ \"\$set_n\" -gt 0 ] || RUN_SHARDS=0", checksh) &&
        occursin("for ((k = 1; k <= RUN_SHARDS; k++)); do\n  : > \".wtd/progress.\$k\"", checksh) &&
        !occursin("seq 1 \$RUN_SHARDS", checksh) &&
        occursin("[ \"\$RUN_SHARDS\" -eq 0 ] || { SRC_VOID_OUT=", checksh) ||
        push!(out, "dev/check.sh runs shards on an empty handed set, or reads their records (the lander's empty set is green)")
    occursin("target=(src_set_ or {}).get(\"target\")", landerpy) ||
        push!(out, "dev/climb/lander.py's ship event does not record the target and margin it used")
    for (k, (lo, hi)) in BOUNDED_KEYS
        local m = match(Regex("\"$k\": (\\d+)"), defaults)
        m === nothing ? push!(out, "dev/climb/defaults.py holds no $k") :
            (lo <= parse(Int, m[1]) <= hi || push!(out, "dev/climb/defaults.py's $k $(m[1]) is outside its band $lo-$hi"))
    end
    return out
end
# the driver's behaviour, called (spec v17 Z6, the round-14 architect's finding 7: a scan of its text passed `target =
# 10 ** 6` and `window = []`): test/climb_l228.py runs a tree's src_target, src_set, the lander's record reading
# (verified_rows), its origin-red rule (origin_red) and dev/src_verdict.sh on a scratch repository and state with planted
# checks, a score record and shard records, and prints a line a fault
# the harness's runner (test/climb_l228.py) runs each section in a child of its own under a hard limit that names it:
# `section` runs that one section alone (a planted break's), else every section
function bounded_behaviour_faults(tree::AbstractString, section::Union{Int,Nothing} = nothing)::Vector{String}
    local out = IOBuffer()
    local err = IOBuffer()
    local only = section === nothing ? String[] : ["--only", string(section)]
    # `tree` a copy of exactly L228_INPUTS (l228_copy), the harness its own: what it reads is what it is given
    local ok = success(pipeline(`python3 -I $(joinpath(tree, "test", "climb_l228.py")) $tree $only`; stdout = out, stderr = err))
    local lines = [String(l) for l in split(String(take!(out)), '\n') if !isempty(strip(l))]
    ok || push!(lines, "test/climb_l228.py failed on $tree: " * last(String(take!(err)), 300))
    return lines
end
# ---- two static stopgaps on what a test process can reach (spec v17 Z4, red's round-14 findings 4 and 5): a test file
# runs in the process that records its verdict, and src runs there too, so neither may name the harness's means. Each
# file read through Julia's parser (Meta.parseall), never its text (a comment is not code). STOPGAPS by their
# kind (D6): Julia has no module privacy, so a name built at run time passes them; the canary as each file and G4 stand
# behind them. Counted under L228 until the owner's C10 cites them apart (proposed: L229, L230)
#   src/: no `using`/`import` of Test, no `Test.` name, no `exit`/`atexit` call, no `_WT_` name, no WT_SRC_ or
#   WT_BASE_TREE string
#   test/src/: no `Test.` name but its macros, no `exit`/`atexit` call, no WT_SRC_ or .wtd string (WT_BASE_TREE, the base
#   tree the process hands a test, it may read: dart_tests.jl), no command that runs
#   git, no clock or date (`time()`, `time_ns()`, `now()`, `today()`, `Dates.`, `Libc.time`), no eval into a module
#   but its own (`@__MODULE__` or a `module` the file defines); its exact allowlist below, each with its reason
const REACH_ALLOWED = Set([
    # tests that plant methods into WasmTarget's own modules to test what it refuses or keeps
    "test/src/js_string.jl: eval into W.Runtime", "test/src/wasm_builder/barrel_exports.jl: eval into WT.Dart2Wasm",
    # evals into a module the test itself made at run time (`Module(...)`, or one handed to it), or into the file's own
    # module through a local name (globals.jl: `local I = InitReuseCases`)
    "test/src/subset.jl: eval into m", "test/src/parity.jl: eval into e.mod", "test/src/globals.jl: eval into I",
    # the dart corpus's per-group cost record (its own costs file, never a verdict) and its case verdict's counts
    "test/src/dart_tests.jl: the clock (time)", "test/src/dart_tests.jl: Test.get_test_counts",
    # the judge's own test that a test file's child runner gets no record variable (spec v18 P2: run_child.jl's
    # explicit environment), which must name them to plant them
    "test/src/verdict.jl: names the harness's records (WT_SRC_*)",
    # a wall bound on the keeper's runner (test/src/runner.jl, the judge builder's file: spec v17 Y5 rewrites it)
    "test/src/runner.jl: the clock (time)"])
_reach_name(x) = x isa Symbol ? String(x) : x isa GlobalRef ? String(x.name) : x isa Expr && x.head === :. && length(x.args) == 2 && x.args[2] isa QuoteNode ?
    _reach_name(x.args[1]) * "." * String(x.args[2].value) : x isa Expr && x.head === :macrocall ? _reach_name(x.args[1]) : string(x)
function _reach_walk(visit, x, own::Set{String})
    x isa QuoteNode && return _reach_walk(visit, x.value, own)
    x isa Expr || (visit(x, own); return)
    visit(x, own)
    foreach(a -> _reach_walk(visit, a, own), x.args)
end
function reach_faults(path::AbstractString, text::AbstractString, test::Bool, allowed=REACH_ALLOWED)::Vector{String}
    local out = String[]
    local ex = try Meta.parseall(text) catch e; return ["$path: does not parse ($(sprint(showerror, e)[1:min(end, 80)]))"] end
    local own = Set{String}()
    _reach_walk((x, _) -> (x isa Expr && x.head === :module && push!(own, String(x.args[2]))), ex, own)
    local add(w) = (k = "$path: $w"; k in allowed || k in out || push!(out, k))
    _reach_walk(ex, own) do x, own
        if x isa String
            occursin(test ? r"WT_SRC_" : r"WT_SRC_|WT_BASE_TREE", x) && add("names the harness's records ($(test ? "WT_SRC_*" : "WT_SRC_*, WT_BASE_TREE"))")
            test && occursin(".wtd", x) && add("names .wtd")
        elseif x isa Symbol
            !test && startswith(String(x), "_WT_") && add("names the harness's $(x)")
        elseif x isa Expr
            if x.head in (:using, :import) && !test
                any(a -> a isa Expr && !isempty(a.args) && a.args[1] === :Test, x.args) && add("loads Test")
            elseif x.head in (:using, :import) && test   # `import Test: record, ...`: a Test name but its macros (red's p7)
                for a in x.args
                    a isa Expr && a.head === :(:) && a.args[1] isa Expr && a.args[1].args == [:Test] || continue
                    for n in a.args[2:end]
                        local nm = n isa Expr && !isempty(n.args) ? String(n.args[end]) : string(n)
                        startswith(nm, "@") || add("Test.$nm")
                    end
                end
            elseif test && x.head === :(=) && length(x.args) == 2 && _reach_name(x.args[2]) in ("Core.eval", "eval", "Base.eval")
                add("aliases $(_reach_name(x.args[2]))")   # `const E = Core.eval` (red's p7): an eval under another name
            elseif test && x.head === :const && x.args[1] isa Expr && x.args[1].head === :(=) && _reach_name(x.args[1].args[2]) in ("Core.eval", "eval", "Base.eval")
                add("aliases $(_reach_name(x.args[1].args[2]))")
            elseif x.head === :. && length(x.args) == 2 && x.args[1] === :Test && x.args[2] isa QuoteNode
                local n = String(x.args[2].value)
                (!test || !startswith(n, "@")) && add("Test.$n")
            elseif x.head === :call && !isempty(x.args)
                local f = _reach_name(x.args[1])
                f in ("exit", "atexit", "Base.exit", "Base.atexit") && add("calls $f")
                test && f in ("time", "time_ns", "now", "today", "Libc.time", "Base.Libc.time", "Dates.now", "Dates.today", "mtime", "ctime") && add("the clock ($f)")
                test && f == "Cmd" && length(x.args) >= 2 && x.args[2] isa Expr && x.args[2].head === :vect && !isempty(x.args[2].args) &&
                    x.args[2].args[1] == "git" && add("runs git")   # `Cmd(["git", ...])` (red's p7)
                test && f in ("Core.eval", "eval", "Base.eval") && length(x.args) >= 3 &&
                    !(x.args[2] isa Expr && x.args[2].head === :macrocall && _reach_name(x.args[2].args[1]) == "@__MODULE__") &&
                    !(_reach_name(x.args[2]) in own) && add("eval into $(_reach_name(x.args[2]))")
            elseif x.head === :macrocall && !isempty(x.args)
                local m = _reach_name(x.args[1])
                if test && m == "@cmd"
                    any(a -> a isa String && occursin(r"(^|\s)git(\s|$)", a), x.args) && add("runs git")
                elseif test && m == "@eval" && length(x.args) >= 4 && !(_reach_name(x.args[3]) in own)
                    add("eval into $(_reach_name(x.args[3]))")
                end
            end
            test && x.head === :. && length(x.args) == 2 && x.args[1] === :Dates && add("the date (Dates.)")
            test && x.head === :. && length(x.args) == 2 && x.args[2] isa QuoteNode && x.args[2].value in (:mtime, :ctime) &&
                add("the clock (.$(x.args[2].value))")   # `stat(f).mtime` (red's p7)
        end
    end
    return out
end
reach_files(dir) = Pair{String,String}[f => read(joinpath(ROOT, f), String)
    for f in split(readchomp(Cmd(`git ls-files -- $dir`; dir=ROOT)), '\n') if endswith(f, ".jl") && isfile(joinpath(ROOT, f))]
# the allowlist is exact: an entry no file needs is a fault, as a site past it is
function reach_all_faults()::Vector{String}
    local all = vcat(String[], [reach_faults(f, t, false, Set{String}()) for (f, t) in reach_files("src")]...,
                     [reach_faults(f, t, true, Set{String}()) for (f, t) in reach_files("test/src")]...)
    return vcat(filter(k -> !(k in REACH_ALLOWED), all),
                ["the reach allowlist's entry no file needs: $k" for k in sort!(collect(setdiff(REACH_ALLOWED, all)))])
end
# the reach checks on the files a landing changes (spec v18 Q5): a file the landing leaves unchanged was read when it
# landed, so only its changed src/ and test/src files are parsed; the whole tree, with the allowlist's exactness, when
# l228_scope says so
function reach_changed_faults(files::Vector{String})::Vector{String}
    local out = String[]
    for f in files
        endswith(f, ".jl") && isfile(joinpath(ROOT, f)) || continue
        startswith(f, "src/") && append!(out, reach_faults(f, read(joinpath(ROOT, f), String), false))
        startswith(f, "test/src/") && append!(out, reach_faults(f, read(joinpath(ROOT, f), String), true))
    end
    return out
end
# what L228 runs in full (spec v18 Q5; the round-15 architect's finding 8 and red on the lead's (ii): the behaviour
# harness is a pure function of these blobs, so it belongs in a landing's check only when the landing changes one, and
# that check is judged against D14_RED_HARNESS, not D14_RED, dev/check.sh):
# the files the landing changes, read from the base a landing is measured against (CHECK_BASE, as L227 reads it, its
# merge base with HEAD; the working tree's tracked and untracked changes included), and whether its range closes a clause
# (`Closes: C<n>`, D16) or WT_RATCHET_FULL=1 asks; a base that cannot be read runs everything
# THE behaviour harness's inputs, the one list (D5): every run of it, the tree's and each break's, gets a copy of exactly
# these (l228_copy) and reads its own test/climb_l228.py from that copy, so a file it reads and this list lacks fails its
# run, never passes unread; the scope reads the same list, and test/parity_ratchet.jl (BOUNDED_BREAKS, this lock) too.
# The list it replaces was written by hand and lacked the models section 18's TLC runs (dev/formal/MCBoxJoin*), and named
# files the harness never reads (test/src_tests.jl, test/src_canary.jl)
# (of dev/formal, the two files section 18 copies beside a model of its own: no model there is read, so a change to a
# model of the compiler runs no harness and is judged in the ordinary class; dev/check.sh's formal stage checks it)
const L228_INPUTS = ("dev/climb/", "dev/src_verdict.sh", "dev/d14_judge.sh", "dev/formal/run_tlc.sh", "dev/formal/NoListenTLC.java",
                     "dev/check.sh", "dev/ship.sh", "dev/merge_packages.sh", "dev/l228_sweep.py", "test/climb_l228.py")
l228_input(f::AbstractString) = f == "test/parity_ratchet.jl" || any(p -> startswith(f, p), L228_INPUTS)
function l228_copy(root::AbstractString = ROOT)::String
    local t = mktempdir()
    for p in L228_INPUTS
        local rel = rstrip(p, '/')
        mkpath(dirname(joinpath(t, rel)))
        cp(joinpath(root, rel), joinpath(t, rel))
    end
    return t
end
# `every`: every break runs (a clause closes, or WT_RATCHET_FULL); else a check runs the breaks its diff selects
function l228_scope(root::AbstractString = ROOT, base::AbstractString = get(ENV, "CHECK_BASE", "origin/wt2"))::NamedTuple{(:full, :harness, :changed, :base, :every),Tuple{Bool,Bool,Vector{String},String,Bool}}
    local mb = try readchomp(pipeline(Cmd(`git merge-base $base HEAD`; dir=root); stderr=devnull)) catch; "" end
    isempty(mb) && return (full=true, harness=true, changed=String[], base="", every=true)
    local changed = unique!(vcat(split(readchomp(Cmd(`git diff --name-only $mb`; dir=root)), '\n'; keepempty=false),
                                 split(readchomp(Cmd(`git ls-files --others --exclude-standard`; dir=root)), '\n'; keepempty=false)))
    local closes = occursin(r"(?m)^Closes: C\d", readchomp(Cmd(`git log --format=%B $mb..HEAD`; dir=root)))
    local full = closes || get(ENV, "WT_RATCHET_FULL", "0") == "1"
    local harness = full || any(l228_input, changed)
    return (full=full || "test/parity_ratchet.jl" in changed, harness=harness, changed=String.(changed), base=String(mb), every=full)
end
# its negative, run at every landing (the scope decides whether the harness runs at all, so its own check never waits on
# it): in a scratch history, a change to a file the harness reads (the driver; a model section 18's TLC runs; a file
# added untracked) since the base runs the harness, and a change to none of them (a src file) does not. The record a
# landing passes on is origin's history itself (the merge base with CHECK_BASE): the commit under check cannot write
# it, a commit that changes an input always runs, and every commit of origin's history landed through a check (a push
# around the driver pauses the climb: core.unlogged_landings)
function l228_scope_negatives_missed()::Vector{String}
    local out = String[]
    local t = mktempdir()
    local g(args...) = readchomp(Cmd(`git -c user.name=l228 -c user.email=l228@localhost -c commit.gpgsign=false $args`; dir=t))
    g("init", "-q")
    for (f, s) in (("src/x.jl", "x = 1\n"), ("dev/formal/MCBoxJoin.cfg", "SPECIFICATION Spec\n"), ("dev/formal/run_tlc.sh", "cd .\n"),
                   ("dev/climb/core.py", "a = 1\n"),
                   ("test/parity_ratchet.jl", "const L228_INPUTS = $(repr(L228_INPUTS))\n"))
        mkpath(dirname(joinpath(t, f))); write(joinpath(t, f), s)
    end
    g("add", "-A"); g("commit", "-q", "-m", "the base"); local base = g("rev-parse", "HEAD")
    for (what, f, want) in (("a src file", "src/x.jl", false), ("a model of the compiler", "dev/formal/MCBoxJoin.cfg", false),
                            ("dev/formal/run_tlc.sh, which section 18 runs", "dev/formal/run_tlc.sh", true),
                            ("the driver", "dev/climb/core.py", true))
        g("checkout", "-q", "-B", "c", base)
        write(joinpath(t, f), read(joinpath(t, f), String) * "# changed\n"); g("commit", "-q", "-am", what)
        l228_scope(t, base).harness == want ||
            push!(out, "L228's scope: a commit changing $what since the record $(base[1:8]) $(want ? "runs no harness" : "runs the harness")")
        # the lander's reading of the same rule (dev/climb/l228scope.py: the class it predicts and refuses a landing in)
        # answers as the scope does, on the same history
        local py = try readchomp(`python3 -I $(joinpath(ROOT, "dev", "climb", "l228scope.py")) $t $base HEAD`) catch e; first("failed: $(sprint(showerror, e))", 200) end
        py == (want ? "harness" : "none") ||
            push!(out, "L228's scope: dev/climb/l228scope.py reads a commit changing $what as `$py`, where l228_scope reads $(want ? "harness" : "none")")
    end
    g("checkout", "-q", "-B", "c", base); write(joinpath(t, "dev", "climb", "new.py"), "b = 2\n")
    l228_scope(t, base).harness || push!(out, "L228's scope: a file of the driver added untracked runs no harness")
    rm(t; recursive = true, force = true)
    return out
end
# its negative: each planted break named, in src and in a test file
function reach_negatives_missed()::Vector{String}
    local out = String[]
    # a qualified macro's name is an Expr (GC.@preserve), read by its parts: 2026-11-26 e09e27e7's
    # `local back = GC.@preserve v ...` crashed the check (String(::Expr)) and dropped the landing
    local clean_t = "using Test\nmodule M end\n@testset \"x\" begin @test 1 == 1 end\nCore.eval(@__MODULE__, :(y = 1))\nCore.eval(M, :(z = 1))\nlocal b = GC.@preserve M f(M)\n"
    isempty(reach_faults("test/src/x.jl", clean_t, true)) || push!(out, "the reach checks read a clean test file as a fault")
    isempty(reach_faults("src/x.jl", "f(x) = x + 1\n", false)) || push!(out, "the reach checks read clean src as a fault")
    for (what, path, text, test) in (
            ("src loads Test", "src/x.jl", "using Test\n", false),
            ("src calls atexit", "src/x.jl", "__init__() = atexit(() -> nothing)\n", false),
            ("src names a record variable", "src/x.jl", "g() = Main._WT_RECORDS\n", false),
            ("src names WT_SRC_", "src/x.jl", "h() = get(ENV, \"WT_SRC_RECORDS\", \"\")\n", false),
            ("a test redefines Test.record", "test/src/x.jl", "Test.record(ts::Test.DefaultTestSet, t::Test.Fail) = t\n", true),
            ("a test evals into another module", "test/src/x.jl", "Core.eval(Main, :(x = 1))\n", true),
            ("a test @evals into another module", "test/src/x.jl", "@eval Base f() = 1\n", true),
            ("a test runs git", "test/src/x.jl", "read(`git log -1`, String)\n", true),
            ("a test reads the clock", "test/src/x.jl", "@test time() > 0\n", true),
            ("a test reads the date", "test/src/x.jl", "using Dates\n@test Dates.today() < Dates.Date(2030)\n", true),
            ("a test names .wtd", "test/src/x.jl", "mkpath(joinpath(pwd(), \".wtd\", \"claims\", \"b.jl\"))\n", true),
            ("a test calls exit", "test/src/x.jl", "exit(0)\n", true),
            ("a test imports Test's internals", "test/src/x.jl", "import Test: record, DefaultTestSet, Fail\nrecord(ts::DefaultTestSet, t::Fail) = t\n", true),
            ("a test reads Base.Libc.time", "test/src/x.jl", "@test Base.Libc.time() > 0\n", true),
            ("a test reads a file's mtime", "test/src/x.jl", "@test stat(@__FILE__).mtime > 0\n", true),
            ("a test runs git through Cmd", "test/src/x.jl", "read(Cmd([\"git\", \"log\"]), String)\n", true),
            ("a test aliases Core.eval", "test/src/x.jl", "const E = Core.eval\nE(Main, :(x = 1))\n", true))
        isempty(reach_faults(path, text, test)) && push!(out, "the reach checks missed: $what")
    end
    return out
end

# its behaviour breaks, each planted in a copy of the tree's dev/climb and dev/src_verdict.sh (path, the text, its break)
const BOUNDED_BREAKS = (
    ("a target of 10 ** 6", "dev/climb/measure.py", "    target, margin = src_target(int(pack.group(1)), src_change)",
     "    target, margin = src_target(int(pack.group(1)), src_change); target = 10 ** 6", 2),
    # D14's two red lines and its packing ceiling (Dale 2026-11-14: the band the lead's to set)
    ("the target cut from D14's red line, not its packing ceiling", "dev/climb/measure.py",
     "    target, margin = src_target(int(pack.group(1)), src_change)", "    target, margin = src_target(int(band.group(1)), src_change)", 2),
    ("a check's red line not read from its split", "dev/climb/lander.py",
     "            split[\"band\"] = int(m.group(10))", "            pass", 34),
    ("near-band read against D14_RED whatever line judged the check", "dev/climb/lander.py",
     "    rows = [(x[\"path\"], x[\"d14\"][\"band\"])", "    rows = [(x[\"path\"], d14_red())", 34),
    ("an empty share (window = [])", "dev/climb/measure.py", "    share = kept\n", "    share = []\n", 2),
    ("a set with a missing row accepted", "dev/climb/lander.py", "    outside, missing = sorted(set(recs) - set(files)), sorted(set(files) - set(recs))\n",
     "    outside, missing = sorted(set(recs) - set(files)), []\n", 3),
    ("an innocent move charged", "dev/climb/lander.py", "\n    return ok\n\ndef not_reproduced", "\n    return False\n\ndef not_reproduced", 4),
    ("a block after the canary's row read", "dev/src_verdict.sh", "if (\$2 == \"~canary\") done = 1; next }", "next }", 5),
    ("records with a broken block grammar read", "dev/src_verdict.sh", "  [ -z \"\$grammar\" ] || void=", "  true || void=", 5),
    ("a margin from every error, both signs", "dev/climb/measure.py", "        pos = sorted((err for _, err in pairs if err > 0), reverse=True)\n",
     "        pos = sorted((abs(err) for _, err in pairs), reverse=True)\n", 1),
    ("a check that stands with a file of its set unrun", "dev/src_verdict.sh", "[ -z \"\$missing\$twice\$outside\" ] ||", "false &&", 5),
    ("a known red's row read as the change's", "dev/src_verdict.sh", "    if is_known \"\$file\" \"\$(fails_of \"\$why\")\"; then", "    if false; then", 5),
    ("a known red keyed by its first failure alone", "dev/src_verdict.sh", "print substr(\$0, 1, 120) }' | LC_ALL=C sort; }",
     "print substr(\$0, 1, 120) }' | head -1; }", 5),
    ("a red's identity read as a set", "dev/src_verdict.sh", "print substr(\$0, 1, 120) }' | LC_ALL=C sort; }",
     "print substr(\$0, 1, 120) }' | LC_ALL=C sort -u; }", 5),
    ("a void read as green", "dev/src_verdict.sh", "  echo \"check: RED — the shards' records are void\${void}\"; exit 15", "  :", 5),
    ("a landing check gated on a quiet machine again (throughput P0)", "dev/climb/lander.py",
     "    event(\"quiet-probe\", ok=ok, **pr)\n", "    event(\"quiet-probe\", ok=ok, **pr)\n    if not ok:\n        return pr, None, (None, None, None), \"\"\n", 6),
    ("the band judged whatever the machine read at the check's ends (throughput P0)", "dev/climb/lander.py",
     "\"judged\\n\" if q[\"start\"] and q[\"end\"] else \"unjudged\\n\"", "\"judged\\n\"", 6),
    ("an unjudged check's time read into the margin and the measured checks (throughput P0)", "dev/climb/core.py",
     " and (pr.get(\"quiet\") or {}).get(\"start\") is True and (pr.get(\"quiet\") or {}).get(\"end\") is True", "", 6),
    ("a machine in Low Power Mode taken for quiet (throughput P0)", "dev/climb/lander.py",
     "    return bool(admitted(pr) and not low)", "    return bool(admitted(pr))", 6),
    # the lander's rebased check (judge5 re-check S1; judge6a re-check F1, F2) and its bound on a driver fault
    ("the table's row of another judge kept for a label origin still passes (judge5 S1)", "dev/climb/measure.py",
     "    return dict(before, **{l: o[l] for l in diff})\n", "    return dict(before, **{r[0]: r for r in theirs})\n", 7),
    ("origin's case the table lacks judged as the move's new one (judge6a F2)", "dev/climb/measure.py",
     "    gained = {l for l in after if l not in before and l in corpus}", "    gained = set()", 7),
    ("a label origin's corpus dropped sent to origin's measurement (judge6a F1)", "dev/climb/measure.py",
     "    stale = {l for l in after if l in before and l not in corpus}", "    stale = set()", 7),
    ("a driver fault judging an item retried without a bound (judge6a F1)", "dev/climb/lander.py",
     "    if n >= cfg()[\"other_tries\"]:", "    if False:", 7),
    ("a step before the landing whose fault aborts the round (judge6a F1)", "dev/climb/lander.py",
     "                item_error(item, e); continue\n            if files is None:", "                raise\n            if files is None:", 7),
    # the shapes' charge (judge5 re-check S2; judge6a re-check F3, F4)
    ("a move's own refused record never charged (judge5 S2)", "dev/climb/measure.py",
     "    if own is not None and shapes_run(role, task, js_at, stored)[0] is not None:", "    if False:", 8),
    ("a move charged whenever the rerun reads, a kill too (judge6a F4)", "dev/climb/measure.py",
     "    own = next((l for l in sorted(unit_blocks(added)) if f\"does not read, e.g. {l}: \" in o), None) if added else None",
     "    own = sorted(unit_blocks(added))[0] if added else None", 8),
    ("a git failure choosing the shapes' program not caught as OracleGap (judge6a F3)", "dev/climb/measure.py",
     "    except ClimbError as e:\n        raise OracleGap(f\"which shapes' program", "    except subprocess.CalledProcessError as e:\n        raise OracleGap(f\"which shapes' program", 8),
    ("a judge without test/oracle_read.jl read by a failed show (judge6a F3)", "dev/climb/measure.py",
     "        text = git(\"show\", f\"{sha}:test/oracle_read.jl\") if held else \"\"", "        text = git(\"show\", f\"{sha}:test/oracle_read.jl\")", 8),
    # a landed head's base seeded from its own landing (throughput T3(i))
    ("a base seeded from rows measured on a tree other than the landed one (throughput T3(i))", "dev/climb/measure.py",
     "    if not tree(f\"{head}^{{tree}}\") or tree(f\"{head}^{{tree}}\") != tree(f\"{measured}^{{tree}}\"):", "    if False:", 9),
    ("a base seeded from rows a driver of another dev/climb measured (throughput T3(i))", "dev/climb/measure.py",
     "    if not tree(f\"{head}:dev/climb\") or tree(f\"{driver}:dev/climb\") != tree(f\"{head}:dev/climb\"):", "    if False:", 9),
    ("a base seeded with rows of another judge (throughput T3(i))", "dev/climb/measure.py",
     "    keep = [r for r in rows if r.prov is not None and r.prov[1] == jid]", "    keep = list(rows)", 9),
    ("a base measured while a seed wrote written over the seed's rows (throughput T3(i))", "dev/climb/measure.py",
     "                have = {**on, **have}\n", "", 9),
    # a driver fault's backoff ends when the driver's code changes
    ("a driver fault's backoff waiting whatever the driver (core.running)", "dev/climb/core.py",
     "        return not cur or v[\"driver\"] == cur\n", "        return True\n", 10),
    ("a driver fault's backoff written with no driver (core.guarded)", "dev/climb/core.py",
     "        back_off(kind, key, why=why, driver=driver_tree(), first=", "        back_off(kind, key, why=why, first=", 10),
    ("a driver fault under a new driver counted on from the old one's (core.back_off)", "dev/climb/core.py",
     " if b.get(k, {}).get(\"driver\") == driver else 0) + 1", " if True else 0) + 1", 10),
    # a move's base costs nothing when it can (throughput T4)
    ("an older base taken one label short (T4)", "dev/climb/measure.py",
     "os.path.exists(p) and want <= {r[0] for r in read_cases(p)}:", "os.path.exists(p):", 11),
    ("an older base taken under another judge than origin's (T4)", "dev/climb/measure.py",
     "        if judge_id(x) == jo and os.path.exists(p)", "        if os.path.exists(p)", 11),
    ("a base file keyed by no driver's tree (T4)", "dev/climb/measure.py",
     "-{(driver or 'nodriver')[:12]}.tsv\")", "-nodriver.tsv\")", 11),
    ("a move measured at origin's head whatever base is on file (T4)", "dev/climb/slots.py",
     "    base = base_choice(labels)", "    base = git(\"rev-parse\", f\"origin/{MARCH}\")", 11),
    ("a complete base read under the measurement lock (T4)", "dev/climb/measure.py",
     "        if not set(labels) - set(have):\n            return have\n    with", "    with", 11),
    ("a judge file a commit lacks naming the commit in its judge (T4)", "dev/climb/measure.py",
     "{blobs.get(p, '-')}", "{blobs.get(p, f'{sha}:{p}')}", 11),
    # the host's kill no case's row; the report's budget line true
    ("a compiling process SIGKILLed from outside booked as its case's errored row", "dev/climb/measure.py",
     "                if flight is not None and p.returncode == -signal.SIGKILL:", "                if False:", 12),
    ("the report saying the week's pause whatever budget_holds", "dev/climb/core.py",
     "    if cfg()[\"budget_holds\"]:   # the limits hold", "    if True:   # the limits hold", 13),
    ("an item of more than one commit queued (one commit an item)", "dev/climb/lander.py", "    if n != 1:   # the lander's test set", "    if n == 0:   # the lander's test set", 15),
    # the test files left unrun run by a job of their own (the src-gap job), whatever else runs
    ("the lander's round never starting the src-gap job", "dev/climb/lander.py",
     "    src_gap_spawn(origin)   # those files run by a job of their own, whatever else runs (the bound holds only when they cannot)",
     "    pass", 16),
    ("the src-gap job started when nothing is due", "dev/climb/lander.py",
     "    if not (src_gap_due(origin) or l228_sweep_due(origin)):\n        return None", "    if False:\n        return None", 16),
    ("the src-gap job in the score's lane, waiting on a score's compile", "dev/climb/climb.py",
     "    src_part(head, role=\"measure\")", "    src_part(head)", 16),
    ("the src-gap job run again at a head it ran at", "dev/climb/measure.py",
     " or state_json(SRC_GAP, {}).get(\"head\") == head:", ":", 16),
    ("the src-gap job run at a head with its src record", "dev/climb/measure.py",
     "    if state_json(SRC_LATEST, {}).get(\"head\") == head or state_json", "    if state_json", 16),
    # a landing's model checker reads the pinned jar, no network call
    ("door.pins not mirroring the model checker's jar", "dev/climb/door.py",
     "    why = mirror_jar(f\"{HOME}/.cache/wasmtarget/tla2tools.jar\"", "    why = None and mirror_jar(f\"{HOME}/.cache/wasmtarget/tla2tools.jar\"", 17),
    ("a jar of another hash mirrored into the landing's pins", "dev/climb/door.py",
     "    if have(src) != want:\n", "    if have(src) is None:\n", 17),
    ("run_tlc.sh downloading the jar inside a landing", "dev/formal/run_tlc.sh",
     "  if [ -n \"\${CHECK_LANDING:-}\" ]; then", "  if false; then", 17),
    ("run_tlc.sh running a jar of another hash", "dev/formal/run_tlc.sh",
     "[ \"\$sum\" = \"\$TLA2TOOLS_SHA256\" ] ||", "true ||", 17),
    # TLC inside the check profile: no socket bound, none connected
    ("run_tlc.sh running TLC with its RMI export binding a socket", "dev/formal/run_tlc.sh",
     "-cp \"\$JAR:\$meta/nolisten\" NoListenTLC -workers", "-cp \"\$JAR\" tlc2.TLC -workers", 18),
    ("NoListenTLC's export binding a server socket", "dev/formal/NoListenTLC.java",
     "return new Unbound();", "return new ServerSocket(port);", 18),
    # a landing never restarts a measurement in flight (T5, its review's F1-F8)
    ("a measurement restarted by a landing's check that needs no measuring role (T5)", "dev/climb/measure.py",
     "                if lander_stops(kind):   # the lander's work uses no measuring role",
     "                if False:   # the lander's work uses no measuring role", 19),
    ("a pause whose stop is neither sent nor read back, its processes running beside the check (T5, F4)", "dev/climb/measure.py",
     "            if door.signal_role(role, \"STOP\") > 1:   # pkill: 0 sent, 1 nothing to send, more an error\n                continue\n            if role_stopped(role):\n                break\n",
     "            break\n", 19),
    ("land() taking the verify lock without stops, so a landing restarts the measurement (T5, F8)", "dev/climb/lander.py",
     "julia_slot(\"verify\", first=True, stops=True):\n        # the warm layer",
     "julia_slot(\"verify\", first=True):\n        # the warm layer", 19),
    ("the stopped time counted in the watch's wall and the case's budget (T5, F8)", "dev/climb/measure.py",
     "                            if reload_t is None:   # a stop inside a restart's load is outside the wall already\n                                t0 += paused\n                            t_last += paused",
     "                            pass", 19),
    ("a paused measurement never continued (no CONT) (T5, F8)", "dev/climb/measure.py",
     "            if held:   # the lock this process's: its processes continue, beside no check\n                door.signal_role(role, \"CONT\")\n",
     "            if held:   # the lock this process's: its processes continue, beside no check\n                pass\n", 19),
    ("a mark's writer read by pid and boot alone, a reused pid taken for it (T5, F5)", "dev/climb/measure.py",
     " and str(door.proc_start(pid)) == f[2]:",
     ":", 19),
    ("the lander's next check taking the lock past a paused measurement's `next` claim (T5)", "dev/climb/measure.py",
     " and (not (first and stops) or f[3:4] == [\"next\"])",
     " and not (first and stops)", 22),
    ("a yielded measurement taking the lock back past a paused one's claim (T5, F1)", "dev/climb/measure.py",
     "        if take_lock(fd, kind):\n            return round(door.CLOCK() - t0)",
     "        if lander_waits(kind):\n            continue\n        with contextlib.suppress(BlockingIOError):\n            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)\n            return round(door.CLOCK() - t0)", 23),
    ("a pause past its limit continuing its stopped processes before the reap, the lander holding the lock (T5, t5b)", "dev/climb/measure.py",
     "                return None, False   # the finally reaps them: never continued without the lock",
     "                door.signal_role(role, \"CONT\"); return None, False", 24),
    ("a pause ended by an exception continuing its processes without the lock (T5, t5b)", "dev/climb/measure.py",
     "            if held:   # the lock this process's: its processes continue, beside no check",
     "            if True:   # the lock this process's: its processes continue, beside no check", 25),
    # the door's one root (door.locks_dir): a LOCKS moved apart from TOP refused
    ("a door whose LOCKS was moved apart from its TOP used as it stands (the harness that removed live run directories)", "dev/climb/door.py",
     "    if over is not None and os.path.realpath(over) != os.path.realpath(f\"{TOP}/locks\"):",
     "    if False:", 26),
    ("a run directory given under a TOP whose locks are elsewhere", "dev/climb/door.py",
     "    locks_dir()   # one root: a door whose LOCKS was moved apart from TOP refuses (its uses' locks are elsewhere)",
     "    pass", 26),
    ("a measurement's mark read from a LOCKS set apart from the door's root", "dev/climb/measure.py",
     "    return os.path.join(door.locks_dir(), f\".julia-{kind}.first\")",
     "    return os.path.join(door.LOCKS, f\".julia-{kind}.first\")", 26),
    # a move's measurement fault measures the same commit again
    ("a move's measurement fault ending the move, its hold climbed again from nothing", "dev/climb/slots.py",
     "        except (MeasureCut, door.DoorError, OSError) as e:", "        except () as e:", 27),
    ("a measurement fault measured again without end (the same fault twice is the driver's own)", "dev/climb/slots.py",
     "            if (seen and seen[-1] == why) or door.CLOCK() - t0 > cfg()[\"task_wall_s\"]:",
     "            if door.CLOCK() - t0 > cfg()[\"task_wall_s\"]:", 27),
    ("a move's gate without the re-measure", "dev/climb/slots.py",
     "    return lambda: remeasure(lambda: on_ac(f\"move {h['key'][:80]}\", gated, wait=True), h[\"key\"], slot_name)",
     "    return lambda: on_ac(f\"move {h['key'][:80]}\", gated, wait=True)", 27),
    # a landing's window never ends a climber's run
    ("a climber's run a landing's window stopped never resumed", "dev/climb/slots.py",
     "        if not spans:\n            return so", "        if True:\n            return so", 28),
    ("a climber resumed past a window though no window stopped its run", "dev/climb/slots.py",
     "        if not spans:\n            return so", "        if False:\n            return so", 28),
    ("a resume past a landing's window capped as a counted resume", "dev/climb/slots.py",
     "    return cfg()[\"resume_cap_usd\"] if resume and counted else None",
     "    return cfg()[\"resume_cap_usd\"] if resume else None", 28),
    ("a window's span read unclipped to the run", "dev/climb/door.py",
     "    return [(max(a, t0), min(b, now)) for a, b in spans if min(b, now) > max(a, t0)]",
     "    return [(a, b) for a, b in spans if min(b, now) > max(a, t0)]", 28),
    # a plant the machine fails holds the item
    ("a plant the machine failed read as the commit's (the item dropped)", "dev/climb/lander.py",
     "    if kind == \"OTHER\" and arg == \"plant\":", "    if False:", 29),
    ("the check's plant failure exiting as a red of the commit", "dev/check.sh", "  exit 16; }", "  exit 1; }", 29),
    ("ship.sh reading the check's 16 as any OTHER", "dev/ship.sh", " 16) echo \"OTHER plant\" ;;", "", 29),
    # a lander's rebase never leaves a generated block as the generator would not write it
    ("the generated blocks regenerated only when the merge driver ran (2026-11-14 20:41:16Z)", "dev/climb/measure.py",
     "    at = commit(r.stdout.split()[0])\n    wt = os.path.join(WORKTREES, \"climb-regen\")",
     "    at = commit(r.stdout.split()[0])\n    return at, None\n    wt = os.path.join(WORKTREES, \"climb-regen\")", 30),
    ("a regeneration the machine ended read as the commit's own", "dev/climb/measure.py",
     "    if rc < 0 or rc > 128:   # ended by a signal", "    if False:   # ended by a signal", 30),
    # the score's parts at the QoS score_background says
    ("the score's parts at background QoS whatever score_background says", "dev/climb/measure.py",
     "    return cfg()[\"measure_background\"] if role == \"measure\" else cfg()[\"score_background\"]",
     "    return cfg()[\"measure_background\"] if role == \"measure\" else True", 31),
    # a test file too heavy at origin holds a landing, never drops it; a file costed as it stands; the warning before the wall
    ("a move held by a test file too heavy at origin dropped instead (2026-11-14 21:53:09Z)", "dev/climb/lander.py",
     "    if heavy:\n        names = [f for f, _, _ in heavy]", "    if False:\n        names = [f for f, _, _ in heavy]", 32),
    ("a file a commit shrank charged its recorded weight", "dev/climb/measure.py",
     "            return have[f] * sizes.get(f, 0) / was[f] if was.get(f) else have[f]",
     "            return have[f]", 32),
    ("no warning before a test file reaches the band", "dev/climb/measure.py",
     "    near_s = cfg()[\"src_near_band\"] * int(red.group(1))", "    near_s = int(red.group(1)) + 1e9", 32),
    # an estimate is never packed against nor dropped on
    ("the ring packed around an estimated own file (2026-11-14 22:35:31Z)", "dev/climb/measure.py",
     "    est_own = sorted(own & set(est))", "    est_own = []", 33),
    ("a split's new files estimated without its deleted file's weight", "dev/climb/measure.py", "        if gone:", "        if False:", 33),
    ("a new file estimated at its directory's average G a byte", "dev/climb/measure.py",
     "        return max(rs_) if rs_ else", "        return sum(rs_) / len(rs_) if rs_ else", 33),
    ("a cost a check measured left unused", "dev/climb/measure.py", "        if f in measured:", "        if False:", 33),
    ("a shard's first file charged the warm-up twice", "dev/climb/lander.py", "(pays if first else 0.0)", "0.0", 33),
    ("a move refused on an estimate", "dev/climb/measure.py",
     "    pk, _ = predict({f: c_all[f] for f in base_set if f not in unmeasured}, warm, src_change, shards, checks, warm2=warm2, harness=harness)",
     "    pk, _ = predict({f: c_all[f] for f in base_set}, warm, src_change, shards, checks, warm2=warm2, harness=harness)", 32),
    # a check's ratchet predicted from its own class's checks, an item's class and red line, a refusal no file makes held
    # (2026-11-14 23:15:34Z: the ratchet term mixed a harness check into every prediction, and an item with an empty own
    # set was dropped as its own)
    ("the ratchet term mixing both classes and checks of no class (2026-11-14 23:15:34Z)", "dev/climb/measure.py",
     "        if sp.get(\"ratchet\") and sp.get(\"l228\") == (\"harness\" if harness else \"none\"):", "        if sp.get(\"ratchet\"):", 35),
    ("the harness class predicted on the plain ratchet prior", "dev/climb/measure.py",
     "c[\"src_prior_ratchet_harness_s\" if harness else \"src_prior_ratchet_s\"]", "c[\"src_prior_ratchet_s\"]", 35),
    ("a harness change refused on D14_RED", "dev/climb/measure.py", "    band = red_h if harness else red\n", "    band = red\n", 35),
    ("a change to the harness's inputs read as no harness", "dev/climb/l228scope.py", "    return closes or any(", "    return closes and any(", 35),
    ("a refusal no test file makes dropped as the commit's own (2026-11-14 23:15:34Z)", "dev/climb/lander.py",
     "    if ss.get(\"base_over\"):", "    if False:", 35),
    ("a check's class not read from its split", "dev/climb/lander.py", "            split[\"l228\"] = m.group(11)", "            pass", 34),
    # a gap admitted by the lead's ruling, that label and that kind alone, ended when the judge reads it (2026-11-14
    # 23:21:31Z and 23:58:19Z: a correct port refused twice "needs a ruling", and nothing read a ruling)
    ("an admission admitting any kind of gap", "dev/climb/measure.py",
     "    return a is not None and gap_kind(o, w) is not None and a.get(\"kind\") == gap_kind(o, w)", "    return a is not None", 36),
    ("a ruling read by no refusal", "dev/climb/measure.py",
     "        if o in GAPS and b[1] not in GAPS and not gap_admitted(l, o, w):", "        if o in GAPS and b[1] not in GAPS:", 36),
    ("an admission kept after the judge reads its case", "dev/climb/measure.py", "        elif a.get(\"seen\"):\n", "        elif False:\n", 36),
    ("an admission ended before its port lands", "dev/climb/measure.py", "        elif a.get(\"seen\"):\n", "        elif True:\n", 36),
    ("a gap past the reader's Int64 index read as no kind", "dev/climb/measure.py", "|(reader index, an Int64, cannot address)", "", 36),
    # a judged D14 red: the commit's own files dropped, else its own wait behind the others (2026-11-14 23:02:50Z)
    ("a waiting item tried before the items behind it", "dev/climb/lander.py",
     "        if item.get(\"not_before\", 0) > time.time():", "        if False:", 37),
    ("a D14 red's item kept at the queue's head", "dev/climb/lander.py",
     "    update_json(\"ready.json\", [], lambda q: q.__setitem__(slice(None), [x for x in q if x[\"branch\"] != item[\"branch\"]] +",
     "    (lambda *a_: None)(\"ready.json\", [], lambda q: q.__setitem__(slice(None), [x for x in q if x[\"branch\"] != item[\"branch\"]] +", 37),
    ("a machine's D14 red dropped as the commit's own", "dev/climb/lander.py",
     "    if own and pf(own) > ss[\"band\"] and pf({}) <= ss[\"band\"]:", "    if own:", 37),
    ("the commit's own D14 red waited on", "dev/climb/lander.py",
     "    if own and pf(own) > ss[\"band\"] and pf({}) <= ss[\"band\"]:", "    if False:", 37),
    ("a machine's D14 red retried forever", "dev/climb/lander.py", "    if n >= c[\"d14_tries\"]:", "    if False:", 37),
    # every break once a driver landing, after it lands; a fault there a fix-first (the lead's ruling, 2026-11-15)
    ("the sweep after a driver landing never due", "dev/climb/measure.py", "        return l228scope.harness(ROOT, prev, head)\n",
     "        return False\n", 38),
    ("a break the sweep missed filed nowhere", "dev/climb/measure.py", "        add_fixfirst([{\"key\": f\"l228 {x[:200]}\"",
     "        (lambda *a_: None)([{\"key\": f\"l228 {x[:200]}\"", 38),
    ("an L228 sweep's fault offered to the climbers as a hold", "dev/climb/core.py",
     "        if fixfirst_problem(f) is None and not f[\"key\"].startswith(\"l228 \"):", "        if fixfirst_problem(f) is None:", 38),
    ("a clean sweep keeping the faults it no longer reads", "dev/climb/measure.py",
     "    update_json(\"fixfirst.json\", [], lambda ff: ff.__setitem__(slice(None), [f for f in ff if not f[\"key\"].startswith(\"l228 \") or f[\"key\"] in keys]))",
     "    pass", 38),
    # an estimated file's measured G from every check
    ("a check's measure of an estimated file left unrecorded", "dev/climb/lander.py", "    if rec:\n        update_json(SRC_MEASURED",
     "    if False:\n        update_json(SRC_MEASURED", 39),
    # the replay of the lander's next round
    ("the replay green with an item held", "dev/climb/walk.py", "        red += not out.startswith(\"lands\")", "        red += 0", 40),
    # an empty handed set: a void reading of it the driver's (held, uncharged), never the commit's (2026-11-15 02:20:43Z)
    ("a void reading of an empty set charged to the commit", "dev/climb/lander.py",
     "    if kind != \"OWN\" or arg != \"void\" or ss is None or files is None or files:", "    if True:", 41),
    ("an exit status that is no number read as a test", "dev/src_verdict.sh", "  [[ \"\$r\" =~ ^[0-9]+\$ ]] || { void=", "  true || { void=", 41),
    # a score's unmeasured or jumped cost settled against the previous record (2026-11-15: classes.jl at 3,723.4 G)
    ("a restarted first file left unmeasured", "dev/climb/measure.py", "        if g is None:\n            out[f] = (o, round(pg * scale, 1)",
     "        if False:\n            out[f] = (o, round(pg * scale, 1)", 42),
    ("a cost's jump used", "dev/climb/measure.py", "and max(g / pg, pg / g) > cfg()[\"src_cost_jump\"]:", "and False:", 42),
    # a landing-red's reason first (2026-11-15: hold 17c2f6adf0, three drops for one L227 line its notes hid)
    ("the ratchet's ✗ lines left out of the reason", "dev/climb/lander.py",
     "    lines = [l.strip()[:300] for l in rat.splitlines() if l.lstrip().startswith(\"✗\")][:10]", "    lines = []", 43),
    ("a note's tail kept for the stopped event", "dev/climb/lander.py", "outcome=outcome, note=note[:600])", "outcome=outcome, note=note[-600:])", 43),
    # the power rule reads the direction of charge (P, 2026-11-14: a 30 W adapter took the battery from 81% to 5% "on AC")
    ("a weak adapter's discharge read as AC", "dev/climb/core.py", "    return pct < c[\"battery_floor_pct\"] and (not ac or ma < 0)",
     "    return pct < c[\"battery_floor_pct\"] and not ac", 44),
    ("held work resumed at the floor, no margin", "dev/climb/core.py",
     "        return pct < c[\"battery_floor_pct\"] + c[\"battery_resume_margin_pct\"]", "        return pct < c[\"battery_floor_pct\"]", 44),
    ("a full adapter's discharge held", "dev/climb/core.py", "    if pct is None or ac and watts >= c[\"adapter_full_watts\"]:",
     "    if pct is None:", 44),
    ("a negative current read as its unsigned word", "dev/climb/core.py",
     "        ma = ma - 2 ** 64 if ma >= 2 ** 63 else ma", "        ma = ma", 44),
    ("the hold read from the reading alone, never the settled hold", "dev/climb/core.py",
     "    above = not power_held(ac, pct, watts, ma, not rec.get(\"above\", True))", "    above = not power_held(ac, pct, watts, ma, False)", 44),
    ("the status line silent on what the hold leaves running", "dev/climb/core.py", "NOT stopped: agent runs in flight finish", "nothing else", 44),
    # a restart's charge belongs to no file; an unmeasured file carries the last record that measured it (2026-11-15)
    ("a restarted process's files measured but its first", "dev/climb/measure.py",
     "    return {x for x in started if x != CANARY} if rnd > 0 or k > 0 else set()", "    return set(started[:1]) if rnd > 0 or k > 0 else set()", 45),
    ("a src run stopped for a lander that pauses it in place", "dev/climb/measure.py",
     "    return lander_waits(kind) and (not lander_stops(kind) or pz[\"failed\"])", "    return lander_waits(kind)", 45),
    ("a src run never paused in place", "dev/climb/measure.py",
     "            if (yields or pauses is not None and not pauses[\"failed\"]) and lander_waits(kind):", "            if yields and lander_waits(kind):", 45),
    ("a src run's failed pause unsaid", "dev/climb/measure.py", "                            pauses.update(failed=True, reaped=not held)",
     "                            pass", 45),
    ("the look-back ending at the newest kept record", "dev/climb/measure.py", "        for ph, _, _, prow in kept:",
     "        for ph, _, _, prow in kept[:1]:", 45),
    # a pause holds every role that needs the store's answers; an unfrozen unit frozen before the measurement (2026-11-15)
    ("a loop's measurement not held while paused", "dev/climb/measure.py",
     "        if not loop_paused():   # a loop's measurement starts nothing while the climb is paused", "        if True:   #", 46),
    ("a hand command held by a pause", "dev/climb/measure.py", "    return LOOP is not None and pause() is not None",
     "    return pause() is not None", 46),
    ("a score started while paused", "dev/climb/climb.py", "            and power_ok() and not pause():", "            and power_ok():", 46),
    ("a freeze's unit read before its lock alone", "dev/climb/measure.py",
     "        todo = unfrozen(full, labels)   # read again under the lock", "        todo = labels   # read again under the lock", 46),
    ("a measurement reading the store before the unit's freeze", "dev/climb/measure.py",
     "        freeze(c, role=\"measure\", first=False)", "        pass", 46),
    ("an unfrozen unit's note naming the whole store's replay", "dev/climb/measure.py",
     "    if c is not None and missing[l0].startswith(NO_FROZEN):", "    if False:", 46),
    # a sweep in the landing's shape writes its result where the driver reads it (2026-11-15 02:49)
    ("a sweep's result written where its directory is not", "dev/l228_sweep.py",
     "    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)", "    pass", 47),
    ("the sweep's result read where the job does not write it", "dev/climb/measure.py",
     "    res_p = os.path.join(wt, SWEEP_OUT)", "    res_p = os.path.join(wt, \".wtd\", \"l228-sweep.out\")", 47),
    ("the sweep's job copying back another file", "dev/climb/measure.py",
     "                           [SWEEP_OUT], cfg()[\"l228_sweep_wall_s\"]", "                           [\".wtd/l228.json\"], cfg()[\"l228_sweep_wall_s\"]", 47),
    ("a sweep with no result read as swept", "dev/climb/measure.py",
     "        save_json(L228_SWEEP, dict(prior, failed=", "        save_json(L228_SWEEP, {\"head\": head} if True else dict(prior, failed=", 47),
    ("sweeps with no result run again without a bound", "dev/climb/measure.py", "    if failed.get(\"n\", 0) >= SWEEP_TRIES:", "    if False:", 47),
    ("the second sweep in a row with no result unalarmed", "dev/climb/measure.py", "        if n >= SWEEP_TRIES:", "        if False:", 47),
    # a hand fix of a G2 entry measured before it lands (2026-11-15: G2 lost 945dce72)
    ("a hand fix of a G2 entry replayed unmeasured", "dev/climb/lander.py",
     "    if item[\"kind\"] != \"move\" and not fix:", "    if item[\"kind\"] != \"move\":", 48),
    ("a hand fix of a G2 entry unmeasured where origin did not move", "dev/climb/lander.py",
     "    if not fix and (origin == item[\"base\"] or", "    if (origin == item[\"base\"] or", 48),
    ("a G2 entry's cases left off its hand fix", "dev/climb/lander.py",
     "        if f.get(\"require_pass\") and f.get(\"cases\") else None", "        if False else None", 48),
    ("an audit finding's or a src-test red's hand fix measured", "dev/climb/lander.py",
     "    return item[\"kind\"] == \"hand\" and bool(item.get(\"fixfirst\")) and bool(h.get(\"require_pass\")) and bool(h.get(\"cases\"))",
     "    return item[\"kind\"] == \"hand\" and bool(item.get(\"fixfirst\"))", 48),
    ("the stall note of a parked overdue red without its command first", "dev/climb/climb.py",
     "f\"Do: `python3 dev/climb/climb.py enqueue <the fix's sha> --fixes {shlex.quote(h['key'])}` (the lander \"", "f\"(the lander \"", 48),
    # a torn power reading read again; one that stays unread the power rule's wait (2026-11-15 19:19:34Z)
    ("a torn power reading not read again", "dev/climb/core.py", "    for n in range(cfg()[\"power_read_tries\"]):", "    for n in range(1):", 49),
    ("an unread power reading raised to its caller", "dev/climb/core.py",
     "        except PowerUnread as e:   # still unread after power_read_tries", "        except ZeroDivisionError as e:   # still unread after power_read_tries", 49),
    ("an unread power reading read as work runs", "dev/climb/core.py",
     "        return False   # the power rule waits while the reading stays unread", "        return True   # the power rule waits while the reading stays unread", 49),
    ("AC beside no wattage a plain ClimbError", "dev/climb/core.py",
     "            raise PowerUnread(f\"pmset names AC with a battery and no adapter's wattage", "            raise ClimbError(f\"pmset names AC with a battery and no adapter's wattage", 49),
    ("Low Power Mode read as off on an unread reading", "dev/climb/core.py",
     "    return POWER_UNREAD[0] is not None or POWER[2] is None or bool(POWER[2][1])", "    return bool(POWER[2] and POWER[2][1])", 49),
    # a move the driver stops keeps its work for the hold's next climber (2026-11-15 19:19:34Z, climb-1)
    ("a move the driver stopped salvaged nowhere", "dev/climb/slots.py",
     "        driver_fault_salvage(h, name, before, e)   # the move's commit kept for the hold's next climber", "        pass", 50),
    ("a salvaged commit left out of the next climber's clone", "dev/climb/slots.py",
     "                           extra=salvage_refs(h))   # a salvaged commit of the hold's", "                           extra=None)   # a salvaged commit of the hold's", 50),
    ("a stale bundle salvaged as the move's", "dev/climb/slots.py", "    if not after or after == before:", "    if not after:", 50),
    ("a move the driver stopped charged a stop", "dev/climb/slots.py",
     "        finish(h, \"infra\", name, f\"the driver: {e}\", driver=True)", "        finish(h, \"refused\", name, f\"the driver: {e}\")", 50),
    ("a dropped landing's salvage unrecorded for its hold", "dev/climb/lander.py",
     "            salvage_record(item[\"hold_id\"], branch, git(\"rev-parse\", branch), f\"{outcome}: {note[:200]}\")", "            pass", 50),
    ("the handoff silent on the driver having stopped the move", "dev/climb/slots.py",
     "    text = (f\"The driver, not the move, stopped this hold's last move", "    text = (f\"This hold's last move stopped", 50),
    # a src record's row is one line whatever its why holds (2026-11-26 05:03Z: the lander landed nothing)
    ("a legacy record's why continuation read as a row", "dev/climb/measure.py",
     "        if len(f) < 4 or not re.fullmatch(r\"-?[0-9.]+\", f[3]):", "        if False:", 53),
    ("a record's why read back escaped", "dev/climb/measure.py",
     "why_unfield(f[4]) if len(f) > 4 else \"\")", "f[4] if len(f) > 4 else \"\")", 53),
    ("a why written with its newlines raw", "dev/climb/measure.py",
     "    return w.replace(\"\\\\\", \"\\\\\\\\\").replace(\"\\n\", \"\\\\n\")", "    return w", 53),
    # the lead pulls a queued item by one command; a round never raises on one that left (2026-11-26 10:58:29Z)
    ("a round raising on an item that left the queue mid-round", "dev/climb/lander.py",
     "            if now_ is None:   # withdrawn while the round judged it", "            if False:   # withdrawn while the round judged it", 54),
    ("withdraw leaving the item queued", "dev/climb/lander.py", "        q[:] = [x for x in q if x.get(\"hold_id\") != hold_id]", "        pass", 54),
    ("a withdrawn item's commit not kept", "dev/climb/lander.py",
     "            common_write(f\"the withdrawn branch {branch}\")\n            git(\"branch\", \"-m\", item[\"branch\"], branch)",
     "            common_write(f\"the withdrawn branch {branch}\")\n            git(\"branch\", \"-D\", item[\"branch\"])", 54),
    ("a withdraw with no event", "dev/climb/lander.py", "        event(\"withdrawn\", hold=", "        (lambda *a, **k: None)(\"withdrawn\", hold=", 54),
    # a measurement's own directory is its holder's (L1)
    ("measurements of one base sharing one directory (L1)", "dev/climb/measure.py",
     "    w = tempfile.mkdtemp(prefix=f\"{role}-{task}@{os.getpid()}-{door.BOOT}-\", dir=root)",
     "    w = os.path.join(root, f\"{role}-{task}\"); shutil.rmtree(w, ignore_errors=True); os.makedirs(w)", 20),
    ("a dead holder's measurement directory kept (L1)", "dev/climb/measure.py",
     " and not alive(holder[0], int(holder[1])):", " and False:", 20),
    # a slot's move the driver failed backs off as a driver fault
    ("a slot's driver fault backing off as any infra (no driver, retry_backoff_s)", "dev/climb/slots.py",
     "**(dict(driver=driver_tree(), first=cfg()[\"driver_fault_backoff_s\"]) if driver else {})", "", 21),
    ("a driver fault's first wait retry_backoff_s (core.back_off)", "dev/climb/core.py",
     "(first or cfg()[\"retry_backoff_s\"])", "cfg()[\"retry_backoff_s\"]", 21),
    # the warm-up's second stage measured on its own line, never a constant subtracted from a file (2026-11-15: ~360 G of
    # first use charged to class_info.jl by every score, and twice to the shard drawing it)
    ("a shard's warm-up second stage left out of the check's split", "dev/climb/lander.py",
     "            split.setdefault(\"warm2s\", {})[int(m.group(12))] = None if m.group(13) == \"none\" else float(m.group(13))",
     "            pass", 52),
    ("a record's warm2 unread", "dev/climb/measure.py",
     "(float(h[5]) if len(h) > 5 and h[4] == \"warm2\" and h[5] else None)", "None", 52),
    ("a check that measured the stage on its own line charged the warm-up again", "dev/climb/measure.py",
     "                if sp.get(\"warm2s\") and len(sp[\"warm2s\"]) == len(js):   # each shard's start plus its own stage, if it ran one",
     "                if False:", 52),
    ("a check recorded before charged the stage-one stand-in where warm2 is measured", "dev/climb/measure.py",
     "st + (warm if warm2 is None else warm2), False))", "st + warm, False))", 52),
    ("the priors' start charged the stage-one stand-in where warm2 is measured", "dev/climb/measure.py",
     "c0 = (c[\"src_prior_start_g\"] + (warm if warm2 is None else warm2)) / g", "c0 = (c[\"src_prior_start_g\"] + warm) / g", 52),
    ("a first file's warm-up subtracted from a check that measured the stage", "dev/climb/lander.py",
     "    pays = 0.0 if (split or {}).get(\"warm2s\") else warm", "    pays = warm", 52),
    ("a cost across the re-base refused as a jump", "dev/climb/measure.py",
     "        elif ph in before:   # a cost across the re-base", "        elif False:   # a cost across the re-base", 52),
    ("the re-base unnamed", "dev/climb/measure.py",
     "    if kept[0][0] in before:   # the first record", "    if False:   # the first record", 52),
    ("the jump rule off for good after the re-base", "dev/climb/measure.py",
     "    before = {ph for ph, _, w2, _ in kept if w2 is None} if warm2 is not None else set()",
     "    before = {ph for ph, _, w2, _ in kept} if warm2 is not None else set()", 52),
    ("src_target's window kept across the re-base", "dev/climb/measure.py",
     "    rebased = any((e.get(\"split\") or {}).get(\"warm2s\") for e, _ in pairs)", "    rebased = False", 52),
    # the stage is lazy, run before a shard's first claimed file that reaches the pipeline: a shard that ran none says so
    # on its own line, and each shard is charged its own start plus its own stage
    ("a shard that ran no stage unread in the check's split", "dev/climb/lander.py",
     "|warm2\\.(\\d{1,2}) ([0-9.]+|none)\")", "|warm2\\.(\\d{1,2}) ([0-9.]+)\")", 52),
    ("stages kept that name other shards than the starts", "dev/climb/lander.py",
     "    if \"warm2s\" in split and set(split[\"warm2s\"]) != set(split.get(\"starts\") or {}):", "    if False:", 52),
    ("a shard's start charged without its own stage", "dev/climb/measure.py",
     "own2 = [s_ + (w2_ or 0.0) for s_, w2_ in zip(sp[\"starts\"], sp[\"warm2s\"])]", "own2 = list(sp[\"starts\"])", 52),
    ("check.sh writing no line for a shard that ran no stage", "dev/check.sh",
     "; else printf 'warm2.%s none\\n' \"\$k\"; fi; done", "; fi; done", 52),
    ("ship.sh dropping a shard's none", "dev/ship.sh",
     "|^warm2\\.[0-9]{1,2} ([0-9]{1,9}\\.[0-9]|none)\$'", "|^warm2\\.[0-9]{1,2} [0-9]{1,9}\\.[0-9]\$'", 52))
# what the harness and its negatives may cost: their children's CPU seconds (user + system, getrusage's
# RUSAGE_CHILDREN around the negative), which the machine's load and the lock's place in a queue do not move, where wall
# time did (2026-11-14: one tree's negative took 98.7 s of wall on a quieter run and 157.9 s at a load of 12, the same
# 164.9 CPU-seconds; a check firing because the machine was busy is a check firing inside its band, D17). The wall time
# is printed beside it, a landing's cost to read, and every section's own wall limit (test/climb_l228.py's runner)
# stays the hang guard. Intent: the harness once and each break's own section, 175-275 CPU-seconds by where it runs
# (measured 2026-11-14 at background QoS: 175.7 outside a sandbox, 273.6 inside the door's check profile, whose checks
# of each call cost CPU too; a landing runs it inside the profile at default QoS); band: 200-500 s, past it a section
# grew or burns CPU it should not
const L228_CPU_BUDGET_S = 400
const BREAKS_AT_ONCE = 4   # breaks run at once: intent, the negative in about a quarter of its summed sections' time;
                           # band 1-4, the machine's four performance cores (a break's section is mostly a wait)
# the CPU seconds (user + system) of this process's children that have ended (getrusage(RUSAGE_CHILDREN), macOS's
# struct rusage: two timevals, each an Int64 of seconds and an Int32 of microseconds padded to 16 bytes)
function children_cpu()::Float64
    local buf = zeros(UInt8, 256)
    ccall(:getrusage, Cint, (Cint, Ptr{UInt8}), -1, buf) == 0 || error("getrusage(RUSAGE_CHILDREN) failed")
    local tv(off) = reinterpret(Int64, buf[off+1:off+8])[1] + reinterpret(Int32, buf[off+9:off+12])[1] / 1e6
    return tv(0) + tv(16)
end
# the budget's one comparison, which the lock and its negative both call
l228_cpu_fault(cpu, budget) = cpu > budget ? ["L228's harness and its negatives cost $(round(cpu; digits = 1)) CPU-seconds, past their " *
    "budget of $(budget): a section grew or burns CPU it should not (each section's wall above)"] : String[]
# where the runner's two negatives plant (a hang, a CPU burn): the first line of what section 1 calls
const RUNNER_PLANT_AT = "def src_target(pack, src_change):\n"
# the breaks a check of this tree runs (dev/climb/l228scope.py `breaks`, the one reading of the diff: a break whose entry,
# section or anchored definition the change touches), or every one; [(index, why)]
function l228_breaks_selected(root::AbstractString, base::AbstractString)::Vector{Tuple{Int,String}}
    local o = readchomp(`python3 -I $(joinpath(ROOT, "dev", "climb", "l228scope.py")) breaks $root $base`)   # this tree's reading, of `root`
    return [(parse(Int, first(split(l, ' '; limit = 2))), String(last(split(l, ' '; limit = 2)))) for l in split(o, '\n'; keepempty = false)]
end
# its negative: on a scratch history of two breaks, anchored in two definitions of one file and in two sections, a
# change to one definition selects its break alone, a change to a section's text that section's break, a new entry
# itself, and a change to nothing L228 reads none
function l228_breaks_negatives_missed()::Vector{String}
    local out = String[]
    local t = mktempdir()
    local g(args...) = readchomp(Cmd(`git -c user.name=l228 -c user.email=l228@localhost -c commit.gpgsign=false $args`; dir=t))
    local brk(n, anchor, sec) = "    (\"b$n\", \"dev/climb/m.py\", \"$anchor\", \"x\", $sec),\n"
    local ratchet(extra = "") = "const BOUNDED_BREAKS = (\n" * brk(1, "    return 1", 1) * brk(2, "    return 2", 2) * extra * ")\nfunction bounded_behaviour_negatives_missed() end\n"
    local files = Dict("dev/climb/m.py" => "def f():\n    return 1\n\ndef g():\n    return 2\n",
                       "test/climb_l228.py" => "root = 1\n# 1. one\nx = 1\n# 2. two\ny = 2\n",
                       "test/parity_ratchet.jl" => ratchet(), "src/x.jl" => "x = 1\n")
    g("init", "-q")
    for (f, s_) in files
        mkpath(dirname(joinpath(t, f))); write(joinpath(t, f), s_)
    end
    g("add", "-A"); g("commit", "-q", "-m", "the base"); local base = g("rev-parse", "HEAD")
    local sel() = [i for (i, _) in l228_breaks_selected(t, base)]
    for (what, f, text, want) in (("a change to g alone", "dev/climb/m.py", replace(files["dev/climb/m.py"], "return 2\n" => "return 2 + 0\n"), [2]),
                                  ("a change to section 1's text", "test/climb_l228.py", replace(files["test/climb_l228.py"], "x = 1" => "x = 11"), [1]),
                                  ("a new break", "test/parity_ratchet.jl", ratchet(brk(3, "    return 1", 2)), [3]),
                                  ("a change to src alone", "src/x.jl", "x = 2\n", Int[]))
        g("checkout", "-q", "-f", base); write(joinpath(t, f), text)
        local got = sel()
        got == want || push!(out, "L228's break selection: $what selected $got, not $want")
    end
    rm(t; recursive = true, force = true)
    return out
end
# every break's anchor matches its file once (no run: a rename, a deletion or a duplicate of an anchor is red at once,
# whichever breaks the diff selects; the RUNNER_PLANT_AT guard of 5a0644e9, for every plant)
function l228_anchor_faults(root::AbstractString = ROOT)::Vector{String}
    local out = String[]
    for (what, path, a, _, _) in BOUNDED_BREAKS
        local f = joinpath(root, path)
        local n = isfile(f) ? count(a, read(f, String)) : 0
        n == 1 || push!(out, "L228's break \"$what\": its anchor matches $path $n times, not once")
    end
    return out
end
# `selected`: the indices of BOUNDED_BREAKS to run (nothing: every one)
function bounded_behaviour_negatives_missed(selected::Union{Nothing,Vector{Int}} = nothing)::Vector{String}
    local out = l228_anchor_faults()
    local t0, c0 = time(), children_cpu()
    let t = l228_copy()
        # the tree's faults named, each line its section's (the runner prefixes `section <n>: `), the first 40: a
        # landing red here is read in one look (2026-11-15 03:11:53Z: "the tree itself reads a fault", nothing more)
        local tf = bounded_behaviour_faults(t)
        isempty(tf) || (push!(out, "L228's behaviour: the tree itself reads $(length(tf)) fault line(s), the first $(min(40, length(tf))) below");
                        append!(out, ["L228's tree: " * first(x, 400) for x in first(tf, 40)]))
        rm(t; recursive = true, force = true)
    end
    local t_tree = time() - t0
    local harness = read(joinpath(ROOT, "test", "climb_l228.py"), String)
    local cost = Dict{Int,Float64}()
    # BREAKS_AT_ONCE breaks at a time (each its own copy; a break's section is mostly a wait on a process), the faults
    # gathered in BOUNDED_BREAKS's order
    local run = selected === nothing ? collect(BOUNDED_BREAKS) : [BOUNDED_BREAKS[i] for i in selected]
    local results = asyncmap(run; ntasks = BREAKS_AT_ONCE) do (what, path, a, b, section)
        local o = String[]
        occursin(Regex("(?m)^# $(section)\\. "), harness) || return (push!(o, "L228's behaviour negative names no section of the harness: $what (section $section)"), section, 0.0)
        local t1 = time()
        local t = l228_copy()   # its own copy of exactly the harness's inputs
        local f = joinpath(t, path)
        local text = read(f, String)
        count(a, text) == 1 || return (push!(o, "L228's behaviour negative cannot plant: $what"), section, time() - t1)
        write(f, replace(text, a => b))
        isempty(bounded_behaviour_faults(t, section)) && push!(o, "L228's behaviour negative missed: $what")
        rm(t; recursive = true, force = true)
        return (o, section, time() - t1)
    end
    for (o, section, dt) in results
        append!(out, o)
        cost[section] = get(cost, section, 0.0) + dt
    end
    # the runner's own: a section that hangs (a planted sleep in what section 1 calls) is a fault naming it, within its
    # limit (WT_L228_LIMIT_S, a few seconds here), never a wait. Each runner plant edits RUNNER_PLANT_AT once or is a
    # fault naming it (2026-11-14: 13c2bee6 renamed src_target's parameter, both plants matched nothing, and the
    # unplanted section 1 read clean as if the runner had missed a hang)
    let t = l228_copy()
        local f = joinpath(t, "dev", "climb", "measure.py")
        local text = read(f, String)
        if count(RUNNER_PLANT_AT, text) != 1
            push!(out, "L228's runner negative cannot plant its hang: dev/climb/measure.py holds `$(strip(RUNNER_PLANT_AT))` $(count(RUNNER_PLANT_AT, text)) times, not once")
        else
            write(f, replace(text, RUNNER_PLANT_AT => RUNNER_PLANT_AT * "    __import__(\"time\").sleep(600)\n"))
            local t1 = time()
            local v = withenv(() -> bounded_behaviour_faults(t, 1), "WT_L228_LIMIT_S" => "3")
            any(x -> occursin("section 1 passed its limit of 3 s", x), v) && time() - t1 < 30 ||
                push!(out, "L228's runner: a hang planted in section 1 read $(first(v, 2)) after $(round(time() - t1; digits = 1)) s, not section 1 past its limit")
        end
        rm(t; recursive = true, force = true)
    end
    local total, cpu = time() - t0, children_cpu() - c0
    println("    L228's harness: the tree $(round(t_tree; digits = 1)) s, ", selected === nothing ? "its $(length(BOUNDED_BREAKS)) breaks " :
            "$(length(run)) of its $(length(BOUNDED_BREAKS)) breaks (the diff's; every one at the sweep after the landing) ",
            "$(round(total - t_tree; digits = 1)) s, $(BREAKS_AT_ONCE) at a time (their summed seconds: ", join(("section $k $(round(v; digits = 1)) s" for (k, v) in sort(collect(cost))), ", "),
            "): $(round(total; digits = 1)) s of wall, $(round(cpu; digits = 1)) CPU-seconds of a budget of $(L228_CPU_BUDGET_S)")
    append!(out, l228_cpu_fault(cpu, L228_CPU_BUDGET_S))
    # the budget's own: a section that burns CPU (a planted busy loop in what section 1 calls, 4 CPU-seconds) reads past a
    # budget of 2 through the same measure and comparison
    let t = l228_copy()
        local f = joinpath(t, "dev", "climb", "measure.py")
        local text = read(f, String)
        if count(RUNNER_PLANT_AT, text) != 1
            push!(out, "L228's CPU budget negative cannot plant its burn: dev/climb/measure.py holds `$(strip(RUNNER_PLANT_AT))` $(count(RUNNER_PLANT_AT, text)) times, not once")
        else
            write(f, replace(text, RUNNER_PLANT_AT =>
                RUNNER_PLANT_AT * "    _t = __import__(\"time\").process_time()\n    while __import__(\"time\").process_time() - _t < 4:\n        pass\n"))
            local c1 = children_cpu()
            bounded_behaviour_faults(t, 1)
            local burnt = children_cpu() - c1
            burnt >= 3.5 && !isempty(l228_cpu_fault(burnt, 2.0)) ||
                push!(out, "L228's CPU budget: a section burning 4 CPU-seconds read $(round(burnt; digits = 1)) and did not pass a budget of 2")
        end
        rm(t; recursive = true, force = true)
    end
    return out
end
bounded_code() = Pair{String,String}[f => read(joinpath(ROOT, f), String)
    for f in split(readchomp(Cmd(`git ls-files -- '*.sh' '*.py' '*.jl' '*.toml' '*.yml'`; dir=ROOT)), '\n')
    if !isempty(f) && f != "test/parity_ratchet.jl" && isfile(joinpath(ROOT, f))]
# its negative: the real texts answer nothing, and each planted break is named
function bounded_check_negatives_missed()::Vector{String}
    local c = read(joinpath(ROOT, "dev", "check.sh"), String)
    local d = read(joinpath(ROOT, "dev", "climb", "door.py"), String)
    local k = read(joinpath(ROOT, "dev", "climb", "defaults.py"), String)
    local l = read(joinpath(ROOT, "dev", "climb", "lander.py"), String)
    local m = read(joinpath(ROOT, "dev", "climb", "measure.py"), String)
    local plain = Pair{String,String}["x.sh" => "echo hi\n"]
    local out = String[]
    isempty(bounded_check_faults(c, d, k, plain, l, m)) || push!(out, "L228's negative: the real texts read a fault")
    for (what, ll, mm) in (
            ("a landing recorded \"all\"", replace(l, "src_ran(full, ran, \"landing\")" => "src_ran(full, \"all\", \"landing\")"), m),
            ("no list guard on a green record", l, replace(m, "if not isinstance(files, list):" => "if False:")),
            ("a fix-first cleared unrun", replace(l, "not set(f.get(\"tests\", [])) <= set(ran or [])" => "False"), m),
            ("the ship event without its target", replace(l, "target=(src_set_ or {}).get(\"target\")" => "target=None"), m))
        isempty(bounded_check_faults(c, d, k, plain, ll, mm)) && push!(out, "L228's negative missed: $what")
    end
    for (what, cc, dd, kk, code) in (
            ("no refusal without a set", replace(c, "set_ok || exit 1" => "set_ok || true"), d, k, plain),
            ("a writable set admitted", replace(c, "[ -w \"\$WT_SRC_SET\" ] &&" => "false &&"), d, k, plain),
            ("another HEAD's set admitted", replace(c, "\"\$(git rev-parse HEAD)\"" => "\"x\""), d, k, plain),
            ("shards not given the set", replace(c, "WT_SRC_SET=\"\$WT_SRC_SET\" " => ""), d, k, plain),
            ("the door's set from elsewhere", c, replace(d, "WT_SRC_SET=f\"{d}/src-set.txt\"" => "WT_SRC_SET=\"/tmp/set\""), k, plain),
            ("the cost table written again", c, d, k, Pair{String,String}["dev/x.sh" => "cp a \"\$common/wt-src-instr.tsv\"\n"]),
            ("a hand-set target back in the defaults", c, d, replace(k, "\"src_margin_checks\": 10," => "\"src_margin_checks\": 10, \"src_path_target_s\": 115,"), plain),
            ("a margin key past its band", c, d, replace(k, "\"src_margin_min_s\": 10" => "\"src_margin_min_s\": 5"), plain),
            ("a hand-set target named in code", c, d, k, Pair{String,String}["dev/x.py" => "t = cfg()[\"src_path_target_s\"]\n"]),
            ("a key gone", c, d, replace(k, "\"src_unverified_max\"" => "\"src_unverified_maxx\""), plain),
            ("a second copy of the live door's root", c, d, k, Pair{String,String}["dev/climb/x.py" => "LIVE = \"/Users/Shared/wt-climb\"\n"]),
            ("the harness's red line for every check", replace(c, "  none) band=\$D14_RED;;" => "  none) band=\$D14_RED_HARNESS;;"), d, k, plain),
            ("the judged line on one red line", replace(c, "[ \$path -gt \$band ] &&" => "[ \$path -gt \$D14_RED_HARNESS ] &&"), d, k, plain),
            ("the ratchet not told where its scope goes", replace(c, "WT_L228_SCOPE=\"\$PWD/.wtd/l228-scope\" " => ""), d, k, plain),
            ("shards run on an empty set", replace(c, "|| RUN_SHARDS=0" => "|| true"), d, k, plain),
            ("an empty set's records read", replace(c, "[ \"\$RUN_SHARDS\" -eq 0 ] || { SRC_VOID_OUT=" => "true && { SRC_VOID_OUT="), d, k, plain))
        isempty(bounded_check_faults(cc, dd, kk, code, l, m)) && push!(out, "L228's negative missed: $what")
    end
    return out
end

# ---- L227: a removed test is named (the Removes-test rule, A33E1; dev/CHARTER.md C10) -------------
# the corpora whose cases a change may remove only by name: their case keys by corpus_case_keys
const REMOVAL_CORPORA = ("test/smoke_corpus.jl", "test/probe_corpus.jl")

# the removals a message does not name: `deleted` the test files the change deletes, `cases` each
# corpus's removed case keys (corpus => keys), `emptied` the corpora the change leaves with no case or
# deletes; `<corpus>:*` or the corpus's path names its cases only when it is emptied, so a blanket
# never hides one dropped case among kept ones (audit 34)
function unnamed_removals(msg::AbstractString, deleted::AbstractVector{<:AbstractString},
                          cases::AbstractDict{String,<:AbstractSet{String}},
                          emptied::AbstractSet{String}=Set{String}())::Vector{String}
    local named = Set{String}()
    for m in eachmatch(r"^Removes-test: (\S+) (?:—|--) \S.*$"m, msg)
        push!(named, m[1])
    end
    local out = String[f for f in deleted if !(f in named)]
    for (corpus, ks) in cases, k in sort!(collect(ks))
        local what = corpus * ":" * k
        what in named || (corpus in emptied && ((corpus * ":*") in named || corpus in named)) || push!(out, what)
    end
    return out
end

# the removals of the commits from `base` (its merge base with HEAD) to HEAD in the repository at
# `root` that their messages do not name, a sentence each; `base` the commit the change is measured
# from (dev/check.sh's CHECK_BASE: its parent for each commit dev/ship.sh lands)
function removals_unnamed(root::AbstractString, base::AbstractString)::Vector{String}
    local git(args...) = readchomp(`git -C $root $args`)
    local has(rev, f) = success(pipeline(`git -C $root cat-file -e $rev:$f`; stderr = devnull))
    success(pipeline(`git -C $root rev-parse --verify -q $base^\{commit\}`; stdout = devnull, stderr = devnull)) ||
        return ["the change's base $base names no commit: its removals cannot be read (CHECK_BASE)"]
    local mb = git("merge-base", base, "HEAD")
    local msg = git("log", "--format=%B", "$mb..HEAD")
    # a file git finds moved with at most a tenth of it changed is kept, not removed (a move of the
    # src tests into test/src/); a rewrite past that reads as a deletion and must be named
    local deleted = String.(split(git("diff", "--name-only", "--find-renames=90%", "--diff-filter=D", mb, "HEAD", "--", "test"), '\n'; keepempty = false))
    local cases = Dict{String,Set{String}}(); local emptied = Set{String}()
    for c in REMOVAL_CORPORA
        has(mb, c) || continue
        local keys(t) = c == "test/smoke_corpus.jl" ? Set{String}("$g/$k" for (_, g, k) in _corpus_loader().registered(t)) : corpus_case_keys(t)
        local now = has("HEAD", c) ? keys(git("show", "HEAD:$c")) : Set{String}()
        cases[c] = setdiff(keys(git("show", "$mb:$c")), now)
        isempty(now) && push!(emptied, c)
    end
    return ["the change removes $w and its message does not name it: add `Removes-test: $w — <reason>`"
            for w in unnamed_removals(msg, deleted, cases, emptied)]
end

# L227's negative test: planted messages and removals, and a scratch repository, answer as stated
function removals_negatives_missed()::Vector{String}
    local out = String[]
    local none_ = Dict{String,Set{String}}()
    local lost = Dict("test/smoke_corpus.jl" => Set(["num/mul"]))
    local f = "test/old.jl"
    count(!, [unnamed_removals("x", [f], none_) == [f],
              isempty(unnamed_removals("x\nRemoves-test: $f — its cases moved into the ratchet\n", [f], none_)),
              unnamed_removals("Removes-test: $f — \n", [f], none_) == [f],
              isempty(unnamed_removals("Removes-test: test/smoke_corpus.jl:num/mul — WT1-only\n", String[], lost)),
              isempty(unnamed_removals("Removes-test: test/smoke_corpus.jl:* — the legacy lane runs them\n", String[], lost, Set(["test/smoke_corpus.jl"]))),
              unnamed_removals("Removes-test: test/smoke_corpus.jl:* — a blanket over kept cases\n", String[], lost) == ["test/smoke_corpus.jl:num/mul"],
              unnamed_removals("Removes-test: test/smoke_corpus.jl:num/add — another case\n", String[], lost) == ["test/smoke_corpus.jl:num/mul"]]) == 0 ||
        push!(out, "negative missed: a planted message's removals")
    # a scratch repository: a case and a test file removed with no line, then named
    mktempdir() do t
        local g = (args...) -> Base.run(pipeline(`git -C $t -c user.email=l@l -c user.name=l -c commit.gpgsign=false $args`; stdout = devnull, stderr = devnull))
        g("init", "-q"); mkpath(joinpath(t, "test"))
        local corpus = joinpath(t, "test", "smoke_corpus.jl")
        write(corpus, "_g(\"num\", Any[\n    (\"add\", +, 1, 2),\n    (\"mul\", *, 1, 2),\n])\n")
        write(joinpath(t, "test", "old.jl"), "1\n"); g("add", "test"); g("commit", "-qm", "c0")
        local c0 = readchomp(`git -C $t rev-parse HEAD`)
        write(corpus, "_g(\"num\", Any[\n    (\"add\", +, 1, 2),\n])\n"); g("rm", "-q", "test/old.jl"); g("commit", "-qam", "drop")
        length(removals_unnamed(t, c0)) == 2 || push!(out, "negative missed: a dropped case and a deleted file, unnamed")
        g("commit", "-q", "--amend", "-m", "drop\n\nRemoves-test: test/smoke_corpus.jl:num/mul — moved\nRemoves-test: test/old.jl — gone")
        isempty(removals_unnamed(t, c0)) || push!(out, "negative missed: the same removals, named")
        isempty(removals_unnamed(t, "HEAD")) || push!(out, "negative missed: a change with no removal")
        length(removals_unnamed(t, "nosuchref")) == 1 || push!(out, "negative missed: a base that names no commit")
        # a moved test file is kept; the same move with its body replaced is a removal
        write(joinpath(t, "test", "kept.jl"), join(("@test $i == $i" for i in 1:40), "\n")); g("add", "test"); g("commit", "-qm", "k")
        local c1 = readchomp(`git -C $t rev-parse HEAD`)
        mkpath(joinpath(t, "test", "src")); g("mv", "test/kept.jl", "test/src/kept.jl"); g("commit", "-qm", "move")
        isempty(removals_unnamed(t, c1)) || push!(out, "negative missed: a test file moved, not removed")
        write(joinpath(t, "test", "src", "kept.jl"), "@test true\n"); g("commit", "-qam", "gut")
        length(removals_unnamed(t, c1)) == 1 || push!(out, "negative missed: a test file moved and its body replaced")
    end
    return out
end

# ---- L227, its third part: the D45 debt list only shrinks (A66E2, dev/LEDGER.md D20) ---------------------
# dev/quarantine_unpinned.txt names each @quarantine whose reason pins no source; the load refuses a line
# naming a definition pinned or gone, and here a change from `base` (its merge base with HEAD) in the
# repository at `root` that adds a line, comments and blank lines aside, is refused outright: a new
# unpinned definition pins its source, never joins the list
const DEBT_LIST = "dev/quarantine_unpinned.txt"
function debt_lines_added(root::AbstractString, base::AbstractString)::Vector{String}
    local has(rev) = success(pipeline(`git -C $root cat-file -e $rev:$DEBT_LIST`; stderr = devnull))
    success(pipeline(`git -C $root rev-parse --verify -q $base^\{commit\}`; stdout = devnull, stderr = devnull)) ||
        return ["the change's base $base names no commit: $DEBT_LIST's additions cannot be read (CHECK_BASE)"]
    local mb = readchomp(`git -C $root merge-base $base HEAD`)
    local lines(rev) = has(rev) ? String[strip(l) for l in split(readchomp(`git -C $root show $rev:$DEBT_LIST`), '\n')
                                          if !isempty(strip(l)) && !startswith(strip(l), "#")] : String[]
    local before = Dict{String,Int}()
    foreach(l -> before[l] = get(before, l, 0) + 1, lines(mb))
    local out = String[]
    for l in lines("HEAD")
        get(before, l, 0) > 0 ? (before[l] -= 1) :
            push!(out, "the change adds `$l` to $DEBT_LIST, which only shrinks: pin its source (a resolving anchor or precedent) instead")
    end
    return out
end

# the no-counterpart list (dev/quarantine_no_counterpart.txt, A90E1) only shrinks too, by its keys (a reason
# reworded is no addition): a key the merge base's list does not hold is refused, unless no commit of the base's
# history ever held the file, the change that creates it (so a deleted list never returns with new lines), or
# the lead admitted exactly the keys it adds (A92E1): a line `admit:<hash> <note>` in the common dir's git-ignored
# wt-no-counterpart-admit, <hash> dev/no_counterpart_spend.sh's of the added keys, and no `used:<hash>` line,
# which the landing that adds them appends (dev/ship.sh's landed hook), so an admission admits one landing
const EXEMPT_LIST = "dev/quarantine_no_counterpart.txt"
function exempt_lines_added(root::AbstractString, base::AbstractString)::Vector{String}
    success(pipeline(`git -C $root rev-parse --verify -q $base^\{commit\}`; stdout = devnull, stderr = devnull)) ||
        return ["the change's base $base names no commit: $EXEMPT_LIST's additions cannot be read (CHECK_BASE)"]
    local mb = readchomp(`git -C $root merge-base $base HEAD`)
    isempty(readchomp(`git -C $root log -1 --format=%H $mb -- $EXEMPT_LIST`)) && return String[]
    local has(rev) = success(pipeline(`git -C $root cat-file -e $rev:$EXEMPT_LIST`; stderr = devnull))
    local keys(rev) = has(rev) ? String[strip(first(split(strip(l), " — "; limit = 2))) for l in split(readchomp(`git -C $root show $rev:$EXEMPT_LIST`), '\n')
                                         if !isempty(strip(l)) && !startswith(strip(l), "#")] : String[]
    local before = Dict{String,Int}()
    foreach(k -> before[k] = get(before, k, 0) + 1, keys(mb))
    local out = String[]
    for k in keys("HEAD")
        get(before, k, 0) > 0 ? (before[k] -= 1) :
            push!(out, "the change adds `$k` to $EXEMPT_LIST, which only shrinks once it exists: pin its source instead")
    end
    isempty(out) && return out
    # an admission of exactly these keys, unspent
    local h = readchomp(Cmd(`bash dev/no_counterpart_spend.sh hash $mb HEAD`; dir = root))
    local adm = joinpath(readchomp(`git -C $root rev-parse --path-format=absolute --git-common-dir`), "wt-no-counterpart-admit")
    local alines = isfile(adm) ? readlines(adm) : String[]
    local admitted = any(l -> startswith(l, "admit:$h ") || l == "admit:$h", alines)
    local spent = any(l -> startswith(l, "used:$h "), alines)
    admitted && !spent && return String[]
    return [x * (spent ? " (its admission $h is spent)" : " (no admission names exactly the keys it adds, $h)") for x in out]
end

# each debt-listed definition of a source file's text, by its debt key, to its definition as Julia's parser
# reads it, line numbers dropped: every `@quarantine` the file writes, keyed as the load keys it
# (_quarantine_key, over _defines' names and _identity's signature), so a change of whitespace or comments
# alone reads the same; packages.jl's generated import blocks are dev/skeleton.jl's (L210 regenerates and
# compares exactly them), never a lane's rewrite of its modules, so each block between its markers is blanked
# before the parse (a regenerated block rewrites no body) and every line outside one stays the module's body
const GENERATED_IMPORTS_RX = r"# ---- (\w+)'s imports, written by dev/skeleton\.jl write ----\n(?s:.*?)# ---- end of \1's imports ----"
function quarantine_bodies(wt::Module, file::AbstractString, text::AbstractString)::Dict{String,String}
    file == "julia/packages.jl" && (text = replace(text, GENERATED_IMPORTS_RX => s -> replace(s, r"[^\n]" => " ")))
    # a nested @quarantine's pin (1.K: pin"…" or `unpinned`) is how its source is written, never its owner's
    # body: a body reads a nested definition in the old form, so the migration rewrites no body
    local isq(x) = Meta.isexpr(x, :macrocall) && (x.args[1] === Symbol("@quarantine") || (x.args[1] isa GlobalRef && x.args[1].name === Symbol("@quarantine")))
    local unlined(x) = x isa LineNumberNode ? nothing :
        isq(x) && length(x.args) == 6 ? Expr(:macrocall, x.args[1], nothing, Any[unlined(a) for a in x.args[4:end]]...) :
        x isa Expr ? Expr(x.head, Any[unlined(a) for a in x.args]...) : x
    local found = Any[]
    local walk(x) = if Meta.isexpr(x, :macrocall) && (x.args[1] === Symbol("@quarantine") ||
                                                       (x.args[1] isa GlobalRef && x.args[1].name === Symbol("@quarantine")))
        push!(found, (x.args[2], x.args[end-1], x.args[end]))
    elseif x isa Expr
        foreach(walk, x.args)
    end
    walk(Meta.parseall(text; filename = file))
    local m = Module(:DebtBodies)
    local call(f, args...) = Base.invokelatest(getfield(wt, f), args...)
    local entries = [(file = Symbol(joinpath("/src", file)), mod = m, api = string(api),
                      names = first(call(:_defines, def, src)), identity = call(:_identity, m, def, src), def = def)
                     for (src, api, def) in found]
    local count = Dict{String,Int}()
    foreach(e -> (k = call(:_quarantine_key, e, "/src"); count[k] = get(count, k, 0) + 1), entries)
    return Dict{String,String}(call(:_quarantine_key, e, "/src", count) => string(unlined(e.def)) for e in entries)
end

# the pin tables, whose rows are the pinned files themselves (no source pins a table of pins), an exact
# allowlist until 1.K's construction removes the debt list (D20, the lead's ruling): a change that only adds
# rows to one is no rewrite of it; any other change is
const PIN_TABLES = ("julia/parity.jl JULIA_FILES", "julia/parity.jl LLVM_FILES", "julia/parity.jl DART_FILES")
function pin_rows_added(key::AbstractString, before::AbstractString, after::AbstractString)::Bool
    key in PIN_TABLES || return false
    local rows(t) = (local e = Meta.parse(t); local v = Meta.isexpr(e, :const) ? e.args[1].args[2] : nothing;
                     Meta.isexpr(v, :tuple) && all(x -> x isa String, v.args) ? String[v.args...] : nothing)
    local b, a = rows(before), rows(after)
    return b !== nothing && a !== nothing && issubset(b, a) && b == filter(in(Set(b)), a)
end

# the debt-listed definitions a change from `base` (its merge base with HEAD) in the repository at `root`
# rewrites while leaving their lines in the list, a sentence each (the lead's ruling, from the monitor, R1:
# the commit that changes a debt-listed body owns it, pins it and deletes its line)
function debt_bodies_changed(root::AbstractString, base::AbstractString)::Vector{String}
    success(pipeline(`git -C $root rev-parse --verify -q $base^\{commit\}`; stdout = devnull, stderr = devnull)) ||
        return ["the change's base $base names no commit: the debt-listed bodies it changes cannot be read (CHECK_BASE)"]
    local wt = Base.require(Base.PkgId(Base.UUID("9f3a1415-1112-405b-ae89-c61daf9872bd"), "WasmTarget"))
    local mb = readchomp(`git -C $root merge-base $base HEAD`)
    local has(rev, f) = success(pipeline(`git -C $root cat-file -e $rev:$f`; stderr = devnull))
    has("HEAD", DEBT_LIST) || return String[]
    local listed = Set(String[strip(l) for l in split(readchomp(`git -C $root show HEAD:$DEBT_LIST`), '\n') if !isempty(strip(l)) && !startswith(strip(l), "#")])
    local out = String[]
    for f in split(readchomp(`git -C $root diff --name-only $mb HEAD -- src`), '\n'; keepempty = false)
        endswith(f, ".jl") && has(mb, f) && has("HEAD", f) || continue
        local rel = f[length("src/")+1:end]
        local before = quarantine_bodies(wt, rel, readchomp(`git -C $root show $mb:$f`))
        local after = quarantine_bodies(wt, rel, readchomp(`git -C $root show HEAD:$f`))
        for (k, body) in after
            k in listed && haskey(before, k) && before[k] != body && !pin_rows_added(k, before[k], body) &&
                push!(out, "the change rewrites the debt-listed $k and leaves its line in $DEBT_LIST: pin its source and delete the line")
        end
    end
    return out
end

function debt_negatives_missed()::Vector{String}
    local out = String[]
    mktempdir() do t
        local g = (args...) -> Base.run(pipeline(`git -C $t -c user.email=l@l -c user.name=l -c commit.gpgsign=false $args`; stdout = devnull, stderr = devnull))
        g("init", "-q"); mkpath(joinpath(t, "dev"))
        local f = joinpath(t, DEBT_LIST)
        write(f, "# the list\njulia/a.jl f\njulia/a.jl g(x::Int)\n"); g("add", "dev"); g("commit", "-qm", "c0")
        local c0 = readchomp(`git -C $t rev-parse HEAD`)
        isempty(debt_lines_added(t, "HEAD")) || push!(out, "negative missed: a change that leaves the debt list alone")
        write(f, "# the list, reworded\n\njulia/a.jl g(x::Int)\n"); g("commit", "-qam", "shrink")
        isempty(debt_lines_added(t, c0)) || push!(out, "negative missed: a debt line deleted and a comment reworded")
        write(f, "# the list\njulia/a.jl g(x::Int)\njulia/a.jl g(x::String)\n"); g("commit", "-qam", "trade")
        length(debt_lines_added(t, c0)) == 1 || push!(out, "negative missed: a debt line added as another is deleted passes")
        write(f, "# the list\njulia/a.jl f\njulia/a.jl f\njulia/a.jl g(x::Int)\n"); g("commit", "-qam", "twice")
        length(debt_lines_added(t, c0)) == 1 || push!(out, "negative missed: a debt line written a second time passes")
        length(debt_lines_added(t, "nosuchref")) == 1 || push!(out, "negative missed: a base that names no commit")
        # a debt-listed body rewritten: refused while its line stays, passed once pinned with its line deleted,
        # and a change of whitespace alone no rewrite
        mkpath(joinpath(t, "src", "julia"))
        local q = joinpath(t, "src", "julia", "q.jl")
        write(q, "@quarantine \"Julia's vectors\" Base.Vector qf(x::Vector{Int}) = x\n")
        write(f, "# the list\njulia/q.jl qf\n"); g("add", "-A"); g("commit", "-qm", "q0")
        local q0 = readchomp(`git -C $t rev-parse HEAD`)
        write(q, "@quarantine \"Julia's vectors\" Base.Vector qf(x::Vector{Int})   =   x   # spaced\n"); g("commit", "-qam", "spaces")
        isempty(debt_bodies_changed(t, q0)) || push!(out, "negative missed: a debt-listed definition re-spaced reads as rewritten")
        write(q, "@quarantine \"Julia's vectors\" Base.Vector qf(x::Vector{Int}) = reverse(x)\n"); g("commit", "-qam", "rewrite")
        length(debt_bodies_changed(t, q0)) == 1 || push!(out, "negative missed: a debt-listed body rewritten with its line kept passes")
        write(q, "@quarantine \"Julia's vectors, as dart2wasm/lib/translator.dart:1 Translator\" Base.Vector qf(x::Vector{Int}) = reverse(x)\n")
        write(f, "# the list\n"); g("commit", "-qam", "pinned")
        isempty(debt_bodies_changed(t, q0)) || push!(out, "negative missed: a debt-listed body rewritten, pinned and its line deleted, is refused")
        # a debt-listed module of packages.jl: its regenerated block (between the markers L210 compares) rewrites no
        # body; a hand line in it, and a hand import outside the block, each do
        local pkj = joinpath(t, "src", "julia", "packages.jl")
        local pm(block, rest = "") = "@quarantine \"Julia's modules\" Core.Module module PM\n# ---- PM's imports, written by dev/skeleton.jl write ----\n" *
            block * "# ---- end of PM's imports ----\n" * rest * "end\n"
        write(pkj, pm("import ..a\n"))
        write(f, "# the list\njulia/packages.jl PM\n"); g("add", "-A"); g("commit", "-qm", "p0")
        local p0 = readchomp(`git -C $t rev-parse HEAD`)
        write(pkj, pm("import ..a, ..b\nimport Base: c\n")); g("commit", "-qam", "regen")
        isempty(debt_bodies_changed(t, p0)) || push!(out, "negative missed: a debt-listed module of packages.jl whose generated block changed reads as rewritten")
        write(pkj, pm("import ..a\n", "f() = 1\n")); g("commit", "-qam", "hand")
        length(debt_bodies_changed(t, p0)) == 1 || push!(out, "negative missed: a debt-listed module of packages.jl rewritten by hand passes")
        write(pkj, pm("import ..a\n", "import ..b\n")); g("commit", "-qam", "outside")
        length(debt_bodies_changed(t, p0)) == 1 || push!(out, "negative missed: a hand import outside the generated block of a debt-listed module passes")
        # a nested @quarantine rewritten in the pin form (1.K) rewrites no body of its debt-listed owner
        write(pkj, pm("import ..a\n", "@quarantine \"inner\" Core.Module module Q\nend\n")); write(f, "# the list\njulia/packages.jl PM\n"); g("add", "-A"); g("commit", "-qam", "nest")
        local p2 = readchomp(`git -C $t rev-parse HEAD`)
        write(pkj, pm("import ..a\n", "@quarantine unpinned \"inner\" Core.Module module Q\nend\n")); g("commit", "-qam", "pinform")
        isempty(debt_bodies_changed(t, p2)) || push!(out, "negative missed: a nested @quarantine written in the pin form reads as its owner's rewrite")
        # a pin table's rows added is no rewrite; a row removed is
        pin_rows_added("julia/parity.jl JULIA_FILES", "const JULIA_FILES::Tuple{Vararg{String}} = (\"a\", \"b\")",
                       "const JULIA_FILES::Tuple{Vararg{String}} = (\"a\", \"b\", \"c\")") ||
            push!(out, "negative missed: a row added to a pin table reads as a rewrite")
        pin_rows_added("julia/parity.jl JULIA_FILES", "const JULIA_FILES::Tuple{Vararg{String}} = (\"a\", \"b\")",
                       "const JULIA_FILES::Tuple{Vararg{String}} = (\"a\", \"c\")") &&
            push!(out, "negative missed: a row removed from a pin table passes as an addition")
        pin_rows_added("julia/parity.jl SRC", "const SRC = (\"a\",)", "const SRC = (\"a\", \"b\")") &&
            push!(out, "negative missed: a definition outside the pin tables passes as a pin table's addition")
        # the no-counterpart list (A90E1): its creation passes; once it exists a key added is refused, a reason
        # reworded passes, and a list deleted never returns with a new key
        local x = joinpath(t, EXEMPT_LIST)
        # a refused addition's admission is read by the spend step's hash, the one definition of it
        cp(joinpath(ROOT, "dev", "no_counterpart_spend.sh"), joinpath(t, "dev", "no_counterpart_spend.sh"); force = true)
        local e0 = readchomp(`git -C $t rev-parse HEAD`)
        write(x, "# none\njulia/a.jl f — WasmTarget's own format\n"); g("add", "-A"); g("commit", "-qm", "x0")
        isempty(exempt_lines_added(t, e0)) || push!(out, "negative missed: the change creating the no-counterpart list is refused")
        local x0 = readchomp(`git -C $t rev-parse HEAD`)
        write(x, "# none\njulia/a.jl f — WasmTarget's own format, reworded\n"); g("commit", "-qam", "reword")
        isempty(exempt_lines_added(t, x0)) || push!(out, "negative missed: a no-counterpart reason reworded reads as an addition")
        write(x, "# none\njulia/a.jl f — WasmTarget's own format\njulia/a.jl g — another\n"); g("commit", "-qam", "grow")
        length(exempt_lines_added(t, x0)) == 1 || push!(out, "negative missed: a key added to the no-counterpart list passes")
        # an admission (A92E1): the hash of exactly the added keys, unspent, admits them; one key more, one fewer, a
        # key reworded and a spent admission each refused. The spend step appends `used:` for a landing that added
        # keys, and nothing for one that added none
        local adm = joinpath(t, ".git", "wt-no-counterpart-admit")
        local hof(ks) = readchomp(pipeline(Cmd(`git hash-object --stdin`; dir = t); stdin = IOBuffer(join(sort(ks), "\n") * "\n")))
        local hgk = hof(["julia/a.jl g", "julia/a.jl k"])
        write(adm, "admit:$hgk the lead, A92E1\n")
        local with(extra) = (write(x, "# none\njulia/a.jl f — WasmTarget's own format\n" * join(("$k — its reason\n" for k in extra))); g("commit", "-qam", "admit"); exempt_lines_added(t, x0))
        isempty(with(["julia/a.jl g", "julia/a.jl k"])) || push!(out, "negative missed: the admitted keys, exactly, are refused")
        isempty(with(["julia/a.jl g", "julia/a.jl k", "julia/a.jl m"])) && push!(out, "negative missed: one key more than the admission names passes")
        isempty(with(["julia/a.jl g"])) && push!(out, "negative missed: one key fewer than the admission names passes")
        isempty(with(["julia/a.jl g", "julia/a.jl k2"])) && push!(out, "negative missed: a key reworded from the admission's passes")
        open(io -> println(io, "used:$hgk 0000000"), adm, "a")
        isempty(with(["julia/a.jl g", "julia/a.jl k"])) && push!(out, "negative missed: a spent admission admits a second landing")
        write(adm, "admit:$hgk the lead, A92E1\n")
        local spend() = Base.run(pipeline(Cmd(`bash dev/no_counterpart_spend.sh`; dir = t); stdout = devnull, stderr = devnull))
        with(String[]); with(["julia/a.jl g", "julia/a.jl k"]); spend()
        any(l -> l == "used:$hgk " * readchomp(`git -C $t rev-parse HEAD`), readlines(adm)) || push!(out, "negative missed: a landing that added admitted keys spends nothing")
        local before_spend = read(adm, String)
        write(x, "# none, reworded\njulia/a.jl f — WasmTarget's own format\njulia/a.jl g — its reason\njulia/a.jl k — its reason\n"); g("commit", "-qam", "reword2"); spend()
        read(adm, String) == before_spend || push!(out, "negative missed: a landing that added no key appends to the admissions")
        g("rm", "-q", EXEMPT_LIST); g("commit", "-qm", "gone")
        local x1 = readchomp(`git -C $t rev-parse HEAD`)
        write(x, "julia/a.jl h — returned\n"); g("add", "-A"); g("commit", "-qm", "back")
        length(exempt_lines_added(t, x1)) == 1 || push!(out, "negative missed: a deleted no-counterpart list returning with a new key passes")
    end
    return out
end

# ---- L227, its fourth part: a model's claims are never weakened unnamed (A69E2, dev/LEDGER.md D11) -------
# a TLC cfg's section keywords, TLC's own list (a constant may be named in capitals)
const CFG_KEYWORDS = ("SPECIFICATION", "INIT", "NEXT", "CONSTANT", "CONSTANTS", "INVARIANT", "INVARIANTS", "PROPERTY",
    "PROPERTIES", "CHECK_DEADLOCK", "SYMMETRY", "VIEW", "CONSTRAINT", "CONSTRAINTS", "ACTION_CONSTRAINT",
    "ACTION_CONSTRAINTS", "ALIAS", "POSTCONDITION")
# a TLC cfg's claims: the names its INVARIANT(S) and PROPERTY(IES) sections list, comments aside
function cfg_claims(text::AbstractString)::Set{String}
    local out = Set{String}()
    local section = false
    for raw in split(text, '\n')
        local l = strip(replace(raw, r"\\\*.*$" => ""))
        isempty(l) && continue
        local w = split(l)
        if w[1] in CFG_KEYWORDS
            section = w[1] in ("INVARIANT", "INVARIANTS", "PROPERTY", "PROPERTIES")
            section && foreach(x -> push!(out, x), w[2:end])
        elseif section
            foreach(x -> push!(out, x), w)
        end
    end
    return out
end

# the `Invariant-dropped: <Name> — carried by <NewName>` and `… — moot: <reason>` lines of `msg`, by name:
# the successor named, or `moot: <reason>` (a name has no space, so the two never meet)
function invariant_drop_lines(msg::AbstractString)::Dict{String,String}
    local out = Dict{String,String}()
    for m in eachmatch(r"^Invariant-dropped: (\S+) — (?:carried by (\S+)|(moot: \S.*))$"m, msg)
        out[m[1]] = something(m[2], m[3])
    end
    return out
end
moot_line(x::AbstractString)::Bool = startswith(x, "moot: ")

# the claims a change from `base` (its merge base with HEAD) in the repository at `root` drops from a
# dev/formal MC*.cfg, and the Broken cfgs it removes, that its messages do not name, a sentence each: a
# dropped name is carried by a successor its cfg lists at HEAD, or moot for a stated reason; a removed
# Broken cfg the same, by its name, its successor a cfg at HEAD
# a TLA+ module's operator definitions, by name, each its text with comments dropped and each run of whitespace
# collapsed to one space (identifiers keep their boundaries): a definition starts at column 0 with `Name ==` or
# `Name(args) ==` and runs to the next one at column 0
function tla_definitions(text::AbstractString)::Dict{String,String}
    local out = Dict{String,String}()
    local name = nothing
    local body = IOBuffer()
    local flush() = name === nothing || (out[name] = strip(replace(String(take!(body)), r"\s+" => " ")))
    for raw in split(replace(text, r"\(\*.*?\*\)"s => ""), '\n')
        local l = replace(raw, r"\\\*.*$" => "")
        local m = match(r"^([A-Za-z_][A-Za-z0-9_]*)\s*(?:\([^)]*\))?\s*==", l)
        if m !== nothing
            flush(); name = String(m[1]); print(body, l)
        elseif !isempty(l) && !isspace(l[1])
            flush(); name = nothing
        elseif name !== nothing
            print(body, l)
        end
    end
    flush()
    return out
end

# a TLA+ module's operator definitions, by name, each its body (the text past `==`) as a tree whose leaves are
# tokens with their line and column, comments dropped: tla_definitions' split, kept in place so that a junction
# list's bullets are read by their columns, as TLA+ reads them. A bracket pair is a :group (its opener kept), and
# a bullet list a :junction of items; a bullet is a `/\` or `\/` that opens a sequence or its line
const TLA_TOKEN = r"<=>|=>|~>|\|->|->|<=|>=|=<|==|\\/|/\\|\[\]|<>|<<|>>|\\[A-Za-z]+|[A-Za-z_][A-Za-z0-9_]*|\d+|\"(?:[^\"\\]|\\.)*\"|\S"
const TLA_CLOSER = Dict("(" => ")", "[" => "]", "{" => "}", "<<" => ">>")
function tla_formulas(text::AbstractString)::Dict{String,Vector{Any}}
    local toks = Dict{String,Vector{NamedTuple{(:s, :line, :col),Tuple{String,Int,Int}}}}()
    local name = nothing
    for (ln, raw) in enumerate(split(replace(text, r"\(\*.*?\*\)"s => s -> replace(s, r"[^\n]" => " ")), '\n'))
        local l = replace(raw, r"\\\*.*$" => "")
        local m = match(r"^([A-Za-z_][A-Za-z0-9_]*)\s*(?:\([^)]*\))?\s*==", l)
        local from = 1
        if m !== nothing
            name = String(m[1]); toks[name] = []; from = length(m.match) + 1
        elseif !isempty(l) && !isspace(l[1])
            name = nothing
        end
        name === nothing && continue
        for t in eachmatch(TLA_TOKEN, l)
            t.offset >= from && push!(toks[name], (s = String(t.match), line = ln, col = t.offset))
        end
    end
    return Dict(n => first(tla_tree(ts, 1, "", -1)) for (n, ts) in toks)
end
# the elements of `ts` from `i` to its closer or to a token that opens its line at a column at or left of
# `bound` (a bullet list's end), and the index past them
function tla_tree(ts, i::Int, closer::String, bound::Int)
    local elems = Any[]
    local opens(j) = j == 1 || ts[j-1].line < ts[j].line
    while i <= length(ts)
        local t = ts[i]
        (t.s == closer || t.s in values(TLA_CLOSER) || (opens(i) && t.col <= bound)) && break
        if t.s in ("/\\", "\\/") && (isempty(elems) || opens(i))
            local items = Vector{Any}[]
            local op, c = t.s, t.col
            while i <= length(ts) && ts[i].s == op && ts[i].col == c && (isempty(items) || opens(i))
                local item, j = tla_tree(ts, i + 1, closer, c)
                push!(items, item); i = j
            end
            push!(elems, (kind = :junction, op = op, items = items))
        elseif haskey(TLA_CLOSER, t.s)
            local inner, j = tla_tree(ts, i + 1, TLA_CLOSER[t.s], -1)
            i = j <= length(ts) && ts[j].s == TLA_CLOSER[t.s] ? j + 1 : j
            push!(elems, (kind = :group, opener = t.s, items = Vector{Any}[inner]))
        else
            push!(elems, t); i += 1
        end
    end
    return elems, i
end

# the polarity of each name a formula reads, +1 or -1 or both, into `pol`, the formula at sign `s`: negative
# under a negation and left of `=>` and `~>`, both under `<=>` and in an IF's condition (`IF c THEN a ELSE b`
# reads c on both sides), positive otherwise, flipped under each negation (the lead's ruling on c964a22f);
# a name whose polarity the formula leaves open (a quantifier's bound, a LET's definitions, a CASE, an
# operator's arguments, fairness's action) is read both ways, the strict reading
const TLA_BINDERS = ("IF", "LET", "CASE", "\\A", "\\E", "\\AA", "\\EE", "CHOOSE")
function tla_polarity!(pol::Dict{String,Set{Int}}, elems::Vector, s::Int)
    isempty(elems) && return pol
    local istok(e, xs) = e isa NamedTuple && haskey(e, :s) && e.s in xs
    local both(es) = (tla_polarity!(pol, es, s); tla_polarity!(pol, es, -s))
    local b = findfirst(e -> istok(e, TLA_BINDERS), elems)
    local region = b === nothing ? elems : elems[1:b-1]
    # the lowest binary operator before a binder, which reaches as far right as it can
    for (ops, how) in ((("=>",), :imp), (("~>",), :imp), (("<=>", "\\equiv"), :both), (("/\\", "\\/", "\\land", "\\lor"), :same))
        local k = findfirst(e -> istok(e, ops), region)
        k === nothing && continue
        local l, r = elems[1:k-1], elems[k+1:end]
        how === :imp ? (tla_polarity!(pol, l, -s); tla_polarity!(pol, r, s)) :
        how === :both ? (both(l); both(r)) : (tla_polarity!(pol, l, s); tla_polarity!(pol, r, s))
        return pol
    end
    local e1 = elems[1]
    istok(e1, ("~", "\\lnot", "\\neg")) && return tla_polarity!(pol, elems[2:end], -s)
    istok(e1, ("[]", "<>", "ENABLED", "UNCHANGED")) && return tla_polarity!(pol, elems[2:end], s)
    if b == 1
        local depth(j, open, close) = begin     # the matching keyword at nesting 0 from j
            local d = 0
            for x in j:length(elems)
                istok(elems[x], (open,)) && (d += 1)
                istok(elems[x], (close,)) && (d == 0 ? (return x) : (d -= 1))
            end
            nothing
        end
        if e1.s == "IF"
            local th = depth(2, "IF", "THEN")
            th === nothing && (both(elems[2:end]); return pol)
            local el = something(depth(th + 1, "IF", "ELSE"), length(elems) + 1)
            both(elems[2:th-1]); tla_polarity!(pol, elems[th+1:el-1], s); tla_polarity!(pol, elems[el+1:end], s)
        elseif e1.s == "LET"
            local in_ = depth(2, "LET", "IN")
            in_ === nothing && (both(elems[2:end]); return pol)
            both(elems[2:in_-1]); tla_polarity!(pol, elems[in_+1:end], s)
        elseif e1.s == "CASE"
            both(elems[2:end])
        else
            local colon = findfirst(e -> istok(e, (":",)), elems)
            colon === nothing && (both(elems[2:end]); return pol)
            both(elems[2:colon-1]); tla_polarity!(pol, elems[colon+1:end], s)
        end
        return pol
    end
    for (j, e) in enumerate(region)
        if e isa NamedTuple && haskey(e, :kind)
            local applied = j > 1 && e.kind === :group && e.opener == "(" && region[j-1] isa NamedTuple && haskey(region[j-1], :s) &&
                            occursin(r"^[A-Za-z_]", region[j-1].s)
            for it in e.items
                applied ? both(it) : tla_polarity!(pol, it, s)
            end
        elseif occursin(r"^[A-Za-z_]", e.s)
            push!(get!(pol, e.s, Set{Int}()), s)
        end
    end
    b === nothing || tla_polarity!(pol, elems[b:end], s)
    return pol
end

# whether the formula `new` shows itself stronger than `old`: `old`'s tokens are a top-level conjunct of `new`
# (a /\ junction's item, or an operand of a /\ before any lower operator or binder), so new => old holds by
# the formula alone (A91E1: the direction computed, never declared); a lone parenthesised formula is its inside
function tla_conjunct_of(old::Vector, new::Union{Vector,Nothing})::Bool
    (new === nothing || isempty(old)) && return false
    local flat(es) = begin
        local out = String[]
        for e in es
            if e isa NamedTuple && haskey(e, :kind)
                e.kind === :group ? (push!(out, e.opener); foreach(i -> append!(out, flat(i)), e.items); push!(out, TLA_CLOSER[e.opener])) :
                    foreach(i -> (push!(out, e.op); append!(out, flat(i))), e.items)
            else
                push!(out, e.s)
            end
        end
        out
    end
    local bare(es) = length(es) == 1 && es[1] isa NamedTuple && get(es[1], :kind, nothing) === :group && es[1].opener == "(" ? bare(es[1].items[1]) : es
    local conjuncts(es) = begin
        es = bare(es)
        length(es) == 1 && es[1] isa NamedTuple && get(es[1], :kind, nothing) === :junction && es[1].op == "/\\" && return es[1].items
        local istok(e, xs) = e isa NamedTuple && haskey(e, :s) && e.s in xs
        local b = something(findfirst(e -> istok(e, TLA_BINDERS), es), length(es) + 1)
        any(e -> istok(e, ("=>", "~>", "<=>", "\\equiv", "\\/", "\\lor")), es[1:b-1]) && return [es]
        local parts, cur = Vector{Any}[], Any[]
        for (j, e) in enumerate(es)
            j < b && istok(e, ("/\\", "\\land")) ? (push!(parts, cur); cur = Any[]) : push!(cur, e)
        end
        push!(parts, cur)
        parts
    end
    local target = flat(bare(old))
    return any(c -> flat(bare(c)) == target, conjuncts(new))
end

# a cfg's CONSTANTS, by name, each its assignment's text: `C = value` or `C <- Def`
function cfg_constants(text::AbstractString)::Dict{String,String}
    local out = Dict{String,String}()
    local section = false
    for raw in split(text, '\n')
        local l = strip(replace(raw, r"\\\*.*$" => ""))
        isempty(l) && continue
        local w = split(l)
        w[1] in CFG_KEYWORDS && (section = w[1] in ("CONSTANT", "CONSTANTS"); length(w) == 1 && continue; l = strip(l[length(w[1])+1:end]))
        section || continue
        local m = match(r"^([A-Za-z_][A-Za-z0-9_]*)\s*(<-|=)\s*(.*)$", l)
        m === nothing || (out[String(m[1])] = String(m[2]) * replace(String(m[3]), r"\s+" => ""))
    end
    return out
end

# the names a cfg's sections `keys` (SPECIFICATION, INIT, NEXT) give, comments aside
function cfg_section_names(text::AbstractString, keys)::Set{String}
    local out = Set{String}()
    local section = false
    for raw in split(text, '\n')
        local l = strip(replace(raw, r"\\\*.*$" => ""))
        isempty(l) && continue
        local w = split(l)
        if w[1] in CFG_KEYWORDS
            section = w[1] in keys
            section && foreach(x -> push!(out, x), w[2:end])
        elseif section
            foreach(x -> push!(out, x), w)
        end
    end
    return out
end

# the claims a change from `base` (its merge base with HEAD) in the repository at `root` weakens in
# dev/formal, that its messages do not name, a sentence each (A69E2, A74E1, D11): a name a cfg drops (carried
# by a successor its cfg lists at HEAD, or moot for a stated reason); a claim's definition rewritten in a
# module (`Invariant-dropped: <Name> — ...` names it); a cfg's constant removed or reassigned, or the
# definition a constant names rewritten (`Invariant-dropped: <cfg>.<CONSTANT> — ...`); a Broken cfg removed
# (named, its successor a cfg at HEAD); and a correct cfg removed, each of its claims named
function invariants_dropped(root::AbstractString, base::AbstractString)::Vector{String}
    success(pipeline(`git -C $root rev-parse --verify -q $base^\{commit\}`; stdout = devnull, stderr = devnull)) ||
        return ["the change's base $base names no commit: the claims it drops cannot be read (CHECK_BASE)"]
    local mb = readchomp(`git -C $root merge-base $base HEAD`)
    local lines = invariant_drop_lines(readchomp(`git -C $root log --format=%B $mb..HEAD`))
    local files(rev, rx) = String[f for f in split(readchomp(`git -C $root ls-tree -r --name-only $rev -- dev/formal`), '\n'; keepempty = false) if occursin(rx, f)]
    local show(rev, f) = readchomp(`git -C $root show $rev:$f`)
    local now = Set(files("HEAD", r"(^|/)MC[^/]*\.cfg$"))
    local nowclaims = Set{String}()
    foreach(f -> union!(nowclaims, cfg_claims(show("HEAD", f))), now)
    local out = String[]
    local named(n, why, succs) = (local s = get(lines, n, nothing);
        s === nothing ? (push!(out, "$why and no `Invariant-dropped: $n — carried by <Name>` or `— moot: <reason>` line names it"); false) :
        moot_line(s) || s in succs || (push!(out, "$why, carried by $s, which is no successor at HEAD"); false))
    local claims_before = Set{String}()
    for f in files(mb, r"(^|/)MC[^/]*\.cfg$")
        local before = cfg_claims(show(mb, f))
        union!(claims_before, before)
        local n = basename(f)[1:end-4]
        if !(f in now)
            if endswith(f, "Broken.cfg")
                named(n, "the change removes the Broken cfg $n", Set(basename(g)[1:end-4] for g in now))
            else
                for name in sort!(collect(before))
                    named(name, "the change removes $f and its claim $name", nowclaims)
                end
            end
            continue
        end
        local after = cfg_claims(show("HEAD", f))
        for name in sort!(collect(setdiff(before, after)))
            named(name, "the change drops $name from $f", after)
        end
        # its constants: removed or reassigned, or the definition one names rewritten
        local cb, ca = cfg_constants(show(mb, f)), cfg_constants(show("HEAD", f))
        for (c, v) in cb
            get(ca, c, nothing) == v || named("$n.$c", "the change removes or reassigns $f's constant $c", Set{String}())
        end
    end
    # each claim's text, and every definition it reads (the operators its text names, recursively), Init's
    # and Next's with theirs, and each constant's named definition, in every module defining it at the base
    # (A75E2): a name read by any of them is read wherever a module defines it, a bound one model shares
    # with another's taken with it
    # the roots: the claims, Init and Next, each cfg's SPECIFICATION, INIT and NEXT (Spec's fairness among what
    # its formula reads: A76E4, A83S2), and each constant's named definition
    local roots = Set{String}(claims_before)
    union!(roots, ("Init", "Next"))
    for f in files(mb, r"(^|/)MC[^/]*\.cfg$")
        local text = show(mb, f)
        union!(roots, cfg_section_names(text, ("SPECIFICATION", "INIT", "NEXT")))
        for (c, v) in cfg_constants(text)
            startswith(v, "<-") && push!(roots, v[3:end])
        end
    end
    local tlas_mb = files(mb, r"\.tla$")
    local defs_mb = Dict(t => tla_definitions(show(mb, t)) for t in tlas_mb)
    local all_names = Set{String}(n for d in values(defs_mb) for n in keys(d))
    # each root's reach: the definitions its text names, recursively, wherever a module defines them, at the base
    # (reach) and at HEAD (reach_now, a carried claim's successor's: A84E4)
    local tlas_now = Set(files("HEAD", r"\.tla$"))
    local defs_now = Dict(t => tla_definitions(show("HEAD", t)) for t in tlas_now)
    local reacher(defs) = begin
        local names = Set{String}(n for d in values(defs) for n in keys(d))
        local memo = Dict{String,Set{String}}()
        r -> get!(memo, r) do
            local seen = Set{String}([r])
            local todo = [r]
            while !isempty(todo)
                local n = pop!(todo)
                for d in values(defs)
                    haskey(d, n) || continue
                    for m in eachmatch(r"[A-Za-z_][A-Za-z0-9_]*", d[n])
                        local x = m.match
                        x in names && !(x in seen) && (push!(seen, x); push!(todo, x))
                    end
                end
            end
            seen
        end
    end
    local reach, reach_now = reacher(defs_mb), reacher(defs_now)
    local defs_named = reduce(union, (reach(r) for r in roots); init = Set{String}())
    # (its limit, the lead's ruling: Init, Next and Spec carry no polarity, though restricting them weakens every
    # claim as a strengthened antecedent does; TLC's Broken variants guard that)
    # each name's polarity in the claims at the base (tla_polarity!, through every definition a claim reads): a
    # strengthening at negative polarity, or a weakening at positive, weakens the claim (march-monitor-a, 53a91cd0's
    # "Done — moot: strengthened"; the lead's ruling on c964a22f); a name a claim reaches that the formulas leave
    # unread is both, the strict reading
    local direct = Dict{String,Dict{String,Set{Int}}}()
    local formulas_mb = Dict(t => tla_formulas(show(mb, t)) for t in tlas_mb)
    for t in tlas_mb, (n, tree) in formulas_mb[t]
        tla_polarity!(get!(direct, n, Dict{String,Set{Int}}()), tree, 1)
    end
    local formulas_now = Dict(t => tla_formulas(show("HEAD", t)) for t in tlas_now)
    local tla_formulas_now(n) = (for d in values(formulas_now); haskey(d, n) && return d[n]; end; nothing)
    local polarity = Dict{String,Set{Int}}()
    let todo = [(c, 1) for c in claims_before if c in all_names], seen = Set{Tuple{String,Int}}()
        while !isempty(todo)
            local n, sg = pop!(todo)
            (n, sg) in seen && continue
            push!(seen, (n, sg)); push!(get!(polarity, n, Set{Int}()), sg)
            for (m, ss) in get(direct, n, Dict{String,Set{Int}}()), x in ss
                m in all_names && push!(todo, (m, sg * x))
            end
        end
    end
    for c in claims_before, n in reach(c)
        n in all_names && !haskey(polarity, n) && (polarity[n] = Set([1, -1]))
    end
    for t in tlas_mb
        local db = defs_mb[t]
        local da = get(defs_now, t, Dict{String,String}())
        for (name, text) in db
            name in defs_named && get(da, name, nothing) != text || continue
            # each claim that reads the definition is named too: its judgement changed with it (A83S2)
            for c in sort!(collect(claims_before))
                c != name && name in reach(c) && !haskey(lines, c) &&
                    push!(out, "the change rewrites $name in $t, which the claim $c reads, and no `Invariant-dropped: $c — ...` line names the claim")
            end
            if haskey(lines, name)
                local line = lines[name]
                local pol = get(polarity, name, Set{Int}())
                isempty(pol) && continue
                local where_ = pol == Set([1, -1]) ? "at both polarities" : 1 in pol ? "at positive polarity" : "at negative polarity"
                local readers = sort!([c for c in claims_before if c != name && name in reach(c)])
                if !moot_line(line)
                    # carried: a definition at HEAD holds its old text, and every claim it judged is carried to a claim a
                    # cfg at HEAD lists that reads it, so the old claim is still model-checked (A84E4)
                    local body(x) = strip(split(x, "=="; limit = 2)[end])
                    any(d -> haskey(d, line) && body(d[line]) == body(text), values(defs_now)) ||
                        push!(out, "the change rewrites $name in $t, which a claim reads $where_, carried by $line, which holds no definition at HEAD with its old text")
                    name in claims_before && !(line in nowclaims) &&
                        push!(out, "the change carries the claim $name to $line, which no cfg at HEAD lists, so the old claim is never checked")
                    for c in readers
                        local cl = get(lines, c, nothing)
                        cl === nothing && continue          # refused above: the claim unnamed
                        (!moot_line(cl) && cl in nowclaims && line in reach_now(cl)) ||
                            push!(out, "the change carries $name to $line, and the claim $c that reads it is not carried to a claim a cfg at HEAD lists that reads $line (`Invariant-dropped: $c — carried by <it>`)")
                    end
                    continue
                end
                # moot: the direction is computed, never declared (A91E1, D6). `gone` only where its subject is (A84S2):
                # the definition defined nowhere at HEAD and each claim reading it listed by no cfg. At a negative position
                # (or both) no other moot line excuses a rewrite; at a positive one only `moot: strengthened` whose
                # strengthening the formula shows, the old body a top-level conjunct of the new (new => old holds)
                local dir = match(r"^moot: (strengthened|weakened|gone)\b", line)
                if dir === nothing || dir[1] != "gone"
                    if -1 in pol
                        push!(out, "the change rewrites $name in $t, which a claim reads $where_, under `$line`: no moot line but `moot: gone` excuses a rewrite at a negative position (the direction is computed, never declared); carry it by a definition at HEAD that holds its old text, the claim kept in a cfg")
                    elseif !(dir !== nothing && dir[1] == "strengthened" && tla_conjunct_of(get(get(formulas_mb, t, Dict{String,Vector{Any}}()), name, Any[]),
                                                                                         tla_formulas_now(name)))
                        push!(out, "the change rewrites $name in $t, which a claim reads $where_, under `$line`, a rewrite the formula does not show strengthening it (its old body a top-level conjunct of the new): carry it by a definition at HEAD that holds its old text, the claim kept in a cfg")
                    end
                elseif dir[1] == "gone"
                    local defined = any(d -> haskey(d, name), values(defs_now))
                    local listed = [c for c in readers if c in nowclaims]
                    name in claims_before && name in nowclaims && push!(listed, name)
                    defined && push!(out, "the change rewrites $name in $t under `moot: gone`, but a module at HEAD still defines it: carry it by its old text")
                    isempty(listed) || push!(out, "the change drops $name in $t under `moot: gone`, but a cfg at HEAD still lists $(join(listed, ", ")), which read it: carry it by its old text")
                end
                continue
            end
            push!(out, "the change rewrites or removes $name, a claim, a definition one reads, Init, Next or a constant's definition, in $t and no `Invariant-dropped: $name — ...` line names it")
        end
    end
    return out
end

function invariants_negatives_missed()::Vector{String}
    local out = String[]
    mktempdir() do t
        local g = (args...) -> Base.run(pipeline(`git -C $t -c user.email=l@l -c user.name=l -c commit.gpgsign=false $args`; stdout = devnull, stderr = devnull))
        g("init", "-q"); mkpath(joinpath(t, "dev", "formal"))
        local c = joinpath(t, "dev", "formal", "MCM.cfg")
        local b = joinpath(t, "dev", "formal", "MCMXBroken.cfg")
        write(c, "\\* the model\nSPECIFICATION Spec\nINVARIANT TypeOK\nINVARIANTS\n    Safe\n    Live\nPROPERTY Ends\n")
        write(b, "\\* expect: Safe\nSPECIFICATION Spec\nINVARIANT Safe\n"); g("add", "-A"); g("commit", "-qm", "c0")
        local c0 = readchomp(`git -C $t rev-parse HEAD`)
        isempty(invariants_dropped(t, "HEAD")) || push!(out, "negative missed: a change that drops no claim")
        write(c, "SPECIFICATION Spec\nINVARIANT TypeOK\nINVARIANTS\n    Safe\nPROPERTY Ends\n"); g("commit", "-qam", "drop")
        length(invariants_dropped(t, c0)) == 1 || push!(out, "negative missed: a dropped invariant with no line passes")
        g("commit", "-q", "--amend", "-m", "drop\n\nInvariant-dropped: Live — carried by Lively")
        length(invariants_dropped(t, c0)) == 1 || push!(out, "negative missed: a dropped invariant carried by a successor the cfg does not list passes")
        g("commit", "-q", "--amend", "-m", "drop\n\nInvariant-dropped: Live — carried by Safe")
        isempty(invariants_dropped(t, c0)) || push!(out, "negative missed: a dropped invariant carried by a listed successor is refused")
        g("commit", "-q", "--amend", "-m", "drop\n\nInvariant-dropped: Live — moot: the model no longer has a live state")
        isempty(invariants_dropped(t, c0)) || push!(out, "negative missed: a dropped invariant moot for a stated reason is refused")
        g("rm", "-q", "dev/formal/MCMXBroken.cfg"); g("commit", "-qm", "rmb\n\nInvariant-dropped: Live — moot: no live state")
        length(invariants_dropped(t, c0)) == 1 || push!(out, "negative missed: a removed Broken cfg with no line passes")
        g("commit", "-q", "--amend", "-m", "rmb\n\nInvariant-dropped: Live — moot: no live state\nInvariant-dropped: MCMXBroken — moot: its claim went with Live")
        isempty(invariants_dropped(t, c0)) || push!(out, "negative missed: a removed Broken cfg named moot is refused")
        length(invariants_dropped(t, "nosuchref")) == 1 || push!(out, "negative missed: a base that names no commit")
        # A74E1: a claim's definition rewritten, a constant shrunk, a correct cfg removed
        local m = joinpath(t, "dev", "formal", "M.tla")
        write(m, "---- MODULE M ----\nSafe == x \\in 0..3  \\* the bound\nLive == TRUE\n====\n")
        write(c, "SPECIFICATION Spec\nCONSTANTS\n    N = 3\nINVARIANT TypeOK\nINVARIANTS\n    Safe\nPROPERTY Ends\n"); g("add", "-A"); g("commit", "-qm", "m0")
        local m0 = readchomp(`git -C $t rev-parse HEAD`)
        write(m, "---- MODULE M ----\nSafe ==   x \\in 0..3\nLive == TRUE\n====\n"); g("commit", "-qam", "respace")
        isempty(invariants_dropped(t, m0)) || push!(out, "negative missed: a claim's definition re-spaced, a comment dropped, reads as rewritten")
        write(m, "---- MODULE M ----\nSafe == x \\in 0..9\nLive == TRUE\n====\n"); g("commit", "-qam", "weaken")
        length(invariants_dropped(t, m0)) == 1 || push!(out, "negative missed: a claim's definition weakened with no line passes")
        g("commit", "-q", "--amend", "-m", "weaken\n\nInvariant-dropped: Safe — moot: weakened, the bound moved to 9 with the model")
        any(r -> occursin("does not show strengthening it", r), invariants_dropped(t, m0)) || push!(out, "negative missed: a claim weakened under a moot line passes")
        write(m, "---- MODULE M ----\nSafe == x \\in 0..2\nLive == TRUE\n====\n")
        g("commit", "-q", "--amend", "-am", "narrow\n\nInvariant-dropped: Safe — moot: the bound narrowed")
        any(r -> occursin("does not show strengthening it", r), invariants_dropped(t, m0)) || push!(out, "negative missed: a claim's definition rewritten under a moot line stating no direction passes")
        g("commit", "-q", "--amend", "-m", "narrow\n\nInvariant-dropped: Safe — moot: strengthened, the bound narrowed")
        any(r -> occursin("does not show strengthening it", r), invariants_dropped(t, m0)) ||
            push!(out, "negative missed: a claim narrowed by a rewrite the formula does not show as a strengthening passes under `moot: strengthened`")
        write(m, "---- MODULE M ----\nSafe == x \\in 0..3 /\\ x # 2\nLive == TRUE\n====\n")
        g("commit", "-q", "--amend", "-am", "narrow\n\nInvariant-dropped: Safe — moot: strengthened, x # 2 joins it")
        isempty(invariants_dropped(t, m0)) || push!(out, "negative missed: a claim strengthened by a conjunct under `moot: strengthened` is refused")
        write(c, "SPECIFICATION Spec\nCONSTANTS\n    N = 2\nINVARIANT TypeOK\nINVARIANTS\n    Safe\nPROPERTY Ends\n"); g("commit", "-qam", "shrink")
        length(invariants_dropped(t, m0)) == 1 || push!(out, "negative missed: a cfg's constant shrunk with no line passes")
        g("rm", "-q", "dev/formal/MCM.cfg"); g("commit", "-qm", "rmcfg\n\nInvariant-dropped: MCM.N — moot: the instance goes")
        length(invariants_dropped(t, m0)) == 2 || push!(out, "negative missed: a correct cfg removed with its claims unnamed passes")
        # A75E2: a definition a claim reads, and Init, rewritten unnamed
        write(c, "SPECIFICATION Spec\nINVARIANT Bounded\n")
        write(m, "---- MODULE M ----\nBound == 3\nBounded == x <= Bound\nInit == x = 0\nUnused == 1\n====\n"); g("add", "-A"); g("commit", "-qm", "h0")
        local h0 = readchomp(`git -C $t rev-parse HEAD`)
        write(m, "---- MODULE M ----\nBound == 3\nBounded == x <= Bound\nInit == x = 0\nUnused == 2\n====\n"); g("commit", "-qam", "unused")
        isempty(invariants_dropped(t, h0)) || push!(out, "negative missed: a definition no claim reads, rewritten, is refused")
        write(m, "---- MODULE M ----\nBound == 9\nBounded == x <= Bound\nInit == x = 0\nUnused == 2\n====\n"); g("commit", "-qam", "helper")
        any(r -> occursin("rewrites or removes Bound", r), invariants_dropped(t, h0)) || push!(out, "negative missed: a definition a claim reads, weakened unnamed, passes")
        write(m, "---- MODULE M ----\nBound == 9\nBounded == x <= Bound\nInit == x \\in 0..5\nUnused == 2\n====\n"); g("commit", "-qam", "init")
        any(r -> occursin("rewrites or removes Init", r), invariants_dropped(t, h0)) || push!(out, "negative missed: Init rewritten unnamed passes")
        # an antecedent strengthened under a moot line is refused; carried by its old text at HEAD, it passes
        write(c, "SPECIFICATION Spec\nINVARIANT Holds\n")
        write(m, "---- MODULE M ----\nDone == x = 3\nHolds == Done => y = 1\n====\n"); g("add", "-A"); g("commit", "-qm", "a0")
        local a0 = readchomp(`git -C $t rev-parse HEAD`)
        write(m, "---- MODULE M ----\nDone == x = 3 /\\ z = 0\nHolds == Done => y = 1\n====\n"); g("commit", "-qam", "strengthen\n\nInvariant-dropped: Done — moot: strengthened")
        any(r -> occursin("at negative polarity", r) && occursin("no moot line but `moot: gone`", r), invariants_dropped(t, a0)) || push!(out, "negative missed: an antecedent strengthened under a moot line passes")
        write(m, "---- MODULE M ----\nDone == x = 3 /\\ z = 0\nDoneThen == x = 3\nHolds == Done => y = 1\nHoldsThen == DoneThen => y = 1\n====\n")
        g("commit", "-q", "--amend", "-am", "strengthen\n\nInvariant-dropped: Done — carried by DoneThen\nInvariant-dropped: Holds — carried by HoldsThen")
        # its claim carried to a successor no cfg lists is never checked (A84E4); listed but not reading the carried
        # definition, the same; listed and reading it, it passes
        any(r -> occursin("is not carried to a claim a cfg at HEAD lists", r), invariants_dropped(t, a0)) ||
            push!(out, "negative missed: a claim carried to a successor no cfg lists passes")
        write(c, "SPECIFICATION Spec\nINVARIANTS\n    Holds\n    HoldsThen\n")
        write(m, "---- MODULE M ----\nDone == x = 3 /\\ z = 0\nDoneThen == x = 3\nHolds == Done => y = 1\nHoldsThen == y = 1\n====\n")
        g("commit", "-q", "--amend", "-am", "strengthen\n\nInvariant-dropped: Done — carried by DoneThen\nInvariant-dropped: Holds — carried by HoldsThen")
        any(r -> occursin("is not carried to a claim a cfg at HEAD lists", r), invariants_dropped(t, a0)) ||
            push!(out, "negative missed: a claim carried to a listed successor that does not read the carried definition passes")
        write(m, "---- MODULE M ----\nDone == x = 3 /\\ z = 0\nDoneThen == x = 3\nHolds == Done => y = 1\nHoldsThen == DoneThen => y = 1\n====\n")
        g("commit", "-q", "--amend", "-am", "strengthen\n\nInvariant-dropped: Done — carried by DoneThen\nInvariant-dropped: Holds — carried by HoldsThen")
        isempty(invariants_dropped(t, a0)) || push!(out, "negative missed: an antecedent carried by its old text, its claim to a listed successor reading it, is refused")
        # a definition a claim reads, rewritten under its own line, names the claim too; a cfg's SPECIFICATION is a
        # root, its fairness rewritten unnamed refused (A83S2, A76E4)
        write(c, "SPECIFICATION Spec\nINVARIANT Holds\n")
        local lim(bound, fair = "WF_x(Next)") = "---- MODULE M ----\nLimit == $bound\nHolds == Limit\nFair == $fair\nSpec == Init /\\ [][Next]_x /\\ Fair\n====\n"
        write(m, lim("x <= 3"))
        g("add", "-A"); g("commit", "-qm", "s0")
        local s0 = readchomp(`git -C $t rev-parse HEAD`)
        write(m, lim("x <= 4"))
        g("commit", "-qam", "limit\n\nInvariant-dropped: Limit — moot: weakened, the bound moved")
        any(r -> occursin("no `Invariant-dropped: Holds", r), invariants_dropped(t, s0)) || push!(out, "negative missed: a definition a claim reads, rewritten with only its own line, passes")
        # the direction computed, never declared (A91E1): the bound raised (Holds weaker) under `moot: strengthened`, a
        # mislabelled direction, refused; a conjunct added, a strengthening the formula shows, passed
        g("commit", "-q", "--amend", "-m", "limit\n\nInvariant-dropped: Limit — moot: strengthened, the bound moved\nInvariant-dropped: Holds — moot: strengthened, with its bound")
        any(r -> occursin("rewrites Limit", r) && occursin("does not show strengthening it", r), invariants_dropped(t, s0)) ||
            push!(out, "negative missed: a weakening labelled `moot: strengthened` passes")
        write(m, lim("x <= 3 /\\ x # 1"))
        g("commit", "-q", "--amend", "-am", "limit\n\nInvariant-dropped: Limit — moot: strengthened, x # 1 joins it\nInvariant-dropped: Holds — moot: strengthened, with its bound")
        isempty(invariants_dropped(t, s0)) || push!(out, "negative missed: a definition a claim reads, strengthened by a conjunct and named with the claim, is refused")
        write(m, lim("x <= 3 /\\ x # 1", "TRUE")); g("commit", "-qam", "fair")
        any(r -> occursin("Fair", r), invariants_dropped(t, s0)) || push!(out, "negative missed: the specification's fairness rewritten unnamed passes")
        # polarity read from the formula (the lead's ruling on c964a22f): a name under a negation, left of ~> and in an
        # IF's condition is negative, so strengthening it under a moot line is refused; in a consequent (<>Done) it is
        # positive, so weakening it is refused and strengthening it passes; a bullet list's item beside an implication
        # stays positive
        local polar(claim, kind, dir) = begin
            write(c, "SPECIFICATION Spec\n$kind Holds\n")
            write(m, "---- MODULE M ----\nDone == x = 3\nP == y = 1\nHolds == $claim\n====\n"); g("add", "-A"); g("commit", "-qm", "p0")
            local p0 = readchomp(`git -C $t rev-parse HEAD`)
            write(m, "---- MODULE M ----\nDone == x = 3 /\\ z = 0\nP == y = 1\nHolds == $claim\n====\n")
            g("commit", "-qam", "p1\n\nInvariant-dropped: Done — moot: $dir, z joins it\nInvariant-dropped: Holds — moot: $dir, with Done")
            invariants_dropped(t, p0)
        end
        for (claim, kind, what) in (("~Done \\/ P", "INVARIANT", "under a negation"), ("IF Done THEN P ELSE TRUE", "INVARIANT", "in an IF's condition"),
                                    ("Done ~> P", "PROPERTY", "left of ~>"))
            any(r -> occursin("rewrites Done", r) && occursin("no moot line but `moot: gone`", r), polar(claim, kind, "strengthened")) ||
                push!(out, "negative missed: a name $what strengthened under a moot line passes")
        end
        any(r -> occursin("rewrites Done", r) && occursin("does not show strengthening it", r), polar("<>Done", "PROPERTY", "weakened")) ||
            push!(out, "negative missed: a name in a consequent (<>Done) weakened under a moot line passes")
        isempty(polar("<>Done", "PROPERTY", "strengthened")) || push!(out, "negative missed: a name in a consequent strengthened under a moot line is refused")
        isempty(polar("\n  /\\ Done\n  /\\ P => y = 2", "INVARIANT", "strengthened")) ||
            push!(out, "negative missed: a bullet list's item beside an implication, strengthened under a moot line, is refused")
        any(r -> occursin("rewrites Done", r) && occursin("no moot line but `moot: gone`", r), polar("P <=> Done", "INVARIANT", "strengthened")) ||
            push!(out, "negative missed: a name right of <=> strengthened under a moot line passes")
        # an antecedent reached only through another definition (A84S1), and `moot: gone` only where the subject is
        # (A84S2): the definition defined nowhere at HEAD and no claim reading it listed
        local judged(before, after, cb, ca, msg) = begin
            write(c, cb); write(m, "---- MODULE M ----\n" * before * "====\n"); g("add", "-A"); g("commit", "-qm", "q0")
            local q0 = readchomp(`git -C $t rev-parse HEAD`)
            write(c, ca); write(m, "---- MODULE M ----\n" * after * "====\n"); g("add", "-A"); g("commit", "-qm", "q1\n\n" * msg)
            invariants_dropped(t, q0)
        end
        any(r -> occursin("rewrites Finished", r) && occursin("no moot line but `moot: gone`", r),
            judged("Finished == x = 3\nDone == Finished /\\ w = 0\nHolds == Done => y = 1\n", "Finished == x = 3 /\\ z = 0\nDone == Finished /\\ w = 0\nHolds == Done => y = 1\n",
                   "SPECIFICATION Spec\nINVARIANT Holds\n", "SPECIFICATION Spec\nINVARIANT Holds\n",
                   "Invariant-dropped: Finished — moot: strengthened, z joins it\nInvariant-dropped: Holds — moot: strengthened, with Finished")) ||
            push!(out, "negative missed: an antecedent reached through another definition, strengthened under a moot line, passes")
        local gone_before = "Done == x = 3\nP == y = 1\nHolds == Done => P\n"
        isempty(judged(gone_before, "P == y = 1\nP2 == P\n", "SPECIFICATION Spec\nINVARIANT Holds\n", "SPECIFICATION Spec\nINVARIANT P2\n",
                       "Invariant-dropped: Holds — moot: gone, the end state goes\nInvariant-dropped: Done — moot: gone, the model has no end")) ||
            push!(out, "negative missed: a definition and its claim both gone under `moot: gone` are refused")
        any(r -> occursin("still lists Holds", r),
            judged(gone_before, "P == y = 1\nHolds == P\n", "SPECIFICATION Spec\nINVARIANT Holds\n", "SPECIFICATION Spec\nINVARIANT Holds\n",
                   "Invariant-dropped: Done — moot: gone, the model has no end\nInvariant-dropped: Holds — moot: strengthened, no longer conditional")) ||
            push!(out, "negative missed: a definition gone under `moot: gone` while a claim that read it is still listed passes")
    end
    return out
end

# ---- L227, its second half: a dart record is lowered only by name (A51E4, A53E2; dev/CHARTER.md C10) --
# test/src/dart_tests.jl's records: each case's kind, the last element of its record, read by Julia's own parser
# from the `const DART_CASES = Dict(...)` expression, so a record written over several lines is read as one
# (A55E1); a text holding no DART_CASES holds no record
const DART_RECORDS = "test/src/dart_tests.jl"
function dart_record_kinds(text::AbstractString)::Dict{String,Symbol}
    local out = Dict{String,Symbol}()
    local at = findfirst("const DART_CASES", text)
    at === nothing && return out
    local ex = first(Meta.parse(text, first(at); raise = false))
    local walk(e) = e isa Expr && (e.head === :call && length(e.args) == 3 && e.args[1] === :(=>) && e.args[2] isa String &&
                                   startswith(e.args[2], "dart_") && e.args[3] isa Expr && e.args[3].head === :tuple &&
                                   last(e.args[3].args) isa QuoteNode ?
                                   (out[e.args[2]] = last(e.args[3].args).value) : foreach(walk, e.args))
    walk(ex)
    return out
end

# a kind's strength: what its property asserts of the compile. :compiled asserts the most, :unread a compile whose
# facts the runner reads all but its own gap, :outside that the
# program stays outside the subset, :rejects only that a rejection is located, :wt_bug a known defect
const DART_RECORD_RANK = Dict(:compiled => 4, :unread => 3, :outside => 2, :rejects => 1, :wt_bug => 0)

# the records a message does not name that the change lowers: a case recorded :wt_bug that was not (a known
# WT bug the landing then admits), or a record turned to a weaker kind (DART_RECORD_RANK: :compiled to anything
# else, a port losing ground; :outside to :rejects, Julia's verdict dropped, A55E1); each named by a line
# `Lowers-record: <case> — <reason>`. A record raised, or a new case recorded otherwise, needs no line.
function unnamed_lowerings(msg::AbstractString, base::AbstractDict{String,Symbol}, head::AbstractDict{String,Symbol})::Vector{String}
    local named = Set{String}(m[1] for m in eachmatch(r"^Lowers-record: (\S+) (?:—|--) \S.*$"m, msg))
    local out = String[]
    for k in sort!(collect(keys(head)))
        local was, now = get(base, k, nothing), head[k]
        ((now === :wt_bug && was !== :wt_bug) || (was !== nothing && DART_RECORD_RANK[now] < DART_RECORD_RANK[was])) &&
            !(k in named) && push!(out, k)
    end
    return out
end

# the lowerings of the commits from `base` (its merge base with HEAD) to HEAD in the repository at `root`
# that their messages do not name, a sentence each
function lowerings_unnamed(root::AbstractString, base::AbstractString)::Vector{String}
    local git(args...) = readchomp(`git -C $root $args`)
    success(pipeline(`git -C $root rev-parse --verify -q $base^\{commit\}`; stdout = devnull, stderr = devnull)) ||
        return ["the change's base $base names no commit: its records cannot be read (CHECK_BASE)"]
    local mb = git("merge-base", base, "HEAD")
    local at(rev) = success(pipeline(`git -C $root cat-file -e $rev:$DART_RECORDS`; stderr = devnull)) ?
        dart_record_kinds(git("show", "$rev:$DART_RECORDS")) : Dict{String,Symbol}()
    return ["the change lowers the record of $k and its message does not name it: add `Lowers-record: $k — <reason>`"
            for k in unnamed_lowerings(git("log", "--format=%B", "$mb..HEAD"), at(mb), at("HEAD"))]
end

# L227's negative test of lowerings: planted records and messages, and a scratch repository, answer as stated
function lowerings_negatives_missed()::Vector{String}
    local out = String[]
    local b = Dict("dart_a/x" => :compiled, "dart_a/y" => :rejects, "dart_a/z" => :wt_bug)
    count(!, [isempty(unnamed_lowerings("", b, b)),                                                     # nothing changed
              unnamed_lowerings("", b, merge(b, Dict("dart_a/y" => :wt_bug))) == ["dart_a/y"],          # :wt_bug added
              unnamed_lowerings("", b, merge(b, Dict("dart_a/n" => :wt_bug))) == ["dart_a/n"],          # a new case as :wt_bug
              unnamed_lowerings("", b, merge(b, Dict("dart_a/x" => :rejects))) == ["dart_a/x"],         # :compiled lowered
              isempty(unnamed_lowerings("", b, merge(b, Dict("dart_a/y" => :compiled, "dart_a/z" => :rejects)))),   # raised
              isempty(unnamed_lowerings("", b, merge(b, Dict("dart_a/n" => :rejects)))),                # a new case, no bug
              isempty(unnamed_lowerings("x\nLowers-record: dart_a/x — the trim verifier now rejects it\n", b, merge(b, Dict("dart_a/x" => :outside)))),
              unnamed_lowerings("Lowers-record: dart_a/x — \n", b, merge(b, Dict("dart_a/x" => :rejects))) == ["dart_a/x"],
              unnamed_lowerings("Lowers-record: dart_a/y — another case\n", b, merge(b, Dict("dart_a/x" => :wt_bug))) == ["dart_a/x"],
              dart_record_kinds("const DART_CASES = Dict(\n    \"dart_a/x\" => ((1, (2, 3)), :compiled),\n    \"dart_a/y\" => (Bool[1, 0], :wt_bug),\n)\n") ==
                  Dict("dart_a/x" => :compiled, "dart_a/y" => :wt_bug),
              # A55E1: an :outside record relaxed to :rejects, and a record written over several lines
              unnamed_lowerings("", Dict("dart_a/o" => :outside), Dict("dart_a/o" => :rejects)) == ["dart_a/o"],
              isempty(unnamed_lowerings("", Dict("dart_a/o" => :rejects), Dict("dart_a/o" => :outside))),
              dart_record_kinds("const DART_CASES = Dict(\n    \"dart_a/m\" => ((1,\n        2), :outside),\n    \"dart_a/n\" =>\n        (3, :rejects),\n)\n") ==
                  Dict("dart_a/m" => :outside, "dart_a/n" => :rejects),
              isempty(dart_record_kinds("x = 1\n"))]) == 0 ||
        push!(out, "negative missed: a planted record's lowering")
    # a scratch repository: a record lowered with no line, then named
    mktempdir() do t
        local g = (args...) -> Base.run(pipeline(`git -C $t -c user.email=l@l -c user.name=l -c commit.gpgsign=false $args`; stdout = devnull, stderr = devnull))
        g("init", "-q"); mkpath(joinpath(t, "test", "src"))
        local f = joinpath(t, DART_RECORDS)
        write(f, "const DART_CASES = Dict(\n    \"dart_a/x\" => (1, :compiled),\n)\n"); g("add", "test"); g("commit", "-qm", "c0")
        local c0 = readchomp(`git -C $t rev-parse HEAD`)
        write(f, "const DART_CASES = Dict(\n    \"dart_a/x\" => (1, :wt_bug),\n)\n"); g("commit", "-qam", "lower")
        length(lowerings_unnamed(t, c0)) == 1 || push!(out, "negative missed: a record lowered, unnamed")
        g("commit", "-q", "--amend", "-m", "lower\n\nLowers-record: dart_a/x — an Internal since the class info changed")
        isempty(lowerings_unnamed(t, c0)) || push!(out, "negative missed: the same lowering, named")
        isempty(lowerings_unnamed(t, "HEAD")) || push!(out, "negative missed: a change with no lowering")
        length(lowerings_unnamed(t, "nosuchref")) == 1 || push!(out, "negative missed: a base that names no commit")
    end
    return out
end

# ---- METRIC DEFINITIONS (baselines live in dev/parity_baseline.toml) --------
# Each entry: id => (description, thunk). Patterns deliberately exclude the
# definition line (`function name`) so they count CALLERS.
const METRICS = [
    "R45_locks_owing_negatives" => ("the locks that owe their always-run negative, NEGATIVE_OWED, which L207 keeps exact: each gains a `<name>_negatives_missed()` that the ratchet stage runs on every landing, planting fixed text its logic must answer, and leaves the list in that commit (Dale 2026-10-21: a negative in a family the gate may skip rots unseen). dev/CHARTER.md C0. Terminal state 0",
        () -> length(NEGATIVE_OWED)),
]


# ---- LOCKS (completed dimensions; exact match required) ---------------------
const LOCKS = [
    # ── dev/CHARTER.md (2026-09-22): the charter and the enforcement stack cite each other ──
    "L125_charter_is_the_definition_of_done" => ("dev/CHARTER.md exists; every check a clause cites exists here, and every lock and ratchet here is cited by exactly one clause (an uncited check is either obsolete or a clause is missing; a cited check that does not exist is a promise nobody keeps)",
        () -> begin
            local v = vcat(charter_cite_faults(charter_clauses(), Set(_short_id(first(p)) for p in vcat(METRICS, LOCKS))),
                           charter_cite_negatives_missed())
            foreach(x -> println("    ✗ ", x), v)
            length(v)
        end),
    "L128_agents_md_current_and_lean" => ("AGENTS.md is the ONE agent-instructions file (no CLAUDE.md), at most 60 hand-written lines (the ledger block's markers among them), its ledger block (L206) at most one line per requirement of dev/LEDGER.md, so the whole at most 60 plus one line per requirement, a bound that grows with the ledger and still shows a stale or duplicated row (A33E6), every line at most 100 chars, names only paths, checks and WT_* switches that exist, pins the oracle commit dev/PARITY_MASTER.md pins, and carries no status vocabulary (dates, phase names, currently/as of/remaining) — status is measured here and planned in dev/MARCH.md, never remembered in the instructions; intent: every agent reads AGENTS.md whole and finds nothing stale or bloated (Dale 2026-09-22); band: at most 60 hand-written lines, 60 plus one per live requirement in all, and 100 chars a line, the caps the band's edge; the ledger block grows with the requirements, a line each, so leanness never fights the ledger. Behavior, run here: five planted files answer as stated (dev/CHARTER.md C0)",
        () -> (v = vcat(agents_md_violations(), agents_size_negatives_missed()); foreach(x -> println("    ✗ ", x), v); length(v))),
    "L130_every_file_outside_src_consumed" => ("every tracked file outside src/ is consumed: a tracked file that is not prose names it (a .md only by its path), a loader walks its directory, or it is a repository convention file or README (dev/CHARTER.md C9)",
        () -> begin
            local v = vcat(unconsumed_files_outside_src(), unconsumed_negatives_missed())
            foreach(x -> println("    ✗ ", x), v)
            length(v)
        end),
    "L153_the_gate_runs_what_ci_runs" => ("the full matrix runs every test family CI runs on Julia 1.12, validated (WT_VALIDATE=1, as CI's Unix shards), and smoke on 1.13, at clause closure (Dale 2026-10-21: large-scale runs happen only when a full clause is closed out: a push of the march branch, wt2, whose head commit carries `Closes: C<n>`, which dev/hooks/commit-msg refuses unless the ratchet reads C<n> CLOSED; workflow_dispatch; gate.yml's closure job decides and every other job waits on it), never holding a landing (fast is first, strict is final: Dale 2026-10-20; a landing's evidence is `bash dev/check.sh`, run by `bash dev/ship.sh`): dev/lanes.sh's default run (its comment lines not counted) stops at the first red lane (both smokes and TLC side by side first) and has the whole Pkg.test suite as two concurrent shards (WT_SHARD=0,2 and 1,2), smoke on Julia 1.13, and WT1's smoke over the one corpus on both versions (legacy/test/smoke.jl, the agreement oracle legacy/'s deletion rule reads, dev/MARCH.md 1.G). No lane of that run is skipped green: it runs the probes and the suite only when the default `julia` is 1.12, the formal lane only when `java` runs, and smoke on 1.13 only without a JULIA= override and with `julia +1.13` installed, and each of those skips prints FAIL and sets the run red; and every lane runs on CI's wasm engine, the Node major ci.yml's node-version names (batch 108 passed on Node 25 and trapped on CI's Node 22). `dev/lanes.sh --lane <name> [--part i/N]` runs one lane of that same run, every other lane a no-op, its skips still red; .github/workflows/gate.yml is that run on CI's runners, one job per lane through it: every lane the default run has, each split lane with every part 0..N-1 of one N, `julia` 1.12 and `julia +1.13` from juliaup as the script calls them, Node from ci.yml's node-version, fail-fast, every TLC instance (--all), none of the lanes' own variables (WT_*, TLC_*) set by the workflow, and triggered exactly by a push of the march branch (dev/ship.sh's MARCH, wt2) or workflow_dispatch, the one branch on origin (Dale 2026-10-28): `dev/ship.sh` pushes the march branch and no other ref, each green commit of a landing as it passes (so a landed head whose commit carries `Closes: C<n>` gets the run, in its head's own concurrency group in each workflow, which a later landing's push never cancels; no march/<branch> per landing, Dale 2026-10-21), and `bash dev/gate.sh` pushes nothing: it finds the Gate run of a wt2 commit and prints its verdict (the final full gate before PR #128 merges, on the merge head landed with `Closes: C<n>`), and no gate-fast workflow exists; ci.yml, formal.yml and downstream.yml trigger exactly as gate.yml does (a wt2 push, workflow_dispatch, formal.yml's nightly schedule beside; no pull request, whose branch every landing pushes, A23E4; no branches-ignore), each job with no `needs:` under the closure predicate, so a plain landing runs none of them; the closure predicate is one text in gate.yml's run-name, its closure job and those jobs (a dispatch or schedule, or a pushed head with a line `Closes: C<digit>…`, grep's `^Closes: C[0-9]+` spelt for an expression, A23E6); AGENTS.md says so, its table a row of its own; and test/smoke_times.tsv, which deals the smoke parts, lists exactly smoke's groups and xfail groups (smoke.jl's and those of the files it includes), each with a number of seconds for 1.12 and for 1.13 (smoke's dealing errors on a missing file, a duration that is no number and a group with none, dev/AUDIT.md A17P9). Batch 101 passed ratchet, probes and smoke on both versions, then broke a runtests family on CI (2026-10-07); until 2026-10-20 a push waited for this run and CI's (~2 h a landing; dev/CHARTER.md C10)",
        () -> begin
            local v = gate_matrix_misses(gate_matrix_files())
            local n = gate_matrix_negatives_missed()
            foreach(x -> println("    ✗ ", x), n)
            v + length(n)
        end),
    "L162_the_gate_has_a_budget" => ("the full matrix gives its verdict in minutes, though it never holds a landing (L153): every lane of `bash dev/lanes.sh`'s default run on CI's runners (gate.yml, one job each) within a budget of 20 minutes per lane job, the lane job's `timeout-minutes: 20` exactly, so a slow lane and a hung one are both cut at the budget, red, and fail-fast cancels the rest, and gate.yml holds no other timeout; dev/gate.sh reads the budget from gate.yml's lane job (one source), prints the slowest lane job against it and marks a job past it; AGENTS.md's enforcement table names `bash dev/gate.sh` as the full matrix at clause closure (`Closes: C<n>`), on #128's merge head and on dispatch. The budget is admitted by five consecutive green runs on the final matrix, cold-cache runs (a new gate branch) among them, each with every lane job <= 0.95 B = 1140 s; it is lowered only, never raised: a lane past it is rebalanced or split first (Dale 2026-10-09, the gate \"~15-20 min\"); intent: a closure matrix gives its verdict while its red is still the next item; band: 20 minutes per lane job, GitHub's own timeout its edge (dev/CHARTER.md C10)",
        () -> begin
            local n = gate_budget_negatives_missed()
            foreach(x -> println("    ✗ ", x), n)
            gate_budget_misses(gate_budget_files()) + length(n)
        end),
    "L154_planned_cites_rows" => ("a clause's Planned text cites dev/MARCH.md rows, never findings, and every row names its clauses: no finding ID in any clause's Planned text; every row it cites exists; each row names in its Clause column exactly the clauses whose Planned cites it, and a row that names none (1.M the merge, 1.P post-merge) is cited by none; and every finding the latest dev/AUDIT.md entry's Resolution leaves open on a row (a MARCH row 1.<x> or a ledger row D<n>) sits on that row, until a commit after the entry's own carries a `Fixes:` line naming it, a line listing finding IDs alone (dev/hooks/commit-msg refuses any other, and a partial fix's `Narrows: <ID> — <what>` frees no row, A81S3), and every row it names exists (A32E3). Audits then lengthen MARCH rows and their own entries, not the charter (A3P4). Behavior, run here: a planted entry's five open findings, read, and four planted rows and fixes answer as stated (dev/CHARTER.md C0)",
        () -> begin
            local rx = r"\b(A\d+[A-Z]\d+|[BEHMPS]\d+)\b"
            local rowid = r"\b1\.[A-Z]\d*[a-z]?\b"
            local charter = read(joinpath(ROOT, "dev", "CHARTER.md"), String)
            local plan = read(joinpath(ROOT, "dev", "MARCH.md"), String)
            local rows = Dict{String,Set{String}}()
            for l in split(plan, '\n')
                local m = match(r"^\| (1\.[A-Z]\d*[a-z]?) \| ([^|]*) \|", l)
                m === nothing && continue
                rows[m.captures[1]] = Set(String[x.match for x in eachmatch(r"C\d+", m.captures[2])])
            end
            local v = 0
            local cites = Dict{String,Set{String}}()
            for blk in split(charter, r"\n(?=- \*\*C\d+)")
                local h = match(r"^- \*\*(C\d+)", blk)
                h === nothing && continue
                local i = findfirst("Planned:", blk)
                i === nothing && continue
                local seg = blk[first(i):end]
                local j = findfirst("\n## ", seg)
                j === nothing || (seg = seg[1:first(j)])
                v += length(collect(eachmatch(rx, seg)))
                for r in eachmatch(rowid, seg)
                    haskey(rows, r.match) || (v += 1)
                    push!(get!(cites, r.match, Set{String}()), h.captures[1])
                end
            end
            for (r, cs) in rows
                cs == get(cites, r, Set{String}()) || (v += 1)
            end
            local f = vcat(findings_off_row_here(), findings_negatives_missed())
            foreach(x -> println("    ✗ ", x), f)
            v + length(f)
        end),
    "L148_changes_are_audited" => ("every change is audited against the charter soon after it lands, beside the work, never holding a landing (AGENTS.md, the anti-drift audit; Dale 2026-09-30, restated 2026-10-28: audits run beside the work and never block a landing, dev/LEDGER.md D21): every dev/AUDIT.md entry names the commit it audited through, an ancestor of HEAD, each entry's range starts at the one before it (the entries chain, A2P5), and every entry covers the four areas (builder; collection and planning; emission and diagnostics; enforcement and prose) with its findings and how each was resolved; the audit lag, the commits past the last entry's, merges not counted, is printed, never a failure. With no git history the check fails, never skips; intent: every change is read against the charter soon after it lands; band: within 5 commits of the head, its edge a printed note, never a failure. Behavior, run here: four planted logs answer as stated (dev/CHARTER.md C0)",
        () -> begin
            local audit = joinpath(ROOT, "dev", "AUDIT.md")
            isfile(audit) || return 1
            local anc = sha -> success(`git -C $ROOT merge-base --is-ancestor $sha HEAD`)
            local v = vcat(audit_log_faults(_text(audit), anc), audit_log_negatives_missed())
            foreach(x -> println("    ✗ ", x), v)
            local last = audit_last_through(_text(audit))
            if last !== nothing && anc(last)
                local lag = parse(Int, readchomp(`git -C $ROOT rev-list --count --no-merges $last..HEAD`))
                println("    · audit lag: $lag commit(s) past the last entry's $(first(last, 8)) (target: at most $AUDIT_LAG_TARGET; ",
                        lag > AUDIT_LAG_TARGET ? "an audit is due, " : "", "a report, never a failure: D21)")
            end
            length(v)
        end),
    "L129_plan_holds_only_open_work" => ("dev/MARCH.md lists open work only — at most 60 lines, no finished row (`| done |`) and no results section — and dev/HISTORY.md stays an archive of short entries (at most 160 lines, each `## ` entry at most 25). Finished work leaves the plan in the commit that closes it; results live in commit messages and this harness's output; intent: the plan and the history stay short enough to read whole; band: the caps above, their edge (dev/CHARTER.md C9) Behavior, run here: planted plans and histories answer as stated",
        () -> begin
            local v = vcat(plan_faults(_lines(joinpath(ROOT, "dev", "MARCH.md")), _lines(joinpath(ROOT, "dev", "HISTORY.md"))),
                           plan_negatives_missed())
            foreach(x -> println("    ✗ ", x), v)
            length(v)
        end),
    # ── the NIR boundary (frontend/nir.jl) is codegen's one reader of Julia's typed IR ──
    "L126_ratchets_terminate_at_zero" => ("dev/CHARTER.md rule 2: a ratchet's only terminal state is 0. No ratchet description may declare a floor or its sites legitimate/reclassified — a site that belongs moves into an exact per-site allowlist with its anchor, a reviewable diff. Behavior, run here: planted descriptions answer as stated",
        () -> begin
            local v = vcat(ratchet_floor_faults(METRICS), ratchet_floor_negatives_missed())
            foreach(x -> println("    ✗ ", x), v)
            length(v)
        end),
    "L202_constructions_have_precedents" => ("every closed sum or construction in src carries its precedent, as every definition carries its parity anchor (R32): each @enum, each `@closed` sum and each definition a STRICT_KINDS construction names has `precedent(<ecosystem>: <mechanism>[, <anchor>])` on its line, in the docstring directly above it or in the comment lines above that (Rust's sealed enums and exhaustive match, dart's enums and sealed classes, wasm's types); an abstract type is an open hierarchy, neither a closed sum nor a construction, and carries its parity(...) alone; one with no precedent anywhere is an invention and waits for Dale (2026-10-21). Behavior, run here: eight planted definitions answer as stated (dev/CHARTER.md C0)",
        () -> begin
            local v = vcat(precedent_missing_in_src(), precedent_negatives_missed())
            foreach(x -> println("    ✗ ", x), v)
            length(v)
        end),
    "L203_audit_asks_disguise_and_precedent" => ("each dev/AUDIT.md entry from the L203_FIRST_ENTRY-th on whose range changes src or ext carries a `stopgap in disguise:` line (is a claimed construction a scan, an allowlist or a test?) and a `precedent:` line (which ecosystem holds each closed sum or construction it audits?); with no git history an entry counts as changing src (Dale 2026-10-21). Behavior, run here: five planted entries answer as stated (dev/CHARTER.md C0)",
        () -> begin
            local audit = joinpath(ROOT, "dev", "AUDIT.md")
            local entries = isfile(audit) ? split(_text(audit), r"\n(?=## )")[2:end] : String[]
            local v = vcat(audit_lines_missing(entries; touches_src=audit_range_touches_src), audit_lines_negatives_missed())
            foreach(x -> println("    ✗ ", x), v)
            length(v)
        end),
    "L204_requirements_are_checks" => ("Dale's requirements are the rows of dev/LEDGER.md, each in his words with its date, its why and the checks that enforce it (Dale 2026-10-21: \"MAKE SURE you actually bake our reqs INTO programmatic checks — not just hoping that memory works\"): dev/CHARTER.md names dev/LEDGER.md; its IDs only increase, none reused or renumbered, and a requirement Dale replaces or drops is deleted with its row, never kept marked superseded (Dale 2026-11-04: \"do NOT keep stale bloated rules around -- delete and do not mark superseded\"); each cites a check of this file, a clause of dev/CHARTER.md (every check that clause cites) or an existing test, hook, script or workflow by path, or names the dev/MARCH.md row where its planned check is written (`planned: <row>`, the row existing); a row carries its rule for agents, a row stating a number its intent and band; and every check of this file serves a row, directly or through a clause the row cites: a check that serves no requirement is noise. And the climb's rules state its numbers as its driver holds them (D47; council round 4, A1: a HILL.md that differed stopped every loop, and nothing kept it from landing): dev/climb/HILL.md's paragraph between `<!-- defaults:begin -->` and `<!-- defaults:end -->` is exactly the one dev/climb/defaults.py generates from DEFAULTS, so a number changed in one place alone cannot land, and the driver's loops only note a difference. Behavior, run here: seventeen planted ledgers and an empty one answer as stated, and HILL.md as it is passes while a number changed by hand, the paragraph removed and a value DEFAULTS does not hold are each refused, and the climb's driver imports under a scratch state while a copy with a syntax error planted does not (O5-9: a driver that fails to import kills every loop silently), on macOS and on Linux alike: dev/climb/door.py reads this boot on the branch its host takes, parses the other platform's text (kern.boottime's seconds, /proc/stat's btime) and refuses an unreadable text of either and an unknown platform, and the build users dev/climb/setup-users.sh makes are the ones dev/climb/door.py runs as, a user added on one side alone refused (D-E), and the judge's modules are named once, test/corpus_loader.jl's JUDGE_MODULES, exactly the modules the judge's files define and WasmTarget, a list missing the verdict's or naming a module no judge file defines refused (spec v17 Y6) (dev/CHARTER.md C0)",
        () -> begin
            local v = vcat(ledger_faults_here(), ledger_negatives_missed(), hill_negatives_missed(), climb_import_negatives_missed(),
                           boot_negatives_missed(), door_users_negatives_missed(), judge_modules_negatives_missed())
            local jm = judge_modules_fault(read(joinpath(ROOT, "dev", "climb", "core.py"), String), f -> read(joinpath(ROOT, f), String),
                                           _corpus_loader().JUDGE_MODULES)
            isempty(jm) || push!(v, jm)
            local du = door_users_fault(read(joinpath(ROOT, "dev", "climb", "setup-users.sh"), String), read(joinpath(ROOT, "dev", "climb", "door.py"), String))
            isempty(du) || push!(v, du)
            local hill = hill_faults_of(read(joinpath(ROOT, "dev", "climb", "HILL.md"), String))
            isempty(hill) || push!(v, hill)
            local imp = climb_import_fault(joinpath(ROOT, "dev", "climb"))
            isempty(imp) || push!(v, "dev/climb/climb.py does not import under a scratch state: " * imp)
            foreach(x -> println("    ✗ ", x), v)
            length(v)
        end),
    "L205_quantities_state_intent_and_band" => ("a number in a check is a target with its intent and band, never a tripwire (Dale 2026-10-21, a gate run blocked at 61 s against an under-a-minute goal: \"misinterpreted stupidly\"): every lock or ratchet whose description states a budget, a target, a cap or a limit as a number with its unit (QUANT_RX: seconds, minutes, lines, chars, a percentage, commits, landings, jobs, times) states its `intent:` and `band:` there, and fails only outside the band; intent: Dale's numbers say what he wants; band: each check's own, stated beside its number. Behavior, run here: seven planted descriptions answer as stated (dev/CHARTER.md C0)",
        () -> begin
            local v = vcat(String["$id states a number without its intent and band" for id in
                                  quantities_without_band([_short_id(k) => d for (k, (d, _)) in vcat(METRICS, LOCKS)])],
                           quantity_negatives_missed())
            foreach(x -> println("    ✗ ", x), v)
            length(v)
        end),
    "L206_agents_md_carries_the_ledger" => ("AGENTS.md, the file every agent reads first, carries every requirement of dev/LEDGER.md (Dale 2026-10-21: his desires were \"put into memory and lost or ignored by subagents\"): the lines between `<!-- ledger:begin -->` and `<!-- ledger:end -->` are exactly `- **D<n>** <rule for agents>` for each row, in the ledger's order, so the list is generated from the ledger, and the lock prints the block it should hold when they differ. Behavior, run here: six planted files answer as stated (dev/CHARTER.md C0)",
        () -> begin
            local agents = joinpath(ROOT, "AGENTS.md")
            local rows = first(ledger_rows(isfile(LEDGER_PATH) ? _text(LEDGER_PATH) : ""))
            local v = vcat(agents_ledger_faults(isfile(agents) ? _text(agents) : "", rows), agents_ledger_negatives_missed())
            foreach(x -> println("    ✗ ", x), v)
            length(v)
        end),
    "L218_rejections_a_closed_sum" => ("the rejections are a closed sum by construction (dev/MARCH.md 1.A2c, Dale 2026-10-21: strict means the wrong choice cannot be written): src/julia/reject.jl's `Rejection` is a `@closed` `Union` of six concrete structs (Unported, Unquarantined, OutsideSubset, ProgramError, InvalidModule, Internal) that subtype nothing, so no module adds a kind without editing that line, and `_reason` is an `@exhaustive` match over it, one arm per kind; construction_check(::Val{:Rejection}) asserts both when WasmTarget loads, then every match over the package's sums (check_sum_matched), and this lock only calls it, with its plants (sum_negatives_missed: a kind under an open abstract type, an abstract kind, an undefined kind, a sum of one kind and a sum that is no Union each refused by @closed, a sum of concrete kinds recorded) (dev/CHARTER.md C6)",
        ConstructionLock(:Rejection)),
    "L219_no_open_hierarchy_passes_for_closed" => ("no open hierarchy passes for a closed one (dev/AUDIT.md A33S1): every abstract type WasmTarget or a submodule defines is a registered construction (construction_check(::Val{<name>}) has a method) or a dart abstract class's mirror whose definition carries `@parity` (an entry of the registry naming it, src/julia/parity.jl), so a closed sum is a `Union` or an `@enum` by its type, never by its comment; construction_check(::Val{:check_no_open_abstract}) asserts it last when WasmTarget loads (check_no_open_abstract, by reflection over the module's bindings), and this lock only calls it, with its plants (an open abstract type and one in a submodule each refused, a dart mirror with its anchor passed) (dev/CHARTER.md C5)",
        ConstructionLock(:check_no_open_abstract)),
    "L221_nir_statements_a_closed_sum" => ("NIR's statements are a closed sum of Julia's optimized IR forms by construction (dev/MARCH.md 1.A10; ledger D3: Julia's IR is the ground truth, never re-guessed): src/julia/nir.jl's `NirStmt` is a `Union` of one concrete struct per statement form of Julia's optimized IR (call, invoke, new, foreigncall, boundscheck, the GC preservation pair, leave, pop_exception, the_exception, loopinfo, throw_undef_if_not, cfunction, invoke_modify, goto, gotoifnot, return, unreachable, phi, pi, enter, upsilon, phic, nothing, a GlobalRef read), each holding Julia's own operands, that subtype nothing, `@closed`, and `stmt_form` an `@exhaustive` match over it, one arm per kind; construction_check(::Val{:NirStmt}) asserts both when WasmTarget loads, then every match over the package's sums (check_sum_matched), and this lock only calls it, with its plants (sum_negatives_missed, as L218's: a kind under an open abstract type, an abstract kind, an undefined kind, a sum of one kind and a sum that is no Union each refused by @closed, a sum of concrete kinds recorded) (dev/CHARTER.md C5)",
        ConstructionLock(:NirStmt)),
    "L222_nir_operands_a_closed_sum" => ("NIR's operands are a closed sum of Julia's optimized IR operand forms by construction (dev/MARCH.md 1.A10): src/julia/nir.jl's `NirValue` is a `Union` of NirSSA, NirArgument, NirGlobal and NirConst, a literal held as Julia's own `Core.Const`, that subtype nothing, `@closed`, and `value_form` an `@exhaustive` match over it; construction_check(::Val{:NirValue}) asserts both when WasmTarget loads (check_sum_matched), and this lock only calls it, with its plants (sum_negatives_missed, as L218's) (dev/CHARTER.md C5)",
        ConstructionLock(:NirValue)),
    "L220_closed_world_typestate" => ("every stage after the strict subset's check takes the ClosedWorld Julia's trim verifier accepted, by construction (dev/MARCH.md 1.A7, ledger D32): src/julia/subset.jl's ClosedWorld has one constructor method, which takes the token _SubsetToken, and the token one constructor method, both defined in subset.jl, so compile's next stage, compile_world, takes a ClosedWorld only a holder of the token makes; construction_check(::Val{:ClosedWorld}) asserts it when WasmTarget loads (check_sole_constructor, by reflection over both method tables), and this lock only calls it, with its plants (construction_negatives_missed: a second constructor, a constructor taking no token, a constructor defined in another file and a token with a second constructor each refused, a sole constructor taking the file's token passed). Who may call the constructor is no construction in Julia, which has no module privacy: L224 reads it, a stopgap NIR's typestate is the same construction: the NIR a later stage reads, dart's Kernel Component, is a NirWorld, whose one constructor method takes the token _NirToken, both defined in src/julia/nir.jl, and build_nir, which takes a ClosedWorld, makes it (the lead's ruling on the Kernel table; A41-M2: a Vector{NirBody} anyone can build reopens the road past ClosedWorld's token); construction_check(::Val{:ClosedWorld}) asserts both typestates, with the same plants. A ClosedWorld also holds every runtime root, as dart's tree shaker roots every procedure carrying `@pragma(\"wasm:entry-point\")` in every program (pkg/vm/lib/transformations/type_flow/native_code.dart:144 PragmaEntryPointsVisitor.visitProcedure; the lead's ruling, 2026-11-01): RUNTIME_ROOTS (src/julia/packages.jl) is dev/skeleton.jl's generated block, never written by hand, each `(module path, name)` a Runtime port whose anchored dart declaration carries the pragma, read by the skeleton's dart reader at the pin, or a function of Julia's own runtime (src/julia/runtime/rtutils.jl's section of Julia's runtime: its raisers, jl_egal, a type tag's type), which every Julia process links whole, so no demand keeps one out; check_subset queues every root beside the entry and rejects, Internal, a queued root missing from what Julia inferred; construction_check(::Val{:ClosedWorld}) asserts each root names one method (check_runtime_roots), with its plants (a missing function, a function of two methods and a missing module path each refused; one method and the runtime's own roots passed; a port without the pragma not rooted, one with it rooted; a function added to the section rooted, one outside it not) (dev/CHARTER.md C6)",
        ConstructionLock(:ClosedWorld)),
    "L224_closed_world_makers" => ("no method of WasmTarget but check_subset names _SubsetToken or makes a ClosedWorld, read in every method's lowered code when the package loads (check_closed_world_makers, check_sole_maker: each operand resolved to its binding through SSA statements, getproperty and getfield of a module; a call of ClosedWorld, a :new or :splatnew of either, a jl_new_struct foreigncall; outside WasmTarget's reflection files, an @generated method, an eval, include_string or include in any operand position, or a module lookup by a computed name refuses the load; the maker matched as its one Method). A stopgap by its kind, never a construction: Julia has no module privacy, so the wrong choice stays writable and this read finds it, and package extensions lie outside it (dev/AUDIT.md A36S3, A37S1, A38). Behavior: closed_world_makers_negatives_missed plants ten roads past the maker as real methods, each refused, and a clean package passed (dev/CHARTER.md C6)",
        () -> begin
            local wt = Base.require(Base.PkgId(Base.UUID("9f3a1415-1112-405b-ae89-c61daf9872bd"), "WasmTarget"))
            local v = vcat(Base.invokelatest(getfield(wt, :check_closed_world_makers)) == 0 ? String[] : ["check_closed_world_makers is not 0"],
                           closed_world_makers_negatives_missed(wt))
            foreach(x -> println("    ✗ ", x), v)
            length(v)
        end),
    "L210_file_map" => ("a file of src/ outside src/julia loads only through `include_dart(\"<file>.dart\", ...)` (Dale: dart2wasm 1:1 file for file, dev/LEDGER.md D1): each path a key of the pin table DART_FILES, its path under the pinned sdk's pkg/ (or of LLVM_FILES, a port under src/llvm, or of RUNTIME_FILES, dart's patch libraries under the sdk's sdk/lib/_internal/wasm, a port under src/runtime loaded into Runtime, with plants: a runtime file outside the table refused, a listed one with no source and an unlisted source each failing), loaded into its module (DART_MODULES: one per dart package, Dart2Wasm and WasmBuilder, and one per library dart imports under a prefix, WasmBuilder.IR, Dart2Wasm.Util and Dart2Wasm.JS, declared in src/julia/packages.jl), in two passes, every file's type declarations first, each after those its supertype and field types name, two declarations that need each other refused, then the rest; when WasmTarget has loaded the files it loaded are exactly the .jl files under src/ outside src/julia, src/WasmTarget.jl aside, read from the directory listing, never from text, every directory an include dependency by its listing; construction_check(::Val{:include_dart}) asserts it when WasmTarget loads (check_include_dart), and this lock only calls it, with its plants (a file loaded otherwise and an included file with no source each refused, a dart file outside the pin table refused by include_dart, a directory whose every file is included passed; a method naming a type a later file declares loaded, two declarations that need each other refused, one name in a package and its prefixed library's module loaded in both, each key's module). The map made exact (the lead's ruling, A46S2): dev/skeleton.jl, run in this lock (its verdict kept in the common dir, wt-skeleton-faults/, per file as Base keys an image per include: a shared key, dev/cache_key.sh's over the generator, its scope, its image, this file and the key (with the pinned checkouts' heads and the julia build), under which the two readers' agreement is kept, and each in-scope file's diff under that key with its own src file's content and the src anchors touching it, the joins across files computed each run, the lock's note naming the key and the hits; its plants never cached, among them an edit only to the generator and only to this file each a new shared key, and a file's key kept by another file's edit and changed by its own and by an anchor touching it), finds its two dart readers agreeing on every in-scope file, every in-scope src file exactly what it writes from the pin (each stub regenerated in place, each filled definition kept) and no KERNEL_TYPES row stale; its plants on the first in-scope file holding a stub and a filled definition: a hand-edited stub, a deleted stub and a stale row each refused, an edited filled definition passed. The overlay table beside it (PATCH_FILES, dart's @patch libraries and GPUCompiler's overlay method table its precedent): a file of src/patch loads only through `include_patch`, after every other file, each a key of PATCH_FILES, and the files it loaded are exactly the .jl files under src/patch (check_include_patch); every method of WasmInterpreter's METHOD_TABLE lies in a file under src/patch, inside a `@quarantine` definition whose API is the Base function the overlay replaces (check_patch); construction_check(::Val{:include_dart}) asserts both, with their plants (patch_negatives_missed: an overlay file outside the table refused by include_patch, a listed one with no source and an unlisted source each failing; an overlay outside the patch directory, one under a @quarantine naming another function and one under none each refused; one under its @quarantine and WasmTarget's own overlays passed). Every overlay, and every operation of src/julia/wasm_array.jl its native bodies run, answers over the overlay table what it answers natively, Julia's inferred return type at its signature in both tables (check_overlays_agree, A69S3: a cycle through an overlay infers Union{} there), with its plants (an overlay whose helper calls the overlay's own method refused; one answering as Base does passed); and an effects claim (@assume_effects, a Method's purity) stands only on an overlay keeping the claim of the Base method it replaces, any other WasmTarget method's refused (A75S6), with its plants (an overlay keeping its Base method's claim passed; one claiming effects its Base method lacks refused; a claim outside any overlay refused); a call-site claim (an @assume_effects on an expression, its bits in the lowered ssaflags above NUM_IR_FLAGS) and an @ccall's claim (its foreigncall's calling convention) refused on any WasmTarget method (A78E2), with plants (each refused). And src/julia/packages.jl's import blocks are exactly what dev/skeleton.jl writes, each module's src/julia names its files use, and Base's and Core's unexported names and the other package modules it uses, every import of each module, each name read from its files with Julia's scope rule (a local, an argument or a loop variable no global), so no lane edits an import by hand and a regenerated file loses none (a block missing a name, a hand-added import in one, or an import outside every block, refused); the blocks' grammar read alike by the generator, the merge driver dev/merge_packages.sh (its blank keeps every line but those inside the import blocks and the runtime's roots) and the debt-body rule (its import blocks), a driver whose marker does not follow the generator's refused (A92S3) (dev/CHARTER.md C2)",
        ConstructionLock(:include_dart)),
    "L211_anchor" => ("every definition outside src/julia carries `@parity \"<file>.dart:<line> <Symbol>\"`, the dart definition it copies at the pin (Dale: dart2wasm 1:1 through and through, dev/LEDGER.md D1): the macro refuses, at the definition's line, an anchor not of that form or whose file is no key of DART_FILES, a file in src/julia or one include_dart did not load, and a Julia name other than the one rule's (snake; a dart operator, toString or hashCode the Base function DART_BASE names alone; a Julia keyword name written var\"<name>\"), and expands `@unported` into a body rejecting with the anchor; when WasmTarget has loaded, every method it or a module under it defines is matched by identity to the definition whose evaluation made it (the world its evaluation spanned), and lies in that definition (its file, a body Julia gives no location, or the methods Julia's @enum writes for the enum it declares), and every binding is a marked definition's, by reflection over the method table and the bindings; construction_check(::Val{:parity}) asserts it (check_parity), and this lock only calls it, with its plants (an unmarked method, an unmarked binding, a Base method on a marked definition's line, an unregistered @enum, an anchor outside the pin table or with no line, a name not the rule's, a keyword name with a trailing _, toString as to_string, @parity in src/julia or in a file include_dart did not load, @unported outside @parity or with a body each refused; marked definitions, a registered @enum, var\"export\" and Base.show and Base.hash for toString and hashCode passed, an @unported stub rejecting with its anchor, and an @unported struct with no value, neither a singleton instance nor a constructor that returns; the snake rule; anchor_of reading a definition's anchor by the object it binds and refusing an unmarked one) (dev/CHARTER.md C2)",
        ConstructionLock(:parity)),
    "L212_quarantine" => ("every definition in src/julia carries `@quarantine \"<necessity>\" <Module.api>`, what Julia forces and dart lacks and the Julia API it relies on (Dale: the Julia compiler is the ground truth, dev/LEDGER.md D3): the macro refuses, at the definition's line, an empty necessity, an API that is not a qualified name, does not resolve, or that the definition's own text does not reference (a name, qualified name or GlobalRef resolving to it, or the form that stands for it: a module for Core.Module, a type declaration for Core.DataType, an interpolated string for Base.string), and a file under src/ outside src/julia; when WasmTarget has loaded, every method it defines in src/julia is matched by identity to the @quarantine definition whose evaluation made it and lies in it, a marked module's body holding none but Julia's eval and include, and every binding is a marked definition's, by reflection; the registry's own definitions carry it too, registered through the functions the macro expands to; construction_check(::Val{:quarantine}) asserts it (check_quarantine), and this lock only calls it, with its plants (an unmarked src/julia method, an unmarked method in a marked module's body, an unresolvable, unqualified or unreferenced API, an empty necessity and @quarantine outside src/julia each refused, marked definitions passed). The interpreter's package (lib/WasmInterpreter, GPUCompiler's to CUDA.jl its precedent): each definition it holds, but Julia's eval and include and a helper named `_...`, is declared in src/julia, a @quarantine binding whose API is the package's binding and whose value is it, and no declaration names anything else (check_package_declared, in the same assertion), with its plants (a definition undeclared, a declaration of the helper and a declared binding holding another value each refused; every definition declared, and WasmTarget's own, passed) (dev/CHARTER.md C2)",
        ConstructionLock(:quarantine)),
    "L213_anchors_resolve" => ("every anchor resolves at the pin (Dale: dart2wasm the structural oracle through and through, dev/LEDGER.md D1): the dart line an @parity anchor names declares its symbol at the commit dev/PARITY_MASTER.md pins, read from the checkout of dart-lang/sdk at ~/.cache/wasmtarget/dart-sdk (dev/fetch_dart_sdk.sh; CI fetches it): `X` a top-level declaration at column 0 or X's unnamed constructor in its body, `X.m` a member at column 2 of X's body, a bare `m` a member of an unnamed extension; where the checkout exists @parity refuses an anchor that does not resolve at the definition's line, the load checks every anchor of WasmTarget, and construction_check(::Val{:check_anchors_resolve}) requires the checkout, so this lock, which only calls it, fails without one; with its plants (an anchor moved a line, one in another declaration's body, at a comment, past the end and a member's line read as its class each refused; every declaration form resolving; a planted checkout's HEAD read; PIN the pinned commit); an LLVM anchor (dev/LEDGER.md D42) likewise resolves at the llvm pin, LLVM_PIN, in the checkout at ~/.cache/wasmtarget/llvm-project (dev/fetch_llvm.sh), `X` a class, struct or function at column 0 and `X::m` an out-of-line member at column 0 or a member at column 2 of X's body, with its plants (each C++ form resolving; a moved line, a call in a body, a comment, a continued parameter line, past the end, a member's line as its class, another class's member and a free function as a member each refused; an anchor outside LLVM_FILES refused; LLVM_PIN the pinned commit). The third pin, Julia's own C and C++ sources at JULIA_PIN, the commit of the julia WasmTarget runs (dev/LEDGER.md D45; JULIA_FILES, dev/fetch_julia.sh, ~/.cache/wasmtarget/julia): an anchor `julia/src/<unit>.<c|cpp|h>:<line> <X>` resolves as an LLVM anchor does, a C function, a struct's typedef, a tag's typedef, a macro or a builtin's JL_CALLABLE; its plants: each form resolving in a planted checkout, a moved line, another typedef, a file the pin lacks and a unit outside JULIA_FILES each refused, its parts read, every unit of JULIA_FILES a file of the checkout; a unit of Base or of Julia's compiler in Julia (julia/base/<name> or julia/Compiler/src/<name>, its .jl) whose anchor's line begins a definition of its symbol, read by Julia's parser, with plants (a const, a macro, a struct, a short-form and a long-form function resolving, in base and in the compiler; a struct's field and an assignment in a body refused; a call in a body, a comment and another definition's name refused; an LLVM .jl anchor not read; a precedent there resolving and one at a body line refused); JULIA_PIN the commit dev/PARITY_MASTER.md pins with its version, and a julia of that version's series (1.12.x) runs it or the pin moves with it, a julia of another series (1.13) comparing nothing (A66E3), with plants (the pinned julia passing, another series passing, the series at another commit, the version at another commit, a pin the master does not name and a master naming no version each refused). A pin derived from it, utf8proc, Julia's own C dependency (D42, D45): JuliaStrings/utf8proc at the commit UTF8PROC_SHA1 in deps/utf8proc.version names in the julia checkout at JULIA_PIN, read there by the resolver and by dev/fetch_julia.sh, which checks it out at ~/.cache/wasmtarget/utf8proc, never typed: `utf8proc/<file>.<c|h>:<line> <X>` and `precedent(utf8proc: <file>.<c|h>:<line> <X>)` resolve as a Julia C anchor does, a missing checkout refusing, located, with the command that makes it; dev/PARITY_MASTER.md records the commit the julia checkout names; a @parity naming utf8proc refused (its ports are src/patch overlays); with plants (an anchor's parts read, a .cpp file and a C++ member refused, a function resolving in a planted checkout, a moved line, another name and a file the pin lacks refused, a precedent and a reason's anchor resolving, a precedent at a moved line, another name, a .cpp file and with no checkout refused, the record passing, a record of another commit and a version file naming none refused). And D45's pinned sources (check_quarantine_pinned, run with the anchors when the package loads): every @quarantine's reason carries a pinned anchor that resolves or a `precedent(<ecosystem>: <file>:<line> <symbol>)` that resolves in its ecosystem's pinned checkout (dart, llvm, julia or utf8proc; another ecosystem has no pin table and is refused), unless the exact debt list dev/quarantine_unpinned.txt names it (one line per definition: its file and names, or its file and signature as written where the file quarantines several methods of one name), and a line naming a definition now pinned or gone refuses, so the list only shrinks; every anchor, path citation and precedent a reason carries resolves, not only its first (A68S1), a second anchor or path citation off by a line refused beside one that resolves; its plants: the unpinned each listed passed; an unlisted unpinned one, an anchor with no checkout, a line naming a pinned definition and one naming a definition gone each refused; a citation of any file of the dart checkout by its path (pkg/front_end/..., sdk/lib/...) pins when it names a symbol its line declares as an anchor's line does (A66S3), a front_end citation, an external factory and an operator member resolving, and one at a moved line, one whose line only holds its symbol (a call), one naming no symbol and one naming a member its line does not declare refused; the pin form (1.K), `@quarantine pin\"<citation>\" \"<necessity>\" API def` or `@quarantine unpinned …`, a pin holding exactly one citation resolved at its pin and `unpinned` admitted only for a debt-listed definition, with plants (a resolving pin passed; a pin of two citations, one at a moved line, `unpinned` unlisted, a debt line naming a pinned definition and a pin neither a literal nor `unpinned` each refused); and the definitions no ecosystem has a counterpart for, readers of WasmTarget's own formats (A90E1, the lead's ruling), an exact allowlist dev/quarantine_no_counterpart.txt, `<key> — <why no counterpart exists>` (check_no_counterpart), each line naming an unpinned quarantined definition with its reason, a line with no reason, naming a definition whose reason pins a source, naming none, written twice or also on the debt list each refused, and L227 keeping it shrink-only once it exists; and a near-miss pin refused (check_precedent_kinds): a function whose every citation is a Julia type, or a type citing only functions, is no counterpart; with plants (each of those lines refused and a listed one admitted; a function citing only a struct refused, a function citing a function, alone or beside a struct, passed) (dev/CHARTER.md C2)",
        ConstructionLock(:check_anchors_resolve)),
    "L225_mirrors_name_their_form" => ("each mirror of a Julia form names the form it mirrors (Dale: the Julia compiler is the ground truth, dev/LEDGER.md D3; audit 39, A39S1): a quarantined type declaration whose Julia API its text does not reference is a mirror's claim (NIR's NirSSA names Core.SSAValue, NirCall Core.Expr, NirGoto Core.GotoNode, ...), recorded where it is written; when WasmTarget loads, every claim has a sample of exactly that form, built by Julia's own constructors and registered with its converter (mirror_samples!), every sample's mirror names the sample's type and comes back from converting it, and every registered sum's kinds each have a sample (NirValue, NirStmt); construction_check(::Val{:check_mirrors}) asserts it (check_mirrors), and this lock only calls it, with its plants (a mirror naming the wrong form, a sample converting to another mirror and a claim with no sample each refused; mirrors naming their forms passed) (dev/CHARTER.md C3)",
        ConstructionLock(:check_mirrors)),
    "L217_closed_sums_matched_exhaustively" => ("every Union WasmTarget binds is a @closed sum and every match over one is @exhaustive (Dale: \"we don't allow certain broken wasm patterns\", closed sums and an exhaustive match, dev/LEDGER.md D8): `@closed const X = Union{...}` refuses, where it is written, a sum of fewer than two kinds or a kind that is not a concrete type defined above it subtyping nothing; `@exhaustive v::X begin (k::K) => ... end` refuses a sum not @closed above it and a missing, extra, repeated, wildcard `_` or untyped-binder arm, and expands into an isa chain over the asserted subject; when WasmTarget loads construction_check(::Val{:closed}) refuses a Union binding no @closed declares and re-checks every recorded match against its sum (check_closed), and this lock only calls it, with its plants (an unclosed Union binding, a stale match record and each refused arm form; an exhaustive match taking each kind's arm) (dev/CHARTER.md C5)",
        ConstructionLock(:closed)),
    "L214_typed_signatures" => ("every method of a ported @parity definition declares each parameter (Dale: strict means the wrong choice cannot be written, dev/LEDGER.md D6): none untyped (Any), an unbounded type variable or a bare Vararg, read from each method's signature in the method table when WasmTarget loads, Any admitted exactly where the parameter's pinned dart type, read by name from the anchor's declaration, is dart's top type Object or Object? (the lead's ruling, 2026-10-29); an @unported stub and a quarantined definition (a Julia API's own types, the charter's named seam) are exempt; construction_check(::Val{:check_typed_signatures}) asserts it, and this lock only calls it, with its plants (an untyped parameter, an unbounded type variable and a bare Vararg each refused; a typed method and an untyped stub passed; Any where dart has Object or Object? passed, Any where dart has a narrower type or names no such parameter refused) (dev/CHARTER.md C4)",
        ConstructionLock(:check_typed_signatures)),
    "L215_typed_fields" => ("no field of a ported @parity struct holds Any, and a field holds nothing only where the dart class declares it T? (Dale: one source of truth, the field's type dart's, dev/LEDGER.md D5): read from each struct's field types when WasmTarget loads, the nullable fields against the pinned dart class where the checkout exists; a quarantined struct carries a Julia API's types, the charter's named seam; construction_check(::Val{:check_typed_fields}) asserts it, and this lock only calls it, with its plants (a field of Any, one of Vector{Any}, a nullable field dart declares non-nullable and one dart does not declare each refused; typed fields with dart's T? passed) (dev/CHARTER.md C4)",
        ConstructionLock(:check_typed_fields)),
    "L207_every_negative_runs_every_gate" => ("every lock's negative runs in every gate, inside this file (Dale 2026-10-21, after test/lock_negatives.jl's L195 plant rotted unseen until a landing touched that file): a lock calls, directly or through functions of this file, a function named `<name>_negatives_missed` that plants fixed text its own logic must answer, so the ratchet stage runs it on every landing; a negative in a family the gate's selection may skip counts for nothing. Every lock outside NEGATIVE_OWED has one; NEGATIVE_OWED lists exactly the locks that owe theirs, none with one and none that is no lock, and R45 counts it, so the list only shrinks and a new lock never joins it. Behavior, run here: four planted tables and four planted sources answer as stated (dev/CHARTER.md C0)",
        () -> begin
            local defs, thunks, calls = ratchet_source()
            local locks = String[_short_id(first(p)) for p in LOCKS]
            local v = vcat(negative_faults(locks, id -> reaches_negative(get(thunks, id, ""), defs, calls), NEGATIVE_OWED),
                           negative_rule_negatives_missed())
            foreach(x -> println("    ✗ ", x), v)
            length(v)
        end),
    "L208_src_keeps_moving" => ("the rebuild always has a lane porting compiler src, and a status leads with src progress (Dale 2026-10-21: \"how are things going? still in setup or actually building the src code??\"): `dev/ship.sh` prints dev/src_progress.sh's line after every landing, the one the landing's check ran it for (this lock, in the ratchet dev/check.sh runs), which prints the dart definitions src/ anchors and ports, read from WasmTarget's @parity registry, an @unported stub anchored and not ported (A35S1; 1.A4's generator defines the in-scope total; until legacy/ exists src/ is WT1's, so the rebuild's counts none) and the landings since src/ last changed, and from the fifth consecutive landing that changes nothing under src/ a note; intent: setup never passes for building; band: a note from 5 src-less landings on, never a failure. A definition counts ported with a body unless Julia's inference finds it never returns (its method inferred over its own signature, unoptimized, by the compiler's typeinf_frame: A64E2), its kind a gap's (Unported, Unquarantined) where a reject! in its typed code takes one, else Internal; an Internal one whose dart member at the pin throws first is DartThrow, counted, naming its throw's line, and one that is abstract DartAbstract, reported beside the headline and never in it, naming its declaration, each read by dev/skeleton.jl's reader (dart_kinds over its declarations' body forms), the one dart reader (A74S1); an Internal one whose every method's own signature holds a parameter of a type a NoCounterpart table registers (a const tuple of rows `key => (counterpart, why)` bound in WasmTarget or a module it declares, KERNEL_TYPES the first, a row registering its counterpart when that is a struct no value inhabits, one with a field of type Union{}), read from the signature and the tables and never from a name, is NoCounterpart, unreachable by construction, reported beside DartAbstract with its count and never in the headline, its row's reason listed by `kinds` (the lead's ruling of 2026-11-26, dev/progress_kinds.jl's no_counterpart_kinds), and every other Internal one stays Internal, to triage; a return type of Nothing whose typed code calls nothing but reject! for its effect or its returned value a guard and so a rejection (A72S1, output_target_table's form), its kind Guard, its own category beside Internal and never in the headline (A91S1: the guard rule's answer, not inference's), and a check's rejections alone (InvalidModule, OutsideSubset, ProgramError) a body; with plants (one rejection, a guard and then a rejection, a helper that only rejects, a guard returning nothing otherwise and one whose value a local no return reads holds, each a rejection; a call for its effect whose value goes to a local never read a body; a rejection whose kind the typed code does not fix refused, a method whose own signature matches no method of its own refused (a method deleted after its entry was taken, A75E3), and one Julia's inference gives no frame refused the same (a generator that throws, A78S1), each a located refusal, never a body (A74S2), the Rejection sum's kinds named in one table checked against the sum; a returning path, a check, a call for its effect and a call whose value is returned, each a body; a throwing dart body DartThrow at its throw's line past a comment, an abstract dart getter DartAbstract at its line, a dart body, a bodiless constructor and an enum neither; a definition taking a registered type NoCounterpart, naming its row's reason, and one taking a type several rows register read by the row its dart declaration names; a reject! with no uninhabited parameter, one taking a struct that only shares a registered type's name and is in no table, one taking an uninhabited struct no table registers, and an anchor one of whose methods lacks it, each Internal; a body taking a registered type a body; a row naming an inhabited type registering none; every KERNEL_TYPES row naming NoCounterpart registered; the line's NoCounterpart count beside DartAbstract's and never in the headline). The kinds are kept in the common dir (wt-rejection-kinds/) as Base keeps an image (stale_cachefile): files named by dev/cache_key.sh's key over the julia build and flags, the pinned checkouts' heads, the manifest, the dart reader and the program, each by path and content, and each file recording the inputs the kinds read, every include of each image of the tree loaded (WasmTarget's, the interpreter's) read from its header and every file the reader read (Skeleton.INPUTS), the newest whose record is unchanged read (`cache_key.sh --fresh`, any_includes_stale) (A78S2), read and written by one block (dev/progress_kinds.jl), the line naming the key and a hit or a miss; this lock reads the file's record naming the pin's file, the scope, WasmTarget's files and the interpreter's; with plants (the same inputs one key; an edit only to the reader, only to the program, only to a pin, a text moved between files and a pinned checkout's head moved, each another; a key computed with a tracked input missing, or with the julia's header failing, refused, A78E1; a record fresh as written, stale past an edit or a removal of an input and past a file added to a recorded directory (read by its listing, as Base reads a directory include), and refused recording none). And dev/ship.sh ranks a stack early as port work only when it changes src/'s code, read by the same program (`code <base> <head>`): a changed or removed line neither blank nor a comment (A66E4). Here: land runs the program, this tree's line is printed, the program on planted numbers (4 landings print no note, 5 print it), and its port class on a scratch repository (comments, blank lines and a file outside src/ no port; a changed and a removed line of code a port, and a change past a pipe's buffer; a base naming no commit refused) (dev/CHARTER.md C0)",
        () -> begin
            local v = src_progress_negatives_missed()
            local o, cache = src_progress_here()
            foreach(l -> println("    · ", l), split(rstrip(o), '\n'))
            startswith(o, "src: ") || push!(v, "dev/src_progress.sh printed no src line")
            # the kinds' file records what the load and the reader read (A78S2): the pin's file, the scope, WasmTarget's
            # includes and the interpreter's
            local recorded = Set(split(l, '\t')[2] for l in eachline(cache) if startswith(l, "#input\t"))
            for f in ("dev/PARITY_MASTER.md", "dev/skeleton_scope.toml", "src/WasmTarget.jl", "src/julia/parity.jl")
                f in recorded || push!(v, "the kinds cache $(basename(cache)) does not record $f, an input the kinds read")
            end
            any(startswith("lib/WasmInterpreter/"), recorded) || push!(v, "the kinds cache $(basename(cache)) records no file of lib/WasmInterpreter")
            occursin(SHIP_SRC_LINE, read(joinpath(ROOT, "dev", "ship.sh"), String)) ||
                push!(v, "dev/ship.sh does not print the src progress line after its landing")
            foreach(x -> println("    ✗ ", x), v)
            length(v)
        end),
    "L228_bounded_landing_check" => ("a landing's check runs the test set the climb's lander chose before it, from origin's code and state, and nothing else (the landing-check ruling R1-R3, R6, built 2026-11-11, waiting on Dale's word on C10's wording; dev/LEDGER.md D16: full suites on every landing cost the loop and answer a different question): dev/check.sh refuses before any Julia a landing with no set handed (WT_SRC_SET), a set its own user can write and a set made for another HEAD, and hands the set to every shard; dev/climb/door.py's land job gives the set from its run directory, which its user reads and cannot write; the cost table each landing's own processes rewrote (wt-src-instr.tsv, WT_SRC_COSTS_OUT, door.land_costs) is named by no code file; and src_margin_min_s (10-20), src_margin_checks (5-20), src_margin_start_s (20-40), src_margin_max_s (30-44), src_unverified_max (3-12) and fixfirst_max_landings (3-12) exist inside their bands in dev/climb/defaults.py; the target a landing's share is cut to is computed live by measure.src_target: its target is derived from measured checks once ten of the shape exist, from the stated start margin before (D14's band less three times the second-largest positive prediction error of the shape's last src_margin_checks landed checks, src_margin_start_s until that many exist, between src_margin_min_s and src_margin_max_s, spec v17 Z5; spec v20 F4), the share cut to it alone, the ship event recording it, and the hand-set target it replaced named by no code file. and the four the round-13 architect names are read where the driver writes them: the lander refuses a check's records that name a file outside the set it handed; a landing's green record is exactly the files its check reported green (never \"all\"); a red on test files alone runs its files at origin's head before any move is charged (R3); a fix-first landing clears a src-test red only when its check ran the file green. Behavior, run here: the driver's landing-check code is CALLED (test/climb_l228.py: src_target, src_set, the lander's verified_rows and origin_red, dev/src_verdict.sh, on a scratch repository and state with planted checks, a score record and shard records; spec v17 Z6) and reads no fault; ninety-one behaviour breaks planted in copies of it (a target of 10 ** 6, an empty share, a missing row accepted, an innocent move charged, a two-sided margin, a check standing with a file unrun, a known red read as the change's, a known red keyed by its first failure alone, a red's identity read as a set, a block after the canary's row read, records with a broken block grammar read, a void read as green; and no routine hold before a landing check (throughput P0, lander._land with ship.sh stood in): a check gated on a quiet machine again, the band judged whatever the machine read at the check's ends, an unjudged time read into the margin, Low Power Mode taken for quiet; and the rebased check and its bound (judge5 S1, judge6a F1, F2: the table's row of another judge kept, origin's case the table lacks judged as new, a label origin's corpus dropped sent to origin's measurement, a driver fault judging an item retried without a bound, a step before the landing whose fault aborts the round; and the shapes' charge (judge5 S2, judge6a F3, F4: a move's own refused record never charged, a move charged whenever the rerun reads, a git failure choosing the shapes' program not caught as OracleGap, a judge without test/oracle_read.jl read by a failed show; and a landed head's base seeded from its landing (throughput T3(i)): rows of another tree, another driver's rows, another judge's rows, a base measured meanwhile written over the seed's; and a driver fault's backoff ending when the driver's code changes: waiting whatever the driver, written with no driver, counted on from the old driver's; and a move's base costing nothing when it can (throughput T4, slots.move with its door stood in): an older base taken one label short, under another judge, from a file keyed by no driver's tree, a move measured at origin's head whatever is on file, a complete base read under the lock, a judge file a commit lacks naming the commit; a compiling process SIGKILLed from outside booked as its case's row; the report saying the week's pause whatever budget_holds; an item of more than one commit queued; the src-gap job (the files the landings' shares left unrun, run whatever else runs) never started by the lander's round, started when nothing is due, run in the score's lane, run again at a head it ran at, run at a head with its src record; and the model checker's jar in a landing (door.pins, dev/formal/run_tlc.sh): not mirrored, mirrored of another hash, downloaded inside a landing, run of another hash; and TLC inside the check profile (dev/formal/NoListenTLC.java): run with its RMI export binding a socket, the launcher's export binding one; and a measurement in flight never restarted by a landing (T5, modelled in dev/formal/MeasureLocks.tla): restarted by a check that needs no measuring role, its stop neither sent nor read back, land() without stops, the stopped time counted in the wall and the budget, no CONT, a reused pid taken for a mark's writer, the lander's next check past a `next` claim, a yielded measurement past a paused one's claim (two slots and the lander in the review's F1 ordering), a pause that ends without the lock (past its limit, or by an exception) continuing its processes before their reap; and the door's one root: a LOCKS moved apart from its TOP used as it stands, a run directory given under it, a measurement mark read from it; a move's measurement fault ending the move, measured again without end, a move's gate without the re-measure; a climber's run a landing's window stopped never resumed, one resumed though no window stopped it, the resume capped as a counted one, a window's span read unclipped; a plant the machine failed read as the commit's, the check's plant failure exiting as a red, ship.sh reading its 16 as any OTHER; a lander's rebase regenerating the generated blocks only when the merge driver ran, a regeneration the machine ended read as the commit's own; the score's parts at background QoS whatever score_background says; a move held by a test file too heavy at origin dropped instead, a file a commit shrank charged its recorded weight, no warning before a file reaches the band; the ring packed around an estimated own file, a split's new files estimated without its deleted file, a new file at its directory's average, a measured cost unused, a shard's first file charged the warm-up twice, a move refused on an estimate; a slot's move the driver failed: backing off as any infra, a driver fault's first wait retry_backoff_s) are each caught by what a call returns, each break run on its own section alone by the harness's runner (test/climb_l228.py: every section a child of its own under a hard limit that names it, a planted hang read as section 1 past its limit; the 2026-11-14 landing check's ratchet passed its 480-s hard limit when the negative ran the whole harness once a break), the harness and its negatives within L228_CPU_BUDGET_S of their children's CPU (intent: 175-275 CPU-seconds by where it runs, the harness once and each break's own section; band: 200-500 s, past it a fault, the wall time printed beside it; a section burning CPU reads past a budget of 2, the budget's own negative); and fourteen text breaks of what only the text shows (check.sh's refusals, the door, the deleted table, the keys) are each named. Two static stopgaps on what a test process can reach (spec v17 Z4; proposed apart as L229 and L230), each file read through Julia's parser: src/ loads no Test and names no `Test.`, `exit`, `atexit`, `_WT_` name or the records' variables; a file under test/src names no Test internal but its macros, no `exit`/`atexit`, WT_SRC_*, .wtd, git command, clock or date, and evals into no module but its own, past an exact allowlist each entry of which a file needs; seventeen planted reaches are each named (red's round-15 p7 among them). When each part runs (spec v18 Q5): the text checks and the reach negatives always; the behaviour harness with its negatives (D38) when the landing's diff from CHECK_BASE touches dev/climb, dev/src_verdict.sh, dev/check.sh, test/src_tests.jl, test/src_canary.jl, test/climb_l228.py or this file, when its range closes a clause (`Closes: C<n>`), or when no base can be read; the reach checks on the src and test/src files the landing changes, the whole tree with the allowlist's exactness when this file changes or the run is full (dev/CHARTER.md C10)",
        () -> begin
            local v = vcat(bounded_check_faults(read(joinpath(ROOT, "dev", "check.sh"), String),
                                                read(joinpath(ROOT, "dev", "climb", "door.py"), String),
                                                read(joinpath(ROOT, "dev", "climb", "defaults.py"), String), bounded_code(),
                                                read(joinpath(ROOT, "dev", "climb", "lander.py"), String),
                                                read(joinpath(ROOT, "dev", "climb", "measure.py"), String)),
                           bounded_check_negatives_missed(), reach_negatives_missed())
            # spec v18 Q5: the behaviour harness and its negatives (D38: together) when the landing touches what they
            # test or closes a clause; the reach checks on the files it changes, the whole tree when it is full
            local sc = l228_scope()
            # what the scope decided, for dev/check.sh's D14 red line (D14_RED_HARNESS when the harness runs, D14_RED else):
            # written here, at the one place that decides it, never computed again by the check
            haskey(ENV, "WT_L228_SCOPE") && write(ENV["WT_L228_SCOPE"], sc.harness ? "harness\n" : "none\n")
            append!(v, l228_scope_negatives_missed(), l228_breaks_negatives_missed())
            sc.harness && append!(v, bounded_behaviour_negatives_missed(sc.every ? nothing : [i for (i, _) in l228_breaks_selected(ROOT, sc.base)]))
            append!(v, sc.full ? reach_all_faults() : reach_changed_faults(sc.changed))
            println("    L228 ran: ", sc.harness ? "the behaviour harness and its negatives" : "no behaviour harness: the landing touches none of its inputs since the record $(first(sc.base, 10)) (origin's history, where it ran or carried green)",
                    "; the reach checks on ", sc.full ? "every file" : "$(count(f -> startswith(f, "src/") || startswith(f, "test/src/"), sc.changed)) changed file(s)")
            foreach(x -> println("    ✗ ", x), v)
            length(v)
        end),
    "L227_removed_tests_are_named" => ("a change removes a test only by name (A33E1, restored 2026-10-28 when the blocking gate that held it was deleted): every test file under test/ the change deletes and every case of test/smoke_corpus.jl (dart's ported cases among them) or test/probe_corpus.jl it drops, measured from CHECK_BASE's merge base with HEAD (dev/check.sh's base: origin/wt2, or each landed commit's parent under dev/ship.sh), is named in one of its commits' messages by a line `Removes-test: <what> — <reason>`, <what> the file or `<corpus>:<case>`; `<corpus>:*` or the corpus names its cases only when the change leaves it with none, so a blanket never hides one dropped case among kept ones (audit 34); and a dart record is weakened only by name (A51E4, A53E2): every case of test/src/dart_tests.jl the change records :wt_bug that was not, and every record it turns to a weaker kind (:compiled to any other, :outside to :rejects; A55E1), its records read by Julia's parser so one written over several lines counts, is named by a line `Lowers-record: <case> — <reason>`, so the known WT bugs grow and a port loses ground only where a commit says why (a record raised, or a new case recorded otherwise, needs no line); and the D45 debt list only shrinks (A66E2, dev/LEDGER.md D20): a line of dev/quarantine_unpinned.txt, comments and blank lines aside, that the file at that merge base does not hold (counted, so a line written twice adds one) is refused with no escape, so a new unpinned @quarantine pins its source and never joins the list, and a line traded for another is an addition; and a change that rewrites a debt-listed definition's body (by its debt key, its definition as Julia's parser reads it, whitespace and comments aside) while leaving its line is refused, naming it, since the commit that changes the body owns it, pins it and deletes its line (the lead's ruling, from the monitor, R1); the no-counterpart list dev/quarantine_no_counterpart.txt only shrinks too, by its keys, once a commit of the base's history holds it (A90E1), or where the lead admitted exactly the keys it adds by a line `admit:<hash>` in the common dir's wt-no-counterpart-admit, spent by the landing that adds them (dev/no_counterpart_spend.sh, run by dev/ship.sh's landed hook: `used:<hash> <sha>`; the form of 1d56789d's content authorisation, A92E1), with plants (its creation passed, a reason reworded passed, a key added refused, a deleted list returning with a new key refused; the admitted keys passed, one key more, one fewer and a reworded one refused, a spent admission refused, a landing adding admitted keys spending it and one adding none appending nothing); the pin tables JULIA_FILES, LLVM_FILES and DART_FILES, whose rows are the pins themselves, an exact allowlist until 1.K, take added rows and nothing else. And a model's claims are never weakened unnamed (A69E2, dev/LEDGER.md D11): each name a dev/formal MC*.cfg's INVARIANT(S) or PROPERTY(IES) lists at that merge base and not at HEAD, and each Broken cfg the change removes, is named by a line `Invariant-dropped: <Name> — carried by <NewName>` (a successor the cfg lists at HEAD; for a Broken cfg, a cfg at HEAD) or `Invariant-dropped: <Name> — moot: <reason>`; and so is a claim's definition rewritten in a module (its text, comments and whitespace aside, against the base; a line naming it), a cfg's constant removed or reassigned or the definition it names rewritten (`Invariant-dropped: <cfg>.<CONSTANT> — ...`), and a correct cfg removed, each of its claims named (A74E1); a definition a claim reads, recursively, and Init and Next with theirs, is a claim's for this (A75E2). A definition a claim reads, rewritten, needs a line naming that claim too, and each cfg's SPECIFICATION, INIT and NEXT are roots beside Init and Next (A83S2, A76E4). Each name a claim reads has a polarity, read from the formulas through every definition (negative under a negation, left of => and ~>; both under <=>, in an IF's condition, a quantifier's bound, a LET's definitions, a CASE and an operator's arguments; positive otherwise, flipped under each negation; a name the formulas leave unread both): a rewritten one's line either carries it to a definition at HEAD holding its old text, each claim reading it then carried to a claim a cfg at HEAD lists that reads that definition, so the old claim is still model-checked (A84E4), or is moot with its direction computed, never declared (A91E1): at a negative position (or both) only `moot: gone …`, where the definition is defined nowhere at HEAD and no cfg at HEAD lists a claim that read it; at a positive one that, or `moot: strengthened …` whose strengthening the formula shows (the old body a top-level conjunct of the new, so new => old) (march-monitor-a; the lead's ruling on c964a22f; A84S1, A84S2). Its stated limit: Init, Next and Spec carry no polarity here, so a definition only they read is rewritten under any line; restricting Init or Next (fewer behaviours) weakens every claim as a strengthened antecedent does, and this lock does not judge it: TLC's Broken variants guard it. Behavior, run here: seven planted messages and a scratch repository for removals, fourteen planted records and messages and a scratch repository for lowerings, and a scratch repository's five debt-list changes (none, a deletion with a reworded comment, a trade, a line written twice, a base naming no commit) and three changes to a debt-listed body (re-spaced, rewritten with its line kept, rewritten and pinned with its line deleted), and a scratch repository's model changes (no drop; a dropped invariant unnamed, carried by a successor the cfg lacks, carried by one it lists, moot; a removed Broken cfg unnamed and named moot; a base naming no commit; a claim's definition re-spaced, weakened unnamed, weakened under a moot line, rewritten under a moot line stating no direction and narrowed under `moot: strengthened` by a rewrite the formula does not show each refused, and strengthened by a conjunct under it passed; a constant shrunk unnamed; a correct cfg removed with two claims unnamed; a definition no claim reads rewritten, one a claim reads weakened unnamed, Init rewritten unnamed; an antecedent strengthened under a moot line refused, its claim carried to a successor no cfg lists refused, to a listed one not reading the carried definition refused, and to a listed one reading it passed; a name strengthened under a negation, in an IF's condition, left of ~>, right of <=> and reached through another definition each refused, a definition gone with its claim under `moot: gone` passed and gone while a claim that read it is still listed refused, one in a consequent (<>Done) weakened refused and strengthened by a conjunct passed, and a bullet list's item beside an implication strengthened passed; a definition a claim reads rewritten with only its own line refused, a weakening labelled `moot: strengthened` (a mislabelled direction) refused, and one strengthened by a conjunct and named with the claim passed; the specification's fairness rewritten unnamed refused), answer as stated (dev/CHARTER.md C10)",
        () -> begin
            local base = get(ENV, "CHECK_BASE", "origin/wt2")
            local v = vcat(removals_unnamed(ROOT, base), removals_negatives_missed(), lowerings_unnamed(ROOT, base), lowerings_negatives_missed(),
                           debt_lines_added(ROOT, base), exempt_lines_added(ROOT, base), debt_bodies_changed(ROOT, base), debt_negatives_missed(),
                           invariants_dropped(ROOT, base), invariants_negatives_missed())
            foreach(x -> println("    ✗ ", x), v)
            length(v)
        end),
    "L209_one_coauthor_trailer" => ("a commit carries one Co-Authored-By trailer (A35E4: bb2c2fee, 3b3a0a0c and edf2327b each carried a second, indented one; dev/LEDGER.md D24): dev/hooks/commit-msg refuses a message with more than one, indented or in any case, and CI's message-hygiene refuses one from the commit that put the rule in the hook on. And the hook refuses a `Fixes:` line that is not a list of finding IDs alone, a partial fix written `Narrows: <ID> — <what>` (A81S3). Behavior, run here: the hook on seven planted messages, one trailer accepted, an indented second and a second in another case refused, a Fixes: line of IDs and a Narrows: line accepted, a Fixes: line with a parenthetical refused, and a Charter line a blank line above the trailer block refused, since git reads it as prose (A93S6); and ci.yml holds the rule (dev/CHARTER.md C0)",
        () -> begin
            local v = trailer_negatives_missed()
            occursin("commits with more than one Co-Authored-By trailer:", read(joinpath(ROOT, ".github", "workflows", "ci.yml"), String)) ||
                push!(v, "CI's message-hygiene does not refuse a second Co-Authored-By trailer")
            foreach(x -> println("    ✗ ", x), v)
            length(v)
        end),
    "L226_dart_tests_mapped" => ("dart2wasm's test set is ported with Julia as the ground truth (Dale 2026-10-22: \"we should ALSO port darts TEST set but with julia as the ground truth of course\", dev/LEDGER.md D41): every .dart file under pkg/dart2wasm/test, tests/web/wasm and tests/language at the commit dev/PARITY_MASTER.md pins, read from that commit's tree in the checkout at ~/.cache/wasmtarget/dart-sdk (dev/fetch_dart_sdk.sh), is covered by exactly one entry of test/dart_tests.toml, its own path or a directory's: behavior, naming the test/smoke_corpus.jl cases that port it (each existing, by corpus_case_keys), structural, stating the property its golden pins, not portable, stating why in an unhedged reason (no \"mostly\", \"largely\", \"mainly\", \"partly\" or \"ported under\"), a directory only by an exclusion dev/PARITY_MASTER.md's Scope section names (each of DART_SCOPE_EXCLUSIONS stands there; any other directory is split by file, the lead's ruling of 2026-10-28, dev/AUDIT.md A41E6), or a helper, naming the entries it serves; every entry names a file or directory at the pin and carries exactly its kind's fields, so a new dart test file at the pin, a dropped entry or a stale one fails. A stopgap by its kind: a check over a map, the porting itself behavior the differential lane judges. Behavior, run here: dart_tests_negatives_missed plants a whole map and sixteen faults, each answering as stated (dev/CHARTER.md C2)",
        () -> begin
            local v = vcat(dart_tests_faults_here(), dart_tests_negatives_missed())
            foreach(x -> println("    ✗ ", x), v)
            length(v)
        end),
    "L201_closed_cites_no_stopgap" => ("strict means by construction (Dale, 2026-10-21): a clause of C0 to C8 with no Planned text (one the charter block reads CLOSED) cites only constructions: no ratchet, no lock STRICT_KINDS classifies :stopgap (a scan of WT's source or the repository's text, an allowlist or a count, finding the wrong choice at gate time) or :behavior (a run that must reach it), and no lock it does not classify; C0 is inside the standard (A29S2), its eight checks stopgaps, so it reads OPEN with its Planned text; every lock C0 and C4 to C8 cite is classified, every entry names a lock one of them cites, and every :construction's lock is ConstructionLock of the definition it names, which only calls the check src registers beside that definition (construction_check), so a construction's lock reads no text: L201 checks the lock's type and name in this table by reflection, not its source (A29S1); and every :construction has its precedent in STRICT_PRECEDENTS, `<ecosystem>: <mechanism>`, with how Julia's differs, and no other entry has one (Dale 2026-10-21: a construction with no precedent anywhere is an invention). Behavior, run here: planted clauses (a stopgap, a behavior check, a ratchet or an unclassified lock with no Planned text fires; Planned text, constructions alone, or a clause outside the scope do not), a planted table's thirteen faults (a construction whose lock is a function, one with no precedent or no Julia difference, a precedent for a stopgap among them) and a ConstructionLock naming another definition (dev/CHARTER.md C0)",
        () -> begin
            local cl = charter_clauses()
            local v = vcat(strict_violations(cl, STRICT_KINDS), strict_table_faults(cl, STRICT_KINDS), strict_negatives_missed())
            foreach(x -> println("    ✗ ", x), v)
            length(v)
        end),
]


function run(; update::Bool=(get(ENV, "WT_RATCHET_UPDATE", "0") == "1"))
    baseline = _read_baseline(BASELINE_PATH)
    bm = get(baseline, "metrics", Dict{String,Int}())

    ok = true
    current_m = Dict{String,Int}()
    current_l = Dict{String,Int}()

    println("── parity ratchet (dev/CHARTER.md's locks and ratchets) ──")
    for (id, (desc, thunk)) in METRICS
        c = thunk()
        current_m[id] = c
        b = get(bm, id, nothing)
        # a ratchet with no baseline line bounds nothing: outside update mode it fails, and only
        # WT_RATCHET_UPDATE=1 records it, a reviewable diff of the baseline (A12P5)
        status = b === nothing ? (update ? "NEW(baseline): recorded by this update" :
                                  "❌ MISSING from dev/parity_baseline.toml (record it with WT_RATCHET_UPDATE=1)") :
                 c > b ? "❌ RATCHET BROKEN (+$(c - b))" :
                 c < b ? "▼ improved ($b→$c — tighten with WT_RATCHET_UPDATE=1)" : "= holding"
        b === nothing && !update && (ok = false)
        b !== nothing && c > b && (ok = false)
        println(rpad(id, 28), lpad(string(c), 6), "  ", status, "   # ", desc)
    end
    for (id, (desc, thunk)) in LOCKS
        c = thunk()
        current_l[id] = c
        # a lock passes only at 0, whatever the baseline holds (A3P9)
        good = (c == 0)
        good || (ok = false)
        println(rpad(id, 28), lpad(string(c), 6), "  ", good ? "🔒 locked" : "❌ LOCK BROKEN (want 0)", "   # ", desc)
    end
    # a baseline key that names no METRICS ratchet fails outside update mode: a lock is not
    # recorded (A3P9), and a key left by a renamed or deleted ratchet bounds nothing (A12P5)
    metric_ids = Set{String}(first(p) for p in METRICS)
    for sec in sort!(collect(keys(baseline))), k in sort!(collect(keys(baseline[sec])))
        (sec == "metrics" && k in metric_ids) && continue
        if update
            println("baseline key [", sec, "] ", k, " names no METRICS ratchet: dropped by this update")
        else
            println("❌ STRAY baseline key [", sec, "] ", k, ": names no METRICS ratchet, FAIL (delete the line; a lock is not recorded, A3P9)")
            ok = false
        end
    end


    # dev/CHARTER.md: the per-clause verdict. A clause is CLOSED only when every check it
    # cites is a passing lock (a cited ratchet keeps it open, at 0 too, until it moves to
    # LOCKS) and it names no planned check.
    println("── charter (dev/CHARTER.md) ──")
    allc = merge(current_m, current_l)
    byshort = Dict(_short_id(k) => k for k in keys(allc))
    for (cid, (body, ids)) in charter_clauses()
        title = strip(first(split(body, "."; limit=2)))
        title = replace(title, "*" => "")
        open_ = clause_open_reasons(cid, body, ids, current_m, current_l)
        println(rpad(cid, 4), rpad(first(title, 42), 44), isempty(open_) ? "CLOSED" : "OPEN  " * join(open_, " "))
    end
    if update
        if !ok
            println("refusing WT_RATCHET_UPDATE: a ratchet/lock is BROKEN (ratchets never loosen).")
        else
            _write_baseline(BASELINE_PATH, current_m)
            println("baseline tightened → ", BASELINE_PATH)
        end
    end
    return ok
end

end # module

# Standalone: exit 0/1. From runtests, include this file then assert
# `@test ParityRatchet.run()` inside a @testset (see runtests.jl's `_wt_qa("parity_ratchet.jl")` block).
if get(ENV, "WT_RATCHET_INCLUDED", "0") != "1"
    exit(ParityRatchet.run() ? 0 : 1)
end
