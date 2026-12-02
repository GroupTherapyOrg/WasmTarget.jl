# index.jl - WasmTarget.jl homepage.

let PILLARS = [
        (
            num = "01",
            title = "Static Trim Verification",
            summary = "Infers your entry function at a fixed world age and checks static dispatch with Julia's TrimVerifier before generating any WebAssembly.",
            href = "/architecture/",
        ),
        (
            num = "02",
            title = "Host Interop & Method Overlays",
            summary = "Declare typed JavaScript imports with host_modules, exchange UTF-8 strings via wasm:js-string, and add Wasm-only implementations through WasmTarget.METHOD_TABLE.",
            href = "/interop/",
        ),
        (
            num = "03",
            title = "Formally Checked & Differentially Tested",
            summary = "Core compiler passes are backed by 50 TLA+ formal specifications, automated verification checks, Supposition.jl differential fuzzing against native Julia, and Aqua.jl QA.",
            href = "/architecture/#verification",
        ),
        (
            num = "04",
            title = "GroupTherapy Ecosystem & Benchmarks",
            summary = "Powers Therapy.jl interactive web components, WasmMakie.jl Canvas2D plotting, and Snapshot.jl client-side notebooks without an LLVM wasm backend.",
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
  (local \$i i32) (local \$n i32) (local \$b (ref null \$Body))
  (local \$vx f64) (local \$vy f64) (local \$total f64)
  (local.set \$n (struct.get \$Vector_Body \$len (local.get \$bodies)))
  (loop \$L
    (if (i32.lt_s (local.get \$i) (local.get \$n))
      (then
        (local.set \$b (array.get \$BodyArr
          (struct.get \$Vector_Body \$data (local.get \$bodies)) (local.get \$i)))
        (local.set \$vx (struct.get \$Body \$vx (local.get \$b)))
        (local.set \$vy (struct.get \$Body \$vy (local.get \$b)))
        (local.set \$total (f64.add (local.get \$total)
          (f64.mul (f64.mul (f64.const 0.5) (struct.get \$Body \$mass (local.get \$b)))
            (f64.add (f64.mul (local.get \$vx) (local.get \$vx))
                     (f64.mul (local.get \$vy) (local.get \$vy))))))
        (local.set \$i (i32.add (local.get \$i) (i32.const 1)))
        (br \$L))))
  (local.get \$total))"""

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
                    "A pure-Julia WasmGC compiler built directly on Julia 1.12 and 1.13 type inference, TrimVerifier, and Binaryen wasm-opt. No LLVM wasm backend and no custom garbage collector.",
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

            # Side-by-side Julia -> WasmGC spotlight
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
                        "Julia structs, arrays, tuples, and closures compile directly to WebAssembly GC heap types with no linear-memory garbage collector.",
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
