---------------------------- MODULE MCDefiniteInitRegionUpsilonNotUse ----------------------------
\* implements: legacy/src/codegen/statements.jl _definitely_initializes_in_nir
(* An upsilon carrying the subject to a handler not read as a use (UpsilonIsUse = FALSE). *)
EXTENDS DefiniteInit
MCN == 4
MCMeet == "Intersect"
MCCatchEdge == TRUE
MCUpsilonIsUse == FALSE
MCTrailingOnly == TRUE
MCExt == TRUE
=============================================================================
