# registry.jl <out>: Julia's registry of packages in one file, for a page to ask once where Pkg would ask it for thousands of small ones. It is the
# registry as Julia's package server gives it today, whole: a page finds in it what it would find at GitHub (web/registry.mjs reads it).
#
# The file, compressed by gzip: the length of a header in four bytes, the header, the files' text one kind after the other, which compresses best so,
# and the versions' hashes. They are taken out of the text, as twenty bytes each, for their digits do not compress.
module RegistryFile
using Downloads, Pkg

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
    return write_file(out, ncodeunits(index), lengths, take!(text), take!(hashes))
end
function write_file(out::String, index::Int, lengths, text::Vector{UInt8}, hashes::Vector{UInt8})::Int
    local header = string("{\"index\":", index, ",\"lengths\":{",
        join((string("\"", kind, "\":[", join(lengths[kind], ","), "]") for kind in KINDS), ","), "}}")
    open(pipeline(`gzip -9 -n`; stdout = out), "w") do io
        write(io, htol(UInt32(ncodeunits(header))), header, text, hashes)
    end
    return filesize(out)
end

# ---- packages of this repository, which General does not have: a page finds them as it finds any other ---------------------------------------------
"The parts of a registry's file: the length of its index and of each package's files, its text and its hashes."
function parts(file::String)
    local bytes = read(`gzip -d -c $file`)
    local n = Int(ltoh(only(reinterpret(UInt32, bytes[1:4]))))
    local header = String(bytes[5:4+n])
    local index = parse(Int, match(r"\"index\":(\d+)", header)[1])
    local lengths = Dict(kind => parse.(Int, split(match(Regex(string("\"", kind, "\":\\[([^\\]]*)\\]")), header)[1], ",")) for kind in KINDS)
    local size = index + sum(kind -> sum(max.(lengths[kind], 0)), KINDS)
    return index, lengths, bytes[5+n:4+n+size], bytes[5+n+size:end]
end
"""
    add_package(file, folder, repo, subdir)

Write the package in `folder` into a registry's file, at the version its `Project.toml` says: what General would hold of it, had it been registered
from that folder of `repo`. The file stays of the day it was made on, which the packages' files count on.
"""
function add_package(file::String, folder::String, repo::String, subdir::String)::Int
    local project = Pkg.TOML.parsefile(joinpath(folder, "Project.toml"))
    local name, uuid, deps, compat = project["name"], project["uuid"], get(project, "deps", Dict()), get(project, "compat", Dict())
    local index, lengths, text, hashes = parts(file)
    occursin(uuid, String(text[1:index])) && error("$name is in $file already")
    # (a registry's "1.12" is that version only, and its "1.12 - 1" what a project means by "1.12")
    local range(c) = (v = Pkg.Types.semver_spec(c); [string(r) for r in v.ranges])
    compat = Dict(k => (r = range(c); length(r) == 1 ? r[1] : r) for (k, c) in compat)
    local listed(d) = string("[0]\n", (string(k, " = ", repr(d[k]), "\n") for k in sort!(collect(keys(d))))...)
    local added = Dict("Package" => string("name = ", repr(name), "\nuuid = ", repr(uuid), "\nrepo = ", repr(string("https://github.com/", repo, ".git")), "\nsubdir = ", repr(subdir), "\n"),
        "Versions" => string("[", repr(project["version"]), "]\ngit-tree-sha1 = \"\"\n"), "Deps" => listed(deps), "Compat" => listed(compat))
    local line = string("\n", uuid, " = { name = ", repr(name), ", path = ", repr(string(first(name), "/", name)), " }\n")
    local out, at = IOBuffer(), index
    write(out, text[1:index], line)
    for kind in KINDS
        local n = sum(max.(lengths[kind], 0))
        write(out, text[at+1:at+n], get(added, kind, "")); at += n
        push!(lengths[kind], haskey(added, kind) ? ncodeunits(added[kind]) : -1)
    end
    return write_file(file, index + ncodeunits(line), lengths, take!(out), [hashes; Pkg.GitTools.tree_hash(folder)])
end

# What KernelAbstractions needs LLVM for, its backend for the processor, no page has (sources.jl's stand-ins): packages that are not loaded are not got
const LEFT_OUT = Dict("KernelAbstractions" => ["GPUToolbox", "Random123", "RandomNumbers", "SPIRVIntrinsics", "SPIRV_LLVM_Backend_jll",
        "SPIRV_Tools_jll", "ThreadTeams", "pocl_standalone_jll"],
    "GPUCompiler" => ["CompilerCaching", "ExprTools", "GPUToolbox", "InteractiveUtils", "JuliaIR", "LLVM", "LLVMGPU_jll", "Libdl", "Logging", "PrecompileTools", "Preferences", "REPL", "ScopedValues", "TOML", "Tracy", "UUIDs", "tree_sitter_gcn_jll", "tree_sitter_llvm_jll", "tree_sitter_ptx_jll", "tree_sitter_spirv_jll"],
    "LLVM" => ["CEnum", "LLVMExtra_jll", "LazyArtifacts", "Libdl", "Preferences", "Printf", "Unicode", "PrecompileTools", "Tracy", "LLVMGPU_jll", "Scratch"])
function leave_out(file::String)::Int
    local index, lengths, text, hashes = parts(file)
    local paths = [String(m[1]) for m in eachmatch(r"path = \"([^\"]+)\" \}", String(text[1:index]))]
    local out, at = IOBuffer(), index
    write(out, text[1:index])
    for kind in KINDS, (k, path) in enumerate(paths)
        local n = lengths[kind][k]
        n < 0 && continue
        local part = text[at+1:at+n]; at += n
        local names = kind in ("Deps", "Compat") ? get(LEFT_OUT, basename(path), nothing) : nothing
        names === nothing || (part = codeunits(join(filter(l -> !any(m -> startswith(l, string(m, " = ")), names), split(String(part), '\n')), '\n')); lengths[kind][k] = length(part))
        write(out, part)
    end
    return write_file(file, index, lengths, take!(out), hashes)
end
end # module
if abspath(PROGRAM_FILE) == @__FILE__()
    # with a folder, its package goes into the file that is there: `registry.jl <file> <folder> <owner/repository> <folder in it>`
    println(length(ARGS) == 4 ? (RegistryFile.leave_out(ARGS[1]); RegistryFile.add_package(ARGS...)) : RegistryFile.write_registry(ARGS...), " bytes")
end
