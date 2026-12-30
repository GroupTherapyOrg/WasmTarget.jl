# Every arithmetic intrinsic of Julia at every width, on the values at the edges of its type, against native: as variables, and with each
# operand in turn a constant, which the code generator may fold. An answer is a hash of all of an operation's results; where one differs, the
# values it differs at are found and named. After Cranelift's filetests of each instruction by type, and the constants of Alive2's tests.
module IntrinsicValuesTest
using Test, WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))

module Ops
const I = Core.Intrinsics
bits(x::Union{Int8,Int16,Int32,Int64,UInt8,UInt16,UInt32,UInt64}) = x % UInt64
bits(x::Union{Int128,UInt128}) = (x % UInt64) ⊻ ((x >>> 64) % UInt64) * 0x9e3779b97f4a7c15
bits(x::Bool) = x ? 0x0000000000000001 : 0x0000000000000002
bits(x::Float16) = isnan(x) ? 0x0000000000000007 : UInt64(reinterpret(UInt16, x))
bits(x::Float32) = isnan(x) ? 0x0000000000000007 : UInt64(reinterpret(UInt32, x))
bits(x::Float64) = isnan(x) ? 0x0000000000000007 : reinterpret(UInt64, x)
bits(x::Tuple) = bits(x[1]) * 0x0000000000000003 + bits(x[2])
mix(h::UInt64, b::UInt64) = (h ⊻ b) * 0x00000100000001b3

edges(::Type{Bool}) = [false, true]
edges(::Type{T}) where {T<:Integer} = T[T(0), T(1), T(2), T(3), T(sizeof(T) * 8 - 1), T(sizeof(T) * 8), typemax(T) >> 1, typemax(T) - T(1), typemax(T),
    typemin(T), typemin(T) + T(1), T(-1 % T), T(-2 % T), (T(1) << (sizeof(T) * 8 - 1)), (T(1) << (sizeof(T) * 8 - 1)) + T(1), T(0x55 % T)]
edges(::Type{T}) where {T<:AbstractFloat} = T[0.0, -0.0, 1.0, -1.0, 0.5, -0.5, 1.5, 2.5, -2.5, 3.0, floatmax(T), -floatmax(T), floatmin(T), nextfloat(T(0)),
    Inf, -Inf, NaN, eps(T), nextfloat(T(1)), prevfloat(T(1))]

const INTS = (Int8, UInt8, Int16, UInt16, Int32, UInt32, Int64, UInt64, Int128, UInt128)
const FLOATS = (Float16, Float32, Float64)
const BINARY = (:add_int, :sub_int, :mul_int, :and_int, :or_int, :xor_int, :shl_int, :lshr_int, :ashr_int, :eq_int, :ne_int, :slt_int, :sle_int, :ult_int, :ule_int,
    :checked_sadd_int, :checked_uadd_int, :checked_ssub_int, :checked_usub_int, :checked_smul_int, :checked_umul_int,
    :checked_sdiv_int, :checked_udiv_int, :checked_srem_int, :checked_urem_int, :sdiv_int, :udiv_int, :srem_int, :urem_int)
const UNARY = (:neg_int, :not_int, :bswap_int, :ctpop_int, :ctlz_int, :cttz_int, :flipsign_int)
const FBINARY = (:add_float, :sub_float, :mul_float, :div_float, :eq_float, :ne_float, :lt_float, :le_float, :fpiseq, :copysign_float)
const FUNARY = (:neg_float, :abs_float, :ceil_llvm, :floor_llvm, :trunc_llvm, :rint_llvm, :sqrt_llvm)

# a raw division of these is undefined
undefined_at(op::Symbol, x, y) = op in (:sdiv_int, :udiv_int, :srem_int, :urem_int) && (iszero(y) || op in (:sdiv_int, :srem_int) && signed(y) == -1)
end

# the operations of one type, each a function of the values' numbers
function programs(T::Type)
    local list = Pair{String,Any}[]
    if T === Bool                                            # one bit: its true is -1 where its sign is taken
        for op in (:and_int, :or_int, :xor_int, :eq_int, :ne_int); push!(list, "$op" => (:(bits($(GlobalRef(Core.Intrinsics, op))(v[i], v[j]))))); end
        push!(list, "not_int" => (:(bits(I.not_int(v[i])))))
        for op in (:sext_int, :zext_int), S in Ops.INTS; push!(list, "$op $S" => (:(bits($(GlobalRef(Core.Intrinsics, op))($S, v[i]))))); end
        for op in (:sitofp, :uitofp), F in Ops.FLOATS; push!(list, "$op $F" => (:(bits($(GlobalRef(Core.Intrinsics, op))($F, v[i]))))); end
        return list
    end
    local values = Ops.edges(T)
    local two = T <: Integer ? Ops.BINARY : Ops.FBINARY
    for op in two
        # (of 128 bits refused: Base multiplies those in Julia, checked.jl's BrokenSignedInt)
        sizeof(T) == 16 && op in (:checked_smul_int, :checked_umul_int) && continue
        local raw = op in (:sdiv_int, :udiv_int, :srem_int, :urem_int)
        local guard = !raw ? :(false) : op in (:sdiv_int, :srem_int) ? :(iszero(y) || signed(y) == -1) : :(iszero(y))
        push!(list, "$op" => (:(x = v[i]; y = v[j]; $guard ? 0x05 % UInt64 : bits($(GlobalRef(Core.Intrinsics, op))(x, y)))))
        for (k, c) in enumerate(values)
            raw && Ops.undefined_at(op, c, c) || push!(list, "$op(x, $(repr(c)))" => (:(j == 1 || return 0x01 % UInt64; bits($(GlobalRef(Core.Intrinsics, op))(v[i], $c)))))
            push!(list, "$op($(repr(c)), y)" => (:(i == 1 || return 0x01 % UInt64; y = v[j]; $guard ? 0x05 % UInt64 : bits($(GlobalRef(Core.Intrinsics, op))($c, y)))))
        end
    end
    for op in (T <: Integer ? Ops.UNARY : Ops.FUNARY)
        op === :flipsign_int && (T <: Signed && push!(list, "$op" => (:(bits(I.flipsign_int(v[i], v[j]))))); continue)
        op === :bswap_int && sizeof(T) == 1 && continue
        push!(list, "$op" => (:(j == 1 || return 0x01 % UInt64; bits($(GlobalRef(Core.Intrinsics, op))(v[i])))))
    end
    T <: AbstractFloat && push!(list, "fma" => (:(bits(fma(v[i], v[j], v[3]) + fma(v[3], v[i], v[j])))))
    if T <: Integer
        for S in Ops.INTS
            sizeof(S) < sizeof(T) && push!(list, "trunc_int $S" => (:(j == 1 || return 0x01 % UInt64; bits(I.trunc_int($S, v[i])))))
            sizeof(S) > sizeof(T) && push!(list, "sext_int $S" => (:(j == 1 || return 0x01 % UInt64; bits(I.sext_int($S, v[i])))), "zext_int $S" => (:(j == 1 || return 0x01 % UInt64; bits(I.zext_int($S, v[i])))))
        end
        # (of 128 bits refused: Base converts those in Julia, float.jl)
        sizeof(T) < 16 && for F in Ops.FLOATS
            push!(list, "sitofp $F" => (:(j == 1 || return 0x01 % UInt64; bits(I.sitofp($F, v[i])))), "uitofp $F" => (:(j == 1 || return 0x01 % UInt64; bits(I.uitofp($F, v[i])))))
        end
    else
        for F in Ops.FLOATS
            sizeof(F) < sizeof(T) && push!(list, "fptrunc $F" => (:(j == 1 || return 0x01 % UInt64; bits(I.fptrunc($F, v[i])))))
            sizeof(F) > sizeof(T) && push!(list, "fpext $F" => (:(j == 1 || return 0x01 % UInt64; bits(I.fpext($F, v[i])))))
        end
        # inside the type's range, past which the answer is undefined; of 128 bits as above
        for S in Ops.INTS
            sizeof(S) == 16 && continue
            local op = S <: Signed ? :fptosi : :fptoui
            push!(list, "$op $S" => (:(j == 1 || return 0x01 % UInt64; x = v[i]; -120 < x < 120 && (x >= 0 || $(S <: Signed)) ? bits($(GlobalRef(Core.Intrinsics, op))($S, x)) : 0x05 % UInt64)))
        end
    end
    return list
end

# one program of a type's operations: the hash of operation `k` over every pair, or its answer at pair `at`
function program(T::Type)
    local list = programs(T)
    local n = length(Ops.edges(T))
    local names = Symbol[]
    for (k, (_, body)) in enumerate(list)
        local name = Symbol("op_", T, "_", k)
        push!(names, name)
        Core.eval(Ops, :(@noinline function $name(v::Vector{$T}, i::Int, j::Int)::UInt64
            try
                $body
            catch e
                e isa DivideError ? 0x000000000000dead : 0x000000000000beef
            end
        end))
    end
    # picked by halves, so no branch chain is long
    local pick(r) = length(r) == 1 ? :(return $(names[first(r)])(v, i, j)) :
        (m = (first(r) + last(r)) ÷ 2; :(k <= $m ? $(pick(first(r):m)) : $(pick(m+1:last(r)))))
    local one, whole = Symbol("one_", T), Symbol("whole_", T)
    Core.eval(Ops, :(@noinline $one(v::Vector{$T}, k::Int, i::Int, j::Int)::UInt64 = $(pick(1:length(names)))))
    Core.eval(Ops, :(function $whole(k::Int64, at::Int64)::Int64
        v = edges($T)
        at > 0 && return $one(v, k, (at - 1) ÷ $n + 1, (at - 1) % $n + 1) % Int64
        h = 0xcbf29ce484222325
        for i in 1:$n, j in 1:$n
            h = mix(h, $one(v, k, i, j))
        end
        return h % Int64
    end))
    return Base.invokelatest(getfield, Ops, whole), first.(list), n
end

function check(T::Type)
    local f, names, n = program(T)
    Base.invokelatest() do
        local plain = WasmTarget.compile(f, (Int64, Int64); optimize = false)
        local optimized = WasmTarget.compile(f, (Int64, Int64); optimize = true)
        local cases(which) = [Main.WTChild.RunCase("$T $(names[k])" * (at > 0 ? " at $(Ops.edges(T)[(at - 1) ÷ n + 1]), $(Ops.edges(T)[(at - 1) % n + 1])" : ""),
            plain, (Int64(k), Int64(at)), Main.WTChild.native_answer(f, (Int64(k), Int64(at))); optimized) for (k, at) in which]
        local wrong = Int[]
        for (k, r) in enumerate(Main.WTChild.run_cases(cases([(k, 0) for k in eachindex(names)])))
            @test r.ok || (push!(wrong, k); false)
        end
        for k in first(wrong, 8), r in Main.WTChild.run_cases(cases([(k, at) for at in 1:n*n]))
            r.ok || @info r.label r.why
        end
    end
end

@testset "intrinsics on $T, as native Julia" for T in (isempty(ARGS) ? (Bool, Ops.INTS..., Ops.FLOATS...) : Tuple(getfield(Base, Symbol(a)) for a in ARGS))
    check(T)
end
end
