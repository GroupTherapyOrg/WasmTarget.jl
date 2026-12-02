--------------------------- MODULE MCUnionAllClass --------------------------
\* implements: src/julia/classes.jl unionall_class
\* implements: src/julia/classes.jl _meet_class!
(* unionall_class (src/julia/classes.jl) over every parametric template of   *)
(* UnionAllClass's table as U. Claims: IsClass, HoldsAll, Nearest, Ends.     *)
(* Broken: MCUnionAllClassBroken.cfg (NoFreeCheck), IsClass.                 *)
EXTENDS UnionAllClass
=============================================================================
