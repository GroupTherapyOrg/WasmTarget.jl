# gpu_demos.jl: the demos of the GPU page, compiled. Their Julia files are in docs/gpu/demos. They need packages that the docs do not (WaterLily, a branch of
# Oceananigans), and the compiler of the branch feat/webgpu-kernels, so a release holds them, and the site takes the ones whose hash is written here.
#
# A folder in GPU_DEMO_FILES is used in their place, to look at demos that are not released.
module GpuDemos
using SHA, Downloads

const RELEASE = "https://github.com/GroupTherapyOrg/WasmTarget.jl/releases/download/gpu-demos-1/gpu-demos.tar.gz"
const HASH = "958df7489cba5021f6f4dee39bf5c57072058e633b02b882e697a1a8b9e6a0a1"
const SCRIPTS = joinpath(@__DIR__, "gpu")

"The folder of the demos beside the scripts that run them, made in `cache`."
function files(cache::AbstractString)
    local own = get(ENV, "GPU_DEMO_FILES", "")
    local folder = joinpath(cache, isempty(own) ? HASH[1:16] : "own")
    mkpath(folder)
    if !isempty(own)
        for f in filter(endswith(".wasm"), readdir(own)); cp(joinpath(own, f), joinpath(folder, f); force = true); end
    elseif !isfile(joinpath(folder, "LICENSES.txt"))
        local archive = Downloads.download(RELEASE)
        local found = bytes2hex(open(sha256, archive))
        found == HASH || error("$RELEASE has the hash $found, and docs/gpu_demos.jl asks for $HASH")
        run(`tar -xzf $archive -C $folder`)
    end
    for f in readdir(SCRIPTS); isfile(joinpath(SCRIPTS, f)) && !endswith(f, ".wasm") && cp(joinpath(SCRIPTS, f), joinpath(folder, f); force = true); end
    return folder
end

# the folder's name changes with the demos, so a browser never pairs an old one with a new page
const MOUNT = "gpu-files/" * HASH[1:16]
end # module
