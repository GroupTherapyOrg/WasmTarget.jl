# ecosystem/index.jl - GroupTherapyOrg WebAssembly stack and Track A / Track B benchmark tables.

() -> begin
    sec_cls = "wt-divider pt-12 space-y-5"
    h2_cls = "wt-title text-2xl sm:text-3xl scroll-mt-24"
    p(args...) = P(:class => "wt-body text-[15.5px]", args...)
    c(s) = Code(:class => "wt-code", s)

    sections = [
        ("family", "GroupTherapy Stack"),
        ("track-a", "Web UI Benchmarks (Track A)"),
        ("track-b", "Julia Ecosystem Coverage (Track B)"),
        ("footprint", "Binary Footprint & Runtime"),
    ]

    PageWithTOC(
        sections,
        Div(
            :class => "max-w-3xl space-y-12",
            Div(
                :class => "space-y-4",
                P(:class => "wt-eyebrow", "Ecosystem & Telemetry · v0.6 / v0.7"),
                H1(:class => "wt-display text-4xl sm:text-5xl", "Ecosystem & Benchmarks"),
                P(
                    :class => "wt-lede",
                    "WasmTarget.jl is the shared WasmGC compiler foundation for GroupTherapyOrg web apps, plotting, and client-side notebooks, with structured benchmark tables tracking web UI reactivity and Julia package coverage.",
                ),
            ),

            # 01 GroupTherapy Stack
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "family", :class => h2_cls, "The GroupTherapyOrg WebAssembly Family"),
                ),
                p(
                    "Each layer builds on WasmTarget.jl through standard ",
                    c("host_modules"),
                    " and ",
                    c("WasmTarget.METHOD_TABLE"),
                    " overlays without requiring custom compiler hooks:",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Package"), Th("Version"), Th("Host Surface"), Th("Role"))),
                        Tbody(
                            Tr(
                                Td(A(:href => "https://github.com/GroupTherapyOrg/WasmTarget.jl", :target => "_blank", :class => "wt-link", "WasmTarget.jl")),
                                Td(c("v0.6.0")),
                                Td(c("wasm:js-string")),
                                Td("Closed-world Julia-to-WasmGC compiler over Julia 1.12/1.13 typed IR."),
                            ),
                            Tr(
                                Td(A(:href => "https://github.com/GroupTherapyOrg/Therapy.jl", :target => "_blank", :class => "wt-link", "Therapy.jl")),
                                Td(c("v0.3.0")),
                                Td(c("\"dom\""), ", ", c("\"for_fns\"")),
                                Td("SSR + fine-grained SolidJS-style reactive @island web framework."),
                            ),
                            Tr(
                                Td(A(:href => "https://github.com/GroupTherapyOrg/WasmMakie.jl", :target => "_blank", :class => "wt-link", "WasmMakie.jl")),
                                Td(c("v0.2.0")),
                                Td(c("\"canvas2d\""), " (72 ops)"),
                                Td("Makie-compatible plotting compiled directly to browser Canvas2D."),
                            ),
                            Tr(
                                Td(A(:href => "https://github.com/GroupTherapyOrg/Snapshot.jl", :target => "_blank", :class => "wt-link", "Snapshot.jl")),
                                Td(c("v0.2")),
                                Td("Therapy + WasmMakie"),
                                Td("Self-contained client-side Wasm exports of reactive Julia notebooks."),
                            ),
                        ),
                    ),
                ),
            ),

            # 02 Track A: js-framework-benchmark
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "track-a", :class => h2_cls, "Web UI Benchmarks (js-framework-benchmark)"),
                ),
                p(
                    "Standard Krause ",
                    c("js-framework-benchmark"),
                    " workload measuring Therapy.jl v0.3 islands compiled by WasmTarget.jl v0.6/v0.7 (using ",
                    c("\"dom\""),
                    " integer hydration keys and ",
                    c("wasm:js-string"),
                    " zero-copy text updates). This table is structured for direct Track A telemetry updates.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Benchmark Operation"), Th("Workload"), Th("WasmGC + Therapy.jl"), Th("Status"))),
                        Tbody(
                            Tr(Td("Create rows"), Td("1,000 keyed rows"), Td(c("pending Track A")), Td(Span(:class => "wt-badge", "Track A slot"))),
                            Tr(Td("Replace all rows"), Td("1,000 keyed rows"), Td(c("pending Track A")), Td(Span(:class => "wt-badge", "Track A slot"))),
                            Tr(Td("Partial update"), Td("Every 10th row"), Td(c("pending Track A")), Td(Span(:class => "wt-badge", "Track A slot"))),
                            Tr(Td("Select row"), Td("Highlight active row"), Td(c("pending Track A")), Td(Span(:class => "wt-badge", "Track A slot"))),
                            Tr(Td("Swap rows"), Td("Swap row 2 and 999"), Td(c("pending Track A")), Td(Span(:class => "wt-badge", "Track A slot"))),
                            Tr(Td("Remove row"), Td("Delete single row"), Td(c("pending Track A")), Td(Span(:class => "wt-badge", "Track A slot"))),
                            Tr(Td("Clear rows"), Td("Empty 1,000 rows"), Td(c("pending Track A")), Td(Span(:class => "wt-badge", "Track A slot"))),
                        ),
                    ),
                ),
            ),

            # 03 Track B: stdlib / SciML / JuMP Coverage
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "track-b", :class => h2_cls, "Julia Package & Stdlib Compatibility (Track B)"),
                ),
                p(
                    "Tracking end-to-end closed-world compilation and bit-exact native-vs-WasmGC parity across Julia Base, stdlibs, and scientific computing packages. Structured for direct Track B matrix updates.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Domain / Package"), Th("Representative Kernels"), Th("Overlay / Notes"), Th("Status"))),
                        Tbody(
                            Tr(
                                Td(c("Base"), " (1.12 & 1.13)"),
                                Td("Numerics, UTF-8 String, Array, Dict, IdDict, Tuple, Exceptions"),
                                Td("Built-in WasmTarget.METHOD_TABLE patches"),
                                Td(Span(:class => "wt-badge", "Verified")),
                            ),
                            Tr(
                                Td(c("Statistics"), " / ", c("Random")),
                                Td("mean, std, var, Xoshiro RNG, sampling"),
                                Td("Pure-Julia stdlib lowering"),
                                Td(Span(:class => "wt-badge", "Track B slot")),
                            ),
                            Tr(
                                Td(c("LinearAlgebra")),
                                Td("dot, norm, matmul, LU / Cholesky decompositions"),
                                Td("Pure-Julia BLAS-free fallback paths"),
                                Td(Span(:class => "wt-badge", "Track B slot")),
                            ),
                            Tr(
                                Td(c("StaticArrays"), " / ", c("ForwardDiff")),
                                Td("SVector, SMatrix, Dual automatic differentiation"),
                                Td("Concrete type-intersection preservation"),
                                Td(Span(:class => "wt-badge", "Track B slot")),
                            ),
                            Tr(
                                Td(c("SciML"), " / ", c("SimpleDiffEq")),
                                Td("ODEProblem, SimpleRK4, GPUTsit5, GPURodas5P"),
                                Td("Static parameter tuples & SVector states"),
                                Td(Span(:class => "wt-badge", "Track B slot")),
                            ),
                            Tr(
                                Td(c("JuMP"), " / Optimization"),
                                Td("Model construction & pure-Julia solver kernels"),
                                Td("Closed-world trimmability audit"),
                                Td(Span(:class => "wt-badge", "Track B slot")),
                            ),
                        ),
                    ),
                ),
            ),

            # 04 Binary Footprint & Runtime
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "footprint", :class => h2_cls, "Binary Footprint & Zero-Runtime Architecture"),
                ),
                p(
                    "Because WasmTarget.jl emits native WasmGC structs and arrays directly and delegates GC to V8, SpiderMonkey, or JavaScriptCore, compiled modules never bundle a linear-memory allocator, libjulia, or an LLVM runtime image.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Property"), Th("WasmTarget.jl v0.6"), Th("Why It Matters"))),
                        Tbody(
                            Tr(Td("Package dependencies"), Td(c("Binaryen_jll"), " only"), Td("Single-package install with fast precompilation and offline CI support.")),
                            Tr(Td("LLVM Wasm backend"), Td("None"), Td("Compiles straight from Julia typed IR through a pure-Julia WasmBuilder.")),
                            Tr(Td("Custom GC runtime"), Td("None"), Td("Uses native browser & Node 26+ WasmGC garbage collection.")),
                            Tr(Td("String interop"), Td(c("wasm:js-string")), Td("Direct engine builtin conversion without linear-memory scratch heaps.")),
                        ),
                    ),
                ),
            ),
        ),
    )
end
