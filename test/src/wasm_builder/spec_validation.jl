# The spec's validation beyond dart's checks as one table (dev/CHARTER.md C7, K7.2;
# src/julia/spec_validation.jl): each rule names its spec section and its one check, a predicate the builder
# calls where it refuses. Each refusal of the table is planted here: a check two rules share, a row with no
# section, a check defined outside the table's file, a predicate the table does not name, a rule the
# builder never checks. The builder's own refusals under each rule keep their texts (builder_validation.jl).

module SpecValidationTest

using Test
using WasmTarget

const WT = WasmTarget
const W = WT.WasmBuilder
const I = W.IR

refusal(f) = try
    f()
    ""
catch e
    e isa WT.RejectionError && e.rejection isa WT.InvalidModule || rethrow()
    e.rejection.site
end

# a predicate outside the table's file
scratch_check(x::Bool)::Bool = x

@testset "the spec's validation is one table, each rule's one check called by the builder (K7.2)" begin
    local file = joinpath(pkgdir(WT), "src", "julia", "spec_validation.jl")
    local checks = Function[row.check for row in WT.SPEC_VALIDATION]
    local callers = WT.spec_check_callers(W, checks)
    local defined = copy(checks)

    @testset "WasmTarget's table holds" begin
        @test WT.construction_check(Val(:SPEC_VALIDATION)) == 0
        @test allunique(checks) && length(checks) == length(WT.SPEC_VALIDATION)
        @test all(row -> !isempty(row.section) && !isempty(row.rule), WT.SPEC_VALIDATION)
        # every rule is checked by the builder: the lane immediates at each of their fourteen members
        @test all(f -> !isempty(callers[f]), checks)
        @test count(c -> occursin("extract_lane", c) || occursin("replace_lane", c), callers[WT.spec_lane_valid]) == 14
        # the IR's own name sites, StructType's and ArrayType's, whose keyword bodies Julia names `_`
        @test count(c -> occursin("ir/type.jl", replace(c, '\\' => '/')), WT.spec_check_callers(I, Function[WT.spec_name_valid])[WT.spec_name_valid]) >= 2
        @test isempty(WT.spec_table_faults(WT.SPEC_VALIDATION, file, defined, callers))
    end

    @testset "each predicate states its rule" begin
        @test WT.spec_name_valid("ok") && !WT.spec_name_valid(String(UInt8[0xff]))
        @test WT.spec_memory_limits_valid(1, nothing) && WT.spec_memory_limits_valid(0, 65536)
        @test !WT.spec_memory_limits_valid(2, 1) && !WT.spec_memory_limits_valid(65537, nothing) && !WT.spec_memory_limits_valid(0, 65537)
        @test WT.spec_table_limits_valid(1, 2) && !WT.spec_table_limits_valid(2, 1) && !WT.spec_table_limits_valid(-1, nothing)
        @test WT.spec_tag_results_valid(I.ValueType[]) && !WT.spec_tag_results_valid(I.ValueType[I.NumType_i32])
        @test WT.spec_constant_global_get_valid(true, false) && WT.spec_constant_global_get_valid(false, true) && !WT.spec_constant_global_get_valid(true, true)
        @test WT.spec_br_table_arities_valid([1, 1, 1]) && !WT.spec_br_table_arities_valid([1, 0])
        @test WT.spec_memarg_offset_valid(2^32 - 1) && !WT.spec_memarg_offset_valid(2^32) && !WT.spec_memarg_offset_valid(-1)
        @test WT.spec_lane_valid(15, 16) && !WT.spec_lane_valid(16, 16) && !WT.spec_lane_valid(-1, 2)
        @test WT.spec_shuffle_lanes_valid(collect(0:15)) && !WT.spec_shuffle_lanes_valid([0, 32])
        @test WT.spec_throw_ref_operand() == I.RefType_exn(nullable = true)
        local refs = Base.IdSet{Any}([:a])
        @test WT.spec_ref_func_declared(refs, :a) && !WT.spec_ref_func_declared(refs, :b)
        @test WT.spec_data_segment_own(refs, :a) && !WT.spec_data_segment_own(refs, :b)
    end

    @testset "the builder refuses under a rule through its check" begin
        local mb = W.ModuleBuilder("m", nothing)
        @test occursin("memory limits 2..1 pages", refusal(() -> W.define(mb.memories[], false, 2, 1)))
        @test occursin("table limits 2..1", refusal(() -> W.define(mb.tables[], I.RefType_func(nullable = true), 2, 1)))
        @test occursin("is not valid UTF-8", refusal(() -> W.var"export"(mb.exports, String(UInt8[0xff]), W.define(mb.memories[], false, 1))))
    end

    @testset "the table refuses each wrong row" begin
        local row(c) = WT.SpecRule("Validation › Scratch", "a scratch rule", c)
        local called = IdDict{Function,Vector{String}}(f => ["caller"] for f in checks)
        # a check two rules share
        local shared = merge(WT.SPEC_VALIDATION, (second_names = row(WT.spec_name_valid),))
        @test any(f -> occursin("second_names: its check spec_name_valid is names's too", f),
                  WT.spec_table_faults(shared, file, defined, called))
        # a row with no section
        local blank = merge(WT.SPEC_VALIDATION, (names = WT.SpecRule(" ", "a name is valid UTF-8", WT.spec_name_valid),))
        @test any(f -> occursin("names: no spec section or rule", f), WT.spec_table_faults(blank, file, defined, called))
        # a check defined outside the table's file
        local outside = merge(WT.SPEC_VALIDATION, (scratch = row(scratch_check),))
        local called2 = copy(called)
        called2[scratch_check] = ["caller"]
        @test any(f -> occursin("scratch: its check scratch_check has a method at", f) && occursin("outside spec_validation.jl", f),
                  WT.spec_table_faults(outside, file, defined, called2))
        # a predicate of the file the table does not name: the rule is stated outside the table
        local dropped = Base.structdiff(WT.SPEC_VALIDATION, NamedTuple{(:lane_index,)})
        @test any(f -> occursin("spec_lane_valid: a rule's predicate in spec_validation.jl that no row of the table names", f),
                  WT.spec_table_faults(dropped, file, defined, called))
        # a rule the builder never checks: its predicate's callers removed
        local uncalled = copy(callers)
        uncalled[WT.spec_lane_valid] = String[]
        @test WT.spec_table_faults(WT.SPEC_VALIDATION, file, defined, uncalled) ==
              ["lane_index: no method of the builder calls its check spec_lane_valid"]
    end
end

end # module SpecValidationTest
