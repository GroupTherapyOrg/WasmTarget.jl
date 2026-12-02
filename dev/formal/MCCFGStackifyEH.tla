--------------------------- MODULE MCCFGStackifyEH ----------------------------
\* implements: src/llvm/cfg_stackify.jl place_try_table_marker
\* implements: src/llvm/cfg_stackify.jl add_unreachable_after_try_tables
\* implements: src/llvm/cfg_stackify.jl fix_catch_unwind_mismatches
\* implements: src/llvm/cfg_stackify.jl fix_call_unwind_mismatches
\* implements: src/llvm/cfg_stackify.jl split_end_loop_bb
\* implements: src/llvm/cfg_stackify.jl get_trampoline_block
\* implements: src/llvm/cfg_stackify.jl add_nested_try_table
\* implements: src/julia/machine.jl machine_function
(* The stackifier over ten of Julia's try/catch CFGs (CFGStackifyEH.tla's    *)
(* Shapes, code_typed on Julia 1.12), each under every layout sortBlocks can *)
(* produce: EH pads, try_table placement, the unreachables, the call unwind  *)
(* mismatches fixed by nested try_tables and their trampolines, and depths.  *)
(* Each Broken instance flips Bug to a realistic wrong variant and checks    *)
(* only the claim it breaks.                                                 *)
EXTENDS CFGStackifyEH
=============================================================================
