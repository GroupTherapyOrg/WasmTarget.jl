# WasmGC passive data segments (`array.new_data`) for constant numeric arrays (src/constants.jl):
# verifies packed little-endian bytes, dramatic .wasm raw & gzip size reduction on a 32,768-element
# Float64 LUT, and bit-exact execution in Node across Float64, Float32, Int64, UInt64, Int32,
# UInt32, Int16, UInt16, Float16, Int8, UInt8, and Bool.

module ConstArrayDataSegmentTest

using Test
using WasmTarget

isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WTChild = Main.WTChild
const D = WasmTarget.Dart2Wasm

# 32,768-element Float64 transcendental LUT + IEEE-754 edge values (-0.0, Inf, -Inf, NaN, subnormal)
const F64_LUT = let v = Float64[sin(i * 0.001) + cos(i * 0.0003) for i in 1:32768]
    v[1] = -0.0
    v[2] = Inf
    v[3] = -Inf
    v[4] = NaN
    v[5] = floatmin(Float64) / 2.0 # subnormal
    v
end

# 32,768-element structured Float64 frequency grid LUT (tests gzip compressibility of passive data)
const F64_GRID_LUT = Float64[(i - 1) / 32768.0 for i in 1:32768]

const F32_LUT = let v = Float32[sin(Float32(i) * 0.01f0) for i in 1:12000]
    v[1] = -0.0f0
    v[2] = Inf32
    v[3] = -Inf32
    v[4] = NaN32
    v
end

const I64_LUT = let v = Int64[i * 1_000_003 - 6_000_000_000 for i in 1:12000]
    v[1] = typemin(Int64)
    v[2] = typemax(Int64)
    v[3] = Int64(-1)
    v
end

const U64_LUT = let v = UInt64[UInt64(i) * 0x0001_0001_0001_0001 for i in 1:12000]
    v[1] = typemax(UInt64)
    v
end

const I32_LUT = Int32[(i * 2654435761) % 4294967296 - 2147483648 for i in 1:12000]
const U32_LUT = UInt32[(i * 2654435761) % 4294967296 for i in 1:12000]
const I16_LUT = Int16[(i * 40503) % 65536 - 32768 for i in 1:12000]
const U16_LUT = UInt16[(i * 40503) % 65536 for i in 1:12000]
const F16_LUT = Float16[Float16((i % 200) - 100) / Float16(4) for i in 1:12000]
const I8_LUT  = Int8[((i * 73) % 256) - 128 for i in 1:12000]
const U8_LUT  = UInt8[(i * 73) % 256 for i in 1:12000]
const BOOL_LUT = Bool[(i * 17) % 3 == 0 for i in 1:12000]

f64_bits(i::Int64)::Int64 = reinterpret(Int64, F64_LUT[i])
f64_grid_bits(i::Int64)::Int64 = reinterpret(Int64, F64_GRID_LUT[i])
function f64_checksum(step::Int64)::Int64
    local acc = 0.0
    local i = Int64(6)
    while i <= Int64(32768)
        acc += F64_LUT[i]
        i += step
    end
    return reinterpret(Int64, acc)
end

f32_bits(i::Int64)::Int64 = Int64(reinterpret(UInt32, F32_LUT[i]))
i64_at(i::Int64)::Int64 = I64_LUT[i]
u64_at(i::Int64)::Int64 = reinterpret(Int64, U64_LUT[i])
i32_at(i::Int64)::Int64 = Int64(I32_LUT[i])
u32_at(i::Int64)::Int64 = Int64(U32_LUT[i])
i16_at(i::Int64)::Int64 = Int64(I16_LUT[i])
u16_at(i::Int64)::Int64 = Int64(U16_LUT[i])
f16_bits(i::Int64)::Int64 = Int64(reinterpret(UInt16, F16_LUT[i]))
i8_at(i::Int64)::Int64 = Int64(I8_LUT[i])
u8_at(i::Int64)::Int64 = Int64(U8_LUT[i])
bool_at(i::Int64)::Int64 = BOOL_LUT[i] ? Int64(1) : Int64(0)

function numeric_at(k::Int64, i::Int64)::Int64
    k == 1 && return f32_bits(i)
    k == 2 && return i64_at(i)
    k == 3 && return u64_at(i)
    k == 4 && return i32_at(i)
    k == 5 && return u32_at(i)
    k == 6 && return i16_at(i)
    k == 7 && return u16_at(i)
    k == 8 && return f16_bits(i)
    k == 9 && return i8_at(i)
    k == 10 && return u8_at(i)
    return bool_at(i)
end

function translated_standalone(f)
    local o = D.TranslatorOptions(; standalone = true)
    local cw = WasmTarget.check_subset(f, (Int64,), "const_array_data_segment", Base.get_world_counter())
    local t = D.Translator(WasmTarget.build_nir(cw, "const_array_data_segment"),
        D.build_module_output_data(D.DefaultModuleStrategy(D.WasmCompilerOptions_default_options())), o)
    D.translate(t, nothing)
    return t
end

function gzip_len(node::String, wasm::Vector{UInt8})::Int
    return mktempdir() do dir
        local p = joinpath(dir, "lut.wasm")
        write(p, wasm)
        parse(Int, readchomp(`$node -e "const fs=require('fs'),z=require('zlib'); console.log(z.gzipSync(fs.readFileSync(process.argv[1]), {level: 9}).length)" $p`))
    end
end

@testset "passive data segments (array.new_data) for 32,768-element Float64 LUT: bytes, size, and bit-exact execution" begin
    # 1. Verify exact passive data segment bytes (32768 * 8 = 262,144 bytes little-endian IEEE-754)
    local t = translated_standalone(f64_bits)
    local seg = only(values(t.constants[]._byte_segments))
    local expected_bytes = Vector{UInt8}(reinterpret(UInt8, htol.(reinterpret.(UInt64, F64_LUT))))
    @test length(expected_bytes) == 32768 * 8
    @test seg.content == expected_bytes

    # 2. Verify dramatic .wasm binary size reduction (raw ~268 KB vs ~587 KB before; gz ~247 KB vs ~317 KB on full-entropy floats, <50 KB on structured grid)
    local opt_wasm = WasmTarget.compile(f64_checksum, (Int64,))
    local raw_wasm = WasmTarget.compile(f64_checksum, (Int64,); optimize = false)
    @test length(opt_wasm) < 280_000
    @test length(raw_wasm) < 295_000

    local node = WTChild.node_binary()
    @test node !== nothing
    @test gzip_len(node, opt_wasm) < 260_000

    local opt_grid = WasmTarget.compile(f64_grid_bits, (Int64,))
    @test length(opt_grid) < 280_000
    @test gzip_len(node, opt_grid) < 60_000

    # 3. Verify bit-exact execution in Node on edge values (-0.0, Inf, -Inf, NaN, subnormal) and checksum
    local cases = WTChild.RunCase[]
    local opt_bits = WasmTarget.compile(f64_bits, (Int64,))
    local raw_bits = WasmTarget.compile(f64_bits, (Int64,); optimize = false)
    for idx in Int64[1, 2, 3, 4, 5, 6, 16384, 32768]
        push!(cases, WTChild.RunCase("f64_bits($idx)", raw_bits, (idx,), WTChild.native_answer(f64_bits, (idx,)); optimized = opt_bits))
    end
    for step in Int64[1, 7, 13]
        push!(cases, WTChild.RunCase("f64_checksum($step)", raw_wasm, (step,), WTChild.native_answer(f64_checksum, (step,)); optimized = opt_wasm))
    end
    local results = WTChild.run_cases(cases)
    foreach(r -> r.ok || println(r.label, ": ", r.why), results)
    @test length(results) == length(cases) && all(r -> r.ok, results)
end

@testset "passive data segments (array.new_data) across all numeric element types" begin
    # Verify each numeric type emits a passive data segment with exact little-endian packed bytes
    local checks = (
        (f32_bits, Vector{UInt8}(reinterpret(UInt8, htol.(reinterpret.(UInt32, F32_LUT))))),
        (i64_at,   Vector{UInt8}(reinterpret(UInt8, htol.(reinterpret.(UInt64, I64_LUT))))),
        (u64_at,   Vector{UInt8}(reinterpret(UInt8, htol.(U64_LUT)))),
        (i32_at,   Vector{UInt8}(reinterpret(UInt8, htol.(reinterpret.(UInt32, I32_LUT))))),
        (u32_at,   Vector{UInt8}(reinterpret(UInt8, htol.(U32_LUT)))),
        (i16_at,   Vector{UInt8}(reinterpret(UInt8, htol.(reinterpret.(UInt16, I16_LUT))))),
        (u16_at,   Vector{UInt8}(reinterpret(UInt8, htol.(U16_LUT)))),
        (f16_bits, Vector{UInt8}(reinterpret(UInt8, htol.(reinterpret.(UInt16, F16_LUT))))),
        (i8_at,    Vector{UInt8}(reinterpret(UInt8, I8_LUT))),
        (u8_at,    copy(U8_LUT)),
        (bool_at,  UInt8.(BOOL_LUT)),
    )
    for (fn, expected_bytes) in checks
        local t = translated_standalone(fn)
        local seg = only(values(t.constants[]._byte_segments))
        @test seg.content == expected_bytes
    end

    # Execute all 11 numeric types through one compiled module against native Julia in Node
    local opt = WasmTarget.compile(numeric_at, (Int64, Int64))
    local raw = WasmTarget.compile(numeric_at, (Int64, Int64); optimize = false)
    local cases = WTChild.RunCase[]
    for k in Int64(1):Int64(11)
        for idx in Int64[1, 2, 3, 4, 6000, 12000]
            local args = (k, idx)
            push!(cases, WTChild.RunCase("numeric_at($k, $idx)", raw, args, WTChild.native_answer(numeric_at, args); optimized = opt))
        end
    end
    local results = WTChild.run_cases(cases)
    foreach(r -> r.ok || println(r.label, ": ", r.why), results)
    @test length(results) == length(cases) && all(r -> r.ok, results)
end

end
