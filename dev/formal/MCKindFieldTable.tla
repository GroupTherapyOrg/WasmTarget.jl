--------------------------- MODULE MCKindFieldTable ---------------------------
\* implements: src/julia/classes.jl kind_field_table
\* implements: src/julia/classes.jl KindFieldTable
\* implements: src/code_generator.jl visit_instance_get
(* A DataType's own field read at run time from its per-field table by class *)
(* id (KindFieldTable.tla), over every receiver of five classes and three    *)
(* fields. Claims: ReadAgrees, ReadAnswers, SuperClosed. Broken, each        *)
(* refuted by ReadAgrees: MCKindFieldTableNullIsUndefBroken.cfg,             *)
(* MCKindFieldTableGapIsNullBroken.cfg.                                      *)
EXTENDS KindFieldTable
=============================================================================
