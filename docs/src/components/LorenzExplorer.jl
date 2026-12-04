# LorenzExplorer.jl - Live compiled WasmGC @island solving the Lorenz ODE with
# OrdinaryDiffEqTsit5.Tsit5() and StaticArrays.SVector, rendered with WasmMakie.

using OrdinaryDiffEqTsit5
using StaticArrays
import WasmMakie as WM
using WasmMakie: lines!

function _lorenz_rhs(u::SVector{3, Float64}, p::SVector{3, Float64}, t::Float64)
    σ, ρ, β = p[1], p[2], p[3]
    return SVector{3, Float64}(
        σ * (u[2] - u[1]),
        u[1] * (ρ - u[3]) - u[2],
        u[1] * u[2] - β * u[3],
    )
end

function _build_lorenz_figure(sigma_i::Int64, rho_i::Int64, tend_i::Int64)
    u0 = SVector{3, Float64}(1.0, 1.0, 1.0)
    p = SVector{3, Float64}(Float64(sigma_i), Float64(rho_i), 8.0 / 3.0)
    prob = ODEProblem{false}(_lorenz_rhs, u0, (0.0, Float64(tend_i)), p)
    sol = solve(prob, Tsit5(); abstol = 1e-6, reltol = 1e-6, saveat = 0.02)

    n = length(sol.t)
    xs = Vector{Float64}(undef, n)
    ys = Vector{Float64}(undef, n)
    zs = Vector{Float64}(undef, n)
    for i in Int64(1):n
        u = sol.u[i]
        xs[i] = u[1]
        ys[i] = u[2]
        zs[i] = u[3]
    end

    fig = WM.Figure(size = (960.0, 420.0))

    ax1 = WM.Axis3(
        fig[1, 1];
        title = "Lorenz Attractor (OrdinaryDiffEqTsit5)",
        xlabel = "x",
        ylabel = "y",
        zlabel = "z",
        azimuth = 0.72,
        elevation = 0.32,
    )
    lines!(ax1, xs, ys, zs; color = :purple, linewidth = 1.5)

    ax2 = WM.Axis(
        fig[1, 2];
        title = "z(t) Trajectory (Tsit5, abstol = 1e-6)",
        xlabel = "t",
        ylabel = "z(t)",
    )
    lines!(ax2, sol.t, zs; color = :blue, linewidth = 1.4)

    return fig
end

@island function LorenzExplorer()
    sigma, set_sigma = create_signal(Int64(10))
    rho, set_rho = create_signal(Int64(28))
    tend, set_tend = create_signal(Int64(24))

    create_effect(
        () -> begin
            fig = _build_lorenz_figure(sigma(), rho(), tend())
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
                Span(:class => "text-xs font-mono wt-muted", "t_end"),
                Button(
                    :on_click => () -> set_tend(max(Int64(8), tend() - Int64(4))),
                    :class => btn_cls,
                    "-",
                ),
                Span(
                    :class =>
                        "text-sm font-mono font-semibold tabular-nums text-[var(--text)] min-w-[3ch] text-center",
                    tend,
                ),
                Button(
                    :on_click => () -> set_tend(min(Int64(40), tend() + Int64(4))),
                    :class => btn_cls,
                    "+",
                ),
            ),
        ),
    )
end
