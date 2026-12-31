# registry.jl <out>: Julia's registry of packages in one file, for a page to ask once where Pkg would ask it for thousands of small ones. It is the
# registry as Julia's package server gives it today, whole: a page finds in it what it would find at GitHub (web/registry.mjs reads it).
#
# The file, compressed by gzip: the length of a header in four bytes, the header, the files' text one kind after the other, which compresses best so,
# and the versions' hashes. They are taken out of the text, as twenty bytes each, for their digits do not compress.
module RegistryFile
using Downloads

const SERVER = "https://pkg.julialang.org"
const GENERAL = "23338594-aafe-5451-b93e-139f81909106"
const KINDS = ["Package", "Versions", "Deps", "WeakDeps", "Compat", "WeakCompat"]

"The registry's folder, unpacked, as the package server has it now."
function general()::String
    local names = String(take!(Downloads.download(string(SERVER, "/registries"), IOBuffer())))
    local at = match(Regex(string("/registry/", GENERAL, "/[0-9a-f]{40}")), names)
    at === nothing && error("$SERVER names no registry General")
    local folder = mktempdir()
    local archive = Downloads.download(string(SERVER, at.match))
    run(`tar -xzf $archive -C $folder`)
    return folder
end
"A file's text without its hashes, which go to `hashes`; where each was, its quotes are left empty."
function plain(text::String, hashes::IOBuffer)::String
    return replace(text, r"git-tree-sha1 = \"[0-9a-f]{40}\"" => s -> (write(hashes, hex2bytes(s[18:57])); "git-tree-sha1 = \"\""))
end
function write_registry(out::String, folder::String = general())::Int
    local index = read(joinpath(folder, "Registry.toml"), String)
    local paths = [String(m[1]) for m in eachmatch(r"path = \"([^\"]+)\" \}", index)]
    isempty(paths) && error("Registry.toml names no packages")
    local text, hashes = IOBuffer(), IOBuffer()
    write(text, index)
    local lengths = Dict(kind => Int[] for kind in KINDS)
    for kind in KINDS, path in paths
        local file = joinpath(folder, path, string(kind, ".toml"))
        push!(lengths[kind], isfile(file) ? write(text, plain(read(file, String), hashes)) : -1)
    end
    local header = string("{\"index\":", ncodeunits(index), ",\"lengths\":{",
        join((string("\"", kind, "\":[", join(lengths[kind], ","), "]") for kind in KINDS), ","), "}}")
    open(pipeline(`gzip -9 -n`; stdout = out), "w") do io
        write(io, htol(UInt32(ncodeunits(header))), header, take!(text), take!(hashes))
    end
    return filesize(out)
end
end # module
abspath(PROGRAM_FILE) == @__FILE__() && println(RegistryFile.write_registry(ARGS[1], ARGS[2:end]...), " bytes")
