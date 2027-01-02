# The files a site serves, in one archive: `julia +rc build/bundle.jl <page folder> <image> <compiler module> <out.tar.gz> [folder of packages]`. The page
# folder is what build/compile.jl wrote. It prints the archive's hash, which a site that downloads it asks for (docs/playground.jl).
#
# The folder of packages has the registry (registry.jl), the sources (sources.jl) and the files (packages.mjs) of one day: a package's file is good for
# the very versions it was made with, which that registry leads to. Without it a site writes the first two itself. Its folder of libraries has C libraries
# that packages call (libraries/), each downloaded as a program first calls it.
using SHA
const (page, image, compiler, out) = ARGS
const packages = get(ARGS, 5, "")
const WEB = joinpath(@__DIR__, "..", "web")
mktempdir() do dir
    for f in ("page.wasm", "julia_host.mjs", "julia_task.mjs"); cp(joinpath(page, f), joinpath(dir, f)); end
    cp(joinpath(@__DIR__, "..", "src", "fast.mjs"), joinpath(dir, "fast.mjs"))
    for f in ("repl.mjs", "repl.css", "worker.js", "registry.mjs", "gpu.mjs"); cp(joinpath(WEB, f), joinpath(dir, f)); end
    for f in ("registry.jl", "sources.jl", "packages.mjs", "null_gpu.mjs"); cp(joinpath(@__DIR__, f), joinpath(dir, f)); end         # (the site writes its registry and packages with them)
    cp(joinpath(@__DIR__, "together"), joinpath(dir, "together"))
    cp(compiler, joinpath(dir, "compiler.wasm"))
    run(pipeline(`gzip -9 -n -c $image`, joinpath(dir, "julia.image.gz")))
    write(joinpath(dir, "sizes.json"), "{\"julia.image.gz\": $(filesize(joinpath(dir, "julia.image.gz")))}\n")
    # what the image holds is Julia's, and the libraries' that Julia comes with
    cp(joinpath(Sys.BINDIR, "..", "LICENSE.md"), joinpath(dir, "JULIA_LICENSE.md"))
    isempty(packages) || for f in ("registry.gz", "sources", "packages", "libraries"); cp(joinpath(packages, f), joinpath(dir, f)); end
    for (at, _, names) in walkdir(dir), f in joinpath.(at, names)
        local bytes = read(f)
        for p in (homedir(), normpath(joinpath(@__DIR__, "..", "..", "..")), tempdir(), dirname(abspath(image)), "/private/tmp/")
            findfirst(codeunits(p), bytes) === nothing || error(basename(f), " holds a path of this machine")
        end
    end
    run(`tar -czf $(abspath(out)) -C $dir $(readdir(dir))`)
end
println(filesize(out), " bytes, sha256 ", bytes2hex(open(sha256, out)))
