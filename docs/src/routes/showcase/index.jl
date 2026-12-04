# showcase/index.jl - Live compiled WasmGC @island showcase (WasmMakie + Therapy).

() -> begin
    LORENZ_SRC = """import WasmMakie as WM
using WasmMakie: lines!

function _build_lorenz_figure(sigma_i::Int64, rho_i::Int64, steps_i::Int64)
    sigma = Float64(sigma_i)
    rho = Float64(rho_i)
    beta = 8.0 / 3.0
    dt = 0.008

    xs = Float64[]
    zs = Float64[]
    ts = Float64[]

    x = 1.0
    y = 1.0
    z = 1.0
    t = 0.0

    i = Int64(1)
    while i <= steps_i
        push!(xs, x)
        push!(zs, z)
        push!(ts, t)

        # 4th-order Runge-Kutta step in pure Julia
        dx1 = sigma * (y - x)
        dy1 = x * (rho - z) - y
        dz1 = x * y - beta * z

        x2 = x + 0.5 * dt * dx1
        y2 = y + 0.5 * dt * dy1
        z2 = z + 0.5 * dt * dz1
        dx2 = sigma * (y2 - x2)
        dy2 = x2 * (rho - z2) - y2
        dz2 = x2 * y2 - beta * z2

        x3 = x + 0.5 * dt * dx2
        y3 = y + 0.5 * dt * dy2
        z3 = z + 0.5 * dt * dz2
        dx3 = sigma * (y3 - x3)
        dy3 = x3 * (rho - z3) - y3
        dz3 = x3 * y3 - beta * z3

        x4 = x + dt * dx3
        y4 = y + dt * dy3
        z4 = z + dt * dz3
        dx4 = sigma * (y4 - x4)
        dy4 = x4 * (rho - z4) - y4
        dz4 = x4 * y4 - beta * z4

        x = x + (dt / 6.0) * (dx1 + 2.0 * dx2 + 2.0 * dx3 + dx4)
        y = y + (dt / 6.0) * (dy1 + 2.0 * dy2 + 2.0 * dy3 + dy4)
        z = z + (dt / 6.0) * (dz1 + 2.0 * dz2 + 2.0 * dz3 + dz4)
        t = t + dt
        i = i + Int64(1)
    end

    fig = WM.Figure(size = (960.0, 420.0))

    ax1 = WM.Axis(
        fig[1, 1];
        title = "Lorenz Phase Portrait (x vs z)",
        subtitle = "Pure-Julia RK4 compiled to WasmGC",
        xlabel = "x",
        ylabel = "z",
    )
    lines!(ax1, xs, zs; color = :purple, linewidth = 1.4)

    ax2 = WM.Axis(
        fig[1, 2];
        title = "Trajectory z(t)",
        subtitle = "Rendered via WasmMakie canvas2d host module",
        xlabel = "t",
        ylabel = "z(t)",
    )
    lines!(ax2, ts, zs; color = :blue, linewidth = 1.4)

    return fig
end

@island function LorenzExplorer()
    sigma, set_sigma = create_signal(Int64(10))
    rho, set_rho = create_signal(Int64(28))
    steps, set_steps = create_signal(Int64(1800))

    create_effect(
        () -> begin
            fig = _build_lorenz_figure(sigma(), rho(), steps())
            WM.render!(fig, WM.WasmCtx())
        end,
    )

    return Div(
        Canvas(:width => 960, :height => 420),
        Div(
            Div(
                Span("sigma"),
                Button(
                    :on_click => () -> set_sigma(max(Int64(4), sigma() - Int64(1))),
                    "-",
                ),
                Span(sigma),
                Button(
                    :on_click => () -> set_sigma(min(Int64(20), sigma() + Int64(1))),
                    "+",
                ),
            ),
            Div(
                Span("rho"),
                Button(:on_click => () -> set_rho(max(Int64(10), rho() - Int64(2))), "-"),
                Span(rho),
                Button(:on_click => () -> set_rho(min(Int64(44), rho() + Int64(2))), "+"),
            ),
            Div(
                Span("steps"),
                Button(
                    :on_click => () -> set_steps(max(Int64(600), steps() - Int64(300))),
                    "-",
                ),
                Span(steps),
                Button(
                    :on_click => () -> set_steps(min(Int64(3000), steps() + Int64(300))),
                    "+",
                ),
            ),
        ),
    )
end"""

    WAVE_SRC = """import WasmMakie as WM
using WasmMakie: lines!, barplot!

function _build_wave_figure(freq_i::Int64, harm_i::Int64, damp_i::Int64)
    f = Float64(freq_i)
    damp = Float64(damp_i) * 0.12

    n = Int64(220)
    xs = Float64[]
    ys = Float64[]
    i = Int64(0)
    while i <= n
        x = Float64(i) / Float64(n) * 6.283185307179586
        env = exp(-damp * x)
        val = 0.0
        k = Int64(1)
        while k <= harm_i
            kf = Float64(2 * k - Int64(1))
            val = val + sin(kf * f * x) / kf
            k = k + Int64(1)
        end
        push!(xs, x)
        push!(ys, val * env)
        i = i + Int64(1)
    end

    ks = Float64[]
    amps = Float64[]
    k = Int64(1)
    while k <= harm_i
        kf = Float64(2 * k - Int64(1))
        push!(ks, kf)
        push!(amps, 1.0 / kf)
        k = k + Int64(1)
    end

    fig = WM.Figure(size = (960.0, 400.0))

    ax1 = WM.Axis(
        fig[1, 1];
        title = "Damped Odd-Harmonic Synthesis",
        subtitle = "Compiled Base.sin + Base.exp in WasmGC",
        xlabel = "x (rad)",
        ylabel = "y(x)",
    )
    lines!(ax1, xs, ys; color = :purple, linewidth = 2.0)

    ax2 = WM.Axis(
        fig[1, 2];
        title = "Harmonic Weights (1 / k)",
        subtitle = "WasmMakie barplot! over WasmCtx",
        xlabel = "harmonic order k",
        ylabel = "amplitude",
    )
    barplot!(ax2, ks, amps; color = :blue)

    return fig
end

@island hydrate = :visible function WaveSpectrumLab()
    freq, set_freq = create_signal(Int64(2))
    harmonics, set_harmonics = create_signal(Int64(4))
    damping, set_damping = create_signal(Int64(2))

    create_effect(
        () -> begin
            fig = _build_wave_figure(freq(), harmonics(), damping())
            WM.render!(fig, WM.WasmCtx())
        end,
    )

    return Div(
        Canvas(:width => 960, :height => 400),
        Div(
            Div(
                Span("freq"),
                Button(:on_click => () -> set_freq(max(Int64(1), freq() - Int64(1))), "-"),
                Span(freq),
                Button(:on_click => () -> set_freq(min(Int64(8), freq() + Int64(1))), "+"),
            ),
            Div(
                Span("harmonics"),
                Button(
                    :on_click => () -> set_harmonics(max(Int64(1), harmonics() - Int64(1))),
                    "-",
                ),
                Span(harmonics),
                Button(
                    :on_click =>
                        () -> set_harmonics(min(Int64(10), harmonics() + Int64(1))),
                    "+",
                ),
            ),
            Div(
                Span("damping"),
                Button(
                    :on_click => () -> set_damping(max(Int64(0), damping() - Int64(1))),
                    "-",
                ),
                Span(damping),
                Button(
                    :on_click => () -> set_damping(min(Int64(8), damping() + Int64(1))),
                    "+",
                ),
            ),
        ),
    )
end"""

    IMAGE_STUDIO_SRC = """import WasmMakie as WM
using WasmMakie: heatmap!

function _build_image_studio_figure(pattern_id::Int64, filter_id::Int64, strength::Int64)
    n = Int64(40)
    src = _wt_make_pattern(pattern_id, n)
    out = if filter_id == Int64(1)
        _wt_gaussian_blur(src, n, strength)
    elseif filter_id == Int64(2)
        _wt_sobel_edges(src, n, strength)
    else
        _wt_otsu_threshold(src, n, strength)
    end

    fig = WM.Figure(size = (920.0, 400.0))
    ax1 = WM.Axis(fig[1, 1]; title = "Input Field (40x40)", xlabel = "x", ylabel = "y")
    heatmap!(ax1, src)
    ax2 = WM.Axis(fig[1, 2]; title = "WasmGC Filter Output", xlabel = "x", ylabel = "y")
    heatmap!(ax2, out)
    return fig
end

@island function ImageStudio()
    pattern_id, set_pattern = create_signal(Int64(1))
    filter_id, set_filter = create_signal(Int64(2))
    strength, set_strength = create_signal(Int64(2))

    create_effect(() -> begin
        fig = _build_image_studio_figure(pattern_id(), filter_id(), strength())
        WM.render!(fig, WM.WasmCtx())
    end)

    return Div(
        Canvas(:width => 920, :height => 400),
        Button(:on_click => () -> set_filter(Int64(1)), "Gaussian Blur"),
        Button(:on_click => () -> set_filter(Int64(2)), "Sobel Edges"),
        Button(:on_click => () -> set_filter(Int64(3)), "Otsu Threshold"),
    )
end"""

    NUMERIC_SRC = """function _wt_count_primes(limit::Int64)::Int64
    limit < Int64(2) && return Int64(0)
    total = Int64(0)
    n = Int64(2)
    while n <= limit
        is_p = true
        d = Int64(2)
        while d * d <= n
            if n % d == Int64(0)
                is_p = false
                break
            end
            d = d + Int64(1)
        end
        if is_p
            total = total + Int64(1)
        end
        n = n + Int64(1)
    end
    return total
end

function _wt_fib_iter(n::Int64)::Int64
    n <= Int64(1) && return n
    a = Int64(0)
    b = Int64(1)
    i = Int64(2)
    while i <= n
        c = a + b
        a = b
        b = c
        i = i + Int64(1)
    end
    return b
end

function _wt_simpson_damped(n_intervals::Int64)::Float64
    n = n_intervals < Int64(2) ?
        Int64(2) :
        (n_intervals % Int64(2) == Int64(0) ? n_intervals : n_intervals + Int64(1))
    b = 12.566370614359172
    h = b / Float64(n)
    acc = 0.0
    i = Int64(0)
    while i <= n
        x = h * Float64(i)
        fx = sin(x) * exp(-0.25 * x)
        w = (i == Int64(0) || i == n) ? 1.0 : (i % Int64(2) == Int64(1) ? 4.0 : 2.0)
        acc = acc + w * fx
        i = i + Int64(1)
    end
    val = acc * (h / 3.0)
    return floor(val * 100000.0 + 0.5) / 100000.0
end

@island function NumericKernelBench()
    prime_limit, set_prime_limit = create_signal(Int64(500))
    fib_n, set_fib_n = create_signal(Int64(32))
    quad_n, set_quad_n = create_signal(Int64(40))

    prime_count = create_memo(() -> _wt_count_primes(prime_limit()))
    fib_val = create_memo(() -> _wt_fib_iter(fib_n()))
    quad_val = create_memo(() -> _wt_simpson_damped(quad_n()))

    return Div(
        Div(
            P("pi(", prime_limit, ") = ", prime_count),
            Button(
                :on_click =>
                    () -> set_prime_limit(max(Int64(100), prime_limit() - Int64(100))),
                "-",
            ),
            Button(
                :on_click =>
                    () -> set_prime_limit(min(Int64(5000), prime_limit() + Int64(100))),
                "+",
            ),
        ),
        Div(
            P("F(", fib_n, ") = ", fib_val),
            Button(:on_click => () -> set_fib_n(max(Int64(1), fib_n() - Int64(1))), "-"),
            Button(:on_click => () -> set_fib_n(min(Int64(60), fib_n() + Int64(1))), "+"),
        ),
        Div(
            P("intervals = ", quad_n, " -> ", quad_val),
            Button(:on_click => () -> set_quad_n(max(Int64(4), quad_n() - Int64(4))), "-"),
            Button(
                :on_click => () -> set_quad_n(min(Int64(200), quad_n() + Int64(4))),
                "+",
            ),
        ),
    )
end"""

    begin
        sec_cls = "wt-divider pt-12 space-y-6"
        h2_cls = "wt-title text-2xl sm:text-3xl scroll-mt-24"
        c(s) = Code(:class => "wt-code", s)

        sections = [
            ("lorenz", "3D Lorenz Attractor"),
            ("image-studio", "Image Processing Studio"),
            ("wave-spectrum", "Harmonic Spectrum Lab"),
            ("numeric-kernels", "Numeric Kernels"),
        ]

        PageWithTOC(
            sections,
            Div(
                :class => "max-w-4xl space-y-12",
                Div(
                    :class => "space-y-4",
                    P(:class => "wt-eyebrow", "Live Showcase · Zero JavaScript Math"),
                    H1(:class => "wt-display text-4xl sm:text-5xl", "Interactive WasmGC Showcase"),
                    P(
                        :class => "wt-lede",
                        "Every interactive panel on this page is compiled from pure Julia into standalone WebAssembly GC using ",
                        c("WasmTarget.jl"),
                        ", ",
                        c("Therapy.jl"),
                        ", and ",
                        c("WasmMakie.jl"),
                        ".",
                    ),
                ),

                # 01 Lorenz Attractor
                Section(
                    :class => sec_cls,
                    Div(
                        :class => "space-y-1.5",
                        H2(:id => "lorenz", :class => h2_cls, "3D RK4 Lorenz Attractor"),
                        P(
                            :class => "wt-body text-[15px] max-w-2xl",
                            "A pure-Julia 4th-order Runge-Kutta integrator solves the Lorenz ODE live in WebAssembly whenever you step ",
                            c("sigma"),
                            ", ",
                            c("rho"),
                            ", or ",
                            c("steps"),
                            ", then draws a 3D ",
                            c("Axis3"),
                            " phase-space trajectory and 2D time series through WasmMakie's ",
                            c("canvas2d"),
                            " host module.",
                        ),
                    ),
                    LorenzExplorer(),
                    Details(
                        :class => "wt-source",
                        Summary("View Julia @island source"),
                        CodeBlock(LORENZ_SRC; lang = "julia", scroll = true),
                    ),
                ),

                # 02 Pure-Julia Image Processing Studio
                Section(
                    :class => sec_cls,
                    Div(
                        :class => "space-y-1.5",
                        H2(:id => "image-studio", :class => h2_cls, "WasmGC Image Processing Studio"),
                        P(
                            :class => "wt-body text-[15px] max-w-2xl",
                            "Runs separable Gaussian blur, 3x3 Sobel edge magnitude, and Otsu inter-class variance thresholding in compiled WasmGC over synthetic 40x40 grayscale fields, rendering input and output side by side with ",
                            c("WasmMakie.heatmap!"),
                            ".",
                        ),
                    ),
                    ImageStudio(),
                    Details(
                        :class => "wt-source",
                        Summary("View Julia @island source"),
                        CodeBlock(IMAGE_STUDIO_SRC; lang = "julia", scroll = true),
                    ),
                ),

                # 03 Harmonic Wave & Spectrum Lab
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
                        CodeBlock(WAVE_SRC; lang = "julia", scroll = true),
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
                        CodeBlock(NUMERIC_SRC; lang = "julia", scroll = true),
                    ),
                ),
            ),
        )
    end
end
