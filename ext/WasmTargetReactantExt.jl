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

const _Primitive = Union{Bool,Base.BitInteger,Base.IEEEFloat,Complex{Float32},Complex{Float64}}

function _to_rarg(x)
    _is_reactant_leaf(x) && return x
    if x isa AbstractArray{<:_Primitive}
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

# The arrays and numbers of `x` that become arguments of `@main`, in the order Reactant numbers them: a
# value's fields in order, one that occurs twice counted once.
function _collect_leaves!(out::Vector{Vector}, seen::Base.IdSet{Any}, @nospecialize(x))
    if x isa Reactant.AbstractConcreteArray || x isa Reactant.AbstractConcreteNumber
        x in seen && return out
        push!(seen, x)
        push!(out, x isa Reactant.AbstractConcreteArray ? vec(Array(x)) : [Reactant.to_number(x)])
    elseif x isa Union{AbstractString,Symbol,Number,Module,Function,Type,AbstractArray{<:_Primitive}} && fieldcount(typeof(x)) == 0
        return out
    elseif x isa Array
        for v in x
            _collect_leaves!(out, seen, v)
        end
    elseif isstructtype(typeof(x))
        for i in 1:fieldcount(typeof(x))
            isdefined(x, i) && _collect_leaves!(out, seen, getfield(x, i))
        end
    end
    return out
end

function _extract_baked_arg_map(rargs::Tuple, bake, hlo::HloModule)::Dict{Int,Vector}
    baked = Dict{Int,Vector}()
    isempty(bake) && return baked
    bake_set = Set(Int.(collect(bake)))
    issubset(bake_set, 1:length(rargs)) ||
        throw(ArgumentError("WasmTarget.lower_reactant: `bake` names the arguments $(sort!(collect(bake_set))), the function takes $(length(rargs))"))
    mlir_idx = 0
    seen = Base.IdSet{Any}()
    for (arg_i, ra) in enumerate(rargs), leaf in _collect_leaves!(Vector[], seen, ra)
        mlir_idx += 1
        mlir_idx <= length(hlo.main.args) || break
        spec = hlo.main.args[mlir_idx].spec
        length(leaf) == spec.len && eltype(leaf) === spec.eltype || (mlir_idx = -1; break)
        arg_i in bake_set && (baked[mlir_idx] = leaf)
    end
    mlir_idx == length(hlo.main.args) ||
        error("WasmTargetReactantExt: the arrays in the arguments do not match the arguments of the traced program, so `bake` cannot tell which to fix. " *
              "Pass the arrays in tuples and named tuples, and capture none in the function itself.")
    return baked
end

# Reactant returns a value once however often it occurs in the result, leaves out an argument that is
# returned as it came, and returns the parent of a wrapped array (an adjoint, a view, a lazy reshape).
# Each array and number of the result is made a value of its own, a wrapped array the array it stands for,
# so the outputs are the result's leaves in order, then any other argument the function changed in place.
struct _DistinctResults{F}
    f::F
end
function (w::_DistinctResults)(args...)
    before = IdDict{Any,Any}()
    _each_traced(args) do x
        x isa Union{Reactant.TracedRArray,Reactant.TracedRNumber} && (before[x] = Reactant.TracedUtils.get_mlir_data(x))
        return true
    end
    returned, kept = Base.IdSet{Any}(), Base.IdSet{Any}()
    r = _distinct(w.f(args...), returned, x -> _keep!(kept, before, x))
    # an argument changed in place and returned is one output, not two: the argument gets its old value back
    for (x, data) in before
        x in returned && Reactant.TracedUtils.set_mlir_data!(x, data)
    end
    return r
end

function _distinct(x::Reactant.TracedRArray{T,N}, returned, keep) where {T,N}
    push!(returned, x)
    return Reactant.TracedRArray{T,N}((), Reactant.TracedUtils.get_mlir_data(x), size(x))
end
function _distinct(x::Reactant.TracedRNumber{T}, returned, keep) where {T}
    push!(returned, x)
    return Reactant.TracedRNumber{T}((), Reactant.TracedUtils.get_mlir_data(x))
end
function _distinct(x::AbstractArray{<:Reactant.TracedRNumber}, returned, keep)
    return _distinct(Reactant.TracedUtils.materialize_traced_array(x), returned, keep)
end
# (an array of numbers, as `[sum(a), prod(a)]` makes, is one array of the result)
_distinct(x::Array{<:Reactant.TracedRNumber}, returned, keep) = _distinct(Reactant.TracedUtils.materialize_traced_array(x), returned, keep)
_distinct(x::Union{Tuple,NamedTuple,Array}, returned, keep) = map(v -> _distinct(v, returned, keep), x)
# any other value is returned as it is, for its type may not be made again with new arrays
_distinct(x, returned, keep) = (_each_traced(keep, x); x)

# An array inside a struct of the result, which Reactant returns in its place only where it is one of its own: new, and there once
function _keep!(kept::Base.IdSet{Any}, before::IdDict{Any,Any}, x)::Bool
    why = x isa Union{Reactant.TracedRArray,Reactant.TracedRNumber} ? (haskey(before, x) ? "is an argument" : x in kept ? "occurs twice" : nothing) :
        "is a view of another array, a `$(nameof(typeof(x)))`"
    why === nothing || throw(ArgumentError("WasmTarget.lower_reactant: the function returns a struct with an array that $why. Return such an array in a tuple or a named tuple, or a `copy` of it."))
    push!(kept, x)
    return false
end

# `f` of each traced array and number in `x`, whatever holds it, and of each array made of another, whose own is looked at where `f` answers true
_each_traced(f, x) = _each_traced(f, x, Base.IdSet{Any}())
function _each_traced(f, x, seen::Base.IdSet{Any})::Nothing
    if x isa Union{Reactant.TracedRArray,Reactant.TracedRNumber}
        f(x)
    elseif x isa AbstractArray{<:Reactant.TracedRNumber} && !(x isa Array) && !f(x)
        return nothing
    elseif x isa Union{Tuple,NamedTuple,Array}
        eltype(x) <: Union{_Primitive,AbstractString,Symbol} || foreach(v -> _each_traced(f, v, seen), x)
    elseif !(x isa Union{AbstractString,Symbol,Number,Module,Type}) && isstructtype(typeof(x)) && !(x in seen)
        ismutable(x) && push!(seen, x)
        for i in 1:fieldcount(typeof(x))
            isdefined(x, i) && _each_traced(f, getfield(x, i), seen)
        end
    end
    return nothing
end

# ---- Tracing ----------------------------------------------------------------------------------------

function _trace_hlo(@nospecialize(f), rargs::Tuple, backend::Symbol; optimize::Bool, legalize_chlo::Bool)::HloModule
    hlo = _trace_hlo_for(f, rargs, backend; optimize, legalize_chlo_to_stablehlo = legalize_chlo)
    # On a CPU Reactant lowers a factorization to a call into LAPACK. For a device without LAPACK it names
    # the factorization itself (XLA's TPU client is one), which is what a WebAssembly module needs.
    if any(_calls_lapack, (hlo.main, values(hlo.helpers)...))
        return _trace_hlo_for(f, rargs, backend; optimize, legalize_chlo_to_stablehlo = legalize_chlo, backend = "tpu")
    end
    return hlo
end

_calls_lapack(f::HloFunc)::Bool = any(_calls_lapack, f.ops)
_calls_lapack(r::HloRegion)::Bool = any(_calls_lapack, r.ops)
_calls_lapack(op::HloOp)::Bool = get(op.attrs, :call_target_name, "") == "enzymexla_compile_cpu" || any(_calls_lapack, op.regions)

function _trace_hlo_for(@nospecialize(f), rargs::Tuple, target::Symbol; options...)::HloModule
    ctx = Reactant.ReactantContext()
    try
        mod = Reactant.Compiler.code_hlo(ctx, _DistinctResults(f), rargs; options...)
        try
            return extract_hlo_module(mod, target)
        finally
            IR.dispose(mod)
        end
    finally
        IR.dispose(ctx)
    end
end

# The refusal `e` with the lines of Julia code its operation comes from. Reactant records a stack trace
# with each operation only in its debug mode, and its passes drop them, so after a refusal the program is
# traced again in that mode, and the operations of that name it has made by then tell their frames.
function _with_source(e::UnsupportedReactantOp, @nospecialize(f), rargs::Tuple)::UnsupportedReactantOp
    frames = try
        Reactant.Ops.with_debug(() -> _frames_of(e, f, rargs))
    catch err
        @debug "no source found for the refusal" exception = (err, catch_backtrace())
        String[]    # the refusal is the answer, with or without its source
    end
    return UnsupportedReactantOp(e.op, e.backend, e.reason, e.loc, join(["  " * fr for fr in frames], "\n"))
end

# The names an operation has before the optimizer, where they differ
const _UNOPTIMIZED_NAMES = Dict{String,Vector{String}}(
    "mhlo.topk" => ["chlo.top_k"], "stablehlo.custom_call @SVD" => ["enzymexla.linalg.svd"],
    "stablehlo.custom_call @enzymexla_compile_cpu" => ["enzymexla."],
)

function _frames_of(e::UnsupportedReactantOp, @nospecialize(f), rargs::Tuple)::Vector{String}
    names = get(_UNOPTIMIZED_NAMES, e.op, [e.op])
    found = Tuple{Bool,Vector{String}}[]    # whether a type of the operation is itself refused, its frames
    ctx = Reactant.ReactantContext()
    try
        IR.dispose(Reactant.Compiler.code_hlo(ctx, _Watched(f, op -> _record_frames!(found, op, names, e.backend)), rargs; optimize = false))
    finally
        IR.dispose(ctx)
    end
    filter!(t -> !isempty(t[2]), found)
    any(first, found) && filter!(first, found)
    return isempty(found) ? String[] : found[1][2]
end

# `f`, then `visit` on each operation it made: those of the block being filled, and the functions'
struct _Watched{F,V}
    f::F
    visit::V
end
function (w::_Watched)(args...)
    r = w.f(args...)
    _visit_ops(w.visit)
    return r
end
function _visit_ops(visit)
    foreach(visit, IR.current_block())
    foreach(visit, IR.body(IR.current_module()))
    return nothing
end

function _record_frames!(found::Vector{Tuple{Bool,Vector{String}}}, op, names::Vector{String}, backend::Symbol)
    nm = IR.name(op)
    if nm == "stablehlo.custom_call"
        nm *= " @" * _read_string_ref(API.mlirStringAttrGetValue(IR.getattr(op, "call_target_name")))
    end
    if any(n -> nm == n || (endswith(n, ".") && startswith(nm, n)), names)
        push!(found, (_has_refused_type(op, backend), _julia_frames(string(IR.location(op)))))
    end
    for r in 1:IR.nregions(op), blk in IR.region(op, r), inner in blk
        _record_frames!(found, inner, names, backend)
    end
    return nothing
end

function _has_refused_type(op, backend::Symbol)::Bool
    return any(1:IR.nresults(op)) do k
        T = try
            _mlir_type_to_spec(IR.type(IR.result(op, k))).eltype
        catch err
            err isa UnsupportedElementType || rethrow()
            return true
        end
        return backend === :webgpu && _wgsl_unsupported(T) !== nothing
    end
end

# The packages whose frames lie between a user's code and an operation
const _INNER_PACKAGES = r"/(?:Reactant|ReactantCore|Enzyme|EnzymeCore|WasmTarget|GPUArraysCore|LLVM)(?:\.jl)?/(?:[A-Za-z0-9]{5}/)?(?:src|ext)/|/ext/WasmTargetReactantExt\.jl"

# `function at file:line` for each frame of an MLIR location that is the user's or a package's, from the
# innermost out, up to the bridge's own call.
function _julia_frames(loc::String)::Vector{String}
    frames = String[]
    for m in eachmatch(r"\"([^\"]*)\"\(\"([^\"]+)\":(\d+):\d+\)", loc)
        fn, file, line = String(m.captures[1]), String(m.captures[2]), String(m.captures[3])
        occursin(r"^#?(?:compile|lower)_reactant", fn) && break
        (startswith(file, "./") || occursin(_INNER_PACKAGES, file)) && continue
        fr = "$fn at $file:$line"
        fr in frames || push!(frames, fr)
        length(frames) == 6 && break
    end
    return frames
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
    name::String = "run",
)::NamedTuple
    (backend === :wasm_gc || backend === :wasm_simd || backend === :webgpu) ||
        throw(ArgumentError("WasmTarget.lower_reactant: `backend` must be :wasm_gc, :wasm_simd, or :webgpu, got :$backend"))

    rargs = convert_args ? map(_to_rarg, args) : args
    hlo, g = try
        hlo = _trace_hlo(f, rargs, backend; optimize, legalize_chlo)
        baked_map = _extract_baked_arg_map(rargs, bake, hlo)
        g = backend === :webgpu ? generate_webgpu_module(hlo; name, baked_arg_values = baked_map) :
            generate_wasm_module(hlo; name, backend = backend, baked_arg_values = baked_map)
        hlo, g
    catch e
        e isa UnsupportedReactantOp || rethrow()
        throw(_with_source(e, f, rargs))
    end

    if backend === :webgpu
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
        name = name,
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
            trim = cfg.trim,
            assert_types = cfg.assert_types,
            show_errors = cfg.show_errors,
            exact_muladd = cfg.exact_muladd,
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
