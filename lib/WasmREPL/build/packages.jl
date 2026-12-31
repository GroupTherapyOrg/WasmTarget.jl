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
            for tag in (string("v", pkg.version), string(pkg.name, "-v", pkg.version))
                local at = string("gh/", m[1], "/", m[2], "@", tag)
                local list = page_file(string("https://data.jsdelivr.com/v1/packages/", at, "?structure=flat"))
                list === nothing && continue
                for f in eachmatch(r"\"name\":\s*\"(/[^\"]+)\",\s*\"hash\":\s*\"[^\"]*\",\s*\"size\":\s*(\d+)", String(list::Vector{UInt8}))
                    local name = String(f[1]::SubString{String})
                    startswith(name, string(head, "/")) || continue
                    local own = name[ncodeunits(head)+1:end]
                    page_wants(own, parse(Int, f[2]::SubString{String})) || continue
                    local bytes = page_file(string("https://cdn.jsdelivr.net/", at, name))
                    bytes === nothing && pkgerror("could not get ", name, " of ", pkg.name)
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
            page_install(ctx, pkg, urls, path) || pkgerror("a page found no source of ", pkg.name, " ", pkg.version, " on jsDelivr")
            push!(new, pkg.uuid)
            printpkgstyle(ctx.io, done_verb, string(pkg.name, " v", pkg.version))
        end
        return new
    end
    # no program runs in a page: nothing is built, and a library made for a machine is of no use to it
    build_versions(ctx::Context, uuids::Set{UUID}; verbose = false, allow_reresolve::Bool = true) = nothing
    download_artifacts(ctx::Context, pkgs; platform = nothing, julia_version = VERSION, verbose::Bool = false, io::IO = stderr_f(), include_lazy::Bool = false, include_project::Bool = true) = nothing
end
# General's index has a line of one form for each of its 15,000 packages, which RegistryTools writes; any other index is read as TOML
@eval Pkg.Registry begin
    function parsefile(::Nothing, folder::AbstractString, file::AbstractString)
        file == "Registry.toml" || return _parsefile(joinpath(folder, file))
        local text = read(joinpath(folder, file), String)
        local at = findfirst("\n[packages]\n", text)
        at === nothing && return _parsefile(joinpath(folder, file))
        local d = Base.TOML.parse(Base.TOML.Parser{Dates}(text[1:first(at)]; filepath = file))
        local packages = Dict{String,Any}()
        sizehint!(packages, 16000)
        local i = last(at) + 1
        while i <= ncodeunits(text)
            local j = something(findnext('\n', text, i), ncodeunits(text) + 1)
            if j > i
                local n = findnext('"', text, i + 49)
                j - i > 50 && n !== nothing && codeunit(text, i + 48) == UInt8('"') || return _parsefile(joinpath(folder, file))
                startswith(SubString(text, n), "\", path = \"") && codeunit(text, j - 3) == UInt8('"') || return _parsefile(joinpath(folder, file))
                packages[String(SubString(text, i, i + 35))] = Dict{String,Any}("name" => String(SubString(text, i + 49, n - 1)), "path" => String(SubString(text, n + 11, j - 4)))
            end
            i = j + 1
        end
        d["packages"] = packages
        return d
    end
end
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
