# Pictures.jl: runs docs/programs/pictures.jl in the page (ImageFiltering, ImageBinarization) and draws the picture before and after.
import WasmMakie as WM

module PictureProgram
include(joinpath(@__DIR__, "..", "..", "programs", "pictures.jl"))
end

const PICTURE_SIZE = Int64(48)

function pictures_figure(step::Int64, width::Float64)
    img = PictureProgram.picture(PICTURE_SIZE)
    out = step == Int64(1) ? PictureProgram.blurred(img, width) :
          step == Int64(2) ? PictureProgram.edges(img, width) : PictureProgram.two_tones(img, width)
    at = collect(1.0:Float64(PICTURE_SIZE))
    fig = WM.Figure(size = (640.0, 340.0))
    before = WM.Axis(fig[1, 1]; title = "Before")
    WM.heatmap!(before, at, at, img; colormap = :grays, colorrange = (0.0, 1.0))
    after = WM.Axis(fig[1, 2]; title = step == Int64(1) ? "Blurred" : step == Int64(2) ? "Edges" : "Two tones")
    WM.heatmap!(after, at, at, collect(Float64, out); colormap = :grays, colorrange = (0.0, 1.0))
    return fig
end

@island function PicturesPlot()
    step, set_step = create_signal(Int64(2))
    width, set_width = create_signal(Int64(3))
    width_shown = create_memo(() -> Float64(width()) / 2)

    create_effect(() -> WM.render!(pictures_figure(step(), Float64(width()) / 2), WM.WasmCtx()))

    return Div(
        :class => "wt-live-run",
        Div(
            :class => "wt-example-bar",
            Button(:type => "button", :class => "wt-btn", Symbol("data-picture") => "blur", :on_click => () -> set_step(Int64(1)), "Blur"),
            Button(:type => "button", :class => "wt-btn", Symbol("data-picture") => "edges", :on_click => () -> set_step(Int64(2)), "Edges"),
            Button(:type => "button", :class => "wt-btn", Symbol("data-picture") => "tones", :on_click => () -> set_step(Int64(3)), "Two tones"),
            Label(
                :class => "wt-example-input", "Width",
                Input(
                    :type => "range", :min => "1", :max => "8", :step => "1", :value => "3", :on_input => set_width,
                    :class => "wt-range", Symbol("aria-label") => "Width of the blur",
                ),
                Span(:class => "tabular-nums min-w-[2rem]", width_shown),
            ),
        ),
        Div(:class => "wt-plot", Canvas(:width => 640, :height => 340, Symbol("data-pictures") => "", Symbol("aria-label") => "The picture before and after")),
    )
end

const PICTURES_PROGRAM = strip(read(joinpath(@__DIR__, "..", "..", "programs", "pictures.jl"), String))

PicturesExample() = Div(
    :class => "wt-example wt-live",
    Div(:class => "wt-live-grid", Div(:class => "wt-live-code", CodePanel("pictures.jl", "", PICTURES_PROGRAM; lang = "julia")), PicturesPlot()),
)
