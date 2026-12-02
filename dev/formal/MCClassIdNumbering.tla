------------------------- MODULE MCClassIdNumbering ---------------------------
\* implements: src/class_info.jl ClassIdNumbering__number
\* implements: src/class_info.jl _get_transitive_implementors
\* implements: src/class_info.jl get_concrete_class_id_range
\* implements: src/class_info.jl normalize
(* The class ids and ranges (src/class_info.jl ClassIdNumbering._number,      *)
(* getConcreteClassIdRange, normalize) over every world of Any, Number, Int,  *)
(* Str, Tuple{Any}, Tuple{Int} and Tuple{Str} the class walk can make, in    *)
(* every order it can meet them. Claims: ConcreteDense, AbstractAfter,        *)
(* RangeIsa, Normalized. Broken: MCClassIdNumbering{SharedCounter,OffByOne,   *)
(* NoImplementors,NoAdjacentMerge}Broken.cfg, each its header's claim.        *)
EXTENDS ClassIdNumbering
=============================================================================
