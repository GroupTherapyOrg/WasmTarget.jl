# Layered trim_patches (TRIM_METHOD_TABLE), @wasm_overlay (EXT_METHOD_TABLE), General-safe
# stdlib extensions (Printf, Statistics, SparseArrays, TOML, Logging), and code provenance
# diagnostics (dev/MARCH.md 2.1, dev/LEDGER.md D57-D58).
module TrimAndExtTest
using Test, WasmTarget
using Logging, Printf, SparseArrays, Statistics, TOML
const W = WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WTChild = Main.WTChild

module TrimCases
using Logging, Printf, SparseArrays, Statistics, TOML, WasmTarget

dep_fn(x::Int64)::Int64 = (Base.depwarn("deprecated test", :dep_fn); x + Int64(1))
sprint_check(x::Int64)::Int64 = begin
    local s = sprint(print, x)
    local h = Int64(ncodeunits(s)) * Int64(1000)
    for i in 1:ncodeunits(s)
        h += Int64(codeunit(s, i)) * Int64(i)
    end
    return h
end
assert_fn(x::Int64)::Int64 = (@assert x > 0 "must be positive"; x * Int64(2))
sort_fn(x::Float64)::Int64 =
    Int64(searchsortedfirst([1.0, 2.0, 3.0, 4.0], x)) * Int64(10) +
    Int64(searchsortedlast([1.0, 2.0, 3.0, 4.0], x)) +
    (issorted([1.0, x, 5.0]) ? Int64(100) : Int64(0))

sprintf_check(x::Float64, n::Int64)::Int64 = begin
    local s = Printf.@sprintf("%.2f %d", x, n)
    local h = Int64(ncodeunits(s)) * Int64(10000)
    for i in 1:ncodeunits(s)
        h += Int64(codeunit(s, i)) * Int64(i)
    end
    return h
end

stats_fn(a::Float64, b::Float64, c::Float64, d::Float64)::Float64 = begin
    local v = [a, b, c, d]
    local w = [d, c, b, a]
    return Statistics.mean(v) + Statistics.std(v) + Statistics.median(v) +
           Statistics.cor(v, w) + Statistics.quantile(v, 0.25)
end

sparse_fn(v::Float64)::Float64 = begin
    local A = sparse([1, 2, 3, 1], [1, 2, 3, 3], [1.0, 2.0, 3.0, v], 3, 3)
    local y = A * [1.0, 2.0, 3.0]
    return y[1] + y[2] + y[3]
end

toml_fn(scale::Int64)::Int64 = begin
    local d = TOML.parse("a = 42\nb = true\narr = [10, 20, 30]\n[sec]\nx = 7\n")
    local a = d["a"]::Int64
    local b = (d["b"]::Bool) ? Int64(1) : Int64(0)
    local arr = d["arr"]::Vector{Int64}
    local sec = d["sec"]::Dict{String,Any}
    local x = sec["x"]::Int64
    return (a + b + arr[1] + arr[2] + arr[3] + x) * scale
end

logging_fn(x::Int64)::Int64 = begin
    @info "wasm info" x
    @warn "wasm warn" x
    local r = with_logger(NullLogger()) do
        @info "silenced" x
        return x * Int64(3)
    end
    return r + Int64(1)
end

idset_fn(x::Int64)::Int64 = begin
    local s = Base.IdSet{Any}()
    local k1 = "alpha"
    local k2 = "beta"
    push!(s, k1)
    push!(s, k2)
    push!(s, k1)
    local c1 = Int64(length(s))
    local h1 = (k1 in s) ? Int64(10) : Int64(0)
    delete!(s, k1)
    local h2 = (k1 in s) ? Int64(100) : Int64(0)
    local c2 = Int64(length(s))
    empty!(s)
    return c1 * Int64(1000) + h1 + h2 + c2 * Int64(100) + Int64(length(s)) + x
end

checked_arith_fn(x::Int64)::Int64 = begin
    local (s1, o1) = Base.Checked.add_with_overflow(typemax(Int128), Int128(1))
    local (s2, o2) = Base.Checked.sub_with_overflow(typemin(Int128), Int128(1))
    local (u1, o3) = Base.Checked.add_with_overflow(typemax(UInt128), UInt128(1))
    local (u2, o4) = Base.Checked.sub_with_overflow(UInt128(0), UInt128(1))
    local (u3, o5) = Base.Checked.add_with_overflow(typemax(UInt64), UInt64(1))
    local (u4, o6) = Base.Checked.sub_with_overflow(UInt64(0), UInt64(1))
    local (u5, o7) = Base.Checked.add_with_overflow(UInt8(250), UInt8(10))
    local (u6, o8) = Base.Checked.sub_with_overflow(UInt8(5), UInt8(10))
    local (n1, o9) = Base.Checked.add_with_overflow(Int128(x), Int128(5))
    local flags = (o1 ? 1 : 0) + (o2 ? 2 : 0) + (o3 ? 4 : 0) + (o4 ? 8 : 0) +
                  (o5 ? 16 : 0) + (o6 ? 32 : 0) + (o7 ? 64 : 0) + (o8 ? 128 : 0) + (o9 ? 256 : 0)
    return Int64(flags) * Int64(1000) + Int64(n1) + Int64(u5) + Int64(u6) + (s1 < 0 ? 1 : 0) + (s2 > 0 ? 2 : 0) + (u1 == 0 ? 4 : 0) + (u2 == typemax(UInt128) ? 8 : 0) + (u3 == 0 ? 16 : 0) + (u4 == typemax(UInt64) ? 32 : 0)
end

bigint_parse_fn(x::Int64)::Int64 = Int64(parse(BigInt, "1234567890123456")) + x

@noinline overlay_target(x::Int64)::Int64 = x + Int64(1)
WasmTarget.@wasm_overlay @noinline overlay_target(x::Int64)::Int64 = x + Int64(100)
overlay_caller(x::Int64)::Int64 = overlay_target(x)

@inline _bad_foreign_inner(x::Int64)::Int64 = ccall(:wt_nonexistent_test_sym, Int64, (Int64,), x)
bad_foreign_outer(x::Int64)::Int64 = _bad_foreign_inner(x) + Int64(1)

struct BadPtrHolder
    val::Int64
    ptr::Ptr{Cvoid}
end
@noinline function callee_returns_abs(k::Int64)
    k == 1 && return (Int64(1),)
    k == 2 && return (Int64(1), Int64(2))
    k == 3 && return (Int64(1), Int64(2), Int64(3))
    return (Int64(1), Int64(2), Int64(3), Int64(4))
end
# an array of a run-time rank and a size of the callee's: the call no pass resolves takes the callee's answer itself
caller_of_abs_callee(k::Int64)::Int64 = sizeof(Array{Int8,RANK[]}(undef, callee_returns_abs(k)))
# an array whose number of dimensions, and so whose type, only run time knows: no closed world holds its class, so a
# program with this call keeps the verifier's errors for all its others, which type flow resolves in a program without it
const RANK = Ref(2)
@noinline run_time_rank()::Int64 = (n = RANK[]; sizeof(Array{Int8,n}(undef, ntuple(_ -> 2, n))))

@noinline _bad_fc_a(x::Int64)::Int64 = ccall(:wt_precodegen_sym_a, Int64, (Int64,), x)
@noinline _bad_fc_b(x::Int64)::Int64 = ccall(:wt_precodegen_sym_b, Int64, (Int64,), x)
two_bad_foreign_calls(x::Int64)::Int64 = _bad_fc_a(x) + _bad_fc_b(x)

const BAD_PTR_TUPLE = (BadPtrHolder(1, Ptr{Cvoid}(UInt64(0x1234))), BadPtrHolder(2, C_NULL))
@noinline _use_ptr_holder(h::BadPtrHolder)::Int64 = h.ptr == C_NULL ? h.val : Int64(0)
bad_ptr_const_fn(x::Int64)::Int64 = _use_ptr_holder(BAD_PTR_TUPLE[x])

struct AbsFieldBox
    x::Real
end
abs_field_fn(b::AbsFieldBox)::Float64 = Float64(b.x + 1.0)

nonconst_glob_val = 42
nonconst_glob_fn()::Int64 = Int64(nonconst_glob_val + 1) + run_time_rank()

@noinline function unspec_fn_helper(x::Float64, @nospecialize(op::Function))::Float64
    return Float64(op(x) + op(x + 1.0))
end
const _UNSPEC_FN_BOX = Ref{Function}(sin)
unspec_fn_caller(x::Float64)::Float64 = unspec_fn_helper(x, _UNSPEC_FN_BOX[]) + run_time_rank()
# a function the caller names has a body of its own, whatever its mark asks of a session
unspec_fn_known(x::Float64)::Float64 = unspec_fn_helper(x, sin) + unspec_fn_helper(x, cos)

const _UNSPEC_TYPE_BOX = Ref{DataType}(Float64)
@noinline unspec_type_helper(@nospecialize(T::Type)) = zero(T)
unspec_type_caller() = unspec_type_helper(_UNSPEC_TYPE_BOX[]) + run_time_rank()

Base.@assume_effects :foldable @noinline function foldable_taint_helper(::Type{T}) where {T}
    local ps = T.parameters
    local acc = false
    for i in 1:length(ps)
        acc |= (ps[i] == Float64)
    end
    return acc
end
foldable_taint_caller(x::Float64)::Float64 = foldable_taint_helper(Tuple{Float64, Int64}) ? x : 0.0
foldable_taint_rejected(x::Float64)::Float64 = foldable_taint_caller(x) + run_time_rank()

# a method that asks not to be specialized still knows its arguments' types, and which of them it reads only run time does
@noinline widened_varargs(@nospecialize(xs...)) = string(xs[RANK[]])
mixed_varargs_fn()::Int64 = length(widened_varargs(1, 3 // 2, "a", 'c')::String)
function mixed_hvcat_varargs_fn()::Int64
    local M = Rational{Int64}[
        1 -1 0 0 0 0;
        3 // 2 -2 1 // 2 0 0 0;
        11 // 6 -3 3 // 2 -1 // 3 0 0;
        25 // 12 -4 3 -4 // 3 1 // 4 0;
        137 // 60 -5 5 -10 // 3 5 // 4 -1 // 5
    ]
    return Int64(numerator(M[5, 4]))
end

function tuple_slice_origin_fn(d::Int64)::Int64
    local sz = (4, 5, 6)
    return Int64(prod(sz[1:d]; init = 1))
end
tuple_slice_rejected_fn(d::Int64)::Int64 = (sz = (4, 5, 6); Int64(prod(sz[1:d]; init = 1)) + run_time_rank())

end # module TrimCases
const TC = TrimCases

@testset "trim_patches, EXT_METHOD_TABLE, stdlib extensions, and code provenance" begin
    # 1. Layered method table & cache isolation + zero world-age bump + zero Base mutation
    @test allunique(W.WasmCacheOwner(W.OverlayLayers(t, e)) for t in (true, false) for e in (true, false))
    @test only(methods(Base.depwarn, (Any, Any))).module === Base
    local w0 = Base.get_world_counter()
    local dep_raw = W.compile(Entry(TC.dep_fn, (Int64,)); config = Config(; optimize = false, trim_patches = true))
    local dep_err = try
        W.compile(Entry(TC.dep_fn, (Int64,)); config = Config(; optimize = false, trim_patches = false))
        nothing
    catch e
        e
    end
    @test dep_err isa W.RejectionError
    @test Base.get_world_counter() == w0
    local dep_opt = W.compile(Entry(TC.dep_fn, (Int64,)); config = Config(; optimize = true, trim_patches = true))

    # 2. @wasm_overlay targets EXT_METHOD_TABLE without mutating native dispatch
    @test TC.overlay_caller(Int64(5)) == Int64(6)
    local ov_raw = W.compile(Entry(TC.overlay_caller, (Int64,)); config = Config(; optimize = false))
    local ov_opt = W.compile(Entry(TC.overlay_caller, (Int64,)); config = Config(; optimize = true))

    # 3. The extensions of the standard libraries loaded above
    for ext in (:WasmTargetSparseArraysExt, :WasmTargetTOMLExt)
        @test Base.get_extension(WasmTarget, ext) !== nothing
    end

    # 4. Compile & differentially execute Base trim + stdlib suite in Node
    local cases = WTChild.RunCase[]
    push!(cases, WTChild.RunCase("dep_fn(41)", dep_raw, dep_opt, (Int64(41),), Int64(42), ""))
    push!(cases, WTChild.RunCase("overlay_caller(5)", ov_raw, ov_opt, (Int64(5),), Int64(105), ""))

    for (label, f, argtypes, args) in [
        ("sprint_check(42)", TC.sprint_check, (Int64,), (Int64(42),)),
        ("assert_fn(7)", TC.assert_fn, (Int64,), (Int64(7),)),
        ("sort_fn(2.5)", TC.sort_fn, (Float64,), (2.5,)),
        ("sprintf_check(3.14159, 42)", TC.sprintf_check, (Float64, Int64), (3.14159, Int64(42))),
        ("stats_fn(1,2,3,4)", TC.stats_fn, (Float64, Float64, Float64, Float64), (1.0, 2.0, 3.0, 4.0)),
        ("sparse_fn(5.0)", TC.sparse_fn, (Float64,), (5.0,)),
        ("logging_fn(9)", TC.logging_fn, (Int64,), (Int64(9),)),
        ("idset_fn(3)", TC.idset_fn, (Int64,), (Int64(3),)),
        ("checked_arith_fn(12)", TC.checked_arith_fn, (Int64,), (Int64(12),)),
        ("bigint_parse_fn(4)", TC.bigint_parse_fn, (Int64,), (Int64(4),)),
    ]
        local raw = W.compile(Entry(f, argtypes); config = Config(; optimize = false))
        local opt = W.compile(Entry(f, argtypes); config = Config(; optimize = true))
        push!(cases, WTChild.RunCase(label, raw, opt, args, f(args...), ""))
    end

    # TOML.parse: compile unoptimized (full parser + Dates + BigInt) and execute differentially
    local toml_raw = W.compile(Entry(TC.toml_fn, (Int64,)); config = Config(; optimize = false))
    push!(cases, WTChild.RunCase("toml_fn(2)", toml_raw, toml_raw, (Int64(2),), TC.toml_fn(Int64(2)), ""))

    for r in WTChild.run_cases(cases)
        @test (r.label => r.why) == (r.label => "")
    end

    # 5. Code provenance diagnostics pinpoint MethodInstance, inline file:line, stmt, type, and constant path
    local f_err = try
        W.compile(Entry(TC.bad_foreign_outer, (Int64,)); config = Config(; optimize = false))
        nothing
    catch e
        e
    end
    @test f_err isa W.RejectionError
    local f_msg = sprint(showerror, f_err)
    @test occursin("bad_foreign_outer", f_msg)
    @test occursin("_bad_foreign_inner", f_msg)
    @test occursin("trim_and_ext.jl", f_msg)
    @test occursin("NirForeignCall", f_msg)

    local c_err = try
        W.compile(Entry(TC.bad_ptr_const_fn, (Int64,)); config = Config(; optimize = false))
        nothing
    catch e
        e
    end
    @test c_err isa W.RejectionError
    local c_msg = sprint(showerror, c_err)
    @test occursin("constant path:", c_msg)
    @test occursin("BadPtrHolder", c_msg)
    @test occursin("0x1234", c_msg)

    # 6. TrimVerifier backward SSA provenance: unspecialized Function param, abstract field, non-const global, upstream SSA origin
    local uf_err = try; W.compile(Entry(TC.unspec_fn_caller, (Float64,)); config = Config(; optimize = false)); nothing; catch e; e; end
    @test uf_err isa W.RejectionError
    local uf_msg = sprint(showerror, uf_err)
    @test occursin("Provenance (origin of abstract type):", uf_msg)
    @test occursin("unspecialized Function parameter `op`", uf_msg)

    local af_err = try; W.compile(Entry(TC.abs_field_fn, (TC.AbsFieldBox,)); config = Config(; optimize = false)); nothing; catch e; e; end
    @test af_err isa W.RejectionError
    local af_msg = sprint(showerror, af_err)
    @test occursin("Provenance (origin of abstract type):", af_msg)
    @test occursin("abstract struct field", af_msg) && occursin("AbsFieldBox.x", af_msg)

    local ng_err = try; W.compile(Entry(TC.nonconst_glob_fn, ()); config = Config(; optimize = false)); nothing; catch e; e; end
    @test ng_err isa W.RejectionError
    local ng_msg = sprint(showerror, ng_err)
    @test occursin("Provenance (origin of abstract type):", ng_msg)
    @test occursin("non-const global", ng_msg) && occursin("nonconst_glob_val", ng_msg)

    local ts_err = try; W.compile(Entry(TC.tuple_slice_rejected_fn, (Int64,)); config = Config(; optimize = false)); nothing; catch e; e; end
    @test ts_err isa W.RejectionError
    local ts_msg = sprint(showerror, ts_err)
    @test occursin("Provenance (origin of abstract type):", ts_msg)
    @test occursin("PhiNode", ts_msg) && occursin("Tuple{Vararg{Int64}}", ts_msg) && occursin("runtime-length tuple", ts_msg)
    @test occursin("cascading from #1", af_msg)

    local nc_err = try; W.compile(Entry(Base.sin, (Real,)); config = Config(; optimize = false)); nothing; catch e; e; end
    @test nc_err isa W.RejectionError
    local nc_msg = sprint(showerror, nc_err)
    @test occursin("non-concrete parameter(s): arg #1 :: Real", nc_msg)

    # 7. Downward 1-hop callee-return provenance
    local dl_err = try; W.compile(Entry(TC.caller_of_abs_callee, (Int64,)); config = Config(; optimize = false)); nothing; catch e; e; end
    @test dl_err isa W.RejectionError
    local dl_msg = sprint(showerror, dl_err)
    @test occursin("callee ", dl_msg) && occursin("returns", dl_msg) && occursin("ReturnNode(s)", dl_msg)
    @test occursin("Tuple{Int64}", dl_msg) && occursin("Tuple{Int64, Int64}", dl_msg)

    # 8. Pre-codegen verify_nir_foreign_calls reports ALL unported ccalls at once
    local mf_err = try; W.compile(Entry(TC.two_bad_foreign_calls, (Int64,)); config = Config(; optimize = false)); nothing; catch e; e; end
    @test mf_err isa W.RejectionError
    local mf_msg = sprint(showerror, mf_err)
    @test occursin("wt_precodegen_sym_a", mf_msg)
    @test occursin("wt_precodegen_sym_b", mf_msg)

    # 9. Unspecialized Type parameter suggests ::Type{T} where {T} (not T::F where {F})
    local ut_err = try; W.compile(Entry(TC.unspec_type_caller, ()); config = Config(; optimize = false)); nothing; catch e; e; end
    @test ut_err isa W.RejectionError
    local ut_msg = sprint(showerror, ut_err)
    @test occursin("unspecialized Type parameter `T`", ut_msg)
    @test occursin("::Type{T} where {T}", ut_msg)
    @test !occursin("`T::F where {F}`", ut_msg)

    # 10. @assume_effects :foldable tainted by isoverlayed = true
    local ft_err = try; W.compile(Entry(TC.foldable_taint_rejected, (Float64,)); config = Config(; optimize = false)); nothing; catch e; e; end
    @test ft_err isa W.RejectionError
    local ft_msg = sprint(showerror, ft_err)
    @test occursin("@assume_effects :foldable", ft_msg)
    @test occursin("@consistent_overlay", ft_msg)
    @test occursin("Core._call_in_world_total", ft_msg)

    # 11. the mixed-type matrix literal (FBDF's pattern) compiles and runs, as do a method of mixed varargs, a function handed on, a slice and a sum of tuples whose length only run
    # time knows
    isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
    for r in Main.WTChild.run_cases([Main.WTChild.compiled_case("mixed_hvcat", W.compile, TC.mixed_hvcat_varargs_fn, ());
                                         Main.WTChild.compiled_case("mixed_varargs", W.compile, TC.mixed_varargs_fn, ());
                                         Main.WTChild.compiled_case("unspec_fn_known", W.compile, TC.unspec_fn_known, (0.5,));
                                         Main.WTChild.compiled_case("foldable_taint", W.compile, TC.foldable_taint_caller, (2.5,));
                                     [Main.WTChild.compiled_case("tuple_slice($k)", W.compile, TC.tuple_slice_origin_fn, (Int64(k),)) for k in (0, 2, 3)]])
        @test r.ok || (@info r.label r.why; false)
    end
end

end # module TrimAndExtTest
