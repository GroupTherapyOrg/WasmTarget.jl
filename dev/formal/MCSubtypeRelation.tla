--------------------------- MODULE MCSubtypeRelation ---------------------------
\* implements: src/julia/classes.jl class_supertypes
\* implements: src/types.jl _build_type_rules
(* The subtype relation, Julia's <: over the closed world's classes computed  *)
(* once, read by the runtime type rules and the class-id ranges              *)
(* (SubtypeRelation.tla), over every tested class. Claims: RulesAreJulias,   *)
(* ReadersAgree, RecordsAtRunTime. Broken, each refuted by RulesAreJulias:   *)
(* MCSubtypeRelationOwnTupleRuleBroken.cfg, MCSubtypeRelationOwnTypeRuleBroken.cfg. *)
EXTENDS SubtypeRelation
=============================================================================
