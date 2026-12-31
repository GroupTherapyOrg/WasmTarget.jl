module WasmTargetLoopVectorizationExt

using WasmTarget, LoopVectorization

# `@turbo` writes each loop twice, and `check_args` picks: vector code that reads arrays at their addresses, which a module's have none of, or the
# loop as it was written, with `@inbounds @fastmath`. A module runs the second, and the functions with a `v` before their name do too
WasmTarget.@wasm_overlay LoopVectorization.check_args(x) = false
WasmTarget.@wasm_overlay LoopVectorization.check_args(x::AbstractArray) = false
WasmTarget.@wasm_overlay LoopVectorization.check_args(x::AbstractRange) = false
WasmTarget.@wasm_overlay LoopVectorization.check_args(x::BitVector) = false
WasmTarget.@wasm_overlay LoopVectorization.check_args(x::BitArray) = false

end # module WasmTargetLoopVectorizationExt
