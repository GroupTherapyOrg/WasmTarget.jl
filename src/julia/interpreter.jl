# The interpreter the closed world is inferred with, WasmTarget's internal submodule
# (src/julia/wasm_interpreter.jl). Each of the submodule's definitions WasmTarget takes is declared here,
# one binding each, so the registry covers it as any src/julia definition; check_package_declared
# finds the package's definitions exactly these when WasmTarget loads.
# precedent(gpucompiler: CUDA.jl takes its interpreter, method table and cache owner from
# GPUCompiler.jl, a package of their own).

@quarantine pin"julia/src/datatype.c:54 jl_new_method_table" "the overlay method table, a method table of its own that Base.Experimental.@MethodTable makes, as Julia's runtime makes one; Julia differs: WasmTarget's overlays (src/patch) are written into it with @consistent_overlay, and the table lives in the WasmInterpreter package so it is the one table every overlay names" WasmInterpreterPackage.METHOD_TABLE const METHOD_TABLE = WasmInterpreterPackage.METHOD_TABLE

@quarantine pin"julia/src/datatype.c:54 jl_new_method_table" "the layered trim overlay method table (src/julia/trim/), active when Config.trim_patches == true so zero Base methods are mutated (D58)" WasmInterpreterPackage.TRIM_METHOD_TABLE const TRIM_METHOD_TABLE = WasmInterpreterPackage.TRIM_METHOD_TABLE

@quarantine pin"julia/src/datatype.c:54 jl_new_method_table" "the layered extension and user @wasm_overlay method table (ext/ and user packages), keeping METHOD_TABLE strictly src/patch/ (D57)" WasmInterpreterPackage.EXT_METHOD_TABLE const EXT_METHOD_TABLE = WasmInterpreterPackage.EXT_METHOD_TABLE

@quarantine pin"julia/Compiler/src/types.jl:419 cache_owner" "the cache owner WasmTarget's inferred code is kept under, as the compiler keys each interpreter's cache by its cache_owner; Julia differs: the native interpreter's owner is nothing, and WasmTarget's is a type of its own so the native cache never holds an overlaid body" WasmInterpreterPackage.WasmCacheOwner const WasmCacheOwner = WasmInterpreterPackage.WasmCacheOwner

@quarantine pin"julia/Compiler/src/methodtable.jl:37 OverlayMethodTable" "the method table view inference reads, the overlay table over Base's at a world, as the compiler's OverlayMethodTable is; Julia differs: WasmTarget's view answers isoverlayed false, so a call folds natively through it" WasmInterpreterPackage.WasmMethodTable const WasmMethodTable = WasmInterpreterPackage.WasmMethodTable

@quarantine pin"julia/Compiler/src/types.jl:380 NativeInterpreter" "the AbstractInterpreter WasmTarget infers with, as Julia's NativeInterpreter is the one its compiler infers with; Julia differs: WasmTarget's reads the overlay method table under its own cache owner and keeps the methods it must not inline into" WasmInterpreterPackage.WasmInterpreter const WasmInterpreter = WasmInterpreterPackage.WasmInterpreter

@quarantine pin"julia/Compiler/src/typeinfer.jl:1534 typeinf_ext_toplevel" "the trim entry, inference of a closed world from a queue of roots, as Julia's typeinf_ext_toplevel infers one for juliac's trim; Julia differs: WasmTarget's runs the queue over its own interpreter and returns the code instances inferred" WasmInterpreterPackage.infer_closed_world const infer_closed_world = WasmInterpreterPackage.infer_closed_world
