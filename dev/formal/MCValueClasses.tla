-------------------------- MODULE MCValueClasses -------------------------------
\* implements: src/julia/classes.jl closed_world_classes
\* implements: src/julia/classes.jl _meet_value!
\* implements: src/julia/classes.jl _meet_class!
\* implements: src/julia/classes.jl _meet_constant!
(* The closed world's classes (src/julia/classes.jl closed_world_classes,     *)
(* _meet_value!, _meet_class!) over a universe of abstract and concrete       *)
(* classes, a recursive struct (Node), a struct of two fields (Pair) and two  *)
(* kinds, for every program of one or two value types among a DataType, a     *)
(* Union, a Vararg, Type{X} of a DataType, of a Union and of an unknown T, a  *)
(* UnionAll under Type, Union{} and two constants (a Box holding a Float in a *)
(* field declared Any, a Node holding itself), a concrete tuple class and an *)
(* open tuple type, each brought to its record (TupleRecord). Claims: Once,   *)
(* ValuesCovered, SupertypeClosed, FieldsClosed, NothingExtra, Terminates.    *)
(* Broken: MCValueClasses{NoSeenGuard,KindOnly,NoSupertype,NoFields,          *)
(* KindsAlways,NoContents,NoRecordPass}                                       *)
(* Broken.cfg, each its header's claim.                                       *)
EXTENDS ValueClasses
=============================================================================
