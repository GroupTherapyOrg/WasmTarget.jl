#!/usr/bin/env julia
# WasmTarget.jl Documentation Site
#
# Usage (from WasmTarget.jl root directory, Julia 1.12 or 1.13):
#   julia --project=docs docs/app.jl dev                 # Development server (the examples run in a build only)
#   julia --project=docs docs/app.jl build               # Compile the examples and build the site in docs/dist
#   julia --project=docs docs/app.jl preview --port 4174 # Serve docs/dist
#   julia --project=docs docs/checks/run.jl              # Run every example and compare it with native Julia

if !haskey(ENV, "JULIA_PROJECT")
    using Pkg
    Pkg.activate(@__DIR__)
end

using Therapy
using WasmMakie # draws the plot of an example, in a canvas Therapy gives it

include("compile_programs.jl")
include("playground.jl")
include("gpu_demos.jl")

# Preserve relative THERAPY_CACHE_DIR (e.g. ".therapy-cache" from CI actions)
# before switching cwd into docs/, so actions/cache restores and saves the exact dir.
if !isempty(get(ENV, "THERAPY_CACHE_DIR", ""))
    ENV["THERAPY_CACHE_DIR"] = abspath(ENV["THERAPY_CACHE_DIR"])
end

cd(@__DIR__)

const IS_BUILD = !isempty(ARGS) && ARGS[1] == "build"
const IS_BUILT_MODE = !isempty(ARGS) && ARGS[1] in ("build", "preview")
ENV["THERAPY_BASE"] = get(ENV, "THERAPY_BASE", IS_BUILT_MODE ? "/WasmTarget.jl" : "")

# WasmTarget.jl target-bullseye SVG favicon (cream outer ring, Julia blue middle, Julia red center)
const DOCS_FAVICON = "data:image/svg+xml,%3Csvg%20xmlns%3D%27http%3A%2F%2Fwww.w3.org%2F2000%2Fsvg%27%20viewBox%3D%270%200%20100%20100%27%3E%3Ccircle%20cx%3D%2750%27%20cy%3D%2750%27%20r%3D%2737%27%20fill%3D%27%23FBF8F1%27%20stroke%3D%27%23211C16%27%20stroke-width%3D%275%27%2F%3E%3Ccircle%20cx%3D%2750%27%20cy%3D%2750%27%20r%3D%2724%27%20fill%3D%27%234063D8%27%20stroke%3D%27%23211C16%27%20stroke-width%3D%275%27%2F%3E%3Ccircle%20cx%3D%2750%27%20cy%3D%2750%27%20r%3D%2710.5%27%20fill%3D%27%23CB3C33%27%20stroke%3D%27%23211C16%27%20stroke-width%3D%274.5%27%2F%3E%3C%2Fsvg%3E"

const DOCS_HEAD_EXTRA = """<link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&display=swap" rel="stylesheet">"""

# The examples are compiled first, so a page can say how large each one is.
const CACHE = get(ENV, "THERAPY_CACHE_DIR", "")
const PROGRAM_CACHE = joinpath(isempty(CACHE) ? joinpath(@__DIR__, ".cache") : CACHE, "programs")
const PROGRAM_BYTES = Dict{String,Int}()
if IS_BUILD
    for name in CompilePrograms.NAMES
        PROGRAM_BYTES[name] = filesize(CompilePrograms.compiled(name, PROGRAM_CACHE))
    end
end

app = App(
    routes_dir = "src/routes",
    components_dir = "src/components",
    title = "WasmTarget.jl",
    output_dir = "dist",
    base_path = ENV["THERAPY_BASE"],
    layout = :Layout,
    favicon = DOCS_FAVICON,
    head_extra = DOCS_HEAD_EXTRA,
    prism_languages = ["julia", "bash", "javascript"],
)

staticfiles(app, Playground.files(joinpath(isempty(CACHE) ? joinpath(@__DIR__, ".cache") : CACHE, "playground")), Playground.MOUNT)

# the demos of the GPU page: compiled programs, and the scripts that run them
staticfiles(app, GpuDemos.files(joinpath(isempty(CACHE) ? joinpath(@__DIR__, ".cache") : CACHE, "gpu-demos")), GpuDemos.MOUNT)

Therapy.run(app)

IS_BUILD && CompilePrograms.build(app.output_dir, PROGRAM_CACHE)

# Post-build: version the generated stylesheet URL so browsers never pair a
# cached stylesheet with newly deployed HTML. No-op in dev/preview modes.
if IS_BUILD && isdir(app.output_dir)
    asset_version = get(ENV, "GITHUB_RUN_ID", get(ENV, "GITHUB_SHA", "local"))
    base = rstrip(ENV["THERAPY_BASE"], '/')
    stylesheet_href = isempty(base) ? "/styles.css" : "$(base)/styles.css"
    versioned_href = "$(stylesheet_href)?v=$(asset_version)"
    for (root, _, files) in walkdir(app.output_dir)
        for f in files
            endswith(f, ".html") || continue
            path = joinpath(root, f)
            content = read(path, String)
            if occursin("href=\"$(stylesheet_href)\"", content)
                content = replace(
                    content,
                    "href=\"$(stylesheet_href)\"" => "href=\"$(versioned_href)\"";
                    count = 1,
                )
                write(path, content)
            end
        end
    end
end
