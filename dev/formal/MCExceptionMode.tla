-------------------------- MODULE MCExceptionMode --------------------------
\* implements: src/julia/entry.jl Config
\* implements: src/compile.jl _run_opt_phase
\* implements: src/julia/nir.jl NirWorld
(* Model-checked instance of Config.exception_mode (:values, :control, :none)
   (dev/MARCH.md 2.4).
   Claims: TypeOK, ValuesExact, ControlNoPayload, TrapPreserved, NoneNoCatch,
   NoExcStackOutsideValues, NoEHInNone.
   Broken:
     - MCExceptionModeTrapsNeverHappenBroken.cfg (TrapPreserved)
     - MCExceptionModeControlTheExceptionBroken.cfg (ControlNoPayload)
     - MCExceptionModeNoneCatchBroken.cfg (NoneNoCatch) *)
EXTENDS ExceptionMode
=============================================================================
