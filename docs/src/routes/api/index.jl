# api/index.jl - Searchable API Reference for WasmTarget.jl v0.6.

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
            ("interop", "Host Interop"),
            ("overlays", "Overlays & World"),
            ("diagnostics", "Diagnostics & Errors"),
        ]

        PageWithTOC(
            sections,
            Div(
                :class => "max-w-3xl space-y-10",
                Div(
                    :class => "space-y-4",
                    P(:class => "wt-eyebrow", "Reference · WasmTarget v0.6"),
                    H1(:class => "wt-display text-4xl sm:text-5xl", "API Reference"),
                    P(
                        :class => "wt-lede",
                        "Public compilation entry points, host interop types, overlay hooks, and located verification errors.",
                    ),
                ),

                # Sticky live filter input (no gimmicky kbd prose)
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
                        "11 symbols",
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
                        "WasmTarget.compile(f, argtypes; optimize=true, world=..., host_modules=String[])",
                        "Function",
                        [
                            "Infer ",
                            c("f"),
                            " at ",
                            c("argtypes"),
                            " inside a single pinned ",
                            c("world"),
                            ", verify static trimmability with ",
                            c("Core.Compiler.TrimVerifier"),
                            ", emit validated WasmGC bytes, and optionally optimize via ",
                            c("Binaryen_jll"),
                            " ",
                            c("wasm-opt"),
                            ". Returns ",
                            c("Vector{UInt8}"),
                            ".",
                        ],
                        """bytes = WasmTarget.compile(
    add,
    (Int32, Int32);
    optimize = true,
    world = Base.get_world_counter(),
    host_modules = String[],
)""",
                    ),
                    api_entry(
                        "Base.@ccallable",
                        "Macro",
                        [
                            "Exports any reachable method in the closed world under its declared symbol name alongside the entry function, matching ",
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
                            "Verified closed-world typestate produced by ",
                            c("check_subset"),
                            ". Holds the entry ",
                            c("MethodInstance"),
                            ", inferred ",
                            c("codeinfos"),
                            ", verifier warnings (",
                            c("notes"),
                            "), parent call graph, pinned ",
                            c("world"),
                            ", reached runtime ports, ",
                            c("standalone"),
                            " flag, and caller ",
                            c("host_modules"),
                            ".",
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
                            "Low-level typed representation of WasmGC arrays used internally for ",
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
                ),

                # Overlays & World
                Section(
                    Symbol("data-api-section") => "",
                    :id => "overlays",
                    :class => "space-y-2 pt-4",
                    H2(:class => h2_cls, "Overlays & World"),
                    api_entry(
                        "WasmTarget.METHOD_TABLE",
                        "MethodTable",
                        [
                            "Overlay method table consulted by ",
                            c("WasmInterpreter"),
                            " on top of ",
                            c("Base"),
                            ". Packages attach Wasm-specific lowerings using ",
                            c("Base.Experimental.@overlay WasmTarget.METHOD_TABLE"),
                            " without affecting native Julia execution.",
                        ],
                        """Base.Experimental.@overlay WasmTarget.METHOD_TABLE @noinline function my_op(
    x::Float64,
)::Int64
    return ccall((:my_op, "my_host"), Int64, (Float64,), x)
end""",
                    ),
                    api_entry(
                        "WasmTarget.check_subset(f, argtypes, at, world; standalone=true, host_modules=String[])",
                        "Function",
                        [
                            "Runs closed-world inference and ",
                            c("Core.Compiler.TrimVerifier"),
                            " without emitting Wasm bytes, returning a verified ",
                            c("ClosedWorld"),
                            " or throwing ",
                            c("RejectionError"),
                            ".",
                        ],
                    ),
                ),

                # Diagnostics & Errors
                Section(
                    Symbol("data-api-section") => "",
                    :id => "diagnostics",
                    :class => "space-y-2 pt-4",
                    H2(:class => h2_cls, "Diagnostics & Errors"),
                    api_entry(
                        "WasmTarget.RejectionError",
                        "Exception",
                        [
                            "Top-level located compilation error wrapping a closed-sum reason (",
                            c("OutsideSubset"),
                            ", ",
                            c("ProgramError"),
                            ", ",
                            c("InvalidModule"),
                            ", or internal fault) together with the call site location.",
                        ],
                    ),
                    api_entry(
                        "WasmTarget.OutsideSubset / WasmTarget.TrimError",
                        "Struct",
                        [
                            "Carries every error reported by ",
                            c("Core.Compiler.TrimVerifier"),
                            " in order, preserving Julia's ",
                            c("CallMissing"),
                            " / ",
                            c("CCallableMissing"),
                            " cause and innermost-first ",
                            c("StackFrame"),
                            " chain.",
                        ],
                    ),
                ),
            ),
        )
    end
end
