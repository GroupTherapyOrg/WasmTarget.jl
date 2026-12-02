# LLVM's expandSADDSUBO, ported (src/llvm/target_lowering.jl expand_saddsubo; dev/LEDGER.md D42):
# Julia's checked_sadd_int and checked_ssub_int (Base.add_with_overflow, Base.sub_with_overflow), the
# SADDO and SSUBO of llvm.sadd.with.overflow and llvm.ssub.with.overflow (julia/src/intrinsics.cpp:1563),
# as LegalizeDAG expands each on wasm, where no scalar SADDSAT or SSUBSAT is legal: the sum or difference
# and the xor of two signed compares. Each result and overflow flag, of an i64 and an i32, a register
# right operand and a literal one, against native; 8- and 16-bit operands are promoted to i32
# (PromoteIntRes_SADDSUBO, PromoteIntRes_XMULO) and tested against native.
module LLVMSaddsuboTest

using Test
using WasmTarget

include(joinpath(@__DIR__, "..", "codegen_helpers.jl"))

module CheckedAddSubCases
o(t::Tuple{Integer,Bool}) = Int64(t[1] % Int64) * 3 + Int64(t[2])
function addsubo(a::Int64, b::Int64)
    local a32, b32 = a % Int32, b % Int32
    return o(Base.add_with_overflow(a, b)) + 5 * o(Base.sub_with_overflow(a, b)) +
        7 * o(Base.add_with_overflow(a32, b32)) + 11 * o(Base.sub_with_overflow(a32, b32)) +
        13 * o(Base.add_with_overflow(a, Int64(1))) + 17 * o(Base.sub_with_overflow(a, Int64(1))) +
        19 * o(Base.add_with_overflow(a, Int64(-1))) + 23 * o(Base.sub_with_overflow(a, typemin(Int64))) +
        29 * o(Base.add_with_overflow(a32, typemax(Int32))) + 31 * o(Base.sub_with_overflow(a32, Int32(-7)))
end
function narrow_saddsubo_xmulo(a::Int64, b::Int64)
    local a8, b8 = a % Int8, b % Int8
    local u8, v8 = a % UInt8, b % UInt8
    local a16, b16 = a % Int16, b % Int16
    local u16, v16 = a % UInt16, b % UInt16
    return o(Core.Intrinsics.checked_sadd_int(a8, b8)) +
        3 * o(Core.Intrinsics.checked_ssub_int(a8, b8)) +
        5 * o(Core.Intrinsics.checked_smul_int(a8, b8)) +
        7 * o(Core.Intrinsics.checked_umul_int(u8, v8)) +
        11 * o(Core.Intrinsics.checked_sadd_int(a16, b16)) +
        13 * o(Core.Intrinsics.checked_ssub_int(a16, b16)) +
        17 * o(Core.Intrinsics.checked_smul_int(a16, b16)) +
        19 * o(Core.Intrinsics.checked_umul_int(u16, v16)) +
        23 * o(Core.Intrinsics.checked_sadd_int(a8, Int8(1))) +
        29 * o(Core.Intrinsics.checked_ssub_int(a8, Int8(-128))) +
        31 * o(Core.Intrinsics.checked_smul_int(a8, Int8(-1))) +
        37 * o(Core.Intrinsics.checked_umul_int(u8, UInt8(200))) +
        41 * o(Core.Intrinsics.checked_smul_int(a16, Int16(-1))) +
        43 * o(Core.Intrinsics.checked_umul_int(u16, UInt16(300))) +
        47 * o(Core.Intrinsics.checked_umul_int(a8, b8)) +
        53 * o(Core.Intrinsics.checked_smul_int(u8, v8))
end
end

@testset "TargetLowering.cpp: expandSADDSUBO, checked_sadd_int and checked_ssub_int, result and overflow, against native" begin
    local bytes = W.compile(CheckedAddSubCases.addsubo, (Int64, Int64); optimize = false)
    local edge = Int64[0, 1, -1, 2, -2, 1 << 31, -(1 << 31), (1 << 31) - 1, 1 << 32, typemax(Int64), typemin(Int64), typemax(Int64) - 1, typemin(Int64) + 1]
    queue_native!("addsubo", bytes, CheckedAddSubCases.addsubo, [(a, b) for a in edge for b in edge])
end

@testset "LegalizeIntegerTypes.cpp: PromoteIntRes_SADDSUBO and PromoteIntRes_XMULO on Int8/UInt8/Int16/UInt16 against native" begin
    local bytes = W.compile(CheckedAddSubCases.narrow_saddsubo_xmulo, (Int64, Int64); optimize = false)
    local edge = Int64[0, 1, -1, 2, -2, 16, 127, -128, 128, 255, 256, 32767, -32768, 65535]
    queue_native!("narrow_saddsubo_xmulo", bytes, CheckedAddSubCases.narrow_saddsubo_xmulo, [(a, b) for a in edge for b in edge])
end

@testset "the third oracle: every module queued above answers as native Julia" begin
    for r in WTChild.run_cases(NATIVE_RUNS)
        r.ok || println(r.label, ": ", r.why)
        @test r.ok
    end
end

end
