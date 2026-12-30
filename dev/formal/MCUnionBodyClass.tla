--------------------------- MODULE MCUnionBodyClass --------------------------
\* implements: src/julia/classes.jl unionall_class
\* implements: src/julia/classes.jl _meet_class!
(* unionall_class (src/julia/classes.jl) over every Union of one to three     *)
(* parametric templates as U, from any member. Claims: IsClass, HoldsAll,    *)
(* Nearest, Ends.                                                           *)
(* Broken: MCUnionBodyClassBroken.cfg (NoFreeCheck), IsClass.                 *)
EXTENDS UnionBodyClass
=============================================================================
