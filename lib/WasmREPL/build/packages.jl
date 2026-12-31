# Pkg in a page: its own registry reader, resolver and manifests, with what needs an operating system's own programs or a server that browsers may
# not ask replaced. Julia's package server sends no `access-control-allow-origin`, so the registry's files (src/files.jl) and the packages' come
# from jsDelivr, which serves what GitHub holds at each version's tag. Its files are not checked against the registry's `git-tree-sha1`: that is
# of a whole tree, and a page takes only what runs.
import Pkg, Downloads, FileWatching

@eval Pkg.Operations begin
    page_file(url::String) = ccall(:page_fetch, Any, (Any,), url)
    "Whether a page has a use for a file of a package: not its tests, its documents or its pictures."
    function page_wants(name::String, size::Int)
        any(d -> startswith(name, d), ("/test/", "/docs/", "/doc/", "/benchmark/", "/bench/", "/examples/", "/perf/", "/.")) && return false
        any(x -> endswith(name, x), (".png", ".gif", ".svg", ".jpg", ".md", ".ipynb", ".yml", ".yaml")) && return false
        return size < 4_000_000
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
            for tag in (string("v", version), string(pkg.name, "-v", version), string(chopsuffix(pkg.name, "_jll"), "-v", version))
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
                isdir(path) && return true
            end
        end
        return false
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
# the resolver Pkg had until 1.14, in Julia, which it still comes with: the new one asks a C library
@eval Pkg.Operations resolver_backend() = :maxsum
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
