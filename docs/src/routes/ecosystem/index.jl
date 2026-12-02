# ecosystem/index.jl - GroupTherapyOrg WebAssembly stack and compatibility benchmarks.

() -> begin
    sec_cls = "wt-divider pt-12 space-y-5"
    h2_cls = "wt-title text-2xl sm:text-3xl scroll-mt-24"
    p(args...) = P(:class => "wt-body text-[15.5px]", args...)
    c(s) = Code(:class => "wt-code", s)

    sections = [
        ("family", "GroupTherapy Stack"),
        ("web-benchmarks", "Web UI Benchmarks"),
        ("package-coverage", "Julia Package Compatibility"),
        ("footprint", "Binary Footprint & Runtime"),
    ]

    PageWithTOC(
        sections,
        Div(
            :class => "max-w-3xl space-y-12",
            Div(
                :class => "space-y-4",
                P(:class => "wt-eyebrow", "Ecosystem · GroupTherapyOrg"),
                H1(:class => "wt-display text-4xl sm:text-5xl", "Ecosystem & Benchmarks"),
                P(
                    :class => "wt-lede",
                    "WasmTarget.jl is the shared WasmGC compiler behind GroupTherapyOrg web apps, browser plotting, and client-side Julia notebooks.",
                ),
            ),

            # 01 GroupTherapy Stack
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "family", :class => h2_cls, "The GroupTherapyOrg WebAssembly Family"),
                ),
                p(
                    "Each package builds on WasmTarget.jl through standard ",
                    c("host_modules"),
                    " and ",
                    c("WasmTarget.METHOD_TABLE"),
                    " overlays without custom compiler plugins:",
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
                                Td("Pure-Julia WasmGC compiler built on Julia 1.12 and 1.13."),
                            ),
                            Tr(
                                Td(A(:href => "https://github.com/GroupTherapyOrg/Therapy.jl", :target => "_blank", :class => "wt-link", "Therapy.jl")),
                                Td(c("v0.3.0")),
                                Td(c("\"dom\""), ", ", c("\"for_fns\"")),
                                Td("SSR and fine-grained reactive @island web framework."),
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
                                Td("Self-contained browser Wasm exports of reactive Julia notebooks."),
                            ),
                        ),
                    ),
                ),
            ),

            # 02 Web UI Benchmarks
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "web-benchmarks", :class => h2_cls, "Web UI Benchmarks (js-framework-benchmark)"),
                ),
                p(
                    "Standard ",
                    c("js-framework-benchmark"),
                    " workload measuring Therapy.jl islands compiled with WasmTarget.jl, using integer ",
                    c("\"dom\""),
                    " element handles and ",
                    c("wasm:js-string"),
                    " text updates. Published measurements will populate below as benchmark runs complete.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Benchmark Operation"), Th("Workload"), Th("WasmGC + Therapy.jl"), Th("Status"))),
                        Tbody(
                            Tr(Td("Create rows"), Td("1,000 keyed rows"), Td("In progress"), Td(Span(:class => "wt-badge", "Benchmarking"))),
                            Tr(Td("Replace all rows"), Td("1,000 keyed rows"), Td("In progress"), Td(Span(:class => "wt-badge", "Benchmarking"))),
                            Tr(Td("Partial update"), Td("Every 10th row"), Td("In progress"), Td(Span(:class => "wt-badge", "Benchmarking"))),
                            Tr(Td("Select row"), Td("Highlight active row"), Td("In progress"), Td(Span(:class => "wt-badge", "Benchmarking"))),
                            Tr(Td("Swap rows"), Td("Swap row 2 and 999"), Td("In progress"), Td(Span(:class => "wt-badge", "Benchmarking"))),
                            Tr(Td("Remove row"), Td("Delete single row"), Td("In progress"), Td(Span(:class => "wt-badge", "Benchmarking"))),
                            Tr(Td("Clear rows"), Td("Empty 1,000 rows"), Td("In progress"), Td(Span(:class => "wt-badge", "Benchmarking"))),
                        ),
                    ),
                ),
            ),

            # 03 Julia Package & Stdlib Coverage
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "package-coverage", :class => h2_cls, "Julia Stdlib & Package Compatibility"),
                ),
                p(
                    "Tracking end-to-end compilation and native-vs-WasmGC test parity across Julia Base, standard libraries, and scientific computing packages.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Domain / Package"), Th("Representative Kernels"), Th("Notes"), Th("Status"))),
                        Tbody(
                            Tr(
                                Td(c("Base"), " (1.12 & 1.13)"),
                                Td("Numerics, UTF-8 String, Array, Dict, IdDict, Tuple, Exceptions"),
                                Td("Built-in WasmTarget.METHOD_TABLE overlays"),
                                Td(Span(:class => "wt-badge", "Verified")),
                            ),
                            Tr(
                                Td(c("Statistics"), " / ", c("Random")),
                                Td("mean, std, var, Xoshiro RNG, sampling"),
                                Td("Pure-Julia standard library code"),
                                Td(Span(:class => "wt-badge", "In progress")),
                            ),
                            Tr(
                                Td(c("LinearAlgebra")),
                                Td("dot, norm, matmul, LU / Cholesky decompositions"),
                                Td("Pure-Julia BLAS-free fallback paths"),
                                Td(Span(:class => "wt-badge", "In progress")),
                            ),
                            Tr(
                                Td(c("StaticArrays"), " / ", c("ForwardDiff")),
                                Td("SVector, SMatrix, Dual automatic differentiation"),
                                Td("Fixed-size arrays and dual numbers"),
                                Td(Span(:class => "wt-badge", "In progress")),
                            ),
                            Tr(
                                Td(c("SciML"), " / ", c("SimpleDiffEq")),
                                Td("ODEProblem, SimpleRK4, GPUTsit5, GPURodas5P"),
                                Td("Static parameter tuples and SVector states"),
                                Td(Span(:class => "wt-badge", "In progress")),
                            ),
                            Tr(
                                Td(c("JuMP"), " / Optimization"),
                                Td("Model construction and pure-Julia solver kernels"),
                                Td("Static dispatch and trimmability testing"),
                                Td(Span(:class => "wt-badge", "In progress")),
                            ),
                        ),
                    ),
                ),
            ),

            # 04 Binary Footprint & Runtime
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "footprint", :class => h2_cls, "Binary Footprint & Zero-Runtime Design"),
                ),
                p(
                    "Because WasmTarget.jl compiles directly to native WasmGC structs and arrays and relies on the garbage collector built into V8, SpiderMonkey, and JavaScriptCore, compiled modules never bundle a linear-memory allocator, libjulia, or an LLVM runtime image.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Property"), Th("WasmTarget.jl v0.6"), Th("Why It Matters"))),
                        Tbody(
                            Tr(Td("Package dependencies"), Td(c("Binaryen_jll"), " only"), Td("Single-package install with fast precompilation and offline CI support.")),
                            Tr(Td("LLVM Wasm backend"), Td("None"), Td("Compiles straight from Julia typed code with a pure-Julia WasmGC encoder.")),
                            Tr(Td("Custom GC runtime"), Td("None"), Td("Uses native browser and Node.js 26+ WasmGC garbage collection.")),
                            Tr(Td("String interop"), Td(c("wasm:js-string")), Td("Direct engine builtin conversion without linear-memory scratch buffers.")),
                        ),
                    ),
                ),
            ),
        ),
    )
end
