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

# Julia 1.14 writes the error of a product, two_mul, with the hardware's own fused multiply-add where have_fma answers true, and its software
# fma on two_mul's other branch, which splits each factor. So a module's software fma takes the split product by name, and its two_mul is one
# rounding of that fma, as natively
@static if VERSION >= v"1.14-"
@quarantine pin"julia/base/floatfuncs.jl:298 twomul" "the product and its error by split factors, the branch of two_mul for hardware with no fused multiply-add" Base.splitbits @inline function split_product(x::Float64, y::Float64)::Tuple{Float64,Float64}
    local xhi, xlo = Base.splitbits(x)
    local yhi, ylo = Base.splitbits(y)
    local xy = x * y
    local ylohi, ylolo = Base.splitbits(ylo)
    return xy, xlo * ylohi - (((xy - xhi * yhi) - xlo * yhi) - xhi * ylo) + ylolo * xlo
end

@quarantine pin"julia/base/floatfuncs.jl:307 fma_emulated" "Base's body, its product by split factors: two_mul's own would ask for a fused multiply-add, which wasm has not" Base.fma_emulated @consistent_overlay METHOD_TABLE function Base.fma_emulated(a::Float64, b::Float64, c::Float64)::Float64
    abhi, ablo = split_product(a, b)
    if !isfinite(abhi+c) || isless(abs(abhi), nextfloat(0x1p-969)) || isless(abs(a), 0x1p-969) || isless(abs(b), 0x1p-969)
        aandbfinite = isfinite(a) && isfinite(b)
        if !(isfinite(c) && aandbfinite)
            return aandbfinite ? c : abhi+c
        end
        (iszero(a) || iszero(b)) && return abhi+c
        bias = Base.Math._exponent_finite_nonzero(a) + Base.Math._exponent_finite_nonzero(b)
        c_denorm = ldexp(c, -bias)
        if isfinite(c_denorm)
            issubnormal(a) && (a *= 0x1p52)
            issubnormal(b) && (b *= 0x1p52)
            a = reinterpret(Float64, (reinterpret(UInt64, a) & ~Base.exponent_mask(Float64)) | Base.exponent_one(Float64))
            b = reinterpret(Float64, (reinterpret(UInt64, b) & ~Base.exponent_mask(Float64)) | Base.exponent_one(Float64))
            c = ldexp(c_denorm, bias) == c ? c_denorm : copysign(floatmin(Float64), c)
            abhi, ablo = split_product(a, b)
            r = abhi+c
            s = Base.fma_correction(abhi, ablo, c, r)
            sumhi = r+s
            if !iszero(sumhi) && (bits_lost = -bias-Base.Math._exponent_finite_nonzero(sumhi)-1022) > 0
                sumlo = r-sumhi+s
                sumhiInt = reinterpret(UInt64, sumhi)
                if (bits_lost != 1) ⊻ (sumhiInt&1 == 1)
                    sumhi = nextfloat(sumhi, cmp(sumlo, 0))
                end
            end
            return ldexp(sumhi, bias)
        end
        isinf(abhi) && signbit(c) == signbit(a*b) && return abhi
    end
    r = abhi+c
    s = Base.fma_correction(abhi, ablo, c, r)
    return r+s
end

@quarantine pin"julia/base/floatfuncs.jl:298 twomul" "the hardware's fused multiply-add is the software one" Base.two_mul @consistent_overlay METHOD_TABLE @inline function Base.two_mul(x::Float64, y::Float64)::Tuple{Float64,Float64}
    local xy = x * y
    return xy, Base.fma_emulated(x, y, -xy)
end
end
