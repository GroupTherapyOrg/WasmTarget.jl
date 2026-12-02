---------------------------- MODULE SubtypeRelation ----------------------------
(***************************************************************************)
(* formal(dev/formal/SubtypeRelation.tla): whether class S is a subtype of  *)
(* class T is Julia's question, answered once by Julia's <: over the closed *)
(* world's classes and recorded where the class-id numbering keeps it        *)
(* (src/class_info.jl ClassIdNumbering, its supertypes). Two readers take   *)
(* it: the runtime type rules (src/types.jl _buildTypeRules, dart's          *)
(* types.dart:1236, whose translator.subtypes.getSubtypesOf it ports) and    *)
(* the class-id ranges of a class (getConcreteClassIdRange, class_info.dart:*)
(* 831, by the DFS subclasses and the implementors the relation gives).      *)
(*                                                                           *)
(* A tuple record (src/julia/classes.jl TupleRecord) is WasmTarget's class  *)
(* for a tuple held in an open slot: Julia's <: never puts that class under *)
(* an open tuple type, whose test of a record's value depends on its        *)
(* elements at run time, the runtime's jl_subtype (julia/src/subtype.c:1348 *)
(* subtype_tuple); the ranges hold the record as the class its values are   *)
(* held in (open_tuple_holds), which no type rule restates.                  *)
(*                                                                           *)
(* ABSTRACTION. Classes: Any; Num (abstract) above Int (concrete); Kind     *)
(* (DataType, concrete) above TypeInt (Type{Int}: Julia's subtype.c:1558    *)
(* `jl_typeof(tp0) == yd`) and under TypeOpen (the open Type{T}); OpenTup  *)
(* (Tuple{Vararg{Int}}, abstract) above Tup2 (Tuple{Int,Int}, concrete);     *)
(* Rec2 (the record of arity 2, concrete, a struct under Any alone).         *)
(*                                                                           *)
(* Claims:                                                                   *)
(*   RulesAreJulias  a type rule S -> T exists exactly where Julia's S <: T  *)
(*                   holds (S /= T, T /= Any: dart skips Object)             *)
(*   ReadersAgree    for T other than Any (the runtime answers Any itself), *)
(*                   a concrete class S other than a record is in T's       *)
(*                   ranges exactly where S = T or the rule S -> T exists    *)
(*   RecordsAtRunTime no type rule has a record below it: its value's test  *)
(*                   is the runtime's                                        *)
(* Broken variants: OwnTupleRule (the type rules keep their own open-tuple  *)
(* rule: a record under the open tuple types its arity admits, a concrete    *)
(* tuple under none) and OwnTypeRule (Type{X} under its kind alone), each    *)
(* refuted by RulesAreJulias.                                                *)
(***************************************************************************)
EXTENDS Naturals

CONSTANTS
    OwnTupleRule,   \* Broken: _buildTypeRules keeps open_tuple_holds for an open tuple superclass
    OwnTypeRule     \* Broken: _buildTypeRules puts Type{X} under X's kind alone

Classes  == {"Any", "Num", "Int", "Kind", "TypeInt", "TypeOpen", "OpenTup", "Tup2", "Rec2"}
Concrete == {"Int", "Kind", "Tup2", "Rec2"}
Records  == {"Rec2"}

\* Julia's supertype chain (Base.supertype), Any its root
Super == [c \in Classes |-> CASE c = "Int" -> "Num" [] c = "TypeInt" -> "Any" [] c = "Tup2" -> "Any" [] OTHER -> "Any"]

\* Julia's S <: T over the closed world's classes, the one relation, computed once
RECURSIVE OnChain(_, _)
OnChain(s, t) == s = t \/ (s # "Any" /\ OnChain(Super[s], t))
JuliaSub(s, t) ==
    \/ OnChain(s, t)
    \/ t = "Any"
    \/ (s = "TypeInt" /\ t \in {"Kind", "TypeOpen"})   \* subtype.c:1550 jl_is_type_type arm; Type{Int} <: Type
    \/ (s = "Kind" /\ t = "TypeOpen")                  \* DataType <: Type
    \/ (s = "Tup2" /\ t = "OpenTup")                   \* subtype_tuple: (Int, Int) admits Vararg{Int}
Rel == {<<s, t>> \in Classes \X Classes : JuliaSub(s, t)}

\* reader 1, the type rules: the relation, unless a Broken variant keeps its own rule
OwnTuple(s, t) == t = "OpenTup" /\ s \in Records      \* open_tuple_holds: the record of an admitted arity
OwnType(s, t)  == s = "TypeInt" /\ t = "Kind"
Rule(s, t) ==
    /\ s # t /\ t # "Any"
    /\ IF OwnTupleRule /\ t = "OpenTup" THEN OwnTuple(s, t)
       ELSE IF OwnTypeRule /\ s = "TypeInt" THEN OwnType(s, t)
       ELSE <<s, t>> \in Rel
Rules == {<<s, t>> \in Classes \X Classes : Rule(s, t)}

\* reader 2, a class's ranges: its concrete classes by the relation (DFS subclasses and implementors),
\* and for an open tuple type the record classes its values are held in (open_tuple_holds)
Holds(t) == IF t = "OpenTup" THEN Records ELSE {}
Ranges(t) == {s \in Concrete : <<s, t>> \in Rel} \cup Holds(t)

VARIABLE tested
Init == tested \in Classes
Next == UNCHANGED tested
Spec == Init /\ [][Next]_tested

TypeOK           == tested \in Classes
RulesAreJulias   == \A s \in Classes : (s # tested /\ tested # "Any") => (<<s, tested>> \in Rules <=> JuliaSub(s, tested))
ReadersAgree     == tested # "Any" => \A s \in Concrete \ Records : s \in Ranges(tested) <=> (s = tested \/ <<s, tested>> \in Rules)
RecordsAtRunTime == \A r \in Records : <<r, tested>> \notin Rules
=============================================================================
