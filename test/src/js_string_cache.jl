# Reusable `_codeUnitsCache` scratch buffer + fast ASCII path in `JSStringImpl_from_ascii_bytes`
# (src/runtime/js_common/js_string.jl): verifies bit-exact UTF-16 parity in Node across ASCII,
# accented Latin, CJK, 4-byte emoji, mixed strings, invalid UTF-8, strings exceeding initial cache
# capacity (512 -> re-growing cleanly), and cache reuse across repeated calls in one instance.

module JSStringCacheTest

using Test
using WasmTarget

const W = WasmTarget

module Cases
import WasmTarget
const R = WasmTarget.Runtime

const EMPTY = ""
const ASCII_SHORT = "hello world 12345"
const ASCII_512 = repeat("a", 512)
const ASCII_513 = repeat("b", 513)
const ASCII_2048 = repeat("0123456789abcdef", 128)
const LATIN = "café naïve résumé — jalapeño"
const CJK = "日本語テスト漢字かなカナ"
const EMOJI = "🚀🎉😀🔥🛸"
const MIXED = "🚀 Δ=42 — café naïve 日本語 #7"
const MIXED_LARGE = repeat("🚀 Δ=99 — café naïve 日本語! ", 80) # > 3000 UTF-8 bytes
const INVALID = String(UInt8[0x41, 0x80, 0xc3, 0x28, 0xe4, 0xb8, 0x42, 0xf0, 0x9f, 0x9a, 0x43, 0xf4, 0x90, 0x80, 0x80])

@noinline to_js(s::String)::WasmTarget.WasmExternRef = R.JSStringImpl_from_ascii_bytes(s, 0, ncodeunits(s))

function pick(k::Int32)::WasmTarget.WasmExternRef
    k == Int32(0) && return to_js(EMPTY)
    k == Int32(1) && return to_js(ASCII_SHORT)
    k == Int32(2) && return to_js(ASCII_512)
    k == Int32(3) && return to_js(ASCII_513)
    k == Int32(4) && return to_js(ASCII_2048)
    k == Int32(5) && return to_js(LATIN)
    k == Int32(6) && return to_js(CJK)
    k == Int32(7) && return to_js(EMOJI)
    k == Int32(8) && return to_js(MIXED)
    k == Int32(9) && return to_js(MIXED_LARGE)
    return to_js(INVALID)
end

# Verify the cache grows monotonically and reuses the same WasmArray when capacity suffices.
function cache_lifecycle()::Int32
    # 1. Initial call with short ASCII initializes cache to _codeUnitsCacheSize (512)
    local _ = to_js(ASCII_SHORT)
    local c1 = R.JSStringImpl__code_units_cache[]
    c1 === nothing && return Int32(-1)
    local len1 = WasmTarget.wasm_array_length(c1)
    len1 == R.JSStringImpl__code_units_cache_size || return Int32(-2)

    # 2. Second call with length <= 512 (including exact 512 and multibyte) keeps same capacity
    local _ = to_js(MIXED)
    local _ = to_js(ASCII_512)
    local c2 = R.JSStringImpl__code_units_cache[]
    c2 === nothing && return Int32(-3)
    WasmTarget.wasm_array_length(c2) == len1 || return Int32(-4)

    # 3. Call with length 513 grows cache (doubled to 1024)
    local _ = to_js(ASCII_513)
    local c3 = R.JSStringImpl__code_units_cache[]
    c3 === nothing && return Int32(-5)
    local len3 = WasmTarget.wasm_array_length(c3)
    len3 >= 513 || return Int32(-6)

    # 4. Call with large mixed string (> 3000 bytes) grows cache further
    local _ = to_js(MIXED_LARGE)
    local c4 = R.JSStringImpl__code_units_cache[]
    c4 === nothing && return Int32(-7)
    local len4 = WasmTarget.wasm_array_length(c4)
    len4 >= ncodeunits(MIXED_LARGE) || return Int32(-8)

    # 5. Subsequent short string reuses the grown cache without shrinking
    local _ = to_js(ASCII_SHORT)
    local c5 = R.JSStringImpl__code_units_cache[]
    c5 === nothing && return Int32(-9)
    WasmTarget.wasm_array_length(c5) == len4 || return Int32(-10)

    return Int32(1)
end
end

units(s::String) = join(Int.(transcode(UInt16, Vector{UInt8}(codeunits(s)))), ",")

@testset "js_string._codeUnitsCache: bit-exact parity across ASCII, Latin, CJK, emoji, invalid UTF-8, and cache growth" begin
    isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
    local node = Main.WTChild.node_binary()
    @test node !== nothing

    local expected = [
        Cases.EMPTY, Cases.ASCII_SHORT, Cases.ASCII_512, Cases.ASCII_513, Cases.ASCII_2048,
        Cases.LATIN, Cases.CJK, Cases.EMOJI, Cases.MIXED, Cases.MIXED_LARGE, Cases.INVALID,
    ]

    for opt in (false, true)
        local wasm = W.compile(Cases.pick, (Int32,); optimize = opt)
        mktempdir() do dir
            local p = joinpath(dir, "pick.wasm")
            write(p, wasm)
            # Exercise multiple orders in ONE instance: short -> multibyte -> >512 -> >2048 -> >3000 -> short -> empty -> invalid
            local script = """
            (async () => {
              const fs = require('fs');
              const m = await WebAssembly.compile(fs.readFileSync(process.argv[1]), {builtins: ['js-string'], importedStringConstants: ''});
              const inst = await WebAssembly.instantiate(m, {});
              const order = [0, 1, 5, 6, 7, 8, 2, 3, 4, 9, 10, 1, 8, 0, 7];
              const out = order.map(k => {
                const s = inst.exports.pick(k);
                return k + ':' + Array.from({length: s.length}, (_, i) => s.charCodeAt(i)).join(',');
              });
              console.log(out.join('\\n'));
            })()
            """
            local lines = readlines(`perl -e 'alarm 60; exec @ARGV' $node -e $script $p`)
            local order = [0, 1, 5, 6, 7, 8, 2, 3, 4, 9, 10, 1, 8, 0, 7]
            @test length(lines) == length(order)
            for (line, k) in zip(lines, order)
                @test line == "$(k):$(units(expected[k + 1]))"
            end
        end
    end
end

@testset "js_string._codeUnitsCache: scratch buffer initializes, reuses, and grows cleanly" begin
    isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
    local node = Main.WTChild.node_binary()
    @test node !== nothing

    for opt in (false, true)
        local wasm = W.compile(Cases.cache_lifecycle, (); optimize = opt)
        mktempdir() do dir
            local p = joinpath(dir, "life.wasm")
            write(p, wasm)
            local script = """
            (async () => {
              const fs = require('fs');
              const m = await WebAssembly.compile(fs.readFileSync(process.argv[1]), {builtins: ['js-string'], importedStringConstants: ''});
              const inst = await WebAssembly.instantiate(m, {});
              console.log(String(inst.exports.cache_lifecycle()));
            })()
            """
            @test readchomp(`perl -e 'alarm 60; exec @ARGV' $node -e $script $p`) == "1"
        end
    end
end

end
