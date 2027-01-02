# In a page this takes the place of GPUCompiler, which compiles kernels with LLVM. KernelAbstractions takes a few names of it, for the backends that
# use it. A page's backend, WasmGPU, does not, and has its own `Scratchpad` where KernelAbstractions' would call `alloca`.
module GPUCompiler
Base.Experimental.@MethodTable(SHARED_METHOD_TABLE)
alloca(args...) = error("a page has no LLVM")
for name in (:device_code_lowered, :device_code_typed, :device_code_warntype, :device_code_llvm, :device_code_native, :device_code)
    @eval macro $name(ex...)
        return :(error($(string("@", $(QuoteNode(name)), " shows what GPUCompiler compiled, and a page's kernels are compiled without it. `WasmGPU.shader` has their code"))))
    end
end
end
