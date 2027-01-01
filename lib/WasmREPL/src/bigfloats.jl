# MPFR for big floats (base/mpfr.jl), by this runtime's own, as big integers go by its GMP. A number is a memory of words that begins with
# MPFR's record, the same in the page's object and in this Julia's: the precision, the sign, the exponent, an address no one but the C
# library reads, then the digits.

const MPFR = Base.MPFR
const Rounding = Base.MPFR.MPFRRoundingMode
function read_float(@nospecialize(x))::BigFloat
    local p = as_ptr(x); local T = T_.prims[9]::PData
    local out = BigFloat(; precision = (load(p, T, 0)::UInt64) % Int64)
    local d = getfield(out, :d)
    for i in 2:length(d); i == 4 || (d[i] = load(p, T, i - 1)::UInt64); end
    return out
end
"A number to write an answer to: of the precision the page's has."
room_for(@nospecialize(x))::BigFloat = BigFloat(; precision = (load(as_ptr(x), T_.prims[9]::PData, 0)::UInt64) % Int64)
function write_float!(@nospecialize(x), v::BigFloat)::Nothing
    local p = as_ptr(x); local T = T_.prims[9]::PData; local d = getfield(v, :d)
    for i in 2:length(d); i == 4 || store!(p, T, d[i], i - 1); end
    return nothing
end
rounding_of(@nospecialize(x))::Rounding = Rounding(count_of(x))

const LIBMPFR = MPFR.libmpfr
const BF, BI = Ref{BigFloat}, Ref{BigInt}
# each kind of call: the C type of its operands and how one is read out of the page; every one writes a number and rounds
for (kind, types, reads, names) in (
    (:of_float, (BF,), (:read_float,), (:set, :neg, :sqrt, :log, :log2, :log10, :log1p, :exp, :exp2, :exp10, :expm1, :cosh, :sinh, :tanh, :sech, :csch, :coth, :cbrt, :sin, :cos, :tan, :sec, :csc, :acos, :asin,
        :atan, :acosh, :asinh, :atanh, :sinpi, :cospi, :tanpi,
        :erf, :erfc, :gamma, :lngamma, :digamma, :eint, :zeta, :j0, :j1, :y0, :y1, :ai)),       # (SpecialFunctions.jl's)
    (:of_floats, (BF, BF), (:read_float, :read_float), (:add, :sub, :mul, :div, :pow, :hypot, :fmod, :remainder, :atan2, :copysign, :beta, :gamma_inc)),
    (:of_long_and_float, (Clong, BF), (:slong, :read_float), (:jn, :yn)),
    (:of_float_ulong, (BF, Culong), (:read_float, :ulong), (:add_ui, :sub_ui, :mul_ui, :div_ui, :pow_ui, :mul_2ui, :sinu, :cosu, :tanu, :asinu, :acosu, :atanu)),
    (:of_float_long, (BF, Clong), (:read_float, :slong), (:add_si, :sub_si, :mul_si, :div_si, :pow_si, :mul_2si)),
    (:of_float_double, (BF, Cdouble), (:read_float, :real_of), (:add_d, :sub_d, :mul_d, :div_d)),
    (:of_float_big, (BF, BI), (:read_float, :read_big), (:add_z, :sub_z, :mul_z, :div_z, :pow_z)),
    (:of_ulong_float, (Culong, BF), (:ulong, :read_float), (:ui_sub, :ui_div)),
    (:of_long_float, (Clong, BF), (:slong, :read_float), (:si_sub, :si_div)),
    (:of_double_float, (Cdouble, BF), (:real_of, :read_float), (:d_sub, :d_div)),
    (:of_number, (Culong,), (:ulong,), (:set_ui, :fac_ui)), (:of_long, (Clong,), (:slong,), (:set_si,)), (:of_double, (Cdouble,), (:real_of,), (:set_d,)), (:of_big, (BI,), (:read_big,), (:set_z,)))
    local xs = [Symbol(:x, i) for i in eachindex(types)]
    @eval function $kind(n::Symbol, a::Vector{Any})::Union{Nothing,Int32}
        n in $(names) || return nothing
        local z = room_for(a[2]); local r = rounding_of(a[$(3 + length(types))])
        $([:(local $x = $f(a[$(2 + i)])) for (i, (x, f)) in enumerate(zip(xs, reads))]...)
        local t = Int32(0)
        $([:(n === $(QuoteNode(f)) && (t = ccall(($(string(:mpfr_, f)), LIBMPFR), Int32, (BF, $(types...), Rounding), z, $(xs...), r))) for f in names]...)
        write_float!(a[2], z)
        return t
    end
end
real_of(@nospecialize(x))::Float64 = x::Float64
# (with no rounding of their own)
for (kind, names) in ((:to_whole, (:roundeven, :ceil, :floor, :trunc, :round)),)
    @eval function $kind(n::Symbol, a::Vector{Any})::Union{Nothing,Int32}
        n in $(names) || return nothing
        local z, x, t = room_for(a[2]), read_float(a[3]), Int32(0)
        $([:(n === $(QuoteNode(f)) && (t = ccall(($(string(:mpfr_, f)), LIBMPFR), Int32, (BF, BF), z, x))) for f in names]...)
        write_float!(a[2], z)
        return t
    end
end
function mpfr(n::Symbol, a::Vector{Any})
    local f = Symbol(String(n)[6:end])
    for t in (of_float(f, a), of_floats(f, a), of_long_and_float(f, a), of_float_ulong(f, a), of_float_long(f, a), of_float_double(f, a), of_float_big(f, a), of_ulong_float(f, a), of_long_float(f, a), of_double_float(f, a),
        of_number(f, a), of_long(f, a), of_double(f, a), of_big(f, a), to_whole(f, a)); t === nothing || return t; end
    if f === :custom_get_size
        return UInt64(8 * ((count_of(a[2]) + 63) >> 6))
    elseif f === :get_prec
        return count_of(load(as_ptr(a[2]), T_.prims[9]::PData, 0))
    elseif f === :get_exp
        return count_of(load(as_ptr(a[2]), T_.prims[9]::PData, 2))
    elseif f === :set_emin || f === :set_emax || f === :get_emin || f === :get_emax || f === :get_emin_min || f === :get_emin_max || f === :get_emax_min || f === :get_emax_max
        return f === :set_emin || f === :set_emax ? Int32(0) : f === :get_emax || f === :get_emax_max || f === :get_emin_max ? (1 << 62) - 1 : 1 - (1 << 62)      # (all it holds)
    elseif f === :equal_p || f === :less_p || f === :lessequal_p || f === :greater_p || f === :greaterequal_p
        local x, y = read_float(a[2]), read_float(a[3])
        return Int32(f === :equal_p ? x == y : f === :less_p ? x < y : f === :lessequal_p ? x <= y : f === :greater_p ? y < x : y <= x)
    elseif f === :cmp_si
        return Int32(cmp(read_float(a[2]), slong(a[3])))
    elseif f === :cmp_ui
        return Int32(cmp(read_float(a[2]), ulong(a[3])))
    elseif f === :cmp_d
        return Int32(cmp(read_float(a[2]), a[3]::Float64))
    elseif f === :cmp_z
        return Int32(cmp(read_float(a[2]), read_big(a[3])))
    elseif f === :integer_p
        return Int32(isinteger(read_float(a[2])))
    elseif f === :nextabove || f === :nextbelow
        local x = read_float(a[2])
        f === :nextabove ? ccall(("mpfr_nextabove", LIBMPFR), Int32, (BF,), x) : ccall(("mpfr_nextbelow", LIBMPFR), Int32, (BF,), x)
        write_float!(a[2], x)
        return nothing
    elseif f === :get_z
        local out, x, r = BigInt(), read_float(a[3]), rounding_of(a[4])
        local t = ccall(("mpfr_get_z", LIBMPFR), Int32, (BI, BF, Rounding), out, x, r)
        write_big!(a[2], out)
        return t
    elseif f === :const_pi || f === :const_log2 || f === :const_euler || f === :const_catalan
        local z, r = room_for(a[2]), rounding_of(a[3])
        local t = f === :const_pi ? ccall(("mpfr_const_pi", LIBMPFR), Int32, (BF, Rounding), z, r) : f === :const_log2 ? ccall(("mpfr_const_log2", LIBMPFR), Int32, (BF, Rounding), z, r) :
            f === :const_euler ? ccall(("mpfr_const_euler", LIBMPFR), Int32, (BF, Rounding), z, r) : ccall(("mpfr_const_catalan", LIBMPFR), Int32, (BF, Rounding), z, r)
        write_float!(a[2], z)
        return t
    elseif f === :sin_cos || f === :modf
        local y, z, x, r = room_for(a[2]), room_for(a[3]), read_float(a[4]), rounding_of(a[5])
        local t = f === :modf ? ccall(("mpfr_modf", LIBMPFR), Int32, (BF, BF, BF, Rounding), y, z, x, r) : ccall(("mpfr_sin_cos", LIBMPFR), Int32, (BF, BF, BF, Rounding), y, z, x, r)
        write_float!(a[2], y); write_float!(a[3], z)
        return t
    elseif f === :fma || f === :atan2u
        local z, x, y = room_for(a[2]), read_float(a[3]), read_float(a[4])
        local t = f === :fma ? ccall(("mpfr_fma", LIBMPFR), Int32, (BF, BF, BF, BF, Rounding), z, x, y, read_float(a[5]), rounding_of(a[6])) :
            ccall(("mpfr_atan2u", LIBMPFR), Int32, (BF, BF, BF, Culong, Rounding), z, x, y, ulong(a[5]), rounding_of(a[6]))
        write_float!(a[2], z)
        return t
    elseif f === :frexp
        local x = read_float(a[4]); local z = room_for(a[3])
        local e = Ref{Clong}(0)
        local t = ccall(("mpfr_frexp", LIBMPFR), Int32, (Ptr{Clong}, BF, BF, Rounding), e, z, x, rounding_of(a[5]))
        store!(as_ptr(a[2]), T_.prims[8]::PData, Int(e[]), 0); write_float!(a[3], z)
        return t
    elseif f === :lgamma
        local x = read_float(a[4]); local z = room_for(a[2])
        local e = Ref{Cint}(0)
        local t = ccall(("mpfr_lgamma", LIBMPFR), Int32, (BF, Ptr{Cint}, BF, Rounding), z, e, x, rounding_of(a[5]))
        write_float!(a[2], z); store!(as_ptr(a[3]), T_.prims[6]::PData, e[], 0)
        return t
    elseif f === :set_str
        local v = tryparse(BigFloat, c_string(as_ptr(a[3])); base = count_of(a[4]), precision = precision(room_for(a[2])), rounding = rounding_of(a[5]))
        v === nothing && return Int32(-1)
        write_float!(a[2], v)
        return Int32(0)
    elseif f === :asprintf
        local s = MPFR.string_mpfr(read_float(a[4]), c_string(as_ptr(a[3])))
        store!(as_ptr(a[2]), pointee(as_ptr(a[2])), PPtr(pointee(as_ptr(a[2])), s, 0), 0)
        return Int32(ncodeunits(s))
    elseif f === :free_str || f === :clear_flags
        f === :clear_flags && MPFR.clear_flags()
        return nothing
    elseif endswith(String(f), "_p")                         # (the flags, which are this library's)
        return Int32(f === :underflow_p ? MPFR.had_underflow() : f === :overflow_p ? MPFR.had_overflow() : f === :divby0_p ? MPFR.had_divbyzero() : f === :nanflag_p ? MPFR.had_nan() :
            f === :inexflag_p ? MPFR.had_inexact_exception() : MPFR.had_range_exception())
    elseif f === :get_version || f === :get_patches
        return PPtr(a[1]::PData, f === :get_version ? "4.2.2" : "", 0)
    end
    err(:ErrorException, string("the page has no C function `", n, "`"))
end
