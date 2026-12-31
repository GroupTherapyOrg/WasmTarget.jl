# playground.jl: the files of the playground, Julia itself compiled to WebAssembly. They are 34 MB, so they are not in the repository:
# lib/WasmREPL builds them, a release holds them, and the site takes the ones whose hash is written here.
#
# A folder in WASMREPL_FILES is used in their place, to look at files that are not released.
module Playground
using SHA, Downloads

const RELEASE = "https://github.com/GroupTherapyOrg/WasmTarget.jl/releases/download/wasmrepl-0.1.0-dev.1/wasmrepl-page.tar.gz"
const HASH = "d37c6ba534cc6d6bd609cd581df56bbb2d8058695d5a475f7625c6552639897a"

"The folder of the playground's files, downloaded into `cache` the first time."
function files(cache::AbstractString)
    local own = get(ENV, "WASMREPL_FILES", "")
    isempty(own) || return abspath(own)
    local folder = joinpath(cache, HASH[1:16])
    isfile(joinpath(folder, "repl.mjs")) && return folder
    local archive = Downloads.download(RELEASE)
    local found = bytes2hex(open(sha256, archive))
    found == HASH || error("$RELEASE has the hash $found, and docs/playground.jl asks for $HASH")
    mkpath(folder)
    run(`tar -xzf $archive -C $folder`)
    return folder
end

# the folder's name changes with the files, so a browser never pairs an old file with a new one
const MOUNT = "repl/" * HASH[1:16]
end # module
