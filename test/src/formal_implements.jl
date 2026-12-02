# Each model instance names the src definitions it models, `\* implements: <file> <name>`, and the load resolves each in
# the registry of checked definitions (src/julia/formal_implements.jl check_formal_implements, C8's K8.2). Planted in a
# scratch repository: a dev/formal of MC instances, the list of instances src does not hold yet, and the bindings each
# src file's checked definitions make. Instances whose lines resolve pass, a listed instance whose lines name legacy
# code passes; an instance with no line, a malformed line, a file outside src, a file src holds no checked definition
# in, a name no checked definition of the file binds, a listed instance whose every line now resolves and a listed
# instance dev/formal no longer holds are each refused, located at the model's file and line. WasmTarget's own models
# and registry pass, and its registry answers for its own definitions.
module FormalImplementsTest
using Test, WasmTarget

@testset "a model instance names the src definitions it models, or the load is refused, located" begin
    local root = mktempdir()
    local formal = joinpath(root, "dev", "formal")
    mkpath(formal); mkpath(joinpath(root, "src", "julia"))
    local src = joinpath(root, "src")
    local defined = Dict("src/julia/x.jl" => Set([:walk!, :Table]), "src/y.jl" => Set([:build]))
    local mc(name, body) = write(joinpath(formal, "$name.tla"), "---- MODULE $name ----\n$(body)EXTENDS M\n====\n")
    local check(unported = String[]) = try
        WasmTarget.check_formal_implements(src, defined, unported)
    catch e
        e isa WasmTarget.ConstructionViolation ? e.what : rethrow()
    end

    # every instance's lines resolve: one line, several, of two files; a `\*` comment that is no implements line is free
    mc("MCWalk", "\\* implements: src/julia/x.jl walk!\n")
    mc("MCWalkBroken", "\\* implements: src/julia/x.jl walk!\n\\* implements: src/julia/x.jl Table\n\\* implements: src/y.jl build\n\\* a plain comment\n")
    write(joinpath(formal, "M.tla"), "---- MODULE M ----\n====\n")   # a model is no instance: it carries no line
    @test check() == 0
    @test WasmTarget._tla_implements(joinpath(formal, "MCWalkBroken.tla")) ==
          ([("src/julia/x.jl", "walk!", 2), ("src/julia/x.jl", "Table", 3), ("src/y.jl", "build", 4)], Tuple{String,Int}[])

    # a listed instance names the definition it was written against, outside src: passes, its lines not resolved
    mc("MCOld", "\\* implements: legacy/src/codegen/old.jl old_walk!\n")
    @test occursin("dev/formal/MCOld.tla:2 legacy/src/codegen/old.jl old_walk!: legacy/src/codegen/old.jl is no file under src", check())
    @test check(["MCOld"]) == 0

    # an instance that names nothing it models
    mc("MCNothing", "\\* a comment, no implements line\n")
    @test occursin("dev/formal/MCNothing.tla: names no definition it models", check(["MCOld"]))
    rm(joinpath(formal, "MCNothing.tla"))

    # a line that begins as an implements line but does not read as one: no colon, no name, indented, two names
    for (bad, text) in (("MCNoColon", "\\* implements src/y.jl build"), ("MCNoName", "\\* implements: src/y.jl"),
                        ("MCIndented", "  \\* implements: src/y.jl build"), ("MCTwo", "\\* implements: src/y.jl build, walk!"))
        mc(bad, text * "\n")
        local what = check(["MCOld"])
        @test occursin("dev/formal/$bad.tla:2 $(repr(text)): no implements line", what)
        @test !occursin("names no definition it models", what)   # the malformed line is the one fault reported
        rm(joinpath(formal, "$bad.tla"))
    end
    @test check(["MCOld"]) == 0

    # a file src holds no checked definition in, and a name no checked definition of the file binds (a definition
    # renamed or deleted): each refused at its line, beside an instance's line that resolves
    mc("MCGone", "\\* implements: src/y.jl build\n\\* implements: src/z.jl walk!\n\\* implements: src/julia/x.jl walk\n")
    local what = check(["MCOld"])
    @test occursin("dev/formal/MCGone.tla:3 src/z.jl walk!: src has no checked definition in src/z.jl", what)
    @test occursin("dev/formal/MCGone.tla:4 src/julia/x.jl walk: no checked definition of src/julia/x.jl binds walk", what)
    @test !occursin("MCGone.tla:2", what)
    rm(joinpath(formal, "MCGone.tla"))

    # the list only shrinks: a listed instance whose every line resolves, and one dev/formal no longer holds, refuse
    @test occursin("dev/formal/MCWalk.tla: every implements line resolves in src, so dev/formal/implements_unported.txt lists it no longer",
                   check(["MCOld", "MCWalk"]))
    @test occursin("dev/formal/implements_unported.txt MCRetired: dev/formal holds no MCRetired.tla", check(["MCOld", "MCRetired"]))
    # a listed instance with one line resolving and one not stays listed
    mc("MCHalf", "\\* implements: src/y.jl build\n\\* implements: legacy/src/codegen/old.jl old_build\n")
    @test check(["MCOld", "MCHalf"]) == 0
    @test occursin("dev/formal/MCHalf.tla:3 legacy/src/codegen/old.jl old_build", check(["MCOld"]))

    # a repository with no dev/formal refuses: its models are where the instances live
    local bare = mktempdir()
    mkpath(joinpath(bare, "src"))
    @test_throws WasmTarget.ConstructionViolation WasmTarget.check_formal_implements(joinpath(bare, "src"), defined, String[])
end

@testset "WasmTarget's own model instances resolve in its registry" begin
    local root = dirname(WasmTarget.SRC)
    local defined = WasmTarget._checked_bindings(WasmTarget, root)
    # the registry answers each file by its path under the repository, with the bindings its definitions make
    @test :build_nir in defined["src/julia/nir.jl"] && :RecordShape in defined["src/records.jl"]
    @test :check_formal_implements in defined["src/julia/formal_implements.jl"]
    @test !any(startswith("/"), keys(defined)) && !any(startswith(".."), keys(defined))
    # a method of a function another module owns binds no name here (Base.hash in src/julia/nir.jl)
    @test !(:hash in defined["src/julia/nir.jl"])
    local unported = WasmTarget._quarantine_debt(joinpath(root, "dev", "formal", "implements_unported.txt"))
    @test !isempty(unported)
    @test WasmTarget.check_formal_implements(WasmTarget.SRC, defined, unported) == 0
    @test WasmTarget.construction_check(Val(:check_formal_implements)) == 0
end

end # module
