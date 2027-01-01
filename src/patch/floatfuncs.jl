# Base's fma and muladd by overlay. Core wasm has no fused multiply-add: LLVM's WebAssembly backend
# lowers llvm.fma to the C library's fma and keeps muladd's fmul and fadd apart, rounding twice. The
# differential oracle, native Julia on an FMA host, computes fma in one rounding and fuses muladd
# (LLVM contracts its fmul and fadd there), and Julia's math kernels' last bits follow it. So both are
# Base's own software fma, fma_emulated (base/floatfuncs.jl, the emulation Base uses where the hardware
# has none), one rounding as natively, and have_fma answers true (src/intrinsics.jl). fma's overlay is
# consistent: natively it is correctly rounded either way. muladd's is not: native LLVM contracts its
# fmul and fadd per site, so native Julia rounds a muladd once or twice by where it stands (1.13 leaves
# pow_body's muladds unfused, where 1.12 fuses them: test/smoke_corpus.jl's bit_exact_math), and
# WasmTarget's inference never evaluates the call by Base's native method in its place.
# precedent(dart: the wasm target's @patch libraries, sdk/lib/_internal/wasm; gpucompiler: a device's
# overlays of Base in its method table).

@quarantine pin"julia/base/floatfuncs.jl:357 fma" "julia/base/floatfuncs.jl:357 fma takes the hardware's fma where have_fma holds, else fma_emulated; the wasm target has no fused multiply-add, so Base's emulation" Base.fma @consistent_overlay METHOD_TABLE (Base.fma(x::T, y::T, z::T)::T) where {T<:Base.IEEEFloat} =
    Base.fma_emulated(x, y, z)

@quarantine pin"julia/base/float.jl:500 muladd" "julia/base/float.jl:500 muladd is muladd_float, which Julia's compiler treats as consistent, its entry in julia/Compiler/src/tfuncs.jl:2472 _INCONSISTENT_INTRINSICS commented out under a TODO, which calls it not interprocedurally consistent until #31193 is revived, though native's answer is not one function of its arguments; whose native fold is julia/src/runtime_intrinsics.c:1517 muladd's a * b + c, and which native LLVM contracts per site on an FMA host, once or twice by where it stands; the wasm target has no fused multiply-add, so Base's emulated fma at every muladd, one rounding, an overlay native's answer is not at every site; Float16 delegates directly to fma_emulated(Float32...) so Base.fma_emulated(::Float16, ...) does not recurse back into muladd(::Float32, ...)" Base.muladd @overlay METHOD_TABLE (Base.muladd(x::T, y::T, z::T)::T) where {T<:Base.IEEEFloat} =
    x isa Float16 ? Float16(Base.fma_emulated(Float32(x), Float32(y), Float32(z))) : Base.fma_emulated(x, y, z)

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
