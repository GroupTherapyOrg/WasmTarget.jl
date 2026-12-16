# api/index.jl - Searchable API Reference for WasmTarget.jl.

let WT_API_FILTER_JS = """<script data-therapy-rerun>(function(){
  var input = document.getElementById('wt-api-filter');
  var countEl = document.getElementById('wt-api-filter-count');
  if (!input || input.dataset.bound) return;
  input.dataset.bound = '1';
  var entries = Array.prototype.slice.call(document.querySelectorAll('[data-api-entry]'));
  var sections = Array.prototype.slice.call(document.querySelectorAll('[data-api-section]'));
  function apply() {
    var q = (input.value || '').trim().toLowerCase();
    var shown = 0;
    entries.forEach(function(el) {
      var hay = (el.getAttribute('data-api-entry') || '').toLowerCase();
      var ok = !q || hay.indexOf(q) !== -1;
      el.style.display = ok ? '' : 'none';
      if (ok) shown++;
    });
    sections.forEach(function(sec) {
      var any = Array.prototype.some.call(sec.querySelectorAll('[data-api-entry]'), function(e){ return e.style.display !== 'none'; });
      sec.style.display = any ? '' : 'none';
    });
    if (countEl) countEl.textContent = shown + (shown === 1 ? ' symbol' : ' symbols');
    if (window.__wtToc && window.__wtToc.update) window.__wtToc.update();
  }
  input.addEventListener('input', apply);
})();</script>"""

    () -> begin
        c(s) = Code(:class => "wt-code", s)
        h2_cls = "wt-title text-2xl sm:text-3xl scroll-mt-24"

        api_entry(name, kind, desc_nodes, code = nothing; lang = "julia") = begin
            children = Any[
                Div(
                    :class => "wt-api-head",
                    H3(:class => "wt-api-name", name),
                    Span(:class => "wt-api-kind", kind),
                ),
                P(:class => "wt-body text-sm m-0", desc_nodes...),
            ]
            if code !== nothing
                push!(children, CodeBlock(code; lang = lang))
            end
            Div(
                Symbol("data-api-entry") => "$(name) $(kind)",
                :class => "wt-api-entry",
                children...,
            )
        end

        sections = [
            ("compilation", "Compilation"),
            ("reactant-webgpu", "Reactant & WebGPU"),
            ("simd128", "SIMD128 Vectors"),
            ("interop", "Host Interop"),
            ("overlays", "Overlays & Extensions"),
            ("diagnostics", "Diagnostics & Provenance"),
        ]

        PageWithTOC(
            sections,
            Div(
                :class => "max-w-3xl space-y-10",
                Div(
                    :class => "space-y-4",
                    P(:class => "wt-eyebrow", "Reference · WasmTarget.jl"),
                    H1(:class => "wt-display text-4xl sm:text-5xl", "API Reference"),
                    P(
                        :class => "wt-lede",
                        "Public compilation entry points, typed configuration, JavaScript interop helpers, method overlays, and verification diagnostics.",
                    ),
                ),

                # Sticky live filter input
                Div(
                    :class => "wt-search-bar flex items-center gap-3",
                    Input(
                        :id => "wt-api-filter",
                        :type => "search",
                        :placeholder => "Filter symbols by name or kind...",
                        Symbol("aria-label") => "Filter API symbols",
                        :class => "wt-search",
                    ),
                    Span(
                        :id => "wt-api-filter-count",
                        :class => "text-xs font-mono wt-muted shrink-0",
                        "27 symbols",
                    ),
                    RawHtml(WT_API_FILTER_JS),
                ),

                # Compilation
                Section(
                    Symbol("data-api-section") => "",
                    :id => "compilation",
                    :class => "space-y-2 pt-2",
                    H2(:class => h2_cls, "Compilation"),
                    api_entry(
                        "WasmTarget.compile(entries; config = Config()) / compile(f, argtypes; ...)",
                        "Function",
                        [
                            "Infers one or more entry callables at a pinned ",
                            c("world"),
                            " age, checks static dispatch with ",
                            c("Core.Compiler.TrimVerifier"),
                            ", writes validated WasmGC bytes, and optionally optimizes with ",
                            c("Binaryen_jll"),
                            " ",
                            c("wasm-opt"),
                            ". Returns ",
                            c("Vector{UInt8}"),
                            ".",
                        ],
                        """cfg = WasmTarget.Config(
    optimize = true,
    opt_level = :Os,
    exception_mode = :values,
    ir_cache = true,
    host_modules = String[],
)
bytes = WasmTarget.compile(WasmTarget.Entry(add, (Int32, Int32)); config = cfg)""",
                    ),
                    api_entry(
                        "WasmTarget.Entry(f, argtypes; name = ...)",
                        "Struct",
                        [
                            "Describes one exported entry function and its concrete argument type tuple. Pass a ",
                            c("Vector{Entry}"),
                            " to ",
                            c("WasmTarget.compile"),
                            " to compile multiple exported entry points into a single shared WasmGC module.",
                        ],
                        """entries = [
    WasmTarget.Entry(step_model, (Float64,); name = "step"),
    WasmTarget.Entry(reset_model, (); name = "reset"),
]
bytes = WasmTarget.compile(entries; config = WasmTarget.Config(ir_cache = true))""",
                    ),
                    api_entry(
                        "WasmTarget.Config(; host, optimize, opt_level, host_modules, world, trim_patches, pre_image_hooks, exception_mode, ir_cache, strip_names, unsafe_traps_never_happen)",
                        "Struct",
                        [
                            "Typed compilation options passed into ",
                            c("WasmTarget.compile"),
                            ". Supports ",
                            c("host"),
                            " (",
                            c(":standalone"),
                            " or ",
                            c(":js"),
                            "), ",
                            c("opt_level"),
                            " (",
                            c(":Os"),
                            ", ",
                            c(":Oz"),
                            ", ",
                            c(":O2"),
                            ", ",
                            c(":O3"),
                            "), ",
                            c("exception_mode"),
                            " (",
                            c(":values"),
                            ", ",
                            c(":control"),
                            ", ",
                            c(":none"),
                            "), ",
                            c("ir_cache = true"),
                            " for structural world-pinned IR caching, ",
                            c("strip_names = true"),
                            " to control Wasm debug name sections, and ",
                            c("unsafe_traps_never_happen = false"),
                            " for sound default optimization.",
                        ],
                    ),
                    api_entry(
                        "Base.@ccallable",
                        "Macro",
                        [
                            "Exports any reachable method under its declared symbol name alongside the entry function, matching ",
                            c("juliac"),
                            ". Duplicate export names raise ",
                            c("ProgramError"),
                            ".",
                        ],
                        """Base.@ccallable "custom_step" function step_kernel(x::Float64)::Float64
    return x * 0.5 + 1.0
end""",
                    ),
                    api_entry(
                        "WasmTarget.ClosedWorld",
                        "Struct",
                        [
                            "Verified compilation result returned by ",
                            c("check_subset"),
                            ". Stores the entry specializations, inferred method bodies, verifier diagnostics, call graph, pinned ",
                            c("world"),
                            " age, and allowed ",
                            c("host_modules"),
                            ".",
                        ],
                    ),
                ),

                # Reactant & WebGPU Bridge (Optional Weak Dependency)
                Section(
                    Symbol("data-api-section") => "",
                    :id => "reactant-webgpu",
                    :class => "space-y-2 pt-4",
                    H2(:class => h2_cls, "Reactant & WebGPU"),
                    api_entry(
                        "WasmTarget.lower_reactant(f, args...; backend = :wasm_simd, bake = ())",
                        "Function",
                        [
                            "Available when ",
                            c("Reactant.jl"),
                            " is loaded (via the optional ",
                            c("WasmTargetReactantExt"),
                            " extension). Traces ",
                            c("f(args...)"),
                            " to StableHLO MLIR and lowers it to pure trimmable Julia for ",
                            c(":wasm_gc"),
                            " (scalar) or ",
                            c(":wasm_simd"),
                            " (packed ",
                            c("WasmV128"),
                            " Lane-wise Float32 microkernels), or lowers it into WGSL WebGPU compute shaders for ",
                            c(":webgpu"),
                            ". Pass 1-based argument indices in ",
                            c("bake"),
                            " to fold trained model weights directly into module constants.",
                        ],
                        """using Reactant, Lux, WasmTarget

lowered = WasmTarget.lower_reactant(infer, x_sample, ps; backend = :wasm_simd, bake = (2,))
# lowered.julia_source contains pure WasmGC + SIMD128 Julia code""",
                    ),
                    api_entry(
                        "WasmTarget.compile_reactant(f, args...; backend = :wasm_simd, bake = (), config = Config(exception_mode = :none, opt_level = :O3))",
                        "Function",
                        [
                            "End-to-end compilation from ",
                            c("Reactant.jl"),
                            "-traced Julia (including ",
                            c("Lux.jl"),
                            ", ",
                            c("NNlib.jl"),
                            ", ",
                            c("Enzyme.jl"),
                            " reverse-mode and nested differentiation, ",
                            c("OrdinaryDiffEqTsit5"),
                            ", and ",
                            c("Optimisers.jl"),
                            ") directly to a ",
                            c("NamedTuple"),
                            " holding validated WasmGC bytes and ES module glue, or a minimal WasmGC orchestrator plus tiled WGSL compute shaders when ",
                            c("backend = :webgpu"),
                            ".",
                        ],
                        """# WasmGC + SIMD128 binary + ES module wrapper
art = WasmTarget.compile_reactant(infer, x_batch, ps; backend = :wasm_simd, bake = (2,))

# Browser WebGPU (tiled 16x16 WGSL GEMM + Conv2D + WasmGC orchestrator)
gpu = WasmTarget.compile_reactant(infer, x_batch, ps; backend = :webgpu, bake = (2,))""",
                    ),
                ),

                # SIMD128 Vector Primitives
                Section(
                    Symbol("data-api-section") => "",
                    :id => "simd128",
                    :class => "space-y-2 pt-4",
                    H2(:class => h2_cls, "SIMD128 Vectors"),
                    api_entry(
                        "WasmTarget.WasmV128",
                        "Struct",
                        [
                            "128-bit value type (",
                            c("v128"),
                            " in WebAssembly SIMD128) holding four ",
                            c("Float32"),
                            " lanes, two ",
                            c("Float64"),
                            " lanes, or four ",
                            c("Int32"),
                            " lanes with bit-exact native Julia CPU fallback and direct unboxed Wasm ",
                            c("v128"),
                            " lowering inside registers and ",
                            c("Vector{WasmV128}"),
                            " arrays.",
                        ],
                    ),
                    api_entry(
                        "WasmTarget.wasm_f32x4(a, b, c, d) / wasm_f32x4_splat(x) / wasm_f32x4_extract(v, lane) / wasm_f32x4_replace(v, lane, x)",
                        "Function",
                        [
                            "Constructs and unpacks Lane-wise ",
                            c("Float32"),
                            " SIMD vectors, lowering to ",
                            c("f32x4.splat"),
                            ", ",
                            c("f32x4.replace_lane"),
                            ", and ",
                            c("f32x4.extract_lane"),
                            ".",
                        ],
                    ),
                    api_entry(
                        "WasmTarget.wasm_f32x4_{add,sub,mul,div,min,max,abs,neg,sqrt,ceil,floor,sum}",
                        "Function",
                        [
                            "Lane-wise ",
                            c("f32x4"),
                            " arithmetic plus horizontal reduction (",
                            c("wasm_f32x4_sum"),
                            "), lowering directly to WebAssembly SIMD128 vector instructions.",
                        ],
                    ),
                    api_entry(
                        "WasmTarget.wasm_f64x2_{splat,add,sub,mul,div,min,max,abs,neg,sqrt,sum}",
                        "Function",
                        [
                            "2-wide ",
                            c("Float64"),
                            " SIMD128 vector arithmetic and horizontal sum.",
                        ],
                    ),
                    api_entry(
                        "WasmTarget.wasm_f32x4_{eq,ne,lt,gt,le,ge} / wasm_v128_{and,or,xor,not,bitselect}",
                        "Function",
                        [
                            "Lane-wise ",
                            c("f32x4"),
                            " comparisons and 128-bit bitwise vector operations including ",
                            c("v128.bitselect"),
                            " masks.",
                        ],
                    ),
                ),

                # Host Interop
                Section(
                    Symbol("data-api-section") => "",
                    :id => "interop",
                    :class => "space-y-2 pt-4",
                    H2(:class => h2_cls, "Host Interop"),
                    api_entry(
                        "WasmTarget.WasmExternRef",
                        "Primitive Type",
                        [
                            "Maps directly to WebAssembly ",
                            c("externref"),
                            ". Used in ",
                            c("ccall"),
                            " host-import signatures to pass JS strings, DOM handles, or host objects across the boundary.",
                        ],
                    ),
                    api_entry(
                        "WasmTarget.to_js_string(s::String) -> WasmExternRef",
                        "Function",
                        [
                            "Converts a Julia UTF-8 ",
                            c("String"),
                            " to a JavaScript string (",
                            c("WasmExternRef"),
                            ") via standard ",
                            c("wasm:js-string.fromCharCodeArray"),
                            ".",
                        ],
                        """js_str = WasmTarget.to_js_string("hello from WasmGC")""",
                    ),
                    api_entry(
                        "WasmTarget.from_js_string(s::WasmExternRef) -> String",
                        "Function",
                        [
                            "Converts a host JavaScript string (",
                            c("WasmExternRef"),
                            ") back into a Julia UTF-8 ",
                            c("String"),
                            " via ",
                            c("wasm:js-string.length"),
                            " and ",
                            c("wasm:js-string.intoCharCodeArray"),
                            ".",
                        ],
                        """jl_str = WasmTarget.from_js_string(raw_extern_ref)""",
                    ),
                    api_entry(
                        "WasmTarget.WasmArray{T} / ImmutableWasmArray{T}",
                        "Primitive Type",
                        [
                            "Typed WasmGC array primitives backing ",
                            c("Vector{T}"),
                            ", ",
                            c("String"),
                            " (",
                            c("WasmArray{WasmI8}"),
                            "), and ",
                            c("wasm:js-string"),
                            " UTF-16 buffers.",
                        ],
                    ),
                    api_entry(
                        "WasmTarget.linear_mem_ensure!(byte_len::Int32) / linear_mem_byte_length()",
                        "Function",
                        [
                            "Grows the lazily exported module linear ",
                            c("\"memory\""),
                            " in 64 KiB pages to hold at least ",
                            c("byte_len"),
                            " bytes (",
                            c("0 <= byte_len <= Int32(32767 * 65536)"),
                            ", trapping on negative, overflow, or failed ",
                            c("memory.grow"),
                            ") and returns current byte capacity. ",
                            c("linear_mem_byte_length()"),
                            " queries current byte capacity via ",
                            c("memory.size"),
                            ".",
                        ],
                    ),
                    api_entry(
                        "WasmTarget.linear_mem_store_{f32,f64,i32,i64,u16,u8}! / linear_mem_load_{f32,f64,i32,i64,u16,u8}",
                        "Function",
                        [
                            "Little-endian IEEE-754 and integer scalar reads and writes at a 32-bit byte offset in module linear memory, lowering directly to Wasm ",
                            c("load"),
                            " and ",
                            c("store"),
                            " instructions with bit-exact native Julia parity.",
                        ],
                    ),
                    api_entry(
                        "WasmTarget.linear_mem_fill_u8!(byte_off::Int32, val::UInt8, len::Int32)",
                        "Function",
                        [
                            "Fills ",
                            c("len"),
                            " bytes starting at ",
                            c("byte_off"),
                            " with ",
                            c("val"),
                            ", lowering directly to WebAssembly ",
                            c("memory.fill"),
                            ".",
                        ],
                    ),
                    api_entry(
                        "WasmTarget.linear_mem_copy_{f32,i32,u8}!(dst_off::Int32, src::Vector{T}, count::Int32)",
                        "Function",
                        [
                            "Copies ",
                            c("count"),
                            " elements from a Julia ",
                            c("Vector{Float32}"),
                            ", ",
                            c("Vector{Int32}"),
                            ", or ",
                            c("Vector{UInt8}"),
                            " into module linear memory starting at ",
                            c("dst_off"),
                            " with zero host FFI crossings.",
                        ],
                    ),
                ),

                # Overlays & Extensions
                Section(
                    Symbol("data-api-section") => "",
                    :id => "overlays",
                    :class => "space-y-2 pt-4",
                    H2(:class => h2_cls, "Overlays & Extensions"),
                    api_entry(
                        "WasmTarget.@wasm_overlay",
                        "Macro",
                        [
                            "Public macro registering a Wasm-only method overlay in ",
                            c("WasmTarget.EXT_METHOD_TABLE"),
                            ". Native CPU execution keeps calling the original method, keeping package extensions General-registry safe with zero ",
                            c("Base"),
                            " mutation.",
                        ],
                        """WasmTarget.@wasm_overlay @noinline function my_op(x::Float64)::Int64
    return ccall((:my_op, "my_host"), Int64, (Float64,), x)
end""",
                    ),
                    api_entry(
                        "WasmTarget.EXT_METHOD_TABLE",
                        "MethodTable",
                        [
                            "Extension overlay method table populated by ",
                            c("WasmTarget.@wasm_overlay"),
                            ". Consulted above ",
                            c("WasmTarget.METHOD_TABLE"),
                            " and ",
                            c("Base"),
                            " during WasmGC inference.",
                        ],
                    ),
                    api_entry(
                        "WasmTarget.METHOD_TABLE",
                        "MethodTable",
                        [
                            "Built-in compiler overlay table holding WasmTarget's core pure-Julia replacements for ",
                            c("Base"),
                            " and standard library primitives.",
                        ],
                    ),
                    api_entry(
                        "WasmTarget.check_subset(entries, at, world; standalone=true, host_modules=String[], trim_patches=true, exception_mode=:values, ir_cache=false)",
                        "Function",
                        [
                            "Runs type inference and ",
                            c("Core.Compiler.TrimVerifier"),
                            " without emitting Wasm bytes, returning a verified ",
                            c("ClosedWorld"),
                            " or throwing ",
                            c("RejectionError"),
                            ".",
                        ],
                    ),
                ),

                # Diagnostics & Provenance
                Section(
                    Symbol("data-api-section") => "",
                    :id => "diagnostics",
                    :class => "space-y-2 pt-4",
                    H2(:class => h2_cls, "Diagnostics & Provenance"),
                    api_entry(
                        "WasmTarget.RejectionError",
                        "Exception",
                        [
                            "Top-level compilation error carrying the failure reason (",
                            c("OutsideSubset"),
                            ", ",
                            c("ProgramError"),
                            ", or ",
                            c("InvalidModule"),
                            ") together with the offending call site location.",
                        ],
                    ),
                    api_entry(
                        "WasmTarget.OutsideSubset / WasmTarget.TrimError",
                        "Struct",
                        [
                            "Lists every error reported by ",
                            c("Core.Compiler.TrimVerifier"),
                            " in order, including the exact ",
                            c("CallMissing"),
                            " / ",
                            c("CCallableMissing"),
                            " cause, call stack, and root-cause provenance hints.",
                        ],
                    ),
                    api_entry(
                        "Provenance Root-Cause Hints",
                        "Diagnostic",
                        [
                            "When a dynamic dispatch fails verification, WasmTarget walks SSA def-use chains back through abstract struct fields, non-constant globals, abstract ",
                            c("Vector{Any}"),
                            " containers, ",
                            c("NamedTuple"),
                            " / ",
                            c("Base.Pairs"),
                            " kwargs, and closure captures to point directly at the source line that introduced ",
                            c("Any"),
                            ".",
                        ],
                    ),
                ),
            ),
        )
    end
end
