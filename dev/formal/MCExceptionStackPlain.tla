---------------------------- MODULE MCExceptionStackPlain ----------------------------
\* implements: legacy/src/codegen/statements.jl compile_statement!
(* The design in a module with no host-declared import: every entry is top-level. *)
EXTENDS ExceptionStack
=============================================================================
