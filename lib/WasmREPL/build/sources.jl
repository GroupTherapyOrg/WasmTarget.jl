# sources.jl <folder>: the sources of packages that people often add, and of all they need, for a site to serve beside the page. What is not among
# them the page asks jsDelivr for. They come from Julia's package server, and Pkg checks each against the registry's `git-tree-sha1`.
#
# One file a package, `{"/src/X.jl": "its text", …}`, and `index.json`, which says of each tag of a repository which file has what it holds (`packages.json`: the packages asked for). A
# package's licence is among its files.
module Sources
using Pkg

const PACKAGES = ["Accessors", "BenchmarkTools", "Bumper", "Chain", "Colors", "Combinatorics", "CSV", "DataFrames", "DataFramesMeta", "DataStructures",
    "Distributions", "Example", "FFTW", "FillArrays", "ForwardDiff", "Graphs", "Interpolations", "IterTools", "JSON", "LaTeXStrings", "MacroTools", "Match",
    "Measurements", "MLStyle", "OffsetArrays", "Optim", "OrderedCollections", "Parameters", "Polynomials", "Primes", "ProgressMeter", "QuadGK",
    "Reexport", "Roots", "SpecialFunctions", "SQLite", "StaticArrays", "StatsBase", "StructArrays", "Tables", "UnicodePlots", "Unitful"]
# what a page does not take (build/packages.jl has the same)
const NOT_FROM = ("/test/", "/docs/", "/doc/", "/benchmark/", "/bench/", "/examples/", "/perf/", "/.")
const NOT_ENDING = (".png", ".gif", ".svg", ".jpg", ".ipynb", ".yml", ".yaml")
wanted(name::String, size::Int) = occursin(r"^/LICEN[CS]E"i, name) || !any(d -> startswith(name, d), NOT_FROM) && !any(x -> endswith(name, x), NOT_ENDING) && (!endswith(name, ".md") || endswith(name, "/README.md")) && size < 4_000_000

# Packages that a page cannot load as they are: the files in the folder `instead` stand in for theirs, and what then has no use is left out.
# (registry.jl leaves out the same packages from what these two depend on)
const INSTEAD = Dict("KernelAbstractions" => "/src/pocl/", "LLVM" => "/src/", "GPUCompiler" => "/src/", "UnsafeAtomics" => "/src/generator.jl")
function stand_ins!(files::Vector{Pair{String,String}}, name::String)
    haskey(INSTEAD, name) || return files
    local ours = first(files_of(joinpath(@__DIR__, "instead", name)))
    for (f, _) in ours; any(p -> first(p) == f, files) || error("$name has no $f any more, which build/instead has one for"); end
    filter!(p -> !startswith(first(p), INSTEAD[name]) && !any(o -> first(o) == first(p), ours), files)
    return sort!(append!(files, ours))
end

function text_of(io::IO, s::AbstractString)
    print(io, '"')
    for c in s
        if c == '"' || c == '\\'; print(io, '\\', c)
        elseif c == '\n'; print(io, "\\n")
        elseif c < ' ' || c == '\u7f'; print(io, "\\u", string(UInt32(c); base = 16, pad = 4))
        else; print(io, c)
        end
    end
    print(io, '"')
end
"The files of a package's folder, by their names in it. One that is no text is left out, so the page asks for it elsewhere."
function files_of(folder::String)::Tuple{Vector{Pair{String,String}},Bool}
    local found, whole = Pair{String,String}[], true
    for (root, _, files) in walkdir(folder), f in files
        local path = joinpath(root, f)
        local name = string("/", replace(relpath(path, folder), '\\' => '/'))
        wanted(name, filesize(path)) || continue
        local text = read(path, String)
        isvalid(text) ? push!(found, name => text) : (whole = false)
    end
    return sort!(found), whole
end
"Where General says a package is: its repository at GitHub, and its folder there."
function home(uuid::Base.UUID)::Union{Nothing,Tuple{String,String}}
    for reg in Pkg.Registry.reachable_registries()
        local entry = get(reg, uuid, nothing)
        entry === nothing && continue
        local info = applicable(Pkg.Registry.registry_info, reg, entry) ? Pkg.Registry.registry_info(reg, entry) : Pkg.Registry.registry_info(entry)
        local m = match(r"^https://github\.com/([^/]+/[^/]+?)(\.git)?/?$", something(info.repo, ""))
        m === nothing || return String(m[1]), info.subdir === nothing ? "" : string("/", info.subdir)
    end
    return nothing
end
function write_sources(out::String, packages::Vector{String}, own = ())
    Core.eval(Pkg.Operations, :(download_artifacts(args...; kwargs...) = nothing))       # (a page has no use for a machine's libraries)
    local index, added = Dict{String,Vector{Tuple{String,String}}}(), String[]
    for p in packages
        Pkg.activate(; temp = true, io = devnull)
        try
            Pkg.add(p; io = devnull)
        catch e
            println(stderr, p, " left out: ", first(sprint(showerror, e), 200)); continue
        end
        push!(added, p)
        for (uuid, d) in Pkg.dependencies()
            local where_ = d.version === nothing || d.source === nothing || startswith(d.source, Sys.STDLIB) ? nothing : home(uuid)
            where_ === nothing && continue
            local repo, folder = where_
            local file = string(d.name, "-", d.version, ".json")
            # the tags by which the page asks for a version (build/packages.jl)
            local key = string(repo, "@", isempty(folder) ? "" : string(d.name, "-"), "v", d.version)
            (file, folder) in get!(() -> Tuple{String,String}[], index, key) && continue
            local files, whole = files_of(d.source)
            whole && !isempty(files) || continue
            stand_ins!(files, d.name)
            open(joinpath(out, file), "w") do io
                print(io, "{"); for (k, (name, text)) in enumerate(files); k > 1 && print(io, ","); text_of(io, name); print(io, ":"); text_of(io, text); end; print(io, "}")
            end
            push!(index[key], (file, folder))
        end
    end
    for (folder, repo, subdir) in own                          # (this repository's, which Pkg need not find anywhere)
        local project = Pkg.TOML.parsefile(joinpath(folder, "Project.toml"))
        local file, text = string(project["name"], "-", project["version"], ".json"), IOBuffer()
        print(text, "{"); for (k, (name, t)) in enumerate(first(files_of(folder))); k > 1 && print(text, ","); text_of(text, name); print(text, ":"); text_of(text, t); end; print(text, "}")
        write(joinpath(out, file), take!(text))
        index[string(repo, "@", project["name"], "-v", project["version"])] = [(file, string("/", subdir))]
    end
    filter!(p -> !isempty(last(p)), index)
    open(joinpath(out, "index.json"), "w") do io
        print(io, "{"); for (k, key) in enumerate(sort!(collect(keys(index)))); k > 1 && print(io, ",\n")
            local file, folder = only(index[key]); text_of(io, key); print(io, ":["); text_of(io, file); print(io, ","); text_of(io, folder); print(io, "]")
        end; print(io, "}\n")
    end
    write(joinpath(out, "packages.json"), string("[", join(repr.(added), ","), "]\n"))       # (those build/packages.mjs loads)
    return length(index), sum(filesize, readdir(out; join = true))
end
end # module
if abspath(PROGRAM_FILE) == @__FILE__()
    if get(ENV, "WASMREPL_DEPOT", "") == ""                    # a depot of its own: nothing of this machine's is read or changed
        mktempdir() do depot
            run(addenv(`$(Base.julia_cmd()) --startup-file=no $(@__FILE__()) $ARGS`, "WASMREPL_DEPOT" => "1", "JULIA_DEPOT_PATH" => string(depot, Sys.iswindows() ? ';' : ':'),
                "JULIA_PKG_PRECOMPILE_AUTO" => "0", "JULIA_PROJECT" => nothing, "JULIA_LOAD_PATH" => nothing))
        end
    else
        mkpath(ARGS[1])
        # (a folder among the packages is one of this repository's, `../WasmGPU`)
        local named, own = filter(!isdir, ARGS[2:end]), [(abspath(d), "GroupTherapyOrg/WasmTarget.jl", string("lib/", basename(abspath(d)))) for d in ARGS[2:end] if isdir(d)]
        println(join(Sources.write_sources(abspath(ARGS[1]), isempty(named) ? Sources.PACKAGES : named, own), " packages, "), " bytes")
    end
end
