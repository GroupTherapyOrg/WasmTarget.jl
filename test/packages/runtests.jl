# Programs that use the most used packages, in Wasm against native Julia. Each group is a file beside this one, a module of programs
# `f(n)::String`; `julia --project=test/packages test/packages/runtests.jl json tables` runs the groups named, or every one;
# with --project=test/images, the groups of that folder.
using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

# the folder of the environment asked for: this one, or test/images, whose packages need an older Interpolations
const FOLDER = dirname(Base.active_project())
const GROUPS = sort!([first(splitext(f)) for f in readdir(FOLDER) if endswith(f, ".jl") && f != basename(@__FILE__)])
# (a group that is given a library WasmTarget does not ship runs where it was built)
haskey(ENV, "WASMTARGET_SUITESPARSE") || (@info "sparse_solvers is left out: build SuiteSparse (dev/clib/suitesparse.sh) and name it in WASMTARGET_SUITESPARSE"; filter!(!=("sparse_solvers"), GROUPS))
const CHOSEN = isempty(ARGS) ? GROUPS : ARGS
issubset(CHOSEN, GROUPS) || error("no such group: $(join(setdiff(CHOSEN, GROUPS), ", ")); the groups are $(join(GROUPS, ", "))")
@testset "packages" begin
    @testset "$group" for group in CHOSEN
        texts_match(include(joinpath(FOLDER, group * ".jl")))
    end
    # A replacement of a package's method (ext/) answers for each other method of the package's it takes calls of, as test/src/overlaid_methods.jl
    # has it for Julia's own: why each is right
    @testset "a replacement answers for every method it takes calls of" begin
        local answered = Dict(
            :_erase_callback_types => "a set whose types are erased already, which is itself",
            :Schema => "names without types, which the replacement holds as it holds the rest",
            :_blocked_lu_fma => "a multiply-add of each lane, for every width there is an instruction for",
            :anyeltypedual => "asks the package's own method, as the program is compiled",
            :check_args => "whether an array can be read at its address, which no array of a module has",
            :filter_algorithm => "a recursive kernel's, which the replacement asks for first",
            :isequal_row => "a tuple of one column, the last of the package's calls to itself",
            :isinplace => "a SciMLFunction's, which the replacement asks for; and a FunctionWrappersWrapper's, which holds host pointers",
            :numargs => "a composed function's inner one; and a RuntimeGeneratedFunction's, which is made by eval",
            :promote_f => "every way to wrap a right-hand side in host pointers, which a module has none of",
        )
        for (m, hidden) in hidden_by(W.EXT_METHOD_TABLE)
            haskey(answered, m.name) || @info "a method of a package's is hidden" m hidden
            @test haskey(answered, m.name)
        end
    end
end
