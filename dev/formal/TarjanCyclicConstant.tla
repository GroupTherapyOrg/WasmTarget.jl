----------------------- MODULE TarjanCyclicConstant ------------------------
(* Tarjan-SCC cyclic heap constant serialization (dev/MARCH.md 2.2, generalizing
   CyclicConstant.tla to arbitrary strongly connected components of Julia mutable
   structs, mutable WasmArray backing stores, runtime-written structs, and
   immutable structs/tuples/MemoryRefs).

   Given a nontrivial SCC `Objs` and external already-built `Leaves`:
   - Every edge `f \in Fields` has an `Owner[f] \in Objs`, a `Target[f] \in Objs \cup Leaves`,
     a WasmGC mutability flag `WasmMutable[f] \in BOOLEAN`, and a placeholder-readiness
     flag `Closable[f] \in BOOLEAN` (nullable RefType or non-cyclic dummy-initializable).
   - `Close` is a subset of edges pointing into `Objs` chosen to break all cycles.
     In the sound construction, every `f \in Close` has `WasmMutable[f] /\ Closable[f]`.
   - Phase 1 (`Alloc(o)`): allocate each `o \in Objs` into a local once every
     non-closing edge `f \in FieldsOf(o) \ Close` has its target already `Made`.
     Non-closing edges receive `Target[f]`; closing edges receive `"placeholder"`.
     (Wait: because `Objs \ Close` is acyclic whenever `Close` is a feedback edge set,
     topological order always completes all `o \in Objs`, including immutable structs
     and mutable structs with non-nullable fields!)
   - Phase 2 (`Set(f)`): for every `f \in Close`, once both `Owner[f]` and `Target[f]`
     are allocated in locals, emit `struct.set` / `array.set` to write `Target[f]`.
   - Phase 3 (`Publish`): once every `o \in Objs` is allocated and every `f \in Close`
     holds `Target[f]`, atomically publish every `o \in Objs` into its lazy global.
   - `Read`: an external caller reading ANY published member of `Objs` observes NO
     `"placeholder"` or `"unset"` on ANY object of the SCC (`NoEarlyRead`).

   Broken flags (each FALSE in the clean instance, one TRUE per Broken cfg):
   - `EarlyPublish`: publishes globals before all closing edges are written -> NoEarlyRead.
   - `WriteImmutable`: allows closing an edge with ~WasmMutable[f] -> Valid.
   - `SkipClose`: allows Publish while a closing edge still holds `"placeholder"` -> Complete.
   - `ImmutableCycle`: removes the sole closing edge from a cycle -> Deadlock. *)

EXTENDS FiniteSets

CONSTANTS Objs, Leaves, Fields, Owner, Target, WasmMutable, Closable, Close,
          EarlyPublish, WriteImmutable, SkipClose

VARIABLES alloc, val, done, published, readBad, badSet
vars == <<alloc, val, done, published, readBad, badSet>>

FieldsOf(o) == {f \in Fields : Owner[f] = o}
Made(x) == x \in Leaves \/ x \in alloc

Init == /\ alloc = {}
        /\ val = [f \in Fields |-> "unset"]
        /\ done = FALSE
        /\ published = FALSE
        /\ readBad = FALSE
        /\ badSet = FALSE

(* Phase 1: allocate object `o` into a local once all non-closing outgoing edges are Made *)
Alloc(o) ==
    /\ ~done /\ o \notin alloc
    /\ \A f \in FieldsOf(o) : (f \in Close /\ (Closable[f] \/ WriteImmutable)) \/ Made(Target[f])
    /\ alloc' = alloc \cup {o}
    /\ val' = [f \in Fields |->
                  IF Owner[f] = o
                  THEN IF f \in Close THEN "placeholder" ELSE Target[f]
                  ELSE val[f]]
    /\ UNCHANGED <<done, published, readBad, badSet>>

(* Phase 2: write closing edge `f` once both Owner[f] and Target[f] are allocated *)
Set(f) ==
    /\ ~done /\ f \in Close /\ Owner[f] \in alloc /\ val[f] = "placeholder" /\ Made(Target[f])
    /\ (WasmMutable[f] \/ WriteImmutable)
    /\ val' = [val EXCEPT ![f] = Target[f]]
    /\ badSet' = (badSet \/ ~WasmMutable[f])
    /\ UNCHANGED <<alloc, done, published, readBad>>

(* Phase 3: atomically publish all SCC globals once every object is allocated and closed *)
Publish ==
    /\ ~done /\ alloc = Objs
    /\ (SkipClose \/ \A f \in Close : val[f] = Target[f])
    /\ done' = TRUE
    /\ published' = TRUE
    /\ UNCHANGED <<alloc, val, readBad, badSet>>

(* Broken: publish a member global as soon as at least one object is allocated *)
EarlyStore ==
    /\ EarlyPublish /\ ~published /\ alloc # {}
    /\ published' = TRUE
    /\ UNCHANGED <<alloc, val, done, readBad, badSet>>

(* Any external read of any published member must see every field fully initialized *)
Read ==
    /\ published
    /\ readBad' = (readBad \/ \E f \in Fields : val[f] \in {"placeholder", "unset"})
    /\ UNCHANGED <<alloc, val, done, published, badSet>>

Stop == done /\ UNCHANGED vars

Next == (\E o \in Objs : Alloc(o))
     \/ (\E f \in Fields : Set(f))
     \/ Publish
     \/ EarlyStore
     \/ Read
     \/ Stop

Spec == Init /\ [][Next]_vars /\ WF_vars(Publish)
             /\ \A o \in Objs : WF_vars(Alloc(o))
             /\ \A f \in Fields : WF_vars(Set(f))

TypeOK == /\ alloc \subseteq Objs
          /\ val \in [Fields -> Objs \cup Leaves \cup {"placeholder", "unset"}]
          /\ done \in BOOLEAN /\ published \in BOOLEAN
          /\ readBad \in BOOLEAN /\ badSet \in BOOLEAN

Complete    == done => \A f \in Fields : val[f] = Target[f]
NoEarlyRead == ~readBad
Valid       == ~badSet
Ends        == <>done
=============================================================================
