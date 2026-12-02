---------------------------- MODULE MCStoragePointerPhiEscape ----------------------------
\* implements: legacy/src/codegen/statements.jl _storage_relative_pointer_is_closed
\* implements: legacy/src/codegen/statements.jl _trace_memmove_ptr
(* The closure accepts a phi or pi consumer without following it (ClosureFollowsPhi = FALSE). *)
EXTENDS StoragePointer
MCN == 4
MCPhiArms == "All"
MCClosureFollowsPhi == FALSE
=============================================================================
