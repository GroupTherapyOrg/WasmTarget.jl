# Caller-declared host JS modules (`host_modules` on `WasmTarget.compile` / `check_subset`) and
# multi-export island interop: global mutable state, `@ccallable` exports, numeric + JS-string
# (`WasmExternRef` via `WasmTarget.to_js_string` / `WasmTarget.from_js_string`) host imports,
# and rejection of undeclared libraries.

module HostModulesTest

using Test
using WasmTarget

const W = WasmTarget

module NegCases
@noinline unknown_call(x::Int32)::Int32 = ccall((:foo, "unknown_lib"), Int32, (Int32,), x)
call_unknown(x::Int32)::Int32 = unknown_call(x)

@noinline dom_call(id::Int32, v::Int64)::Nothing = ccall((:set_count, "dom"), Cvoid, (Int32, Int64), id, v)
call_dom(id::Int32, v::Int64)::Nothing = dom_call(id, v)

@noinline sneak_internal(x::Int32)::Int32 = ccall((:sneak, "dart2wasm"), Int32, (Int32,), x)
call_sneak(x::Int32)::Int32 = sneak_internal(x)

@noinline dom_raw_string(id::Int32, s::String)::Nothing = ccall((:set_str, "dom"), Cvoid, (Int32, String), id, s)
call_raw_string(id::Int32)::Nothing = dom_raw_string(id, "hello")
end

module MiniIsland
import WasmTarget

mutable struct IslandState
    count::Int64
    label::String
end

const STATE = IslandState(Int64(0), "ready")
const _KEEP_EXPORTS = Ref(false)

# Host imports from caller-declared modules "dom" and "therapy"
@noinline dom_set_count(id::Int32, v::Int64)::Nothing =
    ccall((:set_count, "dom"), Cvoid, (Int32, Int64), id, v)
@noinline dom_set_text(id::Int32, text::WasmTarget.WasmExternRef)::Nothing =
    ccall((:set_text, "dom"), Cvoid, (Int32, WasmTarget.WasmExternRef), id, text)
@noinline dom_get_value(id::Int32)::WasmTarget.WasmExternRef =
    ccall((:get_value, "dom"), WasmTarget.WasmExternRef, (Int32,), id)
@noinline therapy_notify(id::Int32, weight::Float64)::Nothing =
    ccall((:notify, "therapy"), Cvoid, (Int32, Float64), id, weight)

Base.@ccallable function inc()::Int64
    @noinline
    STATE.count += Int64(1)
    STATE.label = "count=" * string(STATE.count)
    dom_set_count(Int32(1), STATE.count)
    dom_set_text(Int32(2), WasmTarget.to_js_string(STATE.label))
    return STATE.count
end

Base.@ccallable function dec()::Int64
    @noinline
    STATE.count -= Int64(1)
    STATE.label = "count=" * string(STATE.count)
    dom_set_count(Int32(1), STATE.count)
    dom_set_text(Int32(2), WasmTarget.to_js_string(STATE.label))
    return STATE.count
end

Base.@ccallable function on_input(id::Int32)::Int64
    @noinline
    local val = WasmTarget.from_js_string(dom_get_value(id))
    STATE.label = "hi:" * val
    dom_set_text(Int32(2), WasmTarget.to_js_string(STATE.label))
    return Int64(ncodeunits(STATE.label))
end

Base.@ccallable function get_count()::Int64
    @noinline
    return STATE.count
end

Base.@ccallable "get_label_len" function label_len()::Int64
    @noinline
    return Int64(ncodeunits(STATE.label))
end

function init()::Nothing
    dom_set_count(Int32(1), STATE.count)
    dom_set_text(Int32(2), WasmTarget.to_js_string(STATE.label))
    therapy_notify(Int32(1), 0.5)
    # Keep all @ccallable handlers reachable from the entry without executing them during init
    # (consume return values in a side-effecting call so Julia's DCE keeps pure @noinline getters)
    if _KEEP_EXPORTS[]
        local sink = inc() + dec() + on_input(Int32(0)) + get_count() + label_len()
        dom_set_count(Int32(-1), sink)
    end
    return nothing
end
end

const INPUT_UTF8 = "Therapy 🚀 café"

# Native Julia reference simulation of MiniIsland's state transitions and DOM events
function native_island_trace()
    local st = MiniIsland.IslandState(Int64(0), "ready")
    local log = String[]
    local push_count(id, v) = push!(log, "dom.set_count($id,$v)")
    local push_text(id, s) = push!(log, "dom.set_text($id,$s)")
    local push_notify(id, w) = push!(log, "therapy.notify($id,$w)")
    # init()
    push_count(1, st.count)
    push_text(2, st.label)
    push_notify(1, 0.5)
    local r0 = st.count
    # inc()
    st.count += 1; st.label = "count=" * string(st.count)
    push_count(1, st.count); push_text(2, st.label)
    local r1 = st.count
    # inc()
    st.count += 1; st.label = "count=" * string(st.count)
    push_count(1, st.count); push_text(2, st.label)
    local r2 = st.count
    # dec()
    st.count -= 1; st.label = "count=" * string(st.count)
    push_count(1, st.count); push_text(2, st.label)
    local r3 = st.count
    # get_count(), get_label_len()
    local r4 = st.count
    local r5 = Int64(ncodeunits(st.label))
    # on_input(3) where dom.get_value(3) == INPUT_UTF8 (1-, 2-, and 4-byte UTF-8 round-trip)
    push!(log, "dom.get_value(3)")
    st.label = "hi:" * INPUT_UTF8
    push_text(2, st.label)
    local r6 = Int64(ncodeunits(st.label))
    local r7 = Int64(ncodeunits(st.label))
    local r8 = st.count
    return (results = [r0, r1, r2, r3, r4, r5, r6, r7, r8], log = log)
end

function run_island_in_node(bytes::Vector{UInt8})
    local path = tempname() * ".wasm"
    write(path, bytes)
    try
        local script = """
        (async () => {
          const fs = require('fs');
          const buf = fs.readFileSync(process.argv[1]);
          const rawImports = WebAssembly.Module.imports(new WebAssembly.Module(buf)).map(x => x.module + '.' + x.name).sort();
          const m = await WebAssembly.compile(buf, { builtins: ['js-string'] });
          const hostImports = WebAssembly.Module.imports(m).map(x => x.module + '.' + x.name).sort();
          const log = [];
          const dart = {
            print: (s) => log.push('dart.print(' + String(s) + ')'),
            stackTraceGetCurrent: () => new Error().stack,
            stackTraceToString: (t) => String(t),
            stringFromAsciiBytes: () => '',
          };
          const dom = {
            set_count: (id, v) => log.push('dom.set_count(' + id + ',' + v.toString() + ')'),
            set_text: (id, s) => {
              if (typeof s !== 'string') throw new Error('expected JS string, got ' + typeof s);
              log.push('dom.set_text(' + id + ',' + s + ')');
            },
            get_value: (id) => {
              log.push('dom.get_value(' + id + ')');
              return id === 3 ? process.argv[2] : '';
            },
          };
          const therapy = {
            notify: (id, w) => log.push('therapy.notify(' + id + ',' + w + ')'),
          };
          const inst = await WebAssembly.instantiate(m, { dart, dom, therapy });
          const ex = inst.exports;
          const exportsList = Object.keys(ex).filter(k => typeof ex[k] === 'function').sort();
          ex.init();
          const r0 = ex.get_count();
          const r1 = ex.inc();
          const r2 = ex.inc();
          const r3 = ex.dec();
          const r4 = ex.get_count();
          const r5 = ex.get_label_len();
          const r6 = ex.on_input(3);
          const r7 = ex.get_label_len();
          const r8 = ex.get_count();
          const results = [r0, r1, r2, r3, r4, r5, r6, r7, r8].map(x => x.toString());
          console.log(JSON.stringify({ rawImports, hostImports, exports: exportsList, results, log }));
        })().catch(e => { console.error(e); process.exit(1); });
        """
        return readchomp(`node -e $script $path $INPUT_UTF8`)
    finally
        rm(path; force = true)
    end
end

rejection(f) = try; f(); nothing; catch e; e isa W.RejectionError ? e : rethrow(); end

@testset "host_modules: ClosedWorld and NirWorld thread caller-declared host modules" begin
    local cw = W.check_subset(NegCases.call_dom, (Int32, Int64), "host_modules", Base.get_world_counter();
                              host_modules = AbstractString["dom", SubString("canvas", 1:6)])
    @test cw.host_modules isa Vector{String} && cw.host_modules == ["dom", "canvas"]
    local nw = W.build_nir(cw, "host_modules")
    @test nw.host_modules isa Vector{String} && nw.host_modules == ["dom", "canvas"]
    local body = only(b for b in nw if b.ci.def.def.name === :dom_call)
    local fc = only(st for st in body.stmts if st isa W.NirForeignCall)
    @test W.nir_foreign_import(body, fc) === nothing
    local imp = W.nir_foreign_import(body, fc, nw.host_modules)
    @test imp !== nothing && (imp.lib, imp.name, imp.params, imp.rt) == ("dom", "set_count", Type[Int32, Int64], Nothing)
end

@testset "host_modules: negative cases still reject loudly" begin
    # undeclared library rejected even when other host_modules are declared
    local e1 = rejection(() -> W.compile(NegCases.call_unknown, (Int32,); host_modules = ["dom"]))
    @test e1 !== nothing && e1.rejection isa W.Unquarantined && occursin("foreign call", sprint(showerror, e1))
    # host library rejected when omitted from host_modules
    local e2 = rejection(() -> W.compile(NegCases.call_dom, (Int32, Int64)))
    @test e2 !== nothing && e2.rejection isa W.Unquarantined && occursin("foreign call", sprint(showerror, e2))
    # internal JS_INTEROP_LIBRARY ("dart2wasm") cannot be smuggled via host_modules
    local e3 = rejection(() -> W.compile(NegCases.call_sneak, (Int32,); host_modules = [W.JS_INTEROP_LIBRARY]))
    @test e3 !== nothing && e3.rejection isa W.ProgramError && occursin(W.JS_INTEROP_LIBRARY, sprint(showerror, e3))
    # Julia String has no raw Wasm boundary type (must cross as WasmExternRef via to_js_string / from_js_string)
    local e4 = rejection(() -> W.compile(NegCases.call_raw_string, (Int32,); host_modules = ["dom"]))
    @test e4 !== nothing && e4.rejection isa W.Unquarantined && occursin("no wasm boundary type", sprint(showerror, e4))
end

@testset "host_modules: mini-Therapy island with mutable state, multi-@ccallable exports, and UTF-8 JS string interop" begin
    local native = native_island_trace()
    local want_results = join(string.(native.results), ",")
    local want_log = join(native.log, "|")
    for opt in (false, true)
        local bytes = W.compile(MiniIsland.init, (); optimize = opt, host_modules = ["dom", "therapy"])
        local raw = run_island_in_node(bytes)
        # Parse JSON fields deterministically in Node (no JSON.jl dependency)
        local check_script = """
        const d = JSON.parse(process.argv[1]);
        console.log(d.rawImports.join(','));
        console.log(d.hostImports.join(','));
        console.log(d.exports.join(','));
        console.log(d.results.join(','));
        console.log(d.log.join('|'));
        """
        local lines = readlines(`node -e $check_script $raw`)
        @test length(lines) == 5
        local raw_imports_str, host_imports_str, exports_str, results_str, log_str = lines
        # Raw module imports include both caller-declared host modules and wasm:js-string builtins
        @test occursin("dom.set_count", raw_imports_str)
        @test occursin("dom.set_text", raw_imports_str)
        @test occursin("dom.get_value", raw_imports_str)
        @test occursin("therapy.notify", raw_imports_str)
        @test occursin("wasm:js-string.fromCharCodeArray", raw_imports_str)
        @test occursin("wasm:js-string.intoCharCodeArray", raw_imports_str)
        @test occursin("wasm:js-string.length", raw_imports_str)
        # With `{ builtins: ['js-string'] }`, the engine satisfies wasm:js-string natively
        @test !occursin("wasm:js-string", host_imports_str)
        @test occursin("dom.set_count", host_imports_str)
        @test occursin("therapy.notify", host_imports_str)
        @test exports_str == "dec,get_count,get_label_len,inc,init,on_input"
        @test results_str == want_results
        @test log_str == want_log
    end
end

module DualOverlayDemo
using WasmTarget: @wasm_overlay

const NATIVE_LOG = Ref{Float64}(0.0)

@noinline function draw_rect(x::Float64, y::Float64, w::Float64, h::Float64)::Float64
    NATIVE_LOG[] += x + y + w + h
    return w * h
end

@wasm_overlay @noinline function draw_rect(x::Float64, y::Float64, w::Float64, h::Float64)::Float64
    return ccall((:draw_rect, "canvas"), Float64, (Float64, Float64, Float64, Float64), x, y, w, h)
end

function render_scene(scale::Float64)::Float64
    return draw_rect(1.0, 2.0, 3.0 * scale, 4.0 * scale)
end
end

@testset "@wasm_overlay: exported public macro for dual native-CPU + WasmGC host ccall" begin
    @test Symbol("@wasm_overlay") in names(WasmTarget)
    # Native CPU runs the original Julia method untouched
    DualOverlayDemo.NATIVE_LOG[] = 0.0
    @test DualOverlayDemo.render_scene(2.0) == 48.0
    @test DualOverlayDemo.NATIVE_LOG[] == 17.0

    # WasmTarget compiles the overlaid ccall method cleanly for both optimize=false and optimize=true
    for opt in (false, true)
        local bytes = W.compile(DualOverlayDemo.render_scene, (Float64,); optimize = opt, host_modules = ["canvas"])
        local path = tempname() * ".wasm"
        write(path, bytes)
        try
            local script = """
            (async () => {
              const fs = require('fs');
              const buf = fs.readFileSync(process.argv[1]);
              const m = await WebAssembly.compile(buf, { builtins: ['js-string'] });
              const calls = [];
              const canvas = {
                draw_rect: (x, y, w, h) => {
                  calls.push([x, y, w, h]);
                  return w * h + 100.0;
                },
              };
              const inst = await WebAssembly.instantiate(m, { canvas });
              const res = inst.exports.render_scene(2.0);
              console.log(JSON.stringify({ res, calls }));
            })().catch(e => { console.error(e); process.exit(1); });
            """
            local out = readchomp(`node -e $script $path`)
            @test out == """{"res":148,"calls":[[1,2,6,8]]}"""
        finally
            rm(path; force = true)
        end
    end
end
end
