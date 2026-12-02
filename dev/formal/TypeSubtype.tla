----------------------------- MODULE TypeSubtype ------------------------------
(***************************************************************************)
(* A TLA+ model of the run-time subtype test of two type values, Julia's    *)
(* `S <: T` with both known only at run time (julia/src/builtins.c:572      *)
(* jl_f_issubtype: each operand checked a type, then julia/src/subtype.c's  *)
(* jl_subtype), lowered to the runtime's _TypeUniverse.isSubtype            *)
(*   parity(sdk/lib/_internal/wasm/common/type.dart:1351                    *)
(*          _TypeUniverse.isSubtype)                                         *)
(* ported onto Julia's type kinds (src/runtime/common/type.jl), run inside  *)
(* Julia's own forall/exists loop over its union decisions                  *)
(*   (julia/src/subtype.c:1841 forall_exists_subtype, :1817 exists_subtype, *)
(*    :174 next_union_state, :185 pick_union_decision, :199                  *)
(*    pick_union_element; src/julia/runtime/jltypes.jl).                    *)
(* The kinds are those a program's type values hold beside a run-time test: *)
(* Union{}, Any, a Union, a class's DataType (parameters bound and          *)
(* invariant: the class table, Julia's supertype chains), a tuple type of   *)
(* fixed length (covariant, a Union or a tuple type in a field) and         *)
(* Type{X}. A UnionAll, a free type variable or a Vararg tuple is rejected, *)
(* located, by the link-time check of the program's type values             *)
(* (src/julia/runtime/rtutils.jl run_time_type_gap): the model holds none.  *)
(*                                                                          *)
(* JULIA'S ANSWER (JuliaSub): for these kinds jl_subtype's loops decide     *)
(* every Union met at a covariant position (the top of a side, a tuple's    *)
(* field, recursively) by one member: x <: y holds where for every choice   *)
(* of the left side's Unions some choice of the right side's makes the      *)
(* union-free left below the union-free right (Alts, Base). Base is         *)
(* subtype.c's rules for union-free types: Union{} below every type, every  *)
(* type below Any, tuples of one length field by field, Type{x} below       *)
(* Type{y} exactly where x and y are one type and below the kind of x (DT, *)
(* Julia's DataType), a DataType below another where an ancestor of it has  *)
(* the other's name and the same parameters.                                *)
(*                                                                          *)
(* THE RUNTIME (Step): the rules in their order, reflexivity, left bottom, *)
(* right top, right bottom, a Union on the left by                          *)
(* pick_union_element over the left decisions, a Union on the right (after  *)
(* obviously_in_union) by the right decisions, then the DataType rules, the *)
(* record rule into the fields with the same decisions; the walk is run by  *)
(* Step, one rule a step over a list of goals, subtype.c's exists and       *)
(* forall loops as actions, each decision a bit of its side's stack.        *)
(*                                                                          *)
(* The lattice: Int, Flt <: Real; Vec{p} <: AVec{p}; Type{p} (p Int, Real  *)
(* or Union{}); DT; TB (Core.TypeofBottom, Union{}'s kind, whose supertype  *)
(* is Type{Union{}}, so subtype.c:1562 excludes it from the Type{Y} rule    *)
(* and its supertype walk answers); tuples of                               *)
(* one field (a leaf, Union{Int,Flt}, a tuple of one field) and of two;     *)
(* Unions of two or three members, tuples among them.                       *)
(*                                                                          *)
(* Claims: Agrees (the runtime answers Julia's for every pair), Ends,       *)
(* Fueled (the loops end within their bound). Broken:                       *)
(* MCTypeSubtypeCovariantBroken.cfg (CovariantParams, the class rule        *)
(* comparing names alone, Vec{Int} <: Vec{Real} answered true), Agrees;     *)
(* MCTypeSubtypeFieldwiseBroken.cfg (Fieldwise, a Union decided where it is *)
(* met, the left by both members and the right by either, the record rule   *)
(* field by field: Tuple{Union{Int,Flt}} <: Union{Tuple{Int},Tuple{Flt}}    *)
(* answered false), Agrees; MCTypeSubtypeNoBottomExceptionBroken.cfg       *)
(* (NoBottomException, a Type{Y} below no DataType but a Type{X}, Julia's   *)
(* TypeofBottom exception dropped: TypeofBottom <: Type{Union{}} answered   *)
(* false), Agrees.                                                          *)
(***************************************************************************)
EXTENDS Naturals, Sequences
CONSTANTS CovariantParams, Fieldwise, NoBottomException

Int  == [k |-> "Int"]
Flt  == [k |-> "Flt"]
Real == [k |-> "Real"]
DT   == [k |-> "DT"]
TB   == [k |-> "TB"]   \* Core.TypeofBottom, Union{}'s kind, its supertype Type{Union{}}
Top  == [k |-> "Any"]
Bot  == [k |-> "Bot"]
U(x, y)  == [k |-> "U", a |-> x, b |-> y]
Tup(fs)  == [k |-> "Tup", f |-> fs]
Vec(p)   == [k |-> "Vec", p |-> p]
AVec(p)  == [k |-> "AVec", p |-> p]
TypeT(p) == [k |-> "Type", p |-> p]
UIF == U(Int, Flt)

Leaf   == {Int, Flt, Real, DT, TB}
F1     == {Int, Flt, Real, UIF}
Tup1s  == {Tup(<<x>>) : x \in F1} \cup {Tup(<<Tup(<<UIF>>)>>), Tup(<<Tup(<<Int>>)>>), Tup(<<Tup(<<Flt>>)>>)}
Tup2s  == {Tup(<<x, y>>) : x \in {Int, UIF}, y \in {Int, UIF}} \cup {Tup(<<>>)}
Vecs   == {Vec(p) : p \in {"Int", "Real"}} \cup {AVec(p) : p \in {"Int", "Real"}}
TypeTs == {TypeT(p) : p \in {"Int", "Real", "Bot"}}   \* Type{Union{}} its p "Bot"
DTs    == Leaf \cup Tup1s \cup Tup2s \cup Vecs \cup TypeTs
Unions == {U(x, y) : x \in {Int, DT, Tup(<<Int>>)}, y \in {Flt, Real, Tup(<<Flt>>), TypeT("Int")}}
          \cup {U(Tup(<<Int>>), U(Tup(<<Flt>>), Tup(<<Real>>))),
                U(Tup(<<Tup(<<Int>>)>>), Tup(<<Tup(<<Flt>>)>>)),
                U(Tup(<<Int, Int>>), Tup(<<Flt, Int>>)),
                U(Tup(<<Int, Int>>), U(Tup(<<Flt, Int>>), U(Tup(<<Int, Flt>>), Tup(<<Flt, Flt>>)))),
                U(Tup(<<UIF>>), Real)}
Types  == DTs \cup {Top, Bot} \cup Unions

\* a DataType's supertype chain (Julia's `supertype`), itself first
Anc(d) == CASE d.k = "Int"  -> {d, Real}
            [] d.k = "Flt"  -> {d, Real}
            [] d.k = "Vec"  -> {d, AVec(d.p)}
            [] d.k = "TB"   -> {d, TypeT("Bot")}
            [] OTHER        -> {d}
\* the kind of a Type{X}'s X (jl_typeof): Union{}'s TypeofBottom, any other parameter's DataType
KindOf(p) == IF p = "Bot" THEN TB ELSE DT
ParamSub(x, y) == x = y \/ (y = "Real" /\ x = "Int")   \* a parameter as a type: Int <: Real

\* ---- Julia's answer ----
RECURSIVE Alts(_), FieldAlts(_)
\* the union-free alternatives of a type: each Union at a covariant position decided by one member
Alts(x) == CASE x.k = "U"   -> Alts(x.a) \cup Alts(x.b)
             [] x.k = "Tup" -> {Tup(g) : g \in FieldAlts(x.f)}
             [] OTHER       -> {x}
FieldAlts(fs) == IF fs = <<>> THEN {<<>>}
                 ELSE {<<h>> \o r : h \in Alts(Head(fs)), r \in FieldAlts(Tail(fs))}
RECURSIVE Base(_, _)
Base(a, b) ==
    CASE a.k = "Bot" -> TRUE
      [] b.k = "Any" -> TRUE
      [] a.k = "Any" -> FALSE
      [] b.k = "Bot" -> FALSE
      [] a.k = "Tup" /\ b.k = "Tup" -> Len(a.f) = Len(b.f) /\ \A i \in 1..Len(a.f) : Base(a.f[i], b.f[i])
      [] a.k = "Tup" \/ b.k = "Tup" -> FALSE
      [] a.k = "Type" -> (b.k = "Type" /\ b.p = a.p) \/ b = KindOf(a.p)
      [] b.k = "Type" /\ a.k # "TB" -> FALSE   \* subtype.c:1562; TypeofBottom by its supertype walk below
      [] OTHER -> \E x \in Anc(a) : x.k = b.k /\ (("p" \in DOMAIN b) => ("p" \in DOMAIN x /\ x.p = b.p))
JuliaSub(s, t) == \A x \in Alts(s) : \E y \in Alts(t) : Base(x, y)

\* ---- the runtime ----
ClassRule(s, t) ==
    \E x \in Anc(s) : x.k = t.k /\ (("p" \in DOMAIN t) => ("p" \in DOMAIN x /\
                                    (IF CovariantParams THEN ParamSub(x.p, t.p) ELSE x.p = t.p)))
\* a rule's answer past the Unions: the DataType rules over a non-Union s and t (no recursion)
DataTypeRule(s, t) ==
    IF s.k = "Any" THEN FALSE
    ELSE IF s.k = "Type" THEN (t.k = "Type" /\ t.p = s.p) \/ t = KindOf(s.p)   \* subtype.c:1550
    ELSE IF t.k = "Type" THEN                                         \* subtype.c:1562, TypeofBottom excluded
        IF s.k = "TB" /\ ~NoBottomException THEN t.p = "Bot" ELSE FALSE
    ELSE ClassRule(s, t)                                               \* the class table

MaxD == 8
Bits == [0..MaxD - 1 -> {0, 1}]
Zero == [i \in 0..MaxD - 1 |-> 0]
\* the decision state, jl_unionstate_t for each side: depth, more, used and the bit stack
St0 == [ld |-> 0, lm |-> 0, lu |-> 0, ls |-> Zero, rd |-> 0, rm |-> 0, ru |-> 0, rs |-> Zero]
\* pick_union_decision (subtype.c:185): a bit past `used` is a fresh 0
DecL(st) == LET b == IF st.ld < st.lu THEN st.ls[st.ld] ELSE 0 IN
    [bit |-> b, st |-> [st EXCEPT !.lu = IF st.ld >= st.lu THEN st.lu + 1 ELSE st.lu,
                                  !.ls = IF st.ld >= st.lu THEN [st.ls EXCEPT ![st.lu] = 0] ELSE st.ls,
                                  !.ld = st.ld + 1,
                                  !.lm = IF b = 0 THEN st.ld + 1 ELSE st.lm]]
DecR(st) == LET b == IF st.rd < st.ru THEN st.rs[st.rd] ELSE 0 IN
    [bit |-> b, st |-> [st EXCEPT !.ru = IF st.rd >= st.ru THEN st.ru + 1 ELSE st.ru,
                                  !.rs = IF st.rd >= st.ru THEN [st.rs EXCEPT ![st.ru] = 0] ELSE st.rs,
                                  !.rd = st.rd + 1,
                                  !.rm = IF b = 0 THEN st.rd + 1 ELSE st.rm]]
\* obviously_in_union (subtype.c:519), x no Union
RECURSIVE InUnion(_, _)
InUnion(u, x) == IF u.k = "U" THEN InUnion(u.a, x) \/ InUnion(u.b, x) ELSE u = x

\* ---- the walk and its loops, as actions (every value a state's, so TLC evaluates each once) ----
\* One walk of _TypeUniverse.isSubtype is a list of goals, the pair first: each step applies the rules, in their order,
\* to the first goal: one that holds leaves the list, a false one ends the walk false, a Union is replaced by the member
\* its side's next decision picks (pick_union_element, one decision a step: a member that is a Union again is decided
\* again, its do-while), and two tuples of one length by their fields' goals in order, under the same decisions (the
\* record rule, field by field, as the walk recurses). The walk ends true with the list empty. exists_subtype
\* (subtype.c:1817) and forall_exists_subtype (:1841) run the walk again: a false walk under the right side's next
\* decisions (next_union_state(e, 1)), false past its last; a true one under the left side's next
\* (next_union_state(e, 0)), the right's `used` reset as exists_subtype starts, true past its last; each walk starts
\* with both sides' depth and more reset.
Fuel == 4000
Fresh(d) == [d EXCEPT !.rd = 0, !.rm = 0, !.ld = 0, !.lm = 0]

\* the Broken rule: each Union decided where it is met, the left by both members, the right by either
RECURSIVE Old(_, _)
Old(s, t) ==
    IF s = t THEN TRUE
    ELSE IF s.k = "Bot" THEN TRUE
    ELSE IF t.k = "Any" THEN TRUE
    ELSE IF t.k = "Bot" THEN FALSE
    ELSE IF s.k = "U" THEN Old(s.a, t) /\ Old(s.b, t)
    ELSE IF t.k = "U" THEN Old(s, t.a) \/ Old(s, t.b)
    ELSE IF s.k = "Tup" /\ t.k = "Tup" THEN Len(s.f) = Len(t.f) /\ \A i \in 1..Len(s.f) : Old(s.f[i], t.f[i])
    ELSE IF s.k = "Tup" \/ t.k = "Tup" THEN FALSE
    ELSE DataTypeRule(s, t)

VARIABLES s, t, st, goals, n, ans, done
vars == <<s, t, st, goals, n, ans, done>>
Init == s \in Types /\ t \in Types /\ st = St0 /\ goals = <<<<s, t>>>> /\ n = 0 /\ ans = FALSE /\ done = FALSE

\* a walk's end: true or false, then the loops' next walk or their answer
WalkEnds(r) ==
    IF r
    THEN IF st.lm = 0 THEN ans' = TRUE /\ done' = TRUE /\ UNCHANGED <<st, goals>>
         ELSE ans' = FALSE /\ done' = FALSE /\ goals' = <<<<s, t>>>> /\
              st' = Fresh([st EXCEPT !.lu = st.lm, !.ls = [st.ls EXCEPT ![st.lm - 1] = 1], !.ru = 0])
    ELSE IF st.rm = 0 THEN ans' = FALSE /\ done' = TRUE /\ UNCHANGED <<st, goals>>
         ELSE ans' = FALSE /\ done' = FALSE /\ goals' = <<<<s, t>>>> /\
              st' = Fresh([st EXCEPT !.ru = st.rm, !.rs = [st.rs EXCEPT ![st.rm - 1] = 1]])
\* the first goal holds: the next, or the walk's true end
Holds == IF Len(goals) = 1 THEN WalkEnds(TRUE) ELSE goals' = Tail(goals) /\ UNCHANGED <<st, ans, done>>
Fails == WalkEnds(FALSE)
Step == ~done /\ ~Fieldwise /\ n' = n + 1 /\ UNCHANGED <<s, t>> /\
    LET x == Head(goals)[1]
        y == Head(goals)[2]
    IN IF x = y THEN Holds                                       \* reflexivity
       ELSE IF x.k = "Bot" THEN Holds                           \* left bottom
       ELSE IF y.k = "Any" THEN Holds                           \* right top
       ELSE IF y.k = "Bot" THEN Fails                           \* right bottom
       ELSE IF x.k = "U" THEN                                   \* a Union on the left, one decision
            LET d == DecL(st) IN
            st' = d.st /\ goals' = <<<<IF d.bit = 1 THEN x.b ELSE x.a, y>>>> \o Tail(goals) /\ UNCHANGED <<ans, done>>
       ELSE IF y.k = "U" THEN                                   \* a Union on the right
            IF InUnion(y, x) THEN Holds
            ELSE LET d == DecR(st) IN
                 st' = d.st /\ goals' = <<<<x, IF d.bit = 1 THEN y.b ELSE y.a>>>> \o Tail(goals) /\ UNCHANGED <<ans, done>>
       ELSE IF x.k = "Tup" /\ y.k = "Tup" THEN                  \* the record rule, its fields in order
            IF Len(x.f) # Len(y.f) THEN Fails
            ELSE IF Len(x.f) = 0 THEN Holds
            ELSE goals' = [i \in 1..Len(x.f) |-> <<x.f[i], y.f[i]>>] \o Tail(goals) /\ UNCHANGED <<st, ans, done>>
       ELSE IF x.k = "Tup" \/ y.k = "Tup" THEN Fails
       ELSE IF DataTypeRule(x, y) THEN Holds ELSE Fails
OldStep == ~done /\ Fieldwise /\ ans' = Old(s, t) /\ done' = TRUE /\ n' = n + 1 /\ UNCHANGED <<s, t, st, goals>>
Stop == done /\ UNCHANGED vars
Next == Step \/ OldStep \/ Stop
Spec == Init /\ [][Next]_vars /\ WF_vars(Step \/ OldStep)

TypeOK == s \in Types /\ t \in Types /\ n \in Nat /\ ans \in BOOLEAN /\ done \in BOOLEAN
Agrees == done => ans = JuliaSub(s, t)
Fueled == n <= Fuel
Ends   == <>done
=============================================================================
