# The plan — open work only

`dev/CHARTER.md` defines done; this file lists the work still open against it and nothing
else. When an item closes, the commit that closes it deletes its row here and adds one line to
`dev/HISTORY.md`; results, counts and narrative live in commit messages and in the ratchet's
output, not here (L129 keeps this file short and free of finished work).

## Phase 2 — v0.8.0: Pure-WasmGC Full SciML, Full Images.jl & Downstream Core
Order of work (Dale, 2026-12-03): absorb `juliac --trim` and `WasmCodegen.jl` superpowers without
mutating Base or regressing zero-JSPI browser support, zero-copy `wasm:js-string`, or formal locks.

| # | Clause | Work | Exit |
|---|---|---|---|
| 2.5 | C9, C10 | Downstream upgrades: `Therapy.jl` multi-entry + `:none` + `ir_cache`, `Snapshot.jl` cyclic notebooks, `WasmMakie.jl` `WTGAP` cleanup + flagship zero-JSPI 3D SciML Lab & real-time `Images.jl` Studio | downstream suites & zero-JSPI browser showcases green |
| 1.J | - | Julia 1.14 bump with JuliaLowering provenance (`Project.toml` `~1.14`, `_trim_infer` 1.14 arm, `Base.iskindtype`) once 1.14 is installed | subset, classes and smoke green on 1.14 |
