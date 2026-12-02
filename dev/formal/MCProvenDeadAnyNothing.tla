---------------------------- MODULE MCProvenDeadAnyNothing ----------------------------
\* implements: legacy/src/codegen/generate.jl stmt_is_proven_unreachable
(* Every `nothing` in no block, not the trailing ones alone (TrailingOnly = FALSE): a reachable mid-body `nothing` reads as dead. *)
EXTENDS ProvenDead
MCN == 5
MCCondFallthrough == TRUE
MCCatchEdge == TRUE
MCTrailingOnly == FALSE
=============================================================================
