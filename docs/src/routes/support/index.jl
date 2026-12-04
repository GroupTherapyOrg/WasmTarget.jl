# support/index.jl - Honest ecosystem support matrix and upcoming testbed queue.

() -> begin
    sec_cls = "wt-divider pt-12 space-y-5"
    h2_cls = "wt-title text-2xl sm:text-3xl scroll-mt-24"
    p(args...) = P(:class => "wt-body text-[15.5px]", args...)
    c(s) = Code(:class => "wt-code", s)
    ok(label = "Verified") = Span(:class => "wt-status wt-status-ok", label)
    concrete(label = "Concrete types") = Span(:class => "wt-status wt-status-concrete", label)
    wip(label = "In progress") = Span(:class => "wt-status wt-status-wip", label)
    outside(label = "Outside subset") = Span(:class => "wt-status wt-status-out", label)
    queued(label = "Queued") = Span(:class => "wt-status wt-status-queued", label)

    sections = [
        ("language-core", "Language & Core"),
        ("stdlibs", "Standard Libraries"),
        ("sciml-data", "SciML & Scientific Computing"),
        ("images-signal", "Images & Signal Processing"),
        ("browser-ecosystem", "Browser & Full-Stack"),
        ("optimization", "Optimization & Solvers"),
        ("testbed-queue", "Testbed Queue"),
    ]

    PageWithTOC(
        sections,
        Div(
            :class => "max-w-3xl space-y-12",
            Div(
                :class => "space-y-4",
                P(:class => "wt-eyebrow", "Compatibility · Verified Testbed"),
                H1(:class => "wt-display text-4xl sm:text-5xl", "Ecosystem Support"),
                P(
                    :class => "wt-lede",
                    "Every language feature, standard library, and package listed as Verified below is compiled to standalone WasmGC and checked bit-for-bit against native Julia in our differential testbed.",
                ),
                p(
                    "Packages not listed here are not automatically unsupported. Pure-Julia, type-stable code often compiles to WebAssembly without changes. If a package hits a compiler gap, open an issue with a minimal reproducer so we can add it to the testbed.",
                ),
            ),

            # 01 Language & Core
            Section(
                :class => sec_cls,
                Div(
                    :class => "space-y-1",
                    H2(:id => "language-core", :class => h2_cls, "Language & Core"),
                ),
                p(
                    "WasmTarget.jl compiles the static, type-inferred subset of Julia directly to WebAssembly GC types. Pure-Julia algorithms whose types are known at compile time run in browsers and Node.js with native garbage collection and no separate runtime.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Capability"), Th("Status"), Th("Details"))),
                        Tbody(
                            Tr(
                                Td("Primitives & math"),
                                Td(ok()),
                                Td("Fixed-width integers, floats, ", c("Bool"), ", ", c("Char"), ", bitwise ops, and elementary math functions."),
                            ),
                            Tr(
                                Td("Structs, tuples & closures"),
                                Td(ok()),
                                Td("Immutable and mutable structs, cyclic and recursive references, ", c("NamedTuple"), ", closures, and parametric types mapped to WasmGC structs."),
                            ),
                            Tr(
                                Td("Multiple dispatch & unions"),
                                Td(ok()),
                                Td("Static multiple dispatch, inlining, small ", c("Union"), " splitting (including ", c("Nothing"), "), and concrete abstract-type sets."),
                            ),
                            Tr(
                                Td("Arrays & broadcasting"),
                                Td(ok()),
                                Td("Multi-dimensional ", c("Array"), ", ", c("Vector"), ", ", c("Matrix"), " literals, views, loops, and dot broadcasting backed by WasmGC arrays."),
                            ),
                            Tr(
                                Td("UTF-8 strings & exceptions"),
                                Td(ok()),
                                Td("Native Julia ", c("String"), " UTF-8 handling, ", c("try"), " / ", c("catch"), " / ", c("finally"), ", and configurable ", c("exception_mode"), " (", c(":values"), ", ", c(":control"), ", ", c(":none"), ")."),
                            ),
                            Tr(
                                Td("Dynamic reflection & eval"),
                                Td(outside()),
                                Td(c("eval"), ", ", c("Core.invokelatest"), ", dynamic ", c("Any"), " dispatch, non-", c("const"), " globals, and runtime ", c("methods(f)"), " queries sit outside static compilation."),
                            ),
                        ),
                    ),
                ),
            ),

            # 02 Standard Libraries
            Section(
                :class => sec_cls,
                Div(
                    :class => "space-y-1",
                    H2(:id => "stdlibs", :class => h2_cls, "Standard Libraries"),
                ),
                p(
                    "Core Julia standard libraries compile to pure WasmGC with zero C shared-library dependencies. Where a stdlib normally calls native BLAS or LAPACK, package extensions supply pure-Julia overlays through ",
                    c("WasmTarget.EXT_METHOD_TABLE"),
                    ".",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Standard Library"), Th("Status"), Th("Verified Coverage"))),
                        Tbody(
                            Tr(
                                Td(c("LinearAlgebra")),
                                Td(ok()),
                                Td("Pure-Julia overlays for ", c("dot"), ", ", c("norm"), ", ", c("A * B"), ", ", c("lu"), ", ", c("qr"), ", ", c("cholesky"), ", ", c("det"), ", ", c("eigvals"), ", ", c("svd"), ", and ", c("A \\ b"), " with zero BLAS/LAPACK C libraries."),
                            ),
                            Tr(
                                Td(c("SparseArrays")),
                                Td(ok()),
                                Td(c("SparseMatrixCSC"), " construction, indexing, sparse matrix-vector products, and pure-Julia sparse operations verified against native Julia."),
                            ),
                            Tr(
                                Td(c("Statistics")),
                                Td(ok()),
                                Td(c("mean"), ", ", c("std"), ", ", c("var"), ", ", c("cor"), ", ", c("median"), ", and ", c("quantile"), " verified bit-exact."),
                            ),
                            Tr(
                                Td(c("Random")),
                                Td(ok()),
                                Td(c("Xoshiro"), " scalar ", c("rand"), ", ", c("randn"), ", ", c("shuffle!"), ", and bulk vector sampling verified bit-exact."),
                            ),
                            Tr(
                                Td(c("Printf")),
                                Td(ok()),
                                Td(c("@sprintf"), " formatting for integers, floats, strings, width, and precision specifiers verified bit-exact."),
                            ),
                            Tr(
                                Td(c("Dates")),
                                Td(ok()),
                                Td(c("Date"), ", ", c("DateTime"), ", period arithmetic, calendar accessors, and formatting verified bit-exact."),
                            ),
                            Tr(
                                Td(c("TOML")),
                                Td(ok()),
                                Td("Pure-Julia ", c("TOML.parse"), " and nested table extraction verified against native Julia."),
                            ),
                            Tr(
                                Td(c("Logging")),
                                Td(ok()),
                                Td("Structured logging macros (", c("@info"), ", ", c("@warn"), ", ", c("@debug"), ") compile cleanly inside library code with a zero-overhead Wasm sink."),
                            ),
                            Tr(
                                Td(c("Unicode")),
                                Td(ok()),
                                Td(c("graphemes"), " and Unicode classification verified bit-exact. ", c("Unicode.normalize"), " calls C ", c("utf8proc"), " and needs a pure-Julia overlay."),
                            ),
                        ),
                    ),
                ),
            ),

            # 03 SciML & Scientific Computing
            Section(
                :class => sec_cls,
                Div(
                    :class => "space-y-1",
                    H2(:id => "sciml-data", :class => h2_cls, "SciML & Scientific Computing"),
                ),
                p(
                    "The entire core SciML numerical stack compiles to standalone WasmGC with bit-exact floating-point parity against native Julia, covering explicit Runge-Kutta, stiff Rosenbrock solvers, symbolic ModelingToolkit code generation, automatic differentiation, and linear and nonlinear solvers.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Package"), Th("Status"), Th("Verified Kernels & Tips"))),
                        Tbody(
                            Tr(
                                Td(c("OrdinaryDiffEq")),
                                Td(ok()),
                                Td(c("Tsit5()"), ", ", c("Vern7()"), ", and stiff ", c("Rodas5P(autodiff = AutoForwardDiff())"), " verified bit-exact on both scalar and multi-state ODE systems. Pass ", c("ODEProblem{false}"), " or concrete in-place signatures to avoid runtime ", c("methods(f)"), " checks."),
                            ),
                            Tr(
                                Td(c("ModelingToolkit")),
                                Td(ok()),
                                Td("Symbolic ", c("@mtkmodel"), " / ", c("ODESystem"), " lowered via ", c("structural_simplify"), " and compiled through ", c("Tsit5()"), " to pure WasmGC with bit-exact solutions."),
                            ),
                            Tr(
                                Td(c("LinearSolve")),
                                Td(ok()),
                                Td(c("LinearProblem"), " with ", c("LUFactorization()"), " and ", c("QRFactorization()"), " verified bit-exact using pure-Julia factorizations."),
                            ),
                            Tr(
                                Td(c("NonlinearSolve")),
                                Td(ok()),
                                Td(c("NonlinearProblem{false}"), " with ", c("SimpleNewtonRaphson()"), " and full ", c("NewtonRaphson()"), " verified bit-exact."),
                            ),
                            Tr(
                                Td(c("ForwardDiff")),
                                Td(ok()),
                                Td(c("derivative"), ", ", c("gradient"), ", ", c("jacobian"), ", and ", c("hessian"), " verified on both ", c("SVector"), " and heap ", c("Vector"), " inputs with explicit ", c("Chunk{N}()"), "."),
                            ),
                            Tr(
                                Td(c("StaticArrays")),
                                Td(ok()),
                                Td(c("SVector"), ", ", c("SMatrix"), " arithmetic, ", c("inv"), ", ", c("qr"), ", and symmetric ", c("eigen"), " verified bit-exact."),
                            ),
                            Tr(
                                Td(c("StatsBase")),
                                Td(ok()),
                                Td(c("sample"), ", ", c("fit(Histogram, ...)"), ", ", c("mean_and_std"), ", ", c("zscore"), ", ", c("autocor"), ", and ", c("countmap"), " verified bit-exact."),
                            ),
                            Tr(
                                Td(c("Interpolations")),
                                Td(ok()),
                                Td(c("linear_interpolation"), " verified bit-exact. Cubic B-spline boundary paths remain under audit."),
                            ),
                        ),
                    ),
                ),
                p(
                    "An adaptive ",
                    c("OrdinaryDiffEq"),
                    " solve compiles directly with ",
                    c("WasmTarget.Entry"),
                    " and ",
                    c("WasmTarget.Config"),
                    ":",
                ),
                CodeBlock(
                    """using OrdinaryDiffEq, StaticArrays, WasmTarget

function lorenz_rhs(u::SVector{3, Float64}, p::NTuple{3, Float64}, t::Float64)
    sigma, rho, beta = p
    return SVector{3, Float64}(
        sigma * (u[2] - u[1]),
        u[1] * (rho - u[3]) - u[2],
        u[1] * u[2] - beta * u[3],
    )
end

function solve_lorenz(rho::Float64)::Float64
    u0 = SVector{3, Float64}(1.0, 0.0, 0.0)
    prob = ODEProblem{false}(lorenz_rhs, u0, (0.0, 5.0), (10.0, rho, 8.0 / 3.0))
    sol = solve(prob, Tsit5(); abstol = 1e-8, reltol = 1e-8)
    return sol.u[end][1]
end

cfg = WasmTarget.Config(optimize = true, ir_cache = true)
wasm = WasmTarget.compile(WasmTarget.Entry(solve_lorenz, (Float64,)); config = cfg)""";
                    lang = "julia",
                ),
            ),

            # 04 Images & Signal Processing
            Section(
                :class => sec_cls,
                Div(
                    :class => "space-y-1",
                    H2(:id => "images-signal", :class => h2_cls, "Images & Signal Processing"),
                ),
                p(
                    "Pure-Julia image processing and spectral transforms run in browsers without native C codecs or FFTW binaries. All 15 workloads in our ",
                    c("Images.jl"),
                    " differential suite and core ",
                    c("FFTL.jl"),
                    " spectral transforms pass bit-for-bit against native Julia.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Package"), Th("Status"), Th("Verified Operations"))),
                        Tbody(
                            Tr(
                                Td(c("Images.jl"), " / ", c("ImageFiltering")),
                                Td(ok()),
                                Td(c("imfilter"), " (Gaussian, Sobel, Laplacian kernels), separable convolution, and boundary padding verified against native Julia."),
                            ),
                            Tr(
                                Td(c("ImageTransformations")),
                                Td(ok()),
                                Td(c("imresize"), ", bilinear interpolation, and coordinate resampling verified bit-exact."),
                            ),
                            Tr(
                                Td(c("ImageBinarization"), " / ", c("ImageMorphology")),
                                Td(ok()),
                                Td(c("otsu_threshold"), ", ", c("binarize"), ", ", c("erode"), ", ", c("dilate"), ", ", c("opening"), ", and ", c("closing"), " verified bit-exact."),
                            ),
                            Tr(
                                Td(c("ColorTypes"), " / ", c("Colors")),
                                Td(ok()),
                                Td(c("Gray"), ", ", c("RGB"), ", ", c("RGBA"), ", ", c("HSV"), ", and ", c("Lab"), " conversions plus ", c("FixedPointNumbers"), " (", c("N0f8"), ") arithmetic verified bit-exact."),
                            ),
                            Tr(
                                Td(c("FFTL.jl")),
                                Td(ok()),
                                Td("Pure-Julia 1D, 2D, and 3D complex ", c("fft"), " / ", c("ifft"), ", real ", c("rfft"), " / ", c("irfft"), ", and orthonormal ", c("dct"), " / ", c("idct"), " with zero FFTW C libraries."),
                            ),
                        ),
                    ),
                ),
                p(
                    "Try live WasmGC Gaussian filtering, Sobel edge detection, and Otsu thresholding on the ",
                    A(:href => docs_href("/showcase/#image-studio"), :class => "wt-link", "Interactive Showcase"),
                    " page.",
                ),
            ),

            # 05 Browser & Full-Stack Ecosystem
            Section(
                :class => sec_cls,
                Div(
                    :class => "space-y-1",
                    H2(:id => "browser-ecosystem", :class => h2_cls, "Browser & Full-Stack Ecosystem"),
                ),
                p(
                    "Pure numerical modules ship with zero host imports. When an application needs DOM updates, interactive 2D and 3D plotting, or custom browser APIs, packages extend WasmTarget.jl using typed host imports and ",
                    c("@wasm_overlay"),
                    ".",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Layer"), Th("Status"), Th("How It Connects"))),
                        Tbody(
                            Tr(
                                Td(A(:href => docs_href("/showcase/"), :class => "wt-link", "WasmMakie.jl")),
                                Td(ok()),
                                Td("Interactive 2D and 3D (", c("Axis3"), ") browser plotting compiled from Julia to WasmGC over typed Canvas2D imports. See the live ", A(:href => docs_href("/showcase/"), :class => "wt-link", "Showcase"), " plots."),
                            ),
                            Tr(
                                Td(A(:href => docs_href("/ecosystem/"), :class => "wt-link", "Therapy.jl")),
                                Td(ok()),
                                Td("Full-stack Julia SSR and fine-grained reactive ", c("@island"), " web framework compiling interactive UI components to WasmGC (powering this site)."),
                            ),
                            Tr(
                                Td(A(:href => docs_href("/ecosystem/"), :class => "wt-link", "Snapshot.jl")),
                                Td(ok()),
                                Td("Exports reactive Pluto notebooks into standalone HTML + WasmGC pages that run client-side without a Julia server."),
                            ),
                            Tr(
                                Td(A(:href => docs_href("/interop/"), :class => "wt-link", "Custom Host Bindings")),
                                Td(ok()),
                                Td("Bind any browser or Node.js API using ", c("host_modules"), " and ", c("WasmTarget.@wasm_overlay"), " with zero runtime overhead. Read the ", A(:href => docs_href("/interop/"), :class => "wt-link", "Interop guide"), "."),
                            ),
                        ),
                    ),
                ),
            ),

            # 06 Optimization & Solvers
            Section(
                :class => sec_cls,
                Div(
                    :class => "space-y-1",
                    H2(:id => "optimization", :class => h2_cls, "Optimization & Solvers"),
                ),
                p(
                    "High-level modeling layers in Julia often store abstract solver handles and dispatch constraints dynamically at runtime. For WebAssembly targets, separate model construction from the concrete numerical solver kernel.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Package"), Th("Status"), Th("Why & Recommended Path"))),
                        Tbody(
                            Tr(
                                Td(c("Optim.jl")),
                                Td(wip()),
                                Td("Pure Julia mathematically, blocked mainly by ", c("stdout"), " trace printing and abstract objective wrappers. Concrete-typed overlays are planned."),
                            ),
                            Tr(
                                Td(c("Clarabel.jl")),
                                Td(wip()),
                                Td("Pure-Julia conic solver whose top-level solver struct holds abstract cone arrays. Needs concrete LP/QP kernel specialization for static compilation."),
                            ),
                            Tr(
                                Td(c("Tulip.jl")),
                                Td(wip()),
                                Td("Pure-Julia LP solver that currently reaches ", c("stdout"), " formatting and abstract solver-factory fields inside ", c("optimize!"), "."),
                            ),
                            Tr(
                                Td(c("JuMP.jl"), " / ", c("MOI")),
                                Td(outside()),
                                Td(c("JuMP.Model"), " stores an abstract optimizer and dispatches ", c("MOI.get"), " / ", c("MOI.set"), " dynamically. Lower the model to concrete problem matrices in Julia, then compile the solver kernel to WasmGC."),
                            ),
                            Tr(
                                Td(c("HiGHS.jl")),
                                Td(outside()),
                                Td("Wraps a compiled C++ shared library via ", c("ccall"), " rather than pure Julia source, so it cannot be compiled by WasmTarget.jl directly."),
                            ),
                        ),
                    ),
                ),
            ),

            # 07 Testbed Queue (Next to Audit)
            Section(
                :class => sec_cls,
                Div(
                    :class => "space-y-1",
                    H2(:id => "testbed-queue", :class => h2_cls, "Testbed Queue (Next to Audit)"),
                ),
                p(
                    "These domains are queued for automated differential verification next. Many of them are pure Julia and may already work partially or completely today.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Candidate Area"), Th("Status"), Th("Target Packages & Workloads"))),
                        Tbody(
                            Tr(
                                Td("Probability & distributions"),
                                Td(queued()),
                                Td(c("Distributions.jl"), " (", c("pdf"), ", ", c("cdf"), ", ", c("quantile"), ", and ", c("rand"), " on common continuous and discrete distributions)."),
                            ),
                            Tr(
                                Td("Iterative & sparse linear solvers"),
                                Td(queued()),
                                Td(c("Krylov.jl"), " (CG, GMRES, BiCGSTAB) and ", c("LDLFactorizations.jl"), " for pure-Julia sparse solves in the browser."),
                            ),
                            Tr(
                                Td("Units, uncertainty & geometry"),
                                Td(queued()),
                                Td(c("Unitful.jl"), ", ", c("Measurements.jl"), ", and ", c("GeometryBasics.jl"), " value-type arithmetic."),
                            ),
                            Tr(
                                Td("Structured data & codecs"),
                                Td(queued()),
                                Td("Typed ", c("Tables.jl"), " kernels, pure-Julia JSON parsing and serialization, and compact binary codecs."),
                            ),
                            Tr(
                                Td("Additional AD backends"),
                                Td(queued()),
                                Td(c("DifferentiationInterface.jl"), ", ", c("FiniteDiff.jl"), ", and static reverse-mode AD kernels."),
                            ),
                            Tr(
                                Td("Browser host APIs"),
                                Td(queued()),
                                Td("Typed ", c("host_modules"), " bindings for WebAudio DSP worklets, WebGPU compute buffers, and WebWorker messaging."),
                            ),
                        ),
                    ),
                ),
            ),
        ),
    )
end
