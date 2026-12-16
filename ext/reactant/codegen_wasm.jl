# Pure trimmable Julia code generator lowering HloModule -> :wasm_gc (scalar) and :wasm_simd (WasmV128).

struct BufferLayout
    index::Int
    eltype::DataType
    mlir_shape::Vector{Int}
    julia_shape::Vector{Int}
    len::Int
    byte_offset::Int32
    byte_length::Int32
end

_eltype_bytes(::Type{Float32}) = 4
_eltype_bytes(::Type{Float64}) = 8
_eltype_bytes(::Type{Int64})   = 8
_eltype_bytes(::Type{UInt64})  = 8
_eltype_bytes(::Type{Int32})   = 4
_eltype_bytes(::Type{UInt32})  = 4
_eltype_bytes(::Type{Int16})   = 2
_eltype_bytes(::Type{UInt16})  = 2
_eltype_bytes(::Type{Int8})    = 1
_eltype_bytes(::Type{UInt8})   = 1
_eltype_bytes(::Type{Bool})    = 1

_align16(n::Int) = (n + 15) & ~15

function _compute_layouts(vals::Vector{HloVal}, start_offset::Int = 0)
    layouts = BufferLayout[]
    off = _align16(start_offset)
    for (idx, v) in enumerate(vals)
        blen = v.spec.len * _eltype_bytes(v.spec.eltype)
        push!(layouts, BufferLayout(idx, v.spec.eltype, v.spec.mlir_shape, v.spec.julia_shape, v.spec.len, Int32(off), Int32(blen)))
        off = _align16(off + max(blen, 16))
    end
    return layouts, off
end

# Row-major strides for MLIR shape `dims`.
function _rm_strides(dims::Vector{Int})::Vector{Int}
    r = length(dims)
    st = ones(Int, r)
    for d in (r - 1):-1:1
        st[d] = st[d + 1] * dims[d + 1]
    end
    return st
end

function _type_str(T::DataType)::String
    T === Float32 && return "Float32"
    T === Float64 && return "Float64"
    T === Int64   && return "Int64"
    T === UInt64  && return "UInt64"
    T === Int32   && return "Int32"
    T === UInt32  && return "UInt32"
    T === Int16   && return "Int16"
    T === UInt16  && return "UInt16"
    T === Int8    && return "Int8"
    T === UInt8   && return "UInt8"
    T === Bool    && return "Bool"
    error("WasmTargetReactantExt: unsupported type $T")
end

function _lit_scalar(v)::String
    v isa Float32 && return isnan(v) ? "NaN32" : isinf(v) ? (v > 0 ? "Inf32" : "-Inf32") : "Float32($(repr(v)))"
    v isa Float64 && return isnan(v) ? "NaN" : isinf(v) ? (v > 0 ? "Inf" : "-Inf") : "Float64($(repr(v)))"
    v isa Bool    && return v ? "true" : "false"
    return "$(_type_str(typeof(v)))($(repr(v)))"
end

mutable struct _CodegenCtx
    backend::Symbol                           # :wasm_gc or :wasm_simd
    val_specs::Dict{Int,TensorSpec}           # val_id -> TensorSpec
    consts::Vector{Tuple{String,Any}}         # (const_name, Vector{T})
    baked_data::Dict{Int,Vector}              # main arg val_id -> baked Vector{T}
    const_data::Dict{Int,Vector}              # val_id -> known compile-time Vector{T}
    const_sym_of::Dict{Int,String}            # val_id -> const parameter name in _kernel
    simd_packed_consts::Dict{Tuple{Int,Bool},String} # (val_id, transpose_pack) -> packed Vector{WasmV128} const name
    helper_map::Dict{String,String}           # mlir helper sym -> julia helper fn name
    tmp_counter::Int
    used_prims::Set{Symbol}
end

function _fresh(ctx::_CodegenCtx, prefix::String = "t")::String
    ctx.tmp_counter += 1
    return "_$(prefix)$(ctx.tmp_counter)"
end

function _add_const!(ctx::_CodegenCtx, data, prefix::String = "C")::String
    nm = "_$(prefix)$(length(ctx.consts) + 1)"
    push!(ctx.consts, (nm, data))
    return nm
end

_vname(id::Int) = "v$id"

# Pack a 2D Float32 matrix (rows R, cols K) row-by-row into Vector{WasmV128} (R * cld(K, 4)).
function _pack_f32_rows_v128(mat::Vector{Float32}, R::Int, K::Int, transpose::Bool)::Vector{WasmTarget.WasmV128}
    Kv = cld(K, 4)
    out = Vector{WasmTarget.WasmV128}(undef, R * Kv)
    @inbounds for r in 0:(R - 1)
        for kv in 0:(Kv - 1)
            k0 = kv * 4
            if !transpose
                base = r * K + k0
                a = k0 < K ? mat[base + 1] : 0.0f0
                b = k0 + 1 < K ? mat[base + 2] : 0.0f0
                c = k0 + 2 < K ? mat[base + 3] : 0.0f0
                d = k0 + 3 < K ? mat[base + 4] : 0.0f0
            else
                a = k0 < K ? mat[k0 * R + r + 1] : 0.0f0
                b = k0 + 1 < K ? mat[(k0 + 1) * R + r + 1] : 0.0f0
                c = k0 + 2 < K ? mat[(k0 + 2) * R + r + 1] : 0.0f0
                d = k0 + 3 < K ? mat[(k0 + 3) * R + r + 1] : 0.0f0
            end
            out[r * Kv + kv + 1] = WasmTarget.wasm_f32x4(a, b, c, d)
        end
    end
    return out
end

# ---- Scalar Expression Helpers for Elementwise Ops ----------------------------------------------

function _unary_expr(opname::String, x::String, inT::DataType, outT::DataType)::String
    opname == "stablehlo.negate"                && return "(-$x)"
    opname == "stablehlo.abs"                   && return "abs($x)"
    opname == "stablehlo.exponential"           && return "exp($x)"
    opname == "stablehlo.exponential_minus_one" && return "expm1($x)"
    opname == "stablehlo.log"                   && return "log($x)"
    opname == "stablehlo.log_plus_one"          && return "log1p($x)"
    opname == "stablehlo.sqrt"                  && return "sqrt($x)"
    opname == "stablehlo.rsqrt"                 && return "$(_lit_scalar(one(outT))) / sqrt($x)"
    opname == "stablehlo.cbrt"                  && return "cbrt($x)"
    opname == "stablehlo.tanh"                  && return "tanh($x)"
    opname == "stablehlo.logistic"              && return "$(_lit_scalar(one(outT))) / ($(_lit_scalar(one(outT))) + exp(-$x))"
    opname == "stablehlo.sine"                  && return "sin($x)"
    opname == "stablehlo.cosine"                && return "cos($x)"
    opname == "stablehlo.tan"                   && return "tan($x)"
    opname == "stablehlo.floor"                 && return "floor($x)"
    opname == "stablehlo.ceil"                  && return "ceil($x)"
    opname == "stablehlo.round_nearest_even"    && return "round($x, RoundNearest)"
    opname == "stablehlo.round_nearest_afz"     && return "round($x, RoundNearestTiesAway)"
    opname == "stablehlo.sign"                  && return "sign($x)"
    opname == "stablehlo.not"                   && return inT === Bool ? "(!$x)" : "(~$x)"
    opname == "stablehlo.is_finite"             && return "isfinite($x)"
    opname == "stablehlo.clz"                   && return "$(_type_str(outT))(leading_zeros($x))"
    opname == "stablehlo.popcnt"                && return "$(_type_str(outT))(count_ones($x))"
    opname == "stablehlo.copy"                  && return x
    opname == "stablehlo.optimization_barrier"  && return x
    if opname == "stablehlo.convert"
        inT === outT && return x
        if outT === Bool
            return "($x != $(_lit_scalar(zero(inT))))"
        elseif inT <: AbstractFloat && outT <: Integer
            return "unsafe_trunc($(_type_str(outT)), $x)"
        else
            return "$(_type_str(outT))($x)"
        end
    end
    if opname == "stablehlo.bitcast_convert"
        inT === outT && return x
        return "reinterpret($(_type_str(outT)), $x)"
    end
    error("WasmTargetReactantExt: unsupported unary op `$opname`")
end

function _binary_expr(opname::String, a::String, b::String, T::DataType)::String
    opname == "stablehlo.add"        && return "($a + $b)"
    opname == "stablehlo.subtract"   && return "($a - $b)"
    opname == "stablehlo.multiply"   && return "($a * $b)"
    if opname == "stablehlo.divide"
        return T <: Integer ? "div($a, $b)" : "($a / $b)"
    end
    opname == "stablehlo.remainder"  && return "rem($a, $b)"
    opname == "stablehlo.power"      && return T <: Integer ? "($a ^ $b)" : "($a ^ $b)"
    opname == "stablehlo.maximum"    && return "ifelse($a > $b, $a, $b)"
    opname == "stablehlo.minimum"    && return "ifelse($a < $b, $a, $b)"
    opname == "stablehlo.atan2"      && return "atan($a, $b)"
    opname == "stablehlo.and"        && return "($a & $b)"
    opname == "stablehlo.or"         && return "($a | $b)"
    opname == "stablehlo.xor"        && return "xor($a, $b)"
    opname == "stablehlo.shift_left"             && return "($a << $b)"
    opname == "stablehlo.shift_right_logical"    && return "($a >>> $b)"
    opname == "stablehlo.shift_right_arithmetic" && return "($a >> $b)"
    error("WasmTargetReactantExt: unsupported binary op `$opname`")
end

function _compare_expr(dir::Symbol, a::String, b::String)::String
    dir === :EQ && return "($a == $b)"
    dir === :NE && return "($a != $b)"
    dir === :LT && return "($a < $b)"
    dir === :LE && return "($a <= $b)"
    dir === :GT && return "($a > $b)"
    dir === :GE && return "($a >= $b)"
    error("WasmTargetReactantExt: unsupported comparison direction `$dir`")
end

# ---- Scalar Reducer Region Lowerer (for reduce, reduce_window, scatter, select_and_scatter) ------

# Emit a scalar reduction step updating `acc_vars` using `elem_vars` inside a region `reg`.
function _emit_scalar_region_step!(io::IO, ctx::_CodegenCtx, reg::HloRegion,
                                   arg_exprs::Vector{String}, out_vars::Vector{String}, indent::String)
    local_map = Dict{Int,String}()
    for (i, a) in enumerate(reg.args)
        local_map[a.id] = arg_exprs[i]
    end
    for op in reg.ops
        op_hlo = op::HloOp
        nm = op_hlo.name
        if nm == "stablehlo.constant"
            info = op_hlo.attrs[:value]
            local_map[op_hlo.results[1].id] = _lit_scalar(info.data[1])
        elseif length(op_hlo.operands) == 1 && length(op_hlo.results) == 1
            x = local_map[op_hlo.operands[1]]
            inT = _lookup_reg_eltype(reg, op_hlo, 1)
            outT = op_hlo.results[1].spec.eltype
            v = _fresh(ctx, "r")
            println(io, indent, "local $v = ", _unary_expr(nm, x, inT, outT))
            local_map[op_hlo.results[1].id] = v
        elseif nm == "stablehlo.compare"
            a = local_map[op_hlo.operands[1]]
            b = local_map[op_hlo.operands[2]]
            dir = op_hlo.attrs[:comparison_direction]::Symbol
            v = _fresh(ctx, "r")
            println(io, indent, "local $v = ", _compare_expr(dir, a, b))
            local_map[op_hlo.results[1].id] = v
        elseif nm == "stablehlo.select"
            c = local_map[op_hlo.operands[1]]
            t = local_map[op_hlo.operands[2]]
            f = local_map[op_hlo.operands[3]]
            v = _fresh(ctx, "r")
            println(io, indent, "local $v = ifelse($c, $t, $f)")
            local_map[op_hlo.results[1].id] = v
        elseif length(op_hlo.operands) == 2 && length(op_hlo.results) == 1
            a = local_map[op_hlo.operands[1]]
            b = local_map[op_hlo.operands[2]]
            outT = op_hlo.results[1].spec.eltype
            v = _fresh(ctx, "r")
            println(io, indent, "local $v = ", _binary_expr(nm, a, b, outT))
            local_map[op_hlo.results[1].id] = v
        else
            error("WasmTargetReactantExt: unsupported op `$nm` inside scalar reducer region")
        end
    end
    for (k, ret_id) in enumerate(reg.returns)
        println(io, indent, "$(out_vars[k]) = $(local_map[ret_id])")
    end
end

function _lookup_reg_eltype(reg::HloRegion, op::HloOp, idx::Int)::DataType
    id = op.operands[idx]
    for a in reg.args
        a.id == id && return a.spec.eltype
    end
    for prev in reg.ops
        for r in (prev::HloOp).results
            r.id == id && return r.spec.eltype
        end
    end
    return op.results[1].spec.eltype
end

# ---- Core Op Emitter ----------------------------------------------------------------------------

function _register_specs!(ctx::_CodegenCtx, args::Vector{HloVal}, ops::Vector{HloOp})
    for a in args
        ctx.val_specs[a.id] = a.spec
    end
    for op in ops
        for r in op.results
            ctx.val_specs[r.id] = r.spec
        end
        for reg in op.regions
            _register_specs!(ctx, reg.args, HloOp[x for x in reg.ops])
        end
    end
end

function _emit_ops!(io::IO, ctx::_CodegenCtx, ops::Vector{HloOp}, indent::String = "    ")
    for op in ops
        _emit_op!(io, ctx, op, indent)
    end
end

const _UNARY_OPS = Set([
    "stablehlo.negate", "stablehlo.abs", "stablehlo.exponential", "stablehlo.exponential_minus_one",
    "stablehlo.log", "stablehlo.log_plus_one", "stablehlo.sqrt", "stablehlo.rsqrt", "stablehlo.cbrt",
    "stablehlo.tanh", "stablehlo.logistic", "stablehlo.sine", "stablehlo.cosine", "stablehlo.tan",
    "stablehlo.floor", "stablehlo.ceil", "stablehlo.round_nearest_even", "stablehlo.round_nearest_afz",
    "stablehlo.sign", "stablehlo.not", "stablehlo.is_finite", "stablehlo.clz", "stablehlo.popcnt",
    "stablehlo.convert", "stablehlo.bitcast_convert", "stablehlo.copy", "stablehlo.optimization_barrier",
])

const _BINARY_OPS = Set([
    "stablehlo.add", "stablehlo.subtract", "stablehlo.multiply", "stablehlo.divide",
    "stablehlo.remainder", "stablehlo.power", "stablehlo.maximum", "stablehlo.minimum",
    "stablehlo.atan2", "stablehlo.and", "stablehlo.or", "stablehlo.xor",
    "stablehlo.shift_left", "stablehlo.shift_right_logical", "stablehlo.shift_right_arithmetic",
])

function _emit_op!(io::IO, ctx::_CodegenCtx, op::HloOp, ind::String)
    nm = op.name

    # ---- Constants ----
    if nm == "stablehlo.constant"
        res = op.results[1]
        info = op.attrs[:value]
        T = res.spec.eltype
        N = res.spec.len
        out = _vname(res.id)
        if info.is_splat && N <= 4
            println(io, ind, "local $out = $(_type_str(T))[", join(fill(_lit_scalar(info.splat), N), ", "), "]")
        elseif info.is_splat
            println(io, ind, "local $out = fill($(_lit_scalar(info.splat)), $N)")
        else
            ctx.const_data[res.id] = info.data
            cn = _add_const!(ctx, info.data, "C")
            ctx.const_sym_of[res.id] = cn
            println(io, ind, "local $out = $cn")
        end
        return
    end

    # ---- Iota ----
    if nm == "stablehlo.iota"
        res = op.results[1]
        T = res.spec.eltype
        dims = res.spec.mlir_shape
        dim = Int(op.attrs[:iota_dimension]) # 0-based
        N = res.spec.len
        out = _vname(res.id)
        st = _rm_strides(dims)
        inner_stride = st[dim + 1]
        dim_size = dims[dim + 1]
        println(io, ind, "local $out = Vector{$(_type_str(T))}(undef, $N)")
        println(io, ind, "@inbounds for _i in 0:$(N - 1)")
        println(io, ind, "    $out[_i + 1] = $(_type_str(T))(div(_i, $inner_stride) % $dim_size)")
        println(io, ind, "end")
        return
    end

    # ---- Unary Elementwise ----
    if nm in _UNARY_OPS
        res = op.results[1]
        in_id = op.operands[1]
        in_spec = ctx.val_specs[in_id]
        outT = res.spec.eltype
        N = res.spec.len
        out = _vname(res.id)
        inp = _vname(in_id)
        if nm == "stablehlo.optimization_barrier"
            # Can have multiple operands/results
            for (k, r) in enumerate(op.results)
                println(io, ind, "local $(_vname(r.id)) = $(_vname(op.operands[k]))")
            end
            return
        end
        if nm == "stablehlo.bitcast_convert" && in_spec.eltype === outT
            println(io, ind, "local $out = $inp")
            return
        end
        _uprim = (in_spec.eltype === Float32 && outT === Float32) ? (
            nm == "stablehlo.tanh" ? :tanh_f32 :
            nm == "stablehlo.sqrt" ? :sqrt_f32 :
            nm == "stablehlo.exponential" ? :exp_f32 :
            nm == "stablehlo.sine" ? :sin_f32 :
            nm == "stablehlo.cosine" ? :cos_f32 :
            nm == "stablehlo.negate" ? :neg_f32 :
            nothing
        ) : nothing
        if _uprim !== nothing
            push!(ctx.used_prims, _uprim)
            println(io, ind, "local $out = _wt_$(_uprim)($inp)")
        else
            println(io, ind, "local $out = Vector{$(_type_str(outT))}(undef, $N)")
            println(io, ind, "@inbounds for _i in 1:$N")
            println(io, ind, "    local _x = $inp[_i]")
            println(io, ind, "    $out[_i] = ", _unary_expr(nm, "_x", in_spec.eltype, outT))
            println(io, ind, "end")
        end
        return
    end

    # ---- Binary Elementwise ----
    if nm in _BINARY_OPS
        res = op.results[1]
        a_id, b_id = op.operands[1], op.operands[2]
        outT = res.spec.eltype
        N = res.spec.len
        out = _vname(res.id)
        va, vb = _vname(a_id), _vname(b_id)
        _bprim = (outT === Float32 && ctx.val_specs[a_id].eltype === Float32 && ctx.val_specs[b_id].eltype === Float32) ? (
            nm == "stablehlo.add" ? :add_f32 :
            nm == "stablehlo.subtract" ? :sub_f32 :
            nm == "stablehlo.multiply" ? :mul_f32 :
            nm == "stablehlo.divide" ? :div_f32 :
            nothing
        ) : nothing
        if _bprim !== nothing
            push!(ctx.used_prims, _bprim)
            println(io, ind, "local $out = _wt_$(_bprim)($va, $vb)")
        else
            println(io, ind, "local $out = Vector{$(_type_str(outT))}(undef, $N)")
            println(io, ind, "@inbounds for _i in 1:$N")
            println(io, ind, "    $out[_i] = ", _binary_expr(nm, "$va[_i]", "$vb[_i]", outT))
            println(io, ind, "end")
        end
        return
    end

    # ---- Compare ----
    if nm == "stablehlo.compare"
        res = op.results[1]
        a_id, b_id = op.operands[1], op.operands[2]
        dir = op.attrs[:comparison_direction]::Symbol
        N = res.spec.len
        out = _vname(res.id)
        va, vb = _vname(a_id), _vname(b_id)
        println(io, ind, "local $out = Vector{Bool}(undef, $N)")
        println(io, ind, "@inbounds for _i in 1:$N")
        println(io, ind, "    $out[_i] = ", _compare_expr(dir, "$va[_i]", "$vb[_i]"))
        println(io, ind, "end")
        return
    end

    # ---- Select ----
    if nm == "stablehlo.select"
        res = op.results[1]
        c_id, t_id, f_id = op.operands[1], op.operands[2], op.operands[3]
        c_spec = ctx.val_specs[c_id]
        outT = res.spec.eltype
        N = res.spec.len
        out = _vname(res.id)
        vc, vt, vf = _vname(c_id), _vname(t_id), _vname(f_id)
        c_idx = c_spec.len == 1 ? "1" : "_i"
        println(io, ind, "local $out = Vector{$(_type_str(outT))}(undef, $N)")
        println(io, ind, "@inbounds for _i in 1:$N")
        println(io, ind, "    $out[_i] = ifelse($vc[$c_idx], $vt[_i], $vf[_i])")
        println(io, ind, "end")
        return
    end

    # ---- Clamp ----
    if nm == "stablehlo.clamp"
        res = op.results[1]
        lo_id, x_id, hi_id = op.operands[1], op.operands[2], op.operands[3]
        lo_idx = ctx.val_specs[lo_id].len == 1 ? "1" : "_i"
        hi_idx = ctx.val_specs[hi_id].len == 1 ? "1" : "_i"
        outT = res.spec.eltype
        N = res.spec.len
        out = _vname(res.id)
        vlo, vx, vhi = _vname(lo_id), _vname(x_id), _vname(hi_id)
        println(io, ind, "local $out = Vector{$(_type_str(outT))}(undef, $N)")
        println(io, ind, "@inbounds for _i in 1:$N")
        println(io, ind, "    local _v = $vx[_i]")
        println(io, ind, "    local _l = $vlo[$lo_idx]")
        println(io, ind, "    local _h = $vhi[$hi_idx]")
        println(io, ind, "    $out[_i] = ifelse(_v < _l, _l, ifelse(_v > _h, _h, _v))")
        println(io, ind, "end")
        return
    end

    # ---- Reshape (Zero-copy in flat row-major layout!) ----
    if nm == "stablehlo.reshape"
        res = op.results[1]
        in_id = op.operands[1]
        if haskey(ctx.const_data, in_id)
            ctx.const_data[res.id] = ctx.const_data[in_id]
        end
        println(io, ind, "local $(_vname(res.id)) = $(_vname(in_id))")
        return
    end

    # ---- Broadcast In Dim ----
    if nm == "stablehlo.broadcast_in_dim"
        res = op.results[1]
        in_id = op.operands[1]
        in_spec = ctx.val_specs[in_id]
        out_dims = res.spec.mlir_shape
        in_dims = in_spec.mlir_shape
        bdims = Int.(op.attrs[:broadcast_dimensions]) # 0-based
        outT = res.spec.eltype
        N = res.spec.len
        out = _vname(res.id)
        inp = _vname(in_id)
        if in_spec.len == 1
            println(io, ind, "local $out = fill($inp[1], $N)")
            return
        end
        if in_dims == out_dims && bdims == collect(0:(length(out_dims) - 1))
            println(io, ind, "local $out = $inp")
            return
        end
        in_st = _rm_strides(in_dims)
        out_st = _rm_strides(out_dims)
        # Map each output dim d (0-based) to its contribution to input linear index
        terms = String[]
        for (in_d_1, out_d_0) in enumerate(bdims)
            in_dims[in_d_1] == 1 && continue
            ost = out_st[out_d_0 + 1]
            od = out_dims[out_d_0 + 1]
            ist = in_st[in_d_1]
            coord = ost == 1 ? "(_i % $od)" : "(div(_i, $ost) % $od)"
            push!(terms, ist == 1 ? coord : "($coord * $ist)")
        end
        src_expr = isempty(terms) ? "1" : "(" * join(terms, " + ") * " + 1)"
        println(io, ind, "local $out = Vector{$(_type_str(outT))}(undef, $N)")
        println(io, ind, "@inbounds for _i in 0:$(N - 1)")
        println(io, ind, "    $out[_i + 1] = $inp[$src_expr]")
        println(io, ind, "end")
        return
    end

    # ---- Transpose ----
    if nm == "stablehlo.transpose"
        res = op.results[1]
        in_id = op.operands[1]
        in_spec = ctx.val_specs[in_id]
        perm = Int.(op.attrs[:permutation]) # 0-based: out[d] = in[perm[d]]
        in_dims = in_spec.mlir_shape
        out_dims = res.spec.mlir_shape
        outT = res.spec.eltype
        N = res.spec.len
        out = _vname(res.id)
        inp = _vname(in_id)
        if perm == collect(0:(length(in_dims) - 1)) || N <= 1
            println(io, ind, "local $out = $inp")
            return
        end
        in_st = _rm_strides(in_dims)
        out_st = _rm_strides(out_dims)
        # out dim d corresponds to in dim perm[d]
        terms = String[]
        for d in 1:length(out_dims)
            out_dims[d] == 1 && continue
            ost = out_st[d]
            od = out_dims[d]
            ist = in_st[perm[d] + 1]
            coord = ost == 1 ? "(_i % $od)" : "(div(_i, $ost) % $od)"
            push!(terms, ist == 1 ? coord : "($coord * $ist)")
        end
        src_expr = isempty(terms) ? "1" : "(" * join(terms, " + ") * " + 1)"
        println(io, ind, "local $out = Vector{$(_type_str(outT))}(undef, $N)")
        println(io, ind, "@inbounds for _i in 0:$(N - 1)")
        println(io, ind, "    $out[_i + 1] = $inp[$src_expr]")
        println(io, ind, "end")
        return
    end

    # ---- Slice ----
    if nm == "stablehlo.slice"
        res = op.results[1]
        in_id = op.operands[1]
        in_dims = ctx.val_specs[in_id].mlir_shape
        out_dims = res.spec.mlir_shape
        starts = Int.(op.attrs[:start_indices])
        strides = Int.(op.attrs[:strides])
        outT = res.spec.eltype
        N = res.spec.len
        out = _vname(res.id)
        inp = _vname(in_id)
        in_st = _rm_strides(in_dims)
        out_st = _rm_strides(out_dims)
        terms = String[]
        for d in 1:length(out_dims)
            ost = out_st[d]
            od = out_dims[d]
            ist = in_st[d]
            coord = od == 1 ? "0" : (ost == 1 ? "(_i % $od)" : "(div(_i, $ost) % $od)")
            in_coord = strides[d] == 1 ? (starts[d] == 0 ? coord : "($(starts[d]) + $coord)") : "($(starts[d]) + $coord * $(strides[d]))"
            push!(terms, ist == 1 ? in_coord : "($in_coord * $ist)")
        end
        src_expr = isempty(terms) ? "1" : "(" * join(terms, " + ") * " + 1)"
        println(io, ind, "local $out = Vector{$(_type_str(outT))}(undef, $N)")
        println(io, ind, "@inbounds for _i in 0:$(N - 1)")
        println(io, ind, "    $out[_i + 1] = $inp[$src_expr]")
        println(io, ind, "end")
        return
    end

    # ---- Dynamic Slice ----
    if nm == "stablehlo.dynamic_slice"
        res = op.results[1]
        in_id = op.operands[1]
        in_dims = ctx.val_specs[in_id].mlir_shape
        out_dims = res.spec.mlir_shape
        slice_sizes = Int.(op.attrs[:slice_sizes])
        outT = res.spec.eltype
        N = res.spec.len
        out = _vname(res.id)
        inp = _vname(in_id)
        in_st = _rm_strides(in_dims)
        out_st = _rm_strides(out_dims)
        r = length(in_dims)
        start_vars = String[]
        for d in 1:r
            sv = _fresh(ctx, "ds")
            max_start = in_dims[d] - slice_sizes[d]
            raw_s = "Int($(_vname(op.operands[1 + d]))[1])"
            println(io, ind, "local $sv = ifelse($raw_s < 0, 0, ifelse($raw_s > $max_start, $max_start, $raw_s))")
            push!(start_vars, sv)
        end
        terms = String[]
        for d in 1:r
            ost = out_st[d]
            od = out_dims[d]
            ist = in_st[d]
            coord = od == 1 ? "0" : (ost == 1 ? "(_i % $od)" : "(div(_i, $ost) % $od)")
            in_coord = "($(start_vars[d]) + $coord)"
            push!(terms, ist == 1 ? in_coord : "($in_coord * $ist)")
        end
        src_expr = isempty(terms) ? "1" : "(" * join(terms, " + ") * " + 1)"
        println(io, ind, "local $out = Vector{$(_type_str(outT))}(undef, $N)")
        println(io, ind, "@inbounds for _i in 0:$(N - 1)")
        println(io, ind, "    $out[_i + 1] = $inp[$src_expr]")
        println(io, ind, "end")
        return
    end

    # ---- Dynamic Update Slice ----
    if nm == "stablehlo.dynamic_update_slice"
        res = op.results[1]
        in_id = op.operands[1]
        upd_id = op.operands[2]
        in_dims = ctx.val_specs[in_id].mlir_shape
        upd_dims = ctx.val_specs[upd_id].mlir_shape
        outT = res.spec.eltype
        N = res.spec.len
        Nu = ctx.val_specs[upd_id].len
        out = _vname(res.id)
        inp = _vname(in_id)
        upd = _vname(upd_id)
        in_st = _rm_strides(in_dims)
        upd_st = _rm_strides(upd_dims)
        r = length(in_dims)
        println(io, ind, "local $out = copy($inp)")
        start_vars = String[]
        for d in 1:r
            sv = _fresh(ctx, "dus")
            max_start = in_dims[d] - upd_dims[d]
            raw_s = "Int($(_vname(op.operands[2 + d]))[1])"
            println(io, ind, "local $sv = ifelse($raw_s < 0, 0, ifelse($raw_s > $max_start, $max_start, $raw_s))")
            push!(start_vars, sv)
        end
        terms = String[]
        for d in 1:r
            ust = upd_st[d]
            ud = upd_dims[d]
            ist = in_st[d]
            coord = ud == 1 ? "0" : (ust == 1 ? "(_i % $ud)" : "(div(_i, $ust) % $ud)")
            dst_coord = "($(start_vars[d]) + $coord)"
            push!(terms, ist == 1 ? dst_coord : "($dst_coord * $ist)")
        end
        dst_expr = isempty(terms) ? "1" : "(" * join(terms, " + ") * " + 1)"
        println(io, ind, "@inbounds for _i in 0:$(Nu - 1)")
        println(io, ind, "    $out[$dst_expr] = $upd[_i + 1]")
        println(io, ind, "end")
        return
    end

    # ---- Concatenate ----
    if nm == "stablehlo.concatenate"
        res = op.results[1]
        dim = Int(op.attrs[:dimension]) # 0-based
        out_dims = res.spec.mlir_shape
        outT = res.spec.eltype
        N = res.spec.len
        out = _vname(res.id)
        outer = dim == 0 ? 1 : prod(out_dims[1:dim])
        inner = (dim + 1 == length(out_dims)) ? 1 : prod(out_dims[(dim + 2):end])
        out_cat = out_dims[dim + 1]
        println(io, ind, "local $out = Vector{$(_type_str(outT))}(undef, $N)")
        offset = 0
        for op_id in op.operands
            op_dims = ctx.val_specs[op_id].mlir_shape
            c_len = op_dims[dim + 1]
            src = _vname(op_id)
            block = c_len * inner
            out_stride = out_cat * inner
            dst_off = offset * inner
            println(io, ind, "@inbounds for _o in 0:$(outer - 1)")
            println(io, ind, "    local _sb = _o * $block")
            println(io, ind, "    local _db = _o * $out_stride + $dst_off")
            println(io, ind, "    for _k in 1:$block")
            println(io, ind, "        $out[_db + _k] = $src[_sb + _k]")
            println(io, ind, "    end")
            println(io, ind, "end")
            offset += c_len
        end
        return
    end

    # ---- Reverse ----
    if nm == "stablehlo.reverse"
        res = op.results[1]
        in_id = op.operands[1]
        rev_dims = Set(Int.(op.attrs[:dimensions])) # 0-based
        dims = res.spec.mlir_shape
        outT = res.spec.eltype
        N = res.spec.len
        out = _vname(res.id)
        inp = _vname(in_id)
        st = _rm_strides(dims)
        terms = String[]
        for d in 1:length(dims)
            od = dims[d]
            ost = st[d]
            coord = ost == 1 ? "(_i % $od)" : "(div(_i, $ost) % $od)"
            c = ((d - 1) in rev_dims) ? "($(od - 1) - $coord)" : coord
            push!(terms, ost == 1 ? c : "($c * $ost)")
        end
        src_expr = isempty(terms) ? "1" : "(" * join(terms, " + ") * " + 1)"
        println(io, ind, "local $out = Vector{$(_type_str(outT))}(undef, $N)")
        println(io, ind, "@inbounds for _i in 0:$(N - 1)")
        println(io, ind, "    $out[_i + 1] = $inp[$src_expr]")
        println(io, ind, "end")
        return
    end

    # ---- Pad ----
    if nm == "stablehlo.pad"
        res = op.results[1]
        in_id, pad_id = op.operands[1], op.operands[2]
        in_dims = ctx.val_specs[in_id].mlir_shape
        out_dims = res.spec.mlir_shape
        low = Int.(op.attrs[:edge_padding_low])
        interior = Int.(op.attrs[:interior_padding])
        outT = res.spec.eltype
        N = res.spec.len
        Nin = ctx.val_specs[in_id].len
        out = _vname(res.id)
        inp = _vname(in_id)
        pv = _vname(pad_id)
        in_st = _rm_strides(in_dims)
        out_st = _rm_strides(out_dims)
        r = length(in_dims)
        println(io, ind, "local $out = fill($pv[1], $N)")
        if Nin > 0
            println(io, ind, "@inbounds for _i in 0:$(Nin - 1)")
            conds = String[]
            terms = String[]
            for d in 1:r
                ist = in_st[d]
                idim = in_dims[d]
                ost = out_st[d]
                odim = out_dims[d]
                coord = ist == 1 ? "(_i % $idim)" : "(div(_i, $ist) % $idim)"
                step = interior[d] + 1
                oc = _fresh(ctx, "pc")
                println(io, ind, "    local $oc = $(low[d]) + $coord * $step")
                push!(conds, "(0 <= $oc && $oc < $odim)")
                push!(terms, ost == 1 ? oc : "($oc * $ost)")
            end
            dst_expr = isempty(terms) ? "1" : "(" * join(terms, " + ") * " + 1)"
            if isempty(conds)
                println(io, ind, "    $out[$dst_expr] = $inp[_i + 1]")
            else
                println(io, ind, "    if ", join(conds, " && "))
                println(io, ind, "        $out[$dst_expr] = $inp[_i + 1]")
                println(io, ind, "    end")
            end
            println(io, ind, "end")
        end
        return
    end

    # ---- Dot General (Fast 2D / Batched SIMD128 + General N-D Fallback) ----
    if nm == "stablehlo.dot_general"
        _emit_dot_general!(io, ctx, op, ind)
        return
    end

    # ---- Convolution (General N-D Forward + Backward Dilated/Reversed + SIMD128 Fast Path) ----
    if nm == "stablehlo.convolution"
        _emit_convolution!(io, ctx, op, ind)
        return
    end

    # ---- Reduce (Single & Multi-operand, Arbitrary Dimensions & Nested Reducer Region) ----
    if nm == "stablehlo.reduce"
        _emit_reduce!(io, ctx, op, ind)
        return
    end

    # ---- Reduce Window (MaxPool, MeanPool, SumPool, General Dilated Windowed Reduction) ----
    if nm == "stablehlo.reduce_window"
        _emit_reduce_window!(io, ctx, op, ind)
        return
    end

    # ---- Select and Scatter (Enzyme Reverse-Mode AD through MaxPool!) ----
    if nm == "stablehlo.select_and_scatter"
        _emit_select_and_scatter!(io, ctx, op, ind)
        return
    end

    # ---- Gather ----
    if nm == "stablehlo.gather"
        _emit_gather!(io, ctx, op, ind)
        return
    end

    # ---- Scatter ----
    if nm == "stablehlo.scatter"
        _emit_scatter!(io, ctx, op, ind)
        return
    end

    # ---- Control Flow: If ----
    if nm == "stablehlo.if"
        cond_var = _vname(op.operands[1])
        true_reg = op.regions[1]
        false_reg = op.regions[2]
        for r in op.results
            println(io, ind, "local $(_vname(r.id)) = Vector{$(_type_str(r.spec.eltype))}(undef, $(r.spec.len))")
        end
        println(io, ind, "if $cond_var[1]")
        _emit_ops!(io, ctx, HloOp[x for x in true_reg.ops], ind * "    ")
        for (k, r) in enumerate(op.results)
            println(io, ind, "    $(_vname(r.id)) = $(_vname(true_reg.returns[k]))")
        end
        println(io, ind, "else")
        _emit_ops!(io, ctx, HloOp[x for x in false_reg.ops], ind * "    ")
        for (k, r) in enumerate(op.results)
            println(io, ind, "    $(_vname(r.id)) = $(_vname(false_reg.returns[k]))")
        end
        println(io, ind, "end")
        return
    end

    # ---- Control Flow: While (RNN Recurrence & Loops!) ----
    if nm == "stablehlo.while"
        cond_reg = op.regions[1]
        body_reg = op.regions[2]
        state_vars = String[]
        for (k, op_id) in enumerate(op.operands)
            sv = _fresh(ctx, "ws")
            println(io, ind, "local $sv = $(_vname(op_id))")
            push!(state_vars, sv)
        end
        println(io, ind, "while true")
        for (k, a) in enumerate(cond_reg.args)
            println(io, ind, "    local $(_vname(a.id)) = $(state_vars[k])")
        end
        _emit_ops!(io, ctx, HloOp[x for x in cond_reg.ops], ind * "    ")
        println(io, ind, "    $(_vname(cond_reg.returns[1]))[1] || break")
        for (k, a) in enumerate(body_reg.args)
            println(io, ind, "    local $(_vname(a.id)) = $(state_vars[k])")
        end
        _emit_ops!(io, ctx, HloOp[x for x in body_reg.ops], ind * "    ")
        for (k, ret_id) in enumerate(body_reg.returns)
            println(io, ind, "    $(state_vars[k]) = $(_vname(ret_id))")
        end
        println(io, ind, "end")
        for (k, r) in enumerate(op.results)
            println(io, ind, "local $(_vname(r.id)) = $(state_vars[k])")
        end
        return
    end

    # ---- Control Flow: Case ----
    if nm == "stablehlo.case"
        idx_var = _vname(op.operands[1])
        for r in op.results
            println(io, ind, "local $(_vname(r.id)) = Vector{$(_type_str(r.spec.eltype))}(undef, $(r.spec.len))")
        end
        nreg = length(op.regions)
        for (ri, reg) in enumerate(op.regions)
            kw = ri == 1 ? "if" : (ri == nreg ? "else" : "elseif")
            if ri < nreg
                println(io, ind, "$kw Int($idx_var[1]) == $(ri - 1)")
            else
                println(io, ind, "else")
            end
            _emit_ops!(io, ctx, HloOp[x for x in reg.ops], ind * "    ")
            for (k, r) in enumerate(op.results)
                println(io, ind, "    $(_vname(r.id)) = $(_vname(reg.returns[k]))")
            end
        end
        println(io, ind, "end")
        return
    end

    # ---- Func Call ----
    if nm == "func.call"
        callee = op.attrs[:callee]::String
        jfn = ctx.helper_map[callee]
        arg_str = join([_vname(id) for id in op.operands], ", ")
        if length(op.results) == 1
            println(io, ind, "local $(_vname(op.results[1].id)) = $jfn($arg_str)")
        elseif isempty(op.results)
            println(io, ind, "$jfn($arg_str)")
        else
            lhs = join([_vname(r.id) for r in op.results], ", ")
            println(io, ind, "local ($lhs) = $jfn($arg_str)")
        end
        return
    end

    error("WasmTargetReactantExt: unsupported StableHLO op `$nm`")
end

# ---- Dot General (2D/Batched SIMD128 + General N-D) ---------------------------------------------

function _emit_dot_general!(io::IO, ctx::_CodegenCtx, op::HloOp, ind::String)
    res = op.results[1]
    lhs_id, rhs_id = op.operands[1], op.operands[2]
    lhs_spec = ctx.val_specs[lhs_id]
    rhs_spec = ctx.val_specs[rhs_id]
    dn = op.attrs[:dot_dimension_numbers]
    lb, rb = dn.lhs_batch, dn.rhs_batch
    lc, rc = dn.lhs_contract, dn.rhs_contract

    l_dims = lhs_spec.mlir_shape
    r_dims = rhs_spec.mlir_shape
    outT = res.spec.eltype
    out = _vname(res.id)
    vl, vr = _vname(lhs_id), _vname(rhs_id)

    l_free = [d for d in 0:(length(l_dims) - 1) if !(d in lb) && !(d in lc)]
    r_free = [d for d in 0:(length(r_dims) - 1) if !(d in rb) && !(d in rc)]

    # Fast Path: 2D Float32 Matrix Multiply with WasmV128 SIMD128 4-wide microkernel!
    if ctx.backend === :wasm_simd && outT === Float32 &&
       lhs_spec.eltype === Float32 && rhs_spec.eltype === Float32 &&
       isempty(lb) && length(l_dims) == 2 && length(r_dims) == 2 &&
       length(lc) == 1 && length(rc) == 1
        l_c = lc[1]; l_m = l_free[1]
        r_c = rc[1]; r_n = r_free[1]
        M = l_dims[l_m + 1]
        K = l_dims[l_c + 1]
        N = r_dims[r_n + 1]
        if K >= 4
            Kv = cld(K, 4)
            l_trans = (l_c == 0) # true if K is dim 0 (needs transpose so K is contiguous)
            r_trans = (r_c == 0) # true if K is dim 0 (needs transpose so K is contiguous per col N)

            # Check if LHS or RHS is compile-time constant / baked -> pre-pack into const Vector{WasmV128}!
            a_pack = _fresh(ctx, "ap")
            b_pack = _fresh(ctx, "bp")

            if haskey(ctx.const_data, lhs_id)
                key = (lhs_id, l_trans)
                cn = get!(ctx.simd_packed_consts, key) do
                    _add_const!(ctx, _pack_f32_rows_v128(Vector{Float32}(ctx.const_data[lhs_id]), M, K, l_trans), "V")
                end
                println(io, ind, "local $a_pack = $cn")
            else
                pfn = l_trans ? :pack_v128_t : :pack_v128
                push!(ctx.used_prims, pfn)
                println(io, ind, "local $a_pack = _wt_$(pfn)($vl, $M, $K)")
            end

            if haskey(ctx.const_data, rhs_id)
                key = (rhs_id, r_trans)
                cn = get!(ctx.simd_packed_consts, key) do
                    _add_const!(ctx, _pack_f32_rows_v128(Vector{Float32}(ctx.const_data[rhs_id]), N, K, r_trans), "V")
                end
                println(io, ind, "local $b_pack = $cn")
            else
                pfn = r_trans ? :pack_v128_t : :pack_v128
                push!(ctx.used_prims, pfn)
                println(io, ind, "local $b_pack = _wt_$(pfn)($vr, $N, $K)")
            end

            push!(ctx.used_prims, :gemm_v128)
            println(io, ind, "local $out = _wt_gemm_v128($a_pack, $b_pack, $M, $N, $Kv)")
            return
        end
    end

    # General N-D dot_general (supports arbitrary batch dims, arbitrary free dims, arbitrary contracting dims!)
    batch_dims = Int[l_dims[d + 1] for d in lb]
    lfree_dims = Int[l_dims[d + 1] for d in l_free]
    rfree_dims = Int[r_dims[d + 1] for d in r_free]
    contr_dims = Int[l_dims[d + 1] for d in lc]

    B = isempty(batch_dims) ? 1 : prod(batch_dims)
    M = isempty(lfree_dims) ? 1 : prod(lfree_dims)
    N = isempty(rfree_dims) ? 1 : prod(rfree_dims)
    K = isempty(contr_dims) ? 1 : prod(contr_dims)

    l_st = _rm_strides(l_dims)
    r_st = _rm_strides(r_dims)

    function _coord_sum(idx_var::String, sub_dims::Vector{Int}, orig_dims::Vector{Int}, orig_st::Vector{Int})::String
        isempty(sub_dims) && return "0"
        sst = _rm_strides(sub_dims)
        terms = String[]
        for (i, d0) in enumerate(orig_dims)
            sd = sub_dims[i]
            sd == 1 && continue
            coord = sst[i] == 1 ? "($idx_var % $sd)" : "(div($idx_var, $(sst[i])) % $sd)"
            ost = orig_st[d0 + 1]
            push!(terms, ost == 1 ? coord : "($coord * $ost)")
        end
        return isempty(terms) ? "0" : join(terms, " + ")
    end

    l_b_off = _coord_sum("_b", batch_dims, lb, l_st)
    r_b_off = _coord_sum("_b", batch_dims, rb, r_st)
    l_m_off = _coord_sum("_m", lfree_dims, l_free, l_st)
    r_n_off = _coord_sum("_n", rfree_dims, r_free, r_st)
    l_k_off = _coord_sum("_k", contr_dims, lc, l_st)
    r_k_off = _coord_sum("_k", contr_dims, rc, r_st)

    zlit = _lit_scalar(zero(outT))
    cast_l = lhs_spec.eltype === outT ? "$vl[_li]" : "$(_type_str(outT))($vl[_li])"
    cast_r = rhs_spec.eltype === outT ? "$vr[_ri]" : "$(_type_str(outT))($vr[_ri])"

    println(io, ind, "local $out = Vector{$(_type_str(outT))}(undef, $(res.spec.len))")
    println(io, ind, "@inbounds for _b in 0:$(B - 1)")
    println(io, ind, "    local _lbo = $l_b_off")
    println(io, ind, "    local _rbo = $r_b_off")
    println(io, ind, "    local _obo = _b * $(M * N)")
    println(io, ind, "    for _m in 0:$(M - 1)")
    println(io, ind, "        local _lmo = _lbo + $l_m_off")
    println(io, ind, "        local _omo = _obo + _m * $N")
    println(io, ind, "        for _n in 0:$(N - 1)")
    println(io, ind, "            local _rno = _rbo + $r_n_off")
    println(io, ind, "            local _acc = $zlit")
    println(io, ind, "            for _k in 0:$(K - 1)")
    println(io, ind, "                local _li = _lmo + $l_k_off + 1")
    println(io, ind, "                local _ri = _rno + $r_k_off + 1")
    println(io, ind, "                _acc += $cast_l * $cast_r")
    println(io, ind, "            end")
    println(io, ind, "            $out[_omo + _n + 1] = _acc")
    println(io, ind, "        end")
    println(io, ind, "    end")
    println(io, ind, "end")
end

function _emit_runtime_pack_v128!(io::IO, dst::String, src::String, R::Int, K::Int, transpose::Bool, ind::String)
    Kv = cld(K, 4)
    println(io, ind, "local $dst = Vector{WasmTarget.WasmV128}(undef, $(R * Kv))")
    println(io, ind, "@inbounds for _r in 0:$(R - 1)")
    println(io, ind, "    for _kv in 0:$(Kv - 1)")
    println(io, ind, "        local _k0 = _kv * 4")
    if !transpose
        println(io, ind, "        local _base = _r * $K + _k0")
        println(io, ind, "        local _a = _k0 < $K ? $src[_base + 1] : 0.0f0")
        println(io, ind, "        local _b = _k0 + 1 < $K ? $src[_base + 2] : 0.0f0")
        println(io, ind, "        local _c = _k0 + 2 < $K ? $src[_base + 3] : 0.0f0")
        println(io, ind, "        local _d = _k0 + 3 < $K ? $src[_base + 4] : 0.0f0")
    else
        println(io, ind, "        local _a = _k0 < $K ? $src[_k0 * $R + _r + 1] : 0.0f0")
        println(io, ind, "        local _b = _k0 + 1 < $K ? $src[(_k0 + 1) * $R + _r + 1] : 0.0f0")
        println(io, ind, "        local _c = _k0 + 2 < $K ? $src[(_k0 + 2) * $R + _r + 1] : 0.0f0")
        println(io, ind, "        local _d = _k0 + 3 < $K ? $src[(_k0 + 3) * $R + _r + 1] : 0.0f0")
    end
    println(io, ind, "        $dst[_r * $Kv + _kv + 1] = WasmTarget.wasm_f32x4(_a, _b, _c, _d)")
    println(io, ind, "    end")
    println(io, ind, "end")
end

# ---- Convolution (General 1D/2D/3D, Dilations, Reversals, Feature/Batch Groups) -----------------

function _emit_convolution!(io::IO, ctx::_CodegenCtx, op::HloOp, ind::String)
    res = op.results[1]
    lhs_id, rhs_id = op.operands[1], op.operands[2]
    l_dims = ctx.val_specs[lhs_id].mlir_shape
    r_dims = ctx.val_specs[rhs_id].mlir_shape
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
        for d in 1:nd
            pad_lo[d] = Int(pdata[2 * d - 1])
        end
    end

    l_st = _rm_strides(l_dims)
    r_st = _rm_strides(r_dims)
    o_st = _rm_strides(o_dims)

    B_out = o_dims[cd.out_batch + 1]
    C_out = o_dims[cd.out_feat + 1]
    C_in_total = l_dims[cd.in_feat + 1]
    C_in_group = div(C_in_total, fg)
    C_out_per_fg = div(C_out, fg)
    C_out_per_bg = div(C_out, bg)
    B_in_per_bg = div(l_dims[cd.in_batch + 1], bg)

    outT = res.spec.eltype
    out = _vname(res.id)
    vl, vr = _vname(lhs_id), _vname(rhs_id)
    zlit = _lit_scalar(zero(outT))

    println(io, ind, "local $out = Vector{$(_type_str(outT))}(undef, $(res.spec.len))")
    println(io, ind, "@inbounds for _ob in 0:$(B_out - 1)")
    println(io, ind, "    for _oc in 0:$(C_out - 1)")
    if fg > 1
        println(io, ind, "        local _fg_idx = div(_oc, $C_out_per_fg)")
        println(io, ind, "        local _ic_start = _fg_idx * $C_in_group")
    else
        println(io, ind, "        local _ic_start = 0")
    end
    if bg > 1
        println(io, ind, "        local _bg_idx = div(_oc, $C_out_per_bg)")
        println(io, ind, "        local _ib = _ob + _bg_idx * $B_in_per_bg")
    else
        println(io, ind, "        local _ib = _ob")
    end
    println(io, ind, "        local _l_b = _ib * $(l_st[cd.in_batch + 1])")
    println(io, ind, "        local _r_oc = _oc * $(r_st[cd.k_out_feat + 1])")
    println(io, ind, "        local _o_bc = _ob * $(o_st[cd.out_batch + 1]) + _oc * $(o_st[cd.out_feat + 1])")

    # Emit nested spatial output loops
    sp_ind = ind * "        "
    for d in 1:nd
        od = o_dims[cd.out_spatial[d] + 1]
        println(io, sp_ind, "for _os$d in 0:$(od - 1)")
        sp_ind *= "    "
    end
    println(io, sp_ind, "local _acc = $zlit")

    # Emit nested kernel spatial loops
    k_ind = sp_ind
    for d in 1:nd
        kd = r_dims[cd.k_spatial[d] + 1]
        in_d = l_dims[cd.in_spatial[d] + 1]
        println(io, k_ind, "for _ks$d in 0:$(kd - 1)")
        k_ind *= "    "
        k_eff = w_rev[d] ? "($(kd - 1) - _ks$d)" : "_ks$d"
        raw_in = "_os$d * $(w_strides[d]) + _ks$d * $(r_dil[d]) - $(pad_lo[d])"
        if l_dil[d] == 1
            println(io, k_ind, "local _is$d = $raw_in")
            println(io, k_ind, "(0 <= _is$d && _is$d < $in_d) || continue")
        else
            println(io, k_ind, "local _raw$d = $raw_in")
            println(io, k_ind, "(_raw$d >= 0 && (_raw$d % $(l_dil[d])) == 0) || continue")
            println(io, k_ind, "local _is$d = div(_raw$d, $(l_dil[d]))")
            println(io, k_ind, "_is$d < $in_d || continue")
        end
        println(io, k_ind, "local _ke$d = $k_eff")
    end

    l_sp_terms = join(["_is$d * $(l_st[cd.in_spatial[d] + 1])" for d in 1:nd], " + ")
    r_sp_terms = join(["_ke$d * $(r_st[cd.k_spatial[d] + 1])" for d in 1:nd], " + ")
    println(io, k_ind, "local _l_sp = _l_b + $(isempty(l_sp_terms) ? "0" : l_sp_terms)")
    println(io, k_ind, "local _r_sp = _r_oc + $(isempty(r_sp_terms) ? "0" : r_sp_terms)")
    println(io, k_ind, "for _ic in 0:$(C_in_group - 1)")
    println(io, k_ind, "    local _li = _l_sp + (_ic_start + _ic) * $(l_st[cd.in_feat + 1]) + 1")
    println(io, k_ind, "    local _ri = _r_sp + _ic * $(r_st[cd.k_in_feat + 1]) + 1")
    println(io, k_ind, "    _acc += $vl[_li] * $vr[_ri]")
    println(io, k_ind, "end")

    for d in nd:-1:1
        k_ind = k_ind[1:(end - 4)]
        println(io, k_ind, "end")
    end
    o_sp_terms = join(["_os$d * $(o_st[cd.out_spatial[d] + 1])" for d in 1:nd], " + ")
    println(io, sp_ind, "$out[_o_bc + $(isempty(o_sp_terms) ? "0" : o_sp_terms) + 1] = _acc")
    for d in nd:-1:1
        sp_ind = sp_ind[1:(end - 4)]
        println(io, sp_ind, "end")
    end
    println(io, ind, "    end")
    println(io, ind, "end")
end

# ---- Reduce -------------------------------------------------------------------------------------

function _emit_reduce!(io::IO, ctx::_CodegenCtx, op::HloOp, ind::String)
    n_inputs = div(length(op.operands), 2)
    in_ids = op.operands[1:n_inputs]
    init_ids = op.operands[(n_inputs + 1):end]
    red_dims = Set(Int.(op.attrs[:dimensions])) # 0-based
    reg = op.regions[1]

    in_dims = ctx.val_specs[in_ids[1]].mlir_shape
    out_dims = op.results[1].spec.mlir_shape
    r_in = length(in_dims)
    in_st = _rm_strides(in_dims)
    out_st = _rm_strides(out_dims)

    kept_dims = [d for d in 0:(r_in - 1) if !(d in red_dims)]
    r_list = sort!(collect(red_dims))
    r_sizes = Int[in_dims[d + 1] for d in r_list]
    R_len = isempty(r_sizes) ? 1 : prod(r_sizes)
    r_st = _rm_strides(r_sizes)

    N_out = op.results[1].spec.len
    for k in 1:n_inputs
        res = op.results[k]
        println(io, ind, "local $(_vname(res.id)) = Vector{$(_type_str(res.spec.eltype))}(undef, $N_out)")
    end

    # Precompute kept-dim mapping from _oi -> base input offset
    kept_terms = String[]
    for (o_pos, in_d0) in enumerate(kept_dims)
        od = out_dims[o_pos]
        od == 1 && continue
        ost = out_st[o_pos]
        ist = in_st[in_d0 + 1]
        coord = ost == 1 ? "(_oi % $od)" : "(div(_oi, $ost) % $od)"
        push!(kept_terms, ist == 1 ? coord : "($coord * $ist)")
    end
    kept_expr = isempty(kept_terms) ? "0" : join(kept_terms, " + ")

    red_terms = String[]
    for (r_pos, in_d0) in enumerate(r_list)
        rd = r_sizes[r_pos]
        rd == 1 && continue
        rst = r_st[r_pos]
        ist = in_st[in_d0 + 1]
        coord = rst == 1 ? "(_ri % $rd)" : "(div(_ri, $rst) % $rd)"
        push!(red_terms, ist == 1 ? coord : "($coord * $ist)")
    end
    red_expr = isempty(red_terms) ? "0" : join(red_terms, " + ")

    println(io, ind, "@inbounds for _oi in 0:$(N_out - 1)")
    println(io, ind, "    local _base = $kept_expr")
    acc_vars = String[]
    for k in 1:n_inputs
        av = _fresh(ctx, "acc")
        println(io, ind, "    local $av = $(_vname(init_ids[k]))[1]")
        push!(acc_vars, av)
    end
    println(io, ind, "    for _ri in 0:$(R_len - 1)")
    println(io, ind, "        local _idx = _base + $red_expr + 1")
    arg_exprs = String[acc_vars..., ["$(_vname(in_ids[k]))[_idx]" for k in 1:n_inputs]...]
    _emit_scalar_region_step!(io, ctx, reg, arg_exprs, acc_vars, ind * "        ")
    println(io, ind, "    end")
    for k in 1:n_inputs
        println(io, ind, "    $(_vname(op.results[k].id))[_oi + 1] = $(acc_vars[k])")
    end
    println(io, ind, "end")
end

# ---- Reduce Window (MaxPool, MeanPool, SumPool) -------------------------------------------------

function _emit_reduce_window!(io::IO, ctx::_CodegenCtx, op::HloOp, ind::String)
    n_inputs = div(length(op.operands), 2)
    in_ids = op.operands[1:n_inputs]
    init_ids = op.operands[(n_inputs + 1):end]
    reg = op.regions[1]

    in_dims = ctx.val_specs[in_ids[1]].mlir_shape
    out_dims = op.results[1].spec.mlir_shape
    nd = length(in_dims)
    win_dims = Int.(op.attrs[:window_dimensions])
    w_strides = haskey(op.attrs, :window_strides) ? Int.(op.attrs[:window_strides]) : ones(Int, nd)
    b_dil = haskey(op.attrs, :base_dilations) ? Int.(op.attrs[:base_dilations]) : ones(Int, nd)
    w_dil = haskey(op.attrs, :window_dilations) ? Int.(op.attrs[:window_dilations]) : ones(Int, nd)
    pad_lo = zeros(Int, nd)
    if haskey(op.attrs, :padding)
        pdata = op.attrs[:padding].data
        for d in 1:nd
            pad_lo[d] = Int(pdata[2 * d - 1])
        end
    end

    in_st = _rm_strides(in_dims)
    out_st = _rm_strides(out_dims)
    N_out = op.results[1].spec.len
    W_len = prod(win_dims)
    win_st = _rm_strides(win_dims)

    for k in 1:n_inputs
        res = op.results[k]
        println(io, ind, "local $(_vname(res.id)) = Vector{$(_type_str(res.spec.eltype))}(undef, $N_out)")
    end

    println(io, ind, "@inbounds for _oi in 0:$(N_out - 1)")
    for d in 1:nd
        od = out_dims[d]; ost = out_st[d]
        coord = od == 1 ? "0" : (ost == 1 ? "(_oi % $od)" : "(div(_oi, $ost) % $od)")
        println(io, ind, "    local _oc$d = $coord")
    end
    acc_vars = String[]
    for k in 1:n_inputs
        av = _fresh(ctx, "wacc")
        println(io, ind, "    local $av = $(_vname(init_ids[k]))[1]")
        push!(acc_vars, av)
    end
    println(io, ind, "    for _wi in 0:$(W_len - 1)")
    in_terms = String[]
    for d in 1:nd
        wd = win_dims[d]; wst = win_st[d]
        wcoord = wd == 1 ? "0" : (wst == 1 ? "(_wi % $wd)" : "(div(_wi, $wst) % $wd)")
        raw = "_oc$d * $(w_strides[d]) + $wcoord * $(w_dil[d]) - $(pad_lo[d])"
        if b_dil[d] == 1
            println(io, ind, "        local _ic$d = $raw")
            println(io, ind, "        (0 <= _ic$d && _ic$d < $(in_dims[d])) || continue")
        else
            println(io, ind, "        local _rw$d = $raw")
            println(io, ind, "        (_rw$d >= 0 && (_rw$d % $(b_dil[d])) == 0) || continue")
            println(io, ind, "        local _ic$d = div(_rw$d, $(b_dil[d]))")
            println(io, ind, "        _ic$d < $(in_dims[d]) || continue")
        end
        push!(in_terms, in_st[d] == 1 ? "_ic$d" : "(_ic$d * $(in_st[d]))")
    end
    in_idx = isempty(in_terms) ? "1" : "(" * join(in_terms, " + ") * " + 1)"
    println(io, ind, "        local _idx = $in_idx")
    arg_exprs = String[acc_vars..., ["$(_vname(in_ids[k]))[_idx]" for k in 1:n_inputs]...]
    _emit_scalar_region_step!(io, ctx, reg, arg_exprs, acc_vars, ind * "        ")
    println(io, ind, "    end")
    for k in 1:n_inputs
        println(io, ind, "    $(_vname(op.results[k].id))[_oi + 1] = $(acc_vars[k])")
    end
    println(io, ind, "end")
end

# ---- Select and Scatter (MaxPool Backward Pass for Enzyme AD!) ----------------------------------

function _emit_select_and_scatter!(io::IO, ctx::_CodegenCtx, op::HloOp, ind::String)
    res = op.results[1]
    op_id, src_id, init_id = op.operands[1], op.operands[2], op.operands[3]
    sel_reg = op.regions[1]
    scat_reg = op.regions[2]

    in_dims = ctx.val_specs[op_id].mlir_shape
    src_dims = ctx.val_specs[src_id].mlir_shape
    nd = length(in_dims)
    win_dims = Int.(op.attrs[:window_dimensions])
    w_strides = haskey(op.attrs, :window_strides) ? Int.(op.attrs[:window_strides]) : ones(Int, nd)
    pad_lo = zeros(Int, nd)
    if haskey(op.attrs, :padding)
        pdata = op.attrs[:padding].data
        for d in 1:nd
            pad_lo[d] = Int(pdata[2 * d - 1])
        end
    end

    in_st = _rm_strides(in_dims)
    src_st = _rm_strides(src_dims)
    win_st = _rm_strides(win_dims)
    N_src = ctx.val_specs[src_id].len
    W_len = prod(win_dims)

    out = _vname(res.id)
    vop, vsrc, vinit = _vname(op_id), _vname(src_id), _vname(init_id)
    inT = ctx.val_specs[op_id].eltype

    println(io, ind, "local $out = fill($vinit[1], $(res.spec.len))")
    println(io, ind, "@inbounds for _si in 0:$(N_src - 1)")
    for d in 1:nd
        sd = src_dims[d]; sst = src_st[d]
        coord = sd == 1 ? "0" : (sst == 1 ? "(_si % $sd)" : "(div(_si, $sst) % $sd)")
        println(io, ind, "    local _sc$d = $coord")
    end
    println(io, ind, "    local _found = false")
    println(io, ind, "    local _best_val = $(_lit_scalar(zero(inT)))")
    println(io, ind, "    local _best_idx = 1")
    println(io, ind, "    for _wi in 0:$(W_len - 1)")
    in_terms = String[]
    for d in 1:nd
        wd = win_dims[d]; wst = win_st[d]
        wcoord = wd == 1 ? "0" : (wst == 1 ? "(_wi % $wd)" : "(div(_wi, $wst) % $wd)")
        println(io, ind, "        local _ic$d = _sc$d * $(w_strides[d]) + $wcoord - $(pad_lo[d])")
        println(io, ind, "        (0 <= _ic$d && _ic$d < $(in_dims[d])) || continue")
        push!(in_terms, in_st[d] == 1 ? "_ic$d" : "(_ic$d * $(in_st[d]))")
    end
    in_idx = isempty(in_terms) ? "1" : "(" * join(in_terms, " + ") * " + 1)"
    println(io, ind, "        local _idx = $in_idx")
    println(io, ind, "        local _cand = $vop[_idx]")
    println(io, ind, "        if !_found")
    println(io, ind, "            _found = true; _best_val = _cand; _best_idx = _idx")
    println(io, ind, "        else")
    sel_out = _fresh(ctx, "sel")
    println(io, ind, "            local $sel_out = false")
    _emit_scalar_region_step!(io, ctx, sel_reg, ["_best_val", "_cand"], [sel_out], ind * "            ")
    println(io, ind, "            if !$sel_out")
    println(io, ind, "                _best_val = _cand; _best_idx = _idx")
    println(io, ind, "            end")
    println(io, ind, "        end")
    println(io, ind, "    end")
    println(io, ind, "    if _found")
    upd_var = _fresh(ctx, "upd")
    println(io, ind, "        local $upd_var = $out[_best_idx]")
    _emit_scalar_region_step!(io, ctx, scat_reg, [upd_var, "$vsrc[_si + 1]"], [upd_var], ind * "        ")
    println(io, ind, "        $out[_best_idx] = $upd_var")
    println(io, ind, "    end")
    println(io, ind, "end")
end

# ---- Gather -------------------------------------------------------------------------------------

function _emit_gather!(io::IO, ctx::_CodegenCtx, op::HloOp, ind::String)
    res = op.results[1]
    op_id, si_id = op.operands[1], op.operands[2]
    gd = op.attrs[:dimension_numbers]
    slice_sizes = Int.(op.attrs[:slice_sizes])
    op_dims = ctx.val_specs[op_id].mlir_shape
    si_dims = ctx.val_specs[si_id].mlir_shape
    out_dims = res.spec.mlir_shape
    outT = res.spec.eltype
    N = res.spec.len
    out = _vname(res.id)
    vop, vsi = _vname(op_id), _vname(si_id)

    op_st = _rm_strides(op_dims)
    si_st = _rm_strides(si_dims)
    out_st = _rm_strides(out_dims)

    r_out = length(out_dims)
    r_op = length(op_dims)
    r_si = length(si_dims)
    offset_set = Set(gd.offset_dims)
    batch_dims = [d for d in 0:(r_out - 1) if !(d in offset_set)]
    non_collapsed = [d for d in 0:(r_op - 1) if !(d in gd.collapsed_slice_dims) && !(d in gd.operand_batching_dims)]

    # Map batch dim index -> start_indices dim (skipping index_vector_dim)
    si_batch_dims = [d for d in 0:(r_si - 1) if d != gd.index_vector_dim]

    println(io, ind, "local $out = Vector{$(_type_str(outT))}(undef, $N)")
    println(io, ind, "@inbounds for _oi in 0:$(N - 1)")
    for d in 0:(r_out - 1)
        od = out_dims[d + 1]; ost = out_st[d + 1]
        coord = od == 1 ? "0" : (ost == 1 ? "(_oi % $od)" : "(div(_oi, $ost) % $od)")
        println(io, ind, "    local _o$d = $coord")
    end
    # Compute base offset into start_indices
    si_terms = String[]
    for (bi, si_d) in enumerate(si_batch_dims)
        bd = batch_dims[bi]
        st_v = si_st[si_d + 1]
        push!(si_terms, st_v == 1 ? "_o$bd" : "(_o$bd * $st_v)")
    end
    si_base = isempty(si_terms) ? "0" : join(si_terms, " + ")
    println(io, ind, "    local _si_base = $si_base")

    # Initialize operand coords to 0
    for d in 0:(r_op - 1)
        println(io, ind, "    local _op$d = 0")
    end
    # Add start_index_map entries
    idx_vec_has_dim = gd.index_vector_dim < r_si
    idx_vec_stride = idx_vec_has_dim ? si_st[gd.index_vector_dim + 1] : 0
    for (k, op_d) in enumerate(gd.start_index_map)
        k0 = k - 1
        si_idx = idx_vec_has_dim ? "(_si_base + $(k0 * idx_vec_stride) + 1)" : "(_si_base + 1)"
        max_s = op_dims[op_d + 1] - slice_sizes[op_d + 1]
        rv = _fresh(ctx, "gi")
        println(io, ind, "    local $rv = Int($vsi[$si_idx])")
        println(io, ind, "    _op$op_d += ifelse($rv < 0, 0, ifelse($rv > $max_s, $max_s, $rv))")
    end
    # Add offset_dims entries
    for (k, out_d) in enumerate(gd.offset_dims)
        op_d = non_collapsed[k]
        println(io, ind, "    _op$op_d += _o$out_d")
    end
    # Add operand_batching_dims entries
    for (k, op_d) in enumerate(gd.operand_batching_dims)
        si_bd = gd.start_indices_batching_dims[k]
        pos = findfirst(==(si_bd), si_batch_dims)
        out_bd = batch_dims[pos]
        println(io, ind, "    _op$op_d += _o$out_bd")
    end
    op_terms = [op_st[d + 1] == 1 ? "_op$d" : "(_op$d * $(op_st[d + 1]))" for d in 0:(r_op - 1)]
    op_idx = isempty(op_terms) ? "1" : "(" * join(op_terms, " + ") * " + 1)"
    println(io, ind, "    $out[_oi + 1] = $vop[$op_idx]")
    println(io, ind, "end")
end

# ---- Scatter ------------------------------------------------------------------------------------

function _emit_scatter!(io::IO, ctx::_CodegenCtx, op::HloOp, ind::String)
    n_inputs = div(length(op.operands) - 1, 2)
    in_ids = op.operands[1:n_inputs]
    si_id = op.operands[n_inputs + 1]
    upd_ids = op.operands[(n_inputs + 2):end]
    sd = op.attrs[:scatter_dimension_numbers]
    reg = op.regions[1]

    in_dims = ctx.val_specs[in_ids[1]].mlir_shape
    si_dims = ctx.val_specs[si_id].mlir_shape
    upd_dims = ctx.val_specs[upd_ids[1]].mlir_shape

    in_st = _rm_strides(in_dims)
    si_st = _rm_strides(si_dims)
    upd_st = _rm_strides(upd_dims)

    r_in = length(in_dims)
    r_si = length(si_dims)
    r_upd = length(upd_dims)

    upd_win_set = Set(sd.update_window_dims)
    upd_scatter_dims = [d for d in 0:(r_upd - 1) if !(d in upd_win_set)]
    in_win_dims = [d for d in 0:(r_in - 1) if !(d in sd.inserted_window_dims) && !(d in sd.input_batching_dims)]
    si_batch_dims = [d for d in 0:(r_si - 1) if d != sd.index_vector_dim]

    for k in 1:n_inputs
        println(io, ind, "local $(_vname(op.results[k].id)) = copy($(_vname(in_ids[k])))")
    end

    N_upd = ctx.val_specs[upd_ids[1]].len
    vsi = _vname(si_id)
    idx_vec_has_dim = sd.index_vector_dim < r_si
    idx_vec_stride = idx_vec_has_dim ? si_st[sd.index_vector_dim + 1] : 0

    println(io, ind, "@inbounds for _ui in 0:$(N_upd - 1)")
    for d in 0:(r_upd - 1)
        ud = upd_dims[d + 1]; ust = upd_st[d + 1]
        coord = ud == 1 ? "0" : (ust == 1 ? "(_ui % $ud)" : "(div(_ui, $ust) % $ud)")
        println(io, ind, "    local _u$d = $coord")
    end
    si_terms = String[]
    for (bi, si_d) in enumerate(si_batch_dims)
        ud = upd_scatter_dims[bi]
        st_v = si_st[si_d + 1]
        push!(si_terms, st_v == 1 ? "_u$ud" : "(_u$ud * $st_v)")
    end
    si_base = isempty(si_terms) ? "0" : join(si_terms, " + ")
    println(io, ind, "    local _si_base = $si_base")

    for d in 0:(r_in - 1)
        println(io, ind, "    local _in$d = 0")
    end
    for (k, in_d) in enumerate(sd.scatter_dims_to_operand_dims)
        k0 = k - 1
        si_idx = idx_vec_has_dim ? "(_si_base + $(k0 * idx_vec_stride) + 1)" : "(_si_base + 1)"
        println(io, ind, "    _in$in_d += Int($vsi[$si_idx])")
    end
    for (k, upd_d) in enumerate(sd.update_window_dims)
        in_d = in_win_dims[k]
        println(io, ind, "    _in$in_d += _u$upd_d")
    end
    for (k, in_d) in enumerate(sd.input_batching_dims)
        si_bd = sd.scatter_indices_batching_dims[k]
        pos = findfirst(==(si_bd), si_batch_dims)
        ud = upd_scatter_dims[pos]
        println(io, ind, "    _in$in_d += _u$ud")
    end
    bounds = join(["(0 <= _in$d && _in$d < $(in_dims[d + 1]))" for d in 0:(r_in - 1)], " && ")
    isempty(bounds) || println(io, ind, "    ($bounds) || continue")
    in_terms = [in_st[d + 1] == 1 ? "_in$d" : "(_in$d * $(in_st[d + 1]))" for d in 0:(r_in - 1)]
    in_idx = isempty(in_terms) ? "1" : "(" * join(in_terms, " + ") * " + 1)"
    println(io, ind, "    local _dst = $in_idx")
    acc_vars = String[]
    for k in 1:n_inputs
        av = _fresh(ctx, "sc")
        println(io, ind, "    local $av = $(_vname(op.results[k].id))[_dst]")
        push!(acc_vars, av)
    end
    arg_exprs = String[acc_vars..., ["$(_vname(upd_ids[k]))[_ui + 1]" for k in 1:n_inputs]...]
    _emit_scalar_region_step!(io, ctx, reg, arg_exprs, acc_vars, ind * "    ")
    for k in 1:n_inputs
        println(io, ind, "    $(_vname(op.results[k].id))[_dst] = $(acc_vars[k])")
    end
    println(io, ind, "end")
end

# ---- Linear Memory Load/Store Helpers for ABI Entry ---------------------------------------------

function _emit_linmem_read!(io::IO, var::String, lay::BufferLayout, ind::String)
    T = lay.eltype
    N = lay.len
    off = Int(lay.byte_offset)
    eb = _eltype_bytes(T)
    println(io, ind, "local $var = Vector{$(_type_str(T))}(undef, $N)")
    println(io, ind, "@inbounds for _i in 0:$(N - 1)")
    println(io, ind, "    local _off = Int32($off + _i * $eb)")
    if T === Float32
        println(io, ind, "    $var[_i + 1] = WasmTarget.linear_mem_load_f32(_off)")
    elseif T === Float64
        println(io, ind, "    $var[_i + 1] = WasmTarget.linear_mem_load_f64(_off)")
    elseif T === Int32
        println(io, ind, "    $var[_i + 1] = WasmTarget.linear_mem_load_i32(_off)")
    elseif T === UInt32
        println(io, ind, "    $var[_i + 1] = reinterpret(UInt32, WasmTarget.linear_mem_load_i32(_off))")
    elseif T === Int64
        println(io, ind, "    $var[_i + 1] = WasmTarget.linear_mem_load_i64(_off)")
    elseif T === UInt64
        println(io, ind, "    $var[_i + 1] = reinterpret(UInt64, WasmTarget.linear_mem_load_i64(_off))")
    elseif T === UInt16
        println(io, ind, "    $var[_i + 1] = WasmTarget.linear_mem_load_u16(_off)")
    elseif T === Int16
        println(io, ind, "    $var[_i + 1] = reinterpret(Int16, WasmTarget.linear_mem_load_u16(_off))")
    elseif T === UInt8
        println(io, ind, "    $var[_i + 1] = WasmTarget.linear_mem_load_u8(_off)")
    elseif T === Int8
        println(io, ind, "    $var[_i + 1] = reinterpret(Int8, WasmTarget.linear_mem_load_u8(_off))")
    elseif T === Bool
        println(io, ind, "    $var[_i + 1] = WasmTarget.linear_mem_load_u8(_off) != 0x00")
    end
    println(io, ind, "end")
end

function _emit_linmem_write!(io::IO, var::String, lay::BufferLayout, ind::String)
    T = lay.eltype
    N = lay.len
    off = Int(lay.byte_offset)
    eb = _eltype_bytes(T)
    if T === Float32
        println(io, ind, "WasmTarget.linear_mem_copy_f32!(Int32($off), $var, Int32($N))")
    elseif T === Int32
        println(io, ind, "WasmTarget.linear_mem_copy_i32!(Int32($off), $var, Int32($N))")
    elseif T === UInt8
        println(io, ind, "WasmTarget.linear_mem_copy_u8!(Int32($off), $var, Int32($N))")
    else
        println(io, ind, "@inbounds for _i in 0:$(N - 1)")
        println(io, ind, "    local _off = Int32($off + _i * $eb)")
        if T === Float64
            println(io, ind, "    WasmTarget.linear_mem_store_f64!(_off, $var[_i + 1])")
        elseif T === UInt32
            println(io, ind, "    WasmTarget.linear_mem_store_i32!(_off, reinterpret(Int32, $var[_i + 1]))")
        elseif T === Int64
            println(io, ind, "    WasmTarget.linear_mem_store_i64!(_off, $var[_i + 1])")
        elseif T === UInt64
            println(io, ind, "    WasmTarget.linear_mem_store_i64!(_off, reinterpret(Int64, $var[_i + 1]))")
        elseif T === UInt16
            println(io, ind, "    WasmTarget.linear_mem_store_u16!(_off, $var[_i + 1])")
        elseif T === Int16
            println(io, ind, "    WasmTarget.linear_mem_store_u16!(_off, reinterpret(UInt16, $var[_i + 1]))")
        elseif T === Int8
            println(io, ind, "    WasmTarget.linear_mem_store_u8!(_off, reinterpret(UInt8, $var[_i + 1]))")
        elseif T === Bool
            println(io, ind, "    WasmTarget.linear_mem_store_u8!(_off, ifelse($var[_i + 1], 0x01, 0x00))")
        end
        println(io, ind, "end")
    end
end

function _collect_region_free_uses!(uses::Set{Int}, reg::HloRegion)
    bound = Set{Int}(a.id for a in reg.args)
    for op_any in reg.ops
        op = op_any::HloOp
        for o in op.operands
            o in bound || push!(uses, o)
        end
        for sub in op.regions
            sub_uses = Set{Int}()
            _collect_region_free_uses!(sub_uses, sub)
            for u in sub_uses
                u in bound || push!(uses, u)
            end
        end
        for r in op.results
            push!(bound, r.id)
        end
    end
    for r in reg.returns
        r in bound || push!(uses, r)
    end
end

function _collect_op_free_uses(op::HloOp)::Set{Int}
    uses = Set{Int}(op.operands)
    for sub in op.regions
        _collect_region_free_uses!(uses, sub)
    end
    return uses
end

function _const_type_str(val)::String
    if val isa Vector{WasmTarget.WasmV128}
        return "Vector{WasmTarget.WasmV128}"
    elseif val isa Vector
        return "Vector{$(_type_str(eltype(val)))}"
    end
    return string(typeof(val))
end

# ---- Top-Level Julia Module Generator -----------------------------------------------------------


function _emit_used_primitives!(io::IO, used::Set{Symbol})
    if :pack_v128 in used
        println(io, """@noinline function _wt_pack_v128(src::Vector{Float32}, R::Int, K::Int)::Vector{WasmTarget.WasmV128}
    Kv = cld(K, 4)
    dst = Vector{WasmTarget.WasmV128}(undef, R * Kv)
    @inbounds for _r in 0:(R - 1)
        for _kv in 0:(Kv - 1)
            _k0 = _kv * 4
            _base = _r * K + _k0
            _a = _k0 < K ? src[_base + 1] : 0.0f0
            _b = _k0 + 1 < K ? src[_base + 2] : 0.0f0
            _c = _k0 + 2 < K ? src[_base + 3] : 0.0f0
            _d = _k0 + 3 < K ? src[_base + 4] : 0.0f0
            dst[_r * Kv + _kv + 1] = WasmTarget.wasm_f32x4(_a, _b, _c, _d)
        end
    end
    return dst
end""")
    end
    if :pack_v128_t in used
        println(io, """@noinline function _wt_pack_v128_t(src::Vector{Float32}, R::Int, K::Int)::Vector{WasmTarget.WasmV128}
    Kv = cld(K, 4)
    dst = Vector{WasmTarget.WasmV128}(undef, R * Kv)
    @inbounds for _r in 0:(R - 1)
        for _kv in 0:(Kv - 1)
            _k0 = _kv * 4
            _a = _k0 < K ? src[_k0 * R + _r + 1] : 0.0f0
            _b = _k0 + 1 < K ? src[(_k0 + 1) * R + _r + 1] : 0.0f0
            _c = _k0 + 2 < K ? src[(_k0 + 2) * R + _r + 1] : 0.0f0
            _d = _k0 + 3 < K ? src[(_k0 + 3) * R + _r + 1] : 0.0f0
            dst[_r * Kv + _kv + 1] = WasmTarget.wasm_f32x4(_a, _b, _c, _d)
        end
    end
    return dst
end""")
    end
    if :gemm_v128 in used
        println(io, """@noinline function _wt_gemm_v128(ap::Vector{WasmTarget.WasmV128}, bp::Vector{WasmTarget.WasmV128}, M::Int, N::Int, Kv::Int)::Vector{Float32}
    out = Vector{Float32}(undef, M * N)
    @inbounds for _m in 0:(M - 1)
        _ab = _m * Kv + 1
        _ob = _m * N
        _n = 0
        while _n + 3 < N
            _bb0 = _n * Kv + 1
            _bb1 = (_n + 1) * Kv + 1
            _bb2 = (_n + 2) * Kv + 1
            _bb3 = (_n + 3) * Kv + 1
            _acc0 = WasmTarget.wasm_f32x4_splat(0.0f0)
            _acc1 = WasmTarget.wasm_f32x4_splat(0.0f0)
            _acc2 = WasmTarget.wasm_f32x4_splat(0.0f0)
            _acc3 = WasmTarget.wasm_f32x4_splat(0.0f0)
            for _kv in 0:(Kv - 1)
                _av = ap[_ab + _kv]
                _acc0 = WasmTarget.wasm_f32x4_add(_acc0, WasmTarget.wasm_f32x4_mul(_av, bp[_bb0 + _kv]))
                _acc1 = WasmTarget.wasm_f32x4_add(_acc1, WasmTarget.wasm_f32x4_mul(_av, bp[_bb1 + _kv]))
                _acc2 = WasmTarget.wasm_f32x4_add(_acc2, WasmTarget.wasm_f32x4_mul(_av, bp[_bb2 + _kv]))
                _acc3 = WasmTarget.wasm_f32x4_add(_acc3, WasmTarget.wasm_f32x4_mul(_av, bp[_bb3 + _kv]))
            end
            out[_ob + _n + 1] = WasmTarget.wasm_f32x4_sum(_acc0)
            out[_ob + _n + 2] = WasmTarget.wasm_f32x4_sum(_acc1)
            out[_ob + _n + 3] = WasmTarget.wasm_f32x4_sum(_acc2)
            out[_ob + _n + 4] = WasmTarget.wasm_f32x4_sum(_acc3)
            _n += 4
        end
        while _n < N
            _bb = _n * Kv + 1
            _acc = WasmTarget.wasm_f32x4_splat(0.0f0)
            for _kv in 0:(Kv - 1)
                _acc = WasmTarget.wasm_f32x4_add(_acc, WasmTarget.wasm_f32x4_mul(ap[_ab + _kv], bp[_bb + _kv]))
            end
            out[_ob + _n + 1] = WasmTarget.wasm_f32x4_sum(_acc)
            _n += 1
        end
    end
    return out
end""")
    end
    for (sym, op) in ((:add_f32, "+"), (:sub_f32, "-"), (:mul_f32, "*"), (:div_f32, "/"))
        if sym in used
            println(io, """@noinline function _wt_$(sym)(a::Vector{Float32}, b::Vector{Float32})::Vector{Float32}
    n = length(a)
    out = Vector{Float32}(undef, n)
    @inbounds for i in 1:n
        out[i] = a[i] $(op) b[i]
    end
    return out
end""")
        end
    end
    for (sym, expr) in (
        (:tanh_f32, "tanh(x[i])"),
        (:sqrt_f32, "sqrt(x[i])"),
        (:exp_f32, "exp(x[i])"),
        (:sin_f32, "sin(x[i])"),
        (:cos_f32, "cos(x[i])"),
        (:neg_f32, "-x[i]"),
    )
        if sym in used
            println(io, """@noinline function _wt_$(sym)(x::Vector{Float32})::Vector{Float32}
    n = length(x)
    out = Vector{Float32}(undef, n)
    @inbounds for i in 1:n
        out[i] = $(expr)
    end
    return out
end""")
        end
    end
end

function generate_wasm_module(hlo::HloModule; backend::Symbol = :wasm_simd,
                              baked_arg_values::Dict{Int,Vector} = Dict{Int,Vector}())
    ctx = _CodegenCtx(
        backend,
        Dict{Int,TensorSpec}(),
        Tuple{String,Any}[],
        Dict{Int,Vector}(),
        Dict{Int,Vector}(),
        Dict{Int,String}(),
        Dict{Tuple{Int,Bool},String}(),
        Dict{String,String}(),
        0,
        Set{Symbol}(),
    )

    # Map helper function names
    helper_idx = 0
    for (sym, _) in sort!(collect(hlo.helpers); by = first)
        helper_idx += 1
        ctx.helper_map[sym] = "_helper_$helper_idx"
    end

    # Register specs for main and all helpers
    _register_specs!(ctx, hlo.main.args, hlo.main.ops)
    for (_, hfn) in hlo.helpers
        _register_specs!(ctx, hfn.args, hfn.ops)
    end

    # Identify runtime vs baked arguments of main
    runtime_args = HloVal[]
    for (i, a) in enumerate(hlo.main.args)
        if haskey(baked_arg_values, i)
            data = baked_arg_values[i]
            ctx.baked_data[a.id] = data
            ctx.const_data[a.id] = data
            cn = _add_const!(ctx, data, "B")
            ctx.const_sym_of[a.id] = cn
        else
            push!(runtime_args, a)
        end
    end

    # Emit helper bodies & main kernel body first (populates ctx.consts!)
    helper_bufs = String[]
    for (sym, hfn) in sort!(collect(hlo.helpers); by = first)
        jfn = ctx.helper_map[sym]
        hio = IOBuffer()
        params = join(["$(_vname(a.id))::Vector{$(_type_str(a.spec.eltype))}" for a in hfn.args], ", ")
        println(hio, "@noinline function $jfn($params)")
        _emit_ops!(hio, ctx, hfn.ops, "    ")
        if length(hfn.returns) == 1
            println(hio, "    return $(_vname(hfn.returns[1]))")
        else
            println(hio, "    return (", join([_vname(id) for id in hfn.returns], ", "), ")")
        end
        println(hio, "end")
        push!(helper_bufs, String(take!(hio)))
    end

    main_body_io = IOBuffer()
    # Bind baked args to their passed constant parameter names
    for (i, a) in enumerate(hlo.main.args)
        if haskey(baked_arg_values, i)
            println(main_body_io, "    local $(_vname(a.id)) = $(ctx.const_sym_of[a.id])")
        end
    end
    if length(hlo.main.ops) > 120
        # Outline straight-line HLO into @noinline stages of ~70 ops each so large
        # AD/ODE graphs compile in seconds with compact per-function CFGs.
        chunk_size = 70
        nops = length(hlo.main.ops)
        op_uses = [_collect_op_free_uses(op) for op in hlo.main.ops]
        op_defs = [Int[r.id for r in op.results] for op in hlo.main.ops]
        stage_idx = 0
        pos = 1
        while pos <= nops
            stage_idx += 1
            stop = min(pos + chunk_size - 1, nops)
            chunk_ops = hlo.main.ops[pos:stop]
            c_defs = Set{Int}()
            c_uses = Set{Int}()
            for k in pos:stop
                for u in op_uses[k]
                    u in c_defs || push!(c_uses, u)
                end
                for d in op_defs[k]
                    push!(c_defs, d)
                end
            end
            future_uses = Set{Int}(hlo.main.returns)
            for k in (stop + 1):nops
                for u in op_uses[k]
                    push!(future_uses, u)
                end
            end
            in_ids = sort!(collect(c_uses))
            out_ids = sort!(Int[d for d in c_defs if d in future_uses])

            cio = IOBuffer()
            _emit_ops!(cio, ctx, chunk_ops, "    ")
            cbody = String(take!(cio))

            c_consts = Tuple{String,Any}[]
            for (cname, cval) in ctx.consts
                if occursin(Regex("\\b" * cname * "\\b"), cbody)
                    push!(c_consts, (cname, cval))
                end
            end

            s_params = String[]
            s_call_args = String[]
            for id in in_ids
                vn = _vname(id)
                push!(s_params, "$vn::Vector{$(_type_str(ctx.val_specs[id].eltype))}")
                push!(s_call_args, vn)
            end
            for (cname, cval) in c_consts
                push!(s_params, "$cname::$(_const_type_str(cval))")
                push!(s_call_args, cname)
            end

            sfn = "_stage_$stage_idx"
            sio = IOBuffer()
            println(sio, "@noinline function $sfn($(join(s_params, ", ")))")
            print(sio, cbody)
            if isempty(out_ids)
                println(sio, "    return nothing")
            elseif length(out_ids) == 1
                println(sio, "    return $(_vname(out_ids[1]))")
            else
                println(sio, "    return (", join([_vname(id) for id in out_ids], ", "), ")")
            end
            println(sio, "end")
            push!(helper_bufs, String(take!(sio)))

            if isempty(out_ids)
                println(main_body_io, "    $sfn($(join(s_call_args, ", ")))")
            elseif length(out_ids) == 1
                println(main_body_io, "    local $(_vname(out_ids[1])) = $sfn($(join(s_call_args, ", ")))")
            else
                lhs = join([_vname(id) for id in out_ids], ", ")
                println(main_body_io, "    local ($lhs) = $sfn($(join(s_call_args, ", ")))")
            end
            pos = stop + 1
        end
    else
        _emit_ops!(main_body_io, ctx, hlo.main.ops, "    ")
    end
    main_body = String(take!(main_body_io))

    # Build output TensorSpecs
    out_vals = HloVal[HloVal(id, ctx.val_specs[id]) for id in hlo.main.returns]
    in_layouts, after_in = _compute_layouts(runtime_args, 0)
    out_layouts, total_bytes = _compute_layouts(out_vals, after_in)

    # Assemble full Julia source for the anonymous module
    src_io = IOBuffer()
    println(src_io, "# Auto-generated by WasmTargetReactantExt (backend = :$backend)")

    # Reusable @noinline numeric & SIMD128 primitive helpers (emitted once on demand)
    _emit_used_primitives!(src_io, ctx.used_prims)

    # Helper functions
    for hsrc in helper_bufs
        println(src_io, hsrc)
    end

    # Kernel function: takes runtime args + all constants as typed parameters (zero global table guards!)
    rt_params = ["$(_vname(a.id))::Vector{$(_type_str(a.spec.eltype))}" for a in runtime_args]
    const_params = ["$cn::$(typeof(cdata))" for (cn, cdata) in ctx.consts]
    all_params = join(vcat(rt_params, const_params), ", ")

    ret_types = ["Vector{$(_type_str(v.spec.eltype))}" for v in out_vals]
    ret_annot = length(out_vals) == 1 ? ret_types[1] : "Tuple{" * join(ret_types, ", ") * "}"

    println(src_io, "@noinline function _kernel($all_params)::$ret_annot")
    print(src_io, main_body)
    if length(out_vals) == 1
        println(src_io, "    return $(_vname(out_vals[1].id))")
    else
        println(src_io, "    return (", join([_vname(v.id) for v in out_vals], ", "), ")")
    end
    println(src_io, "end")

    # Native runner (calls _kernel directly with module-level consts)
    const_args = join([cn for (cn, _) in ctx.consts], ", ")
    rt_names = join(["_in$i" for i in 1:length(runtime_args)], ", ")
    call_args = isempty(rt_names) ? const_args : (isempty(const_args) ? rt_names : "$rt_names, $const_args")
    println(src_io, "function _run_native($rt_names)")
    println(src_io, "    return _kernel($call_args)")
    println(src_io, "end")

    # Wasm linear-memory ABI entry function: reads inputs from linear memory, runs _kernel, writes outputs
    println(src_io, "function _wasm_run()::Int32")
    println(src_io, "    WasmTarget.linear_mem_ensure!(Int32($(max(total_bytes, 64))))")
    for (i, lay) in enumerate(in_layouts)
        _emit_linmem_read!(src_io, "_in$i", lay, "    ")
    end
    if length(out_layouts) == 1
        println(src_io, "    local _out1 = _kernel($call_args)")
    else
        lhs = join(["_out$i" for i in 1:length(out_layouts)], ", ")
        println(src_io, "    local ($lhs) = _kernel($call_args)")
    end
    for (i, lay) in enumerate(out_layouts)
        _emit_linmem_write!(src_io, "_out$i", lay, "    ")
    end
    println(src_io, "    return Int32(0)")
    println(src_io, "end")

    julia_src = String(take!(src_io))

    # Materialize inside an isolated anonymous Module
    mod = Module(gensym(:WTReactant))
    Core.eval(mod, :(const WasmTarget = $(WasmTarget)))
    for (cn, cdata) in ctx.consts
        Core.eval(mod, :(const $(Symbol(cn)) = $(cdata)))
    end
    Base.include_string(mod, julia_src, "WasmTargetReactantExt.generated.jl")

    js_glue = _generate_wasm_js_glue(in_layouts, out_layouts, max(total_bytes, 64))

    return (
        mod = mod,
        entry = Base.invokelatest(getfield, mod, :_wasm_run),
        callable = Base.invokelatest(getfield, mod, :_run_native),
        run_native = let _f = Base.invokelatest(getfield, mod, :_run_native); (xs...) -> Base.invokelatest(_f, xs...); end,
        julia_source = julia_src,
        input_layout = in_layouts,
        output_layout = out_layouts,
        total_linear_bytes = max(total_bytes, 64),
        js_glue = js_glue,
    )
end

function _js_typed_array(T::DataType)::String
    T === Float32 && return "Float32Array"
    T === Float64 && return "Float64Array"
    T === Int32   && return "Int32Array"
    T === UInt32  && return "Uint32Array"
    T === Int64   && return "BigInt64Array"
    T === UInt64  && return "BigUint64Array"
    T === Int16   && return "Int16Array"
    T === UInt16  && return "Uint16Array"
    T === Int8    && return "Int8Array"
    return "Uint8Array"
end

function _generate_wasm_js_glue(in_layouts::Vector{BufferLayout}, out_layouts::Vector{BufferLayout}, total_bytes::Int)::String
    in_meta = join([
        "  { index: $(l.index - 1), typedArray: $(_js_typed_array(l.eltype)), byteOffset: $(l.byte_offset), length: $(l.len), juliaShape: [$(join(l.julia_shape, ", "))] }"
        for l in in_layouts
    ], ",\n")
    out_meta = join([
        "  { index: $(l.index - 1), typedArray: $(_js_typed_array(l.eltype)), byteOffset: $(l.byte_offset), length: $(l.len), juliaShape: [$(join(l.julia_shape, ", "))] }"
        for l in out_layouts
    ], ",\n")
    return """
    // Auto-generated by WasmTargetReactantExt (WasmGC / SIMD128 runtime wrapper)
    export const INPUT_LAYOUT = [
    $in_meta
    ];
    export const OUTPUT_LAYOUT = [
    $out_meta
    ];
    export const TOTAL_LINEAR_BYTES = $total_bytes;

    export async function instantiateReactantWasm(wasmBytes) {
      const { instance } = await WebAssembly.instantiate(wasmBytes, {});
      const { run, memory } = instance.exports;
      function execute(...inputs) {
        if (inputs.length !== INPUT_LAYOUT.length) {
          throw new Error(`Expected \${INPUT_LAYOUT.length} inputs, got \${inputs.length}`);
        }
        for (let i = 0; i < INPUT_LAYOUT.length; i++) {
          const spec = INPUT_LAYOUT[i];
          const view = new spec.typedArray(memory.buffer, spec.byteOffset, spec.length);
          view.set(inputs[i]);
        }
        run();
        const outputs = OUTPUT_LAYOUT.map((spec) => {
          const view = new spec.typedArray(memory.buffer, spec.byteOffset, spec.length);
          return new spec.typedArray(view);
        });
        return outputs.length === 1 ? outputs[0] : outputs;
      }
      return { instance, run: execute, memory, INPUT_LAYOUT, OUTPUT_LAYOUT };
    }
    """
end
