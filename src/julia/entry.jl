# The compile entry a Julia caller uses: one or more declared `Entry` callables with a typed `Config`.
# A Julia program reaches the compiler as one or more callables and their argument types, where dart's
# driver reaches dart2wasm/lib/compile.dart:216 compile with a Kernel component.

"""
    Config(;
        host = :standalone,
        optimize = true,
        opt_level = :Os,
        host_modules = String[],
        libraries = [],
        world = Base.get_world_counter(),
        trim_patches = true,
        pre_image_hooks = Function[],
        exception_mode = :values,
        ir_cache = false,
        strip_names = true,
        unsafe_traps_never_happen = false,
        trim = :safe,
        assert_types = false,
        show_errors = false,
        exact_muladd = false,
    )

Typed compile configuration for `compile(entries; config)`:
- `host`: `:standalone` (default, pure WasmGC) or `:js`
- `optimize`: run `wasm-opt` (default `true`)
- `opt_level`: `:Os` (default), `:Oz`, `:O2`, `:O3`
- `host_modules`: module names allowed for foreign host imports
- `libraries`: the C libraries to link, each the name its `ccall`s have for it and its wasm32 archive or archives,
  `["libz" => "libz.a"]`. A library is linked into the module, and only the functions the program calls are.
  C's `long` and `size_t` are 4 bytes there and 8 in Julia: an array of them is read wrongly and not caught, so the C code should
  say `int64_t`, or the call pass an `Int32` array declared as `Ptr{Int32}`
- `world`: world age at which inference and trim verification run
- `trim_patches`: enable layered `juliac --trim` overlays (default `true`)
- `pre_image_hooks`: zero-arg hooks invoked before world capture
- `exception_mode`: `:values` (default), `:control`, or `:none`
- `ir_cache`: cache world-independent CFG and stackifier layouts across compiles (default `false`)
- `strip_names`: omit Wasm custom `name` section (default `true`, honored with or without `optimize`)
- `unsafe_traps_never_happen`: pass Binaryen `--traps-never-happen` in `:values`/`:control` modes (default `false`, always stripped in `:none`)
- `trim`: `:safe` (default) refuses a program with a call or a type only run time knows that WasmTarget cannot resolve,
  `:unsafe_warn` warns of each and ends the program, with the reason, where one is reached: `juliac --trim=safe` and `--trim=unsafe-warn`
- `assert_types`: check, as the program runs, each value against the types the compiler found for it, and end the program at the first
  that differs, naming its line: a test of the compiler, V8's `--assert-types` (default `false`)
- `show_errors`: print an error no entry catches to standard error, `ERROR: ` and Julia's message, before it goes on to the host as a
  `WebAssembly.Exception` (default `false`: the code that writes messages adds 20 to 400 KB)
- `exact_muladd`: round each `muladd` once, as a processor with fused multiply-add does (default `false`). WebAssembly has no such instruction, so
  this is several times slower in `exp`, `sin` and most of Julia's other math. Without it a result can differ from native
  Julia's in the last digits, and `Core.Intrinsics.have_fma` answers `false`
"""
@quarantine pin"dart2wasm/lib/compiler_options.dart:35 WasmCompilerOptions" "typed user-facing compile options carried into ClosedWorld and Dart2Wasm.compile, as dart's WasmCompilerOptions holds compiler configuration (dart2wasm/lib/compiler_options.dart:35 WasmCompilerOptions); exception_mode follows formal(dev/formal/ExceptionMode.tla) ValuesExact, ControlNoPayload, TrapPreserved, NoneNoCatch, NoExcStackOutsideValues, NoEHInNone" Core.Symbol struct Config
    host::Symbol
    optimize::Bool
    opt_level::Symbol
    host_modules::Vector{String}
    libraries::Vector{CLibrary}
    world::UInt
    trim_patches::Bool
    pre_image_hooks::Vector{Function}
    exception_mode::Symbol
    ir_cache::Bool
    strip_names::Bool
    unsafe_traps_never_happen::Bool
    trim::Symbol
    assert_types::Bool
    show_errors::Bool
    exact_muladd::Bool
    function Config(host::Symbol, optimize::Bool, opt_level::Symbol, host_modules::Vector{String}, world::UInt, trim_patches::Bool, pre_image_hooks::Vector{Function}, exception_mode::Symbol, ir_cache::Bool, strip_names::Bool = true, unsafe_traps_never_happen::Bool = false, trim::Symbol = :safe, assert_types::Bool = false, show_errors::Bool = false, libraries::Vector{CLibrary} = CLibrary[], exact_muladd::Bool = false)
        (host === :standalone || host === :js) ||
            reject!(ProgramError("Config.host must be :standalone or :js, got :$host"), "Config")
        (exception_mode === :values || exception_mode === :control || exception_mode === :none) ||
            reject!(ProgramError("Config.exception_mode must be :values, :control, or :none, got :$exception_mode"), "Config")
        (trim === :safe || trim === :unsafe_warn) ||
            reject!(ProgramError("Config.trim must be :safe or :unsafe_warn, got :$trim"), "Config")
        show_errors && exception_mode !== :values &&
            reject!(ProgramError("Config.show_errors needs exception_mode = :values, whose exceptions hold an error, got :$exception_mode"), "Config")
        wasm_opt_level_flag(opt_level)
        return new(host, optimize, opt_level, host_modules, libraries, world, trim_patches, pre_image_hooks, exception_mode, ir_cache, strip_names, unsafe_traps_never_happen, trim, assert_types, show_errors, exact_muladd)
    end
end
@quarantine pin"dart2wasm/lib/compiler_options.dart:70 WasmCompilerOptions.defaultOptions" "keyword constructor for Config with live v0.8.0 defaults, as dart provides WasmCompilerOptions.defaultOptions (dart2wasm/lib/compiler_options.dart:70 WasmCompilerOptions.defaultOptions)" WasmTarget.Config function Config(; host::Symbol = :standalone, optimize::Bool = true, opt_level::Symbol = :Os, host_modules::AbstractVector{<:AbstractString} = String[], libraries::AbstractVector = Pair{String,String}[], world::UInt = Base.get_world_counter(), trim_patches::Bool = true, pre_image_hooks::AbstractVector{<:Function} = Function[], exception_mode::Symbol = :values, ir_cache::Bool = false, strip_names::Bool = true, unsafe_traps_never_happen::Bool = false, trim::Symbol = :safe, assert_types::Bool = false, show_errors::Bool = false, exact_muladd::Bool = false)::Config
    return Config(host, optimize, opt_level, String[String(m) for m in host_modules], world, trim_patches, Function[h for h in pre_image_hooks], exception_mode, ir_cache, strip_names, unsafe_traps_never_happen, trim, assert_types, show_errors,
                  CLibrary[CLibrary(name, files isa AbstractString ? String[files] : String[f for f in files]) for (name, files) in libraries], exact_muladd)
end

"""An entry that prints the error it ends in, as `julia script.jl` does one no code catches, and throws it on (`Config(show_errors = true)`)."""
@quarantine pin"julia/base/operators.jl:1089 ComposedFunction" "a function made of another, the entry's, which it calls where an error the entry does not catch is shown" Core.Function struct ShowErrors{F} <: Function end
@quarantine pin"julia/base/client.jl:116 display_error" "Julia's session prints an uncaught error, and its message, to standard error; a module's entry prints its own and throws it on to the host" Base.showerror function (entry::ShowErrors{F})(args::Vararg{Any,N})::Any where {F,N}
    try
        return F.instance(args...)
    catch e
        print(stderr, "ERROR: ")
        showerror(stderr, e)
        println(stderr)
        rethrow()
    end
end
@quarantine pin"julia/src/gf.c:3910 jl_add_entrypoint" "the entry of a function whose uncaught error is shown, exported by its own name" Base.issingletontype function showing_errors(e::Entry)::Entry
    local F = e.sig isa DataType ? e.sig.parameters[1] : Any
    Base.issingletontype(F) || reject!(ProgramError("Config.show_errors: $(e.label) is no function by its name alone"), e.label)
    return Entry(Tuple{ShowErrors{F},e.sig.parameters[2:end]...}, e.name !== nothing ? e.name : F <: Function ? string(nameof(F.instance)) : string(nameof(F)), e.label)
end

# an entry is called by the host, which has no object to give it: a closure's captured values and a callable struct's fields have no
# place in the module, as dart's entry points are static functions
@quarantine pin"julia/src/gf.c:3910 jl_add_entrypoint" "an entry point is a function, not an object: one that holds values is refused by their names" Base.issingletontype function check_entry_holds_nothing(e::Entry, at::String)::Nothing
    local F = Base.unwrap_unionall(e.sig).parameters[1]
    (F isa DataType && !Base.isType(F) && !Base.issingletontype(F) && isconcretetype(F)) || return nothing
    reject!(ProgramError("the entry point $(e.label) holds values of its own ($(join(fieldnames(F), ", "))), and the page that calls it has none to give: " *
                         "make them const, or pass them as arguments"), at)
end

# the world this package was loaded in, in which its image's code was checked and is valid: the compiler runs there, as Julia's own does in the
# world it was built in (jl_typeinf_world) and Revise in its own. Code a package loaded later makes stale is stale in the newer worlds alone, so
# none is compiled again. What a program's modules hold is asked for in the program's world (nir.jl NirBindings) or the newest (_jt_julia)
@quarantine pin"julia/src/gf.c:957 jl_set_typeinf_func" "the world Julia's compiler runs in, kept as it is set up" Base.RefValue const COMPILER_WORLD = Base.RefValue{UInt}(typemax(UInt))
@quarantine pin"julia/src/gf.c:957 jl_set_typeinf_func" "the world Julia's compiler runs in, kept as it is set up" Base.get_world_counter function __init__()::Nothing
    COMPILER_WORLD[] = Base.get_world_counter()
    return nothing
end
# (where Revise is loaded and the package is no installed one, someone is changing it: the newest world has the changes)
@quarantine pin"julia/src/gf.c:957 jl_set_typeinf_func" "the compiler is called in the world it was loaded in" Base.invoke_in_world function in_compiler_world(f::Function, args...)::Pair{Vector{UInt8},Vector{String}}
    local revised = any(id -> id.name == "Revise", keys(Base.loaded_modules)) && !occursin(joinpath("packages", "WasmTarget"), pathof(@__MODULE__)::String)
    revised && return f(args...)
    try
        return Base.invoke_in_world(COMPILER_WORLD[], f, args...)
    catch e
        # (a method or a global of the program's, asked for in this world, where it is not yet: the newest has it, and the compile starts again there)
        e isa Union{MethodError,UndefVarError} && e.world == COMPILER_WORLD[] || rethrow()
    end
    return f(args...)
end

"""
    compile(entries::AbstractVector{Entry}; config::Config = Config()) -> Vector{UInt8}
    compile(entry::Entry; config::Config = Config()) -> Vector{UInt8}
    compile(f, argtypes::Tuple; options...) -> Vector{UInt8}

Compile one or more `Entry` callables (or a single `f` called with `argtypes`, its options those of `Config`
but `host`, `pre_image_hooks` and `unsafe_traps_never_happen`) to a wasm module.
The program is inferred once at `config.world` and judged by Julia's own trim verifier (`check_subset`):
one outside the strict subset rejects with `OutsideSubset`, Julia's text; one Julia accepts that cannot
be built as written (two exports of one name) rejects with `ProgramError`, the user's to fix.
"""
@quarantine pin"precedent(dart: pkg/dart2wasm/lib/compile.dart:216 compile)" "a multi-entry Julia program is a vector of Entry descriptors and a typed Config, inferred in one ClosedWorld and compiled to one wasm module" WasmTarget.Entry function compile(entries::AbstractVector{Entry}; config::Config = Config())::Vector{UInt8}
    for hook in config.pre_image_hooks
        hook()
    end
    local world = isempty(config.pre_image_hooks) ? config.world : max(config.world, Base.get_world_counter())
    local at = isempty(entries) ? "compile(Entry[])" : join([e.label for e in entries], ", ")
    local bytes, stops = in_compiler_world(compile_entries, entries, config, world, at)
    isempty(stops) ||
        @warn "$at has $(length(stops)) kinds of statement WasmTarget cannot compile, which end the program if they are reached:\n$(join(stops, "\n"))"
    return bytes
end
# the module, and the statements a program that may stop, stops at
@quarantine pin"precedent(dart: pkg/dart2wasm/lib/compile.dart:216 compile)" "the compile of checked entries, in the compiler's own world" WasmTarget.Entry function compile_entries(entries::AbstractVector{Entry}, config::Config, world::UInt, at::String)::Pair{Vector{UInt8},Vector{String}}
    local standalone = config.host === :standalone
    foreach(e -> check_entry_holds_nothing(e, at), entries)
    config.show_errors && (entries = Entry[showing_errors(e) for e in entries])
    local closed = check_subset(entries, at, world; standalone = standalone, host_modules = config.host_modules, libraries = config.libraries, trim_patches = config.trim_patches, exception_mode = config.exception_mode, ir_cache = config.ir_cache, trim = config.trim, assert_types = config.assert_types, exact_muladd = config.exact_muladd)
    local bytes = compile_world(closed, at;
                         optimize = config.optimize, opt_level = config.opt_level, strip_names = config.strip_names, unsafe_traps_never_happen = config.unsafe_traps_never_happen)
    return bytes => something(closed.stops, String[])
end
@quarantine pin"precedent(dart: pkg/dart2wasm/lib/compile.dart:216 compile)" "single-Entry shorthand delegating to compile(::AbstractVector{Entry}; config)" WasmTarget.Entry function compile(entry::Entry; config::Config = Config())::Vector{UInt8}
    return compile(Entry[entry]; config = config)
end
@quarantine pin"precedent(dart: pkg/dart2wasm/lib/compile.dart:216 compile)" "a Julia program is a callable, its argument types and the world its methods are read in, where dart's is a Kernel component" Core.Tuple function compile(@nospecialize(f), argtypes::Tuple; optimize::Bool = true, opt_level::Symbol = :Os, world::UInt = Base.get_world_counter(), host_modules::AbstractVector{<:AbstractString} = String[], libraries::AbstractVector = Pair{String,String}[], trim_patches::Bool = true, exception_mode::Symbol = :values, ir_cache::Bool = false, strip_names::Bool = true, trim::Symbol = :safe, assert_types::Bool = false, show_errors::Bool = false, exact_muladd::Bool = false)::Vector{UInt8}
    local cfg = Config(; host = :standalone, optimize = optimize, opt_level = opt_level, host_modules = host_modules, libraries = libraries, world = world, trim_patches = trim_patches, exception_mode = exception_mode, ir_cache = ir_cache, strip_names = strip_names, trim = trim, assert_types = assert_types, show_errors = show_errors, exact_muladd = exact_muladd)
    return compile(Entry[Entry(f, argtypes)]; config = cfg)
end

"""
    write_host_files(dir = pwd()) -> Vector{String}

Write the two JavaScript files that run a compiled program, `julia_host.mjs` and `julia_task.mjs`, in the folder `dir`, and
return their paths.
"""
@quarantine pin"pkg/dart2wasm/lib/io_util.dart:22 CompilerPhaseInputOutputManager" "the JavaScript beside a module, which dart's compile writes (its writeJsRuntime); here one for every module, so a page of several has it once" Base.cp function write_host_files(dir::AbstractString = pwd())::Vector{String}
    mkpath(dir)
    return String[cp(joinpath(pkgdir(@__MODULE__), "src", "js", file), joinpath(dir, file); force = true) for file in ("julia_host.mjs", "julia_task.mjs")]
end

# the stages after the subset check take the ClosedWorld check_subset alone makes: dart's compile
# (dart2wasm/lib/compile.dart:216) runs them, standalone where the closed world was built standalone (its
# `standalone`, the one source of the option), and the main module's bytes are the result:
# a module that imports the JS runtime needs that runtime file beside it (compile's RuntimeFinalizer),
# which this entry, returning bytes alone, does not hand its caller. The phases are the user-facing default,
# dartdev's `dart compile wasm` (pkg/dartdev/lib/src/commands/compile.dart:874-875): cfe, tfa,
# codegen and opt; `optimize = false` leaves opt out, as dartdev's optimization level 0 does
# (:1002-1010), the library's default phases (compiler_options.dart:64)
"""
    compile_world(world, at; optimize, opt_level, strip_names)

The module of a program [`check_subset`](@ref) has accepted. [`compile`](@ref) does both steps.
"""
@quarantine pin"pkg/dart2wasm/lib/compile.dart:216 compile" "the compile's stages take the ClosedWorld Julia's verifier accepted, a typestate dart's driver has no need of; dart's compile (pkg/dart2wasm/lib/compile.dart:216 compile) reads translatorOptions.standalone once, for the target's mode (its patch libraries) and the translator alike, where Julia differs: the closed world is built before these stages, so the option it was built with (ClosedWorld.standalone) sets the translator's" Core.String function compile_world(world::ClosedWorld, at::String; optimize::Bool = true, opt_level::Symbol = :Os, strip_names::Bool = true, unsafe_traps_never_happen::Bool = false)::Vector{UInt8}
    wasm_opt_level_flag(opt_level)
    local options = Dart2Wasm.WasmCompilerOptions(; main_uri = "", output_file = "main.wasm")
    options.translator_options.standalone = world.standalone
    options.translator_options.generate_source_maps = false
    options.strip_wasm = strip_names
    optimize && push!(options.phases, Dart2Wasm.CompilerPhase_opt)
    local result = Dart2Wasm.compile(options, world; opt_level = opt_level, unsafe_traps_never_happen = unsafe_traps_never_happen)
    result isa Union{Dart2Wasm.CodegenResult,Dart2Wasm.OptResult} ||
        reject!(Internal("src/julia/entry.jl: the compile ended at $(typeof(result)), not its code"), at)
    return result.wasm_files[basename(result.main_wasm_file)].bytes
end

"""
    @wasm_overlay def

Define a Wasm-only method overlay in `WasmTarget.EXT_METHOD_TABLE`, leaving the native CPU method
untouched. Wraps `Base.Experimental.@overlay WasmTarget.EXT_METHOD_TABLE def`.
"""
@quarantine pin"julia/base/experimental.jl:363 overlay" "a public macro wrapping Base.Experimental.@overlay over WasmTarget.EXT_METHOD_TABLE so user packages and extensions can register Wasm-only method overlays while keeping native CPU methods and core METHOD_TABLE untouched (D57)" Base.Experimental.var"@overlay" macro wasm_overlay(def)
    return Base.Experimental.var"@overlay"(__source__, __module__, GlobalRef(@__MODULE__, :EXT_METHOD_TABLE), def)
end
"""
    lower_reactant(f, args...; backend = :wasm_simd, kwargs...)

Trace `f(args...)` through `Reactant.Compiler.code_hlo` and lower the optimized StableHLO MLIR module
into pure trimmable Julia (and optional WGSL compute shaders for `backend = :webgpu`).
Requires `Reactant.jl` to be loaded (`using Reactant`), which activates `WasmTargetReactantExt`.
"""
@quarantine pin"precedent(dart: pkg/dart2wasm/lib/compile.dart:216 compile)" "package-extension entry delegating to WasmTargetReactantExt when Reactant.jl is loaded without method overwriting" Base.get_extension function lower_reactant(@nospecialize(f), args...; kwargs...)::NamedTuple
    local ext = Base.get_extension(@__MODULE__, :WasmTargetReactantExt)
    ext === nothing && error("WasmTarget.lower_reactant requires Reactant.jl to be loaded (`using Reactant`) to activate WasmTargetReactantExt.")
    return Base.invokelatest(getfield(ext, :_lower_reactant), f, args...; kwargs...)::NamedTuple
end

"""
    compile_reactant(f, args...; backend = :wasm_simd, config = Config(exception_mode = :none, opt_level = :O3), kwargs...)

Trace `f(args...)` with `Reactant.jl`, lower the optimized StableHLO graph for `backend`
(`:wasm_gc`, `:wasm_simd`, or `:webgpu`), and compile directly to a WasmGC module (or WebGPU bundle).
`bake` lists the positions of arguments to fix at compile time. The module takes one typed array for each
other array in the arguments, in order, and gives the arrays of the result, then any argument `f` changed
in place. An operation the backend does not support is refused here, by its name and source line.
Requires `Reactant.jl` to be loaded (`using Reactant`), which activates `WasmTargetReactantExt`.
"""
@quarantine pin"precedent(dart: pkg/dart2wasm/lib/compile.dart:216 compile)" "package-extension compile entry delegating to WasmTargetReactantExt when Reactant.jl is loaded without method overwriting" Base.get_extension function compile_reactant(@nospecialize(f), args...; kwargs...)::NamedTuple
    local ext = Base.get_extension(@__MODULE__, :WasmTargetReactantExt)
    ext === nothing && error("WasmTarget.compile_reactant requires Reactant.jl to be loaded (`using Reactant`) to activate WasmTargetReactantExt.")
    return Base.invokelatest(getfield(ext, :_compile_reactant), f, args...; kwargs...)::NamedTuple
end

export Entry, Config, @wasm_overlay
public compile, write_host_files, compile_world, check_subset, ClosedWorld, clear_ir_cache!,
       lower_reactant, compile_reactant,
       WasmExternRef, WasmArray, ImmutableWasmArray, WasmV128, to_js_string, from_js_string,
       linear_mem_byte_length, linear_mem_ensure!,
       linear_mem_store_f32!, linear_mem_load_f32,
       linear_mem_store_f64!, linear_mem_load_f64,
       linear_mem_store_i32!, linear_mem_load_i32,
       linear_mem_store_i64!, linear_mem_load_i64,
       linear_mem_store_u16!, linear_mem_load_u16,
       linear_mem_store_u8!, linear_mem_load_u8,
       linear_mem_fill_u8!,
       linear_mem_copy_f32!, linear_mem_copy_i32!, linear_mem_copy_u8!,
       wasm_f32x4, wasm_f32x4_splat, wasm_f32x4_extract, wasm_f32x4_replace,
       wasm_f32x4_add, wasm_f32x4_sub, wasm_f32x4_mul, wasm_f32x4_div,
       wasm_f32x4_min, wasm_f32x4_max, wasm_f32x4_abs, wasm_f32x4_neg,
       wasm_f32x4_sqrt, wasm_f32x4_ceil, wasm_f32x4_floor,
       wasm_f32x4_eq, wasm_f32x4_ne, wasm_f32x4_lt, wasm_f32x4_gt, wasm_f32x4_le, wasm_f32x4_ge,
       wasm_f32x4_sum,
       wasm_f64x2, wasm_f64x2_splat, wasm_f64x2_extract, wasm_f64x2_replace,
       wasm_f64x2_add, wasm_f64x2_sub, wasm_f64x2_mul, wasm_f64x2_div,
       wasm_f64x2_min, wasm_f64x2_max, wasm_f64x2_abs, wasm_f64x2_neg, wasm_f64x2_sqrt,
       wasm_f64x2_sum,
       wasm_v128_and, wasm_v128_or, wasm_v128_xor, wasm_v128_not, wasm_v128_bitselect,
       EXT_METHOD_TABLE, RejectionError, Rejection, OutsideSubset, ProgramError,
       InvalidModule, Internal, Unported, Unquarantined
