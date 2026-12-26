# K4.2 (C4: no Any outside named heterogeneous seams) and K1.6 (C1: one reader of where a statement was written).
module K42K16Test
using Test, WasmTarget

module SeamPlant
struct Clean
    x::Int
    y::String
end
struct RawAny
    val::Any
end
struct VecAny
    vals::Union{Nothing,Vector{Any}}
end
struct ParamSeam{T}
    head::T
    raw::Any
end
struct Outside
    x::Any
end
struct _BadBareVec
    x::Vector
end
struct _BadBareDict
    x::Dict
end
struct _BadBareRef
    x::Ref
end
end

module BareFieldParityPlant
using WasmTarget: @parity
end

module LocClean
only_reader(ci::Core.CodeInstance, k::Int, p::Core.Compiler.TrimVerifier.ParentMap) =
    Core.Compiler.TrimVerifier.verify_create_stackframes(ci, k, p)
helper(x::Int) = x + 1
module ModWithDebuginfo
const debuginfo = 42
end
reads_module_binding() = ModWithDebuginfo.debuginfo
end

module LocSecondCaller
only_reader(ci::Core.CodeInstance, k::Int, p::Core.Compiler.TrimVerifier.ParentMap) =
    Core.Compiler.TrimVerifier.verify_create_stackframes(ci, k, p)
second_reader(ci::Core.CodeInstance, k::Int, p::Core.Compiler.TrimVerifier.ParentMap) =
    Core.Compiler.TrimVerifier.verify_create_stackframes(ci, k, p)
end

module LocBuildLineInfo
only_reader(ci::Core.CodeInstance, k::Int, p::Core.Compiler.TrimVerifier.ParentMap) =
    Core.Compiler.TrimVerifier.verify_create_stackframes(ci, k, p)
bad_irshow(di, def, k::Int) = Base.IRShow.buildLineInfoNode(di, def, k)
end

module LocKwCall
only_reader(ci::Core.CodeInstance, k::Int, p::Core.Compiler.TrimVerifier.ParentMap) =
    Core.Compiler.TrimVerifier.verify_create_stackframes(ci, k, p)
bad_kw(di, def) = Base.IRShow.DILineInfoPrinter(di, def; showtypes=true)
end

module LocIndirect
only_reader(ci::Core.CodeInstance, k::Int, p::Core.Compiler.TrimVerifier.ParentMap) =
    Core.Compiler.TrimVerifier.verify_create_stackframes(ci, k, p)
bad_indirect(f, x) = Base.invokelatest(Base.IRShow.append_scopes!, f, x)
end

module LocFieldProp
only_reader(ci::Core.CodeInstance, k::Int, p::Core.Compiler.TrimVerifier.ParentMap) =
    Core.Compiler.TrimVerifier.verify_create_stackframes(ci, k, p)
bad_prop(x) = x.debuginfo
end

module LocFieldGet
only_reader(ci::Core.CodeInstance, k::Int, p::Core.Compiler.TrimVerifier.ParentMap) =
    Core.Compiler.TrimVerifier.verify_create_stackframes(ci, k, p)
bad_getfield(x) = getfield(x, :debuginfo)
end

module LocCodelocsLinetable
only_reader(ci::Core.CodeInstance, k::Int, p::Core.Compiler.TrimVerifier.ParentMap) =
    Core.Compiler.TrimVerifier.verify_create_stackframes(ci, k, p)
bad_codelocs(x) = x.codelocs
bad_linetable(x) = x.linetable
end

module LocStale
not_a_reader(x::Int) = x
end

module LocEscapeGen
only_reader(ci::Core.CodeInstance, k::Int, p::Core.Compiler.TrimVerifier.ParentMap) =
    Core.Compiler.TrimVerifier.verify_create_stackframes(ci, k, p)
@generated bad_gen(x) = :(x)
end

module LocEscapeEval
only_reader(ci::Core.CodeInstance, k::Int, p::Core.Compiler.TrimVerifier.ParentMap) =
    Core.Compiler.TrimVerifier.verify_create_stackframes(ci, k, p)
bad_eval(ex) = Core.eval(LocEscapeEval, ex)
end

module LocEscapeDynGetfield
only_reader(ci::Core.CodeInstance, k::Int, p::Core.Compiler.TrimVerifier.ParentMap) =
    Core.Compiler.TrimVerifier.verify_create_stackframes(ci, k, p)
bad_dyn(n::Symbol) = getfield(Core, n)
end

module FrameCases
@inline inner_add(x::Int64)::Int64 = x + 1
outer_call(x::Int64)::Int64 = inner_add(x) * 2
end

@testset "K4.2: heterogeneous seams — no Any in src/julia structs outside HETEROGENEOUS_SEAMS" begin
    local W = WasmTarget
    @test W.construction_check(Val(:heterogeneous_seams)) == 0

    # tightened fields no longer hold Any
    @test fieldtype(W.NirBinding, :type) === Type
    @test !W._mentions_any(fieldtype(W.NirBinding, :type))
    @test W.CompileStatics isa UnionAll
    local cs_tvars = W._struct_tvars(W.CompileStatics)
    local cs_dt = Base.unwrap_unionall(W.CompileStatics)
    @test !W._mentions_any(fieldtype(cs_dt, :binding_table), cs_tvars)
    @test !W._mentions_any(fieldtype(cs_dt, :binding_object_table), cs_tvars)
    @test !W._mentions_any(fieldtype(cs_dt, :cfunction_table), cs_tvars)
    @test !W._mentions_any(fieldtype(cs_dt, :cfunction_slots), cs_tvars)
    @test W._mentions_any(fieldtype(cs_dt, :live_memories), cs_tvars)
    @test W._mentions_any(fieldtype(cs_dt, :whole_memories), cs_tvars)
    @test fieldtype(W.Dart2Wasm._ConstantAccessor, :statics) === W.CompileStatics{W.WasmBuilder.FunctionBuilder,W.WasmBuilder.TableBuilder,Union{W.HeldStrings,W.NirConst,W.StringObject}}

    # exact set of registered seams in WasmTarget
    local seam_keys = [(r[1], r[2]) for r in W.HETEROGENEOUS_SEAMS]
    @test seam_keys == [
        (W.ClosedWorld, :codeinfos),
        (W.TypeFlow, :scanned), (W.TypeFlow, :named), (W.OpenTuple, :values), (W.jl_weak_t, :target), (W.jl_finalizer_t, :finalizer),
        (W.jl_task_state_t, :events),
        (W.NirBinding, :value),
        (W.KindFieldTable, :values),
        (W.Late, :value),
        (W.LinkedHashMap, :_slots),
        (W.jl_excstack_slot_t, :value),
        (W.CompileStatics, :live_memories),
        (W.CompileStatics, :whole_memories),
        (W.WasmArrayLiteral, :owner),
    ]
    local structs = W.src_julia_structs(W)
    @test all(r -> any(s -> s === r[1], structs), W.HETEROGENEOUS_SEAMS)
    @test isempty(W.heterogeneous_seam_faults(structs, W.HETEROGENEOUS_SEAMS))

    # positive planted set
    local pin = "julia/src/julia.h:626 jl_datatype_t"
    local planted = Type[SeamPlant.Clean, SeamPlant.RawAny, SeamPlant.VecAny, SeamPlant.ParamSeam]
    local exact_seams = (
        (SeamPlant.RawAny, :val, "holds arbitrary Julia value", pin),
        (SeamPlant.VecAny, :vals, "holds heterogeneous vector of Julia values", pin),
        (SeamPlant.ParamSeam, :raw, "parametric struct with heterogeneous cell", pin),
    )
    @test isempty(W.heterogeneous_seam_faults(planted, exact_seams))

    # negative: unregistered Any field
    local f_unreg = W.heterogeneous_seam_faults(Type[SeamPlant.Clean, SeamPlant.RawAny], ())
    @test length(f_unreg) == 1 && occursin("RawAny.val holds Any", f_unreg[1])

    # negative: unregistered Union{Nothing,Vector{Any}} field
    local f_vec = W.heterogeneous_seam_faults(Type[SeamPlant.VecAny], ())
    @test length(f_vec) == 1 && occursin("VecAny.vals holds Any", f_vec[1])

    # negative: unregistered parametric struct Any field
    local f_param = W.heterogeneous_seam_faults(Type[SeamPlant.ParamSeam], ())
    @test length(f_param) == 1 && occursin("ParamSeam.raw holds Any", f_param[1])

    # negative: stale row whose field holds no Any
    local f_tight = W.heterogeneous_seam_faults(Type[SeamPlant.Clean], ((SeamPlant.Clean, :x, "stale", pin),))
    @test length(f_tight) == 1 && occursin("holds no Any", f_tight[1])

    # negative: stale row whose field no longer exists
    local f_missing = W.heterogeneous_seam_faults(Type[SeamPlant.Clean], ((SeamPlant.Clean, :gone, "stale", pin),))
    @test length(f_missing) == 1 && occursin("does not have", f_missing[1])

    # negative: stale row whose struct is not in structs
    local f_outside = W.heterogeneous_seam_faults(Type[SeamPlant.Clean], ((SeamPlant.Outside, :x, "outside", pin),))
    @test length(f_outside) == 1 && occursin("names no struct of src/julia", f_outside[1])

    # negative: duplicate rows for one field
    local f_dup = W.heterogeneous_seam_faults(Type[SeamPlant.RawAny], (
        (SeamPlant.RawAny, :val, "first", pin),
        (SeamPlant.RawAny, :val, "second", pin),
    ))
    @test any(s -> occursin("has 2 rows", s), f_dup)

    # negative: empty reason
    local f_noreason = W.heterogeneous_seam_faults(Type[SeamPlant.RawAny], ((SeamPlant.RawAny, :val, "   ", pin),))
    @test any(s -> occursin("gives no reason", s), f_noreason)

    # negative: unpinned / invalid precedent pin
    local f_nopin = W.heterogeneous_seam_faults(Type[SeamPlant.RawAny], ((SeamPlant.RawAny, :val, "reason", "unpinned"),))
    @test any(s -> occursin("names no precedent", s), f_nopin)

    # HIGH-1: bare UnionAll containers (Vector, Dict, Ref) are refused by _mentions_any, heterogeneous_seam_faults, AND check_typed_fields
    @test W._mentions_any(Vector)
    @test W._mentions_any(Dict)
    @test W._mentions_any(Ref)
    @test !W._mentions_any(Vector{<:Integer})
    local f_bare_vec = W.heterogeneous_seam_faults(Type[SeamPlant._BadBareVec], ())
    @test length(f_bare_vec) == 1 && occursin("_BadBareVec.x holds Any", f_bare_vec[1])
    local f_bare_dict = W.heterogeneous_seam_faults(Type[SeamPlant._BadBareDict], ())
    @test length(f_bare_dict) == 1 && occursin("_BadBareDict.x holds Any", f_bare_dict[1])
    local f_bare_ref = W.heterogeneous_seam_faults(Type[SeamPlant._BadBareRef], ())
    @test length(f_bare_ref) == 1 && occursin("_BadBareRef.x holds Any", f_bare_ref[1])
    local n0 = length(W.REGISTRY)
    try
        mktempdir() do dir
            local bf = joinpath(dir, "bare_fields.jl")
            write(bf, """
                @parity "dart2wasm/lib/translator.dart:1 BadBareVec" struct BadBareVec
                    x::Vector
                    BadBareVec(x::Vector) = new(x)
                end
                @parity "dart2wasm/lib/translator.dart:1 BadBareDict" struct BadBareDict
                    x::Dict
                    BadBareDict(x::Dict) = new(x)
                end
                """)
            Base.include(BareFieldParityPlant, bf)
            local tf_err = try; W.check_typed_fields(BareFieldParityPlant, nothing); nothing; catch e; e isa W.ConstructionViolation ? e.what : rethrow(); end
            @test tf_err !== nothing && occursin("BadBareVec.x holds Any", tf_err) && occursin("BadBareDict.x holds Any", tf_err)
        end
    finally
        resize!(W.REGISTRY, n0)
    end
end

@testset "K1.6: one reader of where a statement was written" begin
    local W = WasmTarget
    @test W.construction_check(Val(:one_location_reader)) == 0
    @test isempty(W.one_location_reader_faults(W, W.LOCATION_READERS))

    # LOCATION_READERS names nir_statement_frames as the sole reader
    local active = [r for r in W.LOCATION_READERS if !isempty(r[2])]
    # (inflate_owned_ir! hands a body's debuginfo back to Julia's inliner and reads no location from it)
    @test active == [Core.Compiler.TrimVerifier.verify_create_stackframes => (W.nir_statement_frames,), :debuginfo => (W.inflate_owned_ir!,)]

    # nir_statement_frames and nir_statement_frame read real compiled bodies (including inlined frames)
    local w = Base.get_world_counter()
    local cw = W.check_subset(FrameCases.outer_call, (Int64,), "k42_k16", w)
    local nw = W.build_nir(cw, "k42_k16")
    local entry_body = W.nir_body_of(nw, nw.entry)
    local frames = W.nir_statement_frames(entry_body.ci, 1, Core.Compiler.TrimVerifier.ParentMap())
    @test !isempty(frames)
    local m, ln = W.nir_statement_frame(entry_body, 1)
    @test m isa Method && ln > 0
    # outer_call inlines inner_add: at least one statement's innermost frame is inner_add or outer_call
    local seen_methods = Set{Symbol}(first(W.nir_statement_frame(entry_body, k)).name for k in eachindex(entry_body.stmts))
    @test :outer_call in seen_methods || :inner_add in seen_methods

    local mk_table(reader) = (
        Core.Compiler.TrimVerifier.verify_create_stackframes => (reader,),
        Base.IRShow.buildLineInfoNode => (),
        Base.IRShow.append_scopes! => (),
        Base.IRShow.DILineInfoPrinter => (),
        :debuginfo => (),
        :codelocs => (),
        :linetable => (),
    )

    # positive: one reader, plus a module property named :debuginfo does not false-positive
    @test isempty(W.one_location_reader_faults(LocClean, mk_table(LocClean.only_reader)))

    # negative: second caller of verify_create_stackframes
    local f2 = W.one_location_reader_faults(LocSecondCaller, mk_table(LocSecondCaller.only_reader))
    @test length(f2) == 1 && occursin("second_reader", f2[1]) && occursin("verify_create_stackframes", f2[1])

    # negative: direct call to Base.IRShow.buildLineInfoNode
    local f_bi = W.one_location_reader_faults(LocBuildLineInfo, mk_table(LocBuildLineInfo.only_reader))
    @test length(f_bi) == 1 && occursin("bad_irshow", f_bi[1]) && occursin("buildLineInfoNode", f_bi[1])

    # negative: keyword call (Core.kwcall) to Base.IRShow.DILineInfoPrinter
    local f_kw = W.one_location_reader_faults(LocKwCall, mk_table(LocKwCall.only_reader))
    @test length(f_kw) == 1 && occursin("bad_kw", f_kw[1]) && occursin("DILineInfoPrinter", f_kw[1])

    # negative: indirect reference (invokelatest) to Base.IRShow.append_scopes!
    local f_ind = W.one_location_reader_faults(LocIndirect, mk_table(LocIndirect.only_reader))
    @test length(f_ind) == 1 && occursin("bad_indirect", f_ind[1]) && occursin("append_scopes!", f_ind[1])

    # negative: getproperty .debuginfo on non-Module
    local f_prop = W.one_location_reader_faults(LocFieldProp, mk_table(LocFieldProp.only_reader))
    @test length(f_prop) == 1 && occursin("bad_prop", f_prop[1]) && occursin("the field debuginfo", f_prop[1])

    # negative: getfield(x, :debuginfo) on non-Module
    local f_gf = W.one_location_reader_faults(LocFieldGet, mk_table(LocFieldGet.only_reader))
    @test length(f_gf) == 1 && occursin("bad_getfield", f_gf[1]) && occursin("the field debuginfo", f_gf[1])

    # negative: .codelocs and .linetable on non-Module
    local f_cl = W.one_location_reader_faults(LocCodelocsLinetable, mk_table(LocCodelocsLinetable.only_reader))
    @test length(f_cl) == 2 && any(s -> occursin("the field codelocs", s), f_cl) && any(s -> occursin("the field linetable", s), f_cl)

    # negative: stale row naming a function that does not read the key
    local f_stale = W.one_location_reader_faults(LocStale, mk_table(LocStale.not_a_reader))
    @test length(f_stale) == 1 && occursin("not_a_reader", f_stale[1]) && occursin("does not read it", f_stale[1])

    # HIGH-4: @generated, eval, and dynamic getfield(Module, var) escapes are refused
    local f_gen = W.one_location_reader_faults(LocEscapeGen, mk_table(LocEscapeGen.only_reader))
    @test any(s -> occursin("@generated", s) && occursin("bad_gen", s), f_gen)
    local f_eval = W.one_location_reader_faults(LocEscapeEval, mk_table(LocEscapeEval.only_reader))
    @test any(s -> occursin("bad_eval", s) && occursin("escapes lowered inspection", s), f_eval)
    local f_dyn = W.one_location_reader_faults(LocEscapeDynGetfield, mk_table(LocEscapeDynGetfield.only_reader))
    @test any(s -> occursin("bad_dyn", s) && occursin("escapes lowered inspection", s), f_dyn)
end

end # module
