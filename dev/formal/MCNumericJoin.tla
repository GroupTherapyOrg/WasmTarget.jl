----------------------------- MODULE MCNumericJoin -----------------------------
\* implements: legacy/src/codegen/box_capture.jl propagate_numeric_value_types
(* Every well-formed program of 4 statements (literal / opaque Any value /   *)
(* phi / `+`), with the rechecked, restarting VERIFY (Verify = "Restart"):   *)
(* propagate_numeric_value_types as fixed.            *)
EXTENDS NumericJoin
MCN == 4
MCVerify == "Restart"
=============================================================================
