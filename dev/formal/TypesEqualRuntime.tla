-------------------------- MODULE TypesEqualRuntime --------------------------
(***************************************************************************)
(* A TLA+ model of Julia's type equality answered by the runtime's port     *)
(* where no compile-time key splits the operands (src/julia/runtime/        *)
(* jltypes.jl jl_types_equal, which the types_equal arm of src/intrinsics.jl *)
(* calls where src/julia/classes.jl types_equal_cache answers nothing),     *)
(* against Julia's own jl_types_equal (julia/src/subtype.c:2353). Beside    *)
(* TypesEqualSplit.tla, which models the compile-time cache's keys; this    *)
(* model checks what the cache hands over and what the port answers.        *)
(*                                                                          *)
(* JULIA. jl_types_equal: identity, egal, obviously_unequal (:436), then    *)
(* "an interleaved version of jl_subtype(a, b) && jl_subtype(b, a)"         *)
(* (:2364). Two distinct types can be equal: TypeofBottom and its supertype *)
(* Type{Union{}} (:438-441), and two UnionAlls of one body over distinct    *)
(* variables (egal, jl_types_egal). Julia's answers here (Sub, Eq) are      *)
(* measured: `<:` and jl_types_equal over the values below, Julia 1.12.7.   *)
(*                                                                          *)
(* WHAT THE REAL CODE DOES. The split (types_equal_cache): an operand of a  *)
(* member that is no Type{X} nor DataType (typed Type, Any) answers         *)
(* nothing; two operands each holding DataType answer nothing; a DataType   *)
(* member against Type{X} answers nothing unless X has the identity premise *)
(* (types_equal_identity_premise), else the cache (TypesEqualSplit.tla      *)
(* checks its keys under that premise). Its rejections (an operand typed    *)
(* Union{}, a Type{X} of no unique representation beside another member, a *)
(* type value of no constant) are not modelled: they reject, located, and   *)
(* hand nothing over. The port, its arms in order: two DataTypes, identity  *)
(* then the premise of either (0); else where either is Union{}, both       *)
(* Union{} (1), then a DataType of the premise (0); every other pair mutual *)
(* subtyping by the runtime's jl_subtype, a <: b then (where it holds)      *)
(* b <: a. jl_subtype: y Any, x Union{}, x === y answer true, else the walk *)
(* (src/runtime/common/type.jl _TypeUniverse_is_subtype) in its rules'      *)
(* order: reflexivity, nullability (Nothing <: t, which only Any of these   *)
(* values has), left bottom, right top, right bottom, a Union on the left   *)
(* by every member, on the right by obviously_in_union then some member,    *)
(* then two DataTypes: two tuples field by field, Type{X} below Type{Y}     *)
(* where X === Y and below a DataType where it is X's typeof, no other      *)
(* DataType below a Type{Y} but TypeofBottom, below Type{Union{}} alone     *)
(* (subtype.c:1562 excludes it: its supertype is Type{Union{}}), else the   *)
(* class table (Julia's supertype chain among the classes); any other pair *)
(* (a UnionAll) raises, loud: an ErrorException thrown with the current     *)
(* stack trace (Error__throw_with_current_stack_trace), never an answer;    *)
(* the port has no other unanswered pair, the fatal gap deleted. The        *)
(* program's type values' check (run_time_type_test!, registered by the     *)
(* types_equal arm) rejects a UnionAll constant at link time; a UnionAll    *)
(* made at run time (jl_type_unionall) reaches the raise.                   *)
(*                                                                          *)
(* ABSTRACTED. The union decisions' loops (forall_exists_subtype,           *)
(* exists_subtype) are their answer for a Union at a side's top, every      *)
(* member on the left, some on the right, in order: TypeSubtype.tla checks *)
(* the loops themselves. The class table is Julia's supertype chain among  *)
(* the class DataTypes (ClassBelow), as TypeSubtype.tla models it.          *)
(*                                                                          *)
(* THE CLAIMS. PremiseSound: a DataType of the premise is equal to itself   *)
(* alone. SubAgrees: where the walk answers, it answers Julia's <:.         *)
(* Agrees: where the port answers, it answers Julia's jl_types_equal, never *)
(* a false 0 or 1. LoudOnlyUnionAll: the port leaves only a pair holding a  *)
(* UnionAll unanswered, and that one raises the walk's ErrorException,      *)
(* never a default. Covered: the                                            *)
(* split keys a DataType member against Type{X} only where X has the        *)
(* premise, so (PremiseSound) where X is equal to itself alone,            *)
(* TypesEqualSplit.tla's premise, under which its Agrees holds.             *)
(* HandsOver: where no key splits the operands the statement goes           *)
(* to the port, never a rejection (the port's answers over every pair of   *)
(* values, so over every pair the operands hold, are Agrees').             *)
(*                                                                          *)
(* BROKEN. BottomPremise: the premise without its TypeofBottom and          *)
(* Type{Union{}} exclusion, so TypeofBottom (a concrete non-tuple DataType) *)
(* has it and TypeofBottom == Type{Union{}} answers 0 (PremiseSound).       *)
(* IdentityLast: the premise read before identity, Int64 == Int64 answered  *)
(* 0 (Agrees). OneWaySubtype: only a <: b tested, Tuple{Int64} ==           *)
(* Tuple{Real} answered 1 (Agrees). DefaultFalse: the walk's raise caught   *)
(* as false, two equal UnionAlls answered 0 (Agrees). SubtypeGap: the       *)
(* port before mutual subtyping (94661e28), every pair past the premise    *)
(* its fatal gap, jl_types_equal_gap, since deleted                         *)
(* (LoudOnlyUnionAll). SplitWithoutPremise: the split keys DataType against *)
(* Type{X} without the premise (Covered). RejectNoPremise: the split        *)
(* rejects a DataType member against an X of no premise, as before the port *)
(* (HandsOver). NoBottomRule: the walk without subtype.c:1562's exclusion   *)
(* of TypeofBottom, so TypeofBottom <: Type{Union{}} answers false and      *)
(* TypeofBottom == Type{Union{}} 0, as the walk stood before 90212ad0       *)
(* (SubAgrees).                                                             *)
(***************************************************************************)
EXTENDS Naturals, Sequences, FiniteSets

CONSTANTS
    Vals,        \* the type values a program can hold
    Kind,        \* [Vals -> {"DT", "Bot", "Union", "UnionAll"}]: the value's typeof (DataType, TypeofBottom, ...)
    Concrete,    \* the concrete DataTypes (isconcretetype)
    Bare,        \* the DataTypes of no parameter, their name's wrapper
    Fields,      \* [tuple type -> its field values]
    TypeParam,   \* [Type{X} -> X]
    Members,     \* [Union -> its members, in order]
    TypeofVal,   \* [the X of a Type{X} -> the DataType of X's value]
    ClassBelow,  \* the class table: pairs of class DataTypes, the first below the second (Julia's supertype chain)
    Nullable,    \* the values t with Nothing <: t
    Sub,         \* Julia's <:, pairs of distinct values (measured)
    Eq,          \* Julia's jl_types_equal, pairs of distinct values (measured)
    TB, TU,      \* TypeofBottom and Type{Union{}}
    Ops,         \* the statements: pairs of operand member sets
    BottomPremise, IdentityLast, OneWaySubtype, DefaultFalse, SubtypeGap, SplitWithoutPremise, RejectNoPremise,
    NoBottomRule

Loud == 2                \* the port's raise (the walk's), no answer: neither 0 nor 1
Yes == "yes"
No == "no"
Raise == "raise"         \* the walk's raise at a UnionAll
YN(b) == IF b THEN Yes ELSE No
DTM == [m |-> "DataType"] \* an operand member DataType
TyM == [m |-> "Type"]     \* an operand member that is no Type{X} nor DataType (an operand typed Type or Any)
TM(x) == [m |-> "TypeOf", x |-> x]  \* the member Type{x}

VARIABLES pair, ops
vars == <<pair, ops>>

JSub(a, b) == a = b \/ <<a, b>> \in Sub
JEq(a, b) == a = b \/ <<a, b>> \in Eq
Ans(a, b) == IF JEq(a, b) THEN 1 ELSE 0
\* jl_types_equal is mutual subtyping (subtype.c:2364): the measured tables agree
ASSUME \A a, b \in Vals : JEq(a, b) <=> (JSub(a, b) /\ JSub(b, a))

IsTuple(x) == x \in DOMAIN Fields
IsTypeType(x) == x \in DOMAIN TypeParam
\* types_equal_identity_premise (src/julia/classes.jl)
Prem(x) == Kind[x] = "DT" /\ (BottomPremise \/ x \notin {TB, TU}) /\
           ((x \in Concrete /\ ~IsTuple(x)) \/ x \in Bare)
Identity(x) == \A y \in Vals : JEq(x, y) => y = x

\* sequential and / or over a sequence of walk answers, the first raise or decisive answer ending it
RECURSIVE SeqAnd(_), SeqOr(_)
SeqAnd(s) == IF s = <<>> THEN Yes ELSE IF Head(s) = Raise THEN Raise ELSE IF Head(s) = No THEN No ELSE SeqAnd(Tail(s))
SeqOr(s)  == IF s = <<>> THEN No ELSE IF Head(s) = Raise THEN Raise ELSE IF Head(s) = Yes THEN Yes ELSE SeqOr(Tail(s))

\* _TypeUniverse_is_subtype (src/runtime/common/type.jl), its rules in order
RECURSIVE Walk(_, _)
Walk(s, t) ==
    IF s = t THEN Yes
    ELSE IF s \in Nullable /\ t \notin Nullable THEN No
    ELSE IF Kind[s] = "Bot" THEN Yes
    ELSE IF t = "Any" THEN Yes
    ELSE IF Kind[t] = "Bot" THEN No
    ELSE IF Kind[s] = "Union" THEN SeqAnd([i \in DOMAIN Members[s] |-> Walk(Members[s][i], t)])
    ELSE IF Kind[t] = "Union" THEN
        IF \E i \in DOMAIN Members[t] : Members[t][i] = s THEN Yes
        ELSE SeqOr([i \in DOMAIN Members[t] |-> Walk(s, Members[t][i])])
    ELSE IF Kind[s] = "DT" /\ Kind[t] = "DT" THEN
        IF IsTuple(s) /\ IsTuple(t) THEN
            IF Len(Fields[s]) # Len(Fields[t]) THEN No
            ELSE SeqAnd([i \in DOMAIN Fields[s] |-> Walk(Fields[s][i], Fields[t][i])])
        ELSE IF IsTypeType(s) THEN
            IF IsTypeType(t) THEN YN(TypeParam[s] = TypeParam[t]) ELSE YN(TypeofVal[TypeParam[s]] = t)
        \* no other DataType below a Type{Y} but TypeofBottom, below Type{Y} where Y is Union{} (subtype.c:1562)
        ELSE IF IsTypeType(t) THEN (IF s = TB /\ ~NoBottomRule THEN YN(Kind[TypeParam[t]] = "Bot") ELSE No)
        ELSE YN(<<s, t>> \in ClassBelow)
    ELSE Raise

\* jl_subtype (src/julia/runtime/jltypes.jl): its fast answers, then the walk
RtSub(x, y) == IF y = "Any" \/ Kind[x] = "Bot" \/ x = y THEN Yes ELSE Walk(x, y)

Fail == IF DefaultFalse THEN 0 ELSE Loud
Mutual(a, b) ==
    IF SubtypeGap THEN Loud
    ELSE LET ab == RtSub(a, b) IN
         IF ab = Raise THEN Fail ELSE IF ab = No THEN 0 ELSE IF OneWaySubtype THEN 1
         ELSE LET ba == RtSub(b, a) IN IF ba = Raise THEN Fail ELSE IF ba = Yes THEN 1 ELSE 0

\* jl_types_equal (src/julia/runtime/jltypes.jl), its arms in order
Port(a, b) ==
    IF Kind[a] = "DT" /\ Kind[b] = "DT" THEN
        IF IdentityLast THEN (IF Prem(a) \/ Prem(b) THEN 0 ELSE IF a = b THEN 1 ELSE Mutual(a, b))
        ELSE (IF a = b THEN 1 ELSE IF Prem(a) \/ Prem(b) THEN 0 ELSE Mutual(a, b))
    ELSE IF Kind[a] = "Bot" \/ Kind[b] = "Bot" THEN
        IF Kind[a] = Kind[b] THEN 1
        ELSE IF Kind[a] = "DT" /\ Prem(a) THEN 0
        ELSE IF Kind[b] = "DT" /\ Prem(b) THEN 0
        ELSE Mutual(a, b)
    ELSE Mutual(a, b)

\* types_equal_cache (src/julia/classes.jl): "cache", "nothing" or "reject"
Narrow(m1, m2) == IF m1 = DTM THEN m2.x ELSE m1.x
NoPremiseKey(o1, o2) == \E m1 \in o1, m2 \in o2 : (m1 = DTM \/ m2 = DTM) /\ ~(SplitWithoutPremise \/ Prem(Narrow(m1, m2)))
Split(o) ==
    IF TyM \in o[1] \/ TyM \in o[2] THEN "nothing"
    ELSE IF DTM \in o[1] /\ DTM \in o[2] THEN "nothing"
    ELSE IF NoPremiseKey(o[1], o[2]) THEN (IF RejectNoPremise THEN "reject" ELSE "nothing")
    ELSE "cache"
\* the values an operand member holds: Type{x} every value equal to x (Julia's isa of a Type{x})
HeldBy(m) == IF m = DTM THEN {v \in Vals : Kind[v] = "DT"} ELSE IF m = TyM THEN Vals ELSE {v \in Vals : JEq(m.x, v)}
Held(os) == UNION {HeldBy(m) : m \in os}
\* the X of each member Type{X} keyed against the other operand's member DataType
Keyed(os) == {m.x : m \in {m \in os : m # DTM /\ m # TyM}}
WideAgainst(o) == (IF DTM \in o[2] THEN Keyed(o[1]) ELSE {}) \cup (IF DTM \in o[1] THEN Keyed(o[2]) ELSE {})

TypeOK == pair \in Vals \X Vals /\ ops \in Ops

Init == pair \in Vals \X Vals /\ ops \in Ops
Next == UNCHANGED vars
Spec == Init /\ [][Next]_vars

PremiseSound == Prem(pair[1]) => Identity(pair[1])
SubAgrees == LET r == RtSub(pair[1], pair[2]) IN r # Raise => r = YN(JSub(pair[1], pair[2]))
Agrees == LET r == Port(pair[1], pair[2]) IN r # Loud => r = Ans(pair[1], pair[2])
LoudOnlyUnionAll == Port(pair[1], pair[2]) = Loud => (Kind[pair[1]] = "UnionAll" \/ Kind[pair[2]] = "UnionAll")
\* each keyed X has the premise, which PremiseSound makes TypesEqualSplit.tla's: every value equal to X is X itself
Covered == Split(ops) = "cache" => \A x \in WideAgainst(ops) : Prem(x)
\* where no key splits the operands the statement is the port's, which Agrees and LoudOnlyUnionAll check over every
\* pair of values, so over every pair the operands hold (Held)
HandsOver == Split(ops) # "reject" /\ (Split(ops) = "nothing" => Held(ops[1]) \X Held(ops[2]) \subseteq Vals \X Vals)
=============================================================================
