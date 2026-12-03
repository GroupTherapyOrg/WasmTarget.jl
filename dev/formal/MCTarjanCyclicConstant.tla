---------------------- MODULE MCTarjanCyclicConstant ----------------------
\* implements: src/julia/cyclic_constants.jl _plan_scc_order
\* implements: src/constants.jl ensure_constant
(* Model-checked instance of Tarjan-SCC cyclic heap serialization (dev/MARCH.md 2.2):
   4-object SCC mixing:
     - Parent: mutable struct with nullable mutable field f_pc -> Child
     - Child:  mutable struct with NON-NULLABLE field f_cp -> Parent and leaf f_cl -> L
     - Arr:    mutable WasmArray with nullable mutable slot f_aw -> Wrap
     - Wrap:   IMMUTABLE struct with immutable fields f_wp -> Parent, f_wa -> Arr
   Plus a pure-immutable cycle variant (CloseEmpty) showing deadlock/rejection when
   no closable mutable edge exists on a cycle.
   Claims: TypeOK, Complete, NoEarlyRead, Valid, Ends.
   Broken:
     - MCTarjanCyclicConstantEarlyPublishBroken.cfg   (NoEarlyRead)
     - MCTarjanCyclicConstantWriteImmutableBroken.cfg (Valid)
     - MCTarjanCyclicConstantSkipCloseBroken.cfg      (Complete)
     - MCTarjanCyclicConstantImmutableCycleBroken.cfg (Deadlock) *)
EXTENDS TarjanCyclicConstant, TLC

mc_Objs   == {"Parent", "Child", "Arr", "Wrap"}
mc_Leaves == {"L"}
mc_Fields == {"f_pc", "f_cp", "f_cl", "f_aw", "f_wp", "f_wa"}

mc_Owner ==
    "f_pc" :> "Parent" @@
    "f_cp" :> "Child"  @@
    "f_cl" :> "Child"  @@
    "f_aw" :> "Arr"    @@
    "f_wp" :> "Wrap"   @@
    "f_wa" :> "Wrap"

mc_Target ==
    "f_pc" :> "Child"  @@
    "f_cp" :> "Parent" @@
    "f_cl" :> "L"      @@
    "f_aw" :> "Wrap"   @@
    "f_wp" :> "Parent" @@
    "f_wa" :> "Arr"

\* Parent.f_pc and Arr.f_aw are mutable & nullable; Child.f_cp is mutable but NON-NULLABLE;
\* Wrap.f_wp and Wrap.f_wa are IMMUTABLE.
mc_WasmMutable ==
    "f_pc" :> TRUE  @@
    "f_cp" :> TRUE  @@
    "f_cl" :> FALSE @@
    "f_aw" :> TRUE  @@
    "f_wp" :> FALSE @@
    "f_wa" :> FALSE

mc_Closable ==
    "f_pc" :> TRUE  @@
    "f_cp" :> FALSE @@
    "f_cl" :> FALSE @@
    "f_aw" :> TRUE  @@
    "f_wp" :> FALSE @@
    "f_wa" :> FALSE

mc_CloseClean      == {"f_pc", "f_aw"}
mc_CloseImmutable  == {"f_pc", "f_wa"}
mc_CloseEmpty      == {}
=============================================================================
