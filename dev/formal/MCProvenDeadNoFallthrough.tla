---------------------------- MODULE MCProvenDeadNoFallthrough ----------------------------
\* implements: legacy/src/codegen/generate.jl stmt_is_proven_unreachable
(* A goto-if-not treated like a goto: its fall-through block is dropped (CondFallthrough = FALSE). *)
EXTENDS ProvenDead
MCN == 5
MCCondFallthrough == FALSE
MCCatchEdge == TRUE
MCTrailingOnly == TRUE
=============================================================================
