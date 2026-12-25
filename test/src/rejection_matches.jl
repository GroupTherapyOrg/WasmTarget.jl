# src/julia/reject.jl's Rejection, a closed sum matched @exhaustive (dev/CHARTER.md C5, MAP K5.5, A34S3): `_reason` is
# an @exhaustive match over it, and every other match over it is checked the same, where it is written and again when
# the package loads (check_closed), never `_reason` alone. Each refusal names the line of the match.

module RejectionMatchesTest

using Test
using WasmTarget

const W = WasmTarget

# a match over Rejection written outside src/julia/reject.jl: one arm per kind, read where it is written
module Total
import WasmTarget: @exhaustive, Rejection, Unported, Unquarantined, OutsideSubset, ProgramError, InvalidModule, Internal
kind(r::Rejection)::Symbol = @exhaustive r::Rejection begin
    Unported => :unported
    Unquarantined => :unquarantined
    OutsideSubset => :outside
    ProgramError => :program
    InvalidModule => :invalid
    Internal => :internal
end
end

# a planted match over Rejection, refused at expansion; its arms read as written, loaded as source into a fresh module
const KINDS_IMPORT = "import WasmTarget: @exhaustive, Rejection, Unported, Unquarantined, OutsideSubset, ProgramError, InvalidModule, Internal\n"
refusal(arms::String) = try
    Base.include_string(Module(), KINDS_IMPORT * "kind(r::Rejection) = @exhaustive r::Rejection begin\n" * arms * "\nend\n", "/plant/rejection_match.jl")
    nothing
catch e
    # include_string's LoadError wraps the expansion's own, which wraps the refusal
    while e isa LoadError
        e = e.error
    end
    e
end

@testset "Rejection: _reason and every other match over it are @exhaustive (K5.5, A34S3)" begin
    # the sum's own match is recorded, and so is a second one: the check reads every match over the sum
    @test any(m -> m[1] === W && m[2] === :Rejection, W.MATCHES)
    @test any(m -> m[1] === Total && m[2] === :Rejection, W.MATCHES)
    @test W.check_sum_matched(W, :Rejection) == 0
    @test W.check_closed(W) == 0
    @test Total.kind(W.Internal("site")) === :internal
    @test Total.kind(W.Unported("dart2wasm/lib/translator.dart:20 Translator.translateType")) === :unported
    @test W._reason(W.ProgramError("text")) == "the program's error: text"

    # a second match missing a kind is refused where it is written, naming the kind
    local missing = refusal("Unported => 1\nUnquarantined => 2\nOutsideSubset => 3\nProgramError => 4\nInvalidModule => 5")
    @test missing isa W.ConstructionViolation && occursin("Internal of Rejection has no arm", sprint(showerror, missing))
    # a wildcard arm is refused, matching kinds by omission
    local wild = refusal("Unported => 1\nUnquarantined => 2\nOutsideSubset => 3\nProgramError => 4\nInvalidModule => 5\n_ => 6")
    @test wild isa W.ConstructionViolation && occursin("wildcard", sprint(showerror, wild))
    # an arm naming no kind of the sum is refused
    local extra = refusal("Unported => 1\nUnquarantined => 2\nOutsideSubset => 3\nProgramError => 4\nInvalidModule => 5\nInternal => 6\nString => 7")
    @test extra isa W.ConstructionViolation && occursin("String is no kind of Rejection", sprint(showerror, extra))
    # a kind written twice is refused
    local twice = refusal("Unported => 1\nUnquarantined => 2\nOutsideSubset => 3\nProgramError => 4\nInvalidModule => 5\nInternal => 6\nInternal => 7")
    @test twice isa W.ConstructionViolation && occursin("two arms", sprint(showerror, twice))
end

# _trim_text and _trim_print_stmt format TrimError records without relying on Julia 1.12's
# Core.Compiler.TrimVerifier.mapssavaluetypes (removed in Julia 1.13.4) and without invoking a
# program's Base.show inside the compiler (spec v14 V7, spec v16 X5).
struct _TrimTestNum <: Number
    x::Int64
end
Base.show(io::IO, ::_TrimTestNum) = error("a program's show ran inside the compiler")
# the function called is a binding whose name only run time knows, a call type flow cannot resolve either
@noinline _trim_name(x::Int) = x > 0 ? :sin : :cos
_trim_dyn(x::Int) = getglobal(Base, _trim_name(x))(x)
_trim_dyn_num(x::Int) = getglobal(Base, _trim_name(x))(_TrimTestNum(7))

@testset "_trim_text: formats CallMissing, CCallableMissing, and EntryText without TrimVerifier.mapssavaluetypes" begin
    local rejection(f, at) = try
        W.check_subset(f, at, "reject", Base.get_world_counter()); nothing
    catch e
        e isa W.RejectionError ? e : rethrow()
    end

    # TrimCallMissing: statement with types and stacktrace
    local e = rejection(_trim_dyn, (Int,))
    @test e isa W.RejectionError && e.rejection isa W.OutsideSubset
    local err = only(e.rejection.errors)
    @test err.cause isa W.TrimCallMissing
    local txt = W._trim_text(err)
    @test startswith(txt, "unresolved call from statement ")
    @test occursin("::Any", txt)
    @test occursin("Stacktrace:", txt) && occursin("_trim_dyn", txt)
    # where Julia still defines mapssavaluetypes (1.12 / early 1.13), our statement printer matches it
    if isdefined(Core.Compiler.TrimVerifier, :mapssavaluetypes)
        local rec = err.cause.record
        local ci = rec.codeinfo
        local got = sprint(W._trim_print_stmt, ci, rec.sptypes, rec.stmtidx)
        local expected = sprint() do io
            local ctx = ci.slotnames === nothing ? io :
                IOContext(io, :SOURCE_SLOTNAMES => Base.sourceinfo_slotnames(ci))
            print(ctx, Core.Compiler.TrimVerifier.mapssavaluetypes(ci, rec.sptypes, Core.SSAValue(rec.stmtidx)))
        end
        # ours writes a program's own names bare, where Base qualifies each (src/julia/reject.jl _trim_print_stmt)
        @test got == replace(expected, string(@__MODULE__, '.') => "")
    end

    # TrimCallMissing with a program's custom Number: prints structurally, never invokes program show
    local en = rejection(_trim_dyn_num, (Int,))
    @test en isa W.RejectionError && en.rejection isa W.OutsideSubset
    local tn = W._trim_text(only(en.rejection.errors))
    @test startswith(tn, "unresolved call from statement ")
    @test occursin("_TrimTestNum(7)", tn) && !occursin("ran inside", tn)

    # TrimCCallableMissing
    local cc = Core.Compiler.TrimVerifier.CCallableMissing(Int32, Tuple{typeof(_trim_dyn), Int}, "unresolved ccallable")
    local cc_err = W.TrimError(W.unresolved_ccallable, nothing, 0, Base.StackTraces.StackFrame[], W.TrimCCallableMissing(cc))
    local cc_txt = W._trim_text(cc_err)
    @test startswith(cc_txt, "unresolved ccallable for ") && endswith(cc_txt, " => Int32")

    # TrimEntryText
    local et_err = W.TrimError(W.no_unique_method, nothing, 0, Base.StackTraces.StackFrame[], W.TrimEntryText("no unique method"))
    @test W._trim_text(et_err) == "no unique method"
end

end
