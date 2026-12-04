# ecosystem/index.jl - GroupTherapyOrg WebAssembly stack and verified package ecosystem.

() -> begin
    sec_cls = "wt-divider pt-12 space-y-5"
    h2_cls = "wt-title text-2xl sm:text-3xl scroll-mt-24"
    p(args...) = P(:class => "wt-body text-[15.5px]", args...)
    c(s) = Code(:class => "wt-code", s)
    ok(label = "Verified") = Span(:class => "wt-status wt-status-ok", label)

    sections = [
        ("family", "GroupTherapy Stack"),
        ("package-coverage", "Verified Julia Ecosystem"),
        ("extensions", "General-Safe Overlays"),
        ("footprint", "Binary Footprint & Runtime"),
    ]

    PageWithTOC(
        sections,
        Div(
            :class => "max-w-3xl space-y-12",
            Div(
                :class => "space-y-4",
                P(:class => "wt-eyebrow", "Ecosystem · GroupTherapyOrg"),
                H1(:class => "wt-display text-4xl sm:text-5xl", "Ecosystem & Compatibility"),
                P(
                    :class => "wt-lede",
                    "WasmTarget.jl compiles the Julia scientific ecosystem and powers the GroupTherapyOrg browser stack from one shared WasmGC compiler.",
                ),
            ),

            # 01 GroupTherapy Stack
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "family", :class => h2_cls, "The GroupTherapyOrg Browser Stack"),
                ),
                p(
                    "Each browser package builds on WasmTarget.jl through typed ",
                    c("host_modules"),
                    " and ",
                    c("WasmTarget.@wasm_overlay"),
                    " without custom compiler forks or plugins:",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Package"), Th("Host Surface"), Th("Role"))),
                        Tbody(
                            Tr(
                                Td(A(:href => "https://github.com/GroupTherapyOrg/WasmTarget.jl", :target => "_blank", :class => "wt-link", "WasmTarget.jl")),
                                Td(c("wasm:js-string")),
                                Td("Pure-Julia WasmGC compiler built directly on Julia type inference and TrimVerifier."),
                            ),
                            Tr(
                                Td(A(:href => "https://github.com/GroupTherapyOrg/Therapy.jl", :target => "_blank", :class => "wt-link", "Therapy.jl")),
                                Td(c("\"dom\""), ", ", c("\"for_fns\"")),
                                Td("Server-side rendering and fine-grained reactive ", c("@island"), " web framework compiling client components to WasmGC."),
                            ),
                            Tr(
                                Td(A(:href => "https://github.com/GroupTherapyOrg/WasmMakie.jl", :target => "_blank", :class => "wt-link", "WasmMakie.jl")),
                                Td(c("\"canvas2d\""), " (72 ops)"),
                                Td("Makie-compatible 2D and 3D (", c("Axis3"), ") interactive plotting compiled directly to browser Canvas2D."),
                            ),
                            Tr(
                                Td(A(:href => "https://github.com/GroupTherapyOrg/Snapshot.jl", :target => "_blank", :class => "wt-link", "Snapshot.jl")),
                                Td("Therapy + WasmMakie"),
                                Td("Exports reactive Pluto notebooks into self-contained HTML + WasmGC pages with zero backend servers."),
                            ),
                        ),
                    ),
                ),
            ),

            # 02 Verified Julia Package & Stdlib Ecosystem
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "package-coverage", :class => h2_cls, "Verified Julia Package Ecosystem"),
                ),
                p(
                    "Every domain below is verified in our automated native-versus-WasmGC differential testbed. See the full ",
                    A(:href => docs_href("/support/"), :class => "wt-link", "Ecosystem Support Matrix"),
                    " for per-package tips and concrete-type examples.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Domain / Package"), Th("Verified Kernels"), Th("Status"))),
                        Tbody(
                            Tr(
                                Td(c("Base")),
                                Td("Numerics, UTF-8 String, multi-dim Array, Dict, IdDict, cyclic structs, Tuple, Exceptions"),
                                Td(ok()),
                            ),
                            Tr(
                                Td(c("LinearAlgebra"), " & ", c("SparseArrays")),
                                Td("Pure-Julia dot, norm, matmul, lu, qr, cholesky, det, eigvals, svd, and SparseMatrixCSC ops"),
                                Td(ok()),
                            ),
                            Tr(
                                Td(c("Statistics"), ", ", c("Random"), ", ", c("Printf"), ", ", c("Dates"), ", ", c("TOML"), ", ", c("Logging")),
                                Td("mean/std/var/median/quantile, Xoshiro RNG, @sprintf, calendar math, TOML.parse, logging sinks"),
                                Td(ok()),
                            ),
                            Tr(
                                Td(c("SciML"), " (10 / 10 differential suite)"),
                                Td("OrdinaryDiffEq (Tsit5, Vern7, Rodas5P), ModelingToolkit symbolic ODEs, LinearSolve, NonlinearSolve"),
                                Td(ok()),
                            ),
                            Tr(
                                Td(c("StaticArrays"), " & ", c("ForwardDiff")),
                                Td("SVector/SMatrix linear algebra plus dual-number derivative, gradient, jacobian, and hessian"),
                                Td(ok()),
                            ),
                            Tr(
                                Td(c("Images.jl"), " (15 / 15 differential suite)"),
                                Td("imfilter (Gaussian, Sobel), imresize, otsu_threshold, morphology, Gray/RGB/HSV/Lab color types"),
                                Td(ok()),
                            ),
                            Tr(
                                Td(c("FFTL.jl")),
                                Td("Pure-Julia 1D/2D/3D complex fft/ifft, real rfft/irfft, and orthonormal dct/idct without FFTW"),
                                Td(ok()),
                            ),
                            Tr(
                                Td(c("StatsBase"), " & ", c("Interpolations")),
                                Td("Histograms, zscore, autocor, countmap, sampling, and linear interpolation"),
                                Td(ok()),
                            ),
                        ),
                    ),
                ),
            ),

            # 03 General-Safe Package Extensions
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "extensions", :class => h2_cls, "General-Safe Package Extensions"),
                ),
                p(
                    "Packages never need to commit type piracy or mutate ",
                    c("Base"),
                    " to support WebAssembly. ",
                    c("WasmTarget.@wasm_overlay"),
                    " registers Wasm-only replacements in ",
                    c("WasmTarget.EXT_METHOD_TABLE"),
                    ", which is consulted only during WasmGC compilation while native CPU Julia keeps calling the original BLAS, C, or host implementation untouched.",
                ),
                CodeBlock(
                    """module MyPackageWasmExt

using MyPackage, WasmTarget

WasmTarget.@wasm_overlay function MyPackage.fast_kernel(x::Matrix{Float64})
    # Pure-Julia fallback compiled only when targeting WasmGC.
    # Native Julia continues to call MyPackage.fast_kernel unchanged.
    return MyPackage._generic_kernel(x)
end

end""";
                    lang = "julia",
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
                        Thead(Tr(Th("Property"), Th("WasmTarget.jl"), Th("Why It Matters"))),
                        Tbody(
                            Tr(Td("Package dependencies"), Td(c("Binaryen_jll"), " only"), Td("Single-package install with fast precompilation and offline CI support.")),
                            Tr(Td("LLVM Wasm backend"), Td("None"), Td("Compiles straight from Julia typed code with a pure-Julia WasmGC encoder.")),
                            Tr(Td("Custom GC runtime"), Td("None"), Td("Uses native browser and Node.js 26+ WasmGC garbage collection.")),
                            Tr(Td("Incremental IR cache"), Td(c("Config(ir_cache = true)")), Td("Caches validated world-pinned IR across rebuilds for multi-island apps and notebooks.")),
                            Tr(Td("Exception modes"), Td(c(":values"), ", ", c(":control"), ", ", c(":none")), Td("Choose full Julia exception payloads, payload-free control traps, or zero-EH minimal binaries.")),
                            Tr(Td("String interop"), Td(c("wasm:js-string")), Td("Direct engine builtin conversion without linear-memory scratch buffers.")),
                        ),
                    ),
                ),
            ),
        ),
    )
end
