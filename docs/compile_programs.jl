# Compiles the programs the site runs and puts them, with what a page needs to run them, in <site>/programs.
# The page shows the same files this reads (docs/programs, docs/start), so the code shown is the code that runs.
module CompilePrograms

using SHA
using WasmTarget

const PROGRAMS = joinpath(@__DIR__, "programs")
const FILES = ("shapes.jl", "tasks.jl", "dates.jl", "regex.jl", "bignum.jl", "matrix.jl", "parser.jl", "lorenz.jl", "table.jl")
const NAMES = Tuple(first(splitext(file)) for file in FILES)

# the compiler's own files, and this Julia
function compiler_key()
    root = pkgdir(WasmTarget)
    ctx = SHA.SHA256_CTX()
    for dir in ("src", "ext"), (folder, _, files) in walkdir(joinpath(root, dir)), f in sort(files)
        SHA.update!(ctx, read(joinpath(folder, f)))
    end
    SHA.update!(ctx, codeunits(string(VERSION)))
    return bytes2hex(SHA.digest!(ctx))
end
const COMPILER_KEY = compiler_key()

# a program's `main`, read into a module of its own
function load(name::String)
    program = Module(:Example)
    Core.eval(program, :(using Base))
    Base.include(program, joinpath(PROGRAMS, name * ".jl"))
    return Base.invokelatest(getglobal, program, :main)
end

# the compiled program, kept in `cache` until its source, the compiler or this Julia changes
function compiled(name::String, cache::String)
    key = bytes2hex(sha256(COMPILER_KEY * read(joinpath(PROGRAMS, name * ".jl"), String)))[1:16]
    held = joinpath(cache, "$name-$key.wasm")
    if !isfile(held)
        seconds = @elapsed bytes = Base.invokelatest(WasmTarget.compile, load(name), (Int64,))
        mkpath(cache)
        write(held, bytes)
        @info "compiled $name.jl" seconds = round(seconds; digits = 1) bytes = length(bytes)
    end
    return held
end

function build(site::String, cache::String)
    out = mkpath(joinpath(site, "programs"))
    for name in NAMES
        cp(compiled(name, cache), joinpath(out, name * ".wasm"); force = true)
    end
    for file in ("julia_host.mjs", "julia_task.mjs")
        cp(joinpath(pkgdir(WasmTarget), "src", "js", file), joinpath(out, file); force = true)
    end
    for file in ("run.mjs", "worker.mjs")
        cp(joinpath(@__DIR__, "assets", file), joinpath(out, file); force = true)
    end
    return out
end

end # module
