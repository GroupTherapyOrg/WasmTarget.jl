--------------------------- MODULE MCMultiEntryHandoff --------------------------------
\* implements: src/julia/entry.jl compile
\* implements: src/julia/subset.jl check_subset
(* Multi-entry handoff from Julia trim inference to NIR (dev/MARCH.md 2.0):
   multiple declared entries (Entries = {E, E2}) queued together in one ClosedWorld
   and built into one Wasm module. Claims: TypeOK, EntriesBuilt, CcallablesJudged,
   QueuedReached, OneBodyPerCI, Complete, Aligned, RejectsOnlyGaps, Terminates.
   Broken: MCMultiEntryHandoffDropEntryBroken.cfg (violates EntriesBuilt). *)
EXTENDS MultiEntryHandoff
=============================================================================
