module WasmTargetReactantExt

using WasmTarget
using Reactant

const IR = Reactant.MLIR.IR
const API = Reactant.MLIR.API

# Pure-Julia RFC 4648 Base64 encoder (zero extra stdlib dependencies in the extension).
const _B64_CHARS = Vector{UInt8}("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/")
function _b64encode(bytes::Vector{UInt8})::String
    n = length(bytes)
    n == 0 && return ""
    out = Vector{UInt8}(undef, 4 * cld(n, 3))
    i = 1; j = 1
    @inbounds while i <= n
        b0 = UInt32(bytes[i])
        b1 = (i + 1 <= n) ? UInt32(bytes[i + 1]) : UInt32(0)
        b2 = (i + 2 <= n) ? UInt32(bytes[i + 2]) : UInt32(0)
        triple = (b0 << 16) | (b1 << 8) | b2
        out[j]     = _B64_CHARS[((triple >> 18) & 0x3f) + 1]
        out[j + 1] = _B64_CHARS[((triple >> 12) & 0x3f) + 1]
        out[j + 2] = (i + 1 <= n) ? _B64_CHARS[((triple >> 6) & 0x3f) + 1] : UInt8('=')
        out[j + 3] = (i + 2 <= n) ? _B64_CHARS[(triple & 0x3f) + 1] : UInt8('=')
        i += 3; j += 4
    end
    return String(out)
end

include("reactant/ir.jl")
include("reactant/codegen_wasm.jl")
include("reactant/codegen_webgpu.jl")

# Patch Base64 reference in codegen_webgpu to use our zero-dep _b64encode
const Base64 = (; base64encode = _b64encode)

"""
    ReactantLowered

Result of `WasmTarget.lower_reactant(f, args...; backend = :wasm_simd, ...)`.
Holds the extracted StableHLO `HloModule`, the generated trimmable Julia module and entry
callable, input/output buffer layouts, JS glue, and (for `backend = :webgpu`) WGSL kernels.
"""
struct ReactantLowered
    backend::Symbol
    hlo::HloModule
    mod::Module
    entry::Function
    run_native::Union{Nothing,Function}
    julia_source::String
    input_layout::Vector{BufferLayout}
    output_layout::Vector{BufferLayout}
    total_linear_bytes::Int
    js_glue::String
    wgsl_kernels::Vector{WGSLKernel}
    webgpu_buffers::Vector{WebGPUBufferSpec}
end

"""
    ReactantArtifact

Result of `WasmTarget.compile_reactant(f, args...; backend = :wasm_simd, ...)`.
Contains the compiled WebAssembly binary (`wasm_bytes`), the lowered IR and layouts,
ready-to-use ES Module JavaScript glue (`js_glue`), and WGSL shaders (when `backend = :webgpu`).
"""
struct ReactantArtifact
    backend::Symbol
    wasm_bytes::Vector{UInt8}
    lowered::ReactantLowered
    input_layout::Vector{BufferLayout}
    output_layout::Vector{BufferLayout}
    js_glue::String
    wgsl_kernels::Vector{WGSLKernel}
end

# ---- Argument Normalization & Leaf Flattening ---------------------------------------------------

function _is_reactant_leaf(x)::Bool
    return x isa Reactant.AbstractConcreteArray || x isa Reactant.AbstractConcreteNumber
end

function _to_rarg(x)
    _is_reactant_leaf(x) && return x
    if x isa AbstractArray
        return Reactant.to_rarray(Array(x))
    elseif x isa NamedTuple
        return NamedTuple{keys(x)}(map(_to_rarg, values(x)))
    elseif x isa Tuple
        return map(_to_rarg, x)
    elseif x isa Reactant.RNumber || x isa Reactant.RArray
        return x
    else
        return Reactant.to_rarray(x; track_numbers = AbstractFloat)
    end
end

function _collect_leaves!(out::Vector{Vector}, x)
    if x isa Reactant.AbstractConcreteArray
        push!(out, vec(Array(x)))
    elseif x isa Reactant.AbstractConcreteNumber
        push!(out, [Reactant.to_number(x)])
    elseif x isa AbstractArray
        push!(out, vec(Array(x)))
    elseif x isa NamedTuple
        for v in values(x)
            _collect_leaves!(out, v)
        end
    elseif x isa Tuple
        for v in x
            _collect_leaves!(out, v)
        end
    end
    return out
end

function _extract_baked_arg_map(args::Tuple, rargs::Tuple, bake, hlo::HloModule)::Dict{Int,Vector}
    baked = Dict{Int,Vector}()
    isempty(bake) && return baked
    bake_set = Set(Int.(collect(bake)))
    mlir_idx = 1
    for (arg_i, ra) in enumerate(rargs)
        leaves = Vector[]
        _collect_leaves!(leaves, ra)
        for leaf in leaves
            if arg_i in bake_set
                mlir_idx <= length(hlo.main.args) ||
                    error("WasmTargetReactantExt: baked leaf index $mlir_idx exceeds MLIR @main arg count $(length(hlo.main.args))")
                spec = hlo.main.args[mlir_idx].spec
                length(leaf) == spec.len ||
                    error("WasmTargetReactantExt: baked arg $arg_i leaf length $(length(leaf)) does not match MLIR arg $mlir_idx length $(spec.len)")
                baked[mlir_idx] = Vector{spec.eltype}(leaf)
            end
            mlir_idx += 1
        end
    end
    return baked
end

# ---- Public Entrypoints: WasmTarget.lower_reactant & WasmTarget.compile_reactant ----------------

function _lower_reactant(
    @nospecialize(f),
    args...;
    backend::Symbol = :wasm_simd,
    optimize::Bool = true,
    legalize_chlo::Bool = true,
    bake = (),
    convert_args::Bool = true,
)::NamedTuple
    (backend === :wasm_gc || backend === :wasm_simd || backend === :webgpu) ||
        throw(ArgumentError("WasmTarget.lower_reactant: `backend` must be :wasm_gc, :wasm_simd, or :webgpu, got :$backend"))

    rargs = convert_args ? map(_to_rarg, args) : args

    hlo = let ctx = Reactant.ReactantContext()
        try
            mod = Reactant.Compiler.code_hlo(
                ctx, f, rargs;
                legalize_chlo_to_stablehlo = legalize_chlo,
                optimize = optimize,
            )
            try
                extract_hlo_module(mod)
            finally
                IR.dispose(mod)
            end
        finally
            IR.dispose(ctx)
        end
    end

    baked_map = _extract_baked_arg_map(args, rargs, bake, hlo)

    if backend === :webgpu
        g = generate_webgpu_module(hlo; baked_arg_values = baked_map)
        return (;
            backend = :webgpu,
            hlo = hlo,
            mod = g.mod,
            entry = g.entry,
            callable = nothing,
            run_native = nothing,
            julia_source = g.julia_source,
            input_layout = g.input_layout,
            output_layout = g.output_layout,
            total_linear_bytes = 0,
            js_glue = g.js_glue,
            wgsl_kernels = g.kernels,
            webgpu_buffers = g.buffers,
        )
    else
        g = generate_wasm_module(hlo; backend = backend, baked_arg_values = baked_map)
        return (;
            backend = backend,
            hlo = hlo,
            mod = g.mod,
            entry = g.entry,
            callable = g.callable,
            run_native = g.run_native,
            julia_source = g.julia_source,
            input_layout = g.input_layout,
            output_layout = g.output_layout,
            total_linear_bytes = g.total_linear_bytes,
            js_glue = g.js_glue,
            wgsl_kernels = WGSLKernel[],
            webgpu_buffers = WebGPUBufferSpec[],
        )
    end
end

function _compile_reactant(
    @nospecialize(f),
    args...;
    backend::Symbol = :wasm_simd,
    optimize::Bool = true,
    legalize_chlo::Bool = true,
    bake = (),
    convert_args::Bool = true,
    config::Union{Nothing,WasmTarget.Config} = nothing,
    name::String = "run",
)::NamedTuple
    lowered = _lower_reactant(
        f, args...;
        backend = backend,
        optimize = optimize,
        legalize_chlo = legalize_chlo,
        bake = bake,
        convert_args = convert_args,
    )

    cfg = if config !== nothing
        config
    elseif backend === :webgpu
        WasmTarget.Config(;
            host = :standalone,
            optimize = true,
            opt_level = :O3,
            exception_mode = :none,
            host_modules = ["webgpu"],
            world = Base.get_world_counter(),
        )
    else
        WasmTarget.Config(;
            host = :standalone,
            optimize = true,
            opt_level = :O3,
            exception_mode = :none,
            world = Base.get_world_counter(),
        )
    end

    # Ensure config world sees the freshly generated module
    if config !== nothing && cfg.world < Base.get_world_counter()
        cfg = WasmTarget.Config(;
            host = cfg.host,
            optimize = cfg.optimize,
            opt_level = cfg.opt_level,
            host_modules = backend === :webgpu && !("webgpu" in cfg.host_modules) ? vcat(cfg.host_modules, ["webgpu"]) : cfg.host_modules,
            world = Base.get_world_counter(),
            trim_patches = cfg.trim_patches,
            pre_image_hooks = cfg.pre_image_hooks,
            exception_mode = cfg.exception_mode,
            ir_cache = cfg.ir_cache,
            strip_names = cfg.strip_names,
            unsafe_traps_never_happen = cfg.unsafe_traps_never_happen,
        )
    end

    bytes = WasmTarget.compile(WasmTarget.Entry(lowered.entry, (); name = name); config = cfg)
    return (;
        backend = backend,
        wasm_bytes = bytes,
        lowered = lowered,
        input_layout = lowered.input_layout,
        output_layout = lowered.output_layout,
        js_glue = lowered.js_glue,
        wgsl_kernels = lowered.wgsl_kernels,
    )
end

end # module WasmTargetReactantExt
