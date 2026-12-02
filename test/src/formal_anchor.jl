# A model anchor in src names a dev/formal model and the claims it relies on; the load reads each (src/julia/parity.jl
# check_formal_anchors, inside L213's check): the model's file exists and every claim is a top-level definition of it or
# of a module it extends, read with its comments blanked (_tla_definitions), and at least one is a claim TLC checks of the
# model, an INVARIANT or PROPERTY a cfg of it lists (_tla_checked_claims). Planted in a scratch repository: a dev/formal
# holding M.tla, which extends Base0.tla and comments out Gone and Hidden, and Other.tla, with MC instances and cfgs
# paired as dev/formal/run_tlc.sh pairs them; src files whose anchors resolve pass, and a missing model, a missing
# claim, a claim moved into a comment or into a model M does not extend, prose in place of the claims, and an anchor
# naming no claim a cfg of its model checks are each refused, located at the src file and line.
module FormalAnchorTest
using Test, WasmTarget

@testset "a model anchor resolves in its model, or the load is refused, located" begin
    local root = mktempdir()
    local formal = joinpath(root, "dev", "formal")
    mkpath(formal); mkpath(joinpath(root, "src", "julia"))
    write(joinpath(formal, "M.tla"), """
        ---------------------------- MODULE M ----------------------------
        EXTENDS Naturals, Base0
        (* Hidden == TRUE, a definition inside a block comment (* nested *)
        Hidden2 == TRUE *)
        \\* Gone == TRUE
        Inv == TRUE
        Args(x, y) == x = y
        Fn[x \\in {1}] == x
        Str == "Quoted == TRUE"
          Indented == TRUE
        Step == TRUE
        Shared == TRUE
        Commented == TRUE
        ====================================================================
        """)
    write(joinpath(formal, "Base0.tla"), "---- MODULE Base0 ----\nInherited == TRUE\n====\n")
    write(joinpath(formal, "Other.tla"), "---- MODULE Other ----\nElsewhere == TRUE\nShared == TRUE\n====\n")
    # the instances, paired as run_tlc.sh pairs them: MCM.cfg checks MCM.tla, which extends M (and so Base0); MCMFlipBroken
    # has no MCMFlip.tla, so it checks MCM.tla, the longest MC module prefixing MCMFlip; MCMOtherFlipBroken checks
    # MCMOther.tla (longer than MCM), which extends Other, not M; MCNone.cfg has no module and checks nothing
    write(joinpath(formal, "MCM.tla"), "---- MODULE MCM ----\nEXTENDS M\n====\n")
    write(joinpath(formal, "MCMOther.tla"), "---- MODULE MCMOther ----\nEXTENDS Other, TLC\n====\n")
    write(joinpath(formal, "MCM.cfg"), "SPECIFICATION Spec\nCONSTANTS\n    Step = 1\nINVARIANTS\n    Inv\n    \\* Commented\n  Args \\* Gone\nPROPERTY Inherited\nCHECK_DEADLOCK TRUE\n")
    write(joinpath(formal, "MCMFlipBroken.cfg"), "\\* expect: Fn\nSPECIFICATION Spec\nINVARIANT Fn\n")
    write(joinpath(formal, "MCMOtherFlipBroken.cfg"), "\\* expect: Shared\nSPECIFICATION Spec\nINVARIANTS\n    Elsewhere\n    Shared\n")
    write(joinpath(formal, "MCNone.cfg"), "SPECIFICATION Spec\nINVARIANT Str\n")
    local file = joinpath(root, "src", "julia", "x.jl")
    local check(text) = (write(file, text); try
        WasmTarget.check_formal_anchors(joinpath(root, "src"))
    catch e
        e isa WasmTarget.ConstructionViolation ? e.what : rethrow()
    end)

    # the module's own definitions, each form, and an extended module's; never one in a comment, a string or indented
    @test WasmTarget._tla_definitions(formal, "M") ⊇ Set(["Inv", "Args", "Fn", "Str", "Inherited"])
    @test isempty(intersect(WasmTarget._tla_definitions(formal, "M"), Set(["Hidden", "Hidden2", "Gone", "Quoted", "Indented", "Elsewhere"])))

    # a cfg's claims, its comments dropped; each model's checked claims, by run_tlc.sh's pairing and the instance's EXTENDS
    @test WasmTarget.tlc_cfg_names(read(joinpath(formal, "MCM.cfg"), String)) == Set(["Inv", "Args", "Inherited"])
    @test WasmTarget.tlc_cfg_names(read(joinpath(formal, "MCM.cfg"), String), ("SPECIFICATION",)) == Set(["Spec"])
    local checked = WasmTarget._tla_checked_claims(formal)
    @test checked["M"] == Set(["Inv", "Args", "Inherited", "Fn"]) && checked["Base0"] == checked["M"]
    @test checked["Other"] == Set(["Elsewhere", "Shared"]) && !haskey(checked, "MCNone")

    # anchors that resolve: one claim, several after a colon, one an extended module defines, prose after them
    @test check("# formal(dev/formal/M.tla) Inv\n\"\"\"\nformal(dev/formal/M.tla): Inv, Args, Fn, Inherited: the prose\n\"\"\"\n") == 0
    @test check("# (formal(dev/formal/M.tla) Inv). Julia's differs; formal(dev/formal/Other.tla) Elsewhere\n") == 0
    # an action named with a checked claim; a claim only a Broken cfg lists (paired by the longest prefix), with and
    # without the action; an extended module's claim; a claim of Other's instance named under Other
    @test check("# formal(dev/formal/M.tla) Step, Inv\n# formal(dev/formal/M.tla) Fn\n# formal(dev/formal/M.tla) Step, Fn\n") == 0
    @test check("# formal(dev/formal/Base0.tla) Inherited\n# formal(dev/formal/Other.tla) Shared\n") == 0

    # an anchor naming only an action (defined, listed in no cfg), only a claim a cfg lists in a comment, only a claim
    # of a cfg whose instance (MCMOther, the longest prefix) does not extend M, or only one a cfg with no module lists
    local w = nothing
    for only in ("Step", "Commented", "Step, Commented", "Shared", "Str")
        w = check("# one\n# formal(dev/formal/M.tla) $only: prose\n")
        @test w isa String && occursin("src/julia/x.jl:2 dev/formal/M.tla $only: names no claim a cfg of M checks", w) &&
              !occursin("defines no", w)
    end
    # a model no cfg checks
    write(joinpath(formal, "Lone.tla"), "---- MODULE Lone ----\nAlone == TRUE\n====\n")
    w = check("# formal(dev/formal/Lone.tla) Alone\n")
    @test w isa String && occursin("src/julia/x.jl:1 dev/formal/Lone.tla Alone: names no claim a cfg of Lone checks", w) && occursin("(no cfg checks Lone)", w)

    # a model dev/formal does not hold
    w = check("# one\n# formal(dev/formal/Missing.tla) Inv\n")
    @test w isa String && occursin("src/julia/x.jl:2 dev/formal/Missing.tla: dev/formal holds no Missing.tla", w)
    # a claim the model does not define
    w = check("# formal(dev/formal/M.tla) Inv, Nope\n")
    @test w isa String && occursin("src/julia/x.jl:1 dev/formal/M.tla Nope: M.tla defines no Nope", w) && !occursin(" Inv:", w)
    # a claim moved: commented out (a line comment, a nested block comment), in a string, indented, or only in a model
    # M does not extend
    for gone in ("Gone", "Hidden", "Hidden2", "Quoted", "Indented", "Elsewhere")
        w = check("\n\n# formal(dev/formal/M.tla) $gone\n")
        @test w isa String && occursin("src/julia/x.jl:3 dev/formal/M.tla $gone: M.tla defines no $gone", w)
    end
    # prose in place of the claims, or a model path that is no file of dev/formal: no anchor
    for bad in ("formal(dev/formal/M.tla): the claims in prose", "formal(dev/formal/M.tla) Julia's prose",
                "formal(dev/formal/M.tla)", "formal(M.tla) Inv")
        w = check("# $bad\n")
        @test w isa String && occursin("src/julia/x.jl:1 ", w) && occursin("no model anchor", w)
    end
    # every fault is listed, each at its own line
    w = check("# formal(dev/formal/Missing.tla) Inv\n# formal(dev/formal/M.tla) Gone\n")
    @test w isa String && occursin("x.jl:1 ", w) && occursin("x.jl:2 ", w)
    rm(root; recursive = true)

    # WasmTarget's own src: every anchor resolves in this repository's dev/formal
    @test WasmTarget.check_formal_anchors(WasmTarget.SRC) == 0
    @test WasmTarget.construction_check(Val(:check_formal_anchors)) == 0
end

end # module
