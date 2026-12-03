--------------------------- MODULE MCNirHandoff --------------------------------
\* implements: src/julia/nir.jl build_nir
\* implements: src/julia/nir.jl nir_code
\* implements: src/julia/subset.jl check_subset
(* The handoff from Julia's trim inference to the NIR (src/julia/subset.jl     *)
(* check_subset, src/julia/nir.jl build_nir) over a universe of an entry, two *)
(* ccallables it reaches, a plain callee and a ccallable only an abstract     *)
(* record would reach; every world Julia may give (which ccallables it lists  *)
(* twice, which repeats differ, which body holds a form outside the census)   *)
(* and every build order explored. Claims: CcallablesJudged, QueuedReached,   *)
(* OneBodyPerCI, EntriesBuilt, Complete, RepeatAsserted, Aligned,             *)
(* RejectsOnlyGaps,                                                           *)
(* Terminates. Broken: MCNirHandoff{AbstractRecord,QueueAll,NoDedup,          *)
(* UnreadRepeat,SkipOdd,RecordAsBody,KeepIntrinsic,DropEntry}Broken.cfg,     *)
(* header's claim.                                                          *)
EXTENDS NirHandoff
=============================================================================
