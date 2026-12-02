# interop/index.jl - Host modules, method overlays, wasm:js-string, and Therapy/WasmMakie case studies.

() -> begin
    sec_cls = "wt-divider pt-12 space-y-5"
    h2_cls = "wt-title text-2xl sm:text-3xl scroll-mt-24"
    p(args...) = P(:class => "wt-body text-[15.5px]", args...)
    c(s) = Code(:class => "wt-code", s)

    sections = [
        ("overview", "Interop Model"),
        ("host-modules", "Declaring Host Modules"),
        ("overlays", "Overlay Extensibility"),
        ("js-strings", "wasm:js-string Builtins"),
        ("therapy-pattern", "Case Study: Therapy.jl"),
        ("wasmmakie-pattern", "Case Study: WasmMakie.jl"),
    ]

    PageWithTOC(
        sections,
        Div(
            :class => "max-w-3xl space-y-12",
            Div(
                :class => "space-y-4",
                P(:class => "wt-eyebrow", "Extensibility · Zero Compiler Forks"),
                H1(:class => "wt-display text-4xl sm:text-5xl", "Host Interop & Overlays"),
                P(
                    :class => "wt-lede",
                    "Extend WasmTarget.jl to any host capability (DOM, Canvas2D, WebAudio, WebGPU, or custom Node.js bindings) using typed ",
                    c("ccall"),
                    " imports, ",
                    c("host_modules"),
                    ", ",
                    c("Base.Experimental.@overlay WasmTarget.METHOD_TABLE"),
                    ", and standard ",
                    c("wasm:js-string"),
                    " builtins.",
                ),
            ),

            # 01 Overview
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "overview", :class => h2_cls, "Zero-Import Core, Explicit Host Capabilities"),
                ),
                p(
                    "Pure numeric Julia code compiles to standalone WasmGC modules with zero imports. When a package needs browser or host services, WasmTarget.jl keeps the boundary explicit and type-checked across three composable primitives:",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Mechanism"), Th("Role"), Th("Boundary Cost"))),
                        Tbody(
                            Tr(
                                Td(c("host_modules")),
                                Td("Whitelists foreign call module names (for example \"dom\" or \"canvas2d\") lowered directly to Wasm import entries."),
                                Td("Direct Wasm call"),
                            ),
                            Tr(
                                Td(c("WasmTarget.METHOD_TABLE")),
                                Td("Lets packages swap native Julia host stubs for WasmGC ccall bodies only during WasmTarget.compile."),
                                Td("Zero runtime dispatch"),
                            ),
                            Tr(
                                Td(c("to_js_string"), " / ", c("from_js_string")),
                                Td("Converts between Julia UTF-8 String and JS WasmExternRef using standard wasm:js-string builtins."),
                                Td("Zero linear-memory buffer"),
                            ),
                        ),
                    ),
                ),
            ),

            # 02 Host Modules
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "host-modules", :class => h2_cls, "Declaring Typed Host Imports"),
                ),
                p(
                    "Any ",
                    c("@noinline"),
                    " function whose body executes ",
                    c("ccall((:op, \"mod\"), Ret, (Args...), args...)"),
                    " lowers directly to a typed WebAssembly import when ",
                    c("\"mod\""),
                    " is passed in ",
                    c("host_modules"),
                    ".",
                ),
                Div(
                    :class => "grid grid-cols-1 lg:grid-cols-2 gap-4 items-stretch",
                    CodePanel(
                        "Julia Import Stub",
                        "host_modules = [\"env_log\"]",
                        """using WasmTarget

@noinline function log_value(tag::WasmTarget.WasmExternRef, x::Float64)::Nothing
    ccall((:log_value, "env_log"), Cvoid, (WasmTarget.WasmExternRef, Float64), tag, x)
end

function report(x::Float64)::Float64
    y = sin(x) * exp(-0.25 * x)
    log_value(WasmTarget.to_js_string("result"), y)
    return y
end

bytes = WasmTarget.compile(report, (Float64,); host_modules = ["env_log"])""";
                        lang = "julia",
                    ),
                    CodePanel(
                        "Browser / Node Host",
                        "WebAssembly.instantiate",
                        """const imports = {
  env_log: {
    log_value(tag, x) {
      console.log(tag, x);
    },
  },
};

const { instance } = await WebAssembly.instantiate(
  bytes,
  imports,
  { builtins: ["js-string"] }
);

instance.exports.report(1.5);""";
                        lang = "javascript",
                    ),
                ),
            ),

            # 03 Overlay Extensibility
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "overlays", :class => h2_cls, "Method Overlays via WasmTarget.METHOD_TABLE"),
                ),
                p(
                    "Packages rarely want host ",
                    c("ccall"),
                    " stubs to run natively on Julia (where ",
                    c("dlopen(\"canvas2d\")"),
                    " does not exist). Instead, a package defines a safe native method for SSR, testing, or signal analysis, and registers a Wasm-only override in ",
                    c("WasmTarget.METHOD_TABLE"),
                    " via ",
                    c("Base.Experimental.@overlay"),
                    ".",
                ),
                CodeBlock(
                    """const _HOST_SINK = Ref{Int64}(0)

# Native Julia execution (unit tests, SSR, signal discovery)
@noinline function draw_line(x1::Float64, y1::Float64, x2::Float64, y2::Float64)::Int64
    _HOST_SINK[] = Int64(0)
    return Int64(0)
end

# Consulted exclusively by WasmInterpreter during WasmTarget.compile
Base.Experimental.@overlay WasmTarget.METHOD_TABLE @noinline function draw_line(
    x1::Float64,
    y1::Float64,
    x2::Float64,
    y2::Float64,
)::Int64
    return ccall(
        (:draw_line, "canvas2d"),
        Int64,
        (Float64, Float64, Float64, Float64),
        x1,
        y1,
        x2,
        y2,
    )
end""";
                    lang = "julia",
                ),
                p(
                    "Because ",
                    c("WasmInterpreter"),
                    " layers ",
                    c("WasmTarget.METHOD_TABLE"),
                    " on top of ",
                    c("Base"),
                    " at compilation time, the overlay never mutates native Julia dispatch and requires zero compiler forks inside WasmTarget.jl.",
                ),
            ),

            # 04 wasm:js-string Builtins
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "js-strings", :class => h2_cls, "Zero-Copy String Crossing with wasm:js-string"),
                ),
                p(
                    "Inside WasmGC, Julia ",
                    c("String"),
                    " values are backed by ",
                    c("WasmArray{WasmI8}"),
                    " UTF-8 byte arrays. To cross strings to or from JavaScript without allocating a linear memory heap, WasmTarget.jl provides ",
                    c("WasmTarget.to_js_string(::String)"),
                    " and ",
                    c("WasmTarget.from_js_string(::WasmExternRef)"),
                    ", lowered directly to standard WebAssembly ",
                    c("wasm:js-string"),
                    " builtins (",
                    c("fromCharCodeArray"),
                    ", ",
                    c("length"),
                    ", ",
                    c("intoCharCodeArray"),
                    ").",
                ),
                CodeBlock(
                    """# Julia -> JS string (returns WasmExternRef)
js_label = WasmTarget.to_js_string("x = " * string(val))

# JS -> Julia UTF-8 String (accepts WasmExternRef)
jl_input = WasmTarget.from_js_string(raw_js_str)""";
                    lang = "julia",
                ),
                p(
                    "Instantiate modules that cross strings with ",
                    c("{ builtins: [\"js-string\"] }"),
                    " in browsers and Node.js 26+.",
                ),
            ),

            # 05 Case Study: Therapy.jl
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "therapy-pattern", :class => h2_cls, "Case Study: Therapy.jl Reactive DOM Bridge"),
                ),
                p(
                    "Therapy.jl v0.3 compiles every ",
                    c("@island"),
                    " component into a standalone WasmGC module importing a compact ",
                    c("\"dom\""),
                    " host module. DOM elements and ",
                    c("DocumentFragment"),
                    " slots are indexed once at hydration time by integer hydration key (",
                    c("hk::Int32"),
                    "), avoiding per-update ",
                    c("querySelector"),
                    " calls and raw ",
                    c("externref"),
                    " globals.",
                ),
                CodeBlock(
                    """# From Therapy.jl src/Compiler/DOMBridge.jl
@noinline _wasm_dom_set_text_i64(hk::Int32, v::Int64)::Nothing = ccall(
    (:set_text_i64, "dom"),
    Cvoid,
    (Int32, Int64),
    hk,
    v,
)

@noinline _wasm_dom_set_text_str(hk::Int32, s::WasmTarget.WasmExternRef)::Nothing = ccall(
    (:set_text_str, "dom"),
    Cvoid,
    (Int32, WasmTarget.WasmExternRef),
    hk,
    s,
)

# Reactive string update inside a compiled @island effect
_wasm_dom_set_text_str(Int32(hk), WasmTarget.to_js_string(new_val))""";
                    lang = "julia",
                ),
            ),

            # 06 Case Study: WasmMakie.jl
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "wasmmakie-pattern", :class => h2_cls, "Case Study: WasmMakie.jl 72-Op Canvas2D Surface"),
                ),
                p(
                    "WasmMakie.jl v0.2 generates all 72 Canvas2D host operations from a single ",
                    c("CANVAS_OPS"),
                    " declaration table. Every operation emits three synchronized artifacts: a native Julia no-op stub plus a ",
                    c("WasmTarget.METHOD_TABLE"),
                    " overlay lowering to ",
                    c("ccall((:op, \"canvas2d\"), ...)"),
                    ", host metadata (",
                    c("import_specs()"),
                    "), and the canonical JS import factory (",
                    c("js_glue()"),
                    ").",
                ),
                CodeBlock(
                    """# From WasmMakie.jl src/ops.jl (generated for all 72 Canvas2D ops)
for op in CANVAS_OPS
    fname = Symbol(:canvas_, op.name)
    # 1. Native host-safe stub (SSR, signal analysis, RecordingCtx tests)
    @eval @noinline function \$fname(\$(argexprs...))::\$(op.ret)
        _WASM_HOST_SINK[] = Int64(0)
        return \$zero_val
    end
    # 2. WasmGC overlay lowering directly to the "canvas2d" host module
    @eval Base.Experimental.@overlay WasmTarget.METHOD_TABLE @noinline function \$fname(
        \$(argexprs...),
    )::\$(op.ret)
        return ccall((\$op_sym, "canvas2d"), \$(op.ret), \$argtypes_tuple, \$(argnames...))
    end
end""";
                    lang = "julia",
                ),
                p(
                    "Dual contexts (",
                    c("RecordingCtx"),
                    " on the Julia host vs. ",
                    c("WasmCtx"),
                    " inside compiled WasmGC) let the exact same Makie plotting code emit build-time HTML command streams or run live at 60fps inside a Therapy ",
                    c("@island"),
                    ".",
                ),
            ),
        ),
    )
end
