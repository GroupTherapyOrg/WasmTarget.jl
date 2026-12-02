---------------------------- MODULE MCDefiniteInitRegionAnyNothing ----------------------------
\* implements: legacy/src/codegen/statements.jl _definitely_initializes_in_nir
(* Every `nothing` in no block, not the trailing ones alone (TrailingOnly = FALSE). *)
EXTENDS DefiniteInit
MCN == 4
MCMeet == "Intersect"
MCCatchEdge == TRUE
MCUpsilonIsUse == TRUE
MCTrailingOnly == FALSE
MCExt == TRUE
=============================================================================
