---------------------------- MODULE MCDefiniteInitNoCatchEdge ----------------------------
\* implements: legacy/src/codegen/statements.jl _definitely_initializes_in_nir
(* The proof's successors without an Enter's catch edge (CatchEdge = FALSE). *)
EXTENDS DefiniteInit
MCN == 5
MCMeet == "Intersect"
MCCatchEdge == FALSE
MCUpsilonIsUse == TRUE
MCTrailingOnly == TRUE
MCExt == FALSE
=============================================================================
