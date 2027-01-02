# The C libraries Julia's Base calls (PCRE2 10.44, GMP 6.3.0, MPFR 4.2.2: src/lib/julia_c.o), each compiled from its own source at the
# version Julia links (dev/clib/build.sh). Julia's process loads such a library and calls it by address; a module imports each
# function it calls from WASM_LIBRARY, and the link puts them inside the program, as a static linker puts an archive's members
# inside an executable: lld, the linker Julia ships, links from the object the functions the program imports and what they
# reach, a module with a memory of its own; Binaryen's wasm-merge joins the two modules, binding each import to its export, and
# wasm-metadce drops what no export of the program reaches. The result is one module, which asks its host for nothing more. A
# program that calls no library runs none of the three.

"""The module name a program imports a C library's functions by, those of src/lib/julia_c.o."""
@quarantine pin"julia/base/pcre.jl:12 PCRE_LIB" "the C libraries a program links are one relocatable object, whose functions its foreign calls import by this name" Core.String const WASM_LIBRARY = String("julia_c")

"""
    run_binaryen(tool, args, wasm_out, at)

Run Binaryen_jll's `tool` with `args`, which write `wasm_out`, and return its bytes; a failure rejects, located, with the
tool's text.
"""
@quarantine pin"dart2wasm/lib/io_util.dart:133 CompilerPhaseInputOutputManager.runWasmOpt" "a Binaryen tool run as a process over files, as dart2wasm runs wasm-opt; Julia differs: the executables lie beside Binaryen_jll's wasm-opt" Base.pipeline function run_binaryen(tool::String, args::Cmd, wasm_out::String, at::String)::Vector{UInt8}
    local jll = Base.require(_BINARYEN_JLL)
    local wasm_opt = Base.invokelatest(getfield(jll, :wasmopt))::Cmd
    local exe = joinpath(dirname(first(wasm_opt.exec)), Sys.iswindows() ? "$tool.exe" : tool)
    local cmd = addenv(setenv(`$exe $args`, wasm_opt.env), "BINARYEN_CORES" => "1")
    local out = IOBuffer(); local err = IOBuffer()
    local proc = run(pipeline(ignorestatus(cmd); stdin = devnull, stdout = out, stderr = err))
    proc.exitcode == 0 ||
        reject!(InvalidModule("src/julia/wasm_link.jl: $tool failed with exit code $(proc.exitcode):\n$(String(take!(out)))\n$(String(take!(err)))"), at)
    return read(wasm_out)
end

"""
    run_wasm_link(bytes, functions, exports, features, strip_names, given, at) -> Vector{UInt8}

The module `bytes` with the C `functions` it imports from WASM_LIBRARY linked into it: lld over src/lib/julia_c.o and the archives the program was `given` (Config.libraries), wasm-merge, then
wasm-metadce with the program's own `exports` as its roots, so none of the library's exports stays.
"""
@quarantine pin"dart2wasm/lib/io_util.dart:133 CompilerPhaseInputOutputManager.runWasmOpt" "Julia's own lld and Binaryen's linker run over a program and the C functions it calls, as dart2wasm runs wasm-opt; dart2wasm links no library, its programs calling none" Base.mktempdir function run_wasm_link(bytes::Vector{UInt8}, functions::Vector{String}, exports::Vector{String}, features::Vector{String}, strip_names::Bool, given::Vector{String}, at::String)::Vector{UInt8}
    # wasm-metadce's graph is read without escapes (its own note), so a name that needs one has no spelling in it
    for e in exports
        any(c -> c == '"' || c == '\\' || iscntrl(c), e) &&
            reject!(ProgramError("src/julia/wasm_link.jl: the export $(repr(e)) of a program that links a C library, whose name holds a character the linker's list cannot spell"), at)
    end
    local object = joinpath(pkgdir(@__MODULE__)::String, "src", "lib", "julia_c.o")
    local archives = String[joinpath(dirname(object), a) for a in ("openblas.a", "stdlib.a", "special.a")]
    local names = strip_names ? String[] : String["-g"]
    return mktempdir() do dir
        local program = joinpath(dir, "program.wasm"); local library = joinpath(dir, "library.wasm"); local merged = joinpath(dir, "merged.wasm")
        local graph = joinpath(dir, "graph.json"); local linked = joinpath(dir, "linked.wasm")
        write(program, bytes)
        # the C stack first, so one that overflows leaves the memory and traps
        local link = `$(Base.Linking.lld()) -flavor wasm --no-entry --gc-sections $(strip_names ? "--strip-all" : "--strip-debug") --stack-first -z stack-size=1048576 $(String["--export=$f" for f in functions]) $object $given $archives -o $library`
        local err = IOBuffer()
        local proc = run(pipeline(ignorestatus(link); stdin = devnull, stdout = err, stderr = err))
        proc.exitcode == 0 ||
            reject!(InvalidModule("src/julia/wasm_link.jl: lld failed with exit code $(proc.exitcode):\n$(String(take!(err)))"), at)
        # the module asks nothing more of its host for its libraries: one made for WASI prints, reads files or asks the time by calls of these
        local asked = String[]
        isempty(given) || wasm_functions!(Dict{Symbol,String}(), read(library), "the linked libraries", asked)
        isempty(asked) ||
            reject!(ProgramError("src/julia/wasm_link.jl: the libraries given call $(join(unique!(sort!(asked)), ", ")), which an operating system answers and a page has none"), at)
        run_binaryen("wasm-merge", `$program program $library $WASM_LIBRARY $features $names --skip-export-conflicts -o $merged`, merged, at)
        write(graph, "[", join(("{\"name\": \"export $k\", \"root\": true, \"export\": \"$e\"}" for (k, e) in enumerate(exports)), ",\n "), "]\n")
        run_binaryen("wasm-metadce", `$merged $features $names -f $graph -o $linked`, linked, at)
    end
end
