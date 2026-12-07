# General-purpose zero-copy WebAssembly linear memory staging tests (Charter C3):
#   - API exports, LoweredPrimitives registration, zero-overhead when unused
#   - Native Julia vs Wasm differential parity (f32 incl. -0.0f0/NaN32/Inf32, i32, u8, page growth >64 KiB)
#   - linear_mem_copy_f32! from Vector{Float32} (direct f32.store loop, zero JS ccalls)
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

# u8 store/load verifying zero-extension (0x80..0xff stay positive 128..255).
function u8_roundtrip(off::Int32, v::UInt8)::Int32
    W.linear_mem_store_u8!(off, v)
    return Int32(W.linear_mem_load_u8(off))
end

# linear_mem_ensure! growth across multiple 64 KiB pages + zero-init + cross-page reads/writes.
function ensure_and_grow_test(req::Int32)::Int64
    local cap1 = W.linear_mem_ensure!(req)
    local cap2 = W.linear_mem_ensure!(Int32(1024))
    local z_after = Int32(0)
    if cap1 >= Int32(131072)
        # Newly grown pages must be zero-initialized, and cross-page stores/loads must work.
        z_after = W.linear_mem_load_i32(Int32(65536)) + Int32(W.linear_mem_load_u8(Int32(131071)))
        # Straddle page 0 -> page 1 boundary (bytes 65534..65537).
        W.linear_mem_store_f32!(Int32(65534), -42.5f0)
        local cross = W.linear_mem_load_f32(Int32(65534))
        cross === -42.5f0 || return Int64(-1)
        # Store near end of grown capacity.
        local tail_off = cap1 - Int32(4)
        W.linear_mem_store_i32!(tail_off, Int32(0x13572468))
        W.linear_mem_load_i32(tail_off) === Int32(0x13572468) || return Int64(-2)
    end
    return (Int64(cap1) << 32) | (Int64(cap2) & Int64(0xffffffff)) | (Int64(z_after) << 60)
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

# BoundsError parity when count > length(src).
function copy_f32_oob(count::Int32)::Int32
    local v = Float32[1.0f0, 2.0f0, 3.0f0]
    W.linear_mem_copy_f32!(Int32(0), v, count)
    return count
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
    W.linear_mem_store_i32!(Int32(0), n)
    W.linear_mem_store_i32!(Int32(4), dst_off)
    W.linear_mem_store_i32!(Int32(8), Int32(-987654321))
    W.linear_mem_store_u8!(Int32(12), 0xde)
    W.linear_mem_store_u8!(Int32(13), 0xad)
    W.linear_mem_store_u8!(Int32(14), 0xbe)
    W.linear_mem_store_u8!(Int32(15), 0xef)
    W.linear_mem_copy_f32!(dst_off, v, n)
    return cap
end

function read_from_js(off::Int32)::Float32
    return W.linear_mem_load_f32(off) * 2.0f0 + Float32(W.linear_mem_load_i32(off + Int32(4))) + Float32(W.linear_mem_load_u8(off + Int32(8)))
end

@testset "round1_linear_memory.jl" begin
    @testset "API exports and LoweredPrimitives registration" begin
        for sym in (:linear_mem_ensure!, :linear_mem_store_f32!, :linear_mem_load_f32,
                    :linear_mem_store_i32!, :linear_mem_load_i32,
                    :linear_mem_store_u8!, :linear_mem_load_u8,
                    :linear_mem_copy_f32!)
            @test sym in names(WasmTarget)
            @test Base.ispublic(WasmTarget, sym)
        end
        for fn in (W.linear_mem_ensure!, W.linear_mem_store_f32!, W.linear_mem_load_f32,
                   W.linear_mem_store_i32!, W.linear_mem_load_i32,
                   W.linear_mem_store_u8!, W.linear_mem_load_u8)
            local p = W.lowered_primitive(only(methods(fn)))
            @test p !== nothing && p.arm === :linear_memory
        end
        # linear_mem_copy_f32! compiles from its Julia body (not a leaf primitive).
        @test W.lowered_primitive(only(methods(W.linear_mem_copy_f32!))) === nothing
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
        local raw_bytes = W.compile(Entry(copy_f32_differential, (Int32, Int32)); config = Config(; optimize = false))
        local opt_bytes = W.compile(Entry(copy_f32_differential, (Int32, Int32)); config = Config(; optimize = true))
        @test has_wasm_section(raw_bytes, 0x05)
        @test has_wasm_section(opt_bytes, 0x05)
        # Pure linear memory operations require zero host imports.
        local pure_bytes = W.compile(Entry(f32_roundtrip_bits, (Int32, UInt32)); config = Config(; optimize = true))
        @test has_wasm_section(pure_bytes, 0x05)
        @test !has_wasm_section(pure_bytes, 0x02)
        if Sys.which("wasm-tools") !== nothing
            local tmp = tempname() * ".wasm"
            try
                write(tmp, opt_bytes)
                local wat = read(`wasm-tools print $tmp`, String)
                @test occursin("(export \"memory\"", wat)
                @test occursin("f32.store", wat)
                @test occursin("f32.load", wat)
                @test occursin("memory.size", wat)
                @test occursin("memory.grow", wat)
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

        add_diff!("i32_endian", i32_and_endian_check, (Int32, Int32), [
            (Int32(0), Int32(0)),
            (Int32(4), Int32(1)),
            (Int32(8), Int32(-1)),
            (Int32(12), typemin(Int32)),
            (Int32(16), typemax(Int32)),
            (Int32(20), Int32(0x12345678)),
            (Int32(1), -Int32(0x12345678)),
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
            (Int32(-10),),
            (Int32(0),),
            (Int32(1),),
            (Int32(65536),),
            (Int32(65537),),
            (Int32(131072),),
            (Int32(131073),),
            (Int32(200000),),
        ])

        add_diff!("copy_f32", copy_f32_differential, (Int32, Int32), [
            (Int32(4), Int32(0)),
            (Int32(16), Int32(64)),
            (Int32(20000), Int32(256)),
        ])

        add_diff!("copy_f32_oob", copy_f32_oob, (Int32,), [
            (Int32(3),),
            (Int32(4),),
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
        const f32View = new Float32Array(ex.memory.buffer, 256, 20000);
        const u32View = new Uint32Array(ex.memory.buffer, 256, 20000);
        if (hdrI32[0] !== 20000 || hdrI32[1] !== 256 || hdrI32[2] !== -987654321) {
            throw new Error("header i32 mismatch: " + Array.from(hdrI32));
        }
        if (hdrU8[0] !== 0xde || hdrU8[1] !== 0xad || hdrU8[2] !== 0xbe || hdrU8[3] !== 0xef) {
            throw new Error("header u8 mismatch: " + Array.from(hdrU8));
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
        const res = ex.read_from_js(64);
        const expectedRes = 12.5 * 2.0 + (-7) + 200;
        if (res !== expectedRes) {
            throw new Error("bidirectional read mismatch: " + res + " vs " + expectedRes);
        }
        process.stdout.write("JS_ZERO_COPY_OK");
        """
        @test read(`$node -e $js`, String) == "JS_ZERO_COPY_OK"
    end
end

end
