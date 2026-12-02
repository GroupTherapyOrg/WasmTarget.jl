---------------------------- MODULE MCDataOwnerWrap ----------------------------
\* implements: src/julia/classes.jl _memory_instance_fields
(* The checked instance of DataOwnerWrap.tla: five objects, every order of new *)
(* Memories, Strings, byte Memories over a String, wraps of a pointer and       *)
(* Strings taken from a Memory.                                                 *)
EXTENDS DataOwnerWrap
================================================================================
