# The registry (src/julia/parity.jl): a marked definition evaluated again, as Revise does when a live
# session reloads its file (D39), replaces its own entry, so the registry keeps one entry per
# definition and anchor_of still finds one.
using Test
using WasmTarget

const W = WasmTarget
# a registry entry's own definition, parsed from its first line in its file and evaluated again in
# its module, as Revise evaluates a changed definition
function _reevaluate(e)
    local lines = readlines(string(e.file))
    local text = repeat("\n", e.first - 1) * join(lines[e.first:end], '\n')
    local ex, _ = Meta.parse(text, e.first; filename = string(e.file))
    Core.eval(e.mod, ex)
end

@testset "the registry: a definition evaluated again replaces its entry" begin
    local saved = copy(W.REGISTRY)
    try
        local n = length(W.REGISTRY)
        local compile = W.Dart2Wasm.compile
        local p = only(x for x in W.REGISTRY if x isa W.ParityEntry &&
                       any(s -> isdefined(x.mod, s) && getglobal(x.mod, s) === compile, x.names))
        local nq = count(x -> x isa W.QuarantineEntry && :check_subset in x.names, W.REGISTRY)
        local q = first(x for x in W.REGISTRY if x isa W.QuarantineEntry && :check_subset in x.names)
        local a = W.anchor_of(compile)
        _reevaluate(p)
        _reevaluate(q)
        @test length(W.REGISTRY) == n
        @test W.anchor_of(compile) == a   # one entry binds it, not the old and the new
        @test count(x -> x isa W.QuarantineEntry && :check_subset in x.names, W.REGISTRY) == nq
        # the entry left is the new evaluation's: this process's, with the worlds it spanned
        local p2 = only(x for x in W.REGISTRY if x isa W.ParityEntry && x.anchor == p.anchor)
        @test p2.pid == getpid() && p2.worlds != p.worlds
    finally
        copy!(W.REGISTRY, saved)
    end
end

# an entry's lines are its definition's whole text: parsed alone, lines first to last are one
# complete statement, its closing `end` the last line (a line short, the statement is incomplete)
@testset "the registry: an entry's lines span its definition's text" begin
    local text(e, a, b) = join(readlines(string(e.file))[a:b], '\n')
    local complete(s) = (ex = Meta.parse(s; raise = false); !(Meta.isexpr(ex, :incomplete) || Meta.isexpr(ex, :error)))
    local q = first(x for x in W.REGISTRY if x isa W.QuarantineEntry && :check_subset in x.names)
    @test strip(readlines(string(q.file))[q.last]) == "end"
    @test complete(text(q, q.first, q.last)) && !complete(text(q, q.first, q.last - 1))
    local bad = [e for e in W.REGISTRY if isfile(string(e.file)) && !complete(text(e, e.first, e.last))]
    @test isempty(bad)
end

# a dart field whose type dart-format breaks from its name (code_generator.dart:5207 SwitchInfo's
# dynamicTypeGuard): the name alone on its line, nullable by the type ending the line above
@testset "check_typed_fields: a dart field split across lines reads its nullability from the line above" begin
    mktempdir() do sdk
        local file = joinpath(sdk, "pkg", "dart2wasm", "lib", "code_generator.dart")
        mkpath(dirname(file))
        write(file, """
            class Planted {
              void Function(int a, int b)?
              splitNullable;
              void Function(int a, int b)
              splitPlain;
              int? oneLine;
            }
            """)
        local anchor = "dart2wasm/lib/code_generator.dart:1 Planted"
        @test W._dart_nullable(sdk, anchor, :split_nullable) === nothing
        @test occursin("not nullable", something(W._dart_nullable(sdk, anchor, :split_plain), ""))
        @test W._dart_nullable(sdk, anchor, :one_line) === nothing
    end
end

# K0.3 (C0, L202's construction): a closed sum's, an enum's and a construction's precedent is named by the
# record its mark builds (precedent_of), refused at the line of a @quarantine sum without one, and checked at
# load by reflection (check_precedents), so a raw Base.@enum or a sum with no mark cannot load
module PrecedentPlant
struct KindA end
struct KindB end
@enum Color red green
struct Thing end
check(::Val{:Thing}) = 0
check(::Val{:closed}) = 0
check(::Val{:BogusUndefined}) = 0
end

@testset "every closed sum, enum and construction names its precedent (K0.3)" begin
    @test W.construction_check(Val(:precedent)) == 0
    @test W._cited_precedent("precedent(rust: enum)") == "precedent(rust: enum)"
    @test W._cited_precedent("julia/base/docs/Docs.jl:161 DocStr") == "precedent(julia: julia/base/docs/Docs.jl:161 DocStr)"
    @test W._cited_precedent("pkg/kernel/lib/canonical_name.dart:429 Reference") == "precedent(dart: pkg/kernel/lib/canonical_name.dart:429 Reference)"
    @test W._cited_precedent("WasmTarget's own table") === nothing
    # the package's own sums: a @parity sum's precedent is its anchor, a @quarantine sum's its pin
    local own(n) = first(e for e in W.REGISTRY if n in e.names)
    @test W.precedent_of(own(:CompilationResult)) == "precedent(dart: dart2wasm/lib/compile.dart:55 CompilationResult)"
    @test startswith(something(W.precedent_of(own(:RegistryEntry)), ""), "precedent(julia: ")

    local P = PrecedentPlant
    local q(names, pin, necessity; methods = Method[]) =
        W.QuarantineEntry(P, necessity, "Core.Union", names, :plant, 1, 1, "plant", pin, UInt(0):UInt(0), Int32(0), methods)
    local refusal(f) = try; f(); nothing; catch e; e isa W.ConstructionViolation ? e.what : rethrow(); end
    local none = Method[]
    local sums = Tuple{Module,Symbol}[(P, :Sum)]
    # a raw @enum and a sum with no record: each refused by name
    local r = refusal(() -> W.check_precedents(P, W.RegistryEntry[], Tuple{Module,Symbol}[], none))
    @test r !== nothing && occursin("Color, an @enum, is written without @parity or @quarantine", r)
    r = refusal(() -> W.check_precedents(P, W.RegistryEntry[q([:Color], "julia/base/Enums.jl:144 enum", "x")], sums, none))
    @test r !== nothing && occursin("Sum, a closed sum, is written without", r) && !occursin("Color", r)
    # a record naming no precedent: declared unpinned and its necessity writing none
    r = refusal(() -> W.check_precedents(P, W.RegistryEntry[q([:Color], "unpinned", "no precedent here")], Tuple{Module,Symbol}[], none))
    @test r !== nothing && occursin("Color, an @enum, names no precedent", r)
    # an unpinned record whose necessity writes one, and a pinned one, each pass
    @test W.check_precedents(P, W.RegistryEntry[q([:Color], "unpinned", "as dart's enum (precedent(dart: enum))")], Tuple{Module,Symbol}[], none) == 0
    @test W.check_precedents(P, W.RegistryEntry[q([:Color], "julia/base/Enums.jl:144 enum", "x"), q([:Sum], "", "precedent(rust: enum)")], sums, none) == 0
    # a construction's assertion made by no marked definition, then one naming none, then its tag's definition unmarked
    local checks = collect(methods(P.check))
    local thing = only(m for m in checks if Base.unwrap_unionall(m.sig).parameters[end] === Val{:Thing})
    local closed = only(m for m in checks if Base.unwrap_unionall(m.sig).parameters[end] === Val{:closed})
    local bogus = only(m for m in checks if Base.unwrap_unionall(m.sig).parameters[end] === Val{:BogusUndefined})
    local color = q([:Color], "julia/base/Enums.jl:144 enum", "x")
    r = refusal(() -> W.check_precedents(P, W.RegistryEntry[color], Tuple{Module,Symbol}[], [thing]))
    @test r !== nothing && occursin("is made by no marked definition", r)
    r = refusal(() -> W.check_precedents(P, W.RegistryEntry[color, q([:check], "unpinned", "x"; methods = [thing])], Tuple{Module,Symbol}[], [thing]))
    @test r !== nothing && occursin("construction_check(::Val{:Thing}) names no precedent", r) &&
        occursin("Thing, the definition construction_check(::Val{:Thing}) asserts, is written without", r)
    @test W.check_precedents(P, W.RegistryEntry[color, q([:check], "pkg/x.dart:1 y", "x"; methods = [thing, closed]),
                                                q([:Thing], "", "precedent(rust: newtype)")], Tuple{Module,Symbol}[], [thing, closed]) == 0
    # HIGH-4: a construction_check(::Val{name}) whose name is not defined in c.module/submodules and not a check-only tag is refused
    r = refusal(() -> W.check_precedents(P, W.RegistryEntry[color, q([:check], "pkg/x.dart:1 y", "x"; methods = [bogus])], Tuple{Module,Symbol}[], [bogus]))
    @test r !== nothing && occursin("Val{:BogusUndefined}", r) && occursin("names no binding", r)
end

# a @quarantine sum or enum whose record names no precedent is refused at its own line (K0.3)
module PrecedentLine
using WasmTarget: @quarantine, @closed
struct KindA end
struct KindB end
end
@testset "a @quarantine closed sum or enum without its precedent refuses at its line (K0.3)" begin
    # written as a file of src/julia would be, the scope the refusal guards (a plant elsewhere is no WasmTarget definition)
    local at = LineNumberNode(1, Symbol(joinpath(W.SRC, "julia", "precedent_plant.jl")))
    local refusal(def, api) = try
        Core.eval(PrecedentLine, Expr(:macrocall, Symbol("@quarantine"), at, :unpinned, "its reason no precedent", api, def)); nothing
    catch e
        local x = e isa LoadError ? e.error : e
        x isa W.ConstructionViolation ? x.what : rethrow()
    end
    local r = refusal(:(@closed const Sum = Union{KindA, KindB}), :(Core.Union))
    @test r !== nothing && occursin("precedent_plant.jl:1", r) && occursin("the closed sum names no precedent", r)
    r = refusal(:(@enum Color red green), :(Base.var"@enum"))
    @test r !== nothing && occursin("the @enum names no precedent", r)
    @test !isdefined(PrecedentLine, :Sum) && !isdefined(PrecedentLine, :Color)
end

module KwargSigPlant
using WasmTarget: @parity
end

module KwargGoodPlant
using WasmTarget: @parity
end

@testset "L214: check_typed_signatures refuses untyped keyword parameters on @parity methods" begin
    local n0 = length(W.REGISTRY)
    try
        mktempdir() do dir
            local good_f = joinpath(dir, "kw_good.jl")
            write(good_f, """
                @parity "dart2wasm/lib/translator.dart:10 Translator.okKw" ok_kw(x::Int; flag::Bool = false)::Int = flag ? x : 0
                """)
            Base.include(KwargGoodPlant, good_f)
            local bad_f = joinpath(dir, "kw_bad.jl")
            write(bad_f, """
                @parity "dart2wasm/lib/translator.dart:10 Translator.okKw" ok_kw(x::Int; flag::Bool = false)::Int = flag ? x : 0
                @parity "dart2wasm/lib/translator.dart:10 Translator.badUntypedKw" bad_untyped_kw(x::Int; flag = false)::Int = flag ? x : 0
                @parity "dart2wasm/lib/translator.dart:10 Translator.badReqKw" bad_req_kw(x::Int; flag)::Int = flag ? x : 0
                @parity "dart2wasm/lib/translator.dart:10 Translator.badTvarKw" function bad_tvar_kw(x::Vector{T}; flag::T = 0)::Int where {T}
                    return 0
                end
                @parity "dart2wasm/lib/translator.dart:10 Translator.badVarargKw" bad_vararg_kw(x::Int; kw...)::Int = x
                """)
            Base.include(KwargSigPlant, bad_f)
            local sdk = something(W._pin_sdk(), "")
            @test W.check_typed_signatures(KwargGoodPlant, sdk) == 0
            local err = try; W.check_typed_signatures(KwargSigPlant, sdk); nothing; catch e; e isa W.ConstructionViolation ? e.what : rethrow(); end
            @test err !== nothing
            @test !occursin("ok_kw", err)
            @test occursin("bad_untyped_kw's keyword parameter flag is untyped (Any)", err)
            @test occursin("bad_req_kw's keyword parameter flag is untyped (Any)", err)
            @test occursin("bad_tvar_kw's keyword parameter flag is an unbounded type variable", err)
            @test occursin("bad_vararg_kw's keyword parameter kw... is an untyped keyword vararg", err)
        end
    finally
        resize!(W.REGISTRY, n0)
    end
end

@testset "Windows mixed path-separator normalization across parity checks" begin
    local win_src = raw"C:\Users\runner\.julia\packages\WasmTarget\abc\src"
    local win_mixed = raw"C:\Users\runner\.julia\packages\WasmTarget\abc\src\wasm_builder/serialize/serializer.jl"
    local win_norm = raw"C:\Users\runner\.julia\packages\WasmTarget\abc\src\wasm_builder\serialize\serializer.jl"
    local win_other = raw"C:\Users\runner\.julia\packages\WasmTarget\abc\src_other\wasm_builder\serialize\serializer.jl"
    @test W._norm_path(win_mixed) == W._norm_path(win_norm)
    @test W._inside(win_mixed, win_src)
    @test W._inside(win_norm, win_src)
    @test !W._inside(win_other, win_src)
    local win_julia = raw"C:\Users\runner\.julia\packages\WasmTarget\abc\src\julia/parity.jl"
    local win_patch = raw"C:\Users\runner\.julia\packages\WasmTarget\abc\src\patch/string.jl"
    @test W._inside(win_julia, win_src * raw"\julia")
    @test W._inside(win_patch, win_src * raw"\patch")
    local ser_path = W._jl_path("wasm_builder/lib/src/serialize/serializer.dart")
    local ser_mixed = replace(ser_path, "/" => "\\")
    @test W._norm_path(ser_path) == W._norm_path(ser_mixed)
end
