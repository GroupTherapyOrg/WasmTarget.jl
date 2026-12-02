--------------------- MODULE MCObjectIdentityStrings --------------------------
\* implements: src/julia/runtime/hashing.jl jl_genericmemory_owner_arm
(* ObjectIdentity's instance (MCObjectIdentity's universe and constants) with  *)
(* objectid of a String beside it (ObjectIdentityStrings.tla), under SpecS.    *)
(* Claims: TypeOKS, AgreesWithEgal, Unique, DataIdsExact, NoWrap,             *)
(* WriteSeenSameConstant, WriteUnseenDistinctConstants, ConstantDataAgrees,   *)
(* StringSlotDataOnly. Broken: MCObjectIdentityStringsSlotReadBroken.cfg      *)
(* (StringSlotDataOnly).                                                      *)
EXTENDS ObjectIdentityStrings
=============================================================================
