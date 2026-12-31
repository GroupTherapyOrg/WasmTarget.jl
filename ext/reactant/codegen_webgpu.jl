# StableHLO -> WGSL Compute Shader compiler + WasmGC WebGPU orchestrator (`host_modules = ["webgpu"]`)
# + self-contained Browser JS WebGPU host runtime.
#
# WGSL (https://www.w3.org/TR/WGSL/) has the numeric types f32, i32 and u32, so a program holding a
# Float64, a Float16 or a complex number is refused; an integer of 8 or 16 bits is held in 32 and wrapped
# after each operation. An Int64, which Reactant uses for indices, is held in an i32 where `_i64_ranges`
# proves that it fits, and refused where not. WGSL's "Finite Math Assumption" lets an implementation compile as if no
# NaN or infinity occurs, so unlike the WebAssembly backends this one promises nothing about them.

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

const _Range = Union{Nothing,Tuple{BigInt,BigInt}}

# The code generator's state: the shared parts of `_CodegenCtx` the scalar expressions use, and the
# buffers and kernels made so far.
mutable struct _GpuCtx
    backend::Symbol
    val_specs::Dict{Int,TensorSpec}
    buffers::Vector{WebGPUBufferSpec}
    val_to_buf::Dict{Int,Int32}
    kernels::Vector{WGSLKernel}
    ranges::Dict{Int,_Range}  # what each Int64 value is known to lie in
    saturated::Set{Int}       # the index values computed with saturation (`_i64_ranges!`)
end

const _WGSL_TYPES = Dict{DataType,String}(
    Float32 => "f32", Int64 => "i32", Int32 => "i32", Int16 => "i32", Int8 => "i32",
    UInt32 => "u32", UInt16 => "u32", UInt8 => "u32", Bool => "u32",
)
_wgsl_type(T::DataType)::String = _WGSL_TYPES[T]

function _wgsl_unsupported(T::DataType)::Union{Nothing,String}
    haskey(_WGSL_TYPES, T) && return nothing
    T === Float64 && return "WebGPU's shading language has no Float64; convert the arguments to Float32, or use :wasm_simd"
    T === UInt64 && return "WebGPU's shading language has no UInt64; use Int32 or UInt32, or the backend :wasm_simd"
    return "WebGPU's shading language has no $T; use the backend :wasm_simd"
end

_fits32(r::_Range)::Bool = r !== nothing && typemin(Int32) <= r[1] && r[2] <= typemax(Int32)

# Why the value `v` cannot be held on the GPU, or nothing
function _wgsl_unsupported(ctx::_GpuCtx, v::HloVal)::Union{Nothing,String}
    v.spec.eltype === Int64 && !_fits32(get(ctx.ranges, v.id, nothing)) &&
        return "WebGPU's shading language has no Int64, and this value may need more than 32 bits; use Int32, or the backend :wasm_simd"
    return _wgsl_unsupported(v.spec.eltype)
end

function _wgsl_lit(v, T::DataType)::String
    if T === Float32
        fv = Float32(v)
        # a constant expression may not be infinite or NaN: the bits come from a variable
        isfinite(fv) || return "bitcast<f32>(nonfinite_bits[$(isnan(fv) ? 2 : fv > 0 ? 0 : 1)])"
        return "f32($(repr(Float64(fv))))"
    elseif _wgsl_type(T) == "i32"
        return Int64(v) == typemin(Int32) ? "i32(-2147483647 - 1)" : "i32($(Int64(v)))"
    else
        return "$(Int64(v))u"
    end
end

# The bits of `data` as its WGSL element type holds them
function _to_wgsl_bytes(data::AbstractVector, T::DataType)::Vector{UInt8}
    wt = _wgsl_type(T)
    U = wt == "f32" ? Float32 : wt == "i32" ? Int32 : UInt32
    return collect(reinterpret(UInt8, U[U(x) for x in data]))
end

# WGSL functions for the operations its own built-ins answer too loosely or not at all. Each kernel
# gets the ones it names.
const _WGSL_DEFS = Pair{String,String}[
    # the Taylor series of e^x - 1 near 0, where exp(x) - 1 cancels
    "x_expm1" => """
    fn x_expm1(x: f32) -> f32 {
      if (abs(x) > 0.5) { return exp(x) - 1.0; }
      return x * (1.0 + x / 2.0 * (1.0 + x / 3.0 * (1.0 + x / 4.0 * (1.0 + x / 5.0 * (1.0 + x / 6.0 * (1.0 + x / 7.0 * (1.0 + x / 8.0)))))));
    }""",
    # log(1 + x) = 2 atanh(x / (2 + x)) near 0 (Abramowitz and Stegun 4.1.27)
    "x_log1p" => """
    fn x_log1p(x: f32) -> f32 {
      if (abs(x) > 0.5) { return log(1.0 + x); }
      let s = x / (2.0 + x);
      let z = s * s;
      return 2.0 * s * (1.0 + z * (1.0 / 3.0 + z * (1.0 / 5.0 + z * (1.0 / 7.0 + z * (1.0 / 9.0 + z * (1.0 / 11.0 + z * (1.0 / 13.0 + z / 15.0)))))));
    }""",
    # WGSL allows tanh an absolute error of 1e-5, and its sinh/cosh form overflows
    "x_tanh" => """
    fn x_tanh(x: f32) -> f32 {
      let a = abs(x);
      if (a > 10.0) { return select(-1.0, 1.0, x > 0.0); }
      let t = x_expm1(2.0 * a);
      return select(-1.0, 1.0, x >= 0.0) * (t / (t + 2.0));
    }""",
    "x_logistic" => """
    fn x_logistic(x: f32) -> f32 {
      if (x >= 0.0) { return 1.0 / (1.0 + exp(-x)); }
      let e = exp(x);
      return e / (1.0 + e);
    }""",
    # materializeErfApproximationF32 of StableHLO's ChloLegalizeToStablehlo.cpp
    "x_erf" => """
    fn x_erf(v: f32) -> f32 {
      let x = clamp(v, -4.0, 4.0);
      let z = x * x;
      let p = ((((((-2.72614225801306e-10 * z + 2.77068142495902e-08) * z - 2.10102402082508e-06) * z - 5.69250639462346e-05) * z - 7.34990630326855e-04) * z - 2.95459980854025e-03) * z - 1.60960333262415e-02);
      let q = ((((-1.45660718464996e-05 * z - 2.13374055278905e-04) * z - 1.68282697438203e-03) * z - 7.37332916720468e-03) * z - 1.42647390514189e-02);
      return clamp(x * p / q, -1.0, 1.0);
    }""",
    # one Newton step after the power function
    "x_cbrt" => """
    fn x_cbrt(x: f32) -> f32 {
      let a = abs(x);
      if (a == 0.0) { return x; }
      let y = pow(a, 0.33333334);
      return sign(x) * (y - (y * y * y - a) / (3.0 * y * y));
    }""",
    # WGSL's pow is exp2(y * log2(x)), undefined for a negative base
    "x_pow" => """
    fn x_pow(a: f32, b: f32) -> f32 {
      if (b == 0.0 || a == 1.0) { return 1.0; }
      let whole = b == trunc(b);
      if (whole && abs(b) <= 64.0) {
        var r = 1.0;
        var s = a;
        for (var n = u32(abs(b)); n > 0u; n = n >> 1u) {
          if ((n & 1u) == 1u) { r = r * s; }
          if (n > 1u) { s = s * s; }
        }
        return select(r, 1.0 / r, b < 0.0);
      }
      if (a >= 0.0) { return pow(a, b); }
      if (!whole) { return bitcast<f32>(nonfinite_bits[2]); }
      return select(1.0, -1.0, (i32(b) & 1) == 1 && abs(b) < 16777216.0) * pow(-a, b);
    }""",
    "x_round_afz" => """
    fn x_round_afz(x: f32) -> f32 {
      let t = trunc(x);
      return t + select(0.0, sign(x), abs(x - t) >= 0.5);
    }""",
    "x_atan2" => """
    fn x_atan2(y: f32, x: f32) -> f32 {
      if (y == 0.0 && x >= 0.0) { return y; }
      return atan2(y, x);
    }""",
    # XLA's integer division: x / 0 = -1, x % 0 = x, and the least integer over -1 wraps
    "x_idiv" => """
    fn x_idiv(a: i32, b: i32) -> i32 {
      if (b == 0) { return -1; }
      if (b == -1) { return i32(0u - bitcast<u32>(a)); }
      return a / b;
    }""",
    # WGSL's % is x - y * trunc(x / y), rounded at each step: 1 % 0.1 is 0. The remainder is exact, by long division as musl's fmodf.c does it
    "x_frem" => """
    fn x_frem(x: f32, y: f32) -> f32 {
      let sx = bitcast<u32>(x) & 0x80000000u;
      var ux = bitcast<u32>(x) & 0x7fffffffu;
      var uy = bitcast<u32>(y) & 0x7fffffffu;
      if (uy == 0u || uy > 0x7f800000u || ux >= 0x7f800000u) { return bitcast<f32>(nonfinite_bits[2]); }
      if (ux < uy) { return x; }
      if (ux == uy) { return bitcast<f32>(sx); }
      var ex = i32(ux >> 23u);
      var ey = i32(uy >> 23u);
      if (ex == 0) { ex = 1; } else { ux = (ux & 0x007fffffu) | 0x00800000u; }
      if (ey == 0) { ey = 1; } else { uy = (uy & 0x007fffffu) | 0x00800000u; }
      while ((ux & 0x00800000u) == 0u) { ux = ux << 1u; ex = ex - 1; }
      while ((uy & 0x00800000u) == 0u) { uy = uy << 1u; ey = ey - 1; }
      while (ex > ey) {
        if (ux >= uy) { ux = ux - uy; }
        ux = ux << 1u;
        ex = ex - 1;
      }
      if (ux >= uy) { ux = ux - uy; }
      if (ux == 0u) { return bitcast<f32>(sx); }
      while ((ux & 0x00800000u) == 0u) { ux = ux << 1u; ex = ex - 1; }
      if (ex > 0) { ux = (ux & 0x007fffffu) | (u32(ex) << 23u); } else { ux = ux >> u32(1 - ex); }
      return bitcast<f32>(sx | ux);
    }""",
    "x_irem" => """
    fn x_irem(a: i32, b: i32) -> i32 {
      if (b == 0) { return a; }
      if (b == -1) { return 0; }
      return a % b;
    }""",
    "x_udiv" => """
    fn x_udiv(a: u32, b: u32) -> u32 {
      if (b == 0u) { return 4294967295u; }
      return a / b;
    }""",
    "x_urem" => """
    fn x_urem(a: u32, b: u32) -> u32 {
      if (b == 0u) { return a; }
      return a % b;
    }""",
    "x_ipow" => """
    fn x_ipow(a: i32, b: i32) -> i32 {
      if (b < 0) { return select(select(0, select(1, -1, (b & 1) == 1), a == -1), 1, a == 1); }
      var r = 1;
      var s = a;
      for (var n = b; n > 0; n = n >> 1u) {
        if ((n & 1) == 1) { r = r * s; }
        s = s * s;
      }
      return r;
    }""",
    "x_upow" => """
    fn x_upow(a: u32, b: u32) -> u32 {
      var r = 1u;
      var s = a;
      for (var n = b; n > 0u; n = n >> 1u) {
        if ((n & 1u) == 1u) { r = r * s; }
        s = s * s;
      }
      return r;
    }""",
    # sums saturated at the ends of i32
    "x_satadd" => """
    fn x_satadd(a: i32, b: i32) -> i32 {
      let s = i32(bitcast<u32>(a) + bitcast<u32>(b));
      return select(s, select(2147483647, i32(-2147483647 - 1), a < 0), (a < 0) == (b < 0) && (s < 0) != (a < 0));
    }""",
    "x_satsub" => """
    fn x_satsub(a: i32, b: i32) -> i32 {
      let s = i32(bitcast<u32>(a) - bitcast<u32>(b));
      return select(s, select(2147483647, i32(-2147483647 - 1), a < 0), (a < 0) != (b < 0) && (s < 0) != (a < 0));
    }""",
    "nonfinite_bits" => "var<private> nonfinite_bits: array<u32, 3> = array<u32, 3>(0x7f800000u, 0xff800000u, 0x7fc00000u);",
]

# `body` with the definitions of the functions it names, and of those these name, before it.
function _wgsl_with_defs(body::String)::String
    need = Set{String}()
    todo = [body]
    while !isempty(todo)
        text = pop!(todo)
        for (nm, def) in _WGSL_DEFS
            nm in need && continue
            occursin(Regex("\\b$nm\\b"), text) || continue
            push!(need, nm)
            push!(todo, def)
        end
    end
    return join([def for (nm, def) in _WGSL_DEFS if nm in need], "\n") * (isempty(need) ? "" : "\n") * body
end

# The value of an integer expression wrapped to the width of T
function _wgsl_wrap(e::String, T::DataType)::String
    T in (Int8, Int16) && return "(($e << $(32 - 8 * sizeof(T))u) >> $(32 - 8 * sizeof(T))u)"
    T in (UInt8, UInt16) && return "($e & $(Int(typemax(T)))u)"
    return e
end

# The WGSL expression of the elementwise operation `op` on the scalars `xs`, of element types `inTs`.
function _wgsl_expr(ctx::_GpuCtx, op::HloOp, xs::Vector{String}, inTs::Vector{DataType}, outT::DataType)::String
    nm = op.name
    T = inTs[1]
    x = xs[1]
    isf = T === Float32
    signed_ = _wgsl_type(T) == "i32"
    if nm == "stablehlo.convert"
        T === outT && return x
        outT === Bool && return "select(0u, 1u, $x != $(_wgsl_lit(0, T)))"
        wt = _wgsl_type(outT)
        if isf
            # truncated and saturated; WGSL's own conversion saturates at the last f32 below the type's end
            # and leaves a NaN's open
            sizeof(outT) == 4 && return "select($wt($x), $(_wgsl_lit(typemax(outT), outT)), $x >= $(_wgsl_lit(typemax(outT), Float32)))"
            return "$wt(clamp($x, $(_wgsl_lit(typemin(outT), Float32)), $(_wgsl_lit(typemax(outT), Float32))))"
        end
        outT === Float32 && return "f32($x)"
        return _wgsl_wrap("$wt($x)", outT)
    end
    if nm == "stablehlo.bitcast_convert"
        T === outT && return x
        sizeof(T) == sizeof(outT) && T !== Bool && outT !== Bool ||
            _refuse(ctx, op, "reinterpreting $T as $outT changes the array's shape, which is not supported")
        return _wgsl_wrap("bitcast<$(_wgsl_type(outT))>($x)", outT)
    end
    if nm == "stablehlo.compare"
        get(op.attrs, :compare_type, :NOTYPE) in (:TOTALORDER, :WEAKORDER) && isf &&
            _refuse(ctx, op, "an order on NaN is not supported on WebGPU")
        c = Dict(:EQ => "==", :NE => "!=", :LT => "<", :LE => "<=", :GT => ">", :GE => ">=")[op.attrs[:comparison_direction]::Symbol]
        return "select(0u, 1u, $x $c $(xs[2]))"
    end
    nm == "stablehlo.select" && return "select($(xs[3]), $(xs[2]), $x != 0u)"
    if T === Bool
        nm == "stablehlo.not" && return "(1u - $x)"
        nm in ("stablehlo.add", "stablehlo.maximum", "stablehlo.or") && return "($x | $(xs[2]))"
        nm in ("stablehlo.multiply", "stablehlo.minimum", "stablehlo.and") && return "($x & $(xs[2]))"
        nm == "stablehlo.xor" && return "($x ^ $(xs[2]))"
        nm == "stablehlo.clamp" && return "(($(xs[2]) | $x) & $(xs[3]))"
        _refuse(ctx, op, "it is not defined on Bool")
    end
    w(e) = _wgsl_wrap(e, outT)
    bits = 8 * sizeof(T)
    if length(xs) == 1
        nm == "stablehlo.abs"    && return w("abs($x)")
        nm == "stablehlo.negate" && return w(signed_ || isf ? "(-$x)" : "(0u - $x)")
        nm == "stablehlo.sign"   && return signed_ || isf ? "sign($x)" : "min($x, 1u)"
        if isf
            nm == "stablehlo.exponential"           && return "exp($x)"
            nm == "stablehlo.exponential_minus_one" && return "x_expm1($x)"
            nm == "stablehlo.exp2"                  && return "exp2($x)"
            nm == "stablehlo.log"                   && return "log($x)"
            nm == "stablehlo.log2"                  && return "log2($x)"
            nm == "stablehlo.log_plus_one"          && return "x_log1p($x)"
            nm == "stablehlo.sqrt"                  && return "sqrt($x)"
            nm == "stablehlo.rsqrt"                 && return "inverseSqrt($x)"
            nm == "stablehlo.cbrt"                  && return "x_cbrt($x)"
            nm == "stablehlo.tanh"                  && return "x_tanh($x)"
            nm == "stablehlo.logistic"              && return "x_logistic($x)"
            nm == "stablehlo.sine"                  && return "sin($x)"
            nm == "stablehlo.cosine"                && return "cos($x)"
            nm == "stablehlo.tan"                   && return "tan($x)"
            nm == "stablehlo.floor"                 && return "floor($x)"
            nm == "stablehlo.ceil"                  && return "ceil($x)"
            nm == "stablehlo.round_nearest_even"    && return "round($x)"
            nm == "stablehlo.round_nearest_afz"     && return "x_round_afz($x)"
            nm in ("chlo.erf", "mhlo.erf")          && return "x_erf($x)"
            nm == "stablehlo.is_finite"             && return "select(0u, 1u, (bitcast<u32>($x) & 0x7f800000u) != 0x7f800000u)"
        else
            nm == "stablehlo.not"                   && return w("(~$x)")
            mask = bits == 32 ? "bitcast<u32>($x)" : "(bitcast<u32>($x) & $(2^bits - 1)u)"
            ut = _wgsl_type(outT)
            nm == "stablehlo.popcnt"                && return "$ut(countOneBits($mask))"
            nm == "stablehlo.count_leading_zeros"   && return "$ut(countLeadingZeros($mask) - $(32 - bits)u)"
        end
    elseif length(xs) == 2
        y = xs[2]
        nm == "stablehlo.add"       && return w("($x + $y)")
        nm == "stablehlo.subtract"  && return w("($x - $y)")
        nm == "stablehlo.multiply"  && return w("($x * $y)")
        nm == "stablehlo.maximum"   && return "max($x, $y)"
        nm == "stablehlo.minimum"   && return "min($x, $y)"
        if isf
            nm == "stablehlo.divide"    && return "($x / $y)"
            nm == "stablehlo.remainder" && return "x_frem($x, $y)"
            nm == "stablehlo.power"     && return "x_pow($x, $y)"
            nm == "stablehlo.atan2"     && return "x_atan2($x, $y)"
        else
            p = signed_ ? "i" : "u"
            nm == "stablehlo.divide"    && return w("x_$(p)div($x, $y)")
            nm == "stablehlo.remainder" && return "x_$(p)rem($x, $y)"
            nm == "stablehlo.power"     && return w("x_$(p)pow($x, $y)")
            nm == "stablehlo.and"       && return "($x & $y)"
            nm == "stablehlo.or"        && return "($x | $y)"
            nm == "stablehlo.xor"       && return "($x ^ $y)"
            # WGSL shifts by the amount modulo 32
            n = "bitcast<u32>($y)"
            wt = _wgsl_type(T)
            ok = "$n < $(bits)u"
            nm == "stablehlo.shift_left" && return w("select($(_wgsl_lit(0, T)), $x << ($n & 31u), $ok)")
            ux = bits == 32 ? "bitcast<u32>($x)" : "(bitcast<u32>($x) & $(2^bits - 1)u)"
            nm == "stablehlo.shift_right_logical" && return w("bitcast<$wt>(select(0u, $ux >> ($n & 31u), $ok))")
            sx = signed_ ? x : "(bitcast<i32>($x << $(32 - bits)u) >> $(32 - bits)u)"
            nm == "stablehlo.shift_right_arithmetic" && return w("bitcast<$wt>($sx >> min($n, 31u))")
        end
    else
        nm == "stablehlo.clamp" && return "min(max($(xs[2]), $x), $(xs[3]))"
    end
    _refuse(ctx, op, "it is not supported on $T by the WebGPU backend")
end

# The statements of a scalar region on `args`, and the expressions of its results.
function _wgsl_region(ctx::_GpuCtx, owner::HloOp, reg::HloRegion, args::Vector{String}, prefix::String)::Tuple{Vector{String},Vector{String}}
    lines = String[]
    exprs = Dict{Int,String}(a.id => x for (a, x) in zip(reg.args, args))
    types = Dict{Int,DataType}(a.id => a.spec.eltype for a in reg.args)
    for op_any in reg.ops
        h = op_any::HloOp
        res = h.results[1]
        _wgsl_unsupported(ctx, res) === nothing || _refuse(ctx, h, _wgsl_unsupported(ctx, res))
        all(id -> haskey(exprs, id), h.operands) || _refuse(ctx, owner, "its body reads a value from outside it")
        if h.name == "stablehlo.constant" && res.spec.len == 1
            exprs[res.id] = _wgsl_lit(h.attrs[:value].data[1], res.spec.eltype)
        elseif h.name in _ELEMENTWISE_OPS && res.spec.len == 1
            v = "$(prefix)$(length(lines))"
            push!(lines, "let $v = $(_wgsl_expr(ctx, h, String[exprs[id] for id in h.operands], DataType[types[id] for id in h.operands], res.spec.eltype));")
            exprs[res.id] = v
        else
            _refuse(ctx, h, "it is not supported inside the body of `$(owner.name)`")
        end
        types[res.id] = res.spec.eltype
    end
    all(id -> haskey(exprs, id), reg.returns) || _refuse(ctx, owner, "its body reads a value from outside it")
    return lines, String[exprs[id] for id in reg.returns]
end

# ---- Calls ------------------------------------------------------------------------------------------

# The operations of `ops` with each call replaced by the callee's operations, under new value ids.
function _inline_calls(hlo::HloModule)::Tuple{Vector{HloOp},Vector{Int}}
    next = Ref(1 + maximum(_max_id, (hlo.main, values(hlo.helpers)...)))
    function copy_ops(ops, sub::Dict{Int,Int}, fresh::Bool)
        out = HloOp[]
        newid(v::HloVal) = fresh ? (sub[v.id] = (next[] += 1); HloVal(sub[v.id], v.spec)) : v
        for op_any in ops
            op = op_any::HloOp
            args = Int[get(sub, id, id) for id in op.operands]
            if op.name == "func.call" || op.name == "stablehlo.composite"
                callee = hlo.helpers[String(op.attrs[op.name == "func.call" ? :callee : :decomposition])]
                inner = Dict{Int,Int}(a.id => id for (a, id) in zip(callee.args, args))
                append!(out, copy_ops(callee.ops, inner, true))
                for (r, id) in zip(op.results, callee.returns)
                    sub[r.id] = get(inner, id, id)
                end
                continue
            end
            regions = map(op.regions) do reg
                rargs = HloVal[newid(a) for a in reg.args]
                rops = Any[copy_ops(reg.ops, sub, fresh)...]
                return HloRegion(rargs, rops, Int[get(sub, id, id) for id in reg.returns])
            end
            push!(out, HloOp(op.name, args, HloVal[newid(r) for r in op.results], op.attrs, regions, op.loc))
        end
        return out
    end
    sub = Dict{Int,Int}()
    ops = copy_ops(hlo.main.ops, sub, false)
    return ops, Int[get(sub, id, id) for id in hlo.main.returns]
end

_max_id(f::HloFunc)::Int = max(maximum(a -> a.id, f.args; init = 0), _max_id(f.ops))
function _max_id(ops)::Int
    m = 0
    for op in ops
        for r in op.results
            m = max(m, r.id)
        end
        for reg in op.regions
            m = max(m, maximum(a -> a.id, reg.args; init = 0), _max_id(reg.ops))
        end
    end
    return m
end

# ---- Int64 values that fit in 32 bits ---------------------------------------------------------------

const _RANGE_SHAPE_OPS = Set([
    "stablehlo.reshape", "stablehlo.broadcast_in_dim", "stablehlo.transpose", "stablehlo.slice", "stablehlo.reverse",
    "stablehlo.concatenate", "stablehlo.pad", "stablehlo.optimization_barrier",
])

_hull(rs) = any(isnothing, rs) ? nothing : (minimum(first, rs), maximum(last, rs))
_type_range(T::DataType) = T <: Integer ? (big(typemin(T)), big(typemax(T))) : nothing

# The range of the one-result operation `op` from its operands' ranges, by interval arithmetic (Moore,
# Interval Analysis, 1966); `nothing` when none is known.
function _range_of(op::HloOp, xs::Vector{_Range})::_Range
    nm = op.name
    if nm == "stablehlo.constant"
        data = op.attrs[:value].data
        return isempty(data) ? (big(0), big(0)) : (big(minimum(data)), big(maximum(data)))
    elseif nm == "stablehlo.iota"
        return (big(0), big(max(op.results[1].spec.mlir_shape[Int(op.attrs[:iota_dimension]) + 1] - 1, 0)))
    elseif nm == "stablehlo.get_dimension_size"
        return (big(0), big(typemax(Int32)))
    elseif nm in ("stablehlo.gather", "stablehlo.dynamic_slice")
        return xs[1]
    elseif nm == "stablehlo.dynamic_update_slice"
        return _hull(xs[1:2])
    elseif nm == "stablehlo.select"
        return _hull(xs[2:3])
    end
    any(isnothing, xs) && return nothing
    nm in _RANGE_SHAPE_OPS && return _hull(xs)
    nm == "stablehlo.convert" && return xs[1]
    ends(f) = (vs = [f(a, b) for a in xs[1] for b in xs[2]]; (minimum(vs), maximum(vs)))
    nm == "stablehlo.add" && return ends(+)
    nm == "stablehlo.subtract" && return ends(-)
    nm == "stablehlo.multiply" && return ends(*)
    nm == "stablehlo.maximum" && return max.(xs[1], xs[2])
    nm == "stablehlo.minimum" && return min.(xs[1], xs[2])
    nm == "stablehlo.clamp" && return min.(max.(xs[1], xs[2]), xs[3])
    nm == "stablehlo.negate" && return (-xs[1][2], -xs[1][1])
    m = maximum(abs, xs[1])
    nm == "stablehlo.abs" && return (big(0), m)
    nm == "stablehlo.divide" && return (-max(m, 1), max(m, 1))
    nm == "stablehlo.remainder" && return (-m, m)
    return nothing
end

# Fill `ctx.ranges` for the Int64 values of `ops`, and `ctx.saturated`: a sum that may leave Int32's
# range by a little, every use of which is an index a gather or a dynamic slice clamps to its array's
# bounds, is computed with saturation. No array has 2^31 elements, so the clamped index is the same.
function _i64_ranges!(ctx::_GpuCtx, ops::Vector{HloOp}, returns::Vector{Int})
    # the values used only as indices, backwards from the uses
    other = Set{Int}(returns)
    for op in Iterators.reverse(ops), (k, id) in enumerate(op.operands)
        index = op.name == "stablehlo.gather" ? k == 2 : op.name == "stablehlo.dynamic_slice" ? k >= 2 :
            op.name == "stablehlo.dynamic_update_slice" ? k >= 3 :
            op.name in ("stablehlo.reshape", "stablehlo.broadcast_in_dim", "stablehlo.transpose", "stablehlo.slice", "stablehlo.concatenate") && !(op.results[1].id in other)
        index || push!(other, id)
    end
    known(id) = haskey(ctx.ranges, id) ? ctx.ranges[id] : _type_range(ctx.val_specs[id].eltype)
    for op in ops
        any(r -> r.spec.eltype === Int64, op.results) || continue
        xs = _Range[known(id) for id in op.operands]
        if op.name in ("stablehlo.reduce", "stablehlo.reduce_window")
            _reduction_ranges!(ctx, op, xs)
            continue
        end
        length(op.results) == 1 || op.name == "stablehlo.optimization_barrier" || continue
        for (k, res) in enumerate(op.results)
            r = op.name == "stablehlo.optimization_barrier" ? xs[k] : _range_of(op, xs)
            if r !== nothing && !_fits32(r) && !(res.id in other) && op.name in ("stablehlo.add", "stablehlo.subtract") && all(_fits32, xs)
                push!(ctx.saturated, res.id)
                r = clamp.(r, typemin(Int32), typemax(Int32))
            end
            ctx.ranges[res.id] = r
        end
    end
    return nothing
end

# A reduction's results lie in the hull of its operands and initial values when the body keeps two values
# of that hull in it (induction over the steps), and a sum of n values in n times their range.
function _reduction_ranges!(ctx::_GpuCtx, op::HloOp, xs::Vector{_Range})
    n = length(op.results)
    reg = op.regions[1]
    dims = ctx.val_specs[op.operands[1]].mlir_shape
    count = op.name == "stablehlo.reduce" ? prod(d -> dims[Int(d) + 1], op.attrs[:dimensions]; init = 1) : prod(Int.(op.attrs[:window_dimensions]); init = 1)
    hull = _Range[_hull((xs[k], xs[n + k])) for k in 1:n]
    if n == 1 && length(reg.ops) == 1 && reg.ops[1].name == "stablehlo.add" && hull[1] !== nothing
        lo, hi = xs[1]
        hull[1] = (xs[2][1] + count * min(lo, 0), xs[2][2] + count * max(hi, 0))
        ctx.ranges[reg.ops[1].results[1].id] = hull[1]
    else
        local_ = Dict{Int,_Range}()
        for (k, a) in enumerate(reg.args)
            local_[a.id] = hull[mod1(k, n)]
        end
        for h in reg.ops
            length(h.results) == 1 || return nothing
            r = h.name == "stablehlo.constant" && !(h.results[1].spec.eltype <: Integer) ? nothing :
                _range_of(h, _Range[get(local_, id, nothing) for id in h.operands])
            local_[h.results[1].id] = r
            h.results[1].spec.eltype === Int64 && (ctx.ranges[h.results[1].id] = r)
        end
        for k in 1:n
            r = get(local_, reg.returns[k], nothing)
            r === nothing || hull[k] === nothing || hull[k][1] <= r[1] && r[2] <= hull[k][2] || (hull[k] = nothing)
            r === nothing && (hull[k] = nothing)
        end
    end
    for (k, r) in enumerate(op.results)
        r.spec.eltype === Int64 && (ctx.ranges[r.id] = hull[k])
    end
    return nothing
end

# ---- Kernels ----------------------------------------------------------------------------------------

const _WG = 64                    # invocations in a workgroup of a one-dimensional kernel
const _MAX_GROUPS = 65535         # WebGPU's default maxComputeWorkgroupsPerDimension
const _MAX_BINDINGS = 8           # its default maxStorageBuffersPerShaderStage

function _alloc_buf!(ctx::_GpuCtx, spec::TensorSpec, role::Symbol; const_bytes = nothing)::Int32
    id = Int32(length(ctx.buffers))
    blen = max(spec.len * 4, 4) # all WGSL storage elements are 4 bytes (f32/i32/u32)
    push!(ctx.buffers, WebGPUBufferSpec(id, spec.eltype, spec.mlir_shape, spec.julia_shape, spec.len, blen, role, const_bytes))
    return id
end

# A new buffer for the result `r`
function _result_buf!(ctx::_GpuCtx, r::HloVal)::Int32
    return ctx.val_to_buf[r.id] = _alloc_buf!(ctx, r.spec, :temp)
end

function _add_kernel!(ctx::_GpuCtx, name::String, decls::Vector{Tuple{String,DataType,Int32}}, nout::Int, entry::String, wgsl::String, groups::NTuple{2,Int})
    bindings = join([
        "@group(0) @binding($(k - 1)) var<storage, $(k > length(decls) - nout ? "read_write" : "read")> $nm: array<$(_wgsl_type(T))>;"
        for (k, (nm, T, _)) in enumerate(decls)
    ], "\n")
    text = string(bindings, "\n", _wgsl_with_defs(wgsl), "\n", entry)
    push!(ctx.kernels, WGSLKernel(Int32(length(ctx.kernels)), name, text, Int32[b for (_, _, b) in decls], Int32(groups[1]), Int32(groups[2]), Int32(1)))
    return nothing
end

# One invocation of `body` for each `idx` in 0:n-1. `decls` are the buffers' names, element types and ids,
# the `nout` last being written.
function _map_kernel!(ctx::_GpuCtx, op::HloOp, name::String, decls::Vector{Tuple{String,DataType,Int32}}, nout::Int, n::Int, body::String)
    n == 0 && return nothing
    length(decls) <= _MAX_BINDINGS || _refuse(ctx, op, "it needs $(length(decls)) buffers, WebGPU binds at most $_MAX_BINDINGS")
    groups = cld(n, _WG)
    gy = cld(groups, _MAX_GROUPS)
    gy <= _MAX_GROUPS && n <= typemax(UInt32) || _refuse(ctx, op, "an array of $n elements is too large")
    gx = gy == 1 ? groups : _MAX_GROUPS
    # a buffer the body does not read, as a sum over no elements does not, is named: a pipeline's layout holds only what its code names
    unread = join("\n  _ = &$nm;" for (nm, _, _) in decls if !occursin(Regex("\\b$nm\\b"), body))
    text = """
    @compute @workgroup_size($_WG)
    fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
      let idx = gid.x$(gy == 1 ? "" : " + gid.y * $(gx * _WG)u");
      if (idx >= $(n)u) { return; }$unread
    $body
    }"""
    _add_kernel!(ctx, name, decls, nout, "", text, (gx, gy))
    return nothing
end

# The coordinate along a dimension of size `dim` and stride `stride` of the linear index `i`
function _wcoord(i::String, stride::Int, dim::Int)::String
    dim == 1 && return "0u"
    return stride == 1 ? "($i % $(dim)u)" : "(($i / $(stride)u) % $(dim)u)"
end
_wsum(terms) = (ts = filter(!=("0u"), terms); isempty(ts) ? "0u" : join(ts, " + "))
_wmul(c::String, k::Int) = c == "0u" || k == 0 ? "0u" : k == 1 ? c : "($c * $(k)u)"

# Window attributes shared by convolution, reduce_window: strides, base and window dilations, low padding
function _window_attrs(op::HloOp, nd::Int, base::Symbol, win::Symbol)
    ints(k) = haskey(op.attrs, k) ? Int.(op.attrs[k]) : ones(Int, nd)
    lo = haskey(op.attrs, :padding) ? Int[Int(op.attrs[:padding].data[2d - 1]) for d in 1:nd] : zeros(Int, nd)
    return ints(:window_strides), ints(base), ints(win), lo
end

function _lower_gpu_op!(ctx::_GpuCtx, op::HloOp)
    nm = op.name
    for r in op.results
        why = _wgsl_unsupported(ctx, r)
        why === nothing || _refuse(ctx, op, why)
    end
    spec(id) = ctx.val_specs[id]
    buf(id) = ctx.val_to_buf[id]
    rd(name, id) = (name, spec(id).eltype, buf(id))
    alias!(r, id) = (ctx.val_to_buf[r.id] = buf(id); nothing)

    if nm == "stablehlo.constant"
        res = op.results[1]
        ctx.val_to_buf[res.id] = _alloc_buf!(ctx, res.spec, :const; const_bytes = _to_wgsl_bytes(op.attrs[:value].data, res.spec.eltype))
        return
    elseif nm == "stablehlo.reshape" || nm == "stablehlo.optimization_barrier"
        foreach(alias!, op.results, op.operands)
        return
    end

    isempty(op.results) && _refuse(ctx, op, "it has no result")
    res = op.results[1]
    T = res.spec.eltype
    N = res.spec.len
    out_dims = res.spec.mlir_shape
    out_st = _rm_strides(out_dims)

    if nm == "stablehlo.get_dimension_size"
        n = spec(op.operands[1]).mlir_shape[Int(op.attrs[:dimension]) + 1]
        ctx.val_to_buf[res.id] = _alloc_buf!(ctx, res.spec, :const; const_bytes = _to_wgsl_bytes([n], T))

    elseif nm == "stablehlo.iota"
        d = Int(op.attrs[:iota_dimension]) + 1
        o = _result_buf!(ctx, res)
        _map_kernel!(ctx, op, "iota_$(res.id)", [("out_buf", T, o)], 1, N,
            "  out_buf[idx] = $(_wgsl_wrap("$(_wgsl_type(T))($(_wcoord("idx", out_st[d], out_dims[d])))", T));")

    elseif nm in _ELEMENTWISE_OPS
        inTs = DataType[spec(id).eltype for id in op.operands]
        if nm in ("stablehlo.convert", "stablehlo.bitcast_convert") && inTs[1] === T
            alias!(res, op.operands[1])
            return
        end
        names = ["a_buf", "b_buf", "c_buf"]
        decls = Tuple{String,DataType,Int32}[rd(names[k], id) for (k, id) in enumerate(op.operands)]
        xs = String["$(names[k])[$(spec(id).len == 1 ? "0u" : "idx")]" for (k, id) in enumerate(op.operands)]
        e = if res.id in ctx.saturated
            nm == "stablehlo.add" ? "x_satadd($(xs[1]), $(xs[2]))" : "x_satsub($(xs[1]), $(xs[2]))"
        else
            _wgsl_expr(ctx, op, xs, inTs, T)
        end
        push!(decls, ("out_buf", T, _result_buf!(ctx, res)))
        _map_kernel!(ctx, op, "$(nm[11:end])_$(res.id)", decls, 1, N, "  out_buf[idx] = $e;")

    elseif nm in ("stablehlo.broadcast_in_dim", "stablehlo.transpose", "stablehlo.slice", "stablehlo.reverse", "stablehlo.dynamic_slice")
        # each output element is one input element: `src` is its linear index
        in_id = op.operands[1]
        in_dims = spec(in_id).mlir_shape
        in_st = _rm_strides(in_dims)
        decls = [rd("in_buf", in_id)]
        pre = String[]
        terms = String[]
        coord(d) = _wcoord("idx", out_st[d], out_dims[d])
        if nm == "stablehlo.broadcast_in_dim"
            for (k, d0) in enumerate(Int.(op.attrs[:broadcast_dimensions]))
                in_dims[k] == 1 || push!(terms, _wmul(coord(d0 + 1), in_st[k]))
            end
        elseif nm == "stablehlo.transpose"
            for (d, p) in enumerate(Int.(op.attrs[:permutation]))
                push!(terms, _wmul(coord(d), in_st[p + 1]))
            end
        elseif nm == "stablehlo.slice"
            starts, strides = Int.(op.attrs[:start_indices]), Int.(op.attrs[:strides])
            for d in 1:length(out_dims)
                push!(terms, _wmul("($(starts[d])u + $(coord(d)) * $(strides[d])u)", in_st[d]))
            end
        elseif nm == "stablehlo.reverse"
            rev = Set(Int.(op.attrs[:dimensions]))
            for d in 1:length(out_dims)
                push!(terms, _wmul((d - 1) in rev ? "($(out_dims[d] - 1)u - $(coord(d)))" : coord(d), out_st[d]))
            end
        else
            for d in 1:length(out_dims)
                in_dims[d] == out_dims[d] && (push!(terms, _wmul(coord(d), in_st[d])); continue)
                push!(decls, rd("s$(d)_buf", op.operands[1 + d]))
                push!(pre, "  let s$d = $(_wclamp("s$(d)_buf[0u]", spec(op.operands[1 + d]).eltype, in_dims[d] - out_dims[d]));")
                push!(terms, _wmul("(s$d + $(coord(d)))", in_st[d]))
            end
        end
        push!(decls, ("out_buf", T, _result_buf!(ctx, res)))
        _map_kernel!(ctx, op, "$(nm[11:end])_$(res.id)", decls, 1, N, join([pre; "  out_buf[idx] = in_buf[$(_wsum(terms))];"], "\n"))

    elseif nm == "stablehlo.dynamic_update_slice"
        in_id, upd_id = op.operands[1], op.operands[2]
        upd_dims = spec(upd_id).mlir_shape
        upd_st = _rm_strides(upd_dims)
        decls = [rd("in_buf", in_id), rd("upd_buf", upd_id)]
        lines = String[]
        conds = String["true"]
        terms = String[]
        for d in 1:length(out_dims)
            c = _wcoord("idx", out_st[d], out_dims[d])
            if out_dims[d] == upd_dims[d]
                push!(terms, _wmul(c, upd_st[d]))
                continue
            end
            push!(decls, rd("s$(d)_buf", op.operands[2 + d]))
            push!(lines, "  let s$d = $(_wclamp("s$(d)_buf[0u]", spec(op.operands[2 + d]).eltype, out_dims[d] - upd_dims[d]));")
            push!(lines, "  let c$d = $c;")
            push!(conds, "c$d >= s$d && c$d < s$d + $(upd_dims[d])u")
            push!(terms, _wmul("(c$d - s$d)", upd_st[d]))
        end
        push!(decls, ("out_buf", T, _result_buf!(ctx, res)))
        if spec(upd_id).len == 0
            alias!(res, in_id)
            return
        end
        push!(lines, "  if ($(join(conds, " && "))) { out_buf[idx] = upd_buf[$(_wsum(terms))]; } else { out_buf[idx] = in_buf[idx]; }")
        _map_kernel!(ctx, op, "dynamic_update_slice_$(res.id)", decls, 1, N, join(lines, "\n"))

    elseif nm == "stablehlo.gather"
        _gpu_gather!(ctx, op)

    elseif nm == "stablehlo.pad"
        in_id, pad_id = op.operands[1], op.operands[2]
        in_dims = spec(in_id).mlir_shape
        in_st = _rm_strides(in_dims)
        low = Int.(op.attrs[:edge_padding_low])
        interior = Int.(op.attrs[:interior_padding])
        lines = String[]
        conds = String["true"]
        terms = String[]
        for d in 1:length(out_dims)
            step = interior[d] + 1
            push!(lines, "  let r$d = i32($(_wcoord("idx", out_st[d], out_dims[d]))) - ($(low[d]));")
            push!(conds, "r$d >= 0 && (r$d % $step) == 0 && (r$d / $step) < $(in_dims[d])")
            push!(terms, _wmul("u32(r$d / $step)", in_st[d]))
        end
        push!(lines, "  if ($(join(conds, " && "))) { out_buf[idx] = in_buf[$(_wsum(terms))]; } else { out_buf[idx] = pad_buf[0u]; }")
        decls = [rd("in_buf", in_id), rd("pad_buf", pad_id), ("out_buf", T, _result_buf!(ctx, res))]
        _map_kernel!(ctx, op, "pad_$(res.id)", decls, 1, N, join(lines, "\n"))

    elseif nm == "stablehlo.concatenate"
        d = Int(op.attrs[:dimension]) + 1
        inner = out_st[d]
        o = _result_buf!(ctx, res)
        offset = 0
        for (k, id) in enumerate(op.operands)
            len = spec(id).mlir_shape[d]
            block = len * inner
            _map_kernel!(ctx, op, "concatenate_$(res.id)_$k", [rd("in_buf", id), ("out_buf", T, o)], 1, spec(id).len,
                "  out_buf[(idx / $(block)u) * $(out_dims[d] * inner)u + $(offset * inner)u + idx % $(block)u] = in_buf[idx];")
            offset += len
        end

    elseif nm == "stablehlo.dot_general"
        _gpu_dot_general!(ctx, op)

    elseif nm == "stablehlo.convolution"
        _gpu_convolution!(ctx, op)

    elseif nm == "stablehlo.reduce"
        _gpu_reduce!(ctx, op)

    elseif nm == "stablehlo.reduce_window"
        _gpu_reduce_window!(ctx, op)

    elseif nm in ("stablehlo.while", "stablehlo.if", "stablehlo.case")
        _refuse(ctx, op, "control flow on a computed value is not supported on WebGPU; use the backend :wasm_simd")
    else
        why = _why_unsupported(nm)
        _refuse(ctx, op, why == "this operation is not supported" ? "it is not supported on WebGPU; use the backend :wasm_simd" : why)
    end
    return
end

# An index operand clamped to 0:hi, as u32
function _wclamp(x::String, T::DataType, hi::Int)::String
    return _wgsl_type(T) == "i32" ? "u32(clamp($x, 0, $hi))" : "min($x, $(hi)u)"
end

function _gpu_gather!(ctx::_GpuCtx, op::HloOp)
    res = op.results[1]
    op_id, si_id = op.operands[1], op.operands[2]
    gd = op.attrs[:dimension_numbers]
    sizes = Int.(op.attrs[:slice_sizes])
    op_dims, si_dims, out_dims = ctx.val_specs[op_id].mlir_shape, ctx.val_specs[si_id].mlir_shape, res.spec.mlir_shape
    op_st, si_st, out_st = _rm_strides(op_dims), _rm_strides(si_dims), _rm_strides(out_dims)
    batch_dims = [d for d in 0:(length(out_dims) - 1) if !(d in gd.offset_dims)]
    whole = [d for d in 0:(length(op_dims) - 1) if !(d in gd.collapsed_slice_dims) && !(d in gd.operand_batching_dims)]
    si_batch = [d for d in 0:(length(si_dims) - 1) if d != gd.index_vector_dim]
    coord(d0) = _wcoord("idx", out_st[d0 + 1], out_dims[d0 + 1])
    lines = ["  let si = $(_wsum([_wmul(coord(batch_dims[k]), si_st[d + 1]) for (k, d) in enumerate(si_batch)]));"]
    stride = gd.index_vector_dim < length(si_dims) ? si_st[gd.index_vector_dim + 1] : 0
    parts = [String[] for _ in op_dims]
    for (k, d) in enumerate(gd.start_index_map)
        push!(lines, "  let s$d = $(_wclamp("si_buf[si + $((k - 1) * stride)u]", ctx.val_specs[si_id].eltype, op_dims[d + 1] - sizes[d + 1]));")
        push!(parts[d + 1], "s$d")
    end
    for (k, d) in enumerate(gd.offset_dims)
        push!(parts[whole[k] + 1], coord(d))
    end
    for (k, d) in enumerate(gd.operand_batching_dims)
        push!(parts[d + 1], coord(batch_dims[findfirst(==(gd.start_indices_batching_dims[k]), si_batch)]))
    end
    src = _wsum([_wmul(length(p) == 1 ? p[1] : (e = _wsum(p); e == "0u" ? e : "($e)"), op_st[d]) for (d, p) in enumerate(parts)])
    push!(lines, "  out_buf[idx] = in_buf[$src];")
    T = res.spec.eltype
    decls = [("in_buf", T, ctx.val_to_buf[op_id]), ("si_buf", ctx.val_specs[si_id].eltype, ctx.val_to_buf[si_id]), ("out_buf", T, _result_buf!(ctx, res))]
    _map_kernel!(ctx, op, "gather_$(res.id)", decls, 1, res.spec.len, join(lines, "\n"))
    return nothing
end

# acc + l * r in the element type T, wrapped to its width
function _wgsl_muladd(T::DataType, acc::String, l::String, r::String)::String
    return T === Bool ? "($acc | ($l & $r))" : _wgsl_wrap("($acc + $l * $r)", T)
end

function _gpu_dot_general!(ctx::_GpuCtx, op::HloOp)
    res = op.results[1]
    lhs, rhs = op.operands[1], op.operands[2]
    T = res.spec.eltype
    ctx.val_specs[lhs].eltype === T && ctx.val_specs[rhs].eltype === T || _refuse(ctx, op, "its operands and result differ in type")
    l_dims, r_dims = ctx.val_specs[lhs].mlir_shape, ctx.val_specs[rhs].mlir_shape
    dn = op.attrs[:dot_dimension_numbers]
    lb, rb, lc, rc = dn.lhs_batch, dn.rhs_batch, dn.lhs_contract, dn.rhs_contract
    l_free = [d for d in 0:(length(l_dims) - 1) if !(d in lb) && !(d in lc)]
    r_free = [d for d in 0:(length(r_dims) - 1) if !(d in rb) && !(d in rc)]
    wt, zero_ = _wgsl_type(T), _wgsl_lit(0, T)
    decls = [("lhs", T, ctx.val_to_buf[lhs]), ("rhs", T, ctx.val_to_buf[rhs]), ("out_buf", T, _result_buf!(ctx, res))]
    size_of(dims, ds) = Int[dims[d + 1] for d in ds]
    M, Nr, K = prod(size_of(l_dims, l_free); init = 1), prod(size_of(r_dims, r_free); init = 1), prod(size_of(l_dims, lc); init = 1)

    # Fast tiled 2D WGSL matmul when rank-2 with 1 contracting dim
    if isempty(lb) && length(l_dims) == 2 && length(r_dims) == 2 && length(lc) == 1 && M * Nr * K > 0 &&
       cld(M, 16) <= _MAX_GROUPS && cld(Nr, 16) <= _MAX_GROUPS
        a_idx = lc[1] == 1 ? "(row * $(K)u + k)" : "(k * $(M)u + row)"
        b_idx = rc[1] == 0 ? "(k * $(Nr)u + col)" : "(col * $(K)u + k)"
        entry = """
        const TILE: u32 = 16u;
        var<workgroup> tileA: array<$wt, 256>;
        var<workgroup> tileB: array<$wt, 256>;
        @compute @workgroup_size(16, 16)
        fn main(@builtin(global_invocation_id) gid: vec3<u32>, @builtin(local_invocation_id) lid: vec3<u32>) {
          let row = gid.y;
          let col = gid.x;
          var acc: $wt = $zero_;
          let numTiles = ($(K)u + TILE - 1u) / TILE;
          for (var t: u32 = 0u; t < numTiles; t = t + 1u) {
            let kA = t * TILE + lid.x;
            if (row < $(M)u && kA < $(K)u) {
              let k = kA;
              tileA[lid.y * TILE + lid.x] = lhs[$a_idx];
            } else {
              tileA[lid.y * TILE + lid.x] = $zero_;
            }
            let kB = t * TILE + lid.y;
            if (kB < $(K)u && col < $(Nr)u) {
              let k = kB;
              tileB[lid.y * TILE + lid.x] = rhs[$b_idx];
            } else {
              tileB[lid.y * TILE + lid.x] = $zero_;
            }
            workgroupBarrier();
            for (var i: u32 = 0u; i < TILE; i = i + 1u) {
              acc = $(_wgsl_muladd(T, "acc", "tileA[lid.y * TILE + i]", "tileB[i * TILE + lid.x]"));
            }
            workgroupBarrier();
          }
          if (row < $(M)u && col < $(Nr)u) {
            out_buf[row * $(Nr)u + col] = acc;
          }
        }"""
        _add_kernel!(ctx, "matmul_tiled_$(res.id)", decls, 1, entry, "", (cld(Nr, 16), cld(M, 16)))
        return nothing
    end

    # the linear index into an operand of the position `iv` in the dimensions `ds`
    l_st, r_st = _rm_strides(l_dims), _rm_strides(r_dims)
    function off(iv, ds, dims, st)
        sub = size_of(dims, ds)
        sst = _rm_strides(sub)
        return _wsum([_wmul(_wcoord(iv, sst[k], sub[k]), st[d + 1]) for (k, d) in enumerate(ds)])
    end
    loop = K == 0 ? "" : """
      for (var k: u32 = 0u; k < $(K)u; k = k + 1u) {
        acc = $(_wgsl_muladd(T, "acc", "lhs[lbase + $(off("k", lc, l_dims, l_st))]", "rhs[rbase + $(off("k", rc, r_dims, r_st))]"));
      }"""
    res.spec.len == 0 && return nothing
    _map_kernel!(ctx, op, "dot_general_$(res.id)", decls, 1, res.spec.len, """
      let b = idx / $(M * Nr)u;
      let m = (idx % $(M * Nr)u) / $(Nr)u;
      let n = idx % $(Nr)u;
      let lbase = $(off("b", lb, l_dims, l_st)) + $(off("m", l_free, l_dims, l_st));
      let rbase = $(off("b", rb, r_dims, r_st)) + $(off("n", r_free, r_dims, r_st));
      var acc: $wt = $zero_;
    $loop
      out_buf[idx] = acc;""")
    return nothing
end

# `lines` that leave in `name` the operand coordinate of a window's position `w` at output coordinate
# `o`, or skip an invocation that falls on padding or between dilated elements
function _window_coord!(lines::Vector{String}, name::String, o::String, w::String, stride::Int, base::Int, win::Int, lo::Int, dim::Int)
    push!(lines, "let raw_$name = i32($o * $(stride)u + $w * $(win)u) - ($lo);")
    push!(lines, "if (raw_$name < 0 || raw_$name % $base != 0 || raw_$name / $base >= $dim) { continue; }")
    push!(lines, "let $name = u32(raw_$name / $base);")
    return lines
end

function _gpu_convolution!(ctx::_GpuCtx, op::HloOp)
    res = op.results[1]
    lhs, rhs = op.operands[1], op.operands[2]
    T = res.spec.eltype
    ctx.val_specs[lhs].eltype === T && ctx.val_specs[rhs].eltype === T || _refuse(ctx, op, "its operands and result differ in type")
    l_dims, r_dims, o_dims = ctx.val_specs[lhs].mlir_shape, ctx.val_specs[rhs].mlir_shape, res.spec.mlir_shape
    any(iszero, (l_dims..., r_dims...)) && _refuse(ctx, op, "an empty operand is not supported on WebGPU")
    cd = op.attrs[:dimension_numbers]
    nd = length(cd.in_spatial)
    strides, l_dil, r_dil, lo = _window_attrs(op, nd, :lhs_dilation, :rhs_dilation)
    rev = haskey(op.attrs, :window_reversal) ? Bool.(op.attrs[:window_reversal]) : fill(false, nd)
    fg, bg = Int(get(op.attrs, :feature_group_count, 1)), Int(get(op.attrs, :batch_group_count, 1))
    l_st, r_st, o_st = _rm_strides(l_dims), _rm_strides(r_dims), _rm_strides(o_dims)
    C_in = div(l_dims[cd.in_feat + 1], fg)
    C_out = o_dims[cd.out_feat + 1]
    B_in = div(l_dims[cd.in_batch + 1], bg)
    o(d0) = _wcoord("idx", o_st[d0 + 1], o_dims[d0 + 1])
    body = String[
        "let oc = $(o(cd.out_feat));",
        "let ic_start = (oc / $(div(C_out, fg))u) * $(C_in)u;",
        "let ib = $(o(cd.out_batch)) + (oc / $(div(C_out, bg))u) * $(B_in)u;",
    ]
    append!(body, ["let os$d = $(o(cd.out_spatial[d]));" for d in 1:nd])
    push!(body, "var acc: $(_wgsl_type(T)) = $(_wgsl_lit(0, T));")
    for d in 1:nd
        kd = r_dims[cd.k_spatial[d] + 1]
        push!(body, "for (var ks$d: u32 = 0u; ks$d < $(kd)u; ks$d = ks$d + 1u) {")
        _window_coord!(body, "is$d", "os$d", "ks$d", strides[d], l_dil[d], r_dil[d], lo[d], l_dims[cd.in_spatial[d] + 1])
        push!(body, "let ke$d = $(rev[d] ? "$(kd - 1)u - ks$d" : "ks$d");")
    end
    l_sp = join(["ib * $(l_st[cd.in_batch + 1])u"; ["is$d * $(l_st[cd.in_spatial[d] + 1])u" for d in 1:nd]], " + ")
    r_sp = join(["oc * $(r_st[cd.k_out_feat + 1])u"; ["ke$d * $(r_st[cd.k_spatial[d] + 1])u" for d in 1:nd]], " + ")
    push!(body, "let l_sp = $l_sp;", "let r_sp = $r_sp;",
        "for (var ic: u32 = 0u; ic < $(C_in)u; ic = ic + 1u) {",
        "acc = $(_wgsl_muladd(T, "acc", "lhs[l_sp + (ic_start + ic) * $(l_st[cd.in_feat + 1])u]", "rhs[r_sp + ic * $(r_st[cd.k_in_feat + 1])u]"));",
        "}")
    append!(body, fill("}", nd))
    push!(body, "out_buf[idx] = acc;")
    decls = [("lhs", T, ctx.val_to_buf[lhs]), ("rhs", T, ctx.val_to_buf[rhs]), ("out_buf", T, _result_buf!(ctx, res))]
    _map_kernel!(ctx, op, "convolution_$(res.id)", decls, 1, res.spec.len, "  " * join(body, "\n  "))
    return nothing
end

# The buffers of a reduction of n operands, and the statements that start and finish its accumulators
function _reduction(ctx::_GpuCtx, op::HloOp)
    n = div(length(op.operands), 2)
    ins, inits = op.operands[1:n], op.operands[(n + 1):end]
    Ts = DataType[ctx.val_specs[id].eltype for id in ins]
    _check_region_types(ctx, op, op.regions[1], [Ts; Ts])
    decls = Tuple{String,DataType,Int32}[]
    append!(decls, [("in$(k)_buf", Ts[k], ctx.val_to_buf[ins[k]]) for k in 1:n])
    append!(decls, [("init$(k)_buf", Ts[k], ctx.val_to_buf[inits[k]]) for k in 1:n])
    append!(decls, [("out$(k)_buf", Ts[k], _result_buf!(ctx, op.results[k])) for k in 1:n])
    start = ["var acc$k = init$(k)_buf[0u];" for k in 1:n]
    finish = ["out$(k)_buf[idx] = acc$k;" for k in 1:n]
    # one step: the body on the accumulators and the elements at `src`, all read before any is written
    lines, vals = _wgsl_region(ctx, op, op.regions[1], [["acc$k" for k in 1:n]; ["in$(k)_buf[src]" for k in 1:n]], "r")
    step = [lines; ["let v$k = $(vals[k]);" for k in 1:n]; ["acc$k = v$k;" for k in 1:n]]
    return n, decls, start, step, finish
end

function _gpu_reduce!(ctx::_GpuCtx, op::HloOp)
    res = op.results[1]
    in_dims = ctx.val_specs[op.operands[1]].mlir_shape
    red = sort!(Int.(op.attrs[:dimensions]))
    kept = [d for d in 0:(length(in_dims) - 1) if !(d in red)]
    in_st, out_st = _rm_strides(in_dims), _rm_strides(res.spec.mlir_shape)
    sizes = Int[in_dims[d + 1] for d in red]
    r_st = _rm_strides(sizes)
    R = prod(sizes; init = 1)
    n, decls, start, step, finish = _reduction(ctx, op)
    base = _wsum([_wmul(_wcoord("idx", out_st[k], res.spec.mlir_shape[k]), in_st[d + 1]) for (k, d) in enumerate(kept)])
    at = _wsum([_wmul(_wcoord("ri", r_st[k], sizes[k]), in_st[d + 1]) for (k, d) in enumerate(red)])
    loop = R == 0 ? String[] : ["for (var ri: u32 = 0u; ri < $(R)u; ri = ri + 1u) {"; "let src = base + $at;"; step; "}"]
    body = ["let base = $base;"; start; loop; finish]
    _map_kernel!(ctx, op, "reduce_$(res.id)", decls, n, res.spec.len, "  " * join(body, "\n  "))
    return nothing
end

function _gpu_reduce_window!(ctx::_GpuCtx, op::HloOp)
    res = op.results[1]
    in_dims, out_dims = ctx.val_specs[op.operands[1]].mlir_shape, res.spec.mlir_shape
    nd = length(in_dims)
    win = Int.(op.attrs[:window_dimensions])
    strides, b_dil, w_dil, lo = _window_attrs(op, nd, :base_dilations, :window_dilations)
    in_st, out_st, win_st = _rm_strides(in_dims), _rm_strides(out_dims), _rm_strides(win)
    n, decls, start, step, finish = _reduction(ctx, op)
    loop = String["for (var wi: u32 = 0u; wi < $(prod(win; init = 1))u; wi = wi + 1u) {"]
    for d in 1:nd
        _window_coord!(loop, "ic$d", _wcoord("idx", out_st[d], out_dims[d]), _wcoord("wi", win_st[d], win[d]), strides[d], b_dil[d], w_dil[d], lo[d], in_dims[d])
    end
    push!(loop, "let src = $(_wsum([_wmul("ic$d", in_st[d]) for d in 1:nd]));")
    body = [start; loop; step; "}"; finish]
    _map_kernel!(ctx, op, "reduce_window_$(res.id)", decls, n, res.spec.len, "  " * join(body, "\n  "))
    return nothing
end

# ---- Module -----------------------------------------------------------------------------------------

function generate_webgpu_module(hlo::HloModule; name::String = "run", baked_arg_values::Dict{Int,Vector} = Dict{Int,Vector}())
    ctx = _GpuCtx(:webgpu, Dict{Int,TensorSpec}(), WebGPUBufferSpec[], Dict{Int,Int32}(), WGSLKernel[], Dict{Int,_Range}(), Set{Int}())
    ops, returns = _inline_calls(hlo)
    for a in hlo.main.args
        ctx.val_specs[a.id] = a.spec
    end
    for op in ops, r in op.results
        ctx.val_specs[r.id] = r.spec
    end
    # an Int64 argument is checked where it is passed: the JavaScript refuses one out of Int32's range
    for (i, a) in enumerate(hlo.main.args)
        a.spec.eltype === Int64 || continue
        ctx.ranges[a.id] = haskey(baked_arg_values, i) ? big.(extrema(baked_arg_values[i]; init = (0, 0))) : _type_range(Int32)
    end
    _i64_ranges!(ctx, ops, returns)

    # Allocate input & baked-constant buffers for main args
    input_buf_ids = Int32[]
    input_layouts = BufferLayout[]
    for (i, a) in enumerate(hlo.main.args)
        why = _wgsl_unsupported(ctx, a)
        why === nothing || throw(UnsupportedReactantOp("argument $i of @main", :webgpu, why, "", ""))
        if haskey(baked_arg_values, i)
            cbytes = _to_wgsl_bytes(baked_arg_values[i], a.spec.eltype)
            ctx.val_to_buf[a.id] = _alloc_buf!(ctx, a.spec, :const; const_bytes = cbytes)
        else
            bid = _alloc_buf!(ctx, a.spec, :input)
            ctx.val_to_buf[a.id] = bid
            push!(input_buf_ids, bid)
            push!(input_layouts, BufferLayout(length(input_buf_ids), a.spec.eltype, a.spec.mlir_shape, a.spec.julia_shape, a.spec.len, Int32(0), Int32(a.spec.len * 4)))
        end
    end

    foreach(op -> _lower_gpu_op!(ctx, op), ops)
    buffers, kernels = ctx.buffers, ctx.kernels

    output_buf_ids = Int32[ctx.val_to_buf[id] for id in returns]
    output_layouts = BufferLayout[]
    for (idx, id) in enumerate(returns)
        sp = ctx.val_specs[id]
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

    js_glue = _generate_webgpu_js_runtime(buffers, kernels, input_buf_ids, output_buf_ids, input_layouts, output_layouts, name)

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

# The JavaScript array of the 32-bit elements a buffer holds
_js_gpu_array(T::DataType)::String = Dict("f32" => "Float32Array", "i32" => "Int32Array", "u32" => "Uint32Array")[_wgsl_type(T)]

function _generate_webgpu_js_runtime(
    buffers::Vector{WebGPUBufferSpec},
    kernels::Vector{WGSLKernel},
    input_buf_ids::Vector{Int32},
    output_buf_ids::Vector{Int32},
    input_layouts::Vector{BufferLayout},
    output_layouts::Vector{BufferLayout},
    name::String,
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
        "  { bufferId: $(input_buf_ids[i]), typedArray: $(_js_typed_array(l.eltype)), gpuArray: $(_js_gpu_array(l.eltype)), length: $(l.len), juliaShape: [$(join(l.julia_shape, ", "))] }"
        for (i, l) in enumerate(input_layouts)
    ], ",\n")
    out_meta = join([
        "  { bufferId: $(output_buf_ids[i]), typedArray: $(_js_typed_array(l.eltype)), gpuArray: $(_js_gpu_array(l.eltype)), length: $(l.len), byteLength: $(l.byte_length), juliaShape: [$(join(l.julia_shape, ", "))] }"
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
        // the largest buffer can need more than WebGPU's default limits (128 MiB a binding)
        const largest = Math.max(4, ...BUFFERS.map((b) => b.byteLength));
        const requiredLimits = {};
        if (largest > 134217728) requiredLimits.maxStorageBufferBindingSize = largest;
        if (largest > 268435456) requiredLimits.maxBufferSize = largest;
        device = await adapter.requestDevice({ requiredLimits });
      }
      // WebGPU reports a mistake to an error scope and carries on with empty results
      async function checked(what, f) {
        device.pushErrorScope("out-of-memory");
        device.pushErrorScope("validation");
        let result, thrown;
        try { result = await f(); } catch (e) { thrown = e; }
        const errors = [await device.popErrorScope(), await device.popErrorScope()];
        if (thrown) throw thrown;
        for (const e of errors) if (e) throw new Error(`WebGPU \${what}: \${e.message}`);
        return result;
      }
      const { gpuBuffers, readbackBuffers, pipelines } = await checked("setup", () => {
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
      return { gpuBuffers, readbackBuffers, pipelines };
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
      const wasmRun = instance.exports["$(escape_string(name))"];

      function submit(inputs, readback) {
        if (inputs.length !== INPUT_LAYOUT.length) {
          throw new Error(`Expected \${INPUT_LAYOUT.length} inputs, got \${inputs.length}`);
        }
        for (let i = 0; i < INPUT_LAYOUT.length; i++) {
          const spec = INPUT_LAYOUT[i];
          if (inputs[i].length !== spec.length) {
            throw new Error(`Input \${i} holds \${inputs[i].length} elements, expected \${spec.length}`);
          }
          if (spec.length === 0) continue;
          let arr = inputs[i];
          if (spec.typedArray === BigInt64Array) {
            arr = Int32Array.from(arr, Number);
            arr.forEach((x, k) => {
              if (BigInt(x) !== BigInt(inputs[i][k])) throw new RangeError(`Input \${i} holds \${inputs[i][k]}, which does not fit in the GPU's 32 bits`);
            });
          } else if (!(arr instanceof spec.gpuArray)) {
            arr = spec.gpuArray.from(arr);
          }
          device.queue.writeBuffer(gpuBuffers[spec.bufferId], 0, arr);
        }
        activeEncoder = device.createCommandEncoder();
        wasmRun();
        if (readback) {
          OUTPUT_LAYOUT.forEach((o, i) => {
            if (o.length > 0) activeEncoder.copyBufferToBuffer(gpuBuffers[o.bufferId], 0, readbackBuffers[i], 0, o.byteLength);
          });
        }
        device.queue.submit([activeEncoder.finish()]);
        activeEncoder = null;
        return device.queue.onSubmittedWorkDone();
      }

      async function execute(...inputs) {
        await checked("run", () => submit(inputs, true));
        const outputs = [];
        for (let i = 0; i < OUTPUT_LAYOUT.length; i++) {
          const o = OUTPUT_LAYOUT[i];
          await readbackBuffers[i].mapAsync(GPUMapMode.READ);
          const words = new o.gpuArray(readbackBuffers[i].getMappedRange().slice(0, o.byteLength));
          readbackBuffers[i].unmap();
          outputs.push(o.gpuArray === o.typedArray ? words : o.typedArray === BigInt64Array ? BigInt64Array.from(words, BigInt) : o.typedArray.from(words));
        }
        return outputs.length === 1 ? outputs[0] : outputs;
      }

      async function executeNoReadback(...inputs) {
        await checked("run", () => submit(inputs, false));
      }

      return { device, instance, run: execute, runNoReadback: executeNoReadback, KERNELS, BUFFERS, INPUT_LAYOUT, OUTPUT_LAYOUT };
    }
    """
end
