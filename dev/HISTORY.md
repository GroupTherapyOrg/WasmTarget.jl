# WasmTarget history

The archive of completed work, one short entry per campaign. It is not a plan: what counts as done is `dev/CHARTER.md`, the open work is `dev/MARCH.md`, and the measured state is the output of `test/parity_ratchet.jl`. Plans, ledgers, intermediate counts and resume notes live in Git history, never here.

## Typed builder and cleanup campaigns

The builder migration replaced raw byte-oriented instruction assembly with one typed,
stack-validating instruction IR. Follow-on cleanup deleted byte repair, parallel flow
generators, lax validation, post-emission type guessing, and fabricated fallback values.
These campaigns were formerly documented in `WASM_BUILDER_MIGRATION.md`,
`MIGRATION_PLAYBOOK.md`, `CLEANUP_LOOP.md`, `cleanup_ledger.md`, `FULLSTRICT.md`,
`MARCH4_STATEMENT_PLAN.md`, `MARCH17_ENFORCER.md`, and the early parity ledgers.

The migration deliberately separated typed instruction nodes, stack-aware construction,
and serialization. Temporary byte bridges made the conversion incremental, then ratchets
forced their deletion. A crucial later audit found that the validator existed while many
builders still ran lax; the enforcing-builder campaign burned down those mismatches and
made validation unconditional. Cleanup used targeted neutralization probes to distinguish
redundant repair passes from load-bearing behavior. Backfill tests captured real bugs,
including multivariable branch/phi behavior, before repair code was removed.

## Uniform values, objects, and class hierarchy

The representation campaigns established one conversion/boxing funnel, exact Julia
runtime classes, a nominal WasmGC class DAG, object identity, recursion groups, packed
arrays, and exact constant/global initialization. These campaigns were formerly tracked
in `LOOP_B_DESIGN.md`, `STEP5_CLASSDAG.md`, and `PARITY_LEDGER.md`.

The value campaign chose one classId-tagged object representation and one conversion
funnel rather than parallel numeric and union boxes. The class DAG requires supertypes
before subtypes in the Wasm type section. This ordering, exact class identity, and identity
hash became shared infrastructure for type tests, fields, constants, and selector dispatch.

## Closures and dynamic dispatch

The closure campaigns added typed mutable capture cells, closure contexts, one closure
object/vtable/function-type ABI, static tear-offs, and `call_ref`. The dispatch campaign
replaced the old FNV dispatch mechanism with one classId/selector-offset table and
closed-world target discovery. The detailed work formerly lived in `F3_LOOP.md`,
`MARCH16_CLOSURES.md`, `PARITY_LOOP.md`, and `PARITY_REORIENT.md`.

Mutable `Core.Box` support grew in stages: infer contents types, register specialized box
types, propagate capture types across functions, and recover precision past Julia's
`Box{Any}` erasure. First-class closures then use the shared object prefix plus context,
vtable, and function-type metadata. Known callees remain direct; erased calls load a typed
vtable entry and use `call_ref`.

## Exceptions and structured control flow

The exception and control campaigns moved exact Julia exception objects through a typed
tag, preserved bottom/throwing flow, unified symbolic labels, normalized supported
crossing regions, and made unsupported regions reject explicitly. The detailed plan was
formerly `MARCH6_PLAN.md` plus sections of the parity loop documents.

The statement inversion made the typed builder—not returned byte vectors—the live value
channel. Exception work then taught the same stackifier about try regions and typed
exception payloads instead of maintaining a second flow driver.

## Parity method

The campaigns used dart2wasm as the structural oracle and native Julia as the behavioral
oracle. A result type is a byproduct of typed emission, never something guessed afterward.
Passing differential tests alone never establishes structural correspondence, while
structural similarity never overrides Julia semantics. Old phase order, parity percentages,
and census counts are obsolete; current locks and reproductions decide current work.

## The finishing march, phases 1–12 (PR #122, 2026-09-01 … 2026-09-22)

From 102 locks at `7897b316` to 127 locks plus the charter. Phase 1 built the inner loop
(smoke, probes, lanes). Phase 2 deleted dead definitions, 278 narration tags and 454 patch
markers, and gathered 17 scattered debug reads into one options struct. Phases 3–5 moved
numeric ops, invoke targets, foreigncalls and builtins onto identity-keyed registries with no
name-keyed arms (R19, R20, R21 → 0) and deleted the bespoke string builders. Phase 6 added
two-tier located diagnostics. Phases 7–9 hardened the public surface and the host boundary.
Phase 10 introduced the NIR boundary and the sidecar prototype. Phase 11 added the TLA+ layer,
which grew to 11 models and 42 instances in CI. Phase 12 established:
- one inference path;
- one closed-world numbering;
- constant evaluation by rule instead of by list;
- NIR stages 1–2 (R29a 425 → 161);
- the first steps of the typed value channel (R3 93 → 75, R7 57 → 32, R27 54 → 29);
- dart's closure layout with per-arity vtables;
- runtime-Vararg splats as direct calls.

An audit on 2026-09-22 found the march drifting from its intent. The plan had become judged
by its own exit checks; targets had been relabeled "floors"; dart parity was assumed where
it was never measured. That audit produced `dev/CHARTER.md`, the definition of done since.

## Phase 13 — closing the charter (2026-09-23 …)

- R34 → 0: every catch that swallowed a failure became Julia's own non-throwing query or a
  located reject (the compiled-bytes cache went with its catch). C6 gained R39.
- L130 (every file outside src consumed), L131 (every algorithm mapped to its model),
  L132 (every dart anchor resolves at the pin), L133 (the standalone bodies are exact), R38.
- Host imports precede every defined function; rand() is seeded by the host at startup.
- Type objects are instances of their kind, keyed by identity and populated in program order.
- The builder checks an `if`'s then-branch value types at `else`, as dart's else_ does.
- A MemoryRef keeps its offset in a field and across a call; Vector growth runs Julia's own
  bodies (ten overlays and the grow stand-in deleted), R37 = 0, C1 closed.
- R39 = 0, C6 closed: `ncodeunits` and `Symbol` are Julia's methods beyond String and Symbol.
- A call binds only to the specialization Julia selects (L135); the collector prunes by
  reachability, so a site that keeps an abstract invoke keeps its body (InvokePrune).
- The wasm runtime is required: no test passes without running its wasm (L134).
- Int128 limbs are modeled (Int128Limbs): raw shifts past 128 answered wrong; division and
  the byte swap compile. One storage-pointer offset serves every load and store (a byte
  store ignored its index; String loads and stores were off by one).
- Seeded Random runs on 1.13 (its SHA-512 seeding). objectid of an immutable is Julia's
  jl_object_id_ (content hash), so an immutable struct is a correct Dict or Set key.
- Every value emission names its expected type (R17 = 0, counted on the parse tree), and a
  constant pushes exactly its static type, every reference constant non-null (L136).
- muladd and fma round once (Julia's fma_emulated), so Julia's own math is bit-exact with
  native (smoke bit_exact_math); twelve approximating math overlays deleted.

## Phase 13 — Julia's own bodies (2026-09-28 …)

- Thirty bit-level overlays deleted: Julia's own bodies match native (julia_bit_bodies).
- A MemoryRef or Memory held erased dispatches: each dispatch reads the callee's declared
  signature and tells a Memory by its array type, and the collector counts memoryrefnew and
  Memory allocation as instantiations (smoke memoryref_erased).
- Every definition carries its return type, `::Any` only in R30_ANY_SEAMS's named seams
  (R30 = 0; C4 closed). The reduce/foldl overlays gave way to Julia's own bodies.
- A captured variable is typed by every write into its box across the closed world, never by
  a closure body's guess (CaptureType; the guess trapped where Julia answers).
- Every algorithm has its model (C8 closed): ClassIdSwitch, OperandStack, CaptureType,
  EgalDispatch, RecGroup. A recursive type registers with its strongly connected component
  (Tarjan over the translators' references) and the section's recursion groups are computed,
  so a two-type cycle keeps both field types (placeholder-and-patch erased one to structref).
- Self-hosting leftovers deleted. The `$JlType` hierarchy is created right after Top, so
  `Any` is anyref everywhere (L137); the pass that rewrote finished types is gone.
- The oracle is bit-exact (L138): a tolerance only where native calls a named BLAS/LAPACK
  routine. 22 collection overlays gave way to Julia's bodies (two answered the wrong sign for
  maximum/minimum over signed zeros); isequal of floats is Julia's fpiseq. An :invoke calls
  the method it names (L139): unique(::Vector{Float64}) had compiled to infinite recursion.
- A type-structure foreigncall folds, so SparseArrays compiles from its own source (its
  extension is gone); BLAS/LAPACK overlay reasons are checked against Julia's methods (L140).
- A constant is interned by `===` (L141): an isequal key gave `(0x01,)` the `(1,)` global and
  Random's hash_seed trapped. The Random and Statistics extensions are gone (L54).

## Phase 13 — layouts by structure (2026-09-29 …)

- A concrete struct is laid out by its fields whatever it subtypes (L142): a Diagonal took the
  Matrix layout, and a struct's Matrix field the Vector one. Six LinearAlgebra overlays went.
- The builder carries what codegen emits, each node anchored to its dart class: 20 unused
  emitters and emit_raw! (L13) went; br_on_null/br_on_non_null check their target (dart).
- SimpleDiffEq's oracle allows muladd's rounding in every case, checked against each solver's step; on Julia 1.13.1 the Vector-state RK4/Tsit5 solves compile and run bit-exact.
- titlecase is Julia's rule over utf8proc's grapheme breaks, ported and checked against the C library; String(::SubString) copied a byte late — one storage-pointer rule now (L143).
- Every definition in src names its dart counterpart or Julia necessity (R32 0, C2 closed); typed IR is read only through the NIR (R29a, R29b); a type nothing extends is final (dart's subtyping prefix).
- C10 closed: a trap names each frame (L159, L157), one compile entry (L158), rethrow(e) keeps its stack (L145), an escaped exception names its type (L160), the statement lane is strict on throws (L161), the locator follows every closure (L147), the full matrix has a 20-minute budget per lane (L162). C10 restated at Dale's direction (2026-10-20, fast is first, strict is final): a landing's gate is `bash dev/gate.sh --block` on this machine, at most 60 s of wall, on its own record (L194, L195); the full matrix runs on every landed head, non-blocking, and once, blocking, on PR #122's merge head; then hardened: the QA families a change selects, stages blind to the caller's WT_* variables, a red run that stands, the warm runner in the tree, literal budgets under a 1.5 factor cap, timing held to the base's, an exemption only by the change's own row, the record of the whole change, the selections run as behavior; later, the gate's map re-recorded off the landing path in full or incrementally (test/block_impact.jl --pieces) and a lowering table one by its registration, never its shape (A20C13, A26E3).
- An :invoke calls its MethodInstance's function (L170); one consult for which methods Julia selects (L171); no instruction is recorded in dead code, as dart's `_add` (L172); a local is declared through one path, its type checked (L173, R41). One reader of an operand's type, Julia's argextype (L174, R3 locked); codegen asks no inference, its joins and capture record the plan's (L152); a global resolved once (L175).
- One class set, closed_world_classes, read by the enrollment, the no-method records, the ambiguity search and the numbering (L176); one rule for a match that is one signature (L177); one bound for a call's candidate products; the plan writes nothing into the world (L78); an invoke_in_world no one method covers is a dynamic call.
- A value meets a sink through one conversion typed by its own type: one widening check, the funnel's (L178); no ladder beside it, one box producer; one TypeError builder, one `Type{X}` element rule, the type-object test over the static type, one class test (L179).
- One table per construct: the operator table and the conversion table, one width rule, one operand table, one loop-bounds definition (L180). One CFG, Julia's own (nir_cfg: compute_basic_blocks over the NIR), read by the stackifier (its blocks, edges and jump targets), the trampolines, the loop bounds, the proven-dead and definite-initialization proofs and the stub reset; one dominator computation, Julia's naive_idoms (L181). A constant callee is its object, resolved once at the boundary, a capture-holding one's self in its own field (L182); one as-checker per (target, static type), its rejection each caller's (L183). One owner of a compile's state, its Translator and its module's registries (R40 locked at 0); a host's module checked at the entry, before collection; the `optimize_ir` keyword removed (public API); A13E5 found resolved.
- Audit #16's fixes: one widening rule into any register and every conversion target resolved once (L180); `nothing` null at every nullable reference of the any hierarchy (L178); a retarget recomputed every round (L40); a nested captor joins its box. Audit #17's: a captor's write through any operand joins its box; a primitive's width its own bits (L180); one storage-pointer rule, E5 (L143); no ENV read outside the options (L158); `#undef` distinct from `nothing` in a pointer slot, every reference read checked, A17E1 and A12E1 closed (L63, Undef.tla).
- One export namer: a compiled function is named by its Julia identity (show_spec_sig; of two methods over one specialization the less specific adds its own signature, by `morespecific`), each export name taken once or refused, never a counter, and a link_roots hook's exports requested and made once (L184); one query for the import at a function index (L185); the host runtime generated from each module's imports (L150).

## Phase 1 — the rebuild (PR #128, 2026-10-21 …)
- The file map, the anchors and the quarantine: a file of src/ outside src/julia loads only through `include_dart` from the pin table, every definition there carries `@parity` and every src/julia definition `@quarantine`, each checked where it is written and every method and binding covered when the package loads (L210, L211, L212); every anchor's line declares its symbol at the pin, read where it is written and at load, the gate requiring the checkout (L213); include_dart loads every port in two passes, type declarations first, into a module per dart package and prefixed library, every method matched to the definition whose evaluation made it and every @quarantine API one its definition references (L210, L211, L212); every Union a `@closed` sum, every match over one `@exhaustive` (L217), every ported signature and field typed, a nullable field dart's `T?` (L214, L215); each mirror of a Julia form names it, checked by converting a sample at load (L225).

## Phase 2 — v0.8.0 (2026-12-03 …)
- Multi-entry `Entry` + typed `Config` + `MultiEntryHandoff.tla` (2.0); layered `TRIM_METHOD_TABLE`/`EXT_METHOD_TABLE` (`trim_patches=true`, zero Base mutation), General-safe stdlib extensions (`Printf`, `Statistics`, `SparseArrays`, `TOML`, `Logging`), `BigInt` string parsing, `IdSet`, 128-bit/unsigned checked arithmetic, and NIR/constant provenance diagnostics (2.1). Opt-in `Config.exception_mode` (`:values`/`:control`/`:none`) + `ExceptionMode.tla` (TLC 4/4, -60% to -98% size), world-independent `ir_cache`, and Node 24 LTS verification (`NODE_MIN_MAJOR=24`) (2.4). Tarjan-SCC cyclic constant heap serializer + `pre_image_hooks` + `@mtkbuild` MTK/Tsit5 differential green (2.2); full pure-WasmGC SciML (10/10: Tsit5 OOP/IIP, Vern7, stiff Rodas5P+ForwardDiff, MTK, LinearSolve LU/QR/GMRES, NonlinearSolve Newton/TrustRegion) and `Images.jl` (15/15 incl. FFTL/DCT/Canny/Otsu/SSIM) differential green with zero C `_jll`s, zero JSPI, Audit v3 soundness (`isoverlayed=true`), and provenance v3 (2.3). Downstream ecosystem upgraded & verified green (`Therapy.jl` v0.5.0 1056/1056, `Snapshot.jl` v0.3.2 393/393 incl. cyclic structs, `WasmMakie.jl` v0.3.2 1814/1814 with 159 lines of obsolete `WTGAP` removed), GroupTherapyOrg compat bounds widened (`- 0.99, 1`), and docs overhauled with live 3D `LorenzExplorer` & `ImageStudio` WasmGC showcases (2.5).
