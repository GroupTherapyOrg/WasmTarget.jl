# support/index.jl - Measured ecosystem support matrix: verified kernels and unverified gaps.

() -> begin
    sec_cls = "wt-divider pt-12 space-y-5"
    h2_cls = "wt-title text-2xl sm:text-3xl scroll-mt-24"
    p(args...) = P(:class => "wt-body text-[15.5px]", args...)
    c(s) = Code(:class => "wt-code", s)
    ok(label = "Verified") = Span(:class => "wt-status wt-status-ok", label)
    subset(label = "Tested subset") = Span(:class => "wt-status wt-status-concrete", label)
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
                P(:class => "wt-eyebrow", "Compatibility · Measured Testbed"),
                H1(:class => "wt-display text-4xl sm:text-5xl", "Ecosystem Support"),
                P(
                    :class => "wt-lede",
                    "This page separates what our automated differential testbed checks bit-for-bit against native Julia from what remains unverified or outside static compilation.",
                ),
                p(
                    "A ",
                    subset("Tested subset"),
                    " badge means specific kernels listed in that row are compiled and verified against native Julia, not that every function in the package has been audited. Pure-Julia, type-stable code outside the listed rows may still compile, but it is unverified until added to the testbed.",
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
                    "WasmTarget.jl compiles the static, type-inferred subset of Julia directly to WebAssembly GC types. Pure-Julia code whose types resolve at compile time runs in browsers and Node.js with native garbage collection and no separate runtime.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Capability"), Th("Status"), Th("Verified Coverage & Known Boundaries"))),
                        Tbody(
                            Tr(
                                Td("Primitives & math"),
                                Td(ok()),
                                Td("Fixed-width integers (including 128-bit and unsigned checked arithmetic), floats, ", c("Bool"), ", ", c("Char"), ", bitwise ops, and elementary math functions."),
                            ),
                            Tr(
                                Td("Structs, tuples & closures"),
                                Td(ok()),
                                Td("Immutable and mutable structs, cyclic and recursive references, ", c("NamedTuple"), ", closures, and parametric types mapped to WasmGC structs."),
                            ),
                            Tr(
                                Td("Multiple dispatch & unions"),
                                Td(ok()),
                                Td("Static multiple dispatch, inlining, small ", c("Union"), " splitting (including ", c("Nothing"), "), and closed concrete abstract-type sets."),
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
                                Td("Tasks, threads & file I/O"),
                                Td(outside()),
                                Td("Multi-threading, ", c("Task"), " / ", c("Channel"), " scheduling, sockets, and filesystem I/O are not compiled into standalone WasmGC."),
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
                    "Standard library rows below list both the specific functions verified in our differential suite and the parts that remain unverified or depend on native C libraries.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Standard Library"), Th("Status"), Th("Verified vs. Unverified"))),
                        Tbody(
                            Tr(
                                Td(c("LinearAlgebra")),
                                Td(subset()),
                                Td(
                                    Strong("Verified: "), "pure-Julia overlays for ", c("dot"), ", ", c("norm"), ", ", c("A * B"), ", ", c("lu"), ", ", c("qr"), ", ", c("cholesky"), ", ", c("det"), ", symmetric ", c("eigvals"), ", ", c("svd"), ", and dense real ", c("A \\ b"), " with zero BLAS/LAPACK C libraries. ",
                                    Strong("Unverified: "), "non-symmetric ", c("eigen"), ", complex LAPACK routines, ", c("bunchkaufman"), ", ", c("schur"), ", and banded or tridiagonal specializations.",
                                ),
                            ),
                            Tr(
                                Td(c("SparseArrays")),
                                Td(subset()),
                                Td(
                                    Strong("Verified: "), c("SparseMatrixCSC"), " construction, indexing, and sparse matrix-vector multiply. ",
                                    Strong("Unverified / outside: "), "sparse direct solves calling C SuiteSparse (UMFPACK, CHOLMOD) and general sparse-sparse matrix factorizations.",
                                ),
                            ),
                            Tr(
                                Td(c("Statistics")),
                                Td(subset()),
                                Td(
                                    Strong("Verified: "), c("mean"), ", ", c("std"), ", ", c("var"), ", ", c("cor"), ", ", c("median"), ", and ", c("quantile"), " on dense numeric arrays. ",
                                    Strong("Unverified: "), "dimension-keyword ", c("dims=..."), " combinations across every function and ", c("missing"), "-value propagation.",
                                ),
                            ),
                            Tr(
                                Td(c("Random")),
                                Td(subset()),
                                Td(
                                    Strong("Verified: "), c("Xoshiro"), " scalar ", c("rand"), ", ", c("randn"), ", ", c("shuffle!"), ", and bulk ", c("Float64"), " / ", c("Float32"), " / ", c("Bool"), " / ", c("UInt8"), " vector sampling. ",
                                    Strong("Unverified: "), c("MersenneTwister"), ", ", c("randstring"), ", and global task-local RNG state.",
                                ),
                            ),
                            Tr(
                                Td(c("Printf")),
                                Td(subset()),
                                Td(
                                    Strong("Verified: "), c("@sprintf"), " with standard integer, float, string, width, and precision specifiers. ",
                                    Strong("Unverified: "), "runtime-constructed ", c("Printf.Format"), " objects and ", c("stdout"), " ", c("@printf"), ".",
                                ),
                            ),
                            Tr(
                                Td(c("Dates")),
                                Td(subset()),
                                Td(
                                    Strong("Verified: "), c("Date"), ", ", c("DateTime"), ", period arithmetic, and calendar accessors. ",
                                    Strong("Unverified: "), "custom ", c("DateFormat"), " string parsers and locale lookup tables.",
                                ),
                            ),
                            Tr(
                                Td(c("TOML")),
                                Td(subset()),
                                Td(
                                    Strong("Verified: "), "pure-Julia ", c("TOML.parse"), " on concrete scalar and nested tables. ",
                                    Strong("Unverified: "), c("TOML.print"), " serialization and file I/O helpers.",
                                ),
                            ),
                            Tr(
                                Td(c("Logging")),
                                Td(subset()),
                                Td(
                                    Strong("Verified: "), c("@debug"), ", ", c("@info"), ", and ", c("@warn"), " fold away cleanly so library logging macros do not reject compilation. ",
                                    Strong("Unverified: "), "custom runtime logger sinks and formatted log output.",
                                ),
                            ),
                            Tr(
                                Td(c("Unicode")),
                                Td(subset()),
                                Td(
                                    Strong("Verified: "), c("graphemes"), ", case conversion, and ", c("titlecase"), ". ",
                                    Strong("Unverified / outside: "), c("Unicode.normalize"), " (calls C ", c("utf8proc"), ").",
                                ),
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
                    "Ten differential benchmark workloads across selected SciML solvers and automatic differentiation compile to standalone WasmGC with bit-exact parity against native Julia. Broader SciML domains, including SDEs, DDEs, DAEs, BVPs, JumpProcesses, callbacks and events, and sensitivity analysis, are not yet verified.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Package"), Th("Status"), Th("Verified vs. Unverified"))),
                        Tbody(
                            Tr(
                                Td(c("OrdinaryDiffEq")),
                                Td(subset()),
                                Td(
                                    Strong("Verified: "), c("Tsit5()"), " (in-place and out-of-place), ", c("Vern7()"), ", and stiff ", c("Rodas5P(autodiff = AutoForwardDiff())"), " on small fixed-dimension ODE systems with concrete signatures. ",
                                    Strong("Unverified: "), "callbacks and events, sparse Jacobians, finite-difference colorings, BDF and implicit RK solvers (", c("FBDF"), ", ", c("QNDF"), ", ", c("RadauIIA5"), "), and dense interpolation across all tableaus.",
                                ),
                            ),
                            Tr(
                                Td(c("ModelingToolkit")),
                                Td(subset("Host-lowered")),
                                Td(
                                    Strong("Verified: "), "symbolic ", c("@mtkbuild"), " / ", c("structural_simplify"), " runs in native Julia at build time to generate a concrete numerical RHS, and the lowered ", c("ODEProblem"), " + ", c("Tsit5()"), " solve compiles to WasmGC bit-exact. ",
                                    Strong("Outside Wasm: "), "symbolic ", c("Symbolics.jl"), " algebra, model construction, and ", c("structural_simplify"), " themselves run on host Julia, not inside WebAssembly.",
                                ),
                            ),
                            Tr(
                                Td(c("LinearSolve")),
                                Td(subset()),
                                Td(
                                    Strong("Verified: "), c("LinearProblem"), " with ", c("LUFactorization()"), ", ", c("QRFactorization()"), ", and ", c("KrylovJL_GMRES()"), " on dense concrete matrices. ",
                                    Strong("Unverified: "), "sparse C backends (KLU, UMFPACK, MKL, Pardiso) and default polyalgorithm dispatch.",
                                ),
                            ),
                            Tr(
                                Td(c("NonlinearSolve")),
                                Td(subset()),
                                Td(
                                    Strong("Verified: "), c("NonlinearProblem{false}"), " with ", c("SimpleNewtonRaphson()"), ", ", c("NewtonRaphson()"), ", and ", c("TrustRegion()"), " on concrete small systems. ",
                                    Strong("Unverified: "), "sparse Jacobians, automatic polyalgorithm fallback chains, and interval or bracketing solvers.",
                                ),
                            ),
                            Tr(
                                Td(c("ForwardDiff")),
                                Td(subset()),
                                Td(
                                    Strong("Verified: "), c("derivative"), ", ", c("gradient"), ", ", c("jacobian"), ", and ", c("hessian"), " on ", c("SVector"), " and heap ", c("Vector"), " inputs with explicit ", c("Chunk{N}()"), ". ",
                                    Strong("Unverified: "), "runtime chunk-size heuristics and deeply nested higher-order duals.",
                                ),
                            ),
                            Tr(
                                Td(c("StaticArrays")),
                                Td(subset()),
                                Td(
                                    Strong("Verified: "), c("SVector"), ", ", c("SMatrix"), " arithmetic, ", c("inv"), ", ", c("qr"), ", and symmetric ", c("eigen"), ". ",
                                    Strong("Unverified: "), c("MArray"), " mutation edge cases and ", c("SizedArray"), " wrappers.",
                                ),
                            ),
                            Tr(
                                Td(c("StatsBase")),
                                Td(subset()),
                                Td(
                                    Strong("Verified: "), c("sample"), ", ", c("fit(Histogram, ...)"), ", ", c("mean_and_std"), ", ", c("zscore"), ", ", c("autocor"), ", and ", c("countmap"), ". ",
                                    Strong("Unverified: "), "weighted estimators, statistical tests, and remaining API surface.",
                                ),
                            ),
                            Tr(
                                Td(c("Interpolations")),
                                Td(subset()),
                                Td(
                                    Strong("Verified: "), c("linear_interpolation"), " on 1D concrete grids. ",
                                    Strong("Unverified: "), "cubic B-spline, gridded multi-dimensional, and extrapolation boundary paths.",
                                ),
                            ),
                        ),
                    ),
                ),
                p(
                    "Example verified pattern: passing concrete types and ",
                    c("ODEProblem{false}"),
                    " compiles an adaptive ",
                    c("Tsit5()"),
                    " solve with ",
                    c("WasmTarget.Entry"),
                    " and ",
                    c("WasmTarget.Config"),
                    ":",
                ),
                CodeBlock(
                    """using OrdinaryDiffEqTsit5, StaticArrays, WasmTarget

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
                    "Fifteen benchmark workloads across selected ",
                    c("Images.jl"),
                    " subpackages and core pure-Julia ",
                    c("FFTL.jl"),
                    " transforms pass bit-for-bit against native Julia with zero C libraries. Disk image codecs (PNG, JPEG, TIFF via ",
                    c("FileIO"),
                    " / ",
                    c("ImageIO"),
                    "), GPU arrays, and untested higher-level computer-vision algorithms are not yet verified.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Package"), Th("Status"), Th("Verified vs. Unverified"))),
                        Tbody(
                            Tr(
                                Td(c("ImageFiltering")),
                                Td(subset()),
                                Td(
                                    Strong("Verified: "), c("imfilter"), " with Gaussian, Sobel, and Laplacian kernels and separable spatial convolution. ",
                                    Strong("Unverified: "), "FFT-backed large-kernel paths, custom ", c("OffsetArrays"), " boundary modes beyond tested cases, and ", c("mapwindow"), " arbitrary closures.",
                                ),
                            ),
                            Tr(
                                Td(c("ImageTransformations")),
                                Td(subset()),
                                Td(
                                    Strong("Verified: "), c("imresize"), " with bilinear interpolation on concrete 2D arrays. ",
                                    Strong("Unverified: "), "arbitrary ", c("warp"), " coordinate maps, ", c("imrotate"), " with general interpolants, and 3D volume warps.",
                                ),
                            ),
                            Tr(
                                Td(c("ImageBinarization"), ", ", c("ImageMorphology"), ", ", c("ImageEdgeDetection"), ", ", c("ImageQualityIndexes")),
                                Td(subset()),
                                Td(
                                    Strong("Verified: "), c("otsu_threshold"), ", ", c("binarize"), ", ", c("erode"), ", ", c("dilate"), ", ", c("opening"), ", ", c("closing"), ", ", c("canny"), " edge detection, and ", c("assess_ssim"), ". ",
                                    Strong("Unverified: "), "remaining thresholding algorithms, distance transforms, segmentation (", c("ImageSegmentation"), "), and feature descriptors (", c("ImageFeatures"), ").",
                                ),
                            ),
                            Tr(
                                Td(c("ColorTypes"), " / ", c("Colors")),
                                Td(subset()),
                                Td(
                                    Strong("Verified: "), c("Gray"), ", ", c("RGB"), ", ", c("RGBA"), ", ", c("HSV"), ", and ", c("Lab"), " conversions plus ", c("FixedPointNumbers"), " (", c("N0f8"), ") arithmetic. ",
                                    Strong("Unverified: "), "color-blindness simulations, colormap generators, and string color-name lookup tables.",
                                ),
                            ),
                            Tr(
                                Td(c("FFTL.jl")),
                                Td(subset()),
                                Td(
                                    Strong("Verified: "), "pure-Julia 1D, 2D, and 3D complex ", c("fft"), " / ", c("ifft"), ", real ", c("rfft"), " / ", c("irfft"), ", and orthonormal ", c("dct"), " / ", c("idct"), " with zero FFTW C libraries. ",
                                    Strong("Unverified: "), "threaded SIMD pointer plans, general ", c("r2r"), " kinds beyond DCT-II/III, and GPU extensions.",
                                ),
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
                    "Pure numerical modules ship with zero host imports. When an application needs DOM updates, interactive browser plotting, or custom host APIs, packages extend WasmTarget.jl using typed host imports and ",
                    c("@wasm_overlay"),
                    ".",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Layer"), Th("Status"), Th("Verified Scope & Boundaries"))),
                        Tbody(
                            Tr(
                                Td(A(:href => docs_href("/showcase/"), :class => "wt-link", "WasmMakie.jl")),
                                Td(subset()),
                                Td("Verified for its 2D and projected 3D (", c("Axis3"), ") Canvas2D plotting surface (", c("lines!"), ", ", c("scatter!"), ", ", c("barplot!"), ", ", c("heatmap!"), ", ", c("contour!"), "). Does not cover full ", c("GLMakie"), " WebGL shaders or all Makie recipes."),
                            ),
                            Tr(
                                Td(A(:href => docs_href("/ecosystem/"), :class => "wt-link", "Therapy.jl")),
                                Td(ok()),
                                Td("Full-stack Julia SSR and fine-grained reactive ", c("@island"), " web framework compiling interactive UI components to WasmGC (powering this site)."),
                            ),
                            Tr(
                                Td(A(:href => docs_href("/ecosystem/"), :class => "wt-link", "Snapshot.jl")),
                                Td(ok()),
                                Td("Exports reactive Pluto notebooks into standalone HTML + WasmGC pages for static-subset cells. Dynamic or C-library cells fall back to static rendered output."),
                            ),
                            Tr(
                                Td(A(:href => docs_href("/interop/"), :class => "wt-link", "Custom Host Bindings")),
                                Td(ok()),
                                Td("Bind browser or Node.js APIs using ", c("host_modules"), " and ", c("WasmTarget.@wasm_overlay"), ". Read the ", A(:href => docs_href("/interop/"), :class => "wt-link", "Interop guide"), "."),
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
                    "High-level modeling layers in Julia often store abstract solver handles and dispatch constraints dynamically at runtime. For WebAssembly targets, separate model construction on host Julia from the concrete numerical solver kernel.",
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
                                Td(c("JuMP.Model"), " stores an abstract optimizer and dispatches ", c("MOI.get"), " / ", c("MOI.set"), " dynamically. Lower the model to concrete problem matrices on host Julia, then compile the numerical kernel."),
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
                    H2(:id => "testbed-queue", :class => h2_cls, "Testbed Queue (Not Yet Audited)"),
                ),
                p(
                    "These domains are not yet audited in our automated differential testbed. Some pure-Julia kernels inside them may already compile, but they have not been systematically verified.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Candidate Area"), Th("Status"), Th("Target Packages & Workloads"))),
                        Tbody(
                            Tr(
                                Td("Broader SciML solvers"),
                                Td(queued()),
                                Td("Callbacks and events, ", c("StochasticDiffEq"), ", ", c("DelayDiffEq"), ", BDF/implicit RK solvers (", c("FBDF"), ", ", c("RadauIIA5"), "), and sparse-Jacobian stiff problems."),
                            ),
                            Tr(
                                Td("Probability & distributions"),
                                Td(queued()),
                                Td(c("Distributions.jl"), " (", c("pdf"), ", ", c("cdf"), ", ", c("quantile"), ", and ", c("rand"), " on common continuous and discrete distributions)."),
                            ),
                            Tr(
                                Td("Iterative & sparse linear solvers"),
                                Td(queued()),
                                Td("Broader ", c("Krylov.jl"), " (CG, BiCGSTAB) and ", c("LDLFactorizations.jl"), " for pure-Julia sparse solves in the browser."),
                            ),
                            Tr(
                                Td("Units, uncertainty & geometry"),
                                Td(queued()),
                                Td(c("Unitful.jl"), ", ", c("Measurements.jl"), ", and ", c("GeometryBasics.jl"), " value-type arithmetic."),
                            ),
                            Tr(
                                Td("Structured data & codecs"),
                                Td(queued()),
                                Td("Typed ", c("Tables.jl"), " kernels, pure-Julia JSON parsing and serialization, and pure-Julia image/binary codecs."),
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
