---------------------------- MODULE ExceptionMode ----------------------------
(*
  Compile-time gating and runtime semantics of WasmTarget.jl's opt-in
  `Config.exception_mode` (`"values"`, `"control"`, `"none"`).

  Models every combination of:
    - `mode`: `"values"` (default), `"control"` (Wasm EH without task excstack),
      or `"none"` (throws lower to `unreachable` traps, no Wasm EH).
    - Program structure: whether a reachable `try`/`catch` handler exists
      (`hasCatch`), whether any catch reads the thrown payload (`readsPayload`),
      and whether the runtime input triggers the guarded throw (`badInput`) with
      payload `payload \in {"E1", "E2"}`.

  Safety claims:
    - `ValuesExact`: `"values"` agrees bit-for-bit with Julia semantics.
    - `ControlNoPayload`: `"control"` never fabricates a missing exception
      payload; every accepted program matches Julia semantics.
    - `NoneNoCatch`: `"none"` never silently turns a caught `try`/`catch`
      fallback into a trap; every accepted non-throwing run returns `"ok"` and
      every accepted uncaught-throw run traps.
    - `TrapPreserved`: `"none"` strips Binaryen `--traps-never-happen`, so a
      guarded throw on `badInput` ALWAYS traps instead of being miscompiled
      into the non-throwing branch.
    - `NoExcStackOutsideValues`: `"control"` and `"none"` never root task
      exception-stack runtime helpers.
    - `NoEHInNone`: `"none"` emits no Wasm EH instructions or flags.
*)

CONSTANTS
  KeepTrapsNeverHappen, \* fault flag: keep --traps-never-happen in :none
  AllowControlPayload,  \* fault flag: accept NirTheException in :control
  AllowNoneCatch        \* fault flag: accept try/catch handlers in :none

VARIABLES
  mode,
  hasCatch,
  readsPayload,
  badInput,
  payload,
  phase,        \* "compile" -> "done"
  accepted,
  usesEH,
  rootsExcStack,
  trapsNeverHappen,
  specOutcome,
  implOutcome

vars == <<mode, hasCatch, readsPayload, badInput, payload, phase,
          accepted, usesEH, rootsExcStack, trapsNeverHappen,
          specOutcome, implOutcome>>

Modes == {"values", "control", "none"}
Payloads == {"E1", "E2"}
Outcomes == {"pending", "rejected", "ok", "caught", "uncaught", "trap", "fabricated", "E1", "E2"}

TypeOK ==
  /\ mode \in Modes
  /\ hasCatch \in BOOLEAN
  /\ readsPayload \in BOOLEAN
  /\ badInput \in BOOLEAN
  /\ payload \in Payloads
  /\ phase \in {"compile", "done"}
  /\ accepted \in BOOLEAN
  /\ usesEH \in BOOLEAN
  /\ rootsExcStack \in BOOLEAN
  /\ trapsNeverHappen \in BOOLEAN
  /\ specOutcome \in Outcomes
  /\ implOutcome \in Outcomes

SpecResult(hc, rp, bad, pay) ==
  IF ~bad THEN "ok"
  ELSE IF hc THEN (IF rp THEN pay ELSE "caught")
  ELSE "uncaught"

Init ==
  /\ mode \in Modes
  /\ hasCatch \in BOOLEAN
  /\ readsPayload \in (IF hasCatch THEN BOOLEAN ELSE {FALSE})
  /\ badInput \in BOOLEAN
  /\ payload \in Payloads
  /\ phase = "compile"
  /\ accepted = FALSE
  /\ usesEH = FALSE
  /\ rootsExcStack = FALSE
  /\ trapsNeverHappen = FALSE
  /\ specOutcome = "pending"
  /\ implOutcome = "pending"

CompileAndRun ==
  /\ phase = "compile"
  /\ LET acc ==
           CASE mode = "values"  -> TRUE
             [] mode = "control" -> ~readsPayload \/ AllowControlPayload
             [] mode = "none"    -> ~hasCatch \/ AllowNoneCatch
         eh == mode /= "none"
         exc == (mode = "values") /\ hasCatch
         tnh == IF mode = "none" THEN KeepTrapsNeverHappen ELSE TRUE
         spec == SpecResult(hasCatch, readsPayload, badInput, payload)
         impl ==
           IF ~acc THEN "rejected"
           ELSE IF ~badInput THEN "ok"
           ELSE CASE mode = "none" ->
                       IF tnh THEN "ok" ELSE "trap"
                  [] mode = "control" ->
                       IF hasCatch THEN (IF readsPayload THEN "fabricated" ELSE "caught")
                       ELSE "uncaught"
                  [] mode = "values" ->
                       IF hasCatch THEN (IF readsPayload THEN payload ELSE "caught")
                       ELSE "uncaught"
     IN /\ phase' = "done"
        /\ accepted' = acc
        /\ usesEH' = eh
        /\ rootsExcStack' = exc
        /\ trapsNeverHappen' = tnh
        /\ specOutcome' = spec
        /\ implOutcome' = impl
  /\ UNCHANGED <<mode, hasCatch, readsPayload, badInput, payload>>

Done ==
  /\ phase = "done"
  /\ UNCHANGED vars

Next == CompileAndRun \/ Done
Spec == Init /\ [][Next]_vars

ValuesExact ==
  (phase = "done" /\ accepted /\ mode = "values") => (implOutcome = specOutcome)

ControlNoPayload ==
  (phase = "done" /\ accepted /\ mode = "control") => (implOutcome = specOutcome)

TrapPreserved ==
  (phase = "done" /\ accepted /\ mode = "none" /\ badInput) => (implOutcome = "trap")

NoneNoCatch ==
  (phase = "done" /\ accepted /\ mode = "none") =>
    \/ (specOutcome = "ok" /\ implOutcome = "ok")
    \/ (specOutcome = "uncaught" /\ implOutcome = "trap")

NoExcStackOutsideValues ==
  (phase = "done" /\ accepted /\ mode /= "values") => ~rootsExcStack

NoEHInNone ==
  (phase = "done" /\ accepted /\ mode = "none") => ~usesEH

=============================================================================
