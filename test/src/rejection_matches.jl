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

end
