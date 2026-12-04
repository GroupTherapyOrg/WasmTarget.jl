# WaveSpectrumLab.jl - Live compiled WasmGC @island synthesizing a damped
# harmonic signal, computing its real FFT magnitude spectrum with FFTL.rfft,
# and rendering waveform + spectrum via WasmMakie.

using FFTL
import WasmMakie as WM
using WasmMakie: lines!, barplot!

function _build_wave_figure(freq_i::Int64, harm_i::Int64, damp_i::Int64)
    f = Float64(freq_i)
    damp = Float64(damp_i) * 0.12
    n = Int64(128)
    two_pi = 6.283185307179586

    xs = Vector{Float64}(undef, n)
    ys = Vector{Float64}(undef, n)
    for i in Int64(0):(n - Int64(1))
        x = Float64(i) / Float64(n) * two_pi
        env = exp(-damp * x)
        val = 0.0
        for k in Int64(1):harm_i
            kf = Float64(2 * k - Int64(1))
            val += sin(kf * f * x) / kf
        end
        xs[i + Int64(1)] = x
        ys[i + Int64(1)] = val * env
    end

    spec = FFTL.rfft(ys)
    nbins = Int64(32)
    freqs = Vector{Float64}(undef, nbins)
    mags = Vector{Float64}(undef, nbins)
    scale = 2.0 / Float64(n)
    for k in Int64(1):nbins
        freqs[k] = Float64(k)
        mags[k] = abs(spec[k + Int64(1)]) * scale
    end

    fig = WM.Figure(size = (960.0, 400.0))

    ax1 = WM.Axis(
        fig[1, 1];
        title = "Damped Odd-Harmonic Signal (N = 128)",
        subtitle = "Synthesized in WasmGC",
        xlabel = "x (rad)",
        ylabel = "y(x)",
    )
    lines!(ax1, xs, ys; color = :purple, linewidth = 2.0)

    ax2 = WM.Axis(
        fig[1, 2];
        title = "Live Magnitude Spectrum (FFTL.rfft)",
        subtitle = "Compiled FFTL.jl running in WasmGC",
        xlabel = "frequency bin k",
        ylabel = "|Y[k]| * 2/N",
    )
    barplot!(ax2, freqs, mags; color = :blue)

    return fig
end

@island hydrate = :visible function WaveSpectrumLab()
    freq, set_freq = create_signal(Int64(2))
    harmonics, set_harmonics = create_signal(Int64(3))
    damping, set_damping = create_signal(Int64(1))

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
                    :on_click => () -> set_freq(min(Int64(5), freq() + Int64(1))),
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
                        () -> set_harmonics(min(Int64(5), harmonics() + Int64(1))),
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
