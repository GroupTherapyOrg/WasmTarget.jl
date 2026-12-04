# index.jl - WasmTarget.jl homepage.

let ECOSYSTEM_TRACKS = [
        (
            tag = "SciML & Automatic Differentiation",
            title = "Selected ODE, linear, and nonlinear solvers",
            body = "Tested workloads cover OrdinaryDiffEq (Tsit5, Vern7, stiff Rodas5P), host-lowered ModelingToolkit ODEs, LinearSolve (LU, QR, GMRES), NonlinearSolve (NewtonRaphson, TrustRegion), and ForwardDiff with zero C BLAS or LAPACK libraries. Callbacks, SDEs, and in-Wasm symbolic lowering remain unverified.",
            href = "/support/#sciml-data",
        ),
        (
            tag = "Image & Signal Processing",
            title = "Tested Images.jl kernels and pure-Julia FFTL",
            body = "Tested workloads cover spatial filtering, bilinear resize, morphology, Canny edges, Otsu thresholding, SSIM, ColorTypes conversions, and pure-Julia FFTL 1D/2D/3D FFT, rFFT, and DCT without FFTW. Disk image codecs (PNG/JPEG) and GPU arrays are outside scope.",
            href = "/support/#images-signal",
        ),
        (
            tag = "Standard Libraries & Browser Stack",
            title = "Tested stdlib subsets plus reactive web and plotting",
            body = "Pure-Julia overlays cover dense real LinearAlgebra, SparseMatrixCSC multiply, Statistics, Xoshiro RNG, @sprintf, TOML.parse, and folded Logging alongside Therapy.jl islands, WasmMakie.jl Canvas2D plots, and Snapshot.jl notebooks.",
            href = "/ecosystem/",
        ),
    ],
    PILLARS = [
        (
            num = "01",
            title = "Static Verification & Exact Provenance",
            summary = "Infers each entry point at a fixed world age and checks static dispatch before emitting code. Rejections pinpoint the exact abstract type, non-const global, tainted foldable helper, or unported foreign call with full source frames.",
            href = "/architecture/",
        ),
        (
            num = "02",
            title = "Zero C Libraries, Zero JSPI, Zero Base Mutation",
            summary = "Layered method tables keep standard library and ecosystem overlays isolated from global Julia Base. Compiled modules run across browsers and Node.js with native garbage collection and no JavaScript Promise Integration.",
            href = "/interop/",
        ),
        (
            num = "03",
            title = "Multi-Entry Modules, Exception Modes & IR Caching",
            summary = "Compile multiple entry points into one module with typed Config options, choose :values, :control, or :none exception handling to cut binary size by 60% to 98%, and reuse cached IR across builds.",
            href = "/api/",
        ),
        (
            num = "04",
            title = "Formally Checked & Differentially Verified",
            summary = "Core compiler invariants are backed by TLA+ formal specifications checked with TLC, construction-locked Charter checks, Supposition.jl fuzzing, and bit-exact differential tests against native Julia.",
            href = "/architecture/#verification",
        ),
    ],
    JULIA_SNIPPET = """using WasmTarget, OrdinaryDiffEqTsit5

function lorenz_final(rho::Float64)::Float64
    function lorenz!(du, u, p, t)
        du[1] = 10.0 * (u[2] - u[1])
        du[2] = u[1] * (rho - u[3]) - u[2]
        du[3] = u[1] * u[2] - (8.0 / 3.0) * u[3]
        return nothing
    end
    prob = ODEProblem(lorenz!, [1.0, 0.0, 0.0], (0.0, 1.0))
    sol = solve(prob, Tsit5(); reltol = 1e-6, abstol = 1e-8)
    return sol.u[end][1]
end

# Zero C libraries, zero JSPI, bit-exact against native Julia
cfg = WasmTarget.Config(; exception_mode = :none, ir_cache = true)
bytes = WasmTarget.compile(
    [WasmTarget.Entry(lorenz_final, (Float64,))];
    config = cfg,
)""",
    WAT_SNIPPET = """;; Typed WasmGC structs & arrays, no custom GC runtime
(type \$Body (struct
  (field \$mass f64)
  (field \$vx   f64)
  (field \$vy   f64)))

(type \$BodyArr (array (mut (ref null \$Body))))

(func (export "lorenz_final") (param \$rho f64) (result f64)
  ;; Pure-Julia Tsit5 tableau, adaptive step control, and
  ;; WasmGC Array{Float64, 1} state managed natively by
  ;; V8, SpiderMonkey, or JavaScriptCore.
  ;; Zero linear-memory allocator, zero libjulia, zero JSPI.
  ...)

;; Early rejection when a dynamic type slips in:
;; Provenance (origin of abstract type):
;;   - non-const global `Main.my_param` :: Any at %3 (@ app.jl:12)
;;   - unspecialized Type parameter `T` (use `::Type{T} where {T}`)"""

    () -> begin
        Div(
            :class => "space-y-20 sm:space-y-24",
            # Calm, architectural hero: clean typography, plain prose lede, 3 actions
            Section(
                :class => "max-w-3xl space-y-6 pt-4 sm:pt-8",
                P(
                    :class => "wt-eyebrow",
                    "Pure Julia compiler for WebAssembly GC",
                ),
                H1(
                    :class => "wt-display text-4xl sm:text-6xl lg:text-[4rem]",
                    "Compile Julia directly to ",
                    Span(:class => "wt-accent", "WebAssembly GC"),
                ),
                P(
                    :class => "wt-lede max-w-2xl",
                    "Compile statically typed, trim-verified Julia, from selected SciML solvers and image kernels to reactive browser components, into standalone WebAssembly GC modules. Pure Julia with no LLVM WebAssembly backend, no custom garbage collector, and differential verification against native Julia.",
                ),
                Div(
                    :class => "flex flex-wrap items-center gap-3 pt-2",
                    A(
                        :href => docs_href("/getting-started/"),
                        :class => "wt-btn wt-btn-primary",
                        "Get Started",
                    ),
                    A(
                        :href => docs_href("/support/"),
                        :class => "wt-btn",
                        "Ecosystem Support",
                    ),
                    A(
                        :href => docs_href("/showcase/"),
                        :class => "wt-btn",
                        "Live Showcase",
                    ),
                    A(
                        :href => docs_href("/api/"),
                        :class => "wt-btn",
                        "API Reference",
                    ),
                ),
            ),

            # Ecosystem Coverage Spotlight: SciML, Images.jl, Stdlibs + Browser Stack
            Section(
                :class => "wt-divider pt-14 space-y-8",
                Div(
                    :class => "space-y-2 max-w-2xl",
                    P(:class => "wt-eyebrow", "Tested Ecosystem Workloads"),
                    H2(
                        :class => "wt-title text-2xl sm:text-3xl",
                        "Selected scientific Julia workloads, verified in WebAssembly",
                    ),
                    P(
                        :class => "wt-body text-[15px] m-0",
                        "Tested package workloads compile through pure-Julia method overlays without mutating Base or bundling C libraries. The support matrix tracks both the exact kernels verified bit-for-bit against native Julia and what remains unverified. ",
                        A(
                            :href => docs_href("/support/"),
                            :class => "wt-link",
                            "See the support matrix",
                        ),
                        ".",
                    ),
                ),
                Div(
                    :class => "grid grid-cols-1 md:grid-cols-3 gap-x-10 gap-y-8",
                    [
                        A(
                            :href => docs_href(t.href),
                            :class => "group block border-t border-[var(--hairline)] pt-5 space-y-2 no-underline",
                            P(:class => "text-xs font-mono uppercase tracking-wider text-[var(--accent)] m-0", t.tag),
                            H3(
                                :class => "wt-title text-lg group-hover:text-[var(--accent)] transition-colors",
                                t.title,
                            ),
                            P(:class => "wt-body text-[14.5px] m-0", t.body),
                        )
                        for t in ECOSYSTEM_TRACKS
                    ]...,
                ),
            ),

            # Side-by-side Julia -> WasmGC spotlight
            Section(
                :class => "wt-divider pt-14 space-y-6",
                Div(
                    :class => "space-y-2 max-w-2xl",
                    H2(
                        :class => "wt-title text-2xl sm:text-3xl",
                        "Idiomatic Julia in. Validated WasmGC out.",
                    ),
                    P(
                        :class => "wt-body text-[15px] m-0",
                        "Julia structs, arrays, tuples, cyclic constants, and closures compile straight to WebAssembly GC heap types. When code falls outside the static subset, provenance tracing names the exact origin before code generation begins.",
                    ),
                ),
                Div(
                    :class => "grid grid-cols-1 lg:grid-cols-2 gap-4",
                    CodePanel("Julia Source", "lorenz_sciml.jl", JULIA_SNIPPET; lang = "julia"),
                    CodePanel("WasmGC Output & Provenance", "wasm-opt -Os", WAT_SNIPPET; lang = "text"),
                ),
            ),

            # Live compiled WasmGC + WasmMakie interactive spotlight
            Section(
                :class => "wt-divider pt-14 space-y-6",
                Div(
                    :class => "space-y-2 max-w-2xl",
                    H2(
                        :class => "wt-title text-2xl sm:text-3xl",
                        "Live 3D numerical simulation in WebAssembly",
                    ),
                    P(
                        :class => "wt-body text-[15px] m-0",
                        "Adjust sigma, rho, or t_end below. Unmodified OrdinaryDiffEqTsit5.Tsit5() and StaticArrays solve the Lorenz system live inside WebAssembly GC and draw both the 3D Axis3 attractor and 2D time series to Canvas2D via WasmMakie. ",
                        A(
                            :href => docs_href("/showcase/"),
                            :class => "wt-link",
                            "Explore all live demos, including ImageFiltering, ImageBinarization, and FFTL",
                        ),
                        ".",
                    ),
                ),
                LorenzExplorer(),
            ),

            # Compilation Pipeline overview
            Section(
                :class => "wt-divider pt-14 space-y-6",
                Div(
                    :class => "max-w-2xl space-y-2",
                    H2(:class => "wt-title text-2xl sm:text-3xl", "Six-stage compilation pipeline"),
                    P(
                        :class => "wt-body text-[15px] m-0",
                        "WasmTarget.jl uses Julia's own compiler frontend, verifies static dispatch before generating code, validates every emitted instruction, and optimizes binaries with Binaryen wasm-opt. ",
                        A(
                            :href => docs_href("/architecture/"),
                            :class => "wt-link",
                            "Read the architecture",
                        ),
                        ".",
                    ),
                ),
                PipelineDiagram(),
            ),

            # Four flat hairline-divided compiler pillars
            Section(
                :class => "wt-divider pt-14 space-y-8",
                Div(
                    :class => "max-w-2xl space-y-2",
                    H2(:class => "wt-title text-2xl sm:text-3xl", "Engineering pillars"),
                    P(
                        :class => "wt-body text-[15px] m-0",
                        "Built for predictable static compilation, clean host extensibility, and verified output from Julia source to WebAssembly bytes.",
                    ),
                ),
                Div(
                    :class => "grid grid-cols-1 md:grid-cols-2 gap-x-12 gap-y-10",
                    [
                        A(
                            :href => docs_href(p.href),
                            :class =>
                                "group block border-t border-[var(--hairline)] pt-5 space-y-2 no-underline",
                            Div(
                                :class => "flex items-center justify-between gap-3",
                                Span(:class => "wt-step-num", p.num),
                                Span(
                                    :class =>
                                        "text-xs font-mono wt-muted group-hover:text-[var(--text)] transition-colors",
                                    "Read ->",
                                ),
                            ),
                            H3(
                                :class =>
                                    "wt-title text-xl group-hover:text-[var(--accent)] transition-colors",
                                p.title,
                            ),
                            P(:class => "wt-body text-[15px] m-0", p.summary),
                        )
                        for p in PILLARS
                    ]...,
                ),
            ),
        )
    end
end
