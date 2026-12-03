module WasmTargetPrintfExt

using Printf
using WasmTarget

# Printf extension for WasmTarget.EXT_METHOD_TABLE (Printf.@sprintf / Printf.format compile natively via
# WasmTarget's const-folded tuple getfield boxing and pure-Julia Ryu float formatting).

end # module WasmTargetPrintfExt
