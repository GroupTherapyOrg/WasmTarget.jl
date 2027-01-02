# A module's bytes are made only by the serializer or by wasm-opt (dev/CHARTER.md C7, MAP K7.3): nothing
# repairs, truncates or bypasses emitted bytes. dart's codegen phase writes `serializer.data` after
# `module.serialize(serializer)` (pkg/dart2wasm/lib/compile.dart:627-630), and its opt phase replaces the
# file with wasm-opt's output, which validates its input and its output (io_util.dart's runWasmOpt). The
# results that hold a module's bytes, CodegenResult and OptResult (src/compile.jl), hold a ModuleBytes, and a
# ModuleBytes has these two constructors alone.

"""
    ModuleBytes(module_)
    ModuleBytes(input, flags, at)
    ModuleBytes(input, functions, exports, features, strip_names, archives, at)

A wasm module's bytes, made in one of three ways alone: the serializer's encoding of a built module
(`module_`, an `IR.Module`, each of its Instructions its builder's verified emission, K7.1), wasm-opt's
rewrite of another ModuleBytes with `flags` (`run_wasm_opt`, which rejects, located at `at`, a module
wasm-opt refuses), or the link of one with the C functions it imports (`run_wasm_link`). `bytes` is the encoding.

precedent(rust: a newtype with a private constructor, the value made by its module's functions alone;
dart: the `Uint8List` `Serializer.data` returns after `Module.serialize`). Julia differs: it has no private
constructor, so the struct's three inner constructors are its only methods, checked when the package loads
(`construction_check(Val(:ModuleBytes))`), and a `Vector`'s elements stay writable, a limit of the language.
"""
@quarantine pin"pkg/dart2wasm/lib/compile.dart:572 _runCodegenPhase" "a module's bytes come from the serializer alone, as dart's codegen phase writes serializer.data after module.serialize (pkg/dart2wasm/lib/compile.dart:572 _runCodegenPhase), or from wasm-opt's rewrite of them; Julia differs: a Vector{UInt8} is made anywhere, so the bytes are a newtype whose two inner constructors are the serializer's and wasm-opt's" Core.DataType struct ModuleBytes
    bytes::Vector{UInt8}
    # the serializer's: dart's `module.serialize(serializer)` then `serializer.data` (compile.dart:627-630)
    function ModuleBytes(module_::AbstractModule; strip_names::Bool = false)
        local serializer = WasmBuilder.Serializer()
        WasmBuilder.serialize(serializer, module_; strip_names = strip_names)
        return new(WasmBuilder.data(serializer))
    end
    # wasm-opt's: its rewrite of a module's bytes, which wasm-opt validates on the way in and out
    ModuleBytes(input::ModuleBytes, flags::Vector{String}, at::String) = new(run_wasm_opt(input.bytes, flags, at))
    # the linker's: the program with the C functions it imports merged in (src/julia/wasm_link.jl), which wasm-merge and
    # wasm-metadce validate on the way in and out
    ModuleBytes(input::ModuleBytes, functions::Vector{String}, exports::Vector{String}, features::Vector{String}, strip_names::Bool, archives::Vector{String}, at::String) =
        new(run_wasm_link(input.bytes, functions, exports, features, strip_names, archives, at))
end

"""
    module_bytes_faults(T, file, holders) -> Vector{String}

The faults of the bytes' newtype `T` (`ModuleBytes`): `T` has exactly its three constructor methods, all
defined in `file`, the serializer's taking an `AbstractModule`, wasm-opt's taking a `T`, the flags and
the location, and the linker's a `T`, its C functions, exports and features and the archives it was given; and each of `holders`, a type and its field, holds `LinkedHashMap{String,T}`.
"""
@quarantine pin"pkg/dart2wasm/lib/compile.dart:711 _runOptPhase" "the bytes the codegen and opt phases hold are made by the serializer or by wasm-opt alone (pkg/dart2wasm/lib/compile.dart:711 _runOptPhase replaces each module with wasm-opt's output); Julia differs: it has no private constructor, so the load reads the newtype's method table and its holders' field types" Base.methods function module_bytes_faults(T::DataType, file::String, holders::Vector{Tuple{DataType,Symbol}})::Vector{String}
    local out = String[]
    local want = Set{Any}([Tuple{Type{T},AbstractModule}, Tuple{Type{T},T,Vector{String},String},
                          Tuple{Type{T},T,Vector{String},Vector{String},Vector{String},Bool,Vector{String},String}])
    local ms = collect(methods(T))
    length(ms) == 3 || push!(out, "$(nameof(T)) has $(length(ms)) constructor methods, where its three are the serializer's, wasm-opt's and the linker's")
    for m in ms
        normpath(string(m.file)) == normpath(file) || push!(out, "$(nameof(T)) has a constructor at $(m.file):$(m.line), outside $(basename(file))")
        m.sig in want || push!(out, "$(nameof(T)) has the constructor $(m.sig), none of the serializer's, wasm-opt's and the linker's")
    end
    for (H, f) in holders
        local ft = fieldtype(H, f)
        ft === LinkedHashMap{String,T} || push!(out, "$(nameof(H)).$f holds $ft, not LinkedHashMap{String,$(nameof(T))}")
    end
    return out
end

"""
    check_module_bytes(mod) -> Int

The check that a module's bytes come from the serializer or wasm-opt alone (C7, K7.3):
`module_bytes_faults` over `ModuleBytes` and the codegen and opt results' `wasm_files`. Throws a
`ConstructionViolation` listing the faults.

precedent(rust: a newtype with a private constructor). Julia differs: the load reads the method table.
"""
@quarantine pin"pkg/dart2wasm/lib/compile.dart:572 _runCodegenPhase" "the codegen phase's bytes are the serializer's (pkg/dart2wasm/lib/compile.dart:572 _runCodegenPhase), checked when the package loads; Julia differs: the newtype's constructors and its holders are read by reflection" Base.joinpath function check_module_bytes(mod::Module)::Int
    local D = mod.Dart2Wasm
    local out = module_bytes_faults(mod.ModuleBytes, joinpath(@__DIR__, "module_bytes.jl"),
                                    Tuple{DataType,Symbol}[(D.CodegenResult, :wasm_files), (D.OptResult, :wasm_files)])
    isempty(out) || throw(ConstructionViolation("ModuleBytes", join(out, "; ")))
    return 0
end

# checked when every definition exists (src/WasmTarget.jl)
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the module bytes' assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics (pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints); Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads" Base.Val construction_check(::Val{:ModuleBytes})::Int =
    check_module_bytes(@__MODULE__)
