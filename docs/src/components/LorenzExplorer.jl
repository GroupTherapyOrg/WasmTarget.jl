# LorenzExplorer.jl - Live compiled WasmGC @island solving the Lorenz ODE with
# pure-Julia 4th-order Runge-Kutta and drawing 3D Axis3 + 2D trajectory via WasmMakie
# (72-op "canvas2d" host module + WasmCtx).

import WasmMakie as WM
using WasmMakie: lines!

function _build_lorenz_figure(sigma_i::Int64, rho_i::Int64, steps_i::Int64)
    sigma = Float64(sigma_i)
    rho = Float64(rho_i)
    beta = 2.6666666666666665
    dt = 0.008

    n = steps_i
    xs = Float64[]
    ys = Float64[]
    zs = Float64[]
    ts = Float64[]

    x = 1.0
    y = 1.0
    z = 1.0
    t = 0.0

    i = Int64(1)
    while i <= n
        push!(xs, x)
        push!(ys, y)
        push!(zs, z)
        push!(ts, t)

        # Classic 4th-order Runge-Kutta step in pure Julia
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

    ax1 = WM.Axis3(
        fig[1, 1];
        title = "3D Lorenz Strange Attractor",
        xlabel = "x",
        ylabel = "y",
        zlabel = "z",
        azimuth = 0.65,
        elevation = 0.35,
    )
    lines!(ax1, xs, ys, zs; color = :purple, linewidth = 1.4)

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

    btn_cls = "wt-btn wt-btn-sm w-8 px-0 font-mono select-none"

    return Div(
        :class => "wt-stage w-full",
        Div(
            :class => "w-full bg-white px-2 py-2 sm:px-3 sm:py-3",
            Canvas(
                :width => 960,
                :height => 420,
                :style => "display:block;width:100%;height:auto;",
            ),
        ),
        Div(
            :class => "flex flex-wrap justify-center gap-3 w-full px-4 py-3.5 border-t border-[var(--hairline)] bg-[var(--surface-2)]/50",
            Div(
                :class => "wt-control-bar flex items-center gap-2.5 px-3.5 py-2",
                Span(:class => "text-xs font-mono wt-muted", "sigma"),
                Button(
                    :on_click => () -> set_sigma(max(Int64(4), sigma() - Int64(1))),
                    :class => btn_cls,
                    "-",
                ),
                Span(
                    :class =>
                        "text-sm font-mono font-semibold tabular-nums text-[var(--text)] min-w-[2.5ch] text-center",
                    sigma,
                ),
                Button(
                    :on_click => () -> set_sigma(min(Int64(20), sigma() + Int64(1))),
                    :class => btn_cls,
                    "+",
                ),
            ),
            Div(
                :class => "wt-control-bar flex items-center gap-2.5 px-3.5 py-2",
                Span(:class => "text-xs font-mono wt-muted", "rho"),
                Button(
                    :on_click => () -> set_rho(max(Int64(10), rho() - Int64(2))),
                    :class => btn_cls,
                    "-",
                ),
                Span(
                    :class =>
                        "text-sm font-mono font-semibold tabular-nums text-[var(--text)] min-w-[2.5ch] text-center",
                    rho,
                ),
                Button(
                    :on_click => () -> set_rho(min(Int64(44), rho() + Int64(2))),
                    :class => btn_cls,
                    "+",
                ),
            ),
            Div(
                :class => "wt-control-bar flex items-center gap-2.5 px-3.5 py-2",
                Span(:class => "text-xs font-mono wt-muted", "steps"),
                Button(
                    :on_click => () -> set_steps(max(Int64(600), steps() - Int64(300))),
                    :class => btn_cls,
                    "-",
                ),
                Span(
                    :class =>
                        "text-sm font-mono font-semibold tabular-nums text-[var(--text)] min-w-[4ch] text-center",
                    steps,
                ),
                Button(
                    :on_click => () -> set_steps(min(Int64(3000), steps() + Int64(300))),
                    :class => btn_cls,
                    "+",
                ),
            ),
        ),
    )
end
