---------------------------- MODULE MCExceptionStackDeep ----------------------------
\* implements: legacy/src/codegen/statements.jl compile_statement!
(* The design three calls deep: a callback inside a callback, four frames. *)
EXTENDS ExceptionStack
=============================================================================
