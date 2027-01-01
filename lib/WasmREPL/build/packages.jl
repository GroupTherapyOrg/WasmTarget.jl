# Pkg in a page: its own registry reader, resolver and manifests, with what needs an operating system's own programs or a server that browsers may
# not ask replaced. Julia's package server sends no `access-control-allow-origin`, so the registry's files (src/files.jl) and the packages' come
# from jsDelivr, which serves what GitHub holds at each version's tag. Its files are not checked against the registry's `git-tree-sha1`: that is
# of a whole tree, and a page takes only what runs.
import Pkg, Downloads, FileWatching
include("loading.jl")

@eval Pkg.Operations begin
    page_file(url::String) = ccall(:page_fetch, Any, (Any,), url)
    "Whether a page has a use for a file of a package: not its tests, its documents or its pictures."
    function page_wants(name::String, size::Int)
        any(d -> startswith(name, d), ("/test/", "/docs/", "/doc/", "/benchmark/", "/bench/", "/examples/", "/perf/", "/.")) && return false
        any(x -> endswith(name, x), (".png", ".gif", ".svg", ".jpg", ".ipynb", ".yml", ".yaml")) && return false
        endswith(name, ".md") && !endswith(name, "/README.md") && return false         # (which many a package has as its docstring)
        return size < 4_000_000
    end
    "The commit whose files are this tree, for a version that was registered and never tagged: GitHub says it of a repository's last hundred."
    function page_commit(repo::String, tree::Union{Nothing,SHA1})
        tree === nothing && return nothing
        local list = page_file(string("https://api.github.com/repos/", repo, "/commits?per_page=100"))
        list === nothing && return nothing
        local text = String(list::Vector{UInt8})
        local commit = nothing
        for m in eachmatch(r"\"sha\":\s*\"([0-9a-f]{40})\",\s*\"(node_id|url)\"", text)            # (a commit's number, its tree's, its parents')
            m[2] == "node_id" ? (commit = String(m[1]::SubString{String})) : m[1] == string(tree) && return commit
        end
        return nothing
    end
    function page_install(ctx::Context, pkg::DownloadPkg, urls::Set{String}, path::String)
        for url in urls
            local m = match(r"^https://github\.com/([^/]+)/([^/]+?)(\.git)?/?$", url)
            m === nothing && continue
            local sub = nothing
            for reg in ctx.registries
                local entry = get(reg, pkg.uuid, nothing)
                entry === nothing || (sub = Registry.registry_info(reg, entry).subdir)
            end
            local head = sub === nothing ? "" : string("/", sub)
            # (a library's package, `X_jll`, is tagged `X-v1.2.3+0`, whose `+` a URL writes as %2B)
            local version = replace(string(pkg.version), "+" => "%2B")
            # (a package in a folder of a repository has its name in its tag: `v1.2.3` alone is there another package's)
            local plain, named = string("v", version), string(pkg.name, "-v", version)
            for tag in (sub === nothing ? plain : named, sub === nothing ? named : plain, string(chopsuffix(pkg.name, "_jll"), "-v", version), nothing)
                tag === nothing && sub === nothing && (tag = page_commit(string(m[1], "/", m[2]), pkg.tree_hash))
                tag === nothing && continue
                local at = string("gh/", m[1], "/", m[2], "@", tag)
                local list = page_file(string("https://data.jsdelivr.com/v1/packages/", at, "?structure=flat"))
                list === nothing && continue
                local files = String[]
                for f in eachmatch(r"\"name\":\s*\"(/[^\"]+)\",\s*\"hash\":\s*\"[^\"]*\",\s*\"size\":\s*(\d+)", String(list::Vector{UInt8}))
                    local name = String(f[1]::SubString{String})
                    startswith(name, string(head, "/")) || continue
                    local own = name[ncodeunits(head)+1:end]
                    page_wants(own, parse(Int, f[2]::SubString{String})) || continue
                    push!(files, own)
                end
                local from = string("https://cdn.jsdelivr.net/", at, head)
                ccall(:page_ahead, Cvoid, (Any,), join((from * own for own in files), "\n"))
                for own in files
                    local bytes = page_file(from * own)
                    bytes === nothing && pkgerror("could not get ", own, " of ", pkg.name)
                    mkpath(dirname(string(path, own)))
                    write(string(path, own), bytes::Vector{UInt8})
                end
                isdir(path) || continue
                page_library(pkg.name, path)
                return true
            end
        end
        return false
    end
    # A library's package, `X_jll`, has a wrapper for each platform, which names the libraries of its artifact there. Where the page's site has those,
    # the wrapper for Linux becomes the one for any platform, which JLLWrappers includes for a package with one artifact for all; what that artifact
    # holds JLLWrappers looks for in the folder `override`, if there is one, and the page takes a library by its name alone (src/library.jl).
    function page_library(name::String, path::String)
        local wrappers = joinpath(path, "src", "wrappers")
        endswith(name, "_jll") && isdir(wrappers) || return
        local own = filter(startswith("x86_64-linux-gnu"), readdir(wrappers))
        isempty(own) && return
        local text = read(joinpath(wrappers, last(own)), String)
        local libraries = [String(m[1]::SubString{String}) for m in eachmatch(r"@declare_library_product\(\s*\w+,\s*\"([^\"]+)\"", text)]
        !isempty(libraries) && all(l -> ccall(:page_library, Any, (Any,), l)::Bool, libraries) || return
        write(joinpath(wrappers, "any.jl"), text)
        write(joinpath(path, "Artifacts.toml"), string("[", chopsuffix(name, "_jll"), "]\ngit-tree-sha1 = \"", "0"^40, "\"\n"))
        mkpath(joinpath(path, "override"))
        return
    end
    function download_source(ctx::Context, pkgs_to_install::Vector{NamedTuple{(:pkg, :urls, :path), Tuple{DownloadPkg, Set{String}, String}}},
            readonly::Bool, pidfile_stale_age::Int, done_verb::Symbol)
        local new = Set{UUID}()
        for (pkg, urls, path) in pkgs_to_install
            page_install(ctx, pkg, urls, path) || pkgerror("a page found no source of ", pkg.name, " ", string(pkg.version), " on jsDelivr")
            push!(new, pkg.uuid)
            printpkgstyle(ctx.io, done_verb, string(pkg.name, " v", pkg.version))
        end
        return new
    end
    # no program runs in a page: nothing is built, and a library made for a machine is of no use to it
    build_versions(ctx::Context, uuids::Set{UUID}; verbose = false, allow_reresolve::Bool = true) = nothing
    download_artifacts(ctx::Context, pkgs; platform = nothing, julia_version = VERSION, verbose::Bool = false, io::IO = stderr_f(), include_lazy::Bool = false, include_project::Bool = true) = nothing
end
# General's index has a line of one form for each of its 15,000 packages, which RegistryTools writes: the page's runtime reads them (src/files.jl).
# Any other index is read as TOML, as Pkg does.
@eval Pkg.Registry begin
    @noinline function _ensure_registry_loaded_slow!(r::RegistryInstance)
        return @lock r.load_lock begin
            isdefined(r, :pkgs) && return r
            r.cache = nothing
            r.in_memory_registry = nothing
            local text = read(joinpath(getfield(r, :path), "Registry.toml"), String)
            local at = findfirst("\n[packages]\n", text)
            local index = at === nothing ? nothing : ccall(:page_index, Any, (Any, Int), text, last(at))
            local d = Base.TOML.parse(Base.TOML.Parser{Dates}(index === nothing ? text : text[1:first(at)]; filepath = "Registry.toml"))
            r.name = d["name"]::String
            r.uuid = UUID(d["uuid"]::String)
            r.repo = get(d, "repo", nothing)::Union{String, Nothing}
            r.description = get(d, "description", nothing)::Union{String, Nothing}
            local pkgs = Dict{UUID, PkgEntry}()
            if index === nothing
                for (uuid, info) in d["packages"]::Dict{String, Any}
                    local u = UUID(uuid)
                    pkgs[u] = PkgEntry((info::Dict{String, Any})["path"]::String, getfield(r, :path), info["name"]::String, u)
                end
            else
                sizehint!(pkgs, length(index::Core.SimpleVector) ÷ 3)
                for k in 1:3:length(index)
                    local u = UUID(index[k]::UInt128)
                    pkgs[u] = PkgEntry(index[k+2]::String, getfield(r, :path), index[k+1]::String, u)
                end
            end
            r.pkgs = pkgs
            r.name_to_uuids = Dict{String, Vector{UUID}}()
            return r
        end
    end
end
# The resolver Pkg had until 1.14 reads the registry's entry of every package that any version of another names, its weak dependencies too: for JSON
# those are 600 packages. One reached through weak dependencies alone is never installed, so Pkg's new resolver leaves it out (SATResolve.jl
# build_pkg_data). Here it stands in the graph with no versions, as Pkg has a weak dependency that no registry knows.
let file = joinpath(pkgdir(Pkg), "src", "Operations.jl"), text = read(file, String)
    local from = first(findfirst("function deps_graph(", text))
    local source = text[from:last(findnext("\nend\n", text, from))]
    local change(s, p) = (count(p.first, s) == 1 || error("Pkg's deps_graph has changed: ", p.first); replace(s, p))
    source = change(source, r"union!\(uuids, deps_set\)\n(?= *union!\(all_weak_uuids)" => "\n")
    source = change(source, r"(?=    # Track weak dependencies that are not available in any registry\n)" => """
        for uuid in setdiff(all_weak_uuids, seen)
            push!(uuids, uuid)
            all_deps_compressed[uuid] = []; all_compat_compressed[uuid] = []
            weak_deps_compressed[uuid] = []; weak_compat_compressed[uuid] = []
            pkg_versions[uuid] = VersionNumber[]; pkg_versions_per_registry[uuid] = []
        end
    """)
    include_string(Pkg.Operations, source, "Operations.jl")
end
# the resolver Pkg had until 1.14, in Julia, which it still comes with: the new one asks a C library
@eval Pkg.Operations resolver_backend() = :maxsum
# A page is no machine a library was built for: a binary package loads and says it has none here, instead of looking for the one of the machine that
# wrote the image.
@eval Base.BinaryPlatforms begin
    HostPlatform() = Platform("wasm32", "wasi")
    platform_names["wasi"] = "WebAssembly"
end
# (a page has no files of precompiled code to look for, and `Pkg.status` would mark every package for it)
@eval Base isprecompiled(pkgs::AbstractVector{PkgId}; ignore_loaded::Bool = false) = fill(true, length(pkgs))
@eval FileWatching.Pidfile mkpidlock(f::Function, at::String, pid::Cint; kwopts...) = f()      # (a page's files are its own)
@eval Downloads function download(url::AbstractString, output::Union{ArgWrite, Nothing} = nothing; method = nothing, headers = Pair{String,String}[], timeout::Real = Inf,
        progress = nothing, verbose::Bool = false, debug = nothing, downloader = nothing)
    local bytes = ccall(:page_fetch, Any, (Any,), String(url))
    bytes === nothing && error("could not download ", url, ": it is not there, or its server does not let a page read it")
    output === nothing && (output = tempname())
    write(output, bytes::Vector{UInt8})
    return output
end
Pkg.UPDATED_REGISTRY_THIS_SESSION[] = true
