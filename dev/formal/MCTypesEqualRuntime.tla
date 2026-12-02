------------------------ MODULE MCTypesEqualRuntime -------------------------
\* implements: src/julia/runtime/jltypes.jl jl_types_equal
(* The runtime's jl_types_equal over fourteen type values a program can     *)
(* hold: Int64 (concrete, of the premise), Real and Any (no parameter, of   *)
(* the premise), DataType, AbstractVector{Int64} (of no premise),           *)
(* Tuple{Int64} and Tuple{Real} (tuples, of no premise), TypeofBottom and   *)
(* Type{Union{}} (distinct yet equal), Type{Int64}, Union{},                *)
(* Union{Int64,Tuple{Int64}}, and two UnionAlls of one body over distinct   *)
(* variables (Vector, and `Array{S,1} where S` made at run time), every     *)
(* pair; and every statement of operands of DataType, Type, Type{X} or both *)
(* for five X. Sub and Eq are Julia 1.12.7's `<:` and jl_types_equal over  *)
(* these values. Claims: PremiseSound, SubAgrees, Agrees, LoudOnlyUnionAll, *)
(* Covered, HandsOver. Broken: BottomPremise (PremiseSound); IdentityLast,  *)
(* OneWaySubtype, DefaultFalse (Agrees); SubtypeGap (LoudOnlyUnionAll);     *)
(* SplitWithoutPremise (Covered); RejectNoPremise (HandsOver); NoBottomRule *)
(* (SubAgrees).                                                              *)
EXTENDS TypesEqualRuntime, TLC
MCVals == {"Int", "Real", "Any", "DT", "AV", "TI", "TR", "TB", "TU", "TT", "Bot", "UN", "UA", "UA2"}
MCKind == [v \in MCVals |-> IF v = "Bot" THEN "Bot" ELSE IF v = "UN" THEN "Union"
                            ELSE IF v \in {"UA", "UA2"} THEN "UnionAll" ELSE "DT"]
MCFields == ("TI" :> <<"Int">>) @@ ("TR" :> <<"Real">>)
MCTypeParam == ("TU" :> "Bot") @@ ("TT" :> "Int")
MCMembers == "UN" :> <<"Int", "TI">>
MCTypeofVal == ("Bot" :> "TB") @@ ("Int" :> "DT")
MCClassBelow == {<<"Int", "Real">>, <<"Int", "Any">>, <<"Real", "Any">>, <<"DT", "Any">>, <<"AV", "Any">>, <<"TB", "Any">>}
\* Julia 1.12.7: every pair of distinct values with v1 <: v2, and with jl_types_equal(v1, v2)
MCSub == {<<"Int", "Real">>, <<"Int", "Any">>, <<"Int", "UN">>, <<"Real", "Any">>, <<"DT", "Any">>, <<"AV", "Any">>,
          <<"TI", "Any">>, <<"TI", "TR">>, <<"TI", "UN">>, <<"TR", "Any">>, <<"TB", "Any">>, <<"TB", "TU">>,
          <<"TU", "Any">>, <<"TU", "TB">>, <<"TT", "Any">>, <<"TT", "DT">>, <<"UN", "Any">>, <<"UA", "Any">>,
          <<"UA2", "Any">>, <<"UA", "UA2">>, <<"UA2", "UA">>} \cup
         {<<"Bot", v>> : v \in MCVals \ {"Bot"}}
MCEq == {<<"TB", "TU">>, <<"TU", "TB">>, <<"UA", "UA2">>, <<"UA2", "UA">>}
MCXs == {"Int", "AV", "TI", "TB", "TU"}
MCOp == {{DTM}, {TyM}} \cup {{TM(x)} : x \in MCXs} \cup {{TM(x), DTM} : x \in MCXs}
MCOps == MCOp \X MCOp
=============================================================================
