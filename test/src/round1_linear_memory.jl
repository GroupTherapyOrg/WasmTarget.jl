# General-purpose zero-copy WebAssembly linear memory staging tests (Charter C3):
#   - Public API surface, LoweredPrimitives registration, zero-overhead when unused
#   - Native Julia vs Wasm differential parity (f32, f64, i32, i64, u16, u8, byte_length,
#     page growth >64 KiB, memory.fill, bulk copy_f32/copy_i32/copy_u8)
#   - Negative/overflow bounds handling and explicit unreachable trap on failed memory.grow
#   - Native multi-threaded safety via ReentrantLock
#   - Direct Node/JS zero-copy read/write on instance.exports.memory.buffer
module Round1LinearMemoryTest

using Test
using Base64
using WasmTarget

const W = WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WTChild = Main.WTChild

# Parse top-level Wasm binary sections and report whether section `target_id` is present.
function has_wasm_section(bytes::Vector{UInt8}, target_id::UInt8)::Bool
    local pos = 9
    local n = length(bytes)
    while pos <= n
        local sec_id = bytes[pos]
        pos += 1
        local sz = 0
        local shift = 0
        while true
            local b = bytes[pos]
            pos += 1
            sz |= Int(b & 0x7f) << shift
            (b & 0x80) == 0 && break
            shift += 7
        end
        sec_id == target_id && return true
        pos += sz
    end
    return false
end

# Pure function not touching linear memory (must emit no Memory section and no "memory" export).
no_linear_mem(x::Int32)::Int32 = x * Int32(3) + Int32(1)

# f32 store/load roundtrip returning exact IEEE-754 UInt32 bit pattern.
function f32_roundtrip_bits(off::Int32, bits::UInt32)::UInt32
    local v = reinterpret(Float32, bits)
    W.linear_mem_store_f32!(off, v)
    return reinterpret(UInt32, W.linear_mem_load_f32(off))
end

# Verify multiple special f32 values stored side by side and read back.
function f32_specials_check(base::Int32)::UInt32
    W.linear_mem_store_f32!(base, 0.0f0)
    W.linear_mem_store_f32!(base + Int32(4), -0.0f0)
    W.linear_mem_store_f32!(base + Int32(8), Inf32)
    W.linear_mem_store_f32!(base + Int32(12), -Inf32)
    W.linear_mem_store_f32!(base + Int32(16), NaN32)
    W.linear_mem_store_f32!(base + Int32(20), reinterpret(Float32, 0x7fc12345))
    local b0 = reinterpret(UInt32, W.linear_mem_load_f32(base))
    local b1 = reinterpret(UInt32, W.linear_mem_load_f32(base + Int32(4)))
    local b2 = reinterpret(UInt32, W.linear_mem_load_f32(base + Int32(8)))
    local b3 = reinterpret(UInt32, W.linear_mem_load_f32(base + Int32(12)))
    local b4 = reinterpret(UInt32, W.linear_mem_load_f32(base + Int32(16)))
    local b5 = reinterpret(UInt32, W.linear_mem_load_f32(base + Int32(20)))
    local ok = UInt32(0)
    b0 === 0x00000000 && (ok |= UInt32(1))
    b1 === 0x80000000 && (ok |= UInt32(2))
    b2 === 0x7f800000 && (ok |= UInt32(4))
    b3 === 0xff800000 && (ok |= UInt32(8))
    isnan(reinterpret(Float32, b4)) && (ok |= UInt32(16))
    b5 === 0x7fc12345 && (ok |= UInt32(32))
    return ok
end

# f64 store/load roundtrip returning exact IEEE-754 UInt64 bit pattern.
function f64_roundtrip_bits(off::Int32, bits::UInt64)::UInt64
    local v = reinterpret(Float64, bits)
    W.linear_mem_store_f64!(off, v)
    return reinterpret(UInt64, W.linear_mem_load_f64(off))
end

# Verify multiple special f64 values stored side by side and read back.
function f64_specials_check(base::Int32)::UInt32
    W.linear_mem_store_f64!(base, 0.0)
    W.linear_mem_store_f64!(base + Int32(8), -0.0)
    W.linear_mem_store_f64!(base + Int32(16), Inf)
    W.linear_mem_store_f64!(base + Int32(24), -Inf)
    W.linear_mem_store_f64!(base + Int32(32), NaN)
    W.linear_mem_store_f64!(base + Int32(40), reinterpret(Float64, 0x7ff8000012345678))
    local b0 = reinterpret(UInt64, W.linear_mem_load_f64(base))
    local b1 = reinterpret(UInt64, W.linear_mem_load_f64(base + Int32(8)))
    local b2 = reinterpret(UInt64, W.linear_mem_load_f64(base + Int32(16)))
    local b3 = reinterpret(UInt64, W.linear_mem_load_f64(base + Int32(24)))
    local b4 = reinterpret(UInt64, W.linear_mem_load_f64(base + Int32(32)))
    local b5 = reinterpret(UInt64, W.linear_mem_load_f64(base + Int32(40)))
    local ok = UInt32(0)
    b0 === 0x0000000000000000 && (ok |= UInt32(1))
    b1 === 0x8000000000000000 && (ok |= UInt32(2))
    b2 === 0x7ff0000000000000 && (ok |= UInt32(4))
    b3 === 0xfff0000000000000 && (ok |= UInt32(8))
    isnan(reinterpret(Float64, b4)) && (ok |= UInt32(16))
    b5 === 0x7ff8000012345678 && (ok |= UInt32(32))
    return ok
end

# i32 store/load + little-endian byte order verification via load_u8.
function i32_and_endian_check(off::Int32, val::Int32)::Int64
    W.linear_mem_store_i32!(off, val)
    local got = W.linear_mem_load_i32(off)
    local b0 = Int64(W.linear_mem_load_u8(off))
    local b1 = Int64(W.linear_mem_load_u8(off + Int32(1)))
    local b2 = Int64(W.linear_mem_load_u8(off + Int32(2)))
    local b3 = Int64(W.linear_mem_load_u8(off + Int32(3)))
    local packed = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
    return (Int64(reinterpret(UInt32, got)) << 32) | packed
end

# i64 store/load + little-endian byte order verification via load_u8.
function i64_and_endian_check(off::Int32, val::Int64)::Int64
    W.linear_mem_store_i64!(off, val)
    local got = W.linear_mem_load_i64(off)
    local packed = UInt64(0)
    for k in Int32(0):Int32(7)
        packed |= UInt64(W.linear_mem_load_u8(off + k)) << (Int(k) * 8)
    end
    reinterpret(Int64, packed) === got || return Int64(-1)
    return got
end

# u16 store/load + zero-extension + little-endian byte order verification via load_u8.
function u16_and_endian_check(off::Int32, raw_val::Int32)::Int32
    local val = UInt16(raw_val)
    W.linear_mem_store_u16!(off, val)
    local got = W.linear_mem_load_u16(off)
    local b0 = UInt16(W.linear_mem_load_u8(off))
    local b1 = UInt16(W.linear_mem_load_u8(off + Int32(1)))
    local packed = b0 | (b1 << 8)
    got === packed || return Int32(-1)
    return Int32(got)
end

# u8 store/load verifying zero-extension (0x80..0xff stay positive 128..255).
function u8_roundtrip(off::Int32, v::UInt8)::Int32
    W.linear_mem_store_u8!(off, v)
    return Int32(W.linear_mem_load_u8(off))
end

# linear_mem_byte_length() and linear_mem_ensure! growth across pages + cross-page straddling.
function ensure_and_grow_test(req::Int32)::Int64
    local initial_len = W.linear_mem_byte_length()
    local cap1 = W.linear_mem_ensure!(req)
    local len_after = W.linear_mem_byte_length()
    cap1 === len_after || return Int64(-10)
    local cap2 = W.linear_mem_ensure!(Int32(1024))
    local z_after = Int32(0)
    if cap1 >= Int32(131072)
        # Newly grown pages must be zero-initialized, and cross-page stores/loads must work.
        z_after = W.linear_mem_load_i32(Int32(65536)) + Int32(W.linear_mem_load_u8(Int32(131071)))
        # Straddle page 0 -> page 1 boundary with f32, f64, i64, and u16.
        W.linear_mem_store_f32!(Int32(65534), -42.5f0)
        W.linear_mem_load_f32(Int32(65534)) === -42.5f0 || return Int64(-1)
        W.linear_mem_store_f64!(Int32(65532), -1234.56789)
        W.linear_mem_load_f64(Int32(65532)) === -1234.56789 || return Int64(-3)
        W.linear_mem_store_i64!(Int32(65532), -Int64(0x0123456789abcdef))
        W.linear_mem_load_i64(Int32(65532)) === -Int64(0x0123456789abcdef) || return Int64(-4)
        W.linear_mem_store_u16!(Int32(65535), UInt16(0xcafe))
        W.linear_mem_load_u16(Int32(65535)) === UInt16(0xcafe) || return Int64(-5)
        # Store near end of grown capacity.
        local tail_off = cap1 - Int32(4)
        W.linear_mem_store_i32!(tail_off, Int32(0x13572468))
        W.linear_mem_load_i32(tail_off) === Int32(0x13572468) || return Int64(-2)
    end
    return (Int64(cap1) << 32) | (Int64(cap2) & Int64(0xffffffff)) | (Int64(z_after) << 60) | Int64(initial_len == Int32(65536) ? 1 : 0)
end

# linear_mem_fill_u8! differential test (zero-len, partial, cross-page, boundary isolation).
function fill_u8_differential(off::Int32, val::UInt8, len::Int32)::UInt32
    local need = off + len + Int32(4)
    W.linear_mem_ensure!(need)
    if off > Int32(0)
        W.linear_mem_store_u8!(off - Int32(1), 0x11)
    end
    W.linear_mem_store_u8!(off + len, 0x22)
    W.linear_mem_fill_u8!(off, val, len)
    # Zero-length fill at exact end of linear memory must succeed as a no-op.
    local cap = W.linear_mem_byte_length()
    W.linear_mem_fill_u8!(cap, 0xff, Int32(0))
    if off > Int32(0)
        W.linear_mem_load_u8(off - Int32(1)) === 0x11 || return UInt32(0xdead0001)
    end
    W.linear_mem_load_u8(off + len) === 0x22 || return UInt32(0xdead0002)
    local sum = UInt32(0)
    for i in Int32(0):(len - Int32(1))
        local got = W.linear_mem_load_u8(off + i)
        got === val || return UInt32(0xdead1000) | UInt32(i)
        sum += UInt32(got)
    end
    return sum
end

# Direct wrapper for testing ensure! negative/overflow traps.
ensure_raw(req::Int32)::Int32 = W.linear_mem_ensure!(req)

# Direct wrapper for testing fill_u8! OOB traps.
function fill_raw(off::Int32, val::UInt8, len::Int32)::Int32
    W.linear_mem_fill_u8!(off, val, len)
    return Int32(1)
end

# Copy Vector{Float32} into linear memory via linear_mem_copy_f32! and read back checksum + samples.
function copy_f32_differential(n::Int32, dst_off::Int32)::UInt32
    local v = Vector{Float32}(undef, Int(n))
    for i in 1:Int(n)
        if i == 1
            v[i] = -0.0f0
        elseif i == 2
            v[i] = Inf32
        elseif i == 3
            v[i] = -Inf32
        elseif i == 4
            v[i] = reinterpret(Float32, 0x7fc0cafe)
        else
            v[i] = Float32(i) * 0.25f0 - 10.0f0
        end
    end
    local need = dst_off + n * Int32(4)
    W.linear_mem_ensure!(need)
    W.linear_mem_copy_f32!(dst_off, v, n)
    # Also test count <= 0 is a no-op.
    W.linear_mem_copy_f32!(dst_off, v, Int32(0))
    W.linear_mem_copy_f32!(dst_off, v, Int32(-5))
    local acc = UInt32(0)
    for i in Int32(0):(n - Int32(1))
        local got = W.linear_mem_load_f32(dst_off + i * Int32(4))
        local expected = v[Int(i) + 1]
        reinterpret(UInt32, got) === reinterpret(UInt32, expected) || return UInt32(0xdead0000) | UInt32(i)
        acc = xor(acc, reinterpret(UInt32, got))
    end
    return acc
end

# Copy Vector{Int32} into linear memory via linear_mem_copy_i32! and read back checksum.
function copy_i32_differential(n::Int32, dst_off::Int32)::UInt32
    local v = Vector{Int32}(undef, Int(n))
    for i in 1:Int(n)
        if i == 1
            v[i] = typemin(Int32)
        elseif i == 2
            v[i] = typemax(Int32)
        elseif i == 3
            v[i] = Int32(-1)
        else
            v[i] = Int32(i * 17 - 1000)
        end
    end
    local need = dst_off + n * Int32(4)
    W.linear_mem_ensure!(need)
    W.linear_mem_copy_i32!(dst_off, v, n)
    W.linear_mem_copy_i32!(dst_off, v, Int32(0))
    W.linear_mem_copy_i32!(dst_off, v, Int32(-3))
    local acc = UInt32(0)
    for i in Int32(0):(n - Int32(1))
        local got = W.linear_mem_load_i32(dst_off + i * Int32(4))
        local expected = v[Int(i) + 1]
        got === expected || return UInt32(0xdead0000) | UInt32(i)
        acc = xor(acc, reinterpret(UInt32, got))
    end
    return acc
end

# Copy Vector{UInt8} into linear memory via linear_mem_copy_u8! and read back checksum.
function copy_u8_differential(n::Int32, dst_off::Int32)::UInt32
    local v = Vector{UInt8}(undef, Int(n))
    for i in 1:Int(n)
        v[i] = UInt8((i * 37 + 13) & 0xff)
    end
    local need = dst_off + n
    W.linear_mem_ensure!(need)
    W.linear_mem_copy_u8!(dst_off, v, n)
    W.linear_mem_copy_u8!(dst_off, v, Int32(0))
    W.linear_mem_copy_u8!(dst_off, v, Int32(-2))
    local acc = UInt32(0)
    for i in Int32(0):(n - Int32(1))
        local got = W.linear_mem_load_u8(dst_off + i)
        local expected = v[Int(i) + 1]
        got === expected || return UInt32(0xdead0000) | UInt32(i)
        acc = xor(acc, UInt32(got) << ((Int(i) & 3) * 8))
    end
    return acc
end

# BoundsError parity when count > length(src).
function copy_f32_oob(count::Int32)::Int32
    local v = Float32[1.0f0, 2.0f0, 3.0f0]
    W.linear_mem_copy_f32!(Int32(0), v, count)
    return count
end

function copy_i32_oob(count::Int32)::Int32
    local v = Int32[10, 20, 30]
    W.linear_mem_copy_i32!(Int32(0), v, count)
    return count
end

function copy_u8_oob(count::Int32)::Int32
    local v = UInt8[0x01, 0x02, 0x03]
    W.linear_mem_copy_u8!(Int32(0), v, count)
    return count
end

# Exercise all new scalar/bulk primitives in one function for WAT instruction inspection.
function all_ops_smoke(off::Int32)::Float64
    local cap = W.linear_mem_ensure!(off + Int32(64))
    local len = W.linear_mem_byte_length()
    W.linear_mem_fill_u8!(off, 0x5a, Int32(32))
    W.linear_mem_store_f32!(off, 1.5f0)
    W.linear_mem_store_f64!(off + Int32(8), 2.25)
    W.linear_mem_store_i32!(off + Int32(16), cap - len + Int32(7))
    W.linear_mem_store_i64!(off + Int32(24), Int64(100))
    W.linear_mem_store_u16!(off + Int32(32), UInt16(0x1234))
    W.linear_mem_store_u8!(off + Int32(34), 0x7f)
    return Float64(W.linear_mem_load_f32(off)) +
           W.linear_mem_load_f64(off + Int32(8)) +
           Float64(W.linear_mem_load_i32(off + Int32(16))) +
           Float64(W.linear_mem_load_i64(off + Int32(24))) +
           Float64(W.linear_mem_load_u16(off + Int32(32))) +
           Float64(W.linear_mem_load_u8(off + Int32(34)))
end

# Multi-entry staging module for direct Node/JS zero-copy interop test.
function stage_for_js(dst_off::Int32, n::Int32)::Int32
    local v = Vector{Float32}(undef, Int(n))
    for i in 1:Int(n)
        if i == 1
            v[i] = -0.0f0
        elseif i == 2
            v[i] = Inf32
        elseif i == 3
            v[i] = -Inf32
        elseif i == 4
            v[i] = NaN32
        else
            v[i] = Float32(i) * 1.5f0 - 100.0f0
        end
    end
    local cap = W.linear_mem_ensure!(dst_off + n * Int32(4))
    W.linear_mem_fill_u8!(Int32(0), 0x00, Int32(64))
    W.linear_mem_store_i32!(Int32(0), n)
    W.linear_mem_store_i32!(Int32(4), dst_off)
    W.linear_mem_store_i32!(Int32(8), Int32(-987654321))
    W.linear_mem_store_u8!(Int32(12), 0xde)
    W.linear_mem_store_u8!(Int32(13), 0xad)
    W.linear_mem_store_u8!(Int32(14), 0xbe)
    W.linear_mem_store_u8!(Int32(15), 0xef)
    W.linear_mem_store_f64!(Int32(16), -3.141592653589793)
    W.linear_mem_store_i64!(Int32(24), -Int64(0x0123456789abcdef))
    W.linear_mem_store_u16!(Int32(32), UInt16(0xf00d))
    W.linear_mem_fill_u8!(Int32(40), 0xa5, Int32(8))
    W.linear_mem_copy_f32!(dst_off, v, n)
    return cap
end

function read_from_js(off::Int32)::Float64
    return Float64(W.linear_mem_load_f32(off)) * 2.0 +
           Float64(W.linear_mem_load_i32(off + Int32(4))) +
           Float64(W.linear_mem_load_u8(off + Int32(8))) +
           W.linear_mem_load_f64(off + Int32(16)) +
           Float64(W.linear_mem_load_i64(off + Int32(24))) +
           Float64(W.linear_mem_load_u16(off + Int32(32)))
end

@testset "round1_linear_memory.jl" begin
    @testset "Public API surface and LoweredPrimitives registration" begin
        local all_syms = (
            :linear_mem_byte_length, :linear_mem_ensure!,
            :linear_mem_store_f32!, :linear_mem_load_f32,
            :linear_mem_store_f64!, :linear_mem_load_f64,
            :linear_mem_store_i32!, :linear_mem_load_i32,
            :linear_mem_store_i64!, :linear_mem_load_i64,
            :linear_mem_store_u16!, :linear_mem_load_u16,
            :linear_mem_store_u8!, :linear_mem_load_u8,
            :linear_mem_fill_u8!,
            :linear_mem_copy_f32!, :linear_mem_copy_i32!, :linear_mem_copy_u8!,
        )
        for sym in all_syms
            @test Base.ispublic(WasmTarget, sym)
            # Follow WasmTarget's `public` convention: qualified WasmTarget.linear_mem_* without polluting `export`.
            @test !Base.isexported(WasmTarget, sym)
        end
        for fn in (W.linear_mem_byte_length, W.linear_mem_ensure!,
                   W.linear_mem_store_f32!, W.linear_mem_load_f32,
                   W.linear_mem_store_f64!, W.linear_mem_load_f64,
                   W.linear_mem_store_i32!, W.linear_mem_load_i32,
                   W.linear_mem_store_i64!, W.linear_mem_load_i64,
                   W.linear_mem_store_u16!, W.linear_mem_load_u16,
                   W.linear_mem_store_u8!, W.linear_mem_load_u8,
                   W.linear_mem_fill_u8!)
            local p = W.lowered_primitive(only(methods(fn)))
            @test p !== nothing && p.arm === :linear_memory
        end
        # Bulk copy helpers compile from their Julia bodies (not leaf primitives).
        for fn in (W.linear_mem_copy_f32!, W.linear_mem_copy_i32!, W.linear_mem_copy_u8!)
            @test W.lowered_primitive(only(methods(fn))) === nothing
        end
    end

    @testset "Zero memory section overhead when unused" begin
        for opt in (false, true)
            local bytes = W.compile(Entry(no_linear_mem, (Int32,)); config = Config(; optimize = opt))
            @test !has_wasm_section(bytes, 0x05)
            local node = WTChild.node_binary()
            if node !== nothing
                local b64 = Base64.base64encode(bytes)
                local js = """
                const mod = new WebAssembly.Module(Buffer.from("$b64", "base64"));
                const ex = WebAssembly.Module.exports(mod);
                const hasMem = ex.some(e => e.name === "memory" || e.kind === "memory");
                process.stdout.write(hasMem ? "HAS_MEM" : "NO_MEM");
                """
                @test read(`$node -e $js`, String) == "NO_MEM"
            end
        end
    end

    @testset "Memory section, export, and direct instructions when used" begin
        local raw_bytes = W.compile(Entry(all_ops_smoke, (Int32,)); config = Config(; optimize = false))
        local opt_bytes = W.compile(Entry(all_ops_smoke, (Int32,)); config = Config(; optimize = true))
        @test has_wasm_section(raw_bytes, 0x05)
        @test has_wasm_section(opt_bytes, 0x05)
        # Pure linear memory operations require zero host imports.
        local pure_bytes = W.compile(Entry(f32_roundtrip_bits, (Int32, UInt32)); config = Config(; optimize = true))
        @test has_wasm_section(pure_bytes, 0x05)
        @test !has_wasm_section(pure_bytes, 0x02)
        if Sys.which("wasm-tools") !== nothing
            local tmp = tempname() * ".wasm"
            try
                write(tmp, raw_bytes)
                local wat = read(`wasm-tools print $tmp`, String)
                @test occursin("(export \"memory\"", wat)
                @test occursin("f32.store", wat)
                @test occursin("f32.load", wat)
                @test occursin("f64.store", wat)
                @test occursin("f64.load", wat)
                @test occursin("i32.store", wat)
                @test occursin("i32.load", wat)
                @test occursin("i64.store", wat)
                @test occursin("i64.load", wat)
                @test occursin("i32.store16", wat)
                @test occursin("i32.load16_u", wat)
                @test occursin("i32.store8", wat)
                @test occursin("i32.load8_u", wat)
                @test occursin("memory.size", wat)
                @test occursin("memory.grow", wat)
                @test occursin("memory.fill", wat)
                @test occursin("unreachable", wat)
                # Ensure memory.grow is checked for < 0 rather than silently dropped.
                @test !occursin("memory.grow\n    drop", wat)
            finally
                rm(tmp; force = true)
            end
        end
    end

    @testset "Native vs Wasm differential parity" begin
        local cases = WTChild.RunCase[]
        function add_diff!(label, f, argtypes, argsets)
            local raw = W.compile(Entry(f, argtypes); config = Config(; optimize = false))
            local opt = W.compile(Entry(f, argtypes); config = Config(; optimize = true))
            for a in argsets
                W._linear_mem_reset!()
                local ans = WTChild.WTOracle.native_answer(f, a)
                push!(cases, WTChild.RunCase("$(label)_raw$a", raw, a, ans))
                push!(cases, WTChild.RunCase("$(label)_opt$a", opt, a, ans))
            end
        end

        add_diff!("f32_bits", f32_roundtrip_bits, (Int32, UInt32), [
            (Int32(0), reinterpret(UInt32, 0.0f0)),
            (Int32(4), reinterpret(UInt32, -0.0f0)),
            (Int32(8), reinterpret(UInt32, 1.5f0)),
            (Int32(12), reinterpret(UInt32, -3.25f0)),
            (Int32(16), reinterpret(UInt32, Inf32)),
            (Int32(20), reinterpret(UInt32, -Inf32)),
            (Int32(24), reinterpret(UInt32, NaN32)),
            (Int32(28), UInt32(0x7fc01234)),
            (Int32(32), reinterpret(UInt32, floatmin(Float32) / 16.0f0)),
            (Int32(36), reinterpret(UInt32, floatmax(Float32))),
            (Int32(2), reinterpret(UInt32, 42.125f0)),
            (Int32(65532), reinterpret(UInt32, -123.75f0)),
        ])

        add_diff!("f32_specials", f32_specials_check, (Int32,), [
            (Int32(0),), (Int32(128),), (Int32(3),),
        ])

        add_diff!("f64_bits", f64_roundtrip_bits, (Int32, UInt64), [
            (Int32(0), reinterpret(UInt64, 0.0)),
            (Int32(8), reinterpret(UInt64, -0.0)),
            (Int32(16), reinterpret(UInt64, 3.141592653589793)),
            (Int32(24), reinterpret(UInt64, -1e100)),
            (Int32(32), reinterpret(UInt64, Inf)),
            (Int32(40), reinterpret(UInt64, -Inf)),
            (Int32(48), reinterpret(UInt64, NaN)),
            (Int32(56), UInt64(0x7ff80000cafebabe)),
            (Int32(64), reinterpret(UInt64, floatmin(Float64) / 32.0)),
            (Int32(72), reinterpret(UInt64, floatmax(Float64))),
            (Int32(3), reinterpret(UInt64, -98765.4321)),
            (Int32(65528), reinterpret(UInt64, 42.0625)),
        ])

        add_diff!("f64_specials", f64_specials_check, (Int32,), [
            (Int32(0),), (Int32(64),), (Int32(5),),
        ])

        add_diff!("i32_endian", i32_and_endian_check, (Int32, Int32), [
            (Int32(0), Int32(0)),
            (Int32(4), Int32(1)),
            (Int32(8), Int32(-1)),
            (Int32(12), typemin(Int32)),
            (Int32(16), typemax(Int32)),
            (Int32(20), Int32(0x12345678)),
            (Int32(1), -Int32(0x12345678)),
        ])

        add_diff!("i64_endian", i64_and_endian_check, (Int32, Int64), [
            (Int32(0), Int64(0)),
            (Int32(8), Int64(1)),
            (Int32(16), Int64(-1)),
            (Int32(24), typemin(Int64)),
            (Int32(32), typemax(Int64)),
            (Int32(40), Int64(0x0123456789abcdef)),
            (Int32(5), -Int64(0x0123456789abcdef)),
            (Int32(65528), Int64(0x7fedcba987654321)),
        ])

        add_diff!("u16_endian", u16_and_endian_check, (Int32, Int32), [
            (Int32(0), Int32(0x0000)),
            (Int32(2), Int32(0x0001)),
            (Int32(4), Int32(0x00ff)),
            (Int32(6), Int32(0x7fff)),
            (Int32(8), Int32(0x8000)),
            (Int32(10), Int32(0xabcd)),
            (Int32(1), Int32(0xbeef)),
            (Int32(65534), Int32(0xffff)),
        ])

        add_diff!("u8_rt", u8_roundtrip, (Int32, UInt8), [
            (Int32(0), 0x00),
            (Int32(1), 0x01),
            (Int32(2), 0x7f),
            (Int32(3), 0x80),
            (Int32(4), 0xfe),
            (Int32(65535), 0xff),
        ])

        add_diff!("ensure_grow", ensure_and_grow_test, (Int32,), [
            (Int32(0),),
            (Int32(1),),
            (Int32(65536),),
            (Int32(65537),),
            (Int32(131072),),
            (Int32(131073),),
            (Int32(200000),),
        ])

        add_diff!("fill_u8", fill_u8_differential, (Int32, UInt8, Int32), [
            (Int32(0), 0xaa, Int32(0)),
            (Int32(0), 0x55, Int32(16)),
            (Int32(17), 0xfe, Int32(129)),
            (Int32(65500), 0x7c, Int32(200)),
        ])

        add_diff!("copy_f32", copy_f32_differential, (Int32, Int32), [
            (Int32(4), Int32(0)),
            (Int32(16), Int32(64)),
            (Int32(20000), Int32(256)),
        ])

        add_diff!("copy_i32", copy_i32_differential, (Int32, Int32), [
            (Int32(4), Int32(0)),
            (Int32(16), Int32(64)),
            (Int32(20000), Int32(128)),
        ])

        add_diff!("copy_u8", copy_u8_differential, (Int32, Int32), [
            (Int32(4), Int32(0)),
            (Int32(33), Int32(19)),
            (Int32(70000), Int32(64)),
        ])

        add_diff!("copy_f32_oob", copy_f32_oob, (Int32,), [
            (Int32(3),),
            (Int32(4),),
        ])

        add_diff!("copy_i32_oob", copy_i32_oob, (Int32,), [
            (Int32(3),),
            (Int32(4),),
        ])

        add_diff!("copy_u8_oob", copy_u8_oob, (Int32,), [
            (Int32(3),),
            (Int32(4),),
        ])

        add_diff!("all_ops_smoke", all_ops_smoke, (Int32,), [
            (Int32(0),),
            (Int32(65520),),
        ])

        local results = WTChild.run_cases(cases)
        @test length(results) == length(cases)
        for r in results
            @test r.ok
            if !r.ok
                @error "Differential mismatch" label=r.label why=r.why
            end
        end
    end

    @testset "Negative/overflow bounds and explicit traps (native Julia and Wasm)" begin
        local max_safe = Int32(32767 * 65536)
        local bad_reqs = (Int32(-1), Int32(-10), typemin(Int32), max_safe + Int32(1), typemax(Int32))

        # Native Julia throws ArgumentError on negative or overflow byte_len.
        W._linear_mem_reset!()
        for req in bad_reqs
            @test_throws ArgumentError W.linear_mem_ensure!(req)
        end
        @test W.linear_mem_byte_length() == Int32(65536)

        # Native Julia throws BoundsError on OOB memory.fill ranges (matching Wasm memory.fill spec).
        @test_throws BoundsError W.linear_mem_fill_u8!(Int32(65537), 0xaa, Int32(0))
        @test_throws BoundsError W.linear_mem_fill_u8!(Int32(65530), 0xaa, Int32(10))
        @test_throws BoundsError W.linear_mem_fill_u8!(Int32(0), 0xaa, Int32(-1))
        @test_throws BoundsError W.linear_mem_fill_u8!(Int32(-1), 0xaa, Int32(0))

        # Compiled Wasm traps cleanly via WebAssembly.RuntimeError on both raw and opt builds.
        local node = WTChild.node_binary()
        @test node !== nothing
        for opt in (false, true)
            local ensure_bytes = W.compile(Entry(ensure_raw, (Int32,); name = "ensure_raw"); config = Config(; optimize = opt))
            local fill_bytes = W.compile(Entry(fill_raw, (Int32, UInt8, Int32); name = "fill_raw"); config = Config(; optimize = opt))
            local b64_e = Base64.base64encode(ensure_bytes)
            local b64_f = Base64.base64encode(fill_bytes)
            local js = """
            const eInst = new WebAssembly.Instance(new WebAssembly.Module(Buffer.from("$b64_e", "base64")));
            const fInst = new WebAssembly.Instance(new WebAssembly.Module(Buffer.from("$b64_f", "base64")));
            function mustTrap(fn, label) {
                let trapped = false;
                try { fn(); } catch (e) { trapped = (e instanceof WebAssembly.RuntimeError); }
                if (!trapped) throw new Error("expected WebAssembly.RuntimeError for " + label);
            }
            for (const req of [-1, -10, -2147483648, 2147418113, 2147483647]) {
                mustTrap(() => eInst.exports.ensure_raw(req), "ensure(" + req + ")");
            }
            // Valid 0 must still succeed and return 65536.
            if (eInst.exports.ensure_raw(0) !== 65536) {
                throw new Error("ensure(0) returned unexpected capacity");
            }
            // Requesting max_safe (2147418112) must either succeed with exact capacity OR trap if host denies grow,
            // never silently returning a smaller capacity.
            try {
                const cap = eInst.exports.ensure_raw(2147418112);
                if (cap !== 2147418112) {
                    throw new Error("silent memory.grow failure: returned " + cap);
                }
            } catch (e) {
                if (!(e instanceof WebAssembly.RuntimeError)) {
                    throw new Error("unexpected error on max_safe grow: " + e);
                }
            }
            // OOB memory.fill traps (including zero-len past end and negative len/offset).
            mustTrap(() => fInst.exports.fill_raw(65537, 0xaa, 0), "fill(65537, 0)");
            mustTrap(() => fInst.exports.fill_raw(65530, 0xaa, 10), "fill(65530, 10)");
            mustTrap(() => fInst.exports.fill_raw(0, 0xaa, -1), "fill(0, -1)");
            mustTrap(() => fInst.exports.fill_raw(-1, 0xaa, 0), "fill(-1, 0)");
            // Valid zero-len fill at exact end (65536) must succeed.
            if (fInst.exports.fill_raw(65536, 0xaa, 0) !== 1) {
                throw new Error("fill(65536, 0) should succeed");
            }
            process.stdout.write("TRAPS_OK");
            """
            @test read(`$node -e $js`, String) == "TRAPS_OK"
        end
    end

    @testset "Native multi-threaded safety" begin
        W._linear_mem_reset!()
        local ntasks = 8
        local stride = Int32(16384) # 8 * 16384 = 131072 bytes (forces concurrent growth from 1 -> 2 pages)
        local tasks = [Threads.@spawn begin
            local base = Int32((tid - 1) * Int(stride))
            local cap = W.linear_mem_ensure!(base + stride)
            @assert cap >= base + stride
            W.linear_mem_fill_u8!(base, UInt8(tid), Int32(256))
            W.linear_mem_store_f64!(base + Int32(256), Float64(tid) * 1.25)
            W.linear_mem_store_i64!(base + Int32(264), Int64(tid) * Int64(1000003))
            W.linear_mem_store_u16!(base + Int32(272), UInt16(0x1000 + tid))
            W.linear_mem_store_f32!(base + Int32(276), Float32(tid) * -0.5f0)
            W.linear_mem_store_i32!(base + Int32(280), Int32(tid) * Int32(-99))
            local ok = W.linear_mem_byte_length() >= base + stride &&
                       W.linear_mem_load_u8(base) === UInt8(tid) &&
                       W.linear_mem_load_u8(base + Int32(255)) === UInt8(tid) &&
                       W.linear_mem_load_f64(base + Int32(256)) === Float64(tid) * 1.25 &&
                       W.linear_mem_load_i64(base + Int32(264)) === Int64(tid) * Int64(1000003) &&
                       W.linear_mem_load_u16(base + Int32(272)) === UInt16(0x1000 + tid) &&
                       W.linear_mem_load_f32(base + Int32(276)) === Float32(tid) * -0.5f0 &&
                       W.linear_mem_load_i32(base + Int32(280)) === Int32(tid) * Int32(-99)
            ok
        end for tid in 1:ntasks]
        for t in tasks
            @test fetch(t) === true
        end
        @test W.linear_mem_byte_length() >= Int32(ntasks) * stride
        W._linear_mem_reset!()
    end

    @testset "Direct Node/JS zero-copy interop on instance.exports.memory.buffer" begin
        local node = WTChild.node_binary()
        @test node !== nothing
        local bytes = W.compile(
            [Entry(stage_for_js, (Int32, Int32); name = "stage_for_js"),
             Entry(read_from_js, (Int32,); name = "read_from_js")];
            config = Config(; optimize = true),
        )
        local b64 = Base64.base64encode(bytes)
        # Compute native ground truth for 20,000 Float32 elements (> 1 Wasm 64 KiB page).
        W._linear_mem_reset!()
        local expected_cap = stage_for_js(Int32(256), Int32(20000))
        local expected_f0 = reinterpret(UInt32, W.linear_mem_load_f32(Int32(256)))
        local expected_f1 = reinterpret(UInt32, W.linear_mem_load_f32(Int32(260)))
        local expected_f2 = reinterpret(UInt32, W.linear_mem_load_f32(Int32(264)))
        local expected_f4 = W.linear_mem_load_f32(Int32(272))
        local expected_last = W.linear_mem_load_f32(Int32(256 + 19999 * 4))

        local js = """
        const bytes = Buffer.from("$b64", "base64");
        const mod = new WebAssembly.Module(bytes);
        const imports = WebAssembly.Module.imports(mod);
        for (const imp of imports) {
            if (!(imp.module === "dart" && imp.name === "stackTraceGetCurrent")) {
                throw new Error("unexpected host import: " + imp.module + "." + imp.name);
            }
        }
        const inst = new WebAssembly.Instance(mod, { dart: { stackTraceGetCurrent: () => null } });
        const ex = inst.exports;
        if (!(ex.memory instanceof WebAssembly.Memory)) {
            throw new Error("missing exported WebAssembly.Memory");
        }
        const cap = ex.stage_for_js(256, 20000);
        if (cap !== $expected_cap) {
            throw new Error("cap mismatch: " + cap + " vs " + $expected_cap);
        }
        if (ex.memory.buffer.byteLength !== cap) {
            throw new Error("buffer byteLength mismatch: " + ex.memory.buffer.byteLength + " vs " + cap);
        }
        // Zero-copy typed array views directly over ex.memory.buffer
        const hdrI32 = new Int32Array(ex.memory.buffer, 0, 3);
        const hdrU8 = new Uint8Array(ex.memory.buffer, 12, 4);
        const hdrF64 = new Float64Array(ex.memory.buffer, 16, 1);
        const hdrI64 = new BigInt64Array(ex.memory.buffer, 24, 1);
        const hdrU16 = new Uint16Array(ex.memory.buffer, 32, 1);
        const fillView = new Uint8Array(ex.memory.buffer, 40, 8);
        const f32View = new Float32Array(ex.memory.buffer, 256, 20000);
        const u32View = new Uint32Array(ex.memory.buffer, 256, 20000);
        if (hdrI32[0] !== 20000 || hdrI32[1] !== 256 || hdrI32[2] !== -987654321) {
            throw new Error("header i32 mismatch: " + Array.from(hdrI32));
        }
        if (hdrU8[0] !== 0xde || hdrU8[1] !== 0xad || hdrU8[2] !== 0xbe || hdrU8[3] !== 0xef) {
            throw new Error("header u8 mismatch: " + Array.from(hdrU8));
        }
        if (hdrF64[0] !== -3.141592653589793) {
            throw new Error("header f64 mismatch: " + hdrF64[0]);
        }
        if (hdrI64[0] !== -0x0123456789abcdefn) {
            throw new Error("header i64 mismatch: " + hdrI64[0]);
        }
        if (hdrU16[0] !== 0xf00d) {
            throw new Error("header u16 mismatch: " + hdrU16[0]);
        }
        for (let i = 0; i < 8; i++) {
            if (fillView[i] !== 0xa5) throw new Error("fill byte mismatch at " + i);
        }
        if (u32View[0] !== $expected_f0) throw new Error("f0 bits mismatch: " + u32View[0]);
        if (u32View[1] !== $expected_f1) throw new Error("f1 bits mismatch: " + u32View[1]);
        if (u32View[2] !== $expected_f2) throw new Error("f2 bits mismatch: " + u32View[2]);
        if (!Number.isNaN(f32View[3])) throw new Error("f3 should be NaN");
        if (f32View[4] !== $expected_f4) throw new Error("f4 mismatch: " + f32View[4]);
        if (f32View[19999] !== $expected_last) throw new Error("last mismatch: " + f32View[19999]);
        // Bidirectional zero-copy: JS writes into ex.memory.buffer, Julia reads via linear_mem_load_*
        const dv = new DataView(ex.memory.buffer);
        dv.setFloat32(64, 12.5, true);
        dv.setInt32(68, -7, true);
        dv.setUint8(72, 200);
        dv.setFloat64(80, 3.25, true);
        dv.setBigInt64(88, 1000n, true);
        dv.setUint16(96, 512, true);
        const res = ex.read_from_js(64);
        const expectedRes = 12.5 * 2.0 + (-7) + 200 + 3.25 + 1000 + 512;
        if (res !== expectedRes) {
            throw new Error("bidirectional read mismatch: " + res + " vs " + expectedRes);
        }
        process.stdout.write("JS_ZERO_COPY_OK");
        """
        @test read(`$node -e $js`, String) == "JS_ZERO_COPY_OK"
    end
end

end
