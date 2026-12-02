# ============================================================================
# Supposition.jl Generators for WT2 Differential Fuzzing
# ============================================================================
# Entrypoint: `julia --project=test/fuzz test/fuzz/run.jl [smoke|sweep|aqua]`.
#
# Uses Supposition.jl (`@composed`, `Data.Integers`, `Data.Floats`, `Data.Booleans`,
# `Data.Vectors`, `Data.Text`, `Data.SampledFrom`, `Data.OneOf`) to generate:
#   1. Edge-biased scalar inputs (typemin/typemax/-1/0/1, NaN/Inf/-0.0/subnormals)
#   2. UTF-8 strings (ASCII + multi-byte Unicode + empty + delimiters)
#   3. Well-typed Julia expression trees and control-flow ASTs that shrink cleanly.

module FuzzGenerators

using Supposition
using Supposition: Data, @composed

export edge_int, edge_float, utf8_string, small_int
export int64_expr_gen, float64_expr_gen, controlflow_program_gen

# ---- Edge-biased scalar generators -----------------------------------------

function _int_edges(::Type{T}) where {T <: Signed}
    return T[typemin(T), typemin(T) + one(T), T(-2), T(-1), zero(T), one(T), T(2),
             T(7), T(16), T(63), typemax(T) - one(T), typemax(T)]
end

function _int_edges(::Type{T}) where {T <: Unsigned}
    return T[zero(T), one(T), T(2), T(7), T(16), T(63), typemax(T) - one(T), typemax(T)]
end

"""Edge-biased Supposition generator for any fixed-width integer type `T`."""
function edge_int(::Type{T}) where {T <: Base.BitInteger}
    return Data.OneOf(
        Data.SampledFrom(_int_edges(T)),
        Data.Integers{T}(),
    )
end

"""Small integer generator useful for loop bounds, indices, and shift counts."""
small_int(lo::Int64 = -16, hi::Int64 = 16) = Data.Integers(lo, hi)

function _float_edges(::Type{T}) where {T <: Union{Float32, Float64}}
    return T[
        T(0.0), T(-0.0), T(1.0), T(-1.0), T(0.5), T(-0.5), T(2.0), T(-2.0),
        T(Inf), T(-Inf), T(NaN),
        floatmin(T), -floatmin(T), floatmax(T), -floatmax(T),
        nextfloat(zero(T)), prevfloat(zero(T)),
        eps(T), -eps(T), T(1e-7), T(-1e-7),
    ]
end

"""Edge-biased Supposition generator for `Float32` / `Float64` (includes NaN, ±Inf, -0.0, subnormals)."""
function edge_float(::Type{T}) where {T <: Union{Float32, Float64}}
    return Data.OneOf(
        Data.SampledFrom(_float_edges(T)),
        Data.Floats{T}(; nans = true, infs = true),
    )
end

# ---- UTF-8 String generator ------------------------------------------------

const _UTF8_EDGE_STRINGS = String[
    "",
    "a",
    "hello",
    "hello,world,julia",
    "  trim me  ",
    "café",
    "λx.x+1",
    "日本語テスト",
    "🚀✨wasm",
    "a,é,λ,🚀,z",
    "0123456789",
    "aaabbbccc",
    "line1\nline2\tline3",
]

const _UTF8_ALPHABET = Char[
    'a', 'b', 'c', 'x', 'y', 'z', '0', '1', '9', ',', ' ', '-', '_',
    'é', 'ü', 'ñ', 'α', 'β', 'λ', '中', '文', '🚀', '✨',
]

"""Edge-biased UTF-8 String generator combining curated Unicode edge cases with Supposition `Data.Text`."""
function utf8_string(; max_len::Int = 16)
    return Data.OneOf(
        Data.SampledFrom(_UTF8_EDGE_STRINGS),
        Data.Text(Data.SampledFrom(_UTF8_ALPHABET); max_len = max_len),
        Data.Text(Data.AsciiCharacters(); max_len = max_len),
    )
end

# ---- Well-typed Expression AST Generators (auto-shrinking via @composed) ---

const _INT64_UNOPS = (:-, :~, :abs, :bswap, :leading_zeros, :trailing_zeros, :count_ones)
const _INT64_BINOPS = (:+, :-, :*, :&, :|, :⊻, :min, :max, :div, :rem, :mod, :fld, :cld)
const _INT64_SHIFTS = (:(<<), :(>>), :(>>>))

const _INT64_LEAF_GEN = @composed function _int64_leaf(
    kind = Data.Integers(1, 3),
    lit = edge_int(Int64),
)
    kind == 1 && return :x
    kind == 2 && return :y
    return lit
end

# Supposition generator for well-typed Int64 expression trees over (x::Int64, y::Int64)
const _INT64_EXPR_GEN = @composed function _int64_expr(
    shape = Data.Integers(1, 6),
    a = _INT64_LEAF_GEN,
    b = _INT64_LEAF_GEN,
    c = _INT64_LEAF_GEN,
    uop = Data.SampledFrom(_INT64_UNOPS),
    bop1 = Data.SampledFrom(_INT64_BINOPS),
    bop2 = Data.SampledFrom(_INT64_BINOPS),
    sop = Data.SampledFrom(_INT64_SHIFTS),
    sh = Data.Integers(Int64(-4), Int64(68)),
    use_checked = Data.Booleans(),
)
    if shape == 1
        return Expr(:call, uop, a)
    elseif shape == 2
        if use_checked
            return Expr(:call, :(Base.checked_add), a, b)
        end
        return Expr(:call, bop1, a, b)
    elseif shape == 3
        return Expr(:call, sop, a, sh)
    elseif shape == 4
        inner = Expr(:call, bop1, a, b)
        return Expr(:call, bop2, inner, c)
    elseif shape == 5
        return Expr(:if, Expr(:call, :<, a, b), Expr(:call, bop1, b, c), Expr(:call, uop, a))
    else
        cop = use_checked ? :(Base.checked_mul) : :(Base.checked_sub)
        return Expr(:try, Expr(:call, cop, a, b), :e,
                    Expr(:if, Expr(:call, :isa, :e, :OverflowError), Int64(-999), Expr(:call, :rethrow)))
    end
end

int64_expr_gen() = _INT64_EXPR_GEN

const _FLOAT64_UNOPS = (:-, :abs, :trunc, :floor, :ceil, :round)
const _FLOAT64_BINOPS = (:+, :-, :*, :/, :copysign, :flipsign, :min, :max)

const _FLOAT64_LEAF_GEN = @composed function _float64_leaf(
    kind = Data.Integers(1, 4),
    lit = edge_float(Float64),
)
    kind == 1 && return :x
    kind == 2 && return :y
    kind == 3 && return :z
    return lit
end

# Supposition generator for well-typed Float64 expression trees over (x::Float64, y::Float64, z::Float64)
const _FLOAT64_EXPR_GEN = @composed function _float64_expr(
    shape = Data.Integers(1, 6),
    a = _FLOAT64_LEAF_GEN,
    b = _FLOAT64_LEAF_GEN,
    c = _FLOAT64_LEAF_GEN,
    uop = Data.SampledFrom(_FLOAT64_UNOPS),
    bop = Data.SampledFrom(_FLOAT64_BINOPS),
    use_fma = Data.Booleans(),
)
    if shape == 1
        return Expr(:call, uop, a)
    elseif shape == 2
        return Expr(:call, bop, a, b)
    elseif shape == 3
        return Expr(:call, use_fma ? :fma : :muladd, a, b, c)
    elseif shape == 4
        return :(ifelse(isnan($a), -0.0, ifelse(isinf($b), copysign(1.0, $b), $a + $b)))
    elseif shape == 5
        return Expr(:call, bop, Expr(:call, uop, a), Expr(:call, :+, b, c))
    else
        return :(try; sqrt($a); catch e; e isa DomainError ? -1.0 : rethrow(); end)
    end
end

float64_expr_gen() = _FLOAT64_EXPR_GEN

# Supposition generator for well-typed Julia control-flow bodies over (n::Int64, k::Int64)
const _CONTROLFLOW_PROGRAM_GEN = @composed function _controlflow_prog(
    kind = Data.Integers(1, 4),
    bound = Data.Integers(Int64(0), Int64(12)),
    skip_at = Data.Integers(Int64(1), Int64(6)),
    stop_at = Data.Integers(Int64(2), Int64(10)),
    branch_thresh = Data.Integers(Int64(-5), Int64(5)),
)
    if kind == 1
        return quote
            acc = Int64(0)
            lim = clamp(n, Int64(0), Int64($bound))
            for i in Int64(1):lim
                if i == Int64($skip_at)
                    continue
                elseif i > Int64($stop_at)
                    break
                end
                if i + k < Int64($branch_thresh)
                    acc += i * Int64(3)
                elseif iseven(i)
                    acc -= i
                else
                    acc = (acc ⊻ (i + k)) + Int64(1)
                end
            end
            acc
        end
    elseif kind == 2
        return quote
            i = Int64(0)
            acc = Int64(1)
            lim = clamp(abs(n), Int64(0), Int64($bound))
            while i < lim
                i += Int64(1)
                if i == Int64($skip_at)
                    continue
                end
                if i == Int64($stop_at) && k == Int64(0)
                    return acc + i
                end
                acc = acc * Int64(2) + (i ⊻ k)
                if acc > Int64(10000)
                    break
                end
            end
            acc
        end
    elseif kind == 3
        return quote
            bonus = Int64(0)
            out = Int64(0)
            try
                if n < Int64($branch_thresh)
                    out = div(n + Int64($bound), k)
                else
                    out = mod(n, k)
                end
            catch e
                if e isa DivideError
                    out = Int64(-77)
                else
                    rethrow()
                end
            finally
                bonus = Int64(13)
            end
            out + bonus
        end
    else
        return quote
            total = Int64(0)
            m = clamp(abs(n), Int64(0), Int64($bound))
            for i in Int64(1):m
                if i == Int64($skip_at)
                    continue
                end
                for j in Int64(1):Int64(5)
                    if i + j > Int64($stop_at)
                        break
                    end
                    total += (i * j) + (k & Int64(7))
                end
            end
            total
        end
    end
end

controlflow_program_gen() = _CONTROLFLOW_PROGRAM_GEN

end # module FuzzGenerators
