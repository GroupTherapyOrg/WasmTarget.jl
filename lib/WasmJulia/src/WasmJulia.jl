"""
Julia itself in a web page: its parser, its lowering and its compiler, compiled to WebAssembly by WasmTarget, so that a page can run
Julia source text it has never seen.

An early package of its own, which needs Julia 1.14. WasmTarget, which compiles a program ahead of time, does not need it and works on
older versions of Julia.
"""
module WasmJulia

include("kernel.jl")

end # module WasmJulia
