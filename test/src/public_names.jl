# Every public name of the package has a help text, as the documentation says.
module PublicNamesTest
using Test, WasmTarget

@testset "every public name has help" begin
    local meta = Base.Docs.meta(WasmTarget)
    @test [n for n in names(WasmTarget) if n !== :WasmTarget && !haskey(meta, Base.Docs.Binding(WasmTarget, n))] == Symbol[]
end

end
