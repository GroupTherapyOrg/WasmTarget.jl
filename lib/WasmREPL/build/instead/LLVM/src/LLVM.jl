# In a page this takes the place of LLVM.jl, which needs LLVM's library. What the packages that run in a page take of it is a hint to LLVM's optimizer
# (GPUArrays), which a page does without, and the names of its parts (UnsafeAtomics, whose own stand-in does not use them).
module LLVM
module IR end
module Build end
module Interop
using Core: LLVMPtr
@inline assume(condition::Bool) = nothing
generate_llvmcall(args...) = error("a page has no LLVM")
end
end
