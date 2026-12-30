module WasmTargetFindFirstFunctionsExt

using Base.Experimental: @overlay
using FindFirstFunctions
using WasmTarget: EXT_METHOD_TABLE

# FindFirstFunctions, which finds an ODE solution's step, scans eight numbers at a time by code written for a desktop processor
# (`llvmcall`). These are its own definitions for the processors that have none (simd_ir.jl, `_scalar_first`)
@overlay EXT_METHOD_TABLE FindFirstFunctions._findfirstequal(x::Int64, p::Ptr{Int64}, n::Int64) = FindFirstFunctions._scalar_first(==, x, p, n)
for T in (Int64, Float64), (f, compare) in ((:_simd_first_gt, >), (:_simd_first_ge, >=), (:_simd_first_lt, <), (:_simd_first_le, <=))
    @eval @overlay EXT_METHOD_TABLE FindFirstFunctions.$f(x::$T, p::Ptr{$T}, n::Int64) = FindFirstFunctions._scalar_first($compare, x, p, n)
end

end # module WasmTargetFindFirstFunctionsExt
