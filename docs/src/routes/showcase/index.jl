# showcase/index.jl - Live compiled WasmGC @island + WasmMakie v0.2 demos.

let LORENZ_SRC = """@island function LorenzExplorer()
    sigma, set_sigma = create_signal(Int64(10))
    rho, set_rho = create_signal(Int64(28))
    steps, set_steps = create_signal(Int64(1800))

    create_effect(
        () -> begin
            fig = _build_lorenz_figure(sigma(), rho(), steps())
            WM.render!(fig, WM.WasmCtx())
        end,
    )
    # Canvas and control bar layout
end""",
    WAVE_SRC = """@island function WaveSpectrumLab()
    freq, set_freq = create_signal(Int64(2))
    harmonics, set_harmonics = create_signal(Int64(4))
    damping, set_damping = create_signal(Int64(2))

    create_effect(
        () -> begin
            fig = _build_wave_figure(freq(), harmonics(), damping())
            WM.render!(fig, WM.WasmCtx())
        end,
    )
    # Canvas and control bar layout
end""",
    NUMERIC_SRC = """@island function NumericKernelBench()
    prime_limit, set_prime_limit = create_signal(Int64(500))
    fib_n, set_fib_n = create_signal(Int64(32))
    quad_n, set_quad_n = create_signal(Int64(40))

    prime_count = create_memo(() -> _wt_count_primes(prime_limit()))
    fib_val = create_memo(() -> _wt_fib_iter(fib_n()))
    quad_val = create_memo(() -> _wt_simpson_damped(quad_n()))
    # Reactive three-kernel layout
end"""

    () -> begin
        sec_cls = "wt-divider pt-12 space-y-5"
        h2_cls = "wt-title text-2xl sm:text-3xl scroll-mt-24"
        c(s) = Code(:class => "wt-code", s)

        sections = [
            ("lorenz", "RK4 Lorenz Attractor"),
            ("wave-spectrum", "Harmonic Spectrum Lab"),
            ("numeric-kernels", "Pure-Julia Numeric Kernels"),
        ]

        PageWithTOC(
            sections,
            Div(
                :class => "max-w-4xl space-y-14",
                Div(
                    :class => "space-y-4 max-w-3xl",
                    P(:class => "wt-eyebrow", "Live WebAssembly · Runs in Your Browser"),
                    H1(:class => "wt-display text-4xl sm:text-5xl", "Live Showcase"),
                    P(
                        :class => "wt-lede",
                        "Every interactive panel on this page is compiled from pure Julia into standalone WebAssembly GC using ",
                        c("WasmTarget.jl v0.6"),
                        ", ",
                        c("Therapy.jl v0.3"),
                        ", and ",
                        c("WasmMakie.jl v0.2"),
                        ".",
                    ),
                ),

                # 01 Lorenz Attractor
                Section(
                    :class => sec_cls,
                    Div(
                        :class => "space-y-1.5",
                        H2(:id => "lorenz", :class => h2_cls, "RK4 Lorenz Attractor"),
                        P(
                            :class => "wt-body text-[15px] max-w-2xl",
                            "A pure-Julia 4th-order Runge-Kutta integrator solves the Lorenz ODE live in WebAssembly whenever you step ",
                            c("sigma"),
                            ", ",
                            c("rho"),
                            ", or ",
                            c("steps"),
                            ", then draws both phase-space and time-series axes through WasmMakie's ",
                            c("canvas2d"),
                            " host module.",
                        ),
                    ),
                    LorenzExplorer(),
                    Details(
                        :class => "wt-source",
                        Summary("View Julia @island source"),
                        CodeBlock(LORENZ_SRC; lang = "julia"),
                    ),
                ),

                # 02 Harmonic Wave & Spectrum Lab
                Section(
                    :class => sec_cls,
                    Div(
                        :class => "space-y-1.5",
                        H2(:id => "wave-spectrum", :class => h2_cls, "Damped Harmonic Spectrum Lab"),
                        P(
                            :class => "wt-body text-[15px] max-w-2xl",
                            "Evaluates ",
                            c("Base.sin"),
                            " and ",
                            c("Base.exp"),
                            " across odd harmonics in WasmGC and updates both the waveform (",
                            c("lines!"),
                            ") and amplitude spectrum (",
                            c("barplot!"),
                            ") in a single ",
                            c("WM.render!(fig, WM.WasmCtx())"),
                            " pass.",
                        ),
                    ),
                    WaveSpectrumLab(),
                    Details(
                        :class => "wt-source",
                        Summary("View Julia @island source"),
                        CodeBlock(WAVE_SRC; lang = "julia"),
                    ),
                ),

                # 03 Pure-Julia Numeric Kernels
                Section(
                    :class => sec_cls,
                    Div(
                        :class => "space-y-1.5",
                        H2(:id => "numeric-kernels", :class => h2_cls, "Pure-Julia Numeric Kernel Workbench"),
                        P(
                            :class => "wt-body text-[15px] max-w-2xl",
                            "Three independent reactive memos running integer trial-division prime counting, exact ",
                            c("Int64"),
                            " Fibonacci iteration, and composite Simpson quadrature inside a single compiled WasmGC module.",
                        ),
                    ),
                    NumericKernelBench(),
                    Details(
                        :class => "wt-source",
                        Summary("View Julia @island source"),
                        CodeBlock(NUMERIC_SRC; lang = "julia"),
                    ),
                ),
            ),
        )
    end
end
