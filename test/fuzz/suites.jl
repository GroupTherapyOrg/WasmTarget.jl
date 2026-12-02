# ============================================================================
# WT2 Supposition.jl Differential Fuzzing Suites (dev/MARCH.md 1.V)
# ============================================================================
# Entrypoint: `julia --project=test/fuzz test/fuzz/run.jl [smoke|sweep|aqua]`.
#
# Five domain suites compiled via `WasmTarget.compile(f, argtypes; optimize=false/true)`
# and checked bit-exact against native Julia in Node 26+ via `FuzzOracle`:
#   1. numerics     — Int8/16/32/64/128, UInt*, Float32/64, NaN/Inf/-0.0, checked ops,
#                     shifts, div/rem/mod/fld/cld, muladd/fma + generated ASTs
#   2. controlflow  — nested if/elseif, while/for, break/continue, try/catch/finally
#                     with DivideError/BoundsError/DomainError/OverflowError + generated ASTs
#   3. structs      — nested immutable & mutable structs, Tuples, NamedTuples,
#                     Union{Nothing, T}, Union{Int64, Float64}
#   4. vectors      — push!, pop!, sort, map, filter, reduce, higher-order closures
#   5. strings      — UTF-8 indexing, ncodeunits, length, SubString, replace, split,
#                     join, string(::Int64), string(::Float64)

module FuzzSuites

using Random
using Supposition
using Supposition: Data, @check
using Test
using ..FuzzOracle: check_batch, check_generated, STATS
using ..FuzzGenerators: edge_int, edge_float, utf8_string, small_int,
                        int64_expr_gen, float64_expr_gen, controlflow_program_gen

export run_suites, ALL_SUITES

const ALL_SUITES = ("numerics", "controlflow", "structs", "vectors", "strings")

# ============================================================================
# 1. Numerics & Bitwise Kernels
# ============================================================================

# Fixed-width signed & unsigned integers (Int8/16/32/64, UInt8/16/32/64)
function _k_int_narrow(a_raw::Int32, b_raw::Int32, sh::Int32)
    a8 = Int8(a_raw % Int32(256)); b8 = Int8(b_raw % Int32(256))
    u8a = reinterpret(UInt8, a8);  u8b = reinterpret(UInt8, b8)
    a16 = Int16(a_raw % Int32(65536)); b16 = Int16(b_raw % Int32(65536))
    u16a = reinterpret(UInt16, a16);   u16b = reinterpret(UInt16, b16)
    s8 = Int32(a8 + b8) ⊻ Int32(a8 - b8) ⊻ Int32(a8 * b8)
    s8 = s8 + Int32(u8a & u8b) + Int32(u8a | u8b) + Int32(u8a ⊻ u8b) + Int32(~u8a)
    s8 = s8 + Int32(a8 << (sh & Int32(7))) + Int32(a8 >> (sh & Int32(7))) + Int32(a8 >>> (sh & Int32(7)))
    s16 = Int32(a16 + b16) ⊻ Int32(a16 - b16) ⊻ Int32(a16 * b16)
    s16 = s16 + Int32(u16a << (sh & Int32(15))) + Int32(u16a >> (sh & Int32(15)))
    s16 = s16 + Int32(bswap(u16a)) + Int32(leading_zeros(u16a)) + Int32(count_ones(u16b))
    chk = Int32(0)
    try
        chk = Int32(Base.checked_add(a8, b8)) + Int32(Base.checked_sub(a16, b16))
    catch e
        chk = e isa OverflowError ? Int32(-111) : rethrow()
    end
    return (s8, s16, chk)
end

function _k_int32_uint32(a::Int32, b::Int32, sh::Int32)
    ua = reinterpret(UInt32, a); ub = reinterpret(UInt32, b)
    r1 = (a + b) ⊻ (a - b) ⊻ (a * b)
    r2 = (ua << sh) ⊻ (ua >> sh) ⊻ (ua >>> sh) ⊻ bswap(ua)
    r3 = Int32(leading_zeros(a)) + Int32(trailing_zeros(b)) + Int32(count_ones(ua))
    q = try
        div(a, b) + rem(a, b) + mod(a, b) + fld(a, b) + cld(a, b)
    catch e
        e isa DivideError ? Int32(-7) : rethrow()
    end
    uq = try
        div(ua, ub) + rem(ua, ub)
    catch e
        e isa DivideError ? UInt32(0xdeadbeef) : rethrow()
    end
    return (r1, r2, r3, q, uq)
end

function _k_int64_uint64(a::Int64, b::Int64, sh::Int64)
    ua = reinterpret(UInt64, a); ub = reinterpret(UInt64, b)
    r1 = (a + b) ⊻ (a - b) ⊻ (a * b) ⊻ (~a & b) ⊻ (a | b)
    r2 = (ua << sh) ⊻ (ua >> sh) ⊻ (ua >>> sh) ⊻ bswap(ua)
    r3 = Int64(leading_zeros(a)) + Int64(trailing_zeros(b)) + Int64(count_ones(ua))
    q = try
        div(a, b) ⊻ rem(a, b) ⊻ mod(a, b) ⊻ fld(a, b) ⊻ cld(a, b)
    catch e
        e isa DivideError ? Int64(-19) : rethrow()
    end
    chk = try
        Base.checked_add(a, b) ⊻ Base.checked_sub(a, b) ⊻ Base.checked_mul(a, b)
    catch e
        e isa OverflowError ? Int64(-29) : rethrow()
    end
    return (r1, r2, r3, q, chk)
end

# Full 128-bit arithmetic & bitwise ops (Int128 & UInt128), <= 3 wire args, returned as (lo, hi) limbs
function _k_int128_uint128(a::UInt64, b::UInt64, sh::Int64)
    ua = (UInt128(a) << 64) | UInt128(bswap(b))
    ub = (UInt128(b) << 64) | UInt128(a ⊻ UInt64(0x9e3779b97f4a7c15))
    sa = reinterpret(Int128, ua)
    sb = reinterpret(Int128, ub)
    sres = (sa + sb) ⊻ (sa - sb) ⊻ (sa * sb)
    ures = (ua << (sh & Int64(127))) ⊻ (ua >> (sh & Int64(127))) ⊻ (ua & ub) ⊻ (ua | ub)
    q128 = try
        div(sa, sb) ⊻ rem(sa, sb)
    catch e
        e isa DivideError ? Int128(-3) : rethrow()
    end
    comb = reinterpret(UInt128, sres ⊻ q128) ⊻ ures
    lo = UInt64(comb & UInt128(typemax(UInt64)))
    hi = UInt64((comb >> 64) & UInt128(typemax(UInt64)))
    return (lo, hi)
end

function _k_float32(x::Float32, y::Float32, z::Float32)
    r1 = (x + y) - (x * z)
    r2 = x / y
    r3 = muladd(x, y, z)
    r4 = fma(x, y, z)
    r5 = copysign(abs(x), y)
    r6 = min(x, y) + max(y, z)
    flags = (isnan(x) ? Int32(1) : Int32(0)) |
            (isinf(y) ? Int32(2) : Int32(0)) |
            (signbit(x) ? Int32(4) : Int32(0)) |
            (isequal(x, y) ? Int32(8) : Int32(0)) |
            ((x == y) ? Int32(16) : Int32(0))
    return (r1, r2, r3, r4, r5, r6, flags)
end

function _k_float64(x::Float64, y::Float64, z::Float64)
    r1 = (x + y) - (x * z)
    r2 = x / y
    r3 = muladd(x, y, z)
    r4 = fma(x, y, z)
    r5 = copysign(abs(x), y)
    r6 = trunc(x) + floor(y) + ceil(z)
    flags = (isnan(x) ? Int64(1) : Int64(0)) |
            (isinf(y) ? Int64(2) : Int64(0)) |
            (isfinite(z) ? Int64(4) : Int64(0)) |
            (signbit(x) ? Int64(8) : Int64(0)) |
            (isequal(x, y) ? Int64(16) : Int64(0)) |
            ((x == y) ? Int64(32) : Int64(0))
    return (r1, r2, r3, r4, r5, r6, flags)
end

function run_numerics(rng::AbstractRNG; max_examples::Int = 8, gen_examples::Int = 5)
    @testset "1. Numerics & Bitwise" begin
        @check max_examples=max_examples rng=rng db=false function int_narrow_parity(
            batch = Data.Vectors(
                map((a, b, s) -> (a, b, s), edge_int(Int32), edge_int(Int32), Data.Integers(Int32(-4), Int32(20)));
                min_size = 2, max_size = 8)
        )
            check_batch("numerics/int_narrow", _k_int_narrow, batch)
        end

        @check max_examples=max_examples rng=rng db=false function int32_uint32_parity(
            batch = Data.Vectors(
                map((a, b, s) -> (a, b, s), edge_int(Int32), edge_int(Int32), Data.Integers(Int32(-4), Int32(40)));
                min_size = 2, max_size = 8)
        )
            check_batch("numerics/int32_uint32", _k_int32_uint32, batch)
        end

        @check max_examples=max_examples rng=rng db=false function int64_uint64_parity(
            batch = Data.Vectors(
                map((a, b, s) -> (a, b, s), edge_int(Int64), edge_int(Int64), Data.Integers(Int64(-4), Int64(70)));
                min_size = 2, max_size = 8)
        )
            check_batch("numerics/int64_uint64", _k_int64_uint64, batch)
        end

        @check max_examples=max_examples rng=rng db=false function int128_uint128_parity(
            batch = Data.Vectors(
                map((a, b, s) -> (a, b, s), edge_int(UInt64), edge_int(UInt64), Data.Integers(Int64(0), Int64(127)));
                min_size = 2, max_size = 6)
        )
            check_batch("numerics/int128_uint128", _k_int128_uint128, batch)
        end

        @check max_examples=max_examples rng=rng db=false function float32_parity(
            batch = Data.Vectors(
                map((x, y, z) -> (x, y, z), edge_float(Float32), edge_float(Float32), edge_float(Float32));
                min_size = 2, max_size = 8)
        )
            check_batch("numerics/float32", _k_float32, batch)
        end

        @check max_examples=max_examples rng=rng db=false function float64_parity(
            batch = Data.Vectors(
                map((x, y, z) -> (x, y, z), edge_float(Float64), edge_float(Float64), edge_float(Float64));
                min_size = 2, max_size = 8)
        )
            check_batch("numerics/float64", _k_float64, batch)
        end

        @check max_examples=gen_examples rng=rng db=false function generated_int64_ast_parity(
            body = int64_expr_gen(),
            batch = Data.Vectors(map((x, y) -> (x, y), edge_int(Int64), edge_int(Int64)); min_size = 3, max_size = 6),
        )
            check_generated("numerics/gen_int64", Expr[:(x::Int64), :(y::Int64)], body, batch)
        end

        @check max_examples=gen_examples rng=rng db=false function generated_float64_ast_parity(
            body = float64_expr_gen(),
            batch = Data.Vectors(
                map((x, y, z) -> (x, y, z), edge_float(Float64), edge_float(Float64), edge_float(Float64));
                min_size = 3, max_size = 6),
        )
            check_generated("numerics/gen_float64", Expr[:(x::Float64), :(y::Float64), :(z::Float64)], body, batch)
        end
    end
end

# ============================================================================
# 2. Control Flow, Loops & Real Base Exceptions
# ============================================================================

function _k_loops_branches(n::Int64, k::Int64, flag::Bool)
    acc = Int64(0)
    lim = clamp(abs(n), Int64(0), Int64(20))
    for i in Int64(1):lim
        if i == Int64(3) && flag
            continue
        elseif i == Int64(13)
            break
        end
        j = Int64(0)
        while j < Int64(4)
            j += Int64(1)
            if j == Int64(2) && isodd(i)
                continue
            elseif i + j > Int64(10) && !flag
                break
            end
            if (i + j + k) % Int64(3) == Int64(0)
                acc += i * j
            elseif (i + j) % Int64(2) == Int64(0)
                acc -= j
            else
                acc = acc ⊻ (i + k)
            end
        end
    end
    return acc
end

# try / catch / finally exercising all 4 Base exceptions:
# DivideError, BoundsError, DomainError, OverflowError
function _k_try_catch_finally(which::Int64, a::Int64, b::Int64)
    tag = Int64(0)
    fin = Int64(0)
    val = Int64(0)
    try
        if which == Int64(0)
            val = div(a, b)
        elseif which == Int64(1)
            v = Int64[a, b, a + b]
            val = v[a]
        elseif which == Int64(2)
            val = Int64(trunc(sqrt(Float64(a))))
        else
            val = Base.checked_add(a, b)
        end
    catch e
        if e isa DivideError
            tag = Int64(1)
        elseif e isa BoundsError
            tag = Int64(2)
        elseif e isa DomainError
            tag = Int64(3)
        elseif e isa OverflowError
            tag = Int64(4)
        else
            tag = Int64(99)
        end
    finally
        fin = Int64(100)
    end
    return (tag, fin, val)
end

# Uncaught exception parity: native throws real Base exception -> wasm must raise exported-tag exception
function _k_uncaught_exceptions(which::Int64, a::Int64, b::Int64)
    if which == Int64(0)
        return div(a, b)
    elseif which == Int64(1)
        v = Int64[10, 20, 30]
        return v[a]
    elseif which == Int64(2)
        return Int64(trunc(sqrt(Float64(a))))
    else
        return Base.checked_add(a, b)
    end
end

function run_controlflow(rng::AbstractRNG; max_examples::Int = 8, gen_examples::Int = 4)
    @testset "2. Control Flow, Loops & Exceptions" begin
        @check max_examples=max_examples rng=rng db=false function loops_branches_parity(
            batch = Data.Vectors(
                map((n, k, f) -> (n, k, f), small_int(-25, 25), small_int(-10, 10), Data.Booleans());
                min_size = 2, max_size = 8)
        )
            check_batch("controlflow/loops_branches", _k_loops_branches, batch)
        end

        @check max_examples=max_examples rng=rng db=false function try_catch_finally_parity(
            batch = Data.Vectors(
                map((w, a, b) -> (w, a, b),
                    Data.Integers(Int64(0), Int64(3)),
                    Data.OneOf(Data.SampledFrom(Int64[-5, -1, 0, 1, 2, 3, 4, typemin(Int64), typemax(Int64)]),
                               edge_int(Int64)),
                    Data.OneOf(Data.SampledFrom(Int64[-1, 0, 1, 2, typemax(Int64)]), edge_int(Int64)));
                min_size = 2, max_size = 8)
        )
            check_batch("controlflow/try_catch_finally", _k_try_catch_finally, batch)
        end

        @check max_examples=max_examples rng=rng db=false function uncaught_exceptions_parity(
            batch = Data.Vectors(
                map((w, a, b) -> (w, a, b),
                    Data.Integers(Int64(0), Int64(3)),
                    Data.SampledFrom(Int64[-4, -1, 0, 1, 2, 4, typemin(Int64), typemax(Int64)]),
                    Data.SampledFrom(Int64[-1, 0, 1, 2, typemax(Int64)]));
                min_size = 2, max_size = 8)
        )
            check_batch("controlflow/uncaught_exceptions", _k_uncaught_exceptions, batch)
        end

        @check max_examples=gen_examples rng=rng db=false function generated_controlflow_parity(
            body = controlflow_program_gen(),
            batch = Data.Vectors(
                map((n, k) -> (n, k), small_int(-12, 12), Data.SampledFrom(Int64[-3, -1, 0, 1, 2, 5]));
                min_size = 3, max_size = 6),
        )
            check_generated("controlflow/gen_cf", Expr[:(n::Int64), :(k::Int64)], body, batch)
        end
    end
end

# ============================================================================
# 3. Structs, Tuples, NamedTuples & Small Unions
# ============================================================================

struct _FuzzPoint
    x::Int64
    y::Float64
end

struct _FuzzBox
    pt::_FuzzPoint
    tag::UInt8
    ok::Bool
end

mutable struct _FuzzMutNode
    val::Union{Nothing, Int64}
    weight::Union{Int64, Float64}
    inner::_FuzzPoint
end

function _k_structs_tuples_namedtuples(a::Int64, b::Float64, flag::Bool)
    p1 = _FuzzPoint(a, b)
    p2 = _FuzzPoint(a + Int64(1), flag ? b * 2.0 : -b)
    box1 = _FuzzBox(p1, UInt8(a & 0xff), flag)
    box2 = _FuzzBox(p2, UInt8((a + 1) & 0xff), !flag)
    node = _FuzzMutNode(flag ? a : nothing, flag ? a : b, p1)
    alias = node
    alias.inner = p2
    alias.val = node.val === nothing ? Int64(42) : (node.val::Int64) + Int64(7)
    alias.weight = flag ? (b + 1.5) : (a - Int64(3))
    w_num = node.weight isa Float64 ? node.weight : Float64(node.weight::Int64)
    v_num = node.val === nothing ? Int64(-1) : node.val::Int64
    nt = (
        sum_x = box1.pt.x + box2.pt.x + node.inner.x,
        sum_y = box1.pt.y + box2.pt.y + node.inner.y,
        mut_v = v_num,
        mut_w = w_num,
        same_ref = (node === alias),
        eq_box = (box1 == box2),
        tag = box1.tag,
    )
    return nt
end

_union_step(x::Nothing) = Int64(-1)
_union_step(x::Int64) = x * Int64(3) + Int64(1)
_union_step(x::Float64) = isnan(x) ? Int64(-2) : (isinf(x) ? Int64(-3) : Int64(trunc(clamp(x, -1e9, 1e9))))

function _k_small_unions(sel::Int64, a::Int64, b::Float64)
    u1::Union{Nothing, Int64} = iseven(sel) ? a : nothing
    u2::Union{Int64, Float64} = (sel % Int64(3) == Int64(0)) ? a : b
    u3::Union{Nothing, Float64} = (sel > Int64(0)) ? b : nothing
    r1 = _union_step(u1)
    r2 = _union_step(u2)
    r3 = u3 === nothing ? -0.0 : (u3 + 1.0)
    is_int = u2 isa Int64
    is_flt = u2 isa Float64
    return (r1, r2, r3, is_int, is_flt, u1 === nothing)
end

function run_structs(rng::AbstractRNG; max_examples::Int = 8)
    @testset "3. Structs, Tuples, NamedTuples & Small Unions" begin
        @check max_examples=max_examples rng=rng db=false function structs_namedtuples_parity(
            batch = Data.Vectors(
                map((a, b, f) -> (a, b, f), edge_int(Int64), edge_float(Float64), Data.Booleans());
                min_size = 2, max_size = 6)
        )
            check_batch("structs/nested_mut_nt", _k_structs_tuples_namedtuples, batch)
        end

        @check max_examples=max_examples rng=rng db=false function small_unions_parity(
            batch = Data.Vectors(
                map((s, a, b) -> (s, a, b), small_int(-6, 6), edge_int(Int64), edge_float(Float64));
                min_size = 2, max_size = 6)
        )
            check_batch("structs/small_unions", _k_small_unions, batch)
        end
    end
end

# ============================================================================
# 4. Vectors, Mutation & Higher-Order Closures (<= 3 wire args for aggregate readers)
# ============================================================================

function _k_vector_mutation(a::Int64, b::Int64, c::Int64)
    v = Int64[a, b, c]
    push!(v, a ⊻ b)
    push!(v, b - c)
    last_v = pop!(v)
    push!(v, last_v + Int64(1))
    v[1] = v[1] - Int64(2)
    sorted = sort(v)
    return sorted
end

function _k_hof_closures(a::Int64, b::Int64, c::Int64)
    v = Int64[a, b, c, a + b, c - a]
    scale = (a & Int64(7)) + Int64(1)
    hits = Ref(Int64(0))
    mapped = map(x -> begin
        hits[] += Int64(1)
        x * scale + b
    end, v)
    kept = filter(x -> iseven(x) || x > Int64(0), mapped)
    total = isempty(kept) ? Int64(0) : reduce(+, kept)
    adder = let k = c & Int64(31)
        y -> y + k + hits[]
    end
    return (total, adder(c), Int64(length(kept)), hits[])
end

function run_vectors(rng::AbstractRNG; max_examples::Int = 8)
    @testset "4. Vectors, Mutation & Closures" begin
        @check max_examples=max_examples rng=rng db=false function vector_mutation_sort_parity(
            batch = Data.Vectors(
                map((a, b, c) -> (a, b, c), edge_int(Int64), edge_int(Int64), edge_int(Int64));
                min_size = 2, max_size = 5)
        )
            check_batch("vectors/mutation_sort", _k_vector_mutation, batch)
        end

        @check max_examples=max_examples rng=rng db=false function hof_closures_parity(
            batch = Data.Vectors(
                map((a, b, c) -> (a, b, c), small_int(-50, 50), small_int(-50, 50), small_int(-50, 50));
                min_size = 2, max_size = 6)
        )
            check_batch("vectors/hof_closures", _k_hof_closures, batch)
        end
    end
end

# ============================================================================
# 5. Strings & UTF-8
# ============================================================================

# 64-bit FNV-1a positional digest over every UTF-8 codeunit byte + length:
# catches any single-byte difference while allowing compile-once scalar batching
# across variable-length strings!
function _fnv1a_utf8(s::AbstractString)::UInt64
    h = UInt64(0xcbf29ce484222325)
    for b in codeunits(s)
        h = (h ⊻ UInt64(b)) * UInt64(0x100000001b3)
    end
    return h ⊻ UInt64(ncodeunits(s))
end

const _UTF8_PARTS = ("a", "é", "λ", "中", "🚀", "", "ab,cd", "x,é,λ")

# Dynamic UTF-8 indexing, ncodeunits, length, SubString, replace, split, join,
# and string(::Int64), returning a scalar 64-bit digest so WasmTarget compiles
# the kernel ONCE and fuzzes dozens of inputs in milliseconds.
function _k_string_utf8_ops(i::Int64, j::Int64, n::Int64)::UInt64
    p1 = _UTF8_PARTS[mod1(i, 8)]
    p2 = _UTF8_PARTS[mod1(j, 8)]
    s = string(p1, ",", p2, ",", n)
    ncu = UInt64(ncodeunits(s))
    len = UInt64(length(s))
    asc = isascii(s) ? UInt64(1) : UInt64(0)
    f_cp = UInt64(UInt32(first(s)))
    l_cp = UInt64(UInt32(last(s)))
    i2 = nextind(s, firstindex(s))
    sub = i2 <= lastindex(s) ? String(SubString(s, i2, lastindex(s))) : ""
    parts = split(s, ",")
    io = IOBuffer()
    join(io, parts, ";")
    joined = String(take!(io))
    rep = replace(joined, "a" => "X")
    h = _fnv1a_utf8(sub) ⊻ (_fnv1a_utf8(rep) * UInt64(0x9e3779b97f4a7c15))
    return h ⊻ (ncu << 40) ⊻ (len << 24) ⊻ (asc << 16) ⊻ (f_cp << 8) ⊻ l_cp ⊻ UInt64(length(parts))
end

# Direct String return via WTOracle.Bound + WTVerdict.bind (verifies every UInt8 codeunit on the wire!)
function _k_string_utf8_direct(s::String)
    ncu = Int64(ncodeunits(s))
    len = Int64(length(s))
    if isempty(s)
        return (ncu, len, "")
    end
    i2 = nextind(s, firstindex(s))
    sub = i2 <= lastindex(s) ? String(SubString(s, i2, lastindex(s))) : ""
    return (ncu, len, sub)
end

# string(::Int64) + string(::Float64) compiled ONCE (scalar FNV-1a digest path)
function _k_string_format_num(n::Int64, x::Float64)::UInt64
    s_int = string(n)
    s_flt = string(x)
    s_both = string(n, "|", x)
    return _fnv1a_utf8(s_int) ⊻ (_fnv1a_utf8(s_flt) * UInt64(0x9e3779b97f4a7c15)) ⊻ _fnv1a_utf8(s_both)
end

function run_strings(rng::AbstractRNG; max_examples::Int = 5)
    @testset "5. Strings & UTF-8" begin
        @check max_examples=max_examples rng=rng db=false function string_utf8_ops_parity(
            batch = Data.Vectors(
                map((i, j, n) -> (i, j, n),
                    Data.Integers(Int64(1), Int64(8)),
                    Data.Integers(Int64(1), Int64(8)),
                    edge_int(Int64));
                min_size = 2, max_size = 6)
        )
            check_batch("strings/utf8_ops", _k_string_utf8_ops, batch)
        end

        @check max_examples=min(max_examples, 3) rng=rng db=false function string_utf8_direct_parity(
            s = utf8_string(; max_len = 10)
        )
            check_batch("strings/utf8_direct", _k_string_utf8_direct, [(s,)])
        end

        @check max_examples=max_examples rng=rng db=false function string_format_num_parity(
            batch = Data.Vectors(
                map((n, x) -> (n, x),
                    edge_int(Int64),
                    Data.OneOf(
                        Data.SampledFrom(Float64[0.0, -0.0, 1.0, -1.0, 3.14159, -0.25, 1e10, -1e-5, Inf, -Inf, NaN]),
                        Data.Floats{Float64}(; nans = true, infs = true)));
                min_size = 2, max_size = 6)
        )
            check_batch("strings/format_num", _k_string_format_num, batch)
        end
    end
end

# ============================================================================
# Top-level Suite Runner
# ============================================================================

function run_suites(; mode::Symbol = :smoke,
                    seed::UInt64 = UInt64(0x5754325f66757a7a),
                    only::Union{Nothing, String} = nothing)
    rng = Xoshiro(seed)
    max_ex = mode === :sweep ? 35 : 5
    gen_ex = mode === :sweep ? 20 : 4
    str_ex = mode === :sweep ? 15 : 4

    selected = only === nothing ? collect(ALL_SUITES) : [only]
    for s in selected
        s in ALL_SUITES || error("Unknown fuzz suite $(repr(s)); valid suites: $(join(ALL_SUITES, ", "))")
    end

    return @testset verbose = true "WT2 Differential Fuzz ($mode, seed=0x$(string(seed; base=16)))" begin
        "numerics" in selected && run_numerics(rng; max_examples = max_ex, gen_examples = gen_ex)
        "controlflow" in selected && run_controlflow(rng; max_examples = max_ex, gen_examples = gen_ex)
        "structs" in selected && run_structs(rng; max_examples = max_ex)
        "vectors" in selected && run_vectors(rng; max_examples = max_ex)
        "strings" in selected && run_strings(rng; max_examples = str_ex)
    end
end

end # module FuzzSuites
