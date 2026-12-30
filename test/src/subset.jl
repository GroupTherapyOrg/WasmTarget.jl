# The strict subset's entry (src/julia/subset.jl): the closed world is inferred from the specialization
# Julia compiles for the call, its compileable signature, as juliac's entrypoint takes it, never the
# call's own argument types where Julia widens them.
using Test
using WasmTarget

module SubsetCases
f(@nospecialize(x)) = x
k(xs...) = length(xs)
g(x::Int) = x + 1
# Base.depwarn, which juliac --trim stubs out before it verifies (juliac-trim-base.jl) and WT does not
dw(x::Int) = (Base.depwarn("old", :dw); x)
end

# the specialization types of the CodeInstances a closed world holds
_spec_types(w) = [Core.Compiler.get_ci_mi(c).specTypes for c in w.codeinfos if c isa Core.CodeInstance]

@testset "check_subset: the entry is Julia's compileable specialization" begin
    local S = SubsetCases
    # a @nospecialize argument: Julia compiles f for Any, not for Int
    local wf = _spec_types(WasmTarget.check_subset(S.f, (Int,), "subset", Base.get_world_counter()))
    @test Tuple{typeof(S.f), Any} in wf
    @test !(Tuple{typeof(S.f), Int} in wf)
    # five varargs: Julia compiles k for one Int and a Vararg of any count, not for exactly five
    local wk = _spec_types(WasmTarget.check_subset(S.k, (Int, Int, Int, Int, Int), "subset", Base.get_world_counter()))
    @test Tuple{typeof(S.k), Int, Vararg{Int}} in wk
    @test !(Tuple{typeof(S.k), Vararg{Int, 5}} in wk)
    # a signature Julia compiles as written stays as written
    @test Tuple{typeof(S.g), Int} in _spec_types(WasmTarget.check_subset(S.g, (Int,), "subset", Base.get_world_counter()))
    # no method: Julia's `which` text, located
    local r = try
        WasmTarget.check_subset(S.g, (String,), "subset", Base.get_world_counter()); nothing
    catch e
        e isa WasmTarget.RejectionError ? e.rejection : rethrow()
    end
    @test r isa WasmTarget.OutsideSubset
end

@testset "check_subset: Julia's verifier over unmodified Base, smaller than juliac's subset" begin
    # juliac verifies after patching Base (depwarn a no-op); WT verifies Base as it is, so the call
    # juliac accepts is outside WT's subset, located
    local r = try
        WasmTarget.check_subset(SubsetCases.dw, (Int,), "subset", Base.get_world_counter(); trim_patches = false); nothing
    catch e
        e isa WasmTarget.RejectionError ? e.rejection : rethrow()
    end
    @test r isa WasmTarget.OutsideSubset
end

module SubsetErrors
# the function called is a binding whose name only run time knows, which type flow cannot bound either
@noinline name(x::Int) = x > 0 ? :sin : :cos
dyn(x::Int) = getglobal(Base, name(x))(x)
end

# a recursion back to the entry with a call inference cannot resolve: the verifier's parents form a
# cycle (ping's parent pong, pong's ping), which verify_create_stackframes alone never leaves
module SubsetCycle
@noinline name(x::Int) = x > 0 ? :sin : :cos
@noinline ping(n::Int) = n <= 0 ? getglobal(Base, name(n))(n) : pong(n - 1)
@noinline pong(n::Int) = n <= 0 ? 0 : ping(n - 1)
end

@testset "check_subset: OutsideSubset keeps the verifier's records" begin
    local W = WasmTarget
    local rejection(f, at; trim_patches::Bool = true) = try
        W.check_subset(f, at, "subset", Base.get_world_counter(); trim_patches = trim_patches); nothing
    catch e
        e isa W.RejectionError ? e : rethrow()
    end
    # a call inference cannot resolve: Julia's CallMissing, its statement and its stack frames
    local e = rejection(SubsetErrors.dyn, (Int,))
    local o = e.rejection
    @test o isa W.OutsideSubset && length(o.errors) == 1
    local t = only(o.errors)
    @test t.kind == W.unresolved_call
    @test t.codeinst isa Core.CodeInstance && t.stmtidx > 0
    @test t.cause isa WasmTarget.TrimCallMissing && t.cause.record.stmtidx == t.stmtidx
    @test !isempty(t.frames) && t.frames[1].func === :dyn
    # shown in Julia's own words, numbered as juliac numbers them
    @test occursin("Verifier error #1: unresolved call from statement", sprint(showerror, e))
    # a call in the latest world is a call of a closed program, and an entry with no method has its kind
    @test only(rejection(SubsetCases.dw, (Int,); trim_patches = false).rejection.errors).kind == W.unresolved_call
    local nm = only(rejection(SubsetCases.g, (String,)).rejection.errors)
    @test nm.kind == W.no_unique_method && nm.codeinst === nothing && isempty(nm.frames)
    # its text is Julia's `which` text alone, no verifier number
    @test !occursin("Verifier error", sprint(showerror, rejection(SubsetCases.g, (String,))))
    # every description has one kind, and every kind but the entry's two has one description
    local described = collect(values(W.TRIM_ERROR_KINDS))
    @test allunique(described)
    @test Set(described) == Set(k for k in instances(W.TrimErrorKind) if !(k in (W.no_unique_method, W.no_compileable_specialization)))
    # a trim error inside a recursion back to the entry: a located rejection, its frames the chain from
    # the error up to its first repeat (ping, its parent pong, then ping again, cut)
    local ce = rejection(SubsetCycle.ping, (Int,))
    # located at the entry, with what type flow could not follow
    @test startswith(ce.at, "subset (") && occursin("the result of getglobal in ping", ce.at) && ce.rejection isa W.OutsideSubset
    local ct = only(ce.rejection.errors)
    @test ct.kind == W.unresolved_call && Core.Compiler.get_ci_mi(ct.codeinst).def.name === :ping
    @test [f.func for f in ct.frames if !f.inlined] == [:ping, :pong]
    # an accepted world keeps the verifier's parents, from which any statement is located
    @test WasmTarget.check_subset(SubsetCases.g, (Int,), "subset", Base.get_world_counter()).parents isa IdDict
end

module WorldCases
# a @ccallable the entry reaches: the verifier resolves its svec's signature at the world it judges
# (jl_get_specialization1) and finds the CodeInstance inferred for it there
Base.@ccallable worldcc(x::Int32)::Int32 = (@noinline; x + Int32(1))
callcc(x::Int32) = worldcc(x) * Int32(2)
end

@testset "check_subset: the verifier judges the world the closed world was inferred at, ClosedWorld.world" begin
    local W = WasmTarget
    local w0 = Base.get_world_counter()
    # a later world replaces the ccallable's method, so its signature resolves to a method inference at w0 never saw
    Core.eval(WorldCases, :(Base.@ccallable worldcc(x::Int32)::Int32 = (@noinline; x + Int32(3))))
    local w1 = Base.get_world_counter()
    @test w1 > w0
    local cw = W.check_subset(WorldCases.callcc, (Int32,), "subset", w0)
    @test cw.world == w0
    @test any(x -> x isa Core.SimpleVector && x[2] == Tuple{typeof(WorldCases.worldcc), Int32}, cw.codeinfos)
    # the verifier at check_subset's world accepts; the same closed world judged at the later world misses the
    # ccallable's specialization, the verdict a second read of the world counter would have given
    @test isempty(first(W._verify_trim(cw.codeinfos, w0, "subset")))
    local later = first(W._verify_trim(cw.codeinfos, w1, "subset"))
    @test length(later) == 1 && only(later).second isa Core.Compiler.TrimVerifier.CCallableMissing
end

# a record's value prints with repr only when it is Base's own (the corpus loader's _plain rule, spec v16 X5): a program's
# Number, whose show is the program's, prints from its structure and runs no method of the program's
struct _SubsetNum <: Number
    x::Int64
end
Base.show(io::IO, ::_SubsetNum) = error("a program's show ran inside the compiler")
@testset "a verifier record's value: Base's own by repr, a program's Number from its structure" begin
    local W = WasmTarget
    @test W._trim_value_text(1.5) == "1.5" && W._trim_value_text(0x03) == "0x03" && W._trim_value_text("s") == "\"s\""
    local t = W._trim_value_text(_SubsetNum(3))
    @test endswith(t, "_SubsetNum(3)") && !occursin("ran inside", t)
    @test W._trim_value_text(big(3)) == "::BigInt"   # a mutable Number, no field of it printed
    @test W._trim_base_value(:a) && !W._trim_base_value(_SubsetNum(1)) && !W._trim_base_value(big(1))
end

# The entry's specialization (subset.jl's _entry_specialization) is juliac's on 1.13, the compile-hint
# specialization Base.Experimental.entrypoint takes (jl_get_compile_hint_specialization), and on 1.12
# compileable_specialization_for_call, the resolver Julia's trim inference and verifier use. Where both
# exist, 1.13, the two agree on every entry of the corpus, the evidence for the 1.12 arm (A51S4).
@static if VERSION >= v"1.13-"
@testset "check_subset: 1.12's entry resolver agrees with juliac's on every corpus entry" begin
    local groups = let m = Module(:SubsetCorpus), gs = Pair{String,Vector{Any}}[]
        Core.eval(m, :(_g(name, cases) = push!($gs, name => cases)))
        Core.eval(m, :(_xf(name, cases) = push!($gs, name => cases)))
        Base.include(m, joinpath(@__DIR__, "..", "smoke_corpus.jl"))
        gs
    end
    local world = Base.get_world_counter()
    local disagree = String[]
    for (g, cs) in groups, c in cs
        local sig = Base.signature_type(c[2], Tuple(map(typeof, c[3:end])))
        local hint = ccall(:jl_get_compile_hint_specialization, Any, (Any, Csize_t, Cint), sig, world, 1)
        local call = Core.Compiler.compileable_specialization_for_call(Core.Compiler.NativeInterpreter(world), sig)
        hint === call || push!(disagree, "$g/$(c[1])")
    end
    @test disagree == String[]
end
end

module ExportNameCases
# two @ccallable methods of one function, each exported by the function's name (@noinline, so the
# entry reaches each as a body of its own)
Base.@ccallable shared(x::Int32)::Int32 = (@noinline; x + Int32(1))
Base.@ccallable shared(x::Float64)::Float64 = (@noinline; x + 1.0)
both_shared(x::Int32, y::Float64) = (shared(x), shared(y))
# the same, the second given a C name of its own
Base.@ccallable named(x::Int32)::Int32 = (@noinline; x + Int32(1))
Base.@ccallable "named_float" named(x::Float64)::Float64 = (@noinline; x + 1.0)
both_named(x::Int32, y::Float64) = (named(x), named(y))
end

@testset "check_subset: two exports sharing a name are the program's error, naming both methods" begin
    local E = ExportNameCases
    local r = try
        WasmTarget.check_subset(E.both_shared, (Int32, Float64), "subset", Base.get_world_counter()); nothing
    catch e
        e isa WasmTarget.RejectionError ? e : rethrow()
    end
    # WasmTarget's judgment of the program, the user's to fix, never Julia's verifier's (OutsideSubset)
    @test r isa WasmTarget.RejectionError && r.rejection isa WasmTarget.ProgramError && r.at == "subset"
    local text = sprint(showerror, r)
    @test occursin("\"shared\"", text) && occursin("Int32", text) && occursin("Float64", text)
    # a C name given to @ccallable is the export name, so the two export apart
    local w = WasmTarget.check_subset(E.both_named, (Int32, Float64), "subset", Base.get_world_counter())
    local names = Set(n for x in w.codeinfos if x isa Core.CodeInstance
                      for n in (WasmTarget.program_export_name(x.def, w.entries),) if n !== nothing)
    @test names == Set(["named", "named_float", "both_named"])
end

isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))

module UndefReadCases
# Ref{Integer}: its one field, past RefValue's count of fields required initialized (none), is a
# reference whose type cannot hold `nothing`, so a read of it is null-tested and may raise UndefRefError
@noinline read_ref(r::Base.RefValue{Integer}) = r[]
held(x::Int) = read_ref(Ref{Integer}(x)) isa Int
# the entry's own argument read: its body from Julia's cache carries no slottypes, so the argument's
# type is its specialization's, as Julia's codegen types it
as_int(r::Base.RefValue{Any}) = (r[]::Int64) + 1
end

@testset "check_subset: a read of a field an allocation may leave undefined finds the runtime's UndefRefError raise, a root of every closed world" begin
    @test Core.Compiler.datatype_min_ninitialized(Base.RefValue{Integer}) == 0
    local cw = WasmTarget.check_subset(UndefReadCases.held, (Int,), "subset", Base.get_world_counter())
    local nw = WasmTarget.build_nir(cw, "subset")
    @test any(nb -> nb.ci.def.def.name === :throw_undef_ref_error, nw)
    # and so does a read of the entry's argument
    @test any(nb -> nb.ci.def.def.name === :throw_undef_ref_error, WasmTarget.build_nir(WasmTarget.check_subset(UndefReadCases.as_int, (Base.RefValue{Any},), "subset", Base.get_world_counter()), "subset"))
    # the read compiles, its null test calling the raise, and answers as native Julia
    local bytes = WasmTarget.compile(UndefReadCases.held, (Int,); optimize = false)
    for r in Main.WTChild.run_cases([Main.WTChild.RunCase("held$(a)", bytes, a, UndefReadCases.held(a...)) for a in [(3,), (-1,)]])
        @test r.ok || (@info r.label r.why; false)
    end
end

module MustThrowCases
_as_num(::Type{T}, x) where {T<:Real} = x::T
function catch_never(n::Int64)
    local xs = Any[n, 1.5 * n]
    return try
        _as_num(Union{}, xs[1]) === xs[1] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
end
_only_str(s::String) = ncodeunits(s)
function catch_nomethod(n::Int64)
    return try
        _only_str(n)
    catch e
        e isa MethodError ? Int64(7) : Int64(9)
    end
end
end

@testset "check_subset: must-throw unresolved calls resolve to their covering method or Core.throw_methoderror" begin
    local M = MustThrowCases
    local cw = WasmTarget.check_subset(M.catch_never, (Int64,), "subset", Base.get_world_counter())
    @test any(x -> x isa Core.CodeInstance && x.def.def.name === :_as_num, cw.codeinfos)
    local b_never = WasmTarget.compile(M.catch_never, (Int64,); optimize = false)
    local b_nomethod = WasmTarget.compile(M.catch_nomethod, (Int64,); optimize = false)
    for r in Main.WTChild.run_cases([
        Main.WTChild.RunCase("catch_never", b_never, (Int64(1),), M.catch_never(Int64(1))),
        Main.WTChild.RunCase("catch_nomethod", b_nomethod, (Int64(1),), M.catch_nomethod(Int64(1))),
    ])
        @test r.ok || (@info r.label r.why; false)
    end
end
