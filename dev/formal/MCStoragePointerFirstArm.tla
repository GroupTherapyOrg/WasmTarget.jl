---------------------------- MODULE MCStoragePointerFirstArm ----------------------------
\* implements: legacy/src/codegen/statements.jl _storage_relative_pointer_is_closed
\* implements: legacy/src/codegen/statements.jl _trace_memmove_ptr
(* The trace answers a phi with its first arm's object (PhiArms = First). *)
EXTENDS StoragePointer
MCN == 4
MCPhiArms == "First"
MCClosureFollowsPhi == TRUE
=============================================================================
