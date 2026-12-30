# Pendulum.jl: trains the network of docs/programs/pendulum.jl in the page and draws what it has learned with WasmMakie.
using OrdinaryDiffEqTsit5
using StaticArrays
import WasmMakie as WM

include(joinpath(@__DIR__, "..", "generated", "pendulum.jl"))

const PENDULUM_STEPS = Int64(320)
const Pair64 = SVector{2,Float64}

mutable struct PendulumState
    values::typeof(PendulumTraining.START)
    from::Vector{Float32}
    to::Vector{Float32}
    friction::Float64
    step::Int64
    error::Float64
    restarts::Int64
end
const PENDULUM = PendulumState(PendulumTraining.START, Float32[], Float32[], -1.0, 0, 0.0, 0)

# the network by itself: the force at an angle
function learned_force(values, angle::Float64)::Float64
    w1, b1, w2, b2 = values[1], values[2], values[3], values[4]
    force = Float64(b2[1])
    for j in 1:8
        force += w2[j] * tanh(w1[j] * angle + b1[j])
    end
    return force
end

true_force(angle::Float64)::Float64 = -9sin(angle)

# the motion under either force, saved every so many seconds
moving(u::Pair64, p::Tuple{typeof(PendulumTraining.START),Bool,Float64}, t::Float64) =
    Pair64(u[2], (p[2] ? learned_force(p[1], u[1]) : true_force(u[1])) - p[3] * u[2])
function motion_of(s::PendulumState, learned::Bool, every::Float64)
    problem = ODEProblem{false}(moving, Pair64(2.3, 0.0), (0.0, 4.0), (s.values, learned, s.friction))
    return solve(problem, Tsit5(); abstol = 1e-6, reltol = 1e-6, saveat = every)
end

function restart!(s::PendulumState, friction::Float64, restarts::Int64)
    s.values, s.friction, s.step, s.restarts = PendulumTraining.START, friction, 0, restarts
    measured = motion_of(s, false, 0.15)
    points = Float32[measured.u[k][i] for i in 1:2, k in 1:17]
    s.from, s.to = points[1:32], points[3:34]
    s.error = Float64(PendulumTraining.train(s.values, s.from, s.to, Float32[friction])[1])
    return nothing
end

function train!(s::PendulumState)
    error, s.values = PendulumTraining.train(s.values, s.from, s.to, Float32[s.friction])
    s.error, s.step = Float64(error), s.step + 1
    return nothing
end

function pendulum_figure(s::PendulumState)
    truth, learned = motion_of(s, false, 0.04), motion_of(s, true, 0.04)
    fig = WM.Figure(size = (640.0, 340.0))

    left = WM.Axis(fig[1, 1]; title = "Motion", xlabel = "time (s)", ylabel = "angle (rad)")
    WM.lines!(left, truth.t, Float64[u[1] for u in truth.u]; color = :gray, linestyle = :dash, linewidth = 2.0, label = "true")
    WM.lines!(left, learned.t, Float64[clamp(u[1], -4.0, 4.0) for u in learned.u]; color = :purple, linewidth = 2.5, label = "learned")
    WM.scatter!(left, Float64[0.15 * k for k in 0:16], Float64[k == 0 ? s.from[1] : s.to[2k - 1] for k in 0:16]; color = :black, markersize = 7.0, label = "measured")
    WM.xlims!(left, 0.0, 4.0)
    WM.ylims!(left, -3.0, 3.0)
    WM.axislegend(left; position = :rt)

    right = WM.Axis(fig[1, 2]; title = "Force", xlabel = "angle (rad)", ylabel = "force")
    angles = Float64[-2.3 + 0.05 * k for k in 0:92]
    WM.lines!(right, angles, true_force.(angles); color = :gray, linestyle = :dash, linewidth = 2.0, label = "true")
    WM.lines!(right, angles, Float64[clamp(learned_force(s.values, a), -12.0, 12.0) for a in angles]; color = :purple, linewidth = 2.5, label = "learned")
    WM.xlims!(right, -2.3, 2.3)
    WM.ylims!(right, -12.0, 12.0)
    WM.axislegend(right; position = :rt)
    return fig
end

@island function PendulumPlot()
    running, set_running = create_signal(Int64(0))
    frame, set_frame = create_signal(Int64(0))
    restarts, set_restarts = create_signal(Int64(0))
    friction, set_friction = create_signal(Int64(7))
    step, set_step = create_signal(Int64(0))
    error, set_error = create_signal(0.0)
    friction_shown = create_memo(() -> Float64(friction()) / 10)

    # train one step for each frame, then draw
    create_effect(() -> begin
        s = PENDULUM
        frame()
        f = Float64(friction()) / 10
        (f != s.friction || restarts() != s.restarts) && restart!(s, f, restarts())
        running() == Int64(1) && s.step < PENDULUM_STEPS && train!(s)
        set_step(s.step)
        set_error(round(s.error * 1.0e5) / 1.0e5)
        WM.render!(pendulum_figure(s), WM.WasmCtx())
        s.step >= PENDULUM_STEPS && running() == Int64(1) && set_running(Int64(0))
    end)

    # the button says what it does next
    create_effect(() -> js("var t=document.querySelector('[data-train]');if(t)t.textContent=Number(\$1)===1?'Pause':Number(\$2)>=320?'Train again':'Train';", running(), step()))

    # where the page asks for it, train once as it opens
    create_effect(() -> js("var o=document.querySelector('[data-train-once]');if(o&&Number(\$1)>0&&!matchMedia('(prefers-reduced-motion: reduce)').matches){o.removeAttribute('data-train-once');setTimeout(function(){var t=document.querySelector('[data-train]');if(t)t.click();},600);}", error()))

    # ask for the next frame while it trains
    create_effect(() -> js("if(Number(\$1)===1)requestAnimationFrame(function(){var b=document.querySelector('[data-pendulum-frame]');if(b)b.click();})", running(), step()))

    return Div(
        :class => "wt-live-run",
        Div(
            :class => "wt-example-bar",
            Label(
                :class => "wt-example-input", "Friction",
                Input(
                    :type => "range", :min => "2", :max => "16", :step => "1", :value => "7", :on_input => set_friction,
                    :class => "wt-range", Symbol("aria-label") => "Friction",
                ),
                Span(:class => "tabular-nums min-w-[2rem]", friction_shown),
            ),
            Button(
                :type => "button", :class => "wt-btn wt-btn-accent", Symbol("data-train") => "",
                :on_click => () -> begin
                    running() == Int64(0) && step() >= PENDULUM_STEPS && set_restarts(restarts() + Int64(1))
                    set_running(Int64(1) - running())
                end,
                "Train",
            ),
            Button(
                :type => "button", :class => "wt-btn",
                :on_click => () -> begin
                    set_running(Int64(0))
                    set_restarts(restarts() + Int64(1))
                end,
                "Start over",
            ),
            Button(
                :type => "button", Symbol("data-pendulum-frame") => "", :style => "display:none", :tabindex => "-1", Symbol("aria-hidden") => "true",
                :on_click => () -> set_frame(frame() + Int64(1)), "",
            ),
        ),
        Div(:class => "wt-plot", Canvas(:width => 640, :height => 340, Symbol("aria-label") => "The true and the learned motion, and the force behind each")),
        Div(
            :class => "wt-live-foot",
            Span("Step ", Span(Symbol("data-step") => "", step), " of 320"),
            Span("Error ", Span(Symbol("data-error") => "", error)),
        ),
    )
end

const PENDULUM_PROGRAM = strip(read(joinpath(@__DIR__, "..", "..", "programs", "pendulum.jl"), String))

# the parts of the program that say what it does, cut from the file itself: the network, the equation and the training step
function pendulum_parts()
    paragraphs = split(PENDULUM_PROGRAM, "\n\n")
    part(start) = only(p for p in paragraphs if occursin(start, p))
    network = first(split(part("const NETWORK"), "\n"))
    return join((network, part("function motion("), part("function train_step(")), "\n\n")
end

# a program and what it makes, side by side where there is room
live(title, meta, source) = Div(
    :class => "wt-example wt-live",
    Div(:class => "wt-live-grid", Div(:class => "wt-live-code", CodePanel(title, meta, source; lang = "julia")), PendulumPlot()),
)
PendulumExample() = live("pendulum.jl", "", PENDULUM_PROGRAM)

# on the home page it trains once as the page opens, unless the reader asked for less motion
PendulumHero() = Div(
    Symbol("data-train-once") => "",
    live("pendulum.jl", "the main parts", pendulum_parts()),
)
