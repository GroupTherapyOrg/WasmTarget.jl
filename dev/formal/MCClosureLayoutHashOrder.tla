----------------------- MODULE MCClosureLayoutHashOrder -----------------------
\* implements: legacy/src/codegen/structs.jl register_closure_type!
\* implements: legacy/src/codegen/closures.jl build_closure_vtable!
(* Same instance shape as MCClosureLayout (reused via EXTENDS); only the      *)
(* HashOrderCapture CONSTANT differs, set in MCClosureLayoutHashOrderBroken.  *)
(* A distinct .tla name is required because run_tlc.sh derives the module to *)
(* check from a `MC<Name>[Variant]Broken.cfg` by stripping "Broken.cfg".      *)
EXTENDS MCClosureLayout
=============================================================================
