------------------------- MODULE MCNumericJoinDroppedPhi -------------------------
\* implements: legacy/src/codegen/box_capture.jl propagate_numeric_value_types
(* VERIFY rechecks each phi's join but drops only the phi (Verify = "Join"): *)
(* a call typed THROUGH the dropped phi keeps its type -- NumericJoin.tla     *)
(* FINDING 2, which the pre-fix code (Verify = "Drop") shared.                  *)
EXTENDS NumericJoin
MCN == 4
MCVerify == "Join"
=============================================================================
