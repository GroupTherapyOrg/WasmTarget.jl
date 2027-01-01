# playground.jl: the files of the playground, Julia itself compiled to WebAssembly. They are 34 MB, so they are not in the repository:
# lib/WasmREPL builds them, a release holds them, and the site takes the ones whose hash is written here.
#
# A folder in WASMREPL_FILES is used in their place, to look at files that are not released.
module Playground
using SHA, Downloads

const RELEASE = "https://github.com/GroupTherapyOrg/WasmTarget.jl/releases/download/wasmrepl-0.1.0-dev.2/wasmrepl-page.tar.gz"
const HASH = "2b2afb9a142cf686e84ad4eb7da871b92de19b679ce8cea9b9c3280a67944e88"

"The folder of the playground's files, downloaded into `cache` the first time."
function files(cache::AbstractString)
    local own = get(ENV, "WASMREPL_FILES", "")
    isempty(own) || return with_packages(abspath(own))
    local folder = joinpath(cache, HASH[1:16])
    isfile(joinpath(folder, "repl.mjs")) && return with_packages(folder)
    local archive = Downloads.download(RELEASE)
    local found = bytes2hex(open(sha256, archive))
    found == HASH || error("$RELEASE has the hash $found, and docs/playground.jl asks for $HASH")
    mkpath(folder)
    run(`tar -xzf $archive -C $folder`)
    return with_packages(folder)
end

"""
The folder, with two things of Julia's packages as they are today: the registry in one file, which the page asks once where Pkg would ask for
thousands of small ones, and the sources of packages that people often add.
Without them the page asks other sites for those, so a server that does not answer stops no build.
"""
function with_packages(folder::AbstractString)
    written(folder, "registry.jl", "registry.gz")
    written(folder, "sources.jl", "sources")
    return folder
end
"Runs the folder's `script` to write `name` there, unless it has one of today."
function written(folder::AbstractString, script::AbstractString, name::AbstractString)
    local writer, out = joinpath(folder, script), joinpath(folder, name)
    isfile(writer) || return nothing
    ispath(out) && time() - mtime(out) < 24 * 3600 && return nothing
    local new = out * ".new"
    rm(new; force = true, recursive = true)
    if success(pipeline(`$(Base.julia_cmd()) --startup-file=no $writer $new`; stdout, stderr))
        mv(new, out; force = true)
    else
        rm(new; force = true, recursive = true)
        @warn "the playground's packages were not written" name
    end
    return nothing
end

# the folder's name changes with the files, so a browser never pairs an old file with a new one
const MOUNT = "repl/" * HASH[1:16]
end # module
