---------------------------- MODULE MCDefiniteInitUnion ----------------------------
\* implements: legacy/src/codegen/statements.jl _definitely_initializes_in_nir
(* States merged by union (Meet = Union): a may-analysis in place of the must-analysis. *)
EXTENDS DefiniteInit
MCN == 5
MCMeet == "Union"
MCCatchEdge == TRUE
MCUpsilonIsUse == TRUE
MCTrailingOnly == TRUE
MCExt == FALSE
=============================================================================
