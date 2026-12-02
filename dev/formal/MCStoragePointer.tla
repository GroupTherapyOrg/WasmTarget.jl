---------------------------- MODULE MCStoragePointer ----------------------------
\* implements: legacy/src/codegen/statements.jl _storage_relative_pointer_is_closed
\* implements: legacy/src/codegen/statements.jl _trace_memmove_ptr
(* Every graph of 4 nodes; the real trace and closure. *)
EXTENDS StoragePointer
MCN == 4
MCPhiArms == "All"
MCClosureFollowsPhi == TRUE
=============================================================================
