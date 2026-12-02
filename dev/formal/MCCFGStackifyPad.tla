---------------------------- MODULE MCCFGStackifyPad ---------------------------
\* implements: src/llvm/cfg_sort.jl sort_blocks
\* implements: src/llvm/sort_region.jl get_region_for
\* implements: src/llvm/cfg_stackify.jl place_markers
\* implements: src/llvm/cfg_stackify.jl place_block_marker
\* implements: src/llvm/cfg_stackify.jl place_loop_marker
\* implements: src/llvm/cfg_stackify.jl place_try_table_marker
\* implements: src/llvm/cfg_stackify.jl fix_call_unwind_mismatches
\* implements: src/llvm/cfg_stackify.jl rewrite_depth_immediates
(* Every CFG of N Julia blocks with one EH pad, a catch block no terminator *)
(* reaches, the blocks before it unwinding to it, throwing to the caller or *)
(* not throwing, sorted with the exception a region and stackified with its *)
(* try_table as LLVM does, the mismatches found checked against wasm's      *)
(* semantics. N=4, every such CFG; the Broken instances are                 *)
(* MCCFGStackifyPadWitness's, each on a witness CFG of five blocks.         *)
EXTENDS CFGStackify
=============================================================================
