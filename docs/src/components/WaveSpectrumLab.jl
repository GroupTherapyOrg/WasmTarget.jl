# WaveSpectrumLab.jl - Live compiled WasmGC @island synthesizing a damped
# harmonic signal and plotting waveform + harmonic spectrum via WasmMakie v0.2.

import WasmMakie as WM
using WasmMakie: lines!, barplot!

function _build_wave_figure(freq_i::Int64, harm_i::Int64, damp_i::Int64)
    f = Float64(freq_i)
    h_count = harm_i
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
        while k <= h_count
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
    while k <= h_count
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

    btn_cls = "wt-btn wt-btn-sm w-8 px-0 font-mono select-none"

    return Div(
        :class => "wt-stage w-full",
        Div(
            :class => "w-full bg-white px-2 py-2 sm:px-3 sm:py-3",
            Canvas(
                :width => 960,
                :height => 400,
                :style => "display:block;width:100%;height:auto;",
            ),
        ),
        Div(
            :class =>
                "flex flex-wrap justify-center gap-3 w-full px-4 py-3.5 border-t border-[var(--hairline)] bg-[var(--surface-2)]/50",
            Div(
                :class => "wt-control-bar flex items-center gap-2.5 px-3.5 py-2",
                Span(:class => "text-xs font-mono wt-muted", "freq"),
                Button(
                    :on_click => () -> set_freq(max(Int64(1), freq() - Int64(1))),
                    :class => btn_cls,
                    "-",
                ),
                Span(
                    :class =>
                        "text-sm font-mono font-semibold tabular-nums text-[var(--text)] min-w-[2.5ch] text-center",
                    freq,
                ),
                Button(
                    :on_click => () -> set_freq(min(Int64(8), freq() + Int64(1))),
                    :class => btn_cls,
                    "+",
                ),
            ),
            Div(
                :class => "wt-control-bar flex items-center gap-2.5 px-3.5 py-2",
                Span(:class => "text-xs font-mono wt-muted", "harmonics"),
                Button(
                    :on_click => () -> set_harmonics(max(Int64(1), harmonics() - Int64(1))),
                    :class => btn_cls,
                    "-",
                ),
                Span(
                    :class =>
                        "text-sm font-mono font-semibold tabular-nums text-[var(--text)] min-w-[2.5ch] text-center",
                    harmonics,
                ),
                Button(
                    :on_click =>
                        () -> set_harmonics(min(Int64(10), harmonics() + Int64(1))),
                    :class => btn_cls,
                    "+",
                ),
            ),
            Div(
                :class => "wt-control-bar flex items-center gap-2.5 px-3.5 py-2",
                Span(:class => "text-xs font-mono wt-muted", "damping"),
                Button(
                    :on_click => () -> set_damping(max(Int64(0), damping() - Int64(1))),
                    :class => btn_cls,
                    "-",
                ),
                Span(
                    :class =>
                        "text-sm font-mono font-semibold tabular-nums text-[var(--text)] min-w-[2.5ch] text-center",
                    damping,
                ),
                Button(
                    :on_click => () -> set_damping(min(Int64(8), damping() + Int64(1))),
                    :class => btn_cls,
                    "+",
                ),
            ),
        ),
    )
end
