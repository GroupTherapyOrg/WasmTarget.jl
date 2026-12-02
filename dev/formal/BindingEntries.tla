---------------------------- MODULE BindingEntries ----------------------------
(***************************************************************************)
(* A TLA+ model of the module binding table's Binding entries               *)
(* (src/julia/runtime/bindings.jl, jl_get_module_binding's port): beside    *)
(* the answers of ModuleBindingTable, a pair's Binding object, the image    *)
(* constant of Julia's binding (julia/src/module.c:1524                     *)
(* jl_get_module_binding), which the program reads further (its partitions, *)
(* julia/base/show.jl:1053 check_world_bounded; its globalref,              *)
(* jl_module_globalref). A constant made at link time cannot bring a class *)
(* the closed world did not number (classes are laid out before code       *)
(* generation), so a pair's Binding enters the table only where every class*)
(* of its object graph (the Binding, its GlobalRef, its partitions, each   *)
(* partition's restriction value) is numbered; any other pair's binding     *)
(* query ends at the fatal arm, located (the lead's ruling, 2026-11-26).    *)
(* ModuleBindingTable's Answered holds for the answers, which carry no      *)
(* graph; this model adds the narrowed claim for the Binding entries.       *)
(*                                                                          *)
(* ABSTRACTION. Pairs the program holds; for each, Julia's binding: "none" *)
(* or one of two bindings; each binding's graph a set of classes; the      *)
(* numbered classes a set; all of these any value (Init picks every one).  *)
(* The query is one held pair.                                              *)
(*                                                                          *)
(* Claims, once the query is answered:                                     *)
(*   SoundBinding      an answer that is not the fatal arm is native's      *)
(*   NoUnnumbered      an answered binding's graph is numbered             *)
(*   AnsweredNumbered  a pair whose binding's graph is numbered is answered *)
(*   Ends              the query is answered                                *)
(* Broken: MCBindingEntriesUnnumberedBroken.cfg (AdmitUnnumbered), every   *)
(* binding entered whatever its graph: NoUnnumbered fails.                 *)
(***************************************************************************)
EXTENDS FiniteSets

CONSTANTS AdmitUnnumbered

Pairs    == {"p1", "p2"}
Bindings == {"b1", "b2"}
Classes  == {"Binding", "GlobalRef", "Partition", "C1", "C2"}

\* the table's entry for a pair: its binding where admitted, else the fatal arm
Admitted(nat, graph, numbered, p) ==
    nat[p] # "none" /\ (AdmitUnnumbered \/ graph[nat[p]] \subseteq numbered)
Entry(nat, graph, numbered, p) ==
    IF nat[p] = "none" THEN "none"
    ELSE IF Admitted(nat, graph, numbered, p) THEN nat[p] ELSE "fatal"

VARIABLES native, graph, numbered, q, ans
vars == <<native, graph, numbered, q, ans>>

Init == /\ native \in [Pairs -> Bindings \cup {"none"}]
        /\ graph \in [Bindings -> SUBSET Classes]
        /\ numbered \in SUBSET Classes
        /\ q \in Pairs
        /\ ans = "pending"

Answer == /\ ans = "pending"
          /\ ans' = Entry(native, graph, numbered, q)
          /\ UNCHANGED <<native, graph, numbered, q>>
Stop == ans # "pending" /\ UNCHANGED vars
Next == Answer \/ Stop
Spec == Init /\ [][Next]_vars /\ WF_vars(Answer)

TypeOK == /\ native \in [Pairs -> Bindings \cup {"none"}] /\ graph \in [Bindings -> SUBSET Classes]
          /\ numbered \subseteq Classes /\ q \in Pairs /\ ans \in Bindings \cup {"none", "fatal", "pending"}

SoundBinding     == ans \notin {"pending", "fatal"} => ans = native[q]
NoUnnumbered     == ans \in Bindings => graph[ans] \subseteq numbered
AnsweredNumbered == (ans # "pending" /\ (native[q] = "none" \/ graph[native[q]] \subseteq numbered)) => ans # "fatal"
Ends             == <>(ans # "pending")
=============================================================================
