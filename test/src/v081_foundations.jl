# v0.8.1 Foundations Hardening Regression Suite:
#   - P0-1: Exported Union{} callable + internal call (Translator.callTarget: no return after outputs)
#   - P0-2: --traps-never-happen default-off in :values/:control + opt-in unsafe_traps_never_happen
#   - P0-3: Structural ir_cache fingerprint rejects stale equal-length IR rewrites
#   - P0-4: Base.escape_string differential parity on v0.8.1
#   - P1-2: Cross-process byte-for-byte deterministic .wasm output
#   - P1-3: strip_names, from_js_string lone UTF-16 surrogates -> U+FFFD, public API surface
module V081FoundationsTest

using Test
using SHA
using WasmTarget
const W = WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WTChild = Main.WTChild

# P0-1: Exported Union{} callable called internally in a multi-entry module
@noinline function always_fail(x::Int64)::Union{}
    throw(DomainError(x, "always fails"))
end

function caller_of_always_fail(x::Int64)::Int64
    x < 0 && always_fail(x)
    return x * Int64(2) + Int64(1)
end

# P0-2: Guarded trapping intrinsic in :values mode (return result so Julia DCE keeps sdiv_int)
function guarded_div_values(x::Int64)::Int64
    x == 0 && return Core.Intrinsics.sdiv_int(Int64(1), x)
    return Int64(42) + x
end

# P0-4: Base.escape_string differential parity (returns JS string via to_js_string)
const _ESCAPE_INPUTS = (
    "hello",
    "a\"b\\c",
    "line1\nline2\t!",
    "café π",
)
function run_escape_js(idx::Int64)::W.WasmExternRef
    return W.to_js_string(Base.escape_string(_ESCAPE_INPUTS[idx]))
end

# P1-3: from_js_string full UTF-8 + lone surrogate + GUFA opt_level round-trip regression
function roundtrip_js_string_valid(s::W.WasmExternRef)::Int32
    local j = WasmTarget.from_js_string(s)
    return isvalid(String, j) ? Int32(ncodeunits(j)) : Int32(-1)
end

function roundtrip_js_string_bytes(s::W.WasmExternRef)::Int32
    local j = WasmTarget.from_js_string(s)
    # Return packed 3 bytes for single U+FFFD (0xef 0xbf 0xbd)
    ncodeunits(j) == 3 || return Int32(-ncodeunits(j))
    return (Int32(codeunit(j, 1)) << 16) | (Int32(codeunit(j, 2)) << 8) | Int32(codeunit(j, 3))
end

function roundtrip_js_echo(s::W.WasmExternRef)::W.WasmExternRef
    return W.to_js_string(W.from_js_string(s))
end

@testset "v0.8.1 Foundations Hardening" begin
    @testset "P0-1: exported Union{} callable + internal call" begin
        local entries = [
            Entry(always_fail, (Int64,); name = "always_fail"),
            Entry(caller_of_always_fail, (Int64,); name = "caller_of_always_fail"),
        ]
        local raw = W.compile(entries; config = Config(; optimize = false))
        local opt = W.compile(entries; config = Config(; optimize = true))
        @test raw[1:4] == UInt8[0x00, 0x61, 0x73, 0x6d]
        @test opt[1:4] == UInt8[0x00, 0x61, 0x73, 0x6d]
        local res = WTChild.run_cases([
            WTChild.RunCase("caller_ok", raw, opt, (Int64(5),), caller_of_always_fail(Int64(5)), "caller_of_always_fail"),
        ])
        @test (res[1].label => res[1].why) == ("caller_ok" => "")
    end

    @testset "P0-2: --traps-never-happen default-off soundness in :values/:control" begin
        local cfg_default = Config()
        @test cfg_default.unsafe_traps_never_happen === false
        local cfg_unsafe = Config(; unsafe_traps_never_happen = true)
        @test cfg_unsafe.unsafe_traps_never_happen === true

        local u = W.compile(Entry(guarded_div_values, (Int64,)); config = Config(; optimize = false, exception_mode = :values))
        local o = W.compile(Entry(guarded_div_values, (Int64,)); config = Config(; optimize = true, exception_mode = :values))
        local path = tempname() * ".wasm"
        write(path, o)
        local node = something(WTChild.node_binary(), "node")
        local js = """
        const fs = require('fs');
        const m = new WebAssembly.Module(fs.readFileSync(process.argv[1]));
        const inst = new WebAssembly.Instance(m, {});
        const f = inst.exports.guarded_div_values;
        const ok = String(f(3n));
        let trapped = false;
        try { f(0n); } catch (e) { trapped = true; }
        console.log(ok + ':' + trapped);
        """
        local out = readchomp(`$node -e $js $path`)
        rm(path)
        @test out == "45:true"
    end

    @testset "P0-3: structural ir_cache hash detects equal-length IR changes" begin
        local c1 = Any[Core.GotoIfNot(Core.Argument(2), 3), Core.ReturnNode(1), Core.ReturnNode(2)]
        local c2 = Any[Core.GotoIfNot(Core.Argument(2), 2), Core.ReturnNode(1), Core.ReturnNode(2)]
        local f1 = UInt32[0x00, 0x00, 0x00]
        local f2 = UInt32[0x01, 0x00, 0x00]
        @test length(c1) == length(c2)
        @test W._ir_structure_hash(c1, f1) != W._ir_structure_hash(c2, f1)
        @test W._ir_structure_hash(c1, f1) != W._ir_structure_hash(c1, f2)
    end

    @testset "P0-4: Base.escape_string differential parity" begin
        local u = W.compile(Entry(run_escape_js, (Int64,)); config = Config(; optimize = false))
        local o = W.compile(Entry(run_escape_js, (Int64,)); config = Config(; optimize = true))
        local pu = tempname() * ".wasm"; local po = tempname() * ".wasm"
        write(pu, u); write(po, o)
        local node = something(WTChild.node_binary(), "node")
        local js = """
        (async () => {
          const fs = require('fs');
          const opts = { builtins: ['js-string'], importedStringConstants: '' };
          const imp = {
            dart: new Proxy({}, { get: () => () => null }),
            io: new Proxy({}, { get: () => () => 0 }),
          };
          const mu = await WebAssembly.compile(fs.readFileSync(process.argv[1]), opts);
          const mo = await WebAssembly.compile(fs.readFileSync(process.argv[2]), opts);
          const iu = await WebAssembly.instantiate(mu, imp);
          const io = await WebAssembly.instantiate(mo, imp);
          const out = [];
          for (let i = 1n; i <= 4n; i++) {
            out.push([iu.exports.run_escape_js(i), io.exports.run_escape_js(i)]);
          }
          console.log(JSON.stringify(out));
        })();
        """
        local got = readchomp(`$node -e $js $pu $po`)
        rm(pu); rm(po)
        local expected = [Base.escape_string(s) for s in _ESCAPE_INPUTS]
        # Simple exact check via JSON-formatted pairs
        local js_check = """
        const got = JSON.parse(process.argv[1]);
        const exp = JSON.parse(process.argv[2]);
        let ok = got.length === exp.length;
        for (let i = 0; i < exp.length; i++) {
          if (got[i][0] !== exp[i] || got[i][1] !== exp[i]) ok = false;
        }
        console.log(ok ? 'OK' : ('MISMATCH:' + JSON.stringify(got) + ' vs ' + JSON.stringify(exp)));
        """
        # Encode expected strings via Julia repr-safe JSON array
        local function _json_str(s::String)
            local io = IOBuffer()
            print(io, '"')
            for c in s
                if c == '"'; print(io, "\\\"")
                elseif c == '\\'; print(io, "\\\\")
                elseif c == '\n'; print(io, "\\n")
                elseif c == '\t'; print(io, "\\t")
                else; print(io, c)
                end
            end
            print(io, '"')
            return String(take!(io))
        end
        local exp_json = "[" * join(_json_str.(expected), ",") * "]"
        local cmp = readchomp(`$node -e $js_check $got $exp_json`)
        @test cmp == "OK"
    end

    @testset "P1-3: strip_names, from_js_string lone surrogates, and public API" begin
        # strip_names = false retains Wasm custom "name" section while strip_names = true strips it
        local stripped = W.compile(Entry(caller_of_always_fail, (Int64,)); config = Config(; optimize = true, strip_names = true))
        local named    = W.compile(Entry(caller_of_always_fail, (Int64,)); config = Config(; optimize = true, strip_names = false))
        @test length(named) > length(stripped)

        # Lone UTF-16 surrogates + full UTF-8 round-trip across unopt, :Os, :Oz, and :O3
        # (Regression guard against Binaryen --closed-world --gufa folding array reads to 0)
        local b_valid = W.compile(Entry(roundtrip_js_string_valid, (W.WasmExternRef,)); config = Config(; optimize = true))
        local b_bytes = W.compile(Entry(roundtrip_js_string_bytes, (W.WasmExternRef,)); config = Config(; optimize = true))
        local echo_cfgs = [
            ("unopt", Config(; optimize = false)),
            ("Os",    Config(; optimize = true, opt_level = :Os)),
            ("Oz",    Config(; optimize = true, opt_level = :Oz)),
            ("O3",    Config(; optimize = true, opt_level = :O3)),
        ]
        local p1 = tempname() * ".wasm"; local p2 = tempname() * ".wasm"
        write(p1, b_valid); write(p2, b_bytes)
        local echo_paths = String[]
        for (lbl, cfg) in echo_cfgs
            local p = tempname() * "_$lbl.wasm"
            write(p, W.compile(Entry(roundtrip_js_echo, (W.WasmExternRef,)); config = cfg))
            push!(echo_paths, p)
        end
        local node = something(WTChild.node_binary(), "node")
        local js = """
        (async () => {
          const fs = require('fs');
          const opts = { builtins: ['js-string'], importedStringConstants: '' };
          const imp = {
            dart: new Proxy({}, { get: () => () => null }),
            io: new Proxy({}, { get: () => () => 0 }),
          };
          const m1 = await WebAssembly.compile(fs.readFileSync(process.argv[1]), opts);
          const m2 = await WebAssembly.compile(fs.readFileSync(process.argv[2]), opts);
          const i1 = await WebAssembly.instantiate(m1, imp);
          const i2 = await WebAssembly.instantiate(m2, imp);
          const fValid = i1.exports.roundtrip_js_string_valid;
          const fBytes = i2.exports.roundtrip_js_string_bytes;
          const hi = String.fromCharCode(0xD800);
          const lo = String.fromCharCode(0xDC00);
          const hiFollowedByA = String.fromCharCode(0xD800, 0x0041);
          const revPair = String.fromCharCode(0xDC00, 0xD800);
          const validPair = String.fromCodePoint(0x1F680);
          const samples = ['', 'hello world 123', 'café π Ω', '世界 × 10³', '🚀😀🎉', 'aé世🚀z'];
          let echoOk = true;
          for (let k = 3; k < process.argv.length; k++) {
            const me = await WebAssembly.compile(fs.readFileSync(process.argv[k]), opts);
            const ie = await WebAssembly.instantiate(me, imp);
            const echo = ie.exports.roundtrip_js_echo;
            for (const s of samples) {
              if (echo(s) !== s) echoOk = false;
            }
            if (echo(hi) !== '\\uFFFD' || echo(lo) !== '\\uFFFD' || echo(hiFollowedByA) !== '\\uFFFDA' || echo(revPair) !== '\\uFFFD\\uFFFD') {
              echoOk = false;
            }
          }
          console.log(JSON.stringify([
            fValid(''), fValid(hi), fBytes(hi),
            fValid(lo), fBytes(lo),
            fValid(hiFollowedByA), fValid(revPair),
            fValid(validPair), echoOk
          ]));
        })();
        """
        local out = readchomp(`$node -e $js $p1 $p2 $echo_paths`)
        rm(p1); rm(p2); foreach(rm, echo_paths)
        # 0xEFBFBD == 15712189; hiFollowedByA = 3 + 1 = 4 bytes; revPair = 3 + 3 = 6; validPair = 4
        @test out == "[0,3,15712189,3,15712189,4,6,4,true]"

        # Public API surface declared via Julia 1.11+ `public`
        for sym in (:compile, :compile_world, :check_subset, :ClosedWorld, :clear_ir_cache!,
                    :WasmExternRef, :WasmArray, :ImmutableWasmArray, :to_js_string, :from_js_string,
                    :EXT_METHOD_TABLE, :RejectionError, :OutsideSubset, :ProgramError,
                    :Entry, :Config, Symbol("@wasm_overlay"))
            @test Base.ispublic(WasmTarget, sym)
        end
    end

    @testset "P1-2: cross-process deterministic .wasm SHA-256" begin
        local proj = dirname(dirname(@__DIR__))
        local snippet = """
        using WasmTarget, SHA
        @noinline helper(x::Int64)::Int64 = x * Int64(3) + Int64(7)
        f(x::Int64)::Int64 = x < 0 ? throw(DomainError(x)) : helper(x)
        b = WasmTarget.compile(Entry(f, (Int64,)); config = Config(; optimize = true, ir_cache = true))
        println(bytes2hex(sha256(b)))
        """
        local julia_exe = Base.julia_cmd()
        local h1 = readchomp(`$julia_exe --startup-file=no --project=$proj -e $snippet`)
        local h2 = readchomp(`$julia_exe --startup-file=no --project=$proj -e $snippet`)
        @test length(h1) == 64 && h1 == h2
    end
end

end
