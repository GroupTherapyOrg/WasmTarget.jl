# The overlays of `EXACT_METHOD_TABLE`, which stand before src/patch/'s when `Config.exact_muladd == true`: the answers of a processor with fused
# multiply-add, which the native Julia a program is compared with runs on. Core.Intrinsics.have_fma answers true there (src/intrinsics.jl).
# Native LLVM fuses a muladd by where it stands, so even these are not native's at every site (1.13 leaves pow_body's unfused, where 1.12
# fuses them).

@quarantine pin"julia/base/float.jl:500 muladd" "julia/base/float.jl:500 muladd is muladd_float, which Julia's compiler treats as consistent, its entry in julia/Compiler/src/tfuncs.jl:2472 _INCONSISTENT_INTRINSICS commented out under a TODO, which calls it not interprocedurally consistent until #31193 is revived, though native's answer is not one function of its arguments; whose native fold is julia/src/runtime_intrinsics.c:1517 muladd's a * b + c, and which native LLVM contracts per site on an FMA host, once or twice by where it stands; the wasm target has no fused multiply-add, so Base's emulated fma at every muladd, one rounding, an overlay native's answer is not at every site" Base.muladd @overlay EXACT_METHOD_TABLE (Base.muladd(x::T, y::T, z::T)::T) where {T<:Union{Float32,Float64}} =
    Base.fma_emulated(x, y, z)
# Base's emulated fma of Float16 rounds to Float32 first. In Float64 the product is exact, and so is the sum unless it is far past what a Float16
# holds, so this rounds once
@quarantine pin"julia/base/float.jl:500 muladd" "native Julia rounds a Float16's muladd once, where Base's emulated fma of one rounds to Float32 first" Base.muladd @overlay EXACT_METHOD_TABLE Base.muladd(x::Float16, y::Float16, z::Float16)::Float16 =
    Float16(Float64(x) * Float64(y) + Float64(z))
