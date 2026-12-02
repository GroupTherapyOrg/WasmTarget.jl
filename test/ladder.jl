# ============================================================================
# The ladder's memory (dev/MARCH.md 1.Q; dev/CHARTER.md C6, C10): each smoke case's derived outcome, recorded in the
# tree at test/ladder.tsv, and a landing that turns a case PASS there into anything else refused.
#
# The record is derived, never written by hand: `record` writes it from a run's case table, the one test/smoke.jl writes
# (WT_SMOKE_CASES) and hpc.sh's net run fetches (cases.tsv), `<group/case>\t<outcome>\t<seconds>\t<why>`, its outcome
# the ladder's (test/smoke.jl's header, test/verdict.jl's case_outcome): passed, wrong, errored, unported, outside,
# judge-gap, runner-gap. The record names the commit the run measured (`# head <sha>`) and the run (`# run <id>`).
#
#   check   dev/check.sh, in its git-only stage, hands the record at its base (the march tip), the record at HEAD and the
#           messages of the range: every case PASS at the base is PASS at HEAD, or the check is red naming each case and
#           what HEAD's record says of it. A case HEAD's record drops is lost unless a commit of the range removes it by
#           L227's line, `Removes-test: <corpus file>:<group/case> — <reason>`.
#   record  a run's case table written as the record, refused when it loses a case the current record holds PASS: the
#           memory is never refreshed past a lost pass, which is fixed at its source (D12).
#   verify  a run's case table against the record: every case PASS in the record is measured `passed`, or each that is
#           not is named. A re-stubbed body or a passing case rerouted through a stub reads `unported` here.
#   sample  the cases a landing runs (A84E2): every case PASS in the base's record whose registration the change edits
#           (its tuple read by test/corpus_loader.jl's reader of registrations, at the base and at HEAD, line numbers
#           aside), and `k` more spread across the record's passes from an offset the base's commit sets, so successive
#           landings sample different cases; dev/check.sh runs them through test/smoke.jl beside the ratchet
#   verify-sample  the sampled cases' table against the record: every sampled case is measured `passed`, or each that
#           is not is named (a planted wrong answer reads `wrong`, a re-stub `unported`, a case the run lost `not in the
#           run`), so the landing that turns a passing case loud or wrong is refused at its own check.
#
# precedent(dart: pkg/test_runner/bin/compare_results.dart:37 Event.broke): dart's bots compare each run's results with
# the previous run's, and a test that `broke` (before.matches && !after.matches) turns the build red.
# How Julia differs: dart's results live in a cloud results database beside the tree, with an approval that admits a
# broken test (tools/bots: approved_results); WT has no results service, so the record lives in the tree, and nothing
# admits a lost pass: only a case's removal, named by L227's line, takes it off the ladder.
#
# Run:  julia --startup-file=no test/ladder.jl check  <base record or empty file> <head record or empty file> <messages>
#       julia --startup-file=no test/ladder.jl record <cases table> <head sha> <run id> [<record>]   (default test/ladder.tsv)
#       julia --startup-file=no test/ladder.jl verify <record> <cases table>
#       julia --project=. --startup-file=no test/ladder.jl sample <record> <k> <base sha> <base root> <head root> <out>
#       julia --startup-file=no test/ladder.jl verify-sample <record> <sampled labels> <cases table>
# Exit: 0 green, 1 a lost pass or a malformed record or table (each named on its own line), 2 a usage error.
# It loads no package: Base alone, so dev/check.sh runs it before the plant, the load and the ratchet; `sample` alone
# reads the corpus, through test/corpus_loader.jl (which imports SHA: run with --project=.).
# ============================================================================
module WTLadder

# the ladder's outcomes, closed: test/verdict.jl's case_outcome and test/smoke.jl's rows (unported, outside, errored)
const OUTCOMES = ("passed", "wrong", "errored", "unported", "outside", "judge-gap", "runner-gap")
const PASS = "passed"
const LADDER = "test/ladder.tsv"

"""A record or a case table that does not read, located: its file, its line and why."""
struct LadderFault <: Exception
    path::String
    line::Int
    why::String
end
Base.showerror(io::IO, e::LadderFault) = print(io, e.path, ":", e.line, ": ", e.why)

"""The ladder's record: the commit its run measured, the run, and each case's outcome."""
struct Record
    head::String
    run::String
    rows::Dict{String,String}
end
const NO_RECORD = Record("", "", Dict{String,String}())

_label_ok(l::AbstractString) = occursin(r"^[^\t/\s]+/[^\t]+$", l) && l == strip(l)

"""    parse_record(text; path) -> Record

A record's text: its `# head <40 hex>` and `# run <id>` lines, other `#` lines comment, then one `<group/case>\t<outcome>`
a line, sorted, each case once. An empty text is no record (a base before the first record). Anything else throws a
LadderFault naming its line (D9: a record that does not read is never read as empty)."""
function parse_record(text::AbstractString; path::AbstractString = LADDER)::Record
    isempty(strip(text)) && return NO_RECORD
    local head, run, rows, last = "", "", Dict{String,String}(), ""
    for (i, l) in enumerate(eachline(IOBuffer(text)))
        isempty(l) && throw(LadderFault(path, i, "a blank line"))
        if startswith(l, "#")
            local h = match(r"^# head ([0-9a-f]{40})$", l)
            h === nothing || (isempty(head) || throw(LadderFault(path, i, "a second `# head` line")); head = h[1]; continue)
            local r = match(r"^# run (\S+)$", l)
            r === nothing || (isempty(run) || throw(LadderFault(path, i, "a second `# run` line")); run = r[1]; continue)
            startswith(l, "# head") && throw(LadderFault(path, i, "a `# head` line that names no full commit: $l"))
            continue
        end
        local f = split(l, '\t')
        length(f) == 2 || throw(LadderFault(path, i, "a row of $(length(f)) fields, not `<group/case>\\t<outcome>`"))
        local label, outcome = String(f[1]), String(f[2])
        _label_ok(label) || throw(LadderFault(path, i, "a label that is not `<group>/<case>`: $label"))
        outcome in OUTCOMES || throw(LadderFault(path, i, "an outcome the ladder does not have: $outcome (one of $(join(OUTCOMES, ", ")))"))
        haskey(rows, label) && throw(LadderFault(path, i, "$label recorded twice"))
        label > last || throw(LadderFault(path, i, "$label out of order (the rows are sorted, so a diff reads case by case)"))
        rows[label], last = outcome, label
    end
    isempty(head) && throw(LadderFault(path, 1, "no `# head <sha>` line: the record names the commit its run measured"))
    isempty(run) && throw(LadderFault(path, 1, "no `# run <id>` line: the record names the run it was derived from"))
    isempty(rows) && throw(LadderFault(path, 1, "no case: a record holds the run's every case"))
    return Record(head, run, rows)
end

"""    read_cases(text; path) -> Dict(label => outcome)

A run's case table (test/smoke.jl's WT_SMOKE_CASES, hpc.sh net's cases.tsv): `<group/case>\t<outcome>\t…` a line, each
case once, its outcome the ladder's."""
function read_cases(text::AbstractString; path::AbstractString = "cases")::Dict{String,String}
    local out = Dict{String,String}()
    for (i, l) in enumerate(eachline(IOBuffer(text)))
        isempty(l) && continue
        local f = split(l, '\t')
        length(f) >= 2 || throw(LadderFault(path, i, "a row with no outcome"))
        local label, outcome = String(f[1]), String(f[2])
        _label_ok(label) || throw(LadderFault(path, i, "a label that is not `<group>/<case>`: $label"))
        outcome in OUTCOMES || throw(LadderFault(path, i, "an outcome the ladder does not have: $outcome"))
        haskey(out, label) && throw(LadderFault(path, i, "$label measured twice"))
        out[label] = outcome
    end
    isempty(out) && throw(LadderFault(path, 1, "no case: an empty run derives no ladder"))
    return out
end

"""    removed_named(messages) -> Set of labels

The cases a range's messages remove by L227's line, `Removes-test: <corpus file>:<group/case> — <reason>`, its reason
not empty."""
removed_named(messages::AbstractString)::Set{String} =
    Set{String}(String(m[1]) for m in eachmatch(r"^Removes-test: \S+?\.jl:(\S+/\S+) (?:—|--) \S.*$"m, messages))

"""    losses(base, head; removed) -> Vector{String}

Each case PASS in `base` and not PASS in `head`, named with what `head` says of it; a case `head` drops counts unless
`removed` names it (dart's Event.broke)."""
function losses(base::Record, head::Record; removed::Set{String} = Set{String}())::Vector{String}
    local out = String[]
    for label in sort!(collect(keys(base.rows)))
        base.rows[label] == PASS || continue
        local now = get(head.rows, label, nothing)
        now == PASS && continue
        now === nothing && label in removed && continue
        push!(out, "$label: PASS at $(first(base.head, 8)), " *
                   (now === nothing ? "absent from the head's record (removed? name it: `Removes-test: test/smoke_corpus.jl:$label — <reason>`)" :
                                      "$now in the head's record"))
    end
    return out
end

"""    render(rows, head, run) -> the record's text"""
function render(rows::AbstractDict{String,String}, head::AbstractString, run::AbstractString)::String
    occursin(r"^[0-9a-f]{40}$", head) || throw(ArgumentError("a record names its run's commit in full: $head"))
    occursin(r"^\S+$", run) || throw(ArgumentError("a run id is one word: $run"))
    local io = IOBuffer()
    println(io, "# The ladder's memory (dev/MARCH.md 1.Q): each smoke case's outcome derived by the run below, written by")
    println(io, "# `julia --startup-file=no test/ladder.jl record`, never by hand; dev/check.sh refuses a head that turns a PASS here")
    println(io, "# into anything else (test/ladder.jl)")
    println(io, "# head ", head)
    println(io, "# run ", run)
    for label in sort!(collect(keys(rows)))
        println(io, label, '\t', rows[label])
    end
    return String(take!(io))
end

"""    record_text(current, cases, head, run) -> (text, losses)

The record a run's cases derive, and the cases it would lose against `current`; a non-empty loss list writes nothing."""
function record_text(current::Record, cases::Dict{String,String}, head::AbstractString, run::AbstractString)
    local text = render(cases, head, run)
    return (text, losses(current, parse_record(text)))
end

"""    verify(record, cases) -> Vector{String}

Each case PASS in the record that the run did not measure `passed`."""
verify(rec::Record, cases::Dict{String,String})::Vector{String} =
    String["$label: PASS in the record ($(first(rec.head, 8))), " *
           (haskey(cases, label) ? "$(cases[label]) in the run" : "not in the run") for label in sort!(collect(keys(rec.rows)))
           if rec.rows[label] == PASS && get(cases, label, nothing) != PASS]

# ---- the landing's sample (dev/MARCH.md 1.Q, audit 84's A84E2): the record is a full run's, so a landing whose change
# turns a passing case wrong or loud without re-recording passed `check`; the landing now runs some passing cases itself

"""    case_forms(files, reader) -> Dict(label => form)

Each case a corpus file registers, `<group>/<case>`, with its registration tuple as Julia parses it, line numbers
removed (a case moved down the file is the same case), read by `reader`: test/corpus_loader.jl's
`_registration_cases`, the one reader of a registration (a form -> (group, its case tuples), or why it is none). `files`
is each corpus file's (path, text): the snapshot and its units."""
function case_forms(files, reader)::Dict{String,String}
    local out = Dict{String,String}()
    for (path, text) in files, a in Meta.parseall(text; filename = path).args
        local r = reader(a)
        r isa Tuple || continue
        for t in r[2]
            t isa Expr && t.head === :tuple && length(t.args) >= 2 && t.args[1] isa String || continue
            out[string(r[1], "/", t.args[1])] = string(Base.remove_linenums!(deepcopy(t)))
        end
    end
    return out
end

"""    touched(base_forms, head_forms) -> Set of labels

The cases HEAD registers with another form than the base's, or the base lacks."""
touched(base::AbstractDict{String,String}, head::AbstractDict{String,String})::Set{String} =
    Set{String}(l for (l, f) in head if get(base, l, nothing) != f)

"""    sample(rec, k, seed, edited) -> sorted labels

Every case of `edited` the record holds PASS, and `k` of its passes spread evenly across them (sorted by label, a
stride of passes ÷ k) from an offset `seed` sets, `seed` the base's full commit, so each landing's base samples other
cases and over successive landings the spread covers every pass. A record with no pass samples nothing."""
function sample(rec::Record, k::Int, seed::AbstractString, edited::AbstractSet{String})::Vector{String}
    k >= 0 || throw(ArgumentError("a sample of $k cases"))
    occursin(r"^[0-9a-f]{40}$", seed) || throw(ArgumentError("a sample's offset is set by the base's full commit: $seed"))
    local pass = sort!([l for (l, o) in rec.rows if o == PASS])
    local out = Set{String}(l for l in edited if get(rec.rows, l, nothing) == PASS)
    local n, m = length(pass), min(k, length(pass))
    if m > 0
        local off, stride = Int(parse(UInt64, seed[1:15]; base = 16) % n), n ÷ m
        for i in 0:m-1
            push!(out, pass[mod(off + i * stride, n) + 1])
        end
    end
    return sort!(collect(out))
end

"""    verify_sample(rec, labels, cases) -> Vector{String}

Each sampled label the run did not measure `passed` (verify over the sample alone), and each sampled label the record
does not hold PASS (a sample is the record's passes, never another list)."""
function verify_sample(rec::Record, labels::AbstractVector{String}, cases::Dict{String,String})::Vector{String}
    isempty(labels) && return ["the sample names no case: a landing that runs the ladder's sample runs at least one"]
    local bad = String["$l: sampled, and not PASS in the record ($(first(rec.head, 8)))" for l in labels if get(rec.rows, l, nothing) != PASS]
    isempty(bad) || return bad
    return verify(Record(rec.head, rec.run, Dict{String,String}(l => PASS for l in labels)), cases)
end

read_labels(text::AbstractString)::Vector{String} = String[String(strip(l)) for l in eachline(IOBuffer(text)) if !isempty(strip(l))]

# test/corpus_loader.jl's module where this file was included beside it (the ratchet's module, or Main for a test file
# and the command line), or nothing
_loader() = (h = parentmodule(@__MODULE__); isdefined(h, :CorpusLoader) ? getglobal(h, :CorpusLoader) : nothing)
# the corpus files of a checkout (the snapshot and its units), each (path, text), by test/corpus_loader.jl's corpus_files
_corpus_texts(root::AbstractString) =
    [(p, read(joinpath(root, p), String)) for p in _loader().corpus_files(root) if isfile(joinpath(root, p))]

# ---- the negatives (D38): each plant answers as stated, or its name is returned
"""    ladder_negatives_missed() -> Vector{String}

The ladder's planted faults: each is caught (a lost pass named, a malformed record refused at its line), and each honest
change passes. Returns the name of every plant that answered otherwise."""
function ladder_negatives_missed()::Vector{String}
    local sha_a, sha_b = "a"^40, "b"^40
    local rec(rows...; head = sha_a) = render(Dict{String,String}(rows...), head, "net-plant")
    local P(t) = parse_record(t; path = "plant")
    local refuses(t) = try P(t); false catch e; e isa LadderFault end
    local base = P(rec("g/a" => "passed", "g/b" => "unported", "h/c" => "passed"))
    local missed = String[]
    local plant(name, ok::Bool) = ok || push!(missed, name)
    # the lost pass, every way a head's record can say it
    plant("a re-stub recorded (passed -> unported) refused",
          losses(base, P(rec("g/a" => "unported", "g/b" => "unported", "h/c" => "passed"; head = sha_b))) ==
          ["g/a: PASS at aaaaaaaa, unported in the head's record"])
    plant("a wrong answer recorded (passed -> wrong) refused",
          length(losses(base, P(rec("g/a" => "passed", "g/b" => "unported", "h/c" => "wrong")))) == 1)
    plant("a runner gap recorded over a pass refused",
          length(losses(base, P(rec("g/a" => "runner-gap", "g/b" => "unported", "h/c" => "passed")))) == 1)
    plant("a passing case dropped from the record unnamed refused",
          occursin("absent", only(losses(base, P(rec("g/b" => "unported", "h/c" => "passed"))))))
    plant("the record deleted refused, every pass named", length(losses(base, NO_RECORD)) == 2)
    plant("a removal named by a reasonless Removes-test still refused",
          length(losses(base, P(rec("g/b" => "unported", "h/c" => "passed"));
                        removed = removed_named("Removes-test: test/smoke_corpus.jl:g/a — \n"))) == 1)
    plant("a removal named for another case still refused",
          length(losses(base, P(rec("g/b" => "unported", "h/c" => "passed"));
                        removed = removed_named("Removes-test: test/smoke_corpus.jl:g/x — gone\n"))) == 1)
    # the honest changes
    plant("a removal named by L227's line passed",
          isempty(losses(base, P(rec("g/b" => "unported", "h/c" => "passed"));
                         removed = removed_named("x\n\nRemoves-test: test/smoke_corpus.jl:g/a — WT1-only\n"))))
    plant("a named removal never excuses a pass turned loud",
          length(losses(base, P(rec("g/a" => "unported", "g/b" => "unported", "h/c" => "passed"));
                        removed = removed_named("Removes-test: test/smoke_corpus.jl:g/a — gone\n"))) == 1)
    plant("a climb (unported -> passed) and a new case passed",
          isempty(losses(base, P(rec("g/a" => "passed", "g/b" => "passed", "h/c" => "passed", "h/d" => "outside")))))
    plant("a loud case turning wrong is no lost pass (the run's red, not the memory's)",
          isempty(losses(base, P(rec("g/a" => "passed", "g/b" => "wrong", "h/c" => "passed")))))
    plant("no record at the base passed", isempty(losses(NO_RECORD, P(rec("g/a" => "unported")))))
    # a record that does not read is refused at its line, never read as empty
    plant("an outcome the ladder lacks refused", refuses("# head $sha_a\n# run r\ng/a\tpass\n"))
    plant("a case recorded twice refused", refuses("# head $sha_a\n# run r\ng/a\tpassed\ng/a\tpassed\n"))
    plant("rows out of order refused", refuses("# head $sha_a\n# run r\ng/b\tpassed\ng/a\tpassed\n"))
    plant("a record naming no head refused", refuses("# run r\ng/a\tpassed\n"))
    plant("a short head refused", refuses("# head abc123\n# run r\ng/a\tpassed\n"))
    plant("a record naming no run refused", refuses("# head $sha_a\ng/a\tpassed\n"))
    plant("a record of no case refused", refuses("# head $sha_a\n# run r\n"))
    plant("a row of three fields refused", refuses("# head $sha_a\n# run r\ng/a\tpassed\t1.2\n"))
    plant("a label with no group refused", refuses("# head $sha_a\n# run r\na\tpassed\n"))
    plant("a blank line refused", refuses("# head $sha_a\n# run r\n\ng/a\tpassed\n"))
    plant("the rendered record reads back", P(rec("g/b" => "outside", "g/a" => "passed")).rows ==
                                             Dict("g/a" => "passed", "g/b" => "outside"))
    # record: never refreshed past a lost pass; verify: a measured re-stub named
    local cases(t) = read_cases(t; path = "plant")
    plant("a refresh losing a pass refused",
          length(record_text(base, cases("g/a\tunported\t1.0\tUnported at x\ng/b\tunported\t1\t\nh/c\tpassed\t1\t\n"), sha_b, "r")[2]) == 1)
    plant("a refresh keeping every pass written",
          isempty(record_text(base, cases("g/a\tpassed\t1\t\ng/b\tpassed\t1\t\nh/c\tpassed\t1\t\n"), sha_b, "r")[2]))
    plant("a case table outcome the ladder lacks refused",
          try cases("g/a\tPASS\t1\t\n"); false catch e; e isa LadderFault end)
    plant("a case measured twice refused", try cases("g/a\tpassed\t1\t\ng/a\tpassed\t1\t\n"); false catch e; e isa LadderFault end)
    plant("an empty run refused", try cases(""); false catch e; e isa LadderFault end)
    plant("a measured re-stub named by verify",
          verify(base, cases("g/a\tunported\t1\tUnported\ng/b\tunported\t1\t\nh/c\tpassed\t1\t\n")) ==
          ["g/a: PASS in the record (aaaaaaaa), unported in the run"])
    plant("a passing case the run lacks named by verify", length(verify(base, cases("g/a\tpassed\t1\t\n"))) == 1)
    plant("a run keeping every pass verified", isempty(verify(base, cases("g/a\tpassed\t1\t\nh/c\tpassed\t2\t\n"))))
    # the landing's sample (A84E2): a planted wrong answer or re-stub in a sampled passing case refused at its landing
    local big = P(rec(("g/c$i" => (i % 4 == 0 ? "unported" : "passed") for i in 10:49)...))
    local s1, s2 = sample(big, 6, sha_a, Set{String}()), sample(big, 6, "9e75f7b0c3a1d2e4f5a6b7c8d9e0f1a2b3c4d5e6", Set{String}())
    plant("a sample of k spread passes", length(s1) == 6 && all(l -> big.rows[l] == PASS, s1) && allunique(s1))
    plant("another base samples other cases", s1 != s2)
    plant("a sample is the base's own, the same for the same base", s1 == sample(big, 6, sha_a, Set{String}()))
    plant("an edited passing case always sampled", "g/c11" in sample(big, 1, sha_a, Set(["g/c11", "g/c12", "g/new"])))
    plant("an edited loud case and a new case not sampled",
          !("g/c12" in sample(big, 1, sha_a, Set(["g/c12", "g/new"]))) && !("g/new" in sample(big, 1, sha_a, Set(["g/new"]))))
    plant("a sample larger than the passes takes each pass once", sample(base, 9, sha_a, Set{String}()) == ["g/a", "h/c"])
    plant("a short seed refused", try sample(base, 1, "abc", Set{String}()); false catch e; e isa ArgumentError end)
    local one = sample(big, 3, sha_a, Set{String}())
    local run_of(o) = cases(join(("$l\t$(l == one[2] ? o : "passed")\t1\t" for l in one), "\n") * "\n")
    plant("a planted wrong answer in a sampled passing case refused",
          verify_sample(big, one, run_of("wrong")) == ["$(one[2]): PASS in the record (aaaaaaaa), wrong in the run"])
    plant("a planted re-stub in a sampled passing case refused", length(verify_sample(big, one, run_of("unported"))) == 1)
    plant("an errored sampled case refused", length(verify_sample(big, one, run_of("errored"))) == 1)
    plant("a sampled case the run lost refused",
          occursin("not in the run", only(verify_sample(big, one, cases(join(("$l\tpassed\t1\t" for l in one[[1, 3]]), "\n") * "\n")))))
    plant("an empty sample refused", length(verify_sample(big, String[], run_of("passed"))) == 1)
    plant("a sample naming a loud case refused", occursin("not PASS in the record", only(verify_sample(big, ["g/c12"], cases("g/c12\tpassed\t1\t\n")))))
    plant("a sample whose every case passed verified", isempty(verify_sample(big, one, run_of("passed"))))
    # the edited cases, read by the corpus's one reader of registrations
    if _loader() !== nothing
        local rd = _loader()._registration_cases
        local b = case_forms([("c.jl", "_g(\"g\", Any[\n    (\"a\", (x::Int) -> x + 1, 1),\n    (\"b\", (x::Int) -> x * 2, 2),\n])\n")], rd)
        local moved = case_forms([("c.jl", "# a comment\n\n_g(\"g\", Any[\n    (\"a\", (x::Int) -> x + 1, 1),\n\n    (\"b\", (x::Int) -> x * 2, 2),\n])\n")], rd)
        local edited = case_forms([("c.jl", "_g(\"g\", Any[\n    (\"a\", (x::Int) -> x + 2, 1),\n    (\"b\", (x::Int) -> x * 2, 2),\n    (\"n\", (x::Int) -> x, 3),\n])\n")], rd)
        plant("the corpus's cases read by its reader", sort!(collect(keys(b))) == ["g/a", "g/b"])
        plant("a case moved, not edited, untouched", isempty(touched(b, moved)))
        plant("an edited case and a new case touched", touched(b, edited) == Set(["g/a", "g/n"]))
    else
        push!(missed, "the edited cases unread: test/corpus_loader.jl (the corpus's one reader of registrations) is not loaded beside this file")
    end
    return missed
end

# ---- the command line
# `sample`'s body, at the world where test/corpus_loader.jl's module is defined
function sample_main(args::Vector{String})::Int
    local rec = parse_record(read(args[2], String); path = args[2])
    local k = something(tryparse(Int, args[3]), -1)
    k >= 0 || (println("ladder: RED — a sample of $(args[3]) cases"); return 2)
    local rd = _loader()._registration_cases
    local edited = touched(case_forms(_corpus_texts(args[5]), rd), case_forms(_corpus_texts(args[6]), rd))
    local labels = sample(rec, k, args[4], edited)
    write(args[7], isempty(labels) ? "" : join(labels, '\n') * '\n')
    println("ladder: the landing's sample, $(length(labels)) case(s) PASS at $(first(rec.head, 8)): ",
            "$(count(in(edited), labels)) whose registration the change edits, the rest spread from $(first(args[4], 8))")
    return 0
end
function main(args::Vector{String})::Int
    local say(lines) = foreach(l -> println("ladder: ", l), lines)
    try
        if length(args) == 4 && args[1] == "check"
            local base = parse_record(read(args[2], String); path = "the base's $LADDER")
            local head = parse_record(read(args[3], String); path = "the head's $LADDER")
            local lost = losses(base, head; removed = removed_named(read(args[4], String)))
            isempty(lost) && (println("ladder: ", isempty(base.rows) ? "no record at the base" :
                                      "every case PASS at $(first(base.head, 8)) is PASS in the head's record " *
                                      "($(count(==(PASS), values(head.rows))) of $(length(head.rows)))"); return 0)
            println("ladder: RED — the head turns $(length(lost)) passing case(s) not PASS (dev/MARCH.md 1.Q): fix each at its source (D12)")
            say(lost)
            return 1
        elseif length(args) in (4, 5) && args[1] == "record"
            local path = length(args) == 5 ? args[5] : LADDER
            local current = isfile(path) ? parse_record(read(path, String); path) : NO_RECORD
            local text, lost = record_text(current, read_cases(read(args[2], String); path = args[2]), args[3], args[4])
            isempty(lost) || (println("ladder: REFUSED — the run loses $(length(lost)) case(s) PASS in $path; nothing written"); say(lost); return 1)
            write(path, text)
            println("ladder: $path recorded from $(args[4]) at $(first(args[3], 8))")
            return 0
        elseif length(args) == 7 && args[1] == "sample"
            isdefined(Main, :CorpusLoader) || Base.include(Main, joinpath(@__DIR__, "corpus_loader.jl"))
            return Base.invokelatest(sample_main, args)   # the reader's module is defined after this call began
        elseif length(args) == 4 && args[1] == "verify-sample"
            local rec = parse_record(read(args[2], String); path = args[2])
            local bad = verify_sample(rec, read_labels(read(args[3], String)), read_cases(read(args[4], String); path = args[4]))
            isempty(bad) && (println("ladder: every sampled case PASS in the record passed at this head"); return 0)
            println("ladder: RED — $(length(bad)) sampled case(s) PASS in the record did not pass at this head (dev/MARCH.md 1.Q): fix each at its source (D12)")
            say(bad)
            return 1
        elseif length(args) == 3 && args[1] == "verify"
            local bad = verify(parse_record(read(args[2], String); path = args[2]), read_cases(read(args[3], String); path = args[3]))
            isempty(bad) && (println("ladder: every case PASS in the record passed in the run"); return 0)
            println("ladder: RED — $(length(bad)) case(s) PASS in the record did not pass in the run")
            say(bad)
            return 1
        end
    catch e
        e isa LadderFault || rethrow()
        println("ladder: RED — ", sprint(showerror, e))
        return 1
    end
    println("usage: julia --startup-file=no test/ladder.jl check <base> <head> <messages> | record <cases> <sha> <run> [<record>] | verify <record> <cases> | sample <record> <k> <base sha> <base root> <head root> <out> | verify-sample <record> <labels> <cases>")
    return 2
end

end # module WTLadder

abspath(PROGRAM_FILE) == abspath(@__FILE__) && exit(WTLadder.main(ARGS))
