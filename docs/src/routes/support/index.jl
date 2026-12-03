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
        ("sciml-data", "Scientific Computing & Data"),
        ("optimization", "Optimization & Solvers"),
        ("browser-ecosystem", "Browser & Full-Stack"),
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
                    "An honest map of Julia language features, standard libraries, and packages verified in our automated browser and Node.js testbed, plus the queue of workloads planned for audit next.",
                ),
                Div(
                    :class => "wt-callout space-y-1.5",
                    P(
                        :class => "text-sm font-semibold text-[var(--text)]",
                        "Not listed does not mean unsupported.",
                    ),
                    P(
                        :class => "text-sm leading-relaxed text-[var(--text-2)]",
                        "This page only lists packages and operations we actively compile and verify against native Julia output. Pure-Julia, type-stable code frequently compiles to WebAssembly out of the box even if it is not listed below yet. If you try a package and hit a compiler gap, open an issue with a minimal reproducer so we can add it to the testbed.",
                    ),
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
                    "WasmTarget.jl compiles the static, type-inferred subset of Julia directly to WebAssembly GC types. Any pure-Julia algorithm whose types are known at compile time works across browsers and Node.js with native garbage collection and no separate runtime.",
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
                                Td("Immutable and mutable structs, ", c("NamedTuple"), ", closures, and parametric types mapped to WasmGC structs."),
                            ),
                            Tr(
                                Td("Multiple dispatch & unions"),
                                Td(ok()),
                                Td("Static multiple dispatch, inlining, small ", c("Union"), " splitting (including ", c("Nothing"), "), and concrete abstract-type sets."),
                            ),
                            Tr(
                                Td("Arrays & broadcasting"),
                                Td(ok()),
                                Td("Dense typed ", c("Vector"), " and ", c("Array"), " indexing, loops, dot broadcasting, views, and WasmGC memory management."),
                            ),
                            Tr(
                                Td("UTF-8 strings & exceptions"),
                                Td(ok()),
                                Td("Native Julia ", c("String"), " UTF-8 handling, ", c("try"), " / ", c("catch"), " / ", c("finally"), ", and typed ", c("throw"), " via Wasm exceptions."),
                            ),
                            Tr(
                                Td("Matrix literals"),
                                Td(ok()),
                                Td("Flat ", c("Matrix"), " construction, indexing, and idiomatic ", c("[a b; c d]"), " literal syntax verified bit-exact."),
                            ),
                            Tr(
                                Td("Dynamic reflection & eval"),
                                Td(outside()),
                                Td(c("eval"), ", ", c("Core.invokelatest"), ", dynamic ", c("Any"), " dispatch, non-", c("const"), " globals, and runtime ", c("methods(f)"), " queries are intentionally outside the static compilation model."),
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
                    "Standard libraries written in pure Julia compile cleanly once any foreign C calls or dynamic error-formatting paths are handled. Pure-Julia dense linear algebra, statistics, and bulk random vectors all compile directly to WebAssembly with zero external C libraries.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Stdlib"), Th("Status"), Th("Notes"))),
                        Tbody(
                            Tr(
                                Td(c("SHA")),
                                Td(ok()),
                                Td(c("sha256"), " and ", c("bytes2hex"), " verified bit-exact against native Julia."),
                            ),
                            Tr(
                                Td(c("Dates")),
                                Td(ok()),
                                Td(c("Date"), ", ", c("Dates.format"), ", and concrete arithmetic like ", c("(dt + Day(45)) + Month(2)"), " pass. Heterogeneous ", c("CompoundPeriod"), " stays outside the static subset."),
                            ),
                            Tr(
                                Td(c("Random")),
                                Td(ok()),
                                Td(c("Xoshiro"), " scalar ", c("rand"), ", ", c("randn"), ", ", c("shuffle!"), ", and bulk vector ", c("rand(rng, Float64, n)"), " verified bit-exact against native Julia."),
                            ),
                            Tr(
                                Td(c("Unicode")),
                                Td(ok()),
                                Td(c("graphemes"), " is verified bit-exact; ", c("Unicode.normalize"), " currently calls C ", c("utf8proc"), " and is planned for a pure-Julia overlay."),
                            ),
                            Tr(
                                Td(c("LinearAlgebra")),
                                Td(ok()),
                                Td("Pure-Julia overlays for ", c("dot"), ", ", c("norm"), ", ", c("A * B"), ", ", c("lu"), ", ", c("qr"), ", ", c("cholesky"), ", ", c("det"), ", ", c("eigvals"), ", and ", c("svd"), " (zero native BLAS/LAPACK C dependencies) verified bit-exact against native Julia."),
                            ),
                            Tr(
                                Td(c("Statistics")),
                                Td(ok()),
                                Td(c("mean"), ", ", c("std"), ", ", c("var"), ", and ", c("cor"), " verified bit-exact; ", c("median"), " and ", c("quantile"), " remain in progress."),
                            ),
                            Tr(
                                Td(c("Printf")),
                                Td(wip()),
                                Td(c("@sprintf"), " is in progress while remaining format-string edge cases that reach dynamic error formatting are specialized."),
                            ),
                            Tr(
                                Td(c("SparseArrays")),
                                Td(wip()),
                                Td(c("SparseMatrixCSC * x"), " is in progress (remaining dynamic dimension-check formatting); sparse direct ", c("\\"), " requires a pure-Julia factorization in place of SuiteSparse C libraries."),
                            ),
                        ),
                    ),
                ),
            ),

            # 03 Scientific Computing & Data
            Section(
                :class => sec_cls,
                Div(
                    :class => "space-y-1",
                    H2(:id => "sciml-data", :class => h2_cls, "Scientific Computing & Data"),
                ),
                p(
                    "Several core Julia scientific packages already compile to tiny, zero-import WebAssembly binaries with bit-exact floating-point results. Packages that inspect function signatures at runtime simply need an explicit concrete type parameter.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Package"), Th("Status"), Th("What Works & Concrete-Type Tips"))),
                        Tbody(
                            Tr(
                                Td(c("StaticArrays")),
                                Td(ok()),
                                Td(c("SVector"), " (~53 B optimized), ", c("SMatrix"), " arithmetic, ", c("inv"), ", ", c("qr"), ", and symmetric ", c("eigen"), " verified bit-exact."),
                            ),
                            Tr(
                                Td(c("ForwardDiff")),
                                Td(ok()),
                                Td(c("derivative"), ", ", c("gradient"), " (~185 B optimized), ", c("jacobian"), ", and ", c("hessian"), " pass on ", c("SVector"), ", plus heap ", c("Vector"), " gradients with explicit ", c("Chunk{N}()"), "."),
                            ),
                            Tr(
                                Td(c("NonlinearSolve")),
                                Td(concrete()),
                                Td(c("NonlinearProblem{false}"), " with ", c("SimpleNewtonRaphson()"), " passes bit-exact (~2.1 KB optimized); full ", c("NewtonRaphson()"), " compiles cleanly to WasmGC."),
                            ),
                            Tr(
                                Td(c("Interpolations")),
                                Td(ok()),
                                Td(c("linear_interpolation"), " is verified bit-exact; ", c("cubic_spline_interpolation"), " is in progress."),
                            ),
                            Tr(
                                Td(c("StatsBase")),
                                Td(ok()),
                                Td(c("sample"), ", ", c("fit(Histogram, ...)"), ", ", c("mean_and_std"), ", ", c("zscore"), ", ", c("autocor"), ", and ", c("countmap"), " verified bit-exact against native Julia."),
                            ),
                            Tr(
                                Td(c("OrdinaryDiffEq")),
                                Td(wip()),
                                Td("Requires explicit ", c("ODEProblem{false}"), " to avoid runtime ", c("methods(f)"), " checks; remaining ", c("Tsit5"), " / ", c("Rosenbrock23"), " work removes dynamic callback and logging containers."),
                            ),
                        ),
                    ),
                ),
                p(
                    "Passing the ",
                    c("{false}"),
                    " out-of-place type parameter avoids runtime ",
                    c("methods(f)"),
                    " reflection so ",
                    c("NonlinearSolve"),
                    " compiles straight to a 2.1 KB WasmGC module:",
                ),
                CodeBlock(
                    """using StaticArrays, NonlinearSolve, WasmTarget

function residual(u::SVector{2, Float64}, p::Float64)
    return SVector{2, Float64}(u[1]^2 - p, u[2] - 2.0 * u[1])
end

function solve_system(target::Float64)::Float64
    u0 = SVector{2, Float64}(1.0, 1.0)
    prob = NonlinearProblem{false}(residual, u0, target)
    sol = solve(prob, SimpleNewtonRaphson())
    return sol.u[1] + sol.u[2]
end

wasm = WasmTarget.compile(solve_system, Tuple{Float64}; optimize = true)""";
                    lang = "julia",
                ),
            ),

            # 04 Optimization & Solvers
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
                                Td("Pure Julia mathematically; blocked mainly by ", c("stdout"), " trace printing, logging macros, and abstract objective wrappers. Concrete-typed overlays are planned."),
                            ),
                            Tr(
                                Td(c("Clarabel.jl")),
                                Td(wip()),
                                Td("Pure-Julia conic solver, but its top-level solver struct holds abstract solution and cone arrays. Needs concrete LP/QP kernel specialization for static compilation."),
                            ),
                            Tr(
                                Td(c("Tulip.jl")),
                                Td(wip()),
                                Td("Pure-Julia LP solver; currently hits ", c("stdout"), " formatting and abstract solver-factory fields inside ", c("optimize!"), "."),
                            ),
                            Tr(
                                Td(c("JuMP.jl"), " / ", c("MOI")),
                                Td(outside()),
                                Td(c("JuMP.Model"), " stores an abstract optimizer and dispatches ", c("MOI.get"), " / ", c("MOI.set"), " dynamically. Lower the model to concrete problem matrices in Julia, then compile the numerical solver kernel to WasmGC."),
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

            # 05 Browser & Full-Stack Ecosystem
            Section(
                :class => sec_cls,
                Div(
                    :class => "space-y-1",
                    H2(:id => "browser-ecosystem", :class => h2_cls, "Browser & Full-Stack Ecosystem"),
                ),
                p(
                    "Pure numerical modules ship with zero host imports. When an application needs DOM updates, interactive 2D plotting, or custom browser APIs, packages extend WasmTarget.jl using typed host imports and method overlays.",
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
                                Td("Interactive 2D browser plotting compiled from Julia to WasmGC over typed Canvas2D imports. See the live ", A(:href => docs_href("/showcase/"), :class => "wt-link", "Showcase"), " plots."),
                            ),
                            Tr(
                                Td(A(:href => docs_href("/ecosystem/"), :class => "wt-link", "Therapy.jl")),
                                Td(ok()),
                                Td("Full-stack Julia SSR and fine-grained reactive ", c("@island"), " web framework compiling interactive UI components to WasmGC (powering this site)."),
                            ),
                            Tr(
                                Td(A(:href => docs_href("/interop/"), :class => "wt-link", "Custom Host Bindings")),
                                Td(ok()),
                                Td("Bind any browser or Node.js API using ", c("host_modules"), ", ", c("WasmTarget.@wasm_overlay"), ", and ", c("WasmTarget.METHOD_TABLE"), " with zero runtime overhead. Read the ", A(:href => docs_href("/interop/"), :class => "wt-link", "Interop guide"), "."),
                            ),
                        ),
                    ),
                ),
            ),

            # 06 Testbed Queue (Next to Audit)
            Section(
                :class => sec_cls,
                Div(
                    :class => "space-y-1",
                    H2(:id => "testbed-queue", :class => h2_cls, "Testbed Queue (Next to Audit)"),
                ),
                p(
                    "These packages and browser workloads are not yet audited in our automated testbed. Many of them are pure Julia and may already work partially or completely today; listing them here keeps our upcoming verification roadmap transparent.",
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
                                Td("Signal processing & FFT"),
                                Td(queued()),
                                Td("Pure-Julia radix-2 FFT, windowing, FIR/IIR filters, and spectral estimation without native FFTW C libraries."),
                            ),
                            Tr(
                                Td("Lightweight ODE solvers"),
                                Td(queued()),
                                Td(c("SimpleDiffEq.jl"), " (", c("SimpleTsit5"), ", ", c("SimpleATsit5"), ") as a compact, allocation-free WasmGC alternative to full ", c("OrdinaryDiffEq"), "."),
                            ),
                            Tr(
                                Td("Iterative & sparse linear solvers"),
                                Td(queued()),
                                Td(c("Krylov.jl"), " (CG, GMRES, BiCGSTAB) and ", c("LDLFactorizations.jl"), " for pure-Julia sparse solves in the browser."),
                            ),
                            Tr(
                                Td("Units, geometry & colors"),
                                Td(queued()),
                                Td(c("Unitful.jl"), ", ", c("Measurements.jl"), ", ", c("GeometryBasics.jl"), ", and ", c("ColorTypes.jl"), " value-type arithmetic."),
                            ),
                            Tr(
                                Td("Structured data & codecs"),
                                Td(queued()),
                                Td("Typed ", c("Tables.jl"), " kernels, pure-Julia JSON parsing/serialization, and compact binary codecs."),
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
