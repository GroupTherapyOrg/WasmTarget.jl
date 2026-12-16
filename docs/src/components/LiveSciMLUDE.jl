# LiveSciMLUDE.jl - Live real-time Universal Differential Equation (UDE) trainer
# compiled directly to WasmGC + SIMD128.
#
# Full pure SciML stack:
#   - Lux.jl neural network (1 => 8 tanh => 1)
#   - OrdinaryDiffEqTsit5.Tsit5() inside the multiple-shooting loss AND live rollout
#   - Enzyme.jl reverse-mode AD through all 7 Tsit5 stages
#   - Optimisers.Adam() parameter update
#   - Lowered via Reactant.jl -> WasmTarget.lower_reactant(...; backend = :wasm_simd)
#   - Reactive Therapy.jl @island with live WasmMakie Canvas2D plots

using OrdinaryDiffEqTsit5
using StaticArrays
import WasmMakie as WM
using WasmMakie: lines!, scatter!, vlines!, xlims!, ylims!, axislegend

include(joinpath(@__DIR__, "..", "generated", "sciml_ude_kernel.jl"))

const _UDE_MAX_STEPS = Int64(320)
const _UDE_STEPS_PER_FRAME = Int64(4)

mutable struct _LiveUDEState
    w1::Vector{Float32}
    b1::Vector{Float32}
    w2::Vector{Float32}
    b2::Vector{Float32}
    m1::Vector{Float32}
    v1::Vector{Float32}
    b1a::Vector{Float32}
    b2a::Vector{Float32}
    m2::Vector{Float32}
    v2::Vector{Float32}
    b1b::Vector{Float32}
    b2b::Vector{Float32}
    m3::Vector{Float32}
    v3::Vector{Float32}
    b1c::Vector{Float32}
    b2c::Vector{Float32}
    m4::Vector{Float32}
    v4::Vector{Float32}
    b1d::Vector{Float32}
    b2d::Vector{Float32}
    u_batch::Vector{Float32}
    y_next::Vector{Float32}
    zeta_v::Vector{Float32}
    w0_v::Vector{Float32}
    step::Int64
    loss::Float64
    last_zeta::Int64
    last_w0::Int64
    last_reset::Int64
    last_manual::Int64
end

function _ude_true_rhs(u::SVector{2, Float64}, p::SVector{2, Float64}, t::Float64)
    zeta, w0 = p[1], p[2]
    return SVector{2, Float64}(
        u[2],
        -2.0 * zeta * w0 * u[2] - (w0 * w0) * sin(u[1]),
    )
end


function _ude_rollout_rhs(u::SVector{2, Float64}, p::SVector{27, Float64}, t::Float64)
    zeta = p[1]
    w0 = p[2]
    th = u[1]
    acc = p[27]
    @inbounds for j in Int64(1):Int64(8)
        acc += p[Int64(18) + j] * tanh(p[Int64(2) + j] * th + p[Int64(10) + j])
    end
    return SVector{2, Float64}(u[2], -2.0 * zeta * w0 * u[2] + acc)
end

function _ude_pack_p(zeta::Float64, w0::Float64, st::_LiveUDEState)::SVector{27, Float64}
    w1 = st.w1
    b1 = st.b1
    w2 = st.w2
    b2 = st.b2
    return SVector{27, Float64}(
        zeta, w0,
        Float64(w1[1]), Float64(w1[2]), Float64(w1[3]), Float64(w1[4]),
        Float64(w1[5]), Float64(w1[6]), Float64(w1[7]), Float64(w1[8]),
        Float64(b1[1]), Float64(b1[2]), Float64(b1[3]), Float64(b1[4]),
        Float64(b1[5]), Float64(b1[6]), Float64(b1[7]), Float64(b1[8]),
        Float64(w2[1]), Float64(w2[2]), Float64(w2[3]), Float64(w2[4]),
        Float64(w2[5]), Float64(w2[6]), Float64(w2[7]), Float64(w2[8]),
        Float64(b2[1]),
    )
end

@inline function _ude_eval_force(
    w1::Vector{Float32},
    b1::Vector{Float32},
    w2::Vector{Float32},
    b2::Vector{Float32},
    theta::Float64,
)::Float64
    th = Float32(theta)
    acc = b2[1]
    @inbounds for j in Int64(1):Int64(8)
        acc += w2[j] * tanh(w1[j] * th + b1[j])
    end
    return Float64(acc)
end

function _ude_copy_f32(src::Vector{Float32})::Vector{Float32}
    n = length(src)
    dst = Vector{Float32}(undef, n)
    @inbounds for i in Int64(1):n
        dst[i] = src[i]
    end
    return dst
end

function _ude_fill_shooting_data!(
    u_batch::Vector{Float32},
    y_next::Vector{Float32},
    zeta::Float64,
    w0::Float64,
)
    u0 = SVector{2, Float64}(2.3, 0.0)
    p = SVector{2, Float64}(zeta, w0)
    prob = ODEProblem{false}(_ude_true_rhs, u0, (0.0, 2.4), p)
    sol = solve(prob, Tsit5(); dt = 0.15, adaptive = false, saveat = 0.15)
    @inbounds for k in Int64(1):Int64(16)
        uk = sol.u[k]
        un = sol.u[k + Int64(1)]
        idx = Int64(2) * (k - Int64(1))
        u_batch[idx + Int64(1)] = Float32(uk[1])
        u_batch[idx + Int64(2)] = Float32(uk[2])
        y_next[idx + Int64(1)] = Float32(un[1])
        y_next[idx + Int64(2)] = Float32(un[2])
    end
    return nothing
end

function _ude_init_state()::_LiveUDEState
    ub = zeros(Float32, 32)
    yn = zeros(Float32, 32)
    _ude_fill_shooting_data!(ub, yn, 0.12, 3.0)
    return _LiveUDEState(
        _ude_copy_f32(SciMLUDEKernel.INIT_W1),
        _ude_copy_f32(SciMLUDEKernel.INIT_B1),
        _ude_copy_f32(SciMLUDEKernel.INIT_W2),
        _ude_copy_f32(SciMLUDEKernel.INIT_B2),
        zeros(Float32, 8), zeros(Float32, 8), Float32[0.9f0], Float32[0.999f0],
        zeros(Float32, 8), zeros(Float32, 8), Float32[0.9f0], Float32[0.999f0],
        zeros(Float32, 8), zeros(Float32, 8), Float32[0.9f0], Float32[0.999f0],
        zeros(Float32, 1), zeros(Float32, 1), Float32[0.9f0], Float32[0.999f0],
        ub,
        yn,
        Float32[0.12f0],
        Float32[3.0f0],
        Int64(0),
        0.4210,
        Int64(12),
        Int64(30),
        Int64(0),
        Int64(0),
    )
end

const _UDE_STATE = _ude_init_state()

function _ude_reset!(st::_LiveUDEState, zeta_pct::Int64, w0_tenth::Int64, reset_gen::Int64, manual_gen::Int64)
    zeta = Float64(zeta_pct) * 0.01
    w0 = Float64(w0_tenth) * 0.1
    st.w1 = _ude_copy_f32(SciMLUDEKernel.INIT_W1)
    st.b1 = _ude_copy_f32(SciMLUDEKernel.INIT_B1)
    st.w2 = _ude_copy_f32(SciMLUDEKernel.INIT_W2)
    st.b2 = _ude_copy_f32(SciMLUDEKernel.INIT_B2)
    st.m1 = zeros(Float32, 8); st.v1 = zeros(Float32, 8); st.b1a = Float32[0.9f0]; st.b2a = Float32[0.999f0]
    st.m2 = zeros(Float32, 8); st.v2 = zeros(Float32, 8); st.b1b = Float32[0.9f0]; st.b2b = Float32[0.999f0]
    st.m3 = zeros(Float32, 8); st.v3 = zeros(Float32, 8); st.b1c = Float32[0.9f0]; st.b2c = Float32[0.999f0]
    st.m4 = zeros(Float32, 1); st.v4 = zeros(Float32, 1); st.b1d = Float32[0.9f0]; st.b2d = Float32[0.999f0]
    _ude_fill_shooting_data!(st.u_batch, st.y_next, zeta, w0)
    st.zeta_v = Float32[Float32(zeta)]
    st.w0_v = Float32[Float32(w0)]
    st.step = Int64(0)
    # Compute initial untrained MSE directly via one forward Tsit5 check without mutating weights
    p_ude = _ude_pack_p(zeta, w0, st)
    mse_acc = 0.0
    @inbounds for k in Int64(1):Int64(16)
        idx = Int64(2) * (k - Int64(1))
        uk = SVector{2, Float64}(Float64(st.u_batch[idx + Int64(1)]), Float64(st.u_batch[idx + Int64(2)]))
        sol_k = solve(ODEProblem{false}(_ude_rollout_rhs, uk, (0.0, 0.15), p_ude), Tsit5(); dt = 0.15, adaptive = false, save_everystep = false)
        u_pred = sol_k.u[end]
        d1 = u_pred[1] - Float64(st.y_next[idx + Int64(1)])
        d2 = u_pred[2] - Float64(st.y_next[idx + Int64(2)])
        mse_acc += d1 * d1 + d2 * d2
    end
    st.loss = mse_acc / 32.0
    st.last_zeta = zeta_pct
    st.last_w0 = w0_tenth
    st.last_reset = reset_gen
    st.last_manual = manual_gen
    return nothing
end

function _ude_train_steps!(st::_LiveUDEState, nsteps::Int64)
    for _ in Int64(1):nsteps
        st.step >= _UDE_MAX_STEPS && break
        out = SciMLUDEKernel._run_native(
            st.w1, st.b1, st.w2, st.b2,
            st.m1, st.v1, st.b1a, st.b2a,
            st.m2, st.v2, st.b1b, st.b2b,
            st.m3, st.v3, st.b1c, st.b2c,
            st.m4, st.v4, st.b1d, st.b2d,
            st.u_batch, st.y_next, st.zeta_v, st.w0_v,
        )
        st.loss = Float64(out[1][1])
        st.w1 = out[2];  st.b1 = out[3];  st.w2 = out[4];  st.b2 = out[5]
        st.m1 = out[6];  st.v1 = out[7];  st.b1a = out[8]; st.b2a = out[9]
        st.m2 = out[10]; st.v2 = out[11]; st.b1b = out[12]; st.b2b = out[13]
        st.m3 = out[14]; st.v3 = out[15]; st.b1c = out[16]; st.b2c = out[17]
        st.m4 = out[18]; st.v4 = out[19]; st.b1d = out[20]; st.b2d = out[21]
        st.step += Int64(1)
    end
    return nothing
end

function _build_ude_figure(st::_LiveUDEState)
    zeta = Float64(st.last_zeta) * 0.01
    w0 = Float64(st.last_w0) * 0.1
    u0 = SVector{2, Float64}(2.3, 0.0)
    p = SVector{2, Float64}(zeta, w0)

    # True nonlinear pendulum trajectory over [0, 4.0] s (training uses [0, 2.4] s)
    sol_true = solve(
        ODEProblem{false}(_ude_true_rhs, u0, (0.0, 4.0), p),
        Tsit5();
        abstol = 1e-5,
        reltol = 1e-5,
        saveat = 0.04,
    )

    # Live UDE rollout using the currently trained Lux neural network inside Tsit5()
    w1, b1, w2, b2 = st.w1, st.b1, st.w2, st.b2
    p_ude = _ude_pack_p(zeta, w0, st)
    sol_ude = solve(
        ODEProblem{false}(_ude_rollout_rhs, u0, (0.0, 4.0), p_ude),
        Tsit5();
        abstol = 1e-5,
        reltol = 1e-5,
        saveat = 0.04,
    )

    nt = length(sol_true.t)
    nu = length(sol_ude.t)
    ts = Vector{Float64}(undef, nt)
    th_true = Vector{Float64}(undef, nt)
    th_ude = Vector{Float64}(undef, nt)
    @inbounds for i in Int64(1):nt
        ts[i] = sol_true.t[i]
        th_true[i] = sol_true.u[i][1]
        v = i <= nu ? sol_ude.u[i][1] : sol_ude.u[nu][1]
        th_ude[i] = clamp(v, -3.5, 3.5)
    end

    # Sparse multiple-shooting observation points from [0, 2.4] s
    obs_t = Vector{Float64}(undef, 16)
    obs_th = Vector{Float64}(undef, 16)
    @inbounds for k in Int64(1):Int64(16)
        obs_t[k] = Float64(k - Int64(1)) * 0.15
        obs_th[k] = Float64(st.u_batch[Int64(2) * (k - Int64(1)) + Int64(1)])
    end

    # Restoring force comparison on [-2.3, 2.3] rad
    nf = Int64(93)
    th_grid = Vector{Float64}(undef, nf)
    f_true = Vector{Float64}(undef, nf)
    f_nn = Vector{Float64}(undef, nf)
    w0sq = w0 * w0
    @inbounds for i in Int64(1):nf
        th = -2.3 + 4.6 * Float64(i - Int64(1)) / Float64(nf - Int64(1))
        th_grid[i] = th
        f_true[i] = -w0sq * sin(th)
        f_nn[i] = clamp(_ude_eval_force(w1, b1, w2, b2, th), -w0sq * 1.4, w0sq * 1.4)
    end

    fig = WM.Figure(size = (960.0, 410.0))

    ax1 = WM.Axis(
        fig[1, 1];
        title = "Nonlinear Pendulum Rollout (OrdinaryDiffEqTsit5)",
        subtitle = "Trains on [0, 2.4 s], forecasts [2.4, 4.0 s]",
        xlabel = "time t (s)",
        ylabel = "angle theta (rad)",
    )
    vlines!(ax1, 2.4; color = :gray, linestyle = :dash, linewidth = 1.0)
    scatter!(ax1, obs_t, obs_th; color = :gray, markersize = 5.0, label = "Observations")
    lines!(ax1, ts, th_true; color = :blue, linestyle = :dash, linewidth = 1.8, label = "True pendulum")
    lines!(ax1, ts, th_ude; color = :purple, linewidth = 2.4, label = "Live UDE rollout")
    xlims!(ax1, 0.0, 4.0)
    ylims!(ax1, -2.8, 2.8)
    axislegend(ax1; position = :rt, labelsize = 10.5)

    ax2 = WM.Axis(
        fig[1, 2];
        title = "Discovered Restoring Force N(theta)",
        subtitle = "Lux neural network trained via Enzyme + Adam in WasmGC",
        xlabel = "angle theta (rad)",
        ylabel = "restoring acceleration (rad/s^2)",
    )
    lines!(ax2, th_grid, f_true; color = :blue, linestyle = :dash, linewidth = 2.0, label = "Hidden -w0^2 sin(theta)")
    lines!(ax2, th_grid, f_nn; color = :purple, linewidth = 2.4, label = "Lux neural network")
    xlims!(ax2, -2.3, 2.3)
    ylim = max(6.0, w0sq * 1.22)
    ylims!(ax2, -ylim, ylim)
    axislegend(ax2; position = :rt, labelsize = 10.5)

    return fig
end

@inline function _round4(x::Float64)::Float64
    return floor(x * 10000.0 + 0.5) / 10000.0
end

@inline function _round2(x::Float64)::Float64
    return floor(x * 100.0 + 0.5) / 100.0
end

@island function LiveSciMLUDE()
    running, set_running = create_signal(Int64(1))
    tick, set_tick = create_signal(Int64(0))
    manual_bump, set_manual_bump = create_signal(Int64(0))
    reset_gen, set_reset_gen = create_signal(Int64(0))
    zeta_pct, set_zeta_pct = create_signal(Int64(12))
    w0_tenth, set_w0_tenth = create_signal(Int64(30))
    step_disp, set_step_disp = create_signal(Int64(0))
    loss_disp, set_loss_disp = create_signal(0.4210)

    zeta_disp = create_memo(() -> _round2(Float64(zeta_pct()) * 0.01))
    w0_disp = create_memo(() -> _round2(Float64(w0_tenth()) * 0.1))

    # Effect 1: Pure WasmGC + SIMD128 SciML training & WasmMakie Canvas2D render (zero js() calls)
    create_effect(
        () -> begin
            st = _UDE_STATE
            zp = zeta_pct()
            wt = w0_tenth()
            rg = reset_gen()
            tk = tick()
            mb = manual_bump()
            is_run = running()

            if zp != st.last_zeta || wt != st.last_w0 || rg != st.last_reset
                _ude_reset!(st, zp, wt, rg, mb)
            end

            if is_run == Int64(1) && tk > Int64(0) && st.step < _UDE_MAX_STEPS
                _ude_train_steps!(st, _UDE_STEPS_PER_FRAME)
            elseif mb != st.last_manual && is_run == Int64(0) && st.step < _UDE_MAX_STEPS
                st.last_manual = mb
                _ude_train_steps!(st, Int64(20))
            end

            set_step_disp(st.step)
            set_loss_disp(_round4(st.loss))

            fig = _build_ude_figure(st)
            WM.render!(fig, WM.WasmCtx())

            if is_run == Int64(1) && st.step >= _UDE_MAX_STEPS
                set_running(Int64(0))
            end
        end,
    )

    # Effect 2: Pure requestAnimationFrame scheduler driving the island's WasmGC step handler
    create_effect(
        () -> begin
            js(
                "if(window.__wtUdeRaf){cancelAnimationFrame(window.__wtUdeRaf);window.__wtUdeRaf=0;}if(Number(\$1)===1&&Number(\$2)<320){window.__wtUdeRaf=requestAnimationFrame(function(){window.__wtUdeRaf=0;var b=document.querySelector('[data-ude-step]');if(b)b.click();});}",
                running(),
                step_disp(),
            )
        end,
    )

    btn_cls = "wt-btn wt-btn-sm font-mono select-none"
    step_cls = "wt-btn wt-btn-sm w-8 px-0 font-mono select-none"

    return Div(
        :class => "wt-stage w-full",
        # Clean monospace telemetry strip
        Div(
            :class =>
                "flex flex-wrap items-center justify-between gap-4 px-4 py-2.5 border-b border-[var(--hairline)] bg-[var(--surface-2)]/60 text-xs font-mono",
            Div(
                :class => "flex flex-wrap items-center gap-5",
                Span(
                    :class => "wt-muted",
                    "Step ",
                    Span(:class => "font-semibold tabular-nums text-[var(--text)]", step_disp),
                    " / 320",
                ),
                Span(
                    :class => "wt-muted",
                    "Shooting MSE ",
                    Span(:class => "font-semibold tabular-nums text-[var(--accent)]", loss_disp),
                ),
            ),
            Span(
                :class => "wt-muted",
                "Lux + Tsit5 + Enzyme + Adam -> Reactant -> WasmGC + SIMD128",
            ),
        ),
        # Live WasmMakie Canvas2D output
        Div(
            :class => "w-full bg-white px-2 py-2 sm:px-3 sm:py-3",
            Canvas(
                :width => 960,
                :height => 410,
                :style => "display:block;width:100%;height:auto;",
            ),
        ),
        # Hidden animation frame tick trigger (runs inside Therapy's double-buffered handler + present)
        Button(
            Symbol("data-ude-step") => "1",
            :style => "display:none",
            Symbol("aria-hidden") => "true",
            :tabindex => "-1",
            :on_click => () -> begin
                if running() == Int64(1)
                    set_tick(tick() + Int64(1))
                end
            end,
            "",
        ),
        # Interactive controls
        Div(
            :class =>
                "flex flex-wrap items-center justify-center gap-3 w-full px-4 py-3.5 border-t border-[var(--hairline)] bg-[var(--surface-2)]/50",
            Div(
                :class => "wt-control-bar flex items-center gap-2 px-3 py-2",
                Button(
                    :on_click =>
                        () -> begin
                            if running() == Int64(1)
                                set_running(Int64(0))
                            else
                                if _UDE_STATE.step >= _UDE_MAX_STEPS
                                    set_reset_gen(reset_gen() + Int64(1))
                                end
                                set_running(Int64(1))
                                set_tick(tick() + Int64(1))
                            end
                        end,
                    :class => "wt-btn wt-btn-sm wt-btn-primary font-mono select-none",
                    "Train / Pause",
                ),
                Button(
                    :on_click =>
                        () -> begin
                            set_running(Int64(0))
                            set_manual_bump(manual_bump() + Int64(1))
                        end,
                    :class => btn_cls,
                    "+20 Steps",
                ),
                Button(
                    :on_click =>
                        () -> begin
                            set_running(Int64(0))
                            set_reset_gen(reset_gen() + Int64(1))
                        end,
                    :class => btn_cls,
                    "Reset Untrained",
                ),
            ),
            Div(
                :class => "wt-control-bar flex items-center gap-2.5 px-3.5 py-2",
                Span(:class => "text-xs font-mono wt-muted", "w0"),
                Button(
                    :on_click =>
                        () -> begin
                            set_w0_tenth(max(Int64(22), w0_tenth() - Int64(2)))
                            set_running(Int64(1))
                            set_tick(tick() + Int64(1))
                        end,
                    :class => step_cls,
                    "-",
                ),
                Span(
                    :class =>
                        "text-sm font-mono font-semibold tabular-nums text-[var(--text)] min-w-[3.5ch] text-center",
                    w0_disp,
                ),
                Button(
                    :on_click =>
                        () -> begin
                            set_w0_tenth(min(Int64(36), w0_tenth() + Int64(2)))
                            set_running(Int64(1))
                            set_tick(tick() + Int64(1))
                        end,
                    :class => step_cls,
                    "+",
                ),
            ),
            Div(
                :class => "wt-control-bar flex items-center gap-2.5 px-3.5 py-2",
                Span(:class => "text-xs font-mono wt-muted", "zeta"),
                Button(
                    :on_click =>
                        () -> begin
                            set_zeta_pct(max(Int64(6), zeta_pct() - Int64(3)))
                            set_running(Int64(1))
                            set_tick(tick() + Int64(1))
                        end,
                    :class => step_cls,
                    "-",
                ),
                Span(
                    :class =>
                        "text-sm font-mono font-semibold tabular-nums text-[var(--text)] min-w-[4ch] text-center",
                    zeta_disp,
                ),
                Button(
                    :on_click =>
                        () -> begin
                            set_zeta_pct(min(Int64(24), zeta_pct() + Int64(3)))
                            set_running(Int64(1))
                            set_tick(tick() + Int64(1))
                        end,
                    :class => step_cls,
                    "+",
                ),
            ),
        ),
    )
end
