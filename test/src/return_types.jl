# C4, K4.1: every method @parity or @quarantine marks declares its return type (`call::R`), refused at its
# line by the macros for WasmTarget's own files and modules, and re-verified at package load by
# `check_typed_returns` (`construction_check(::Val{:check_typed_returns})`).
using Test
using WasmTarget

const W = WasmTarget

module ReturnTypesMacroPlant
using WasmTarget: @parity, @quarantine, @unported
end

module ReturnTypesGoodPlant
using WasmTarget: @parity, @quarantine
end

module ReturnTypesBadParityPlant
using WasmTarget: @parity
end

module ReturnTypesBadQuarantinePlant
using WasmTarget: @quarantine
end

@testset "K4.1 return types: package load check and _return_fault" begin
    @test W.construction_check(Val(:check_typed_returns)) == 0
    @test W.check_typed_returns(W) == 0

    # positive forms: declared return types and non-method definitions
    for ex in (
        :(function f(x::Int)::Int; x; end),
        :(f(x::Int)::Int = x),
        :(function f(x::T)::T where {T}; x; end),
        :((f(x::T)::T) where {T} = x),
        :(function (c::C)(x::Int)::Int; x; end),
        :(@inline function f(x::Int)::Int; x; end),
        :(Base.@noinline f(x::Int)::Int = x),
        :(@consistent_overlay MT @assume_effects :total function f(x::Int)::Int; x; end),
        :(@unported function f(x::Int)::Int end),
        :(function f end),
        :(struct S; x::Int; end),
        :(const X = 1),
        :(abstract type A end),
        :(macro m(x); x; end),
        :(module M end),
    )
        @test W._return_fault(ex) === nothing
    end

    # negative forms: method definitions with no declared return type
    for (ex, name) in (
        (:(function f(x::Int); x; end), "f"),
        (:(g(x::Int) = x), "g"),
        (:(function h(x::T) where {T}; x; end), "h"),
        (:(k(x::T) where {T} = x), "k"),
        (:(function (c::C)(x::Int); x; end), "c::C"),
        (:(@inline function m(x::Int); x; end), "m"),
        (:(Base.@noinline n(x::Int) = x), "n"),
        (:(Base.Experimental.@consistent_overlay MT function o(x::Int); x; end), "o"),
        (:(@unported function p(x::Int) end), "p"),
    )
        local why = W._return_fault(ex)
        @test why !== nothing && occursin(name, why) && occursin("K4.1", why)
    end

    # HIGH-2: explicit ::Any / ::Core.Any is refused unless allow_any = true
    for ex in (
        :(function f_any(x::Int)::Any; x; end),
        :(g_any(x::Int)::Core.Any = x),
        :(function h_any(x::T)::Any where {T}; x; end),
    )
        local why = W._return_fault(ex)
        @test why !== nothing && occursin("HETEROGENEOUS_RETURNS", why)
        @test W._return_fault(ex; allow_any = true) === nothing
    end
end

@testset "K4.1 return types: @parity and @quarantine refuse untyped methods at their line" begin
    local n0 = length(W.REGISTRY)
    try
        local refusal(code::String, file::String) = try
            Base.include_string(ReturnTypesMacroPlant, code, file)
            nothing
        catch e
            local x = e
            while x isa LoadError
                x = x.error
            end
            x isa W.ConstructionViolation ? x.what : rethrow()
        end

        local qfile = joinpath(W.SRC, "julia", "return_plant.jl")
        local pfile = joinpath(W.SRC, "translator.jl")

        local r = refusal("@quarantine pin\"julia/base/expr.jl:277 inline\" \"why\" Base.identity f_untyped(x::Int) = identity(x)\n", qfile)
        @test r !== nothing && occursin("return_plant.jl:1", r) && occursin("f_untyped", r) && occursin("K4.1", r)
        @test !isdefined(ReturnTypesMacroPlant, :f_untyped)

        r = refusal("@quarantine pin\"julia/base/expr.jl:277 inline\" \"why\" Base.identity function g_untyped(x::Int)\n    return identity(x)\nend\n", qfile)
        @test r !== nothing && occursin("g_untyped", r) && occursin("K4.1", r)
        @test !isdefined(ReturnTypesMacroPlant, :g_untyped)

        r = refusal("@quarantine pin\"julia/base/expr.jl:277 inline\" \"why\" Base.identity function h_untyped(x::T) where {T}\n    return identity(x)\nend\n", qfile)
        @test r !== nothing && occursin("h_untyped", r) && occursin("K4.1", r)
        @test !isdefined(ReturnTypesMacroPlant, :h_untyped)

        r = refusal("@quarantine pin\"julia/base/expr.jl:277 inline\" \"why\" Base.identity @inline i_untyped(x::Int) = identity(x)\n", qfile)
        @test r !== nothing && occursin("i_untyped", r) && occursin("K4.1", r)
        @test !isdefined(ReturnTypesMacroPlant, :i_untyped)

        r = refusal("@parity \"dart2wasm/lib/translator.dart:10 Translator.translateType\" translate_type(t::Int) = t\n", pfile)
        @test r !== nothing && occursin("translator.jl:1", r) && occursin("translate_type", r) && occursin("K4.1", r)
        @test !isdefined(ReturnTypesMacroPlant, :translate_type)

        r = refusal("@parity \"dart2wasm/lib/translator.dart:20 Translator.isStruct\" @unported function is_struct(t::Int) end\n", pfile)
        @test r !== nothing && occursin("is_struct", r) && occursin("K4.1", r)
        @test !isdefined(ReturnTypesMacroPlant, :is_struct)

        # HIGH-2: unlisted ::Any is refused at macro expansion for both @parity and @quarantine
        r = refusal("@parity \"dart2wasm/lib/translator.dart:10 Translator.translateType\" translate_any(t::Int)::Any = t\n", pfile)
        @test r !== nothing && occursin("translate_any", r) && occursin("HETEROGENEOUS_RETURNS", r)
        @test !isdefined(ReturnTypesMacroPlant, :translate_any)

        r = refusal("@quarantine pin\"julia/base/expr.jl:277 inline\" \"why\" Base.identity q_any(x::Int)::Any = identity(x)\n", qfile)
        @test r !== nothing && occursin("q_any", r) && occursin("HETEROGENEOUS_RETURNS", r)
        @test !isdefined(ReturnTypesMacroPlant, :q_any)

        # typed definitions at the same src paths load and bind normally
        Base.include_string(ReturnTypesMacroPlant,
            "@quarantine pin\"julia/base/expr.jl:277 inline\" \"why\" Base.identity f_typed(x::Int)::Int = identity(x)\n", qfile)
        Base.include_string(ReturnTypesMacroPlant,
            "@parity \"dart2wasm/lib/translator.dart:10 Translator.translateType\" translate_type(t::Int)::Int = t\n", pfile)
        @test Base.invokelatest(() -> ReturnTypesMacroPlant.f_typed(42)) == 42
        @test Base.invokelatest(() -> ReturnTypesMacroPlant.translate_type(7)) == 7
    finally
        resize!(W.REGISTRY, n0)
    end
end

@testset "K4.1 return types: check_typed_returns load check positives and negatives" begin
    local n0 = length(W.REGISTRY)
    try
        local refusal(f) = try; f(); nothing; catch e; e isa W.ConstructionViolation ? e.what : rethrow(); end
        mktempdir() do dir
            local good = joinpath(dir, "good.jl")
            write(good, """
                @parity "dart2wasm/lib/translator.dart:10 Translator.translateType" translate_type(t::Int)::Int = t
                @parity "dart2wasm/lib/translator.dart:20 Translator.isStruct" function is_struct(t::T)::Bool where {T}
                    return true
                end
                @parity "dart2wasm/lib/translator.dart:1 Translator" struct Translator
                    n::Int
                    Translator(n::Int) = new(n)
                end
                @quarantine pin"julia/base/expr.jl:277 inline" "why" Base.identity @inline q_typed(x::Int)::Int = identity(x)
                @quarantine pin"julia/base/expr.jl:277 inline" "why" Core.Int const Q_CONST = Int(1)
                @parity "dart2wasm/lib/translator.dart:30 Translator.translate" function translate end
                """)
            Base.include(ReturnTypesGoodPlant, good)
            @test W.check_typed_returns(ReturnTypesGoodPlant) == 0

            local bad_p = joinpath(dir, "bad_parity.jl")
            write(bad_p, "@parity \"dart2wasm/lib/translator.dart:10 Translator.translateType\" translate_type(t::Int) = t\n")
            Base.include(ReturnTypesBadParityPlant, bad_p)
            local r = refusal(() -> W.check_typed_returns(ReturnTypesBadParityPlant))
            @test r !== nothing && occursin("bad_parity.jl:1", r) && occursin("translate_type", r) && occursin("K4.1", r)

            local bad_q = joinpath(dir, "bad_quarantine.jl")
            write(bad_q, "@quarantine pin\"julia/base/expr.jl:277 inline\" \"why\" Base.identity q_untyped(x::Int) = identity(x)\n")
            Base.include(ReturnTypesBadQuarantinePlant, bad_q)
            r = refusal(() -> W.check_typed_returns(ReturnTypesBadQuarantinePlant))
            @test r !== nothing && occursin("bad_quarantine.jl:1", r) && occursin("q_untyped", r) && occursin("K4.1", r)

            # recorded line out of range
            local oob = W.RegistryEntry[W.QuarantineEntry(ReturnTypesGoodPlant, "why", "Base.identity", [:x], Symbol(good), 999, 999, "oob", "unpinned", UInt(0):UInt(0), Int32(0), Method[])]
            r = refusal(() -> W.check_typed_returns(ReturnTypesGoodPlant, oob))
            @test r !== nothing && occursin("good.jl:999", r) && occursin("the file has no line 999", r)

            # recorded line holds no @parity or @quarantine definition
            local plain = joinpath(dir, "plain.jl")
            write(plain, "plain_fn(x::Int) = x\n")
            local nomark = W.RegistryEntry[W.QuarantineEntry(ReturnTypesGoodPlant, "why", "Base.identity", [:plain_fn], Symbol(plain), 1, 1, "plain", "unpinned", UInt(0):UInt(0), Int32(0), Method[])]
            r = refusal(() -> W.check_typed_returns(ReturnTypesGoodPlant, nomark))
            @test r !== nothing && occursin("plain.jl:1", r) && occursin("holds no @parity or @quarantine definition", r)

            # HIGH-2: unlisted ::Any on @quarantine or @parity is refused; stale allowlist row is refused
            local any_q = joinpath(dir, "any_q.jl")
            write(any_q, "@quarantine pin\"julia/base/expr.jl:277 inline\" \"why\" Base.identity q_any(x::Int)::Any = identity(x)\n")
            local q_any_reg = W.RegistryEntry[W.QuarantineEntry(ReturnTypesGoodPlant, "why", "Base.identity", [:q_any], Symbol(any_q), 1, 1, "q_any", "julia/base/expr.jl:277 inline", UInt(0):UInt(0), Int32(0), Method[])]
            r = refusal(() -> W.check_typed_returns(ReturnTypesGoodPlant, q_any_reg, ()))
            @test r !== nothing && occursin("q_any", r) && occursin("HETEROGENEOUS_RETURNS", r)
            # when listed in allow with valid reason & pin, it passes
            local allow_one = (("any_q.jl", "q_any", "x", "holds arbitrary Julia value", "julia/base/expr.jl:277 inline"),)
            @test W.check_typed_returns(ReturnTypesGoodPlant, q_any_reg, allow_one) == 0
            # stale row in allowlist is refused
            local allow_stale = (allow_one..., ("any_q.jl", "gone", "x", "stale", "julia/base/expr.jl:277 inline"))
            r = refusal(() -> W.check_typed_returns(ReturnTypesGoodPlant, q_any_reg, allow_stale))
            @test r !== nothing && occursin("stale row", r)
            # @parity ::Any is refused even if listed in allow
            local any_p = joinpath(dir, "any_p.jl")
            write(any_p, "@parity \"dart2wasm/lib/translator.dart:10 Translator.translateType\" translate_any(t::Int)::Any = t\n")
            local p_any_reg = W.RegistryEntry[W.ParityEntry(ReturnTypesGoodPlant, "dart2wasm/lib/translator.dart:10 Translator.translateType", true, false, [:translate_any], Symbol(any_p), 1, 1, UInt(0):UInt(0), Int32(0), Method[])]
            local allow_p = (("any_p.jl", "translate_any", "t", "not allowed", "dart2wasm/lib/translator.dart:10 Translator.translateType"),)
            r = refusal(() -> W.check_typed_returns(ReturnTypesGoodPlant, p_any_reg, allow_p))
            @test r !== nothing && occursin("translate_any", r) && occursin("HETEROGENEOUS_RETURNS", r)
        end
    finally
        resize!(W.REGISTRY, n0)
    end
end
