--------------------------- MODULE MCTypeSubtype ----------------------------
\* implements: src/julia/runtime/jltypes.jl jl_subtype
\* implements: src/intrinsics.jl generate_static_intrinsic
(* the run-time subtype test of two type values (src/runtime/common/type.jl   *)
(* _TypeUniverse_is_subtype, the <: builtin's arm) over every pair of the     *)
(* lattice, inside Julia's forall/exists loop over its union decisions.      *)
(* Claims: Agrees, Fueled, Ends. Broken: MCTypeSubtypeCovariantBroken.cfg     *)
(* (CovariantParams), Agrees; MCTypeSubtypeFieldwiseBroken.cfg (Fieldwise),   *)
(* Agrees; MCTypeSubtypeNoBottomExceptionBroken.cfg (NoBottomException),       *)
(* Agrees.                                                                     *)
EXTENDS TypeSubtype
=============================================================================
