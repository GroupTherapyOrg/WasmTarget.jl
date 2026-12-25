# dart's standalone embedder library's string imports (src/runtime/standalone/embedder.jl): stringFromCharCodeArray
# and stringFromAsciiBytes, a host string of a wasm array's code units, each the embedder's own function. A standalone
# module calling each runs under dart's test runner's embedder (pkg/test_runner/lib/src/browser.dart:441
# dartEmbedder, its string functions through dart's standalone array helper, read from src/js/julia_host.mjs's own text); the
# oracle is Julia's own transcode(UInt16, ...) of the same text, the code units the host string must hold.

module EmbedderStringsTest

using Test
using WasmTarget

const W = WasmTarget
const D = WasmTarget.Dart2Wasm

module Cases
import WasmTarget
const R = WasmTarget.Runtime
# two-, three- and four-byte characters (a surrogate pair), and ASCII
const TEXT = "héllo, 世界 😀"
const UNITS = (transcode(UInt16, TEXT)...,)
const ASCII = "plain ascii, 0-9"
const BYTES = (codeunits(ASCII)...,)
# the code units of TEXT from the second on, in a WasmArray{WasmI16} made whole, the host string of units 1 to the end
function char_codes()
    local n = length(UNITS)
    local array = WasmTarget.wasm_array_new(WasmTarget.WasmArray{WasmTarget.WasmI16}, n)
    local i = 0
    while i < n
        WasmTarget.wasm_array_write!(array, i, UNITS[i + 1])
        i += 1
    end
    return R.string_from_char_code_array(array, Int32(1), Int32(n - 1))
end
# the bytes of ASCII in a WasmArray{WasmI8}, the host string of bytes 6 to 6 + 5
function ascii_bytes()
    local n = length(BYTES)
    local array = WasmTarget.wasm_array_new(WasmTarget.WasmArray{WasmTarget.WasmI8}, n)
    local i = 0
    while i < n
        WasmTarget.wasm_array_write!(array, i, Int32(BYTES[i + 1]))
        i += 1
    end
    return R.string_from_ascii_bytes(array, Int32(6), Int32(5))
end
end

@testset "standalone/embedder.dart: stringFromCharCodeArray and stringFromAsciiBytes, the embedder's host string of the units" begin
    local helper = match(r"ARRAY_HELPER =\s*'([A-Za-z0-9+/=]+)'", read(joinpath(pkgdir(WasmTarget), "src", "js", "julia_host.mjs"), String)).captures[1]
    local units(v) = join(Int.(v), ",")
    for (f, import_, want) in ((Cases.char_codes, "stringFromCharCodeArray", units(transcode(UInt16, Cases.TEXT)[2:end])),
                               (Cases.ascii_bytes, "stringFromAsciiBytes", units(transcode(UInt16, Cases.ASCII)[7:11])))
        local name = string(nameof(f))
        local path = tempname() * ".wasm"
        write(path, W.compile(f, ()))
        # the module's one embedder import is its own string function
        local script = "(async () => { const m = await WebAssembly.compile(require('fs').readFileSync(process.argv[1]), {builtins: ['js-string'], importedStringConstants: ''}); " *
            "console.log(WebAssembly.Module.imports(m).filter(i => i.module === 'dart').map(i => i.name).join(',')); " *
            "const h = new WebAssembly.Instance(new WebAssembly.Module(Buffer.from(process.argv[2], 'base64'), {builtins: ['js-string']}), {}); " *
            "const dart = {stackTraceGetCurrent: () => new Error().stack, stackTraceToString: (t) => String(t), print: (l) => console.log(String(l)), " *
            "stringFromAsciiBytes: (a, s, l) => h.exports.stringFromAsciiBytes(a, s, l), stringFromCharCodeArray: (a, s, l) => h.exports.stringFromCharCodeArray(a, s, l)}; " *
            "const i = await WebAssembly.instantiate(m, {dart}); const s = i.exports.$name(); " *
            "console.log(Array.from({length: s.length}, (_, k) => s.charCodeAt(k)).join(',')); })()"
        local lines = readlines(`perl -e 'alarm 60; exec @ARGV' node -e $script $path $helper`)
        rm(path)
        @test length(lines) == 2 && occursin(import_, lines[1])
        @test length(lines) == 2 && lines[2] == want
        length(lines) == 2 && lines[2] == want || println(name, ": ", lines)
    end
end

end
