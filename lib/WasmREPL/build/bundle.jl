# The files a site serves, in one archive: `julia +rc build/bundle.jl <page folder> <image> <compiler module> <out.tar.gz>`. The page folder is what
# build/compile.jl wrote. It prints the archive's hash, which a site that downloads it asks for (docs/playground.jl).
using SHA
const (page, image, compiler, out) = ARGS
const WEB = joinpath(@__DIR__, "..", "web")
mktempdir() do dir
    for f in ("page.wasm", "julia_host.mjs", "julia_task.mjs"); cp(joinpath(page, f), joinpath(dir, f)); end
    cp(joinpath(@__DIR__, "..", "src", "fast.mjs"), joinpath(dir, "fast.mjs"))
    for f in ("repl.mjs", "repl.css", "worker.js", "registry.mjs"); cp(joinpath(WEB, f), joinpath(dir, f)); end
    for f in ("registry.jl", "sources.jl", "packages.mjs"); cp(joinpath(@__DIR__, f), joinpath(dir, f)); end         # (the site writes its registry and packages with them)
    cp(compiler, joinpath(dir, "compiler.wasm"))
    run(pipeline(`gzip -9 -n -c $image`, joinpath(dir, "julia.image.gz")))
    write(joinpath(dir, "sizes.json"), "{\"julia.image.gz\": $(filesize(joinpath(dir, "julia.image.gz")))}\n")
    # what the image holds is Julia's, and the libraries' that Julia comes with
    cp(joinpath(Sys.BINDIR, "..", "LICENSE.md"), joinpath(dir, "JULIA_LICENSE.md"))
    for f in readdir(dir; join = true)
        local bytes = read(f)
        for p in (homedir(), normpath(joinpath(@__DIR__, "..", "..", "..")), tempdir(), dirname(abspath(image)), "/private/tmp/")
            findfirst(codeunits(p), bytes) === nothing || error(basename(f), " holds a path of this machine")
        end
    end
    run(`tar -czf $(abspath(out)) -C $dir $(readdir(dir))`)
end
println(filesize(out), " bytes, sha256 ", bytes2hex(open(sha256, out)))
