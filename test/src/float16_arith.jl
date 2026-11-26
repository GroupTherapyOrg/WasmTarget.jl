# A Float16's add_float, sub_float, mul_float and div_float as LLVM's soft-promoted half lowers them on wasm
# (src/intrinsics.jl Val(:half), SoftPromoteHalfRes_BinOp): each operand extended by compiler-rt's __extendhfsf2
# (src/julia/runtime/rtutils.jl extendhfsf2), f32's operation, the result truncated by float_to_half. The port
# against the pinned C, natively; and compiled modules against native Julia, every half against a set of operands,
# each finite or infinite result by its bits and a NaN result as a NaN alone (llvm/docs/LangRef.md leaves the NaN
# an operation on a NaN answers open, so Julia's source fixes only that it is one), and Base's isfinite, isinf and
# isinteger, which compute x - x and x - trunc(x), over every half.
module Float16ArithTest
using Test, WasmTarget
const W = WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))

module Cases
mix(h::UInt64, x::Unsigned) = (h ⊻ UInt64(x)) * 0x00000100000001b3
const H0 = 0xcbf29ce484222325
half(u::Integer) = reinterpret(Float16, u % UInt16)
# a result's bits, any NaN as one value: which NaN an operation answers is no fact of Julia's
fixed(x::Float16) = isnan(x) ? 0x7e00 : reinterpret(UInt16, x)
# zeros, subnormals, the smallest normal, one and its neighbours, ties, the largest, infinities, NaNs
const SAMPLE = (0x0000, 0x8000, 0x0001, 0x8001, 0x03ff, 0x0400, 0x3c00, 0x3c01, 0x3bff, 0xbc00, 0x3800, 0x3e00, 0x4000,
                0x4200, 0x5640, 0x7bff, 0xfbff, 0x7c00, 0xfc00, 0x7e00, 0xfe00, 0x7c01, 0x7d55, 0xfc01, 0x3555, 0x1400)
# every half in the k-th 8192 against each sample: + - * /, both operand orders for - and /
function arith(k::Int64)
    h = H0
    for u in (k * 8192):(k * 8192 + 8191), v in SAMPLE
        local x, y = half(u), half(v)
        h = mix(h, fixed(x + y)); h = mix(h, fixed(x - y)); h = mix(h, fixed(y - x))
        h = mix(h, fixed(x * y)); h = mix(h, fixed(x / y)); h = mix(h, fixed(y / x))
    end
    return reinterpret(Int64, h)
end
# Base's predicates through x - x and x - trunc(x), and a sum and product chain, every half in the k-th 8192
function predicates(k::Int64)
    h = H0
    local s = Float16(0)
    for u in (k * 8192):(k * 8192 + 8191)
        local x = half(u)
        h = mix(h, UInt8(isfinite(x) + 2 * isinf(x) + 4 * isinteger(x)))
        isfinite(x) && abs(x) < Float16(16) && (s = s * Float16(0.5) + x)
    end
    return reinterpret(Int64, mix(h, fixed(s)))
end
end

@testset "extendhfsf2 is compiler-rt's __extendhfsf2: Julia's half_to_float but at a signalling NaN, kept signalling" begin
    local snan(u) = (u & 0x7c00) == 0x7c00 && (u & 0x03ff) != 0 && (u & 0x0200) == 0
    @test all(u -> reinterpret(UInt32, W.extendhfsf2(u)) ===
                   (reinterpret(UInt32, W.julia_half_to_float(u)) & (snan(u) ? ~0x00400000 : typemax(UInt32))), UInt16(0):typemax(UInt16))
end

@testset "a soft-promoted half's + - * / and Base's predicates over them answer as native Julia" begin
    local runs = Main.WTChild.RunCase[]
    for (name, f, ks) in (("arith", Cases.arith, 0:7), ("predicates", Cases.predicates, 0:7))
        local bytes = W.compile(f, (Int64,))
        append!(runs, [Main.WTChild.RunCase("$name($k)", bytes, (Int64(k),), Main.WTChild.native_answer(f, (Int64(k),))) for k in ks])
    end
    local results = Main.WTChild.run_cases(runs)
    foreach(r -> r.ok || println(r.label, ": ", r.why), results)
    @test length(results) == length(runs) && all(r -> r.ok, results)
end

end
