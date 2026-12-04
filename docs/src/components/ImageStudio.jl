# ImageStudio.jl - Live compiled WasmGC @island running ImageFiltering.jl and
# ImageBinarization.jl (Kernel.gaussian, imfilter, imgradients, Otsu), rendered
# side-by-side through WasmMakie heatmap! over canvas2d.

using ImageFiltering
using ImageBinarization
import WasmMakie as WM
using WasmMakie: heatmap!

function _make_test_image(scene_id::Int64, n::Int64)::Matrix{Float64}
    img = zeros(Float64, n, n)
    half = Float64(n) * 0.5
    for j in Int64(1):n
        dy = (Float64(j) - 0.5 - half) / half
        for i in Int64(1):n
            dx = (Float64(i) - 0.5 - half) / half
            if scene_id == Int64(1)
                r = sqrt(dx * dx + dy * dy)
                img[i, j] = 0.5 + 0.5 * cos(r * 18.0) * exp(-1.1 * r * r)
            elseif scene_id == Int64(2)
                bx = Int64(floor(Float64(i - 1) / 6.0))
                by = Int64(floor(Float64(j - 1) / 6.0))
                c = ((bx + by) % Int64(2) == Int64(0)) ? 0.88 : 0.14
                r = sqrt(dx * dx + dy * dy)
                img[i, j] = r < 0.38 ? (1.0 - c) : c
            else
                r1 = sqrt((dx + 0.35)^2 + (dy + 0.25)^2)
                in_disk = r1 < 0.34
                in_box = (dx > 0.05 && dx < 0.72 && dy > -0.15 && dy < 0.62)
                bg = 0.12 + 0.15 * (dx + 1.0) * 0.5
                img[i, j] = in_disk ? 0.94 : (in_box ? 0.62 : bg)
            end
        end
    end
    return img
end

function _build_image_studio_figure(scene_id::Int64, mode_id::Int64, sigma_step::Int64)
    n = Int64(40)
    src = _make_test_image(scene_id, n)
    sigma = Float64(sigma_step) * 0.5
    blurred = imfilter(src, Kernel.gaussian(sigma))

    proc = if mode_id == Int64(1)
        blurred
    elseif mode_id == Int64(2)
        gy, gx = imgradients(blurred, KernelFactors.sobel)
        mag = sqrt.(gx .^ 2 .+ gy .^ 2)
        maxv = max(maximum(mag), 1e-9)
        mag ./ maxv
    else
        Float64.(binarize(blurred, Otsu()))
    end

    xs = collect(1.0:Float64(n))
    proc_title = if mode_id == Int64(1)
        "ImageFiltering: imfilter + Kernel.gaussian"
    elseif mode_id == Int64(2)
        "ImageFiltering: imgradients (Sobel)"
    else
        "ImageBinarization: binarize(img, Otsu())"
    end
    proc_cmap = mode_id == Int64(2) ? :inferno : :grays

    fig = WM.Figure(size = (960.0, 420.0))
    ax1 = WM.Axis(fig[1, 1]; title = "Input Field (40x40)", xlabel = "x (px)", ylabel = "y (px)")
    heatmap!(ax1, xs, xs, src; colormap = :grays, colorrange = (0.0, 1.0))

    ax2 = WM.Axis(fig[1, 2]; title = proc_title, xlabel = "x (px)", ylabel = "y (px)")
    heatmap!(ax2, xs, xs, proc; colormap = proc_cmap, colorrange = (0.0, 1.0))
    return fig
end

@island function ImageStudio()
    scene, set_scene = create_signal(Int64(1))
    mode, set_mode = create_signal(Int64(2))
    sigma_step, set_sigma_step = create_signal(Int64(2))

    create_effect(
        () -> begin
            fig = _build_image_studio_figure(scene(), mode(), sigma_step())
            WM.render!(fig, WM.WasmCtx())
        end,
    )

    btn_cls = "wt-btn wt-btn-sm font-mono select-none"
    step_cls = "wt-btn wt-btn-sm w-8 px-0 font-mono select-none"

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
                :class => "wt-control-bar flex items-center gap-2 px-3 py-2",
                Span(:class => "text-xs font-mono wt-muted", "scene"),
                Button(:on_click => () -> set_scene(Int64(1)), :class => btn_cls, "Rings"),
                Button(:on_click => () -> set_scene(Int64(2)), :class => btn_cls, "Grid"),
                Button(:on_click => () -> set_scene(Int64(3)), :class => btn_cls, "Shapes"),
            ),
            Div(
                :class => "wt-control-bar flex items-center gap-2 px-3 py-2",
                Span(:class => "text-xs font-mono wt-muted", "filter"),
                Button(:on_click => () -> set_mode(Int64(1)), :class => btn_cls, "Blur"),
                Button(:on_click => () -> set_mode(Int64(2)), :class => btn_cls, "Sobel"),
                Button(:on_click => () -> set_mode(Int64(3)), :class => btn_cls, "Otsu"),
            ),
            Div(
                :class => "wt-control-bar flex items-center gap-2.5 px-3.5 py-2",
                Span(:class => "text-xs font-mono wt-muted", "sigma x2"),
                Button(
                    :on_click => () -> set_sigma_step(max(Int64(1), sigma_step() - Int64(1))),
                    :class => step_cls,
                    "-",
                ),
                Span(
                    :class => "text-sm font-mono font-semibold tabular-nums text-[var(--text)] min-w-[2ch] text-center",
                    sigma_step,
                ),
                Button(
                    :on_click => () -> set_sigma_step(min(Int64(5), sigma_step() + Int64(1))),
                    :class => step_cls,
                    "+",
                ),
            ),
        ),
    )
end
