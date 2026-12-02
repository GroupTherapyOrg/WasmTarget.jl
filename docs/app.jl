#!/usr/bin/env julia
# WasmTarget.jl Documentation Site
#
# Usage (from WasmTarget.jl root directory, Julia 1.12 or 1.13):
#   julia --project=docs docs/app.jl dev    # Development server with HMR
#   julia --project=docs docs/app.jl build  # Build static site to docs/dist
#
# Built with Therapy.jl v0.3 + WasmTarget.jl v0.6 + WasmMakie.jl v0.2.

if !haskey(ENV, "JULIA_PROJECT")
    using Pkg
    Pkg.activate(@__DIR__)
end

using Therapy
using WasmMakie

# Register WasmMakie as the Canvas2D host provider so @island plots compile
# against its 72-op "canvas2d" host module and embed its JS glue cleanly.
Therapy.register_canvas_provider!(
    name = "WasmMakie",
    import_specs = WasmMakie.import_specs,
    js_glue = WasmMakie.js_glue,
)

cd(@__DIR__)

const IS_BUILD = !isempty(ARGS) && ARGS[1] == "build"
ENV["THERAPY_BASE"] = get(ENV, "THERAPY_BASE", IS_BUILD ? "/WasmTarget.jl" : "")

app = App(
    routes_dir = "src/routes",
    components_dir = "src/components",
    title = "WasmTarget.jl",
    output_dir = "dist",
    base_path = ENV["THERAPY_BASE"],
    layout = :Layout,
)

Therapy.run(app)

# Post-build: inject versioned stylesheet href, WasmTarget SVG favicon, Inter font,
# and Prism bash + wat/javascript syntax support for static builds.
if IS_BUILD && isdir(app.output_dir)
    asset_version = get(ENV, "GITHUB_RUN_ID", get(ENV, "GITHUB_SHA", "local"))
    base = rstrip(ENV["THERAPY_BASE"], '/')
    stylesheet_href = isempty(base) ? "/styles.css" : "$(base)/styles.css"
    versioned_href = "$(stylesheet_href)?v=$(asset_version)"
    favicon_data = "data:image/svg+xml,%3Csvg%20xmlns%3D%27http%3A%2F%2Fwww.w3.org%2F2000%2Fsvg%27%20viewBox%3D%270%200%20100%20100%27%3E%3Ccircle%20cx%3D%2750%27%20cy%3D%2750%27%20r%3D%2737%27%20fill%3D%27%23FBF8F1%27%20stroke%3D%27%23211C16%27%20stroke-width%3D%275%27%2F%3E%3Ccircle%20cx%3D%2750%27%20cy%3D%2750%27%20r%3D%2724%27%20fill%3D%27%234063D8%27%20stroke%3D%27%23211C16%27%20stroke-width%3D%275%27%2F%3E%3Ccircle%20cx%3D%2750%27%20cy%3D%2750%27%20r%3D%2710.5%27%20fill%3D%27%23CB3C33%27%20stroke%3D%27%23211C16%27%20stroke-width%3D%274.5%27%2F%3E%3C%2Fsvg%3E"
    docs_head_extras = """    <link rel="icon" type="image/svg+xml" href="$(favicon_data)">
    <link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&display=swap" rel="stylesheet">
</head>"""
    prism_bash_tag = """<script src="https://cdnjs.cloudflare.com/ajax/libs/prism/1.29.0/components/prism-bash.min.js"></script>"""
    prism_extra_tags = """$(prism_bash_tag)
    <script src="https://cdnjs.cloudflare.com/ajax/libs/prism/1.29.0/components/prism-javascript.min.js"></script>"""
    for (root, _, files) in walkdir(app.output_dir)
        for f in files
            endswith(f, ".html") || continue
            path = joinpath(root, f)
            content = read(path, String)
            changed = false
            if occursin("href=\"$(stylesheet_href)\"", content)
                content = replace(
                    content,
                    "href=\"$(stylesheet_href)\"" => "href=\"$(versioned_href)\"";
                    count = 1,
                )
                changed = true
            end
            if !occursin("family=Inter", content) && occursin("</head>", content)
                content = replace(content, "</head>" => docs_head_extras; count = 1)
                changed = true
            end
            if !occursin("prism-javascript.min.js", content) && occursin(prism_bash_tag, content)
                content = replace(content, prism_bash_tag => prism_extra_tags; count = 1)
                changed = true
            end
            changed && write(path, content)
        end
    end
end
