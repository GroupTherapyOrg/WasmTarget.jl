# Julia's intrinsic functions on the page's values (julia/src/runtime_intrinsics.c). An integer of any width is worked on as its bits;
# the widths programs use most have a way of their own.

const INTRINSICS = Symbol[:bitcast, :neg_int, :add_int, :sub_int, :mul_int, :sdiv_int, :udiv_int, :srem_int, :urem_int, :neg_float, :add_float, :sub_float, :mul_float,
    :div_float, :min_float, :max_float, :fma_float, :muladd_float, :neg_float_fast, :add_float_fast, :sub_float_fast, :mul_float_fast, :div_float_fast, :min_float_fast,
    :max_float_fast, :eq_int, :ne_int, :slt_int, :ult_int, :sle_int, :ule_int, :eq_float, :ne_float, :lt_float, :le_float, :eq_float_fast, :ne_float_fast, :lt_float_fast,
    :le_float_fast, :fpiseq, :and_int, :or_int, :xor_int, :not_int, :shl_int, :lshr_int, :ashr_int, :bswap_int, :ctpop_int, :ctlz_int, :cttz_int, :sext_int, :zext_int,
    :trunc_int, :fptoui, :fptosi, :uitofp, :sitofp, :fptrunc, :fpext, :checked_sadd_int, :checked_uadd_int, :checked_ssub_int, :checked_usub_int, :checked_smul_int,
    :checked_umul_int, :checked_sdiv_int, :checked_udiv_int, :checked_srem_int, :checked_urem_int, :abs_float, :copysign_float, :flipsign_int, :ceil_llvm, :floor_llvm,
    :trunc_llvm, :rint_llvm, :sqrt_llvm, :sqrt_llvm_fast, :add_ptr, :sub_ptr, :pointerref, :pointerset, :atomic_fence, :atomic_pointerref, :atomic_pointerset,
    :atomic_pointerswap, :atomic_pointermodify, :atomic_pointerreplace, :cglobal, :llvmcall, :have_fma, :cpu_supports, :cglobal_auto]

width(@nospecialize(x))::Int = (local c = prim_code(x); c > 0 ? WIDTHS[c] : x isa PBits ? bit_width(x.type) : x isa PIntrinsic ? 32 : 64)
low(u::UInt128, w::Int)::UInt128 = w >= 128 ? u : u & ((UInt128(1) << w) - UInt128(1))
sign(u::UInt128, w::Int)::Int128 = w >= 128 ? u % Int128 : ((u << (128 - w)) % Int128) >> (128 - w)
"The bits `u` as a number of the type of `x`."
like(@nospecialize(x), u::UInt128) = (local c = prim_code(x); c > 0 ? of_code(c, u) : of_bits(type_of(x)::PData, low(u, width(x))))
small_low(u::UInt64, w::Int)::UInt64 = w >= 64 ? u : u & ((UInt64(1) << w) - UInt64(1))
small_sign(u::UInt64, w::Int)::Int64 = ((u << (64 - w)) % Int64) >> (64 - w)
wants(f::Symbol) = err(:ErrorException, string(f, ": value is not a primitive type"))
is_prim(@nospecialize(x))::Bool = x isa Prim || x isa PBits || x isa PPtr || x isa PIntrinsic

pointee(p::PPtr)::PData = p.type.params[1]::PData
function intrinsic(c::Int, a::Vector{Any})       # a[1] is the intrinsic itself; the codes are Julia's, from 0
    local x = length(a) > 1 ? a[2] : nothing
    if c == 0
        x isa PData || type_error(:bitcast, KINDS.DataType, x)
        local y = a[3]
        y isa PPtr && x.name === T_.Ptr && return PPtr(x, y.base, y.at)
        local k, p = code_of(x), prim_code(y)
        is_small(k) && is_small(p) && WIDTHS[k] == WIDTHS[p] && return of_small(k, small_bits(y))
        is_prim(y) || err(:ErrorException, "bitcast: value not a primitive type")
        bit_width(x) == width(y) || err(:ErrorException, "bitcast: argument bitsize does not match bitsize of target type")
        width(y) > 128 && return of_words(x, words_of(y))
        return of_bits(x, prim_bits(y))
    elseif 25 <= c <= 30 || 1 <= c <= 8 || 40 <= c <= 50 || c == 72 || 60 <= c <= 69
        return integer(c, x, length(a) > 2 ? a[3] : x)
    elseif 9 <= c <= 24 || 31 <= c <= 39 || c == 70 || c == 71 || 73 <= c <= 78
        return float(c, a)
    elseif 51 <= c <= 59
        return converted(c, x::PData, a[3])
    elseif c == 79 || c == 80
        local n = (prim_bits(a[3]) % UInt64) % Int64
        local p = x::PPtr
        return PPtr(p.type, p.base, c == 79 ? p.at + n : p.at - n)
    elseif c == 81
        local p = x::PPtr
        return load(p, pointee(p), a[3]::Int - 1)
    elseif c == 82
        local p = x::PPtr; local E = p.type.params[1]
        is_a(a[3], E) || type_error(:pointerset, E, a[3])
        store!(p, E::PData, a[3], a[4]::Int - 1)
        return x
    elseif c == 83
        return nothing
    elseif c == 84
        local p = x::PPtr
        return load(p, pointee(p), 0)
    elseif c == 85
        local p = x::PPtr
        store!(p, pointee(p), a[3], 0)
        return p
    elseif 86 <= c <= 88
        local p = x::PPtr; local E = pointee(p)
        local old = load(p, E, 0)
        if c == 86
            store!(p, E, a[3], 0)
            return old
        elseif c == 87
            local new = call(Any[a[3], old, a[4]])
            store!(p, E, new, 0)
            return pair_of(E, old, new)
        end
        local same = values_egal(old, a[3])
        same && store!(p, E, a[4], 0)
        return replaced(E, old, same)
    elseif c == 90
        return llvmcall(a)
    elseif c == 91 || c == 92
        return false
    end
    err(:ErrorException, string("the intrinsic ", INTRINSICS[c + 1], " has no meaning in a page"))
end

function integer(c::Int, @nospecialize(x), @nospecialize(y))
    if x isa Int64 && y isa Int64
        c == 2 && return x + y
        c == 3 && return x - y
        c == 4 && return x * y
        c == 25 && return x == y
        c == 27 && return x < y
        c == 29 && return x <= y
        c == 26 && return x != y
        c == 1 && return -x
        c == 40 && return x & y
        c == 28 && return x % UInt64 < y % UInt64
        c == 60 && return PTuple(Any[x + y, Base.add_with_overflow(x, y)[2]])
        c == 62 && return PTuple(Any[x - y, Base.sub_with_overflow(x, y)[2]])
        c == 64 && return PTuple(Any[x * y, Base.mul_with_overflow(x, y)[2]])
    elseif x isa Bool && c == 43
        return !x
    elseif x isa Bool && y isa Bool
        c == 40 && return x & y
        c == 41 && return x | y
    elseif x isa UInt8 && y isa UInt8
        c == 25 && return x == y
        c == 28 && return x < y
        c == 30 && return x <= y
    end
    local p, q = prim_code(x), prim_code(y)
    is_small(p) && is_small(q) && !(60 <= c <= 65) && (44 <= c <= 46 || WIDTHS[p] == WIDTHS[q]) && return small_integer(c, p, small_bits(x), small_bits(y), WIDTHS[p])
    return wide_integer(c, x, y)
end
"An operation on numbers of `w` bits, 64 at most: `a` one of the type at `k` in `PRIMS`."
function small_integer(c::Int, k::Int, a::UInt64, b::UInt64, w::Int)
    c == 2 && return of_small(k, a + b)
    c == 3 && return of_small(k, a - b)
    c == 25 && return a == b
    c == 26 && return a != b
    c == 28 && return a < b
    c == 30 && return a <= b
    c == 27 && return small_sign(a, w) < small_sign(b, w)
    c == 29 && return small_sign(a, w) <= small_sign(b, w)
    c == 40 && return of_small(k, a & b)
    c == 41 && return of_small(k, a | b)
    c == 42 && return of_small(k, a ⊻ b)
    c == 43 && return of_small(k, ~a)
    c == 44 && return of_small(k, b >= w ? UInt64(0) : a << (b % Int))
    c == 45 && return of_small(k, b >= w ? UInt64(0) : a >> (b % Int))
    c == 46 && return of_small(k, (small_sign(a, w) >> (min(b, UInt64(w - 1)) % Int)) % UInt64)
    c == 4 && return of_small(k, a * b)
    c == 1 && return of_small(k, -a)
    c == 47 && return of_small(k, bswap(a) >> (64 - w))
    c == 48 && return of_small(k, count_ones(a) % UInt64)
    c == 49 && return of_small(k, (leading_zeros(a) - (64 - w)) % UInt64)
    c == 50 && return of_small(k, (a == 0 ? w : trailing_zeros(a)) % UInt64)
    c == 72 && return of_small(k, small_sign(b, w) < 0 ? -a : a)
    b == 0 && err(:DivideError)
    (c == 6 || c == 67) && return of_small(k, div(a, b))
    (c == 8 || c == 69) && return of_small(k, rem(a, b))
    local n, d = small_sign(a, w), small_sign(b, w)
    if d == -1                                               # (the least number has no opposite)
        (c == 7 || c == 68) && return of_small(k, UInt64(0))
        a == UInt64(1) << (w - 1) && err(:DivideError)
        return of_small(k, -a)
    end
    return of_small(k, (c == 5 || c == 66 ? div(n, d) : rem(n, d)) % UInt64)
end
function wide_integer(c::Int, @nospecialize(x), @nospecialize(y))
    is_prim(x) && is_prim(y) || wants(INTRINSICS[c + 1])
    local w = width(x)
    44 <= c <= 46 || width(y) == w || err(:ErrorException, string(INTRINSICS[c + 1], ": types of a and b must match"))
    (w > 128 || width(y) > 128) && return words_integer(c, x, y)
    local a, b = prim_bits(x), prim_bits(y)
    c == 1 && return like(x, low(-a, w))
    c == 2 && return like(x, low(a + b, w))
    c == 3 && return like(x, low(a - b, w))
    c == 4 && return like(x, low(a * b, w))
    c == 25 && return a == b
    c == 26 && return a != b
    c == 28 && return a < b
    c == 30 && return a <= b
    c == 27 && return sign(a, w) < sign(b, w)
    c == 29 && return sign(a, w) <= sign(b, w)
    c == 40 && return like(x, a & b)
    c == 41 && return like(x, a | b)
    c == 42 && return like(x, a ⊻ b)
    c == 43 && return like(x, low(~a, w))
    c == 44 && return like(x, b >= w ? UInt128(0) : low(a << (b % Int), w))
    c == 45 && return like(x, b >= w ? UInt128(0) : a >> (b % Int))
    c == 46 && return like(x, low((sign(a, w) >> min(b, UInt128(w - 1)) % Int) % UInt128, w))
    c == 47 && return like(x, bswap(a) >> (128 - w))
    c == 48 && return like(x, UInt128(count_ones(a)))
    c == 49 && return like(x, UInt128(leading_zeros(a) - (128 - w)))
    c == 50 && return like(x, UInt128(a == 0 ? w : trailing_zeros(a)))
    c == 72 && return like(x, sign(b, w) < 0 ? low(-a, w) : a)
    if c == 5 || c == 7 || c == 66 || c == 68
        b == 0 && err(:DivideError)
        local n, d = sign(a, w), sign(b, w)
        local least = a == UInt128(1) << (w - 1) && d == -1
        least && (c == 5 || c == 66) && err(:DivideError)
        return like(x, low((c == 5 || c == 66 ? div(n, d) : least ? Int128(0) : rem(n, d)) % UInt128, w))
    elseif c == 6 || c == 8 || c == 67 || c == 69
        b == 0 && err(:DivideError)
        return like(x, c == 6 || c == 67 ? div(a, b) : rem(a, b))
    end
    # with whether it overflowed
    if c == 61; local r = a + b; return PTuple(Any[like(x, low(r, w)), w == 128 ? r < a : r >> w != 0])
    elseif c == 63; return PTuple(Any[like(x, low(a - b, w)), a < b])
    elseif c == 65
        local r, over = Base.mul_with_overflow(a, b)
        return PTuple(Any[like(x, low(r, w)), over || w < 128 && r >> w != 0])
    end
    local n, d = sign(a, w), sign(b, w)
    local r, over = c == 60 ? Base.add_with_overflow(n, d) : c == 62 ? Base.sub_with_overflow(n, d) : Base.mul_with_overflow(n, d)
    local cut = low(r % UInt128, w)
    return PTuple(Any[like(x, cut), over || sign(cut, w) != r])
end

# ---- numbers wider than 128 bits, 64 to a word, the lowest first ----------------------------------------------------------------------------

bit_at(a::Vector{UInt64}, i::Int)::Bool = a[i >> 6 + 1] >> (i & 63) & 1 == 1                 # (from 0)
"The words of a signed number of `v` bits, filled up with its sign to `w`."
function signed_words(a::Vector{UInt64}, v::Int, w::Int)::Vector{UInt64}
    local below = bit_at(a, v - 1); local out = zeros(UInt64, cld(w, 64))
    for i in eachindex(out)
        local at = 64(i - 1)                                 # the place of the word's first bit
        out[i] = at >= v ? (below ? ~UInt64(0) : UInt64(0)) : below && at + 64 > v ? a[i] | ~UInt64(0) << (v - at) : a[i]
    end
    return out
end
function add_words(a::Vector{UInt64}, b::Vector{UInt64}, one::Bool)::Vector{UInt64}
    local out = similar(a); local carry = one
    for i in eachindex(a)
        local s = a[i] + b[i]; local over = s < a[i]
        out[i] = s + UInt64(carry); carry = over || carry && out[i] == 0
    end
    return out
end
not_words(a::Vector{UInt64})::Vector{UInt64} = UInt64[~u for u in a]
minus_words(a::Vector{UInt64})::Vector{UInt64} = add_words(not_words(a), zeros(UInt64, length(a)), true)
cut_words!(a::Vector{UInt64}, w::Int)::Vector{UInt64} = (w & 63 == 0 || (a[end] &= UInt64(1) << (w & 63) - UInt64(1)); a)
less_words(a::Vector{UInt64}, b::Vector{UInt64})::Bool = (for i in length(a):-1:1; a[i] == b[i] || return a[i] < b[i]; end; false)
"The whole product, of twice as many words."
function mul_words(a::Vector{UInt64}, b::Vector{UInt64})::Vector{UInt64}
    local n = length(a); local out = zeros(UInt64, 2n)
    for i in 1:n
        a[i] == 0 && continue
        local carry = UInt64(0)
        for j in 1:n
            local t = UInt128(a[i]) * UInt128(b[j]) + out[i + j - 1] + carry
            out[i + j - 1] = t % UInt64; carry = (t >> 64) % UInt64
        end
        out[i + n] = carry
    end
    return out
end
function shift_words(a::Vector{UInt64}, n::Int, left::Bool, fill::UInt64)::Vector{UInt64}
    local q, r = n >> 6, n & 63
    local at(i) = i < 1 ? UInt64(0) : i > length(a) ? fill : a[i]
    return UInt64[left ? at(i - q) << r | at(i - q - 1) >> (64 - r) : at(i + q) >> r | at(i + q + 1) << (64 - r) for i in eachindex(a)]
end
"Long division, a bit at a time: the quotient and the rest."
function div_words(a::Vector{UInt64}, b::Vector{UInt64})::Tuple{Vector{UInt64},Vector{UInt64}}
    local q, r = zeros(UInt64, length(a)), zeros(UInt64, length(a) + 1)
    local d = push!(copy(b), UInt64(0)); local less = minus_words(d)
    for i in 64length(a)-1:-1:0
        r = shift_words(r, 1, true, UInt64(0)); bit_at(a, i) && (r[1] |= UInt64(1))
        less_words(r, d) || (r = add_words(r, less, false); q[i >> 6 + 1] |= UInt64(1) << (i & 63))
    end
    return q, pop_word(r)
end
pop_word(r::Vector{UInt64})::Vector{UInt64} = (pop!(r); r)
"The operations of `wide_integer` where a number has more than 128 bits."
function words_integer(c::Int, @nospecialize(x), @nospecialize(y))
    local T = type_of(x)::PData; local w = width(x)
    local a, b = words_of(x), words_of(y)
    if 44 <= c <= 46
        local n = b[1] >= w || any(!=(UInt64(0)), @view b[2:end]) ? w : b[1] % Int
        c == 46 && return of_words(T, shift_words(signed_words(a, w, 64length(a)), n, false, bit_at(a, w - 1) ? ~UInt64(0) : UInt64(0)))
        return of_words(T, shift_words(a, n, c == 44, UInt64(0)))
    end
    c == 1 && return of_words(T, minus_words(a))
    c == 2 && return of_words(T, add_words(a, b, false))
    c == 3 && return of_words(T, add_words(a, not_words(b), true))
    c == 4 && return of_words(T, mul_words(a, b))
    c == 25 && return a == b
    c == 26 && return a != b
    c == 28 && return less_words(a, b)
    c == 30 && return !less_words(b, a)
    c == 40 && return of_words(T, UInt64[a[i] & b[i] for i in eachindex(a)])
    c == 41 && return of_words(T, UInt64[a[i] | b[i] for i in eachindex(a)])
    c == 42 && return of_words(T, UInt64[a[i] ⊻ b[i] for i in eachindex(a)])
    c == 43 && return of_words(T, not_words(a))
    c == 47 && return of_words(T, shift_words(UInt64[bswap(a[i]) for i in length(a):-1:1], 64length(a) - w, false, UInt64(0)))
    c == 48 && return of_words(T, UInt64[sum(count_ones, a) % UInt64])
    if c == 49 || c == 50
        local at = c == 49 ? findlast(!=(UInt64(0)), a) : findfirst(!=(UInt64(0)), a)
        at === nothing && return of_words(T, UInt64[w % UInt64])
        return of_words(T, UInt64[(c == 49 ? w - 64at + leading_zeros(a[at]) : 64(at - 1) + trailing_zeros(a[at])) % UInt64])
    end
    local below_a, below_b = bit_at(a, w - 1), bit_at(b, w - 1)
    c == 72 && return below_b ? of_words(T, minus_words(a)) : x
    c == 27 && return below_a == below_b ? less_words(a, b) : below_a
    c == 29 && return below_a == below_b ? !less_words(b, a) : below_a
    if 5 <= c <= 8 || 66 <= c <= 69
        all(==(UInt64(0)), b) && err(:DivideError)
        local signs, whole = c in (5, 7, 66, 68), c in (5, 6, 66, 67)
        local n = signs && below_a ? cut_words!(minus_words(a), w) : a
        local d = signs && below_b ? cut_words!(minus_words(b), w) : b
        local q, r = div_words(n, d)
        whole || return of_words(T, signs && below_a ? minus_words(r) : r)
        signs && below_a == below_b && bit_at(q, w - 1) && err(:DivideError)
        return of_words(T, signs && below_a != below_b ? minus_words(q) : q)
    end
    # with whether it overflowed
    if c == 64 || c == 65
        local minus = c == 64 && below_a != below_b
        local p = c == 65 ? mul_words(a, b) : mul_words(below_a ? cut_words!(minus_words(a), w) : a, below_b ? cut_words!(minus_words(b), w) : b)
        local most = zeros(UInt64, length(p))                # the largest there is: 2^w - 1, or 2^(w - 1) - 1, and one more below zero
        for i in 0:(c == 65 ? w : w - 1)-1; most[i >> 6 + 1] |= UInt64(1) << (i & 63); end
        minus && (most = add_words(most, zeros(UInt64, length(p)), true))
        return PTuple(Any[of_words(T, minus ? minus_words(p) : p), less_words(most, p)])
    end
    local r = words_of(of_words(T, c == 60 || c == 61 ? add_words(a, b, false) : add_words(a, not_words(b), true)))
    local over = c == 61 ? less_words(r, a) : c == 63 ? less_words(a, b) : c == 60 ? below_a == below_b && bit_at(r, w - 1) != below_a : below_a != below_b && bit_at(r, w - 1) != below_a
    return PTuple(Any[of_words(T, r), over])
end

function float(c::Int, a::Vector{Any})
    local x = a[2]
    x isa Float64 && return float_op(c, x, length(a) > 2 ? a[3]::Float64 : x, length(a) > 3 ? a[4]::Float64 : x)
    x isa Float32 && return float_op(c, x, length(a) > 2 ? a[3]::Float32 : x, length(a) > 3 ? a[4]::Float32 : x)
    x isa Float16 && return float_op(c, x, length(a) > 2 ? a[3]::Float16 : x, length(a) > 3 ? a[4]::Float16 : x)
    wants(INTRINSICS[c + 1])
end
# (a half is compared as a Float32: wasm has no halves, and which NaN comes out is the platform's own)
larger(x::F, y::F) where {F<:Union{Float32,Float64}} = max(x, y)
larger(x::Float16, y::Float16) = isnan(x) || isnan(y) ? x + y : Float16(max(Float32(x), Float32(y)))
smaller(x::F, y::F) where {F<:Union{Float32,Float64}} = min(x, y)
smaller(x::Float16, y::Float16) = isnan(x) || isnan(y) ? x + y : Float16(min(Float32(x), Float32(y)))
function float_op(c::Int, x::F, y::F, z::F) where {F<:Union{Float16,Float32,Float64}}
    c == 10 || c == 19 ? x + y : c == 11 || c == 20 ? x - y : c == 12 || c == 21 ? x * y : c == 13 || c == 22 ? x / y :
    c == 33 || c == 37 ? x < y : c == 34 || c == 38 ? x <= y : c == 31 || c == 35 ? x == y : c == 32 || c == 36 ? x != y :
    c == 9 || c == 18 ? -x : c == 14 || c == 23 ? smaller(x, y) : c == 15 || c == 24 ? larger(x, y) : c == 16 ? fma(x, y, z) : c == 17 ? x * y + z :
    c == 39 ? isequal(x, y) : c == 70 ? abs(x) : c == 71 ? copysign(x, y) : c == 73 ? ceil(x) : c == 74 ? floor(x) :
    c == 75 ? trunc(x) : c == 76 ? round(x) : x < 0 ? F(NaN) : sqrt(x)
end

function converted(c::Int, T::PData, @nospecialize(x))
    if c <= 53                                               # a number of another width
        local k, p = code_of(T), prim_code(x)
        if is_small(k) && is_small(p) && (c == 53 ? WIDTHS[k] < WIDTHS[p] : WIDTHS[k] > WIDTHS[p])
            local u = small_bits(x)
            return of_small(k, c == 51 ? small_sign(u, WIDTHS[p]) % UInt64 : u)
        end
    end
    return convert_wide(c, T, x)
end
function convert_wide(c::Int, T::PData, @nospecialize(x))
    is_prim(x) || wants(INTRINSICS[c + 1])
    local w, v = bit_width(T), width(x)
    if c <= 53 && (w > 128 || v > 128)
        (c == 53 ? w < v : w > v) || err(:ErrorException, string(INTRINSICS[c + 1], ": output bitsize must be ", c == 53 ? "<" : ">", " input bitsize"))
        return of_words(T, c == 51 ? signed_words(words_of(x), v, w) : words_of(x))
    end
    (w > 128 || v > 128) && err(:ErrorException, string("the page has no `", INTRINSICS[c + 1], "` of a number wider than 128 bits"))
    if c == 51
        w > v || err(:ErrorException, "sext_int: output bitsize must be > input bitsize")
        return of_bits(T, low(sign(prim_bits(x), v) % UInt128, w))
    elseif c == 52
        w > v || err(:ErrorException, "zext_int: output bitsize must be > input bitsize")
        return of_bits(T, prim_bits(x))
    elseif c == 53
        w < v || err(:ErrorException, "trunc_int: output bitsize must be < input bitsize")
        return of_bits(T, low(prim_bits(x), w))
    elseif c == 54 || c == 55
        local f = x isa Float64 ? x : x isa Float32 ? Float64(x) : Float64(x::Float16)
        isnan(f) && return of_bits(T, UInt128(0))
        return of_bits(T, low((c == 54 ? (f <= -1 || f >= 3.4e38 ? UInt128(0) : unsafe_trunc(UInt128, f)) : (abs(f) >= 1.7e38 ? UInt128(0) : unsafe_trunc(Int128, f) % UInt128)), w))
    end
    local k = code_of(T)
    if c == 56 || c == 57
        local u = prim_bits(x)
        if c == 56
            k == 14 && return Float64(u)
            k == 13 && return Float32(u)
            return Float16(u)
        end
        local s = sign(u, v)
        k == 14 && return Float64(s)
        k == 13 && return Float32(s)
        return Float16(s)
    end
    # between floats
    x isa Float64 && return k == 13 ? Float32(x) : k == 12 ? Float16(x) : x
    x isa Float32 && return k == 14 ? Float64(x) : k == 12 ? Float16(x) : x
    x isa Float16 && return k == 14 ? Float64(x) : k == 13 ? Float32(x) : x
    wants(INTRINSICS[c + 1])
end
