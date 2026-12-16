# index.jl - WasmTarget.jl homepage.

let ECOSYSTEM_TRACKS = [
        (
            tag = "SciML, Lux & Reactant",
            title = "Differential equations, neural networks, and automatic differentiation",
            body = "Tested workloads cover OrdinaryDiffEq (Tsit5, Vern7, stiff Rodas5P), LinearSolve, NonlinearSolve, ForwardDiff, and the optional Reactant.jl extension for Lux.jl models, NNlib convolutions, Enzyme reverse-mode differentiation, and Optimisers.jl targeting WasmGC, SIMD128, and WebGPU.",
            href = "/ecosystem/",
        ),
        (
            tag = "Image & Signal Processing",
            title = "Tested Images.jl kernels and pure-Julia FFTL",
            body = "Tested workloads cover spatial filtering, bilinear resize, morphology, Canny edges, Otsu thresholding, SSIM, ColorTypes conversions, and pure-Julia FFTL 1D, 2D, and 3D FFT, rFFT, and DCT without FFTW.",
            href = "/support/#images-signal",
        ),
        (
            tag = "Standard Libraries & Browser Stack",
            title = "Tested standard libraries plus reactive web and plotting",
            body = "Pure-Julia overlays cover dense real LinearAlgebra, SparseMatrixCSC multiply, Statistics, Xoshiro random number generation, @sprintf, TOML.parse, and folded Logging alongside Therapy.jl islands, WasmMakie.jl Canvas2D plots, and Snapshot.jl notebooks.",
            href = "/ecosystem/",
        ),
    ],
    PILLARS = [
        (
            num = "01",
            title = "Static Verification & Exact Provenance",
            summary = "Infers each entry point at a fixed world age and checks static dispatch before emitting code. Rejections pinpoint the exact abstract type, non-constant global, tainted helper, or unported foreign call with full source frames.",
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
            title = "WasmGC, SIMD128 & WebGPU from One Pipeline",
            summary = "Compile scalar WasmGC structs, 128-bit SIMD vector kernels (WasmV128), and Reactant-traced WGSL WebGPU compute shaders directly from plain Julia with optional parameter baking and Binaryen optimization.",
            href = "/api/",
        ),
        (
            num = "04",
            title = "Formally Checked & Differentially Verified",
            summary = "Core compiler invariants are backed by TLA+ formal specifications checked with TLC, construction-locked Charter checks, Supposition.jl fuzzing, and differential tests verified compared with native Julia.",
            href = "/architecture/#verification",
        ),
    ],
    REACTANT_JULIA_SNIPPET = """using Reactant, Lux, Enzyme, OrdinaryDiffEqTsit5, Optimisers, WasmTarget

nn = Lux.Chain(Lux.Dense(1 => 8, tanh), Lux.Dense(8 => 1))
ps0, st0 = Lux.setup(Xoshiro(42), nn)
st_nn = Lux.testmode(st0)

function ude_rhs(u, p, t)
    force, _ = nn(u[1:1, :], p.nn, st_nn)
    zeta, w0 = sum(p.zeta), sum(p.w0)
    return vcat(u[2:2, :], (-2.0f0 * zeta * w0) .* u[2:2, :] .+ force)
end

function ude_loss(p_nn, u_batch, y_next, zeta, w0)
    prob = ODEProblem(ude_rhs, u_batch, (0.0f0, 0.15f0), (nn = p_nn, zeta = zeta, w0 = w0))
    integ = init(prob, Tsit5(); dt = 0.15f0, adaptive = false, dense = false,
                 calck = false, save_everystep = false, unstable_check = (dt,u,p,t) -> false)
    step!(integ, 0.15f0, true)
    return sum(abs2, integ.u .- y_next) / Float32(length(y_next))
end

function train_step(ps, opt_s, u_b, y_n, zeta, w0)
    dp = Enzyme.make_zero(ps)
    _, loss = Enzyme.autodiff(
        Enzyme.set_runtime_activity(Enzyme.ReverseWithPrimal), ude_loss,
        Enzyme.Active, Enzyme.Duplicated(ps, dp),
        Enzyme.Const(u_b), Enzyme.Const(y_n), Enzyme.Const(zeta), Enzyme.Const(w0),
    )
    opt_new, ps_new = Optimisers.update(_rebuild_opt(opt_s), ps, dp)
    return (loss, ps_new, _extract_opt(opt_new))
end

# Direct compilation to 31.7 KB WasmGC + SIMD128 (or backend = :webgpu for WGSL)
art = WasmTarget.compile_reactant(
    train_step, ps0, opt_s0, u_batch, y_next, Float32[0.12f0], Float32[3.0f0];
    backend = :wasm_simd,
)""",
    WEBGPU_SNIPPET = """using Reactant, Lux, WasmTarget

# Same Lux model compiles to scalar WasmGC, SIMD128, or browser WebGPU
cnn = Lux.Chain(
    Lux.Conv((3, 3), 3 => 16, relu; pad = 1),
    Lux.MaxPool((2, 2)),
    Lux.Conv((3, 3), 16 => 32, relu; pad = 1),
    Lux.MaxPool((2, 2)),
    Lux.FlattenLayer(),
    Lux.Dense(512 => 10),
)
ps, st = Lux.setup(Xoshiro(1), cnn)
st_test = Lux.testmode(st)
infer(x, p) = first(cnn(x, p, st_test))

# Bake trained weights and emit WasmGC + 128-bit SIMD (f32x4)
wasm_art = WasmTarget.compile_reactant(infer, x_batch, ps; backend = :wasm_simd, bake = (2,))

# Or emit a 227-byte WasmGC orchestrator + tiled WGSL WebGPU compute shaders
gpu_art = WasmTarget.compile_reactant(infer, x_batch, ps; backend = :webgpu, bake = (2,))
# Measured on Apple M4 Metal-3: 0.40 ms GPU compute vs 0.77 ms native Julia CPU"""

    () -> begin
        c(s) = Code(:class => "wt-code", s)

        Div(
            :class => "space-y-20 sm:space-y-24",
            # Calm, architectural hero
            Section(
                :class => "max-w-3xl space-y-6 pt-4 sm:pt-8",
                P(
                    :class => "wt-eyebrow",
                    "Pure Julia compiler for WebAssembly GC, SIMD128, and WebGPU",
                ),
                H1(
                    :class => "wt-display text-4xl sm:text-6xl lg:text-[4rem]",
                    "Compile Julia directly to ",
                    Span(:class => "wt-accent", "WebAssembly GC"),
                ),
                P(
                    :class => "wt-lede max-w-2xl",
                    "Compile statically typed Julia, from SciML differential equation solvers and Reactant-traced Lux neural networks to image kernels and reactive web apps, into standalone WebAssembly GC, 128-bit SIMD, and WebGPU modules. Pure Julia with no LLVM WebAssembly backend, no custom garbage collector, and differential verification compared with native Julia.",
                ),
                Div(
                    :class => "flex flex-wrap items-center gap-3 pt-2",
                    A(
                        :href => docs_href("/getting-started/"),
                        :class => "wt-btn wt-btn-primary",
                        "Get Started",
                    ),
                    A(
                        :href => docs_href("/showcase/"),
                        :class => "wt-btn",
                        "Live Showcase",
                    ),
                    A(
                        :href => docs_href("/support/"),
                        :class => "wt-btn",
                        "Ecosystem Support",
                    ),
                    A(
                        :href => docs_href("/api/"),
                        :class => "wt-btn",
                        "API Reference",
                    ),
                ),
            ),

            # INITIAL VIEW OF WASMTARGET.JL IN ACTION: Live real-time SciML UDE training
            Section(
                :class => "wt-divider pt-12 space-y-6",
                Div(
                    :class => "space-y-2 max-w-3xl",
                    P(:class => "wt-eyebrow", "Live in Your Browser · Real-Time SciML Training"),
                    H2(
                        :class => "wt-title text-2xl sm:text-3xl",
                        "Watch an untrained Lux neural network learn nonlinear physics live",
                    ),
                    P(
                        :class => "wt-body text-[15px] m-0",
                        "Right below, a ",
                        c("Lux.jl"),
                        " neural network starts from untrained weights and learns the hidden restoring force of a large-amplitude damped pendulum directly inside your browser. Each training step runs ",
                        c("OrdinaryDiffEqTsit5.Tsit5()"),
                        " inside the multiple-shooting loss, differentiates through all seven Runge-Kutta stages with ",
                        c("Enzyme.jl"),
                        ", and updates parameters with ",
                        c("Optimisers.Adam()"),
                        ". ",
                        c("Reactant.jl"),
                        " traces the whole training step into StableHLO, and ",
                        c("WasmTarget.jl"),
                        " compiles that graph into a 31.7 KB WebAssembly GC and SIMD128 kernel running inside this ",
                        c("Therapy.jl"),
                        " island with live ",
                        c("WasmMakie"),
                        " plots. Adjust ",
                        c("w0"),
                        " or ",
                        c("zeta"),
                        " to solve a new pendulum and watch the neural network re-learn the physics from scratch. ",
                        A(
                            :href => docs_href("/showcase/"),
                            :class => "wt-link",
                            "Explore all live demos, including 3D Lorenz, ImageFiltering, and FFTL",
                        ),
                        ".",
                    ),
                ),
                LiveSciMLUDE(),
            ),

            # Lux -> Reactant -> WasmTarget -> WasmGC / SIMD128 / WebGPU code + verified benchmarks
            Section(
                :class => "wt-divider pt-14 space-y-8",
                Div(
                    :class => "space-y-2 max-w-3xl",
                    P(:class => "wt-eyebrow", "Optional Reactant.jl Extension"),
                    H2(
                        :class => "wt-title text-2xl sm:text-3xl",
                        "Plain Julia from Lux and SciML to WasmGC, SIMD128, and WebGPU",
                    ),
                    P(
                        :class => "wt-body text-[15px] m-0",
                        "When ",
                        c("Reactant.jl"),
                        " is loaded alongside ",
                        c("WasmTarget.jl"),
                        ", ",
                        c("WasmTarget.compile_reactant"),
                        " lowers traced StableHLO programs into three backends from the same Julia function: scalar ",
                        c(":wasm_gc"),
                        ", packed 128-bit vector ",
                        c(":wasm_simd"),
                        ", and browser ",
                        c(":webgpu"),
                        " with tiled WGSL compute shaders and a minimal WasmGC orchestrator.",
                    ),
                ),
                Div(
                    :class => "grid grid-cols-1 lg:grid-cols-2 gap-4",
                    CodePanel("SciML UDE Training Step", "sciml_ude_train.jl", REACTANT_JULIA_SNIPPET; lang = "julia"),
                    CodePanel("Same Lux Model to SIMD128 or WebGPU", "lux_cnn_webgpu.jl", WEBGPU_SNIPPET; lang = "julia"),
                ),
                Div(
                    :class => "space-y-3",
                    P(
                        :class => "wt-body text-[14.5px] m-0 max-w-3xl",
                        "Verified latency and numerical accuracy measured on Apple M4 (Node.js WasmGC + SIMD128 and Chromium WebGPU on Metal-3), compared with native ",
                        c("Lux.jl"),
                        " on CPU:",
                    ),
                    Div(
                        :class => "wt-table-wrap",
                        Table(
                            :class => "wt-table",
                            Thead(
                                Tr(
                                    Th("Workload"),
                                    Th("Native Julia CPU"),
                                    Th(":wasm_gc"),
                                    Th(":wasm_simd"),
                                    Th(":webgpu (Metal-3)"),
                                    Th("Max Diff"),
                                ),
                            ),
                            Tbody(
                                Tr(
                                    Td("Lux MLP (16 -> 64 -> 64 -> 8, batch 1)"),
                                    Td("0.92 us"),
                                    Td("18.46 us (39.2 KB)"),
                                    Td("8.63 us (2.14x)"),
                                    Td("0.30 ms"),
                                    Td("1.49e-7"),
                                ),
                                Tr(
                                    Td("Batched Lux MLP (64 -> 256 -> 256 -> 32, batch 256)"),
                                    Td("0.282 ms"),
                                    Td("23.11 ms (382 KB)"),
                                    Td("3.64 ms (6.36x)"),
                                    Td("0.60 ms compute (38.3x)"),
                                    Td("5.96e-7"),
                                ),
                                Tr(
                                    Td("Lux 2D CNN (16x16x3 -> Conv/Pool -> Dense 10, batch 8)"),
                                    Td("0.772 ms"),
                                    Td("1.95 ms (55.6 KB)"),
                                    Td("1.91 ms (79.5 KB)"),
                                    Td("0.40 ms compute (1.9x CPU)"),
                                    Td("2.86e-6"),
                                ),
                                Tr(
                                    Td("SciML UDE Step (Lux + Tsit5 + Enzyme + Adam)"),
                                    Td("Compiled via Reactant"),
                                    Td("Verified exact"),
                                    Td("79.0 us/step (31.7 KB)"),
                                    Td("12,658 steps/s in Wasm"),
                                    Td("457x loss drop"),
                                ),
                            ),
                        ),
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
                        "Tested package workloads compile through pure-Julia method overlays without mutating Base or bundling C libraries. The support matrix tracks both the exact kernels verified compared with native Julia and what remains unverified. ",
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
