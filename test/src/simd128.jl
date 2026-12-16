# Wasm SIMD128 (WasmV128 / f32x4 / f64x2 / v128) differential and WAT tests (Charter C3):
#   - Public API surface and LOWERED_PRIMITIVES (:simd arm) registration
#   - Native Julia vs Wasm SIMD128 bit-for-bit differential parity for f32x4, f64x2, v128 bitwise/select
#   - Vector{WasmV128} lowered directly to WasmGC (array (mut v128)) (allocation, get/set, 4-wide dot/gemv)
#   - Constant WasmV128 scalars (v128.const) and small/large constant Vector{WasmV128} (array.new_fixed & array.new_data)
#   - WAT disassembly verification that hardware SIMD128 instructions are emitted
module Simd128Test

using Test
using Base64
using WasmTarget

const W = WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WTChild = Main.WTChild

const SMALL_V128_CONST = W.WasmV128[
    W.wasm_f32x4(1.0f0, 2.0f0, 3.0f0, 4.0f0),
    W.wasm_f32x4(-0.5f0, 1.5f0, -2.5f0, 3.5f0),
    W.wasm_f32x4(0.25f0, 0.5f0, 0.75f0, 1.0f0),
]

const LARGE_V128_CONST = W.WasmV128[
    W.wasm_f32x4(Float32(i), Float32(i) * 0.5f0, Float32(-i), 1.0f0)
    for i in 1:10050
]

const SCALAR_V128_CONST = W.wasm_f32x4(1.25f0, -2.5f0, 3.75f0, -4.0f0)

# Exercise all f32x4 arithmetic, unary, lane, comparison, and v128 bitselect ops.
function test_f32x4_ops(a::Float32, b::Float32)::Float32
    local v1 = W.wasm_f32x4(a, b, a + 1.0f0, b - 2.0f0)
    local v2 = W.wasm_f32x4_splat(2.0f0)
    local v3 = W.wasm_f32x4_replace(v2, 1, 3.0f0)
    local sum_v = W.wasm_f32x4_add(v1, v3)
    local sub_v = W.wasm_f32x4_sub(sum_v, W.wasm_f32x4_splat(0.5f0))
    local mul_v = W.wasm_f32x4_mul(sub_v, v3)
    local div_v = W.wasm_f32x4_div(mul_v, W.wasm_f32x4_splat(4.0f0))
    local abs_v = W.wasm_f32x4_abs(W.wasm_f32x4_neg(div_v))
    local sq_v = W.wasm_f32x4_sqrt(W.wasm_f32x4_add(abs_v, W.wasm_f32x4_splat(1.0f0)))
    local cf_v = W.wasm_f32x4_add(W.wasm_f32x4_ceil(sq_v), W.wasm_f32x4_floor(sq_v))
    local mm_v = W.wasm_f32x4_min(W.wasm_f32x4_max(cf_v, W.wasm_f32x4_splat(2.0f0)), W.wasm_f32x4_splat(20.0f0))
    local zero = W.wasm_f32x4_splat(0.0f0)
    local m_gt = W.wasm_f32x4_gt(v1, zero)
    local m_le = W.wasm_f32x4_le(v1, W.wasm_f32x4_splat(10.0f0))
    local m_lt = W.wasm_f32x4_lt(v1, W.wasm_f32x4_splat(5.0f0))
    local m_ge = W.wasm_f32x4_ge(v1, W.wasm_f32x4_splat(-5.0f0))
    local m_eq = W.wasm_f32x4_eq(v1, v1)
    local m_ne = W.wasm_f32x4_ne(v1, zero)
    local m_comb = W.wasm_v128_and(W.wasm_v128_or(W.wasm_v128_and(m_gt, m_le), W.wasm_v128_xor(m_lt, m_ge)), W.wasm_v128_and(m_eq, W.wasm_v128_not(W.wasm_v128_not(m_ne))))
    local sel_v = W.wasm_v128_bitselect(mm_v, v1, m_comb)
    return W.wasm_f32x4_sum(sel_v) + W.wasm_f32x4_extract(sel_v, 2)
end

# Exercise all f64x2 ops.
function test_f64x2_ops(a::Float64, b::Float64)::Float64
    local v1 = W.wasm_f64x2(a, b)
    local v2 = W.wasm_f64x2_splat(1.5)
    local v3 = W.wasm_f64x2_replace(v2, 0, 2.5)
    local r = W.wasm_f64x2_div(W.wasm_f64x2_mul(W.wasm_f64x2_sub(W.wasm_f64x2_add(v1, v3), v2), v3), W.wasm_f64x2_splat(2.0))
    local p = W.wasm_f64x2_sqrt(W.wasm_f64x2_add(W.wasm_f64x2_abs(W.wasm_f64x2_neg(r)), W.wasm_f64x2_splat(1.0)))
    local c = W.wasm_f64x2_min(W.wasm_f64x2_max(p, W.wasm_f64x2_splat(1.0)), W.wasm_f64x2_splat(100.0))
    return W.wasm_f64x2_sum(c) + W.wasm_f64x2_extract(c, 1)
end

# Exercise Vector{WasmV128} allocation, indexing, and 4-wide SIMD dot product.
function test_v128_array_dot(n::Int32, scale::Float32)::Float32
    local m = Int(n)
    local a = Vector{W.WasmV128}(undef, m)
    local b = Vector{W.WasmV128}(undef, m)
    for i in 1:m
        local fi = Float32(i) * scale
        a[i] = W.wasm_f32x4(fi, fi + 0.25f0, fi + 0.5f0, fi + 0.75f0)
        b[i] = W.wasm_f32x4(0.5f0, -0.25f0, 1.0f0, -0.75f0)
    end
    local acc = W.wasm_f32x4_splat(0.0f0)
    for i in 1:m
        acc = W.wasm_f32x4_add(acc, W.wasm_f32x4_mul(a[i], b[i]))
    end
    return W.wasm_f32x4_sum(acc)
end

# Exercise scalar, small (array.new_fixed), and large (>10k, array.new_data) WasmV128 constants.
function test_v128_ptr_coexist(n::Int32)::Float32
    v = Vector{W.WasmV128}(undef, Int(n))
    for i in 1:Int(n)
        v[i] = W.wasm_f32x4_splat(Float32(i))
    end
    s = "wasm"
    b = GC.@preserve s unsafe_load(pointer(s), 1)
    return W.wasm_f32x4_extract(v[Int(n)], 0) + Float32(b)
end

function test_v128_constants(idx::Int32)::Float32
    local s = SCALAR_V128_CONST
    local sm = SMALL_V128_CONST[2]
    local lg = LARGE_V128_CONST[Int(idx)]
    local acc = W.wasm_f32x4_add(W.wasm_f32x4_mul(s, sm), lg)
    return W.wasm_f32x4_sum(acc)
end

function run_node_batch(bytes::Vector{UInt8}, js_exprs::Vector{String})::Vector{String}
    local body = join(["console.log(String($ex));" for ex in js_exprs], "\n")
    local node = WTChild.node_binary()
    local out = mktempdir() do dir
        local wasm_path = joinpath(dir, "mod.wasm")
        local js_path = joinpath(dir, "run.mjs")
        write(wasm_path, bytes)
        write(js_path, """
        import fs from "node:fs";
        const bytes = fs.readFileSync(process.argv[2]);
        const { instance } = await WebAssembly.instantiate(bytes, {});
        const e = instance.exports;
        $body
        """)
        strip(read(`$node $js_path $wasm_path`, String))
    end
    return String.(split(out, '\n'))
end

@testset "simd128.jl" begin
    @testset "Public API surface and LOWERED_PRIMITIVES registration" begin
        local simd_leaf_fns = (
            W.wasm_f32x4, W.wasm_f32x4_splat, W.wasm_f32x4_extract, W.wasm_f32x4_replace,
            W.wasm_f32x4_add, W.wasm_f32x4_sub, W.wasm_f32x4_mul, W.wasm_f32x4_div,
            W.wasm_f32x4_min, W.wasm_f32x4_max, W.wasm_f32x4_abs, W.wasm_f32x4_neg,
            W.wasm_f32x4_sqrt, W.wasm_f32x4_ceil, W.wasm_f32x4_floor,
            W.wasm_f32x4_eq, W.wasm_f32x4_ne, W.wasm_f32x4_lt, W.wasm_f32x4_gt, W.wasm_f32x4_le, W.wasm_f32x4_ge,
            W.wasm_f64x2, W.wasm_f64x2_splat, W.wasm_f64x2_extract, W.wasm_f64x2_replace,
            W.wasm_f64x2_add, W.wasm_f64x2_sub, W.wasm_f64x2_mul, W.wasm_f64x2_div,
            W.wasm_f64x2_min, W.wasm_f64x2_max, W.wasm_f64x2_abs, W.wasm_f64x2_neg, W.wasm_f64x2_sqrt,
            W.wasm_v128_and, W.wasm_v128_or, W.wasm_v128_xor, W.wasm_v128_not, W.wasm_v128_bitselect,
        )
        @test Base.ispublic(WasmTarget, :WasmV128)
        @test Base.ispublic(WasmTarget, :wasm_f32x4_sum)
        @test Base.ispublic(WasmTarget, :wasm_f64x2_sum)
        @test Base.ispublic(WasmTarget, :lower_reactant)
        @test Base.ispublic(WasmTarget, :compile_reactant)
        for fn in simd_leaf_fns
            @test Base.ispublic(WasmTarget, nameof(fn))
            @test !Base.isexported(WasmTarget, nameof(fn))
            local p = W.lowered_primitive(only(methods(fn)))
            @test p !== nothing && p.arm === :simd
        end
        @test W.lowered_primitive(only(methods(W.wasm_f32x4_sum))) === nothing
        @test W.lowered_primitive(only(methods(W.wasm_f64x2_sum))) === nothing
    end

    @testset "Differential parity: f32x4, f64x2, v128, Vector{WasmV128}, constants" begin
        local entries = [
            Entry(test_f32x4_ops, (Float32, Float32); name = "f32x4_ops"),
            Entry(test_f64x2_ops, (Float64, Float64); name = "f64x2_ops"),
            Entry(test_v128_array_dot, (Int32, Float32); name = "v128_dot"),
            Entry(test_v128_constants, (Int32,); name = "v128_consts"),
        ]
        local f32_cases = ((1.5f0, -3.25f0), (-2.0f0, 7.5f0), (0.0f0, 0.0f0))
        local f64_cases = ((2.25, -4.5), (-10.0, 3.141592653589793))
        local dot_cases = ((Int32(16), 0.125f0), (Int32(64), -0.5f0))
        local const_cases = (Int32(1), Int32(5000), Int32(10050))
        local js_exprs = String[
            ["e.f32x4_ops($a, $b)" for (a, b) in f32_cases]...,
            ["e.f64x2_ops($a, $b)" for (a, b) in f64_cases]...,
            ["e.v128_dot($n, $s)" for (n, s) in dot_cases]...,
            ["e.v128_consts($idx)" for idx in const_cases]...,
        ]
        for opt in (false, true)
            local cfg = Config(; optimize = opt, opt_level = :O3, exception_mode = :none)
            local bytes = W.compile(entries; config = cfg)
            @test !isempty(bytes)
            local lines = run_node_batch(bytes, js_exprs)
            local k = 1
            for (a, b) in f32_cases
                @test parse(Float32, lines[k]) === test_f32x4_ops(a, b)
                k += 1
            end
            for (a, b) in f64_cases
                @test parse(Float64, lines[k]) === test_f64x2_ops(a, b)
                k += 1
            end
            for (n, s) in dot_cases
                @test parse(Float32, lines[k]) === test_v128_array_dot(n, s)
                k += 1
            end
            for idx in const_cases
                @test parse(Float32, lines[k]) === test_v128_constants(idx)
                k += 1
            end
        end
    end

    @testset "WAT disassembly emits native Wasm SIMD128 instructions" begin
        local entries = [
            Entry(test_f32x4_ops, (Float32, Float32); name = "f32x4_ops"),
            Entry(test_f64x2_ops, (Float64, Float64); name = "f64x2_ops"),
            Entry(test_v128_array_dot, (Int32, Float32); name = "v128_dot"),
            Entry(test_v128_constants, (Int32,); name = "v128_consts"),
        ]
        local bytes = W.compile(entries; config = Config(; optimize = true, opt_level = :O3, exception_mode = :none))
        local binaryen = Base.require(W._BINARYEN_JLL)
        local wasm_opt = Base.invokelatest(getfield(binaryen, :wasmopt))::Cmd
        local wat = mktempdir() do dir
            local wasm_path = joinpath(dir, "mod.wasm")
            write(wasm_path, bytes)
            # Pin BINARYEN_CORES=1 to avoid the Windows MinGW libbinaryen.dll
            # DLL_PROCESS_DETACH ThreadPool deadlock (see src/julia/wasm_opt.jl).
            local cmd = addenv(`$wasm_opt -all --print $wasm_path`, "BINARYEN_CORES" => "1")
            read(pipeline(cmd; stdin = devnull), String)
        end
        @test occursin("(array (mut v128))", wat)
        @test occursin("f32x4.add", wat)
        @test occursin("f32x4.mul", wat)
        @test occursin("f32x4.sqrt", wat)
        @test occursin("v128.bitselect", wat)
        @test occursin("f64x2.add", wat)
        @test occursin("f64x2.mul", wat)
        @test occursin("v128.const", wat)
        @test occursin("array.new_data", wat)
    end

    @testset "Vector{WasmV128} coexists with byte pointer loads in one module" begin
        local entries = [Entry(test_v128_ptr_coexist, (Int32,); name = "v128_ptr_coexist")]
        local bytes = W.compile(entries; config = Config(; optimize = true, opt_level = :O3, exception_mode = :none))
        @test !isempty(bytes)
        local lines = run_node_batch(bytes, String["e.v128_ptr_coexist(4)"])
        @test parse(Float32, lines[1]) === test_v128_ptr_coexist(Int32(4))
    end
end

end # module Simd128Test
