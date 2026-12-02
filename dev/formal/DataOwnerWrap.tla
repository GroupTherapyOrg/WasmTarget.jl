---------------------------- MODULE DataOwnerWrap ----------------------------
(***************************************************************************)
(* Two facts about a Memory's data, each kept once (src/julia/classes.jl     *)
(* _memory_instance_fields; src/intrinsics.jl data_root, ptr_to_genericmemory,*)
(* the String data arm's :string; src/patch/genericmemory.jl dataids):        *)
(*  owner  Julia's data-owner field (julia.h:1326, genericmemory.c:48, :113,  *)
(*         :167): the memory itself, the String a byte Memory wraps          *)
(*         (jl_string_to_genericmemory), or NULL for a wrap of foreign data   *)
(*         (jl_ptr_to_genericmemory, own_buffer false). It decides            *)
(*         jl_genericmemory_to_string (julia.h:1354 jl_genericmemory_how):    *)
(*         the owner String is returned only where the owner is a String      *)
(*         (STRINGOWNED); every other memory's bytes are copied.              *)
(*  root   the object holding the data range, whose identity is the data's    *)
(*         (Julia's is its address): a managed pointer's base and             *)
(*         dataids(::Memory). The owner where it is not NULL, else (a wrap)   *)
(*         the root of the pointer's base, recorded in `data#root`.           *)
(*                                                                           *)
(* Objects are numbered as allocated; an array by the object that allocated  *)
(* it. Actions: a new Memory and a new String, each holding a fresh array; a  *)
(* byte Memory over a String's bytes; unsafe_wrap of a pointer to the first  *)
(* element of any live object's data; String(m) of a Memory.                 *)
(*                                                                           *)
(* Claims (MCDataOwnerWrap.cfg):                                             *)
(*   DataIdsExact     two Memories' dataids (their roots) agree exactly when  *)
(*                    their data is one array: mightalias as Julia's address  *)
(*   PointerBaseExact two live objects' roots (pointer bases) are one exactly *)
(*                    when their data is one array: ===, ==, < and - of       *)
(*                    pointers; a String never shares a Memory's array but    *)
(*                    the one it owns                                         *)
(*   RootIsRoot       a root is its own root: one level, never a chain        *)
(*   OwnerIsJulias    the owner field is the memory, a String, or NULL (0)    *)
(*                    for a wrap, as Julia's                                  *)
(* Broken variants: SelfOwnedWrap (MCDataOwnerWrapBroken.cfg), a wrap's root  *)
(* itself: the wrap and what it wraps share one array under two identities,   *)
(* DataIdsExact violated; ShareOnTake (MCDataOwnerWrapTakeBroken.cfg),        *)
(* String(m) sharing the array of a memory no String owns (the landed         *)
(* shortcut where n is the whole array): a String and a Memory over one array *)
(* under two roots, PointerBaseExact violated.                                *)
(***************************************************************************)
EXTENDS Naturals

CONSTANTS
    MaxObjs,        \* objects allocated, in all
    SelfOwnedWrap,  \* Broken: a wrap of a pointer is its own root
    ShareOnTake     \* Broken: String(m) shares the array of a memory no String owns

VARIABLES kind, data, owner, root, next
vars == <<kind, data, owner, root, next>>

Objs == 1..MaxObjs
Live == {o \in Objs : kind[o] # "none"}
Mems == {o \in Objs : kind[o] = "mem"}
Strs == {o \in Objs : kind[o] = "str"}

TypeOK ==
    /\ kind \in [Objs -> {"none", "mem", "str"}]
    /\ data \in [Objs -> 0..MaxObjs]
    /\ owner \in [Objs -> 0..MaxObjs]
    /\ root \in [Objs -> 0..MaxObjs]
    /\ next \in 1..(MaxObjs + 1)

Init ==
    /\ kind = [o \in Objs |-> "none"]
    /\ data = [o \in Objs |-> 0]
    /\ owner = [o \in Objs |-> 0]
    /\ root = [o \in Objs |-> 0]
    /\ next = 1

\* an object that allocates its own data and owns it: a Memory (memorynew) or a String (jl_alloc_string)
Fresh(k) ==
    /\ next <= MaxObjs
    /\ kind' = [kind EXCEPT ![next] = k]
    /\ data' = [data EXCEPT ![next] = next]
    /\ owner' = [owner EXCEPT ![next] = next]
    /\ root' = [root EXCEPT ![next] = next]
    /\ next' = next + 1

\* a byte Memory over a String's bytes, jl_string_to_genericmemory: its data owner and root the String
WrapString(s) ==
    /\ next <= MaxObjs
    /\ kind[s] = "str"
    /\ kind' = [kind EXCEPT ![next] = "mem"]
    /\ data' = [data EXCEPT ![next] = data[s]]
    /\ owner' = [owner EXCEPT ![next] = s]
    /\ root' = [root EXCEPT ![next] = s]
    /\ next' = next + 1

\* unsafe_wrap of a pointer to the first element of x's data: a new Memory over that data, its owner Julia's NULL,
\* its root the pointer's base, x's root (or, Broken, itself)
WrapPointer(x) ==
    /\ next <= MaxObjs
    /\ x \in Live
    /\ kind' = [kind EXCEPT ![next] = "mem"]
    /\ data' = [data EXCEPT ![next] = data[x]]
    /\ owner' = [owner EXCEPT ![next] = 0]
    /\ root' = [root EXCEPT ![next] = IF SelfOwnedWrap THEN next ELSE root[x]]
    /\ next' = next + 1

\* String(m), jl_genericmemory_to_string of all of m: the owner String where a String owns m (nothing new), else a
\* new String of a copy (or, Broken, over m's array)
TakeString(m) ==
    /\ kind[m] = "mem"
    /\ IF owner[m] \in Strs
       THEN UNCHANGED vars
       ELSE /\ next <= MaxObjs
            /\ kind' = [kind EXCEPT ![next] = "str"]
            /\ data' = [data EXCEPT ![next] = IF ShareOnTake THEN data[m] ELSE next]
            /\ owner' = [owner EXCEPT ![next] = next]
            /\ root' = [root EXCEPT ![next] = next]
            /\ next' = next + 1

Next ==
    \/ Fresh("mem")
    \/ Fresh("str")
    \/ \E s \in Objs : WrapString(s)
    \/ \E x \in Objs : WrapPointer(x)
    \/ \E m \in Objs : TakeString(m)

Spec == Init /\ [][Next]_vars

DataIdsExact == \A m1, m2 \in Mems : (root[m1] = root[m2]) <=> (data[m1] = data[m2])
PointerBaseExact == \A x, y \in Live : (root[x] = root[y]) <=> (data[x] = data[y])
RootIsRoot == \A o \in Live : root[o] \in Live /\ root[root[o]] = root[o]
OwnerIsJulias == \A o \in Live : owner[o] = o \/ owner[o] = 0 \/ (kind[o] = "mem" /\ owner[o] \in Strs)
==============================================================================
