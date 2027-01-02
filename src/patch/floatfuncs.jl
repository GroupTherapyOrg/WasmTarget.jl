# Base's fma and muladd by overlay. Core wasm has no fused multiply-add, and LLVM's WebAssembly backend lowers llvm.fma to the C
# library's fma and keeps muladd's fmul and fadd apart. So does this: fma is Base's own software one, fma_emulated
# (base/floatfuncs.jl, the emulation Base uses where the hardware has none), and muladd a product and a sum, each rounded, as Base
# documents that it may be. fma's overlay is consistent: it answers what native Julia does
# (rounded once, but for Float16 before 1.14, which Base rounds through Float32). muladd's is not: native LLVM
# contracts its fmul and fadd per site on a processor that can, so WasmTarget's inference never evaluates the call by Base's native
# method in its place. With Config.exact_muladd, src/julia/exact/muladd.jl stands before it.
# precedent(dart: the wasm target's @patch libraries, sdk/lib/_internal/wasm; gpucompiler: a device's
# overlays of Base in its method table).

@quarantine pin"julia/base/floatfuncs.jl:357 fma" "julia/base/floatfuncs.jl:357 fma takes the hardware's fma where have_fma holds, else fma_emulated; the wasm target has no fused multiply-add, so Base's emulation" Base.fma @consistent_overlay METHOD_TABLE (Base.fma(x::T, y::T, z::T)::T) where {T<:Base.IEEEFloat} =
    Base.fma_emulated(x, y, z)

@quarantine pin"julia/base/float.jl:500 muladd" "julia/base/float.jl:500 muladd is muladd_float, which LLVM's WebAssembly backend lowers to a product and a sum; native's fold of it and its run may round otherwise, so it is an overlay, its answer not native's at every site" Base.muladd @overlay METHOD_TABLE (Base.muladd(x::T, y::T, z::T)::T) where {T<:Base.IEEEFloat} =
    Core.Intrinsics.add_float(Core.Intrinsics.mul_float(x, y), z)

# `@fastmath x^n` of a whole number n is LLVM's powi, which the wasm target has as its other machines do: compiler-rt's __powidf2
# (compiler-rt/lib/builtins/powidf2.c), squaring from the last bit up, whose products are also those LLVM writes out where n is known.
@quarantine pin"julia/base/fastmath.jl:305 pow_fast" "julia/base/fastmath.jl:305 pow_fast is a call of llvm.powi, which is compiler-rt's __powidf2 and __powisf2: their loop; a Float16's is taken as a Float32, as LLVM promotes it" Base.FastMath.pow_fast @overlay METHOD_TABLE function (Base.FastMath.pow_fast(x::T, y::Int32)::T) where {T<:Base.IEEEFloat}
    x isa Float16 && return Float16(Base.FastMath.pow_fast(Float32(x), y))
    local product, square, left = one(x), x, y
    while true
        left & Int32(1) == Int32(0) || (product *= square)
        left = left ÷ Int32(2)
        left == Int32(0) && break
        square *= square
    end
    return y < Int32(0) ? one(x) / product : product
end
