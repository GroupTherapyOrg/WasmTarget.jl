# How a page's Base loads a package: from the file that loading it made before (src/package.jl), or from its source, which makes that file. Julia starts
# a process for that and looks files up by their times (base/loading.jl); a page has neither, and a package's folder is of one version for good.
@eval Base begin
    "What a package's file is called: its version's folder and its name; empty for one whose source may change, or that is made by preferences."
    function page_key(pkg::PkgId, path::String)
        local at = findfirst("/.julia/packages/", path)
        at === nothing && return startswith(path, "/usr/share/julia/stdlib/") ? string("stdlib/", pkg.name) : ""
        pkg.uuid === nothing || isempty(get_preferences(pkg.uuid)) || return ""
        local parts = split(path[last(at)+1:end], '/')
        return length(parts) < 3 ? "" : string(parts[1], "/", parts[2], "/", pkg.name)
    end
    function page_restored(pkg::PkgId, key::String, path::String)
        local uses = ccall(:page_package, Any, (Any,), key)
        uses === nothing && return nothing
        for i in 1:2:length(uses::SimpleVector)
            local dep = PkgId(UUID(uses[i+1]::UInt128), uses[i]::String)
            maybe_root_module(dep) === nothing && _require_prelocked(dep)
        end
        local restored = ccall(:page_restore, Any, (Any,), key)
        restored === nothing && return nothing
        for m in restored::Vector{Any}
            isdefinedglobal(m::Module, Docs.META) && push!(Docs.modules, m)
            is_root_module(m) && register_root_module(m)
        end
        unlock(require_lock)
        try; ccall(:page_start, Cvoid, (Any,), key); finally; lock(require_lock); end
        return maybe_root_module(pkg)
    end
    function __require_prelocked(pkg::PkgId, env)
        assert_havelock(require_lock)
        local spec = locate_package_load_spec(pkg, env)
        spec === nothing && throw(ArgumentError("""
            Package $(repr(MIME"text/plain"(), pkg)) is required but does not seem to be installed:
             - Run `Pkg.instantiate()` to install all recorded dependencies.
            """))
        local path = spec.path
        set_pkgorigin_version_path(pkg, path)
        local key = page_key(pkg, path)
        if key != ""
            local restored = page_restored(pkg, key, path)
            restored isa Module && return restored
        end
        # (as Julia does for a package it has no file for)
        local uuid = pkg.uuid === nothing ? (UInt64(0), UInt64(0)) : convert(NTuple{2,UInt64}, pkg.uuid)
        local old = ccall(:jl_module_uuid, NTuple{2,UInt64}, (Any,), __toplevel__)
        local edition = Core.get_edition(__toplevel__)
        uuid === old || ccall(:jl_set_module_uuid, Cvoid, (Any, NTuple{2,UInt64}), __toplevel__, uuid)
        Core.set_edition(__toplevel__, spec.julia_edition)
        ccall(:page_record, Cvoid, (Any, Any, Any), key, pkg.name, pkg.uuid === nothing ? UInt128(0) : pkg.uuid.value)
        unlock(require_lock)
        local loaded = nothing
        try
            include(__toplevel__, path)
            loaded = maybe_root_module(pkg)
        catch
            unreference_module(pkg)
            rethrow()
        finally
            try
                local why = ccall(:page_recorded, Any, (Any,), loaded isa Module)
                why === nothing || @debug string("No file for ", pkg.name, ": ", why)
            finally
                Core.set_edition(__toplevel__, edition)
                lock(require_lock)
                uuid === old || ccall(:jl_set_module_uuid, Cvoid, (Any, NTuple{2,UInt64}), __toplevel__, old)
            end
        end
        return loaded
    end
    """
    What the site has compiled with several packages loaded, for when they all are: the methods of one may make stale what another's file has (CSV's do
    that to DataFrames' printing of tables), and no one package's file can have it then. Each row is such a file's key and name, its UUID, and
    the name and UUID of each package it was made with, as `package:together` lists them (packages.mjs).
    """
    const page_together = Any[nothing]
    function page_joined(::PkgId)
        ccall(:page_recording, Any, ())::Bool && return nothing
        if page_together[1] === nothing
            local list = ccall(:page_fetch, Any, (Any,), "package:together")
            page_together[1] = list === nothing ? Any[] : Any[split(line, ' ') for line in eachsplit(String(list::Vector{UInt8}), '\n'; keepempty = false)]
        end
        for (i, row) in enumerate(page_together[1])
            all(k -> haskey(loaded_modules, PkgId(UUID(row[k+1]), row[k])), 4:2:length(row)) || continue
            deleteat!(page_together[1], i)                   # (once: if it is not good for these versions, it will not be)
            @lock require_lock page_restored(PkgId(UUID(row[3]), row[2]), String(row[1]), "")
            return nothing
        end
        return nothing
    end
    push!(package_callbacks, page_joined)
end
