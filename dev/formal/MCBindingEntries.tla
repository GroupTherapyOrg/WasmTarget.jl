------------------------- MODULE MCBindingEntries ----------------------------
\* implements: src/julia/runtime/bindings.jl _binding_graph_numbered
\* implements: src/intrinsics.jl generate_static_intrinsic
(* the module binding table's Binding entries (src/julia/runtime/bindings.jl) *)
(* over every native binding, graph and numbered class set, and every held   *)
(* pair. Claims: SoundBinding, NoUnnumbered, AnsweredNumbered, Ends. Broken: *)
(* MCBindingEntriesUnnumberedBroken.cfg (AdmitUnnumbered), NoUnnumbered.    *)
EXTENDS BindingEntries
=============================================================================
