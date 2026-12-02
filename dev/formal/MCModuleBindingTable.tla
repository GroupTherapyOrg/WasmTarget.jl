------------------------ MODULE MCModuleBindingTable ------------------------
\* implements: src/julia/runtime/bindings.jl _make_module_binding_table
(* module_binding_table's readers (src/julia/runtime/bindings.jl) over every *)
(* native answer of ModuleBindingTable's pairs, every order code generation  *)
(* makes the constants in and every queried pair. Claims: Sound, Answered,   *)
(* Ends. Broken: MCModuleBindingTableAbsentBroken.cfg (AbsentOutside),       *)
(* Sound; MCModuleBindingTableEarlyBroken.cfg (EarlyBuild), Answered.        *)
EXTENDS ModuleBindingTable
=============================================================================
