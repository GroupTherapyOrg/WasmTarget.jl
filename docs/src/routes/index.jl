# index.jl - WasmTarget.jl homepage.

let PILLARS = [
        (
            num = "01",
            title = "Closed-World Trim Verification",
            summary = "Infers your entry point once at a pinned world age through WasmInterpreter and verifies static dispatch with Julia's own Core.Compiler.TrimVerifier before emitting a single byte.",
            href = "/architecture/",
        ),
        (
            num = "02",
            title = "Host Interop & Method Overlays",
            summary = "Declare typed host imports with host_modules, exchange UTF-8 strings zero-copy via wasm:js-string, and extend compilation cleanly with Base.Experimental.@overlay WasmTarget.METHOD_TABLE.",
            href = "/interop/",
        ),
        (
            num = "03",
            title = "12/12 Formal Charter Verification",
            summary = "Backed by 50 TLA+ models with 176 Broken negative specs verified by TLC, bit-exact Supposition.jl differential fuzzing against native Julia, and Aqua.jl package QA.",
            href = "/architecture/#verification",
        ),
        (
            num = "04",
            title = "GroupTherapy Ecosystem & Benchmarks",
            summary = "Powers Therapy.jl reactive @island components, WasmMakie.jl 72-op Canvas2D plotting, and Snapshot.jl client-side notebooks with zero LLVM wasm backend.",
            href = "/ecosystem/",
        ),
    ],
    JULIA_SNIPPET = """using WasmTarget

struct Body{T}
    mass::T
    vx::T
    vy::T
end

function kinetic_energy(bodies::Vector{Body{Float64}})::Float64
    total = 0.0
    for b in bodies
        total += 0.5 * b.mass * (b.vx * b.vx + b.vy * b.vy)
    end
    return total
end

# Zero-import standalone WasmGC module
sig = (Vector{Body{Float64}},)
bytes = WasmTarget.compile(kinetic_energy, sig)""",
    WAT_SNIPPET = """;; Typed WasmGC structs & arrays, no custom GC runtime
(type \$Body (struct
  (field \$mass f64)
  (field \$vx   f64)
  (field \$vy   f64)))

(type \$BodyArr (array (mut (ref null \$Body))))

(func (export "kinetic_energy")
      (param \$bodies (ref \$Vector_Body)) (result f64)
  (local \$total f64)
  ;; Structured block/loop lowered by CFG stackifier
  ;; Direct struct.get + f64 math, optimized by wasm-opt
  ...)"""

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
                    "A closed-world WasmGC compiler built directly over Julia 1.12 and 1.13 typed IR, TrimVerifier, and Binaryen wasm-opt. No LLVM wasm backend and no custom GC runtime.",
                ),
                Div(
                    :class => "flex flex-wrap items-center gap-3 pt-2",
                    A(
                        :href => docs_href("/getting-started/"),
                        :class => "wt-btn wt-btn-accent",
                        "Get Started",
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

            # Side-by-side Julia -> WasmGC lowering spotlight
            Section(
                :class => "wt-divider pt-14 space-y-6",
                Div(
                    :class => "space-y-2 max-w-2xl",
                    H2(
                        :class => "wt-title text-2xl sm:text-3xl",
                        "Typed Julia in. Validated WasmGC out.",
                    ),
                    P(
                        :class => "wt-body text-[15px] m-0",
                        "Julia structs, arrays, tuples, and closures lower directly to WebAssembly GC heap types with zero linear-memory garbage collector.",
                    ),
                ),
                Div(
                    :class => "grid grid-cols-1 lg:grid-cols-2 gap-4",
                    CodePanel("Julia Source", "kinetic_energy.jl", JULIA_SNIPPET; lang = "julia"),
                    CodePanel("Emitted WasmGC Shape", "wasm-opt -O3", WAT_SNIPPET; lang = "text"),
                ),
            ),

            # Live compiled WasmGC + WasmMakie interactive spotlight
            Section(
                :class => "wt-divider pt-14 space-y-6",
                Div(
                    :class => "space-y-2 max-w-2xl",
                    H2(
                        :class => "wt-title text-2xl sm:text-3xl",
                        "Live numerical simulation in WebAssembly",
                    ),
                    P(
                        :class => "wt-body text-[15px] m-0",
                        "Adjust sigma, rho, or integration steps below. A pure-Julia 4th-order Runge-Kutta solver re-integrates the Lorenz system inside WasmGC and renders both axes directly to Canvas2D via WasmMakie. ",
                        A(
                            :href => docs_href("/showcase/"),
                            :class => "wt-link",
                            "Explore all live demos",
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
                    H2(:class => "wt-title text-2xl sm:text-3xl", "Six-stage closed-world compiler"),
                    P(
                        :class => "wt-body text-[15px] m-0",
                        "Every construct has one lowering path, every emitted instruction is stack-verified by construction, and every binary can pass through Binaryen wasm-opt. ",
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
                        "Built for predictable static compilation, clean host extensibility, and formal correctness from IR to emitted bytes.",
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
