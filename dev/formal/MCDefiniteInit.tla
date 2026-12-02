---------------------------- MODULE MCDefiniteInit ----------------------------
\* implements: legacy/src/codegen/statements.jl _definitely_initializes_in_nir
(* Every well-formed program of 5 statements of the classic kinds, start_pc = 1; the real must-analysis (Meet = Intersect). *)
EXTENDS DefiniteInit
MCN == 5
MCMeet == "Intersect"
MCCatchEdge == TRUE
MCUpsilonIsUse == TRUE
MCTrailingOnly == TRUE
MCExt == FALSE
=============================================================================
