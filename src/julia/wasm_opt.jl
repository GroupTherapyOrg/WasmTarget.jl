# wasm-opt on a module's bytes (dev/MARCH.md 1.D; the lead's ruling, 2026-10-28): the substance of
# dart's runWasmOpt (dart2wasm/lib/io_util.dart:161-197, out of scope as the command-line driver's
# file manager), as a library call on bytes. wasm-opt comes from Binaryen_jll, its version pinned in
# dev/PARITY_MASTER.md beside dart's own binaryen rev.

# Binaryen_jll's package id, loaded on the first run: the jll is WasmTarget's dependency, its
# artifact the wasm-opt executable
@quarantine pin"dart2wasm/lib/compiler_options.dart:57 WasmCompilerOptions.wasmOptPath" "where the wasm-opt executable lies, as dart2wasm's option names its path; Julia differs: the executable is Binaryen_jll's artifact, a dependency of WasmTarget found by its package id on the first run, where dart takes a path from its command line or the SDK" Base.PkgId const _BINARYEN_JLL = Base.PkgId(Base.UUID("a54ac8ab-712d-5a0e-8e11-9296c0d3c20e"), "Binaryen_jll")

"""
    run_wasm_opt(bytes, flags, at) -> Vector{UInt8}

Run wasm-opt over the module `bytes` with `flags` and return the module it writes: dart's
runWasmOpt, its input and output files a temporary directory's, since a library compile has no
file manager. wasm-opt validates its input and its output; a failure (any nonzero exit) rejects,
located, with its stdout and stderr: the module WasmTarget built, or wasm-opt's rewrite of it, is
not one wasm-opt accepts. dart reads the minified class names from the source map before and adds
them back after; a library compile emits no source map (src/compile.jl), so there are none.

wasm-opt's output is not built by WasmTarget's builder, so the builder's refusals do not cover it:
the differential runner checks the optimized module against native Julia beside the unoptimized
one.
"""
@quarantine pin"dart2wasm/lib/io_util.dart:133 CompilerPhaseInputOutputManager.runWasmOpt" "wasm-opt run as a process over a module written to a file, its flags then the input and -o output, as dart2wasm runs it; Julia differs: the process is Binaryen_jll's executable run over temporary files and its output read back as bytes, with no source map or module split" Base.pipeline function run_wasm_opt(bytes::Vector{UInt8}, flags::Vector{String}, at::String)::Vector{UInt8}
    local jll = Base.require(_BINARYEN_JLL)
    local wasm_opt = Base.invokelatest(getfield(jll, :wasmopt))::Cmd
    return mktempdir() do dir
        local wasm_in = joinpath(dir, "in.wasm"); local wasm_out = joinpath(dir, "out.wasm")
        write(wasm_in, bytes)
        local out = IOBuffer(); local err = IOBuffer()
        local cmd = `$wasm_opt $flags $wasm_in -o $wasm_out`
        # Binaryen_jll on Windows ships libbinaryen.dll (MinGW); its static ThreadPool
        # destructor calls std::thread::join() during DLL_PROCESS_DETACH under the OS
        # loader lock, deadlocking wasm-opt.exe on exit whenever >1 worker thread is
        # spawned. BINARYEN_CORES=1 keeps wasm-opt single-threaded (no worker threads).
        # Never set an empty value on any OS: Binaryen calls std::stoi(getenv(...)).
        if Sys.iswindows() && isempty(get(ENV, "BINARYEN_CORES", ""))
            cmd = addenv(cmd, "BINARYEN_CORES" => "1")
        end
        local proc = run(pipeline(ignorestatus(cmd); stdin = devnull, stdout = out, stderr = err))
        proc.exitcode == 0 ||
            reject!(InvalidModule("src/julia/wasm_opt.jl: wasm-opt failed with exit code $(proc.exitcode):\n$(String(take!(out)))\n$(String(take!(err)))"), at)
        read(wasm_out)
    end
end

"""
    wasm_opt_level_flag(opt_level::Symbol) -> String

Validate `opt_level` and return the Binaryen `wasm-opt` optimization-level flag string.
Accepted values: `:Os` (default, size+speed balanced), `:O3` (maximum runtime speed),
`:O2` (standard speed optimization), `:Oz` (minimum binary size). Throws `ArgumentError`
for any other symbol.
"""
@quarantine pin"dart2wasm/lib/compile.dart:159 _binaryenFlags" "Binaryen wasm-opt optimization level flag (:Os, :O3, :O2, :Oz); dart2wasm hardcodes -Os in _binaryenFlags, while Julia callers compiling CPU-hot kernels or islands need :O3/:O2/:Oz selectable via opt_level without mutating dart's verbatim flag list" Core.Symbol function wasm_opt_level_flag(opt_level::Symbol)::String
    opt_level === :Os && return "-Os"
    opt_level === :O3 && return "-O3"
    opt_level === :O2 && return "-O2"
    opt_level === :Oz && return "-Oz"
    throw(ArgumentError("Invalid opt_level: :$opt_level (expected one of :Os, :O3, :O2, :Oz)"))
end
