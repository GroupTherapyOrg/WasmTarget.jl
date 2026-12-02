# The plan — open work only

`dev/CHARTER.md` defines done; this file lists the work still open against it and nothing
else. When an item closes, the commit that closes it deletes its row here and adds one line to
`dev/HISTORY.md`; results, counts and narrative live in commit messages and in the ratchet's
output, not here (L129 keeps this file short and free of finished work).

## Phase 1 — the rebuild: WT2, dart2wasm's structure, Julia's answers (PR #128)
Order of work (Dale, "go", 2026-10-21): rebuild WasmTarget from dart2wasm's structure under the charter, by construction from the first landing (the design: WT2-DESIGN §6, phases A to F, bottom-up, each gated before the next, lanes by dart file). `src/` mirrors `pkg/dart2wasm/lib` and `pkg/wasm_builder/lib/src` file for file, generated as typed stubs (each a located rejection) from the pinned SDK; `src/julia/` is the quarantine; Every check a phase adds is a construction (a load-time fact naming its definition and precedent) or behavior: the stopgap count measuring WT2 is 0 at every landing. Phase 13's and Phase 14's rows (WT1's finding ledger and in-place conversion) are archived in dev/AUDIT.md's preamble; the audits' findings stay in their entries there, the rebuild's requirement list, and each clause's Planned text cites the rows below. A landing runs the blocking gate and nothing larger.

| # | Clause | Work | Exit |
|---|---|---|---|
| 1.V | - | robust fuzzing (D43), after 1.U: native-vs-wasm differential fuzzing of generated Julia programs, beside test/smoke_corpus.jl and the ported dart tests (D41); and the JS side, the JS host and interop tests run in a JS engine | a seeded generator's programs, the corpus and the dart tests agree native against wasm; the JS tests green in Node |
| 1.W | - | a handful of full drift re-audits (D43), after 1.U and 1.V: dev/AUDIT.md's four areas over the whole finished port against the charter, before anything bespoke | each re-audit's findings fixed or on a row; nothing bespoke lands before the last |
| 1.J | - | the Julia 1.14 bump, with JuliaLowering's provenance: Project.toml's compat gains ~1.14, and juliaup and CI carry it; src/julia/subset.jl's _trim_infer gains its 1.14 arm, release-1.14's typeinf_ext_toplevel (Compiler/src/typeinfer.jl:2444) returning Core.svec(codeinfos, cis) and caching under the :trim owner, where 1.12 and 1.13 return a Vector{Any}; the classes walk's kinds read from Base.iskindtype, seven kinds in 1.14; no arm written before 1.14 is installed to test it (JuliaC finding A2, deferred 2026-10-28) | test/src/subset.jl, test/src/classes.jl and smoke green on 1.14 beside 1.12 and 1.13 |
| 1.X | - | D44's step 3b, after 1.W and before anything bespoke: read every part of Miles Cranmer's Discourse post on Julia to Lean formalization, and tell Dale directly whether it is worth adding beyond the TLA+ models of dev/formal/ | Dale has a direct answer, worth adding or not, with what it would catch that TLA+ does not |
| 1.Y | - | D44's step 4, after 1.X: the bespoke direction, Julia-specific changes Dale rules on, JuliaC and `juliac --trim` work among them; nothing of it lands before 1.U, 1.V, 1.W and 1.X | each change ruled by Dale before it lands |
| 1.M | merge | the charter's status block all CLOSED on PR #128's merge head, which the one final full gate (`bash dev/gate.sh`, every lane on CI) tests green; release notes; merge; tag | every clause CLOSED |
| 1.P | post-merge | Therapy.jl and WasmMakie.jl adopt the rebuild's host contract (zero downstream effort before the merge, Dale 2026-09-30) | their CI green on the released WT2 |
| 1.Z | post-merge | D44's step 5, after 1.Y and the merge (D27: no downstream work before it): WasmTarget.jl an extremely optimized package and Pkg app, so Therapy.jl, Snapshot.jl, WasmMakie.jl and other downstream users compile through it fast, never waiting on long compile times | downstream users' compiles measured fast, with its band stated |
