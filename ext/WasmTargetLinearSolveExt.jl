module WasmTargetLinearSolveExt

using WasmTarget, LinearSolve

# Host C/BLAS dylibs (Apple Accelerate, Intel MKL, OpenBLAS) do not exist in WasmGC.
# Returning `false` from LinearSolve's availability gates lets Julia's optimizer
# dead-code-eliminate the direct `ccall` paths into those dylibs and select pure-Julia
# factorizations across macOS, Linux, and Windows hosts alike.
if isdefined(LinearSolve, :appleaccelerate_isavailable)
    WasmTarget.@wasm_overlay LinearSolve.appleaccelerate_isavailable()::Bool = false
end
if isdefined(LinearSolve, :__appleaccelerate_isavailable)
    WasmTarget.@wasm_overlay LinearSolve.__appleaccelerate_isavailable()::Bool = false
end
if isdefined(LinearSolve, :__mkl_isavailable)
    WasmTarget.@wasm_overlay LinearSolve.__mkl_isavailable()::Bool = false
end
if isdefined(LinearSolve, :__openblas_isavailable)
    WasmTarget.@wasm_overlay LinearSolve.__openblas_isavailable()::Bool = false
end

# Replace LLVM SIMD intrinsic `llvm.fmuladd.v*` in LinearSolve blocked LU micro-kernels
# with pure-Julia scalar `muladd` over each VecElement lane.
if isdefined(LinearSolve, :_blocked_lu_fma)
    WasmTarget.@wasm_overlay @inline function LinearSolve._blocked_lu_fma(
            a::NTuple{N, Core.VecElement{T}},
            b::NTuple{N, Core.VecElement{T}},
            c::NTuple{N, Core.VecElement{T}},
        )::NTuple{N, Core.VecElement{T}} where {N, T<:Union{Float32, Float64}}
        return ntuple(i -> Core.VecElement(muladd(a[i].value, b[i].value, c[i].value)), Val(N))
    end
end

end # module WasmTargetLinearSolveExt
