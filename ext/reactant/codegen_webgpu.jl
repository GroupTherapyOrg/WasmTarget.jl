# StableHLO -> WGSL Compute Shader compiler + WasmGC WebGPU orchestrator (`host_modules = ["webgpu"]`)
# + self-contained Browser JS WebGPU host runtime.

struct WGSLKernel
    id::Int32
    name::String
    wgsl::String
    bindings::Vector{Int32}   # Ordered GPU buffer IDs bound at @group(0) @binding(0..k-1)
    wg_x::Int32
    wg_y::Int32
    wg_z::Int32
end

struct WebGPUBufferSpec
    id::Int32
    eltype::DataType
    mlir_shape::Vector{Int}
    julia_shape::Vector{Int}
    len::Int
    byte_length::Int
    role::Symbol              # :input, :output, :const, :temp
    const_bytes::Union{Nothing,Vector{UInt8}}
end

function _wgsl_type(T::DataType)::String
    (T === Float32 || T === Float64) && return "f32"
    (T === Int32 || T === Int64 || T === Int16 || T === Int8) && return "i32"
    (T === UInt32 || T === UInt64 || T === UInt16 || T === UInt8 || T === Bool) && return "u32"
    error("WasmTargetReactantExt (WebGPU): unsupported WGSL element type $T")
end

function _wgsl_lit(v, T::DataType)::String
    wt = _wgsl_type(T)
    if wt == "f32"
        fv = Float32(v)
        isnan(fv) && return "0.0"
        isinf(fv) && return fv > 0 ? "3.4028235e38" : "-3.4028235e38"
        s = string(fv)
        occursin('.', s) || occursin('e', s) || occursin('E', s) || (s *= ".0")
        return "f32($s)"
    elseif wt == "i32"
        return "i32($(Int32(clamp(Int64(v), typemin(Int32), typemax(Int32)))))"
    else
        return T === Bool ? (v ? "1u" : "0u") : "u32($(UInt32(v)))"
    end
end

function _to_wgsl_bytes(data::AbstractVector, T::DataType)::Vector{UInt8}
    wt = _wgsl_type(T)
    if wt == "f32"
        v = Float32[Float32(x) for x in data]
        return copy(reinterpret(UInt8, v))
    elseif wt == "i32"
        v = Int32[Int32(clamp(Int64(x), typemin(Int32), typemax(Int32))) for x in data]
        return copy(reinterpret(UInt8, v))
    else
        v = UInt32[T === Bool ? (x ? UInt32(1) : UInt32(0)) : UInt32(x) for x in data]
        return copy(reinterpret(UInt8, v))
    end
end

function _wgsl_unary(opname::String, x::String, inT::DataType, outT::DataType)::String
    opname == "stablehlo.negate"                && return "(-$x)"
    opname == "stablehlo.abs"                   && return "abs($x)"
    opname == "stablehlo.exponential"           && return "exp($x)"
    opname == "stablehlo.exponential_minus_one" && return "(exp($x) - 1.0)"
    opname == "stablehlo.log"                   && return "log($x)"
    opname == "stablehlo.log_plus_one"          && return "log(1.0 + $x)"
    opname == "stablehlo.sqrt"                  && return "sqrt($x)"
    opname == "stablehlo.rsqrt"                 && return "inverseSqrt($x)"
    opname == "stablehlo.cbrt"                  && return "(sign($x) * pow(abs($x), 0.33333334))"
    opname == "stablehlo.tanh"                  && return "tanh($x)"
    opname == "stablehlo.logistic"              && return "(1.0 / (1.0 + exp(-$x)))"
    opname == "stablehlo.sine"                  && return "sin($x)"
    opname == "stablehlo.cosine"                && return "cos($x)"
    opname == "stablehlo.tan"                   && return "tan($x)"
    opname == "stablehlo.floor"                 && return "floor($x)"
    opname == "stablehlo.ceil"                  && return "ceil($x)"
    opname == "stablehlo.round_nearest_even"    && return "round($x)"
    opname == "stablehlo.round_nearest_afz"     && return "round($x)"
    opname == "stablehlo.sign"                  && return "sign($x)"
    opname == "stablehlo.not"                   && return inT === Bool ? "select(0u, 1u, $x == 0u)" : "(~$x)"
    opname == "stablehlo.copy"                  && return x
    opname == "stablehlo.optimization_barrier"  && return x
    if opname == "stablehlo.convert"
        wt = _wgsl_type(outT)
        if outT === Bool
            return "select(0u, 1u, $x != $(_wgsl_lit(0, inT)))"
        end
        return "$wt($x)"
    end
    if opname == "stablehlo.bitcast_convert"
        wt = _wgsl_type(outT)
        return "bitcast<$wt>($x)"
    end
    error("WasmTargetReactantExt (WebGPU): unsupported unary op `$opname`")
end

function _wgsl_binary(opname::String, a::String, b::String, T::DataType)::String
    opname == "stablehlo.add"        && return "($a + $b)"
    opname == "stablehlo.subtract"   && return "($a - $b)"
    opname == "stablehlo.multiply"   && return "($a * $b)"
    opname == "stablehlo.divide"     && return "($a / $b)"
    opname == "stablehlo.remainder"  && return "($a % $b)"
    opname == "stablehlo.power"      && return "pow($a, $b)"
    opname == "stablehlo.maximum"    && return "max($a, $b)"
    opname == "stablehlo.minimum"    && return "min($a, $b)"
    opname == "stablehlo.atan2"      && return "atan2($a, $b)"
    opname == "stablehlo.and"        && return "($a & $b)"
    opname == "stablehlo.or"         && return "($a | $b)"
    opname == "stablehlo.xor"        && return "($a ^ $b)"
    opname == "stablehlo.shift_left"             && return "($a << u32($b))"
    opname == "stablehlo.shift_right_logical"    && return "($a >> u32($b))"
    opname == "stablehlo.shift_right_arithmetic" && return "($a >> u32($b))"
    error("WasmTargetReactantExt (WebGPU): unsupported binary op `$opname`")
end

function _wgsl_compare(dir::Symbol, a::String, b::String)::String
    op = dir === :EQ ? "==" : dir === :NE ? "!=" : dir === :LT ? "<" : dir === :LE ? "<=" : dir === :GT ? ">" : ">="
    return "select(0u, 1u, ($a $op $b))"
end

function _wgsl_reducer_step(reg::HloRegion, acc::String, elem::String)::String
    # Single-output reducer body (sum, max, min, prod, and, or)
    lmap = Dict{Int,String}(reg.args[1].id => acc, reg.args[2].id => elem)
    for op in reg.ops
        h = op::HloOp
        nm = h.name
        if nm == "stablehlo.constant"
            lmap[h.results[1].id] = _wgsl_lit(h.attrs[:value].data[1], h.results[1].spec.eltype)
        elseif length(h.operands) == 1
            lmap[h.results[1].id] = _wgsl_unary(nm, lmap[h.operands[1]], h.results[1].spec.eltype, h.results[1].spec.eltype)
        elseif nm == "stablehlo.compare"
            lmap[h.results[1].id] = _wgsl_compare(h.attrs[:comparison_direction]::Symbol, lmap[h.operands[1]], lmap[h.operands[2]])
        elseif nm == "stablehlo.select"
            lmap[h.results[1].id] = "select($(lmap[h.operands[3]]), $(lmap[h.operands[2]]), $(lmap[h.operands[1]]) != 0u)"
        elseif length(h.operands) == 2
            lmap[h.results[1].id] = _wgsl_binary(nm, lmap[h.operands[1]], lmap[h.operands[2]], h.results[1].spec.eltype)
        else
            error("WasmTargetReactantExt (WebGPU): unsupported op `$nm` inside reducer")
        end
    end
    return lmap[reg.returns[1]]
end

function generate_webgpu_module(hlo::HloModule; baked_arg_values::Dict{Int,Vector} = Dict{Int,Vector}())
    val_specs = Dict{Int,TensorSpec}()
    for a in hlo.main.args
        val_specs[a.id] = a.spec
    end
    for op in hlo.main.ops
        for r in op.results
            val_specs[r.id] = r.spec
        end
    end

    buffers = WebGPUBufferSpec[]
    val_to_buf = Dict{Int,Int32}()
    kernels = WGSLKernel[]

    function alloc_buf!(spec::TensorSpec, role::Symbol; const_bytes = nothing)::Int32
        id = Int32(length(buffers))
        blen = max(spec.len * 4, 4) # all WGSL storage elements are 4 bytes (f32/i32/u32)
        push!(buffers, WebGPUBufferSpec(id, spec.eltype, spec.mlir_shape, spec.julia_shape, spec.len, blen, role, const_bytes))
        return id
    end

    function add_kernel!(name::String, wgsl::String, bindings::Vector{Int32}, wg_x::Int, wg_y::Int = 1, wg_z::Int = 1)
        kid = Int32(length(kernels))
        push!(kernels, WGSLKernel(kid, name, wgsl, bindings, Int32(wg_x), Int32(wg_y), Int32(wg_z)))
        return kid
    end

    # Allocate input & baked-constant buffers for main args
    input_buf_ids = Int32[]
    input_layouts = BufferLayout[]
    for (i, a) in enumerate(hlo.main.args)
        if haskey(baked_arg_values, i)
            cbytes = _to_wgsl_bytes(baked_arg_values[i], a.spec.eltype)
            val_to_buf[a.id] = alloc_buf!(a.spec, :const; const_bytes = cbytes)
        else
            bid = alloc_buf!(a.spec, :input)
            val_to_buf[a.id] = bid
            push!(input_buf_ids, bid)
            push!(input_layouts, BufferLayout(length(input_buf_ids), a.spec.eltype, a.spec.mlir_shape, a.spec.julia_shape, a.spec.len, Int32(0), Int32(a.spec.len * 4)))
        end
    end

    # Lower each op in hlo.main to WGSL compute shader(s)
    for op in hlo.main.ops
        nm = op.name

        if nm == "stablehlo.constant"
            res = op.results[1]
            info = op.attrs[:value]
            cbytes = _to_wgsl_bytes(info.data, res.spec.eltype)
            val_to_buf[res.id] = alloc_buf!(res.spec, :const; const_bytes = cbytes)

        elseif nm == "stablehlo.reshape" || nm == "stablehlo.optimization_barrier"
            for (k, r) in enumerate(op.results)
                val_to_buf[r.id] = val_to_buf[op.operands[k]]
            end

        elseif nm == "stablehlo.iota"
            res = op.results[1]
            dims = res.spec.mlir_shape
            dim = Int(op.attrs[:iota_dimension])
            st = _rm_strides(dims)
            N = res.spec.len
            wt = _wgsl_type(res.spec.eltype)
            out_b = alloc_buf!(res.spec, :temp)
            val_to_buf[res.id] = out_b
            wgsl = """
            @group(0) @binding(0) var<storage, read_write> out_buf: array<$wt>;
            @compute @workgroup_size(64)
            fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
              let idx = gid.x;
              if (idx >= $(N)u) { return; }
              let c = (idx / $(st[dim + 1])u) % $(dims[dim + 1])u;
              out_buf[idx] = $wt(c);
            }
            """
            add_kernel!("iota_$(res.id)", wgsl, Int32[out_b], cld(N, 64))

        elseif nm in _UNARY_OPS
            res = op.results[1]
            in_id = op.operands[1]
            in_spec = val_specs[in_id]
            N = res.spec.len
            in_wt = _wgsl_type(in_spec.eltype)
            out_wt = _wgsl_type(res.spec.eltype)
            out_b = alloc_buf!(res.spec, :temp)
            val_to_buf[res.id] = out_b
            expr = _wgsl_unary(nm, "in_buf[idx]", in_spec.eltype, res.spec.eltype)
            wgsl = """
            @group(0) @binding(0) var<storage, read> in_buf: array<$in_wt>;
            @group(0) @binding(1) var<storage, read_write> out_buf: array<$out_wt>;
            @compute @workgroup_size(64)
            fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
              let idx = gid.x;
              if (idx >= $(N)u) { return; }
              out_buf[idx] = $expr;
            }
            """
            add_kernel!("unary_$(res.id)", wgsl, Int32[val_to_buf[in_id], out_b], cld(N, 64))

        elseif nm in _BINARY_OPS || nm == "stablehlo.compare"
            res = op.results[1]
            a_id, b_id = op.operands[1], op.operands[2]
            in_wt = _wgsl_type(val_specs[a_id].eltype)
            out_wt = _wgsl_type(res.spec.eltype)
            N = res.spec.len
            out_b = alloc_buf!(res.spec, :temp)
            val_to_buf[res.id] = out_b
            expr = nm == "stablehlo.compare" ?
                _wgsl_compare(op.attrs[:comparison_direction]::Symbol, "a_buf[idx]", "b_buf[idx]") :
                _wgsl_binary(nm, "a_buf[idx]", "b_buf[idx]", res.spec.eltype)
            wgsl = """
            @group(0) @binding(0) var<storage, read> a_buf: array<$in_wt>;
            @group(0) @binding(1) var<storage, read> b_buf: array<$in_wt>;
            @group(0) @binding(2) var<storage, read_write> out_buf: array<$out_wt>;
            @compute @workgroup_size(64)
            fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
              let idx = gid.x;
              if (idx >= $(N)u) { return; }
              out_buf[idx] = $expr;
            }
            """
            add_kernel!("bin_$(res.id)", wgsl, Int32[val_to_buf[a_id], val_to_buf[b_id], out_b], cld(N, 64))

        elseif nm == "stablehlo.select"
            res = op.results[1]
            c_id, t_id, f_id = op.operands[1], op.operands[2], op.operands[3]
            wt = _wgsl_type(res.spec.eltype)
            N = res.spec.len
            c_idx = val_specs[c_id].len == 1 ? "0u" : "idx"
            out_b = alloc_buf!(res.spec, :temp)
            val_to_buf[res.id] = out_b
            wgsl = """
            @group(0) @binding(0) var<storage, read> c_buf: array<u32>;
            @group(0) @binding(1) var<storage, read> t_buf: array<$wt>;
            @group(0) @binding(2) var<storage, read> f_buf: array<$wt>;
            @group(0) @binding(3) var<storage, read_write> out_buf: array<$wt>;
            @compute @workgroup_size(64)
            fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
              let idx = gid.x;
              if (idx >= $(N)u) { return; }
              out_buf[idx] = select(f_buf[idx], t_buf[idx], c_buf[$c_idx] != 0u);
            }
            """
            add_kernel!("select_$(res.id)", wgsl, Int32[val_to_buf[c_id], val_to_buf[t_id], val_to_buf[f_id], out_b], cld(N, 64))

        elseif nm == "stablehlo.clamp"
            res = op.results[1]
            lo_id, x_id, hi_id = op.operands[1], op.operands[2], op.operands[3]
            wt = _wgsl_type(res.spec.eltype)
            N = res.spec.len
            lo_i = val_specs[lo_id].len == 1 ? "0u" : "idx"
            hi_i = val_specs[hi_id].len == 1 ? "0u" : "idx"
            out_b = alloc_buf!(res.spec, :temp)
            val_to_buf[res.id] = out_b
            wgsl = """
            @group(0) @binding(0) var<storage, read> lo_buf: array<$wt>;
            @group(0) @binding(1) var<storage, read> x_buf: array<$wt>;
            @group(0) @binding(2) var<storage, read> hi_buf: array<$wt>;
            @group(0) @binding(3) var<storage, read_write> out_buf: array<$wt>;
            @compute @workgroup_size(64)
            fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
              let idx = gid.x;
              if (idx >= $(N)u) { return; }
              out_buf[idx] = clamp(x_buf[idx], lo_buf[$lo_i], hi_buf[$hi_i]);
            }
            """
            add_kernel!("clamp_$(res.id)", wgsl, Int32[val_to_buf[lo_id], val_to_buf[x_id], val_to_buf[hi_id], out_b], cld(N, 64))

        elseif nm == "stablehlo.broadcast_in_dim"
            res = op.results[1]
            in_id = op.operands[1]
            in_spec = val_specs[in_id]
            in_dims = in_spec.mlir_shape
            out_dims = res.spec.mlir_shape
            bdims = Int.(op.attrs[:broadcast_dimensions])
            wt = _wgsl_type(res.spec.eltype)
            N = res.spec.len
            if in_dims == out_dims && bdims == collect(0:(length(out_dims) - 1))
                val_to_buf[res.id] = val_to_buf[in_id]
                continue
            end
            in_st = _rm_strides(in_dims)
            out_st = _rm_strides(out_dims)
            terms = String[]
            for (in_d_1, out_d_0) in enumerate(bdims)
                in_dims[in_d_1] == 1 && continue
                ost = out_st[out_d_0 + 1]; od = out_dims[out_d_0 + 1]; ist = in_st[in_d_1]
                coord = ost == 1 ? "(idx % $(od)u)" : "((idx / $(ost)u) % $(od)u)"
                push!(terms, ist == 1 ? coord : "($coord * $(ist)u)")
            end
            src_expr = isempty(terms) ? "0u" : join(terms, " + ")
            out_b = alloc_buf!(res.spec, :temp)
            val_to_buf[res.id] = out_b
            wgsl = """
            @group(0) @binding(0) var<storage, read> in_buf: array<$wt>;
            @group(0) @binding(1) var<storage, read_write> out_buf: array<$wt>;
            @compute @workgroup_size(64)
            fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
              let idx = gid.x;
              if (idx >= $(N)u) { return; }
              out_buf[idx] = in_buf[$src_expr];
            }
            """
            add_kernel!("bcast_$(res.id)", wgsl, Int32[val_to_buf[in_id], out_b], cld(N, 64))

        elseif nm == "stablehlo.transpose"
            res = op.results[1]
            in_id = op.operands[1]
            in_dims = val_specs[in_id].mlir_shape
            out_dims = res.spec.mlir_shape
            perm = Int.(op.attrs[:permutation])
            wt = _wgsl_type(res.spec.eltype)
            N = res.spec.len
            if perm == collect(0:(length(in_dims) - 1)) || N <= 1
                val_to_buf[res.id] = val_to_buf[in_id]
                continue
            end
            in_st = _rm_strides(in_dims)
            out_st = _rm_strides(out_dims)
            terms = String[]
            for d in 1:length(out_dims)
                out_dims[d] == 1 && continue
                ost = out_st[d]; od = out_dims[d]; ist = in_st[perm[d] + 1]
                coord = ost == 1 ? "(idx % $(od)u)" : "((idx / $(ost)u) % $(od)u)"
                push!(terms, ist == 1 ? coord : "($coord * $(ist)u)")
            end
            src_expr = isempty(terms) ? "0u" : join(terms, " + ")
            out_b = alloc_buf!(res.spec, :temp)
            val_to_buf[res.id] = out_b
            wgsl = """
            @group(0) @binding(0) var<storage, read> in_buf: array<$wt>;
            @group(0) @binding(1) var<storage, read_write> out_buf: array<$wt>;
            @compute @workgroup_size(64)
            fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
              let idx = gid.x;
              if (idx >= $(N)u) { return; }
              out_buf[idx] = in_buf[$src_expr];
            }
            """
            add_kernel!("transpose_$(res.id)", wgsl, Int32[val_to_buf[in_id], out_b], cld(N, 64))

        elseif nm == "stablehlo.slice"
            res = op.results[1]
            in_id = op.operands[1]
            in_dims = val_specs[in_id].mlir_shape
            out_dims = res.spec.mlir_shape
            starts = Int.(op.attrs[:start_indices])
            strides = Int.(op.attrs[:strides])
            wt = _wgsl_type(res.spec.eltype)
            N = res.spec.len
            in_st = _rm_strides(in_dims); out_st = _rm_strides(out_dims)
            terms = String[]
            for d in 1:length(out_dims)
                ost = out_st[d]; od = out_dims[d]; ist = in_st[d]
                coord = od == 1 ? "0u" : (ost == 1 ? "(idx % $(od)u)" : "((idx / $(ost)u) % $(od)u)")
                in_c = "($(starts[d])u + $coord * $(strides[d])u)"
                push!(terms, ist == 1 ? in_c : "($in_c * $(ist)u)")
            end
            src_expr = isempty(terms) ? "0u" : join(terms, " + ")
            out_b = alloc_buf!(res.spec, :temp)
            val_to_buf[res.id] = out_b
            wgsl = """
            @group(0) @binding(0) var<storage, read> in_buf: array<$wt>;
            @group(0) @binding(1) var<storage, read_write> out_buf: array<$wt>;
            @compute @workgroup_size(64)
            fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
              let idx = gid.x;
              if (idx >= $(N)u) { return; }
              out_buf[idx] = in_buf[$src_expr];
            }
            """
            add_kernel!("slice_$(res.id)", wgsl, Int32[val_to_buf[in_id], out_b], cld(N, 64))

        elseif nm == "stablehlo.pad"
            res = op.results[1]
            in_id, pad_id = op.operands[1], op.operands[2]
            in_dims = val_specs[in_id].mlir_shape
            out_dims = res.spec.mlir_shape
            low = Int.(op.attrs[:edge_padding_low])
            interior = Int.(op.attrs[:interior_padding])
            wt = _wgsl_type(res.spec.eltype)
            N = res.spec.len
            in_st = _rm_strides(in_dims); out_st = _rm_strides(out_dims)
            out_b = alloc_buf!(res.spec, :temp)
            val_to_buf[res.id] = out_b
            lines = String[]
            conds = String[]
            terms = String[]
            for d in 1:length(out_dims)
                ost = out_st[d]; od = out_dims[d]; ist = in_st[d]; step = interior[d] + 1
                coord = ost == 1 ? "i32(idx % $(od)u)" : "i32((idx / $(ost)u) % $(od)u)"
                push!(lines, "  let r$d = $coord - $(low[d]);")
                push!(conds, "(r$d >= 0 && (r$d % $step) == 0 && (r$d / $step) < $(in_dims[d]))")
                push!(terms, "u32(r$d / $step) * $(ist)u")
            end
            src_expr = isempty(terms) ? "0u" : join(terms, " + ")
            cond_expr = isempty(conds) ? "true" : join(conds, " && ")
            wgsl = """
            @group(0) @binding(0) var<storage, read> in_buf: array<$wt>;
            @group(0) @binding(1) var<storage, read> pad_buf: array<$wt>;
            @group(0) @binding(2) var<storage, read_write> out_buf: array<$wt>;
            @compute @workgroup_size(64)
            fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
              let idx = gid.x;
              if (idx >= $(N)u) { return; }
            $(join(lines, "\n"))
              if ($cond_expr) {
                out_buf[idx] = in_buf[$src_expr];
              } else {
                out_buf[idx] = pad_buf[0u];
              }
            }
            """
            add_kernel!("pad_$(res.id)", wgsl, Int32[val_to_buf[in_id], val_to_buf[pad_id], out_b], cld(N, 64))

        elseif nm == "stablehlo.concatenate"
            res = op.results[1]
            dim = Int(op.attrs[:dimension])
            out_dims = res.spec.mlir_shape
            wt = _wgsl_type(res.spec.eltype)
            N = res.spec.len
            out_b = alloc_buf!(res.spec, :temp)
            val_to_buf[res.id] = out_b
            inner = (dim + 1 == length(out_dims)) ? 1 : prod(out_dims[(dim + 2):end])
            out_cat = out_dims[dim + 1]
            offset = 0
            for (k, op_id) in enumerate(op.operands)
                c_len = val_specs[op_id].mlir_shape[dim + 1]
                n_op = val_specs[op_id].len
                block = c_len * inner
                out_stride = out_cat * inner
                dst_off = offset * inner
                wgsl = """
                @group(0) @binding(0) var<storage, read> in_buf: array<$wt>;
                @group(0) @binding(1) var<storage, read_write> out_buf: array<$wt>;
                @compute @workgroup_size(64)
                fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
                  let idx = gid.x;
                  if (idx >= $(n_op)u) { return; }
                  let o = idx / $(block)u;
                  let r = idx % $(block)u;
                  out_buf[o * $(out_stride)u + $(dst_off)u + r] = in_buf[idx];
                }
                """
                add_kernel!("concat_$(res.id)_$k", wgsl, Int32[val_to_buf[op_id], out_b], cld(n_op, 64))
                offset += c_len
            end

        elseif nm == "stablehlo.reverse"
            res = op.results[1]
            in_id = op.operands[1]
            rev_dims = Set(Int.(op.attrs[:dimensions]))
            dims = res.spec.mlir_shape
            wt = _wgsl_type(res.spec.eltype)
            N = res.spec.len
            st = _rm_strides(dims)
            terms = String[]
            for d in 1:length(dims)
                od = dims[d]; ost = st[d]
                coord = ost == 1 ? "(idx % $(od)u)" : "((idx / $(ost)u) % $(od)u)"
                c = ((d - 1) in rev_dims) ? "($(od - 1)u - $coord)" : coord
                push!(terms, ost == 1 ? c : "($c * $(ost)u)")
            end
            src_expr = isempty(terms) ? "0u" : join(terms, " + ")
            out_b = alloc_buf!(res.spec, :temp)
            val_to_buf[res.id] = out_b
            wgsl = """
            @group(0) @binding(0) var<storage, read> in_buf: array<$wt>;
            @group(0) @binding(1) var<storage, read_write> out_buf: array<$wt>;
            @compute @workgroup_size(64)
            fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
              let idx = gid.x;
              if (idx >= $(N)u) { return; }
              out_buf[idx] = in_buf[$src_expr];
            }
            """
            add_kernel!("rev_$(res.id)", wgsl, Int32[val_to_buf[in_id], out_b], cld(N, 64))

        elseif nm == "stablehlo.dot_general"
            res = op.results[1]
            lhs_id, rhs_id = op.operands[1], op.operands[2]
            l_dims = val_specs[lhs_id].mlir_shape
            r_dims = val_specs[rhs_id].mlir_shape
            dn = op.attrs[:dot_dimension_numbers]
            lb, rb = dn.lhs_batch, dn.rhs_batch
            lc, rc = dn.lhs_contract, dn.rhs_contract
            l_free = [d for d in 0:(length(l_dims) - 1) if !(d in lb) && !(d in lc)]
            r_free = [d for d in 0:(length(r_dims) - 1) if !(d in rb) && !(d in rc)]
            wt = _wgsl_type(res.spec.eltype)
            out_b = alloc_buf!(res.spec, :temp)
            val_to_buf[res.id] = out_b

            # Fast tiled 2D WGSL matmul when rank-2 with 1 contracting dim
            if isempty(lb) && length(l_dims) == 2 && length(r_dims) == 2 && length(lc) == 1 && length(rc) == 1
                l_c = lc[1]; l_m = l_free[1]; r_c = rc[1]; r_n = r_free[1]
                M = l_dims[l_m + 1]; K = l_dims[l_c + 1]; N = r_dims[r_n + 1]
                a_idx = l_c == 1 ? "(row * $(K)u + k)" : "(k * $(M)u + row)"
                b_idx = r_c == 0 ? "(k * $(N)u + col)" : "(col * $(K)u + k)"
                wgsl = """
                @group(0) @binding(0) var<storage, read> lhs: array<$wt>;
                @group(0) @binding(1) var<storage, read> rhs: array<$wt>;
                @group(0) @binding(2) var<storage, read_write> out_buf: array<$wt>;
                const TILE: u32 = 16u;
                var<workgroup> tileA: array<$wt, 256>;
                var<workgroup> tileB: array<$wt, 256>;
                @compute @workgroup_size(16, 16)
                fn main(@builtin(global_invocation_id) gid: vec3<u32>, @builtin(local_invocation_id) lid: vec3<u32>) {
                  let row = gid.y;
                  let col = gid.x;
                  var acc: $wt = $(_wgsl_lit(0, res.spec.eltype));
                  let numTiles = ($(K)u + TILE - 1u) / TILE;
                  for (var t: u32 = 0u; t < numTiles; t = t + 1u) {
                    let kA = t * TILE + lid.x;
                    if (row < $(M)u && kA < $(K)u) {
                      let k = kA;
                      tileA[lid.y * TILE + lid.x] = lhs[$a_idx];
                    } else {
                      tileA[lid.y * TILE + lid.x] = $(_wgsl_lit(0, res.spec.eltype));
                    }
                    let kB = t * TILE + lid.y;
                    if (kB < $(K)u && col < $(N)u) {
                      let k = kB;
                      tileB[lid.y * TILE + lid.x] = rhs[$b_idx];
                    } else {
                      tileB[lid.y * TILE + lid.x] = $(_wgsl_lit(0, res.spec.eltype));
                    }
                    workgroupBarrier();
                    for (var i: u32 = 0u; i < TILE; i = i + 1u) {
                      acc = acc + tileA[lid.y * TILE + i] * tileB[i * TILE + lid.x];
                    }
                    workgroupBarrier();
                  }
                  if (row < $(M)u && col < $(N)u) {
                    out_buf[row * $(N)u + col] = acc;
                  }
                }
                """
                add_kernel!("matmul_tiled_$(res.id)", wgsl, Int32[val_to_buf[lhs_id], val_to_buf[rhs_id], out_b], cld(N, 16), cld(M, 16))
            else
                # General N-D dot_general in WGSL
                batch_dims = Int[l_dims[d + 1] for d in lb]
                lfree_dims = Int[l_dims[d + 1] for d in l_free]
                rfree_dims = Int[r_dims[d + 1] for d in r_free]
                contr_dims = Int[l_dims[d + 1] for d in lc]
                M = isempty(lfree_dims) ? 1 : prod(lfree_dims)
                N = isempty(rfree_dims) ? 1 : prod(rfree_dims)
                K = isempty(contr_dims) ? 1 : prod(contr_dims)
                N_tot = res.spec.len
                l_st = _rm_strides(l_dims); r_st = _rm_strides(r_dims)
                function w_coord(iv::String, sdims::Vector{Int}, odims::Vector{Int}, ost::Vector{Int})::String
                    isempty(sdims) && return "0u"
                    sst = _rm_strides(sdims)
                    ts = String[]
                    for (i, d0) in enumerate(odims)
                        sd = sdims[i]; sd == 1 && continue
                        c = sst[i] == 1 ? "($iv % $(sd)u)" : "(($iv / $(sst[i])u) % $(sd)u)"
                        push!(ts, ost[d0 + 1] == 1 ? c : "($c * $(ost[d0 + 1])u)")
                    end
                    return isempty(ts) ? "0u" : join(ts, " + ")
                end
                lb_e = w_coord("b", batch_dims, lb, l_st)
                rb_e = w_coord("b", batch_dims, rb, r_st)
                lm_e = w_coord("m", lfree_dims, l_free, l_st)
                rn_e = w_coord("n", rfree_dims, r_free, r_st)
                lk_e = w_coord("k", contr_dims, lc, l_st)
                rk_e = w_coord("k", contr_dims, rc, r_st)
                wgsl = """
                @group(0) @binding(0) var<storage, read> lhs: array<$wt>;
                @group(0) @binding(1) var<storage, read> rhs: array<$wt>;
                @group(0) @binding(2) var<storage, read_write> out_buf: array<$wt>;
                @compute @workgroup_size(64)
                fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
                  let idx = gid.x;
                  if (idx >= $(N_tot)u) { return; }
                  let b = idx / $(M * N)u;
                  let rem = idx % $(M * N)u;
                  let m = rem / $(N)u;
                  let n = rem % $(N)u;
                  let lbase = ($lb_e) + ($lm_e);
                  let rbase = ($rb_e) + ($rn_e);
                  var acc: $wt = $(_wgsl_lit(0, res.spec.eltype));
                  for (var k: u32 = 0u; k < $(K)u; k = k + 1u) {
                    acc = acc + lhs[lbase + ($lk_e)] * rhs[rbase + ($rk_e)];
                  }
                  out_buf[idx] = acc;
                }
                """
                add_kernel!("dot_$(res.id)", wgsl, Int32[val_to_buf[lhs_id], val_to_buf[rhs_id], out_b], cld(N_tot, 64))
            end

        elseif nm == "stablehlo.convolution"
            res = op.results[1]
            lhs_id, rhs_id = op.operands[1], op.operands[2]
            l_dims = val_specs[lhs_id].mlir_shape
            r_dims = val_specs[rhs_id].mlir_shape
            o_dims = res.spec.mlir_shape
            cd = op.attrs[:dimension_numbers]
            nd = length(cd.in_spatial)
            w_strides = haskey(op.attrs, :window_strides) ? Int.(op.attrs[:window_strides]) : ones(Int, nd)
            l_dil = haskey(op.attrs, :lhs_dilation) ? Int.(op.attrs[:lhs_dilation]) : ones(Int, nd)
            r_dil = haskey(op.attrs, :rhs_dilation) ? Int.(op.attrs[:rhs_dilation]) : ones(Int, nd)
            w_rev = haskey(op.attrs, :window_reversal) ? Bool.(op.attrs[:window_reversal]) : falses(nd)
            fg = haskey(op.attrs, :feature_group_count) ? Int(op.attrs[:feature_group_count]) : 1
            bg = haskey(op.attrs, :batch_group_count) ? Int(op.attrs[:batch_group_count]) : 1
            pad_lo = zeros(Int, nd)
            if haskey(op.attrs, :padding)
                pdata = op.attrs[:padding].data
                for d in 1:nd; pad_lo[d] = Int(pdata[2 * d - 1]); end
            end
            l_st = _rm_strides(l_dims); r_st = _rm_strides(r_dims); o_st = _rm_strides(o_dims)
            C_in_g = div(l_dims[cd.in_feat + 1], fg)
            C_out_per_fg = div(o_dims[cd.out_feat + 1], fg)
            C_out_per_bg = div(o_dims[cd.out_feat + 1], bg)
            B_in_per_bg = div(l_dims[cd.in_batch + 1], bg)
            wt = _wgsl_type(res.spec.eltype)
            N_out = res.spec.len
            out_b = alloc_buf!(res.spec, :temp)
            val_to_buf[res.id] = out_b

            # Unpack output coordinates from linear idx
            coord_lines = String[
                "  let ob = (idx / $(o_st[cd.out_batch + 1])u) % $(o_dims[cd.out_batch + 1])u;",
                "  let oc = (idx / $(o_st[cd.out_feat + 1])u) % $(o_dims[cd.out_feat + 1])u;",
                "  let ic_start = (oc / $(C_out_per_fg)u) * $(C_in_g)u;",
                "  let ib = ob + (oc / $(C_out_per_bg)u) * $(B_in_per_bg)u;",
            ]
            for d in 1:nd
                push!(coord_lines, "  let os$d = (idx / $(o_st[cd.out_spatial[d] + 1])u) % $(o_dims[cd.out_spatial[d] + 1])u;")
            end

            loop_open = String[]
            loop_close = String[]
            for d in 1:nd
                kd = r_dims[cd.k_spatial[d] + 1]
                in_d = l_dims[cd.in_spatial[d] + 1]
                push!(loop_open, "  for (var ks$d: u32 = 0u; ks$d < $(kd)u; ks$d = ks$d + 1u) {")
                push!(loop_open, "    let raw$d = i32(os$d * $(w_strides[d])u + ks$d * $(r_dil[d])u) - $(pad_lo[d]);")
                if l_dil[d] == 1
                    push!(loop_open, "    if (raw$d < 0 || raw$d >= $in_d) { continue; }")
                    push!(loop_open, "    let is$d = u32(raw$d);")
                else
                    push!(loop_open, "    if (raw$d < 0 || (raw$d % $(l_dil[d])) != 0) { continue; }")
                    push!(loop_open, "    let is$d = u32(raw$d / $(l_dil[d]));")
                    push!(loop_open, "    if (is$d >= $(in_d)u) { continue; }")
                end
                ke = w_rev[d] ? "($(kd - 1)u - ks$d)" : "ks$d"
                push!(loop_open, "    let ke$d = $ke;")
                push!(loop_close, "  }")
            end
            l_sp = join(["is$d * $(l_st[cd.in_spatial[d] + 1])u" for d in 1:nd], " + ")
            r_sp = join(["ke$d * $(r_st[cd.k_spatial[d] + 1])u" for d in 1:nd], " + ")
            wgsl = """
            @group(0) @binding(0) var<storage, read> lhs: array<$wt>;
            @group(0) @binding(1) var<storage, read> rhs: array<$wt>;
            @group(0) @binding(2) var<storage, read_write> out_buf: array<$wt>;
            @compute @workgroup_size(64)
            fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
              let idx = gid.x;
              if (idx >= $(N_out)u) { return; }
            $(join(coord_lines, "\n"))
              var acc: $wt = $(_wgsl_lit(0, res.spec.eltype));
            $(join(loop_open, "\n"))
                let l_sp = ib * $(l_st[cd.in_batch + 1])u + $(isempty(l_sp) ? "0u" : l_sp);
                let r_sp = oc * $(r_st[cd.k_out_feat + 1])u + $(isempty(r_sp) ? "0u" : r_sp);
                for (var ic: u32 = 0u; ic < $(C_in_g)u; ic = ic + 1u) {
                  let li = l_sp + (ic_start + ic) * $(l_st[cd.in_feat + 1])u;
                  let ri = r_sp + ic * $(r_st[cd.k_in_feat + 1])u;
                  acc = acc + lhs[li] * rhs[ri];
                }
            $(join(loop_close, "\n"))
              out_buf[idx] = acc;
            }
            """
            add_kernel!("conv_$(res.id)", wgsl, Int32[val_to_buf[lhs_id], val_to_buf[rhs_id], out_b], cld(N_out, 64))

        elseif nm == "stablehlo.reduce"
            res = op.results[1]
            in_id, init_id = op.operands[1], op.operands[2]
            red_dims = Set(Int.(op.attrs[:dimensions]))
            in_dims = val_specs[in_id].mlir_shape
            out_dims = res.spec.mlir_shape
            in_st = _rm_strides(in_dims); out_st = _rm_strides(out_dims)
            kept_dims = [d for d in 0:(length(in_dims) - 1) if !(d in red_dims)]
            r_list = sort!(collect(red_dims))
            r_sizes = Int[in_dims[d + 1] for d in r_list]
            R_len = isempty(r_sizes) ? 1 : prod(r_sizes)
            r_st = _rm_strides(r_sizes)
            N_out = res.spec.len
            wt = _wgsl_type(res.spec.eltype)
            out_b = alloc_buf!(res.spec, :temp)
            val_to_buf[res.id] = out_b

            kept_terms = String[]
            for (op_i, in_d0) in enumerate(kept_dims)
                od = out_dims[op_i]; od == 1 && continue
                ost = out_st[op_i]; ist = in_st[in_d0 + 1]
                c = ost == 1 ? "(idx % $(od)u)" : "((idx / $(ost)u) % $(od)u)"
                push!(kept_terms, ist == 1 ? c : "($c * $(ist)u)")
            end
            red_terms = String[]
            for (rp, in_d0) in enumerate(r_list)
                rd = r_sizes[rp]; rd == 1 && continue
                rst = r_st[rp]; ist = in_st[in_d0 + 1]
                c = rst == 1 ? "(ri % $(rd)u)" : "((ri / $(rst)u) % $(rd)u)"
                push!(red_terms, ist == 1 ? c : "($c * $(ist)u)")
            end
            kept_e = isempty(kept_terms) ? "0u" : join(kept_terms, " + ")
            red_e = isempty(red_terms) ? "0u" : join(red_terms, " + ")
            step_expr = _wgsl_reducer_step(op.regions[1], "acc", "in_buf[base + ($red_e)]")
            wgsl = """
            @group(0) @binding(0) var<storage, read> in_buf: array<$wt>;
            @group(0) @binding(1) var<storage, read> init_buf: array<$wt>;
            @group(0) @binding(2) var<storage, read_write> out_buf: array<$wt>;
            @compute @workgroup_size(64)
            fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
              let idx = gid.x;
              if (idx >= $(N_out)u) { return; }
              let base = $kept_e;
              var acc: $wt = init_buf[0u];
              for (var ri: u32 = 0u; ri < $(R_len)u; ri = ri + 1u) {
                acc = $step_expr;
              }
              out_buf[idx] = acc;
            }
            """
            add_kernel!("reduce_$(res.id)", wgsl, Int32[val_to_buf[in_id], val_to_buf[init_id], out_b], cld(N_out, 64))

        elseif nm == "stablehlo.reduce_window"
            res = op.results[1]
            in_id, init_id = op.operands[1], op.operands[2]
            in_dims = val_specs[in_id].mlir_shape
            out_dims = res.spec.mlir_shape
            nd = length(in_dims)
            win_dims = Int.(op.attrs[:window_dimensions])
            w_strides = haskey(op.attrs, :window_strides) ? Int.(op.attrs[:window_strides]) : ones(Int, nd)
            w_dil = haskey(op.attrs, :window_dilations) ? Int.(op.attrs[:window_dilations]) : ones(Int, nd)
            pad_lo = zeros(Int, nd)
            if haskey(op.attrs, :padding)
                pdata = op.attrs[:padding].data
                for d in 1:nd; pad_lo[d] = Int(pdata[2 * d - 1]); end
            end
            in_st = _rm_strides(in_dims); out_st = _rm_strides(out_dims); win_st = _rm_strides(win_dims)
            N_out = res.spec.len
            W_len = prod(win_dims)
            wt = _wgsl_type(res.spec.eltype)
            out_b = alloc_buf!(res.spec, :temp)
            val_to_buf[res.id] = out_b

            oc_lines = [
                "  let oc$d = $(out_dims[d] == 1 ? "0u" : (out_st[d] == 1 ? "(idx % $(out_dims[d])u)" : "((idx / $(out_st[d])u) % $(out_dims[d])u)"));"
                for d in 1:nd
            ]
            wc_lines = String[]
            in_terms = String[]
            for d in 1:nd
                wc = win_dims[d] == 1 ? "0u" : (win_st[d] == 1 ? "(wi % $(win_dims[d])u)" : "((wi / $(win_st[d])u) % $(win_dims[d])u)")
                push!(wc_lines, "    let ic$d = i32(oc$d * $(w_strides[d])u + $wc * $(w_dil[d])u) - $(pad_lo[d]);")
                push!(wc_lines, "    if (ic$d < 0 || ic$d >= $(in_dims[d])) { continue; }")
                push!(in_terms, in_st[d] == 1 ? "u32(ic$d)" : "(u32(ic$d) * $(in_st[d])u)")
            end
            in_idx = isempty(in_terms) ? "0u" : join(in_terms, " + ")
            step_expr = _wgsl_reducer_step(op.regions[1], "acc", "in_buf[$in_idx]")
            wgsl = """
            @group(0) @binding(0) var<storage, read> in_buf: array<$wt>;
            @group(0) @binding(1) var<storage, read> init_buf: array<$wt>;
            @group(0) @binding(2) var<storage, read_write> out_buf: array<$wt>;
            @compute @workgroup_size(64)
            fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
              let idx = gid.x;
              if (idx >= $(N_out)u) { return; }
            $(join(oc_lines, "\n"))
              var acc: $wt = init_buf[0u];
              for (var wi: u32 = 0u; wi < $(W_len)u; wi = wi + 1u) {
            $(join(wc_lines, "\n"))
                acc = $step_expr;
              }
              out_buf[idx] = acc;
            }
            """
            add_kernel!("pool_$(res.id)", wgsl, Int32[val_to_buf[in_id], val_to_buf[init_id], out_b], cld(N_out, 64))

        else
            error("WasmTargetReactantExt (WebGPU): unsupported StableHLO op `$nm` (use backend = :wasm_simd or :wasm_gc for full op coverage)")
        end
    end

    # Mark output buffers
    output_buf_ids = Int32[val_to_buf[id] for id in hlo.main.returns]
    output_layouts = BufferLayout[]
    for (idx, id) in enumerate(hlo.main.returns)
        sp = val_specs[id]
        push!(output_layouts, BufferLayout(idx, sp.eltype, sp.mlir_shape, sp.julia_shape, sp.len, Int32(0), Int32(sp.len * 4)))
    end

    # Generate WasmGC orchestrator module driving WebGPU via `host_modules = ["webgpu"]`
    orch_io = IOBuffer()
    println(orch_io, "# Auto-generated WasmGC WebGPU orchestrator (host_modules = [\"webgpu\"])")
    println(orch_io, "function _webgpu_dispatch(kid::Int32, wx::Int32, wy::Int32, wz::Int32)::Nothing")
    println(orch_io, "    @ccall \"webgpu\".dispatch(kid::Int32, wx::Int32, wy::Int32, wz::Int32)::Cvoid")
    println(orch_io, "    return nothing")
    println(orch_io, "end")
    println(orch_io, "function _wasm_run()::Int32")
    for k in kernels
        println(orch_io, "    _webgpu_dispatch(Int32($(k.id)), Int32($(k.wg_x)), Int32($(k.wg_y)), Int32($(k.wg_z)))")
    end
    println(orch_io, "    return Int32($(length(kernels)))")
    println(orch_io, "end")
    orch_src = String(take!(orch_io))

    mod = Module(gensym(:WTReactantWebGPU))
    Base.include_string(mod, orch_src, "WasmTargetReactantExt.webgpu_orch.jl")

    js_glue = _generate_webgpu_js_runtime(buffers, kernels, input_buf_ids, output_buf_ids, input_layouts, output_layouts)

    return (
        mod = mod,
        entry = Base.invokelatest(getfield, mod, :_wasm_run),
        julia_source = orch_src,
        buffers = buffers,
        kernels = kernels,
        input_buf_ids = input_buf_ids,
        output_buf_ids = output_buf_ids,
        input_layout = input_layouts,
        output_layout = output_layouts,
        js_glue = js_glue,
    )
end

function _js_escape(s::String)::String
    return replace(s, "\\" => "\\\\", "`" => "\\`", "\$" => "\\\$")
end

function _generate_webgpu_js_runtime(
    buffers::Vector{WebGPUBufferSpec},
    kernels::Vector{WGSLKernel},
    input_buf_ids::Vector{Int32},
    output_buf_ids::Vector{Int32},
    input_layouts::Vector{BufferLayout},
    output_layouts::Vector{BufferLayout},
)::String
    buf_js = join([
        begin
            b64 = b.const_bytes === nothing ? "null" : "\"$(Base64.base64encode(b.const_bytes))\""
            "  { id: $(b.id), byteLength: $(b.byte_length), role: \"$(b.role)\", constBase64: $b64 }"
        end
        for b in buffers
    ], ",\n")
    kern_js = join([
        "  { id: $(k.id), name: \"$(k.name)\", bindings: [$(join(k.bindings, ", "))], wgsl: `$(_js_escape(k.wgsl))` }"
        for k in kernels
    ], ",\n")
    in_meta = join([
        "  { bufferId: $(input_buf_ids[i]), typedArray: $(_js_typed_array(l.eltype === Float64 ? Float32 : l.eltype)), length: $(l.len), juliaShape: [$(join(l.julia_shape, ", "))] }"
        for (i, l) in enumerate(input_layouts)
    ], ",\n")
    out_meta = join([
        "  { bufferId: $(output_buf_ids[i]), typedArray: $(_js_typed_array(l.eltype === Float64 ? Float32 : l.eltype)), length: $(l.len), byteLength: $(l.byte_length), juliaShape: [$(join(l.julia_shape, ", "))] }"
        for (i, l) in enumerate(output_layouts)
    ], ",\n")

    return """
    // Auto-generated by WasmTargetReactantExt (WasmGC orchestrator + WGSL WebGPU runtime)
    export const BUFFERS = [
    $buf_js
    ];
    export const KERNELS = [
    $kern_js
    ];
    export const INPUT_LAYOUT = [
    $in_meta
    ];
    export const OUTPUT_LAYOUT = [
    $out_meta
    ];

    function decodeBase64(b64) {
      const bin = atob(b64);
      const bytes = new Uint8Array(bin.length);
      for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
      return bytes;
    }

    export async function instantiateReactantWebGPU(wasmBytes, device) {
      if (!device) {
        if (!navigator.gpu) throw new Error("WebGPU is not available in this browser.");
        const adapter = await navigator.gpu.requestAdapter();
        if (!adapter) throw new Error("Failed to acquire WebGPU adapter.");
        device = await adapter.requestDevice();
      }
      const gpuBuffers = BUFFERS.map((b) => {
        let usage = GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_SRC | GPUBufferUsage.COPY_DST;
        const buf = device.createBuffer({ size: Math.max(b.byteLength, 4), usage });
        if (b.constBase64 !== null) {
          device.queue.writeBuffer(buf, 0, decodeBase64(b.constBase64));
        }
        return buf;
      });
      const readbackBuffers = OUTPUT_LAYOUT.map((o) =>
        device.createBuffer({
          size: Math.max(o.byteLength, 4),
          usage: GPUBufferUsage.COPY_DST | GPUBufferUsage.MAP_READ,
        })
      );
      const pipelines = KERNELS.map((k) => {
        const module = device.createShaderModule({ label: k.name, code: k.wgsl });
        const pipeline = device.createComputePipeline({
          layout: "auto",
          compute: { module, entryPoint: "main" },
        });
        const bindGroup = device.createBindGroup({
          layout: pipeline.getBindGroupLayout(0),
          entries: k.bindings.map((bid, idx) => ({
            binding: idx,
            resource: { buffer: gpuBuffers[bid] },
          })),
        });
        return { pipeline, bindGroup };
      });

      let activeEncoder = null;
      const imports = {
        webgpu: {
          dispatch(kid, wx, wy, wz) {
            const p = pipelines[kid];
            const pass = activeEncoder.beginComputePass();
            pass.setPipeline(p.pipeline);
            pass.setBindGroup(0, p.bindGroup);
            pass.dispatchWorkgroups(wx, wy, wz);
            pass.end();
          },
        },
      };
      const { instance } = await WebAssembly.instantiate(wasmBytes, imports);
      const wasmRun = instance.exports.run;

      async function execute(...inputs) {
        if (inputs.length !== INPUT_LAYOUT.length) {
          throw new Error(`Expected \${INPUT_LAYOUT.length} inputs, got \${inputs.length}`);
        }
        for (let i = 0; i < INPUT_LAYOUT.length; i++) {
          const spec = INPUT_LAYOUT[i];
          const arr = inputs[i] instanceof spec.typedArray ? inputs[i] : new spec.typedArray(inputs[i]);
          device.queue.writeBuffer(gpuBuffers[spec.bufferId], 0, arr);
        }
        activeEncoder = device.createCommandEncoder();
        wasmRun();
        for (let i = 0; i < OUTPUT_LAYOUT.length; i++) {
          const o = OUTPUT_LAYOUT[i];
          activeEncoder.copyBufferToBuffer(gpuBuffers[o.bufferId], 0, readbackBuffers[i], 0, o.byteLength);
        }
        device.queue.submit([activeEncoder.finish()]);
        activeEncoder = null;
        await device.queue.onSubmittedWorkDone();
        const outputs = [];
        for (let i = 0; i < OUTPUT_LAYOUT.length; i++) {
          const o = OUTPUT_LAYOUT[i];
          await readbackBuffers[i].mapAsync(GPUMapMode.READ);
          const copy = new o.typedArray(readbackBuffers[i].getMappedRange().slice(0, o.byteLength));
          readbackBuffers[i].unmap();
          outputs.push(copy);
        }
        return outputs.length === 1 ? outputs[0] : outputs;
      }

      async function executeNoReadback(...inputs) {
        for (let i = 0; i < INPUT_LAYOUT.length; i++) {
          const spec = INPUT_LAYOUT[i];
          const arr = inputs[i] instanceof spec.typedArray ? inputs[i] : new spec.typedArray(inputs[i]);
          device.queue.writeBuffer(gpuBuffers[spec.bufferId], 0, arr);
        }
        activeEncoder = device.createCommandEncoder();
        wasmRun();
        device.queue.submit([activeEncoder.finish()]);
        activeEncoder = null;
        await device.queue.onSubmittedWorkDone();
      }

      return { device, instance, run: execute, runNoReadback: executeNoReadback, KERNELS, BUFFERS, INPUT_LAYOUT, OUTPUT_LAYOUT };
    }
    """
end
