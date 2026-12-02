# Each model instance names the definitions it models, `\* implements: <file> <name>`, and the load resolves each
# with no allowlist: in the registry of checked definitions for `src/` files or directly on disk for live `dev/climb/*.py`
# driver files, and every base `*.tla` model carries at least one `*Broken.cfg` variant
# (src/julia/formal_implements.jl check_formal_implements, C8's K8.2). Planted in a scratch repository: instances whose
# lines resolve in src or dev/climb/*.py pass; an instance with no line, a malformed line, a file outside src/dev/climb,
# a missing dev/climb file or def, a file src holds no checked definition in, a name no checked definition of the file
# binds, and a base model with no *Broken.cfg variant are each refused, located at the model's file and line.
# WasmTarget's own models and registry pass with zero allowlist.
module FormalImplementsTest
using Test, WasmTarget

@testset "every model instance resolves in src or dev/climb and every base model has a Broken cfg" begin
    local root = mktempdir()
    local formal = joinpath(root, "dev", "formal")
    local climb = joinpath(root, "dev", "climb")
    mkpath(formal); mkpath(climb); mkpath(joinpath(root, "src", "julia"))
    local src = joinpath(root, "src")
    local defined = Dict("src/julia/x.jl" => Set([:walk!, :Table]), "src/y.jl" => Set([:build]))
    local mc(name, body; ext = "M") = write(joinpath(formal, "$name.tla"), "---- MODULE $name ----\n$(body)EXTENDS $ext\n====\n")
    local check() = try
        WasmTarget.check_formal_implements(src, defined)
    catch e
        e isa WasmTarget.ConstructionViolation ? e.what : rethrow()
    end

    # base model with a Broken cfg, plus an extended helper base covered transitively
    write(joinpath(formal, "BaseHelper.tla"), "---- MODULE BaseHelper ----\nHelper == TRUE\n====\n")
    write(joinpath(formal, "M.tla"), "---- MODULE M ----\nEXTENDS BaseHelper\nSafe == Helper\n====\n")
    write(joinpath(formal, "MCWalkBroken.cfg"), "\\* expect: Safe\nSPECIFICATION Spec\nINVARIANT Safe\n")
    write(joinpath(climb, "driver.py"), "def lock_step(slot):\n    return slot\n\n  def nested_helper():\n    pass\n")

    # every instance's lines resolve: one line, several, of two files; a `\*` comment that is no implements line is free
    mc("MCWalk", "\\* implements: src/julia/x.jl walk!\n")
    mc("MCWalkMulti", "\\* implements: src/julia/x.jl walk!\n\\* implements: src/julia/x.jl Table\n\\* implements: src/y.jl build\n\\* a plain comment\n")
    @test check() == 0
    @test WasmTarget._tla_implements(joinpath(formal, "MCWalkMulti.tla")) ==
          ([("src/julia/x.jl", "walk!", 2), ("src/julia/x.jl", "Table", 3), ("src/y.jl", "build", 4)], Tuple{String,Int}[])

    # live dev/climb/*.py driver model resolves directly on disk, no allowlist
    mc("MCDriver", "\\* implements: dev/climb/driver.py lock_step\n")
    @test check() == 0
    rm(joinpath(formal, "MCDriver.tla"))

    # dev/climb/*.py missing file or missing def is refused
    mc("MCDriverNoFile", "\\* implements: dev/climb/missing.py lock_step\n")
    @test occursin("dev/formal/MCDriverNoFile.tla:2 dev/climb/missing.py lock_step: dev/climb/missing.py does not exist", check())
    rm(joinpath(formal, "MCDriverNoFile.tla"))
    mc("MCDriverNoDef", "\\* implements: dev/climb/driver.py not_defined\n")
    @test occursin("dev/formal/MCDriverNoDef.tla:2 dev/climb/driver.py not_defined: dev/climb/driver.py defines no def not_defined", check())
    rm(joinpath(formal, "MCDriverNoDef.tla"))

    # a file outside src and dev/climb/*.py is always refused (no allowlist)
    mc("MCOld", "\\* implements: legacy/src/codegen/old.jl old_walk!\n")
    @test occursin("dev/formal/MCOld.tla:2 legacy/src/codegen/old.jl old_walk!: legacy/src/codegen/old.jl is no file under src or dev/climb", check())
    rm(joinpath(formal, "MCOld.tla"))

    # an instance that names nothing it models
    mc("MCNothing", "\\* a comment, no implements line\n")
    @test occursin("dev/formal/MCNothing.tla: names no definition it models", check())
    rm(joinpath(formal, "MCNothing.tla"))

    # a line that begins as an implements line but does not read as one: no colon, no name, indented, two names
    for (bad, text) in (("MCNoColon", "\\* implements src/y.jl build"), ("MCNoName", "\\* implements: src/y.jl"),
                        ("MCIndented", "  \\* implements: src/y.jl build"), ("MCTwo", "\\* implements: src/y.jl build, walk!"))
        mc(bad, text * "\n")
        local what = check()
        @test occursin("dev/formal/$bad.tla:2 $(repr(text)): no implements line", what)
        @test !occursin("names no definition it models", what)   # the malformed line is the one fault reported
        rm(joinpath(formal, "$bad.tla"))
    end
    @test check() == 0

    # a file src holds no checked definition in, and a name no checked definition of the file binds (a definition
    # renamed or deleted): each refused at its line, beside an instance's line that resolves
    mc("MCGone", "\\* implements: src/y.jl build\n\\* implements: src/z.jl walk!\n\\* implements: src/julia/x.jl walk\n")
    local what = check()
    @test occursin("dev/formal/MCGone.tla:3 src/z.jl walk!: src has no checked definition in src/z.jl", what)
    @test occursin("dev/formal/MCGone.tla:4 src/julia/x.jl walk: no checked definition of src/julia/x.jl binds walk", what)
    @test !occursin("MCGone.tla:2", what)
    rm(joinpath(formal, "MCGone.tla"))

    # a base model without any *Broken.cfg variant is refused
    write(joinpath(formal, "NoBroken.tla"), "---- MODULE NoBroken ----\nSafe == TRUE\n====\n")
    @test occursin("dev/formal/NoBroken.tla: has no *Broken.cfg variant", check())
    rm(joinpath(formal, "NoBroken.tla"))
    @test check() == 0

    # a repository with no dev/formal refuses: its models are where the instances live
    local bare = mktempdir()
    mkpath(joinpath(bare, "src"))
    @test_throws WasmTarget.ConstructionViolation WasmTarget.check_formal_implements(joinpath(bare, "src"), defined)
    rm(root; recursive = true)
    rm(bare; recursive = true)
end

@testset "WasmTarget's own model instances resolve with zero allowlist" begin
    local root = dirname(WasmTarget.SRC)
    local defined = WasmTarget._checked_bindings(WasmTarget, root)
    # the registry answers each file by its path under the repository, with the bindings its definitions make
    @test :build_nir in defined["src/julia/nir.jl"] && :RecordShape in defined["src/records.jl"]
    @test :check_formal_implements in defined["src/julia/formal_implements.jl"]
    @test !any(startswith("/"), keys(defined)) && !any(startswith(".."), keys(defined))
    # a method of a function another module owns binds no name here (Base.hash in src/julia/nir.jl)
    @test !(:hash in defined["src/julia/nir.jl"])
    @test WasmTarget.check_formal_implements(WasmTarget.SRC, defined) == 0
    @test WasmTarget.construction_check(Val(:check_formal_implements)) == 0
end

end # module
