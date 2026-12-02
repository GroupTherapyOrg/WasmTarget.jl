# `opt_level::Symbol = :Os` (:Os | :O3 | :O2 | :Oz) keyword in WasmTarget.compile / compile_world / Dart2Wasm.compile
# (src/julia/wasm_opt.jl, src/compile.jl, src/julia/entry.jl).

module OptLevelTest

using Test
using WasmTarget

isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WTChild = Main.WTChild
const D = WasmTarget.Dart2Wasm

# A CPU-hot integer + floating-point kernel whose Binaryen -O3 vs -Os output can differ while computing the same value.
function hot_kernel(n::Int64)::Int64
    local acc = Int64(0)
    local i = Int64(1)
    while i <= n
        local x = (i * Int64(2654435761)) ⊻ (i >> 3)
        local y = (x + Int64(17)) * (i & Int64(31) + Int64(1))
        acc = (acc + y) ⊻ (acc >> 7)
        i += Int64(1)
    end
    return acc
end

@testset "opt_level: flag mapping and invalid opt_level rejection" begin
    @test WasmTarget.wasm_opt_level_flag(:Os) == "-Os"
    @test WasmTarget.wasm_opt_level_flag(:O3) == "-O3"
    @test WasmTarget.wasm_opt_level_flag(:O2) == "-O2"
    @test WasmTarget.wasm_opt_level_flag(:Oz) == "-Oz"

    for bad in (:O0, :O1, :O4, :fast, :invalid, :os)
        @test_throws ArgumentError WasmTarget.wasm_opt_level_flag(bad)
        @test_throws ArgumentError WasmTarget.compile(hot_kernel, (Int64,); opt_level = bad)
        @test_throws ArgumentError WasmTarget.compile(hot_kernel, (Int64,); optimize = false, opt_level = bad)
    end

    # Dart's verbatim flag lists remain untouched (-Os)
    @test "-Os" in D._binaryen_flags()
    @test "-Os" in D._binaryen_flags_multi_module()
end

@testset "opt_level: :Os default parity and valid execution across :Os, :O3, :O2, :Oz" begin
    local default_wasm = WasmTarget.compile(hot_kernel, (Int64,))
    local os_wasm = WasmTarget.compile(hot_kernel, (Int64,); opt_level = :Os)
    local o3_wasm = WasmTarget.compile(hot_kernel, (Int64,); opt_level = :O3)
    local o2_wasm = WasmTarget.compile(hot_kernel, (Int64,); opt_level = :O2)
    local oz_wasm = WasmTarget.compile(hot_kernel, (Int64,); opt_level = :Oz)
    local raw_wasm = WasmTarget.compile(hot_kernel, (Int64,); optimize = false)

    # Zero regression on default :Os (bit-for-bit identical)
    @test default_wasm == os_wasm

    # Also verify compile_world and Dart2Wasm.compile accept opt_level directly
    local world = WasmTarget.check_subset(hot_kernel, (Int64,), "opt_level", Base.get_world_counter())
    @test WasmTarget.compile_world(world, "opt_level"; opt_level = :O3) == o3_wasm
    local opts = D.WasmCompilerOptions(; main_uri = "", output_file = "main.wasm")
    opts.translator_options.standalone = true
    opts.translator_options.generate_source_maps = false
    push!(opts.phases, D.CompilerPhase_opt)
    local res_o3 = D.compile(opts, world; opt_level = :O3)
    @test res_o3 isa D.OptResult && res_o3.wasm_files["main.wasm"].bytes == o3_wasm
    @test_throws ArgumentError D.compile(opts, world; opt_level = :bogus)

    # All optimization levels execute bit-identically against native Julia in Node
    local cases = WTChild.RunCase[]
    for (lvl, bytes) in ((:Os, os_wasm), (:O3, o3_wasm), (:O2, o2_wasm), (:Oz, oz_wasm))
        for n in Int64[0, 1, 10, 1000]
            push!(cases, WTChild.RunCase("hot_kernel($n) [$lvl]", raw_wasm, (n,), WTChild.native_answer(hot_kernel, (n,)); optimized = bytes))
        end
    end
    local results = WTChild.run_cases(cases)
    foreach(r -> r.ok || println(r.label, ": ", r.why), results)
    @test length(results) == length(cases) && all(r -> r.ok, results)
end

end
