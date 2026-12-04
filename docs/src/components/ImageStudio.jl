# ImageStudio.jl - Live compiled WasmGC @island running pure-Julia image
# synthesis, separable Gaussian blur, Sobel edge magnitude, and Otsu variance
# thresholding, rendered side-by-side through WasmMakie heatmap! over canvas2d.

import WasmMakie as WM
using WasmMakie: heatmap!

function _wt_synth_image(scene_id::Int64, n::Int64)::Matrix{Float64}
    img = zeros(Float64, n, n)
    half = Float64(n) * 0.5
    for j in Int64(1):n
        dy = (Float64(j) - 0.5 - half) / half
        for i in Int64(1):n
            dx = (Float64(i) - 0.5 - half) / half
            if scene_id == Int64(1)
                r = sqrt(dx * dx + dy * dy)
                v = 0.5 + 0.5 * cos(r * 18.0) * exp(-1.1 * r * r)
                img[i, j] = v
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

function _wt_gaussian_blur(img::Matrix{Float64}, sigma::Float64)::Matrix{Float64}
    n = size(img, 1)
    rad = Int64(max(Int64(1), Int64(floor(2.5 * sigma))))
    klen = Int64(2) * rad + Int64(1)
    kern = Vector{Float64}(undef, klen)
    ksum = 0.0
    inv2s2 = 1.0 / (2.0 * sigma * sigma)
    for k in Int64(1):klen
        d = Float64(k - rad - Int64(1))
        w = exp(-d * d * inv2s2)
        kern[k] = w
        ksum += w
    end
    for k in Int64(1):klen
        kern[k] /= ksum
    end

    tmp = zeros(Float64, n, n)
    for j in Int64(1):n
        for i in Int64(1):n
            acc = 0.0
            for k in -rad:rad
                ii = clamp(i + k, Int64(1), n)
                acc += img[ii, j] * kern[k + rad + Int64(1)]
            end
            tmp[i, j] = acc
        end
    end

    out = zeros(Float64, n, n)
    for j in Int64(1):n
        for i in Int64(1):n
            acc = 0.0
            for k in -rad:rad
                jj = clamp(j + k, Int64(1), n)
                acc += tmp[i, jj] * kern[k + rad + Int64(1)]
            end
            out[i, j] = acc
        end
    end
    return out
end

function _wt_sobel_edges(img::Matrix{Float64})::Matrix{Float64}
    n = size(img, 1)
    out = zeros(Float64, n, n)
    maxv = 1e-9
    for j in Int64(2):(n - Int64(1))
        for i in Int64(2):(n - Int64(1))
            gx = -img[i - 1, j - 1] + img[i + 1, j - 1] -
                 2.0 * img[i - 1, j] + 2.0 * img[i + 1, j] -
                 img[i - 1, j + 1] + img[i + 1, j + 1]
            gy = -img[i - 1, j - 1] - 2.0 * img[i, j - 1] - img[i + 1, j - 1] +
                 img[i - 1, j + 1] + 2.0 * img[i, j + 1] + img[i + 1, j + 1]
            mag = sqrt(gx * gx + gy * gy)
            out[i, j] = mag
            mag > maxv && (maxv = mag)
        end
    end
    for j in Int64(1):n
        for i in Int64(1):n
            out[i, j] /= maxv
        end
    end
    return out
end

function _wt_otsu_threshold(img::Matrix{Float64})::Matrix{Float64}
    n = size(img, 1)
    nbins = Int64(64)
    hist = zeros(Int64, nbins)
    total = n * n
    for j in Int64(1):n
        for i in Int64(1):n
            b = clamp(Int64(floor(img[i, j] * Float64(nbins - Int64(1)))) + Int64(1), Int64(1), nbins)
            hist[b] += Int64(1)
        end
    end
    sum_all = 0.0
    for b in Int64(1):nbins
        sum_all += Float64(b - Int64(1)) * Float64(hist[b])
    end
    w_bg = Int64(0)
    sum_bg = 0.0
    best_var = -1.0
    best_bin = Int64(32)
    for b in Int64(1):(nbins - Int64(1))
        w_bg += hist[b]
        w_bg == Int64(0) && continue
        w_fg = total - w_bg
        w_fg == Int64(0) && break
        sum_bg += Float64(b - Int64(1)) * Float64(hist[b])
        m_bg = sum_bg / Float64(w_bg)
        m_fg = (sum_all - sum_bg) / Float64(w_fg)
        diff = m_bg - m_fg
        var_b = Float64(w_bg) * Float64(w_fg) * diff * diff
        if var_b > best_var
            best_var = var_b
            best_bin = b
        end
    end
    thresh = Float64(best_bin - Int64(1)) / Float64(nbins - Int64(1))
    out = zeros(Float64, n, n)
    for j in Int64(1):n
        for i in Int64(1):n
            out[i, j] = img[i, j] >= thresh ? 1.0 : 0.0
        end
    end
    return out
end

function _build_image_studio_figure(scene_id::Int64, mode_id::Int64, sigma_step::Int64)
    n = Int64(40)
    xs = Vector{Float64}(undef, n)
    for i in Int64(1):n
        xs[i] = Float64(i)
    end
    src = _wt_synth_image(scene_id, n)
    sigma = 0.5 * Float64(sigma_step)
    blurred = _wt_gaussian_blur(src, sigma)
    proc = if mode_id == Int64(1)
        blurred
    elseif mode_id == Int64(2)
        _wt_sobel_edges(blurred)
    else
        _wt_otsu_threshold(blurred)
    end

    src_title = scene_id == Int64(1) ? "Input: Concentric Rings" :
                (scene_id == Int64(2) ? "Input: Checkerboard" : "Input: Geometric Shapes")
    proc_title = mode_id == Int64(1) ? "Output: Gaussian Blur" :
                 (mode_id == Int64(2) ? "Output: Sobel Edges" : "Output: Otsu Threshold")
    proc_cmap = mode_id == Int64(2) ? :inferno : :grays

    fig = WM.Figure(size = (960.0, 420.0))
    ax1 = WM.Axis(fig[1, 1]; title = src_title, xlabel = "x (px)", ylabel = "y (px)")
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
