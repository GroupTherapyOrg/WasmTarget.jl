# dart2wasm's DynamicDispatchTable.outputTargetTable and outputClassIdTable (dynamic_dispatch_table.dart:199,
# :257), ported (src/dynamic_dispatch_table.jl): the walk over the table's slots, each run from a slot whose shape
# has a compiled dynamic call written to the targets table (the target's dynamic forwarder) and the class ids table
# (the class ids, as i31 constants), in the element section for a short run and by a fill in the start function for
# a run of strideElementTableLimit slots or more. A Julia program places no entry (Julia's trim verifier admits no
# dynamic call, D32), so every compile walks an empty table; the entries, the selector's compiled call and the
# forwarder here are planted, reachable only by hand, as test/src/dispatch_table.jl plants them.
module DynamicDispatchTableOutputTest

using Test
using WasmTarget

const W = WasmTarget
const DD = WasmTarget.Dart2Wasm
const IR = W.WasmBuilder.IR

module Cases
f(x::Int) = x + 1
end

# a translator of a one-method program, its modules made and classes collected, and its one member
function translator()
    local data = DD.build_module_output_data(DD.DefaultModuleStrategy(DD.WasmCompilerOptions_default_options()))
    local t = DD.Translator(W.build_nir(W.check_subset(Cases.f, (Int,), "dynamic_dispatch_table_output", Base.get_world_counter()), "test"), data, DD.TranslatorOptions())
    DD._init_modules(t, nothing)
    collect(DD.ClassInfoCollector(t))
    return t, first(b.ci.def for b in t.component)
end

# a dynamic dispatch table built from no shape (its tables defined, empty), then `n` entries planted from slot 1 on:
# `target` at consecutive class ids from `first_id`, the slot before them empty; the shape's dynamic call recorded as
# compiled and the target's forwarder for it made in the main module
function planted(t, target, shape, n::Int, first_id::Int)
    local ddt = DD.DynamicDispatchTable(t)
    DD.build(ddt, Set{DD.CallShape}())
    # the late final table build assigned, filled in place (a second assignment is refused)
    append!(ddt._table[], Union{DD.TableEntry,Nothing}[nothing; [DD.TableEntry(target, first_id + k, shape) for k in 0:n - 1]])
    local functions = t.functions[]
    push!(functions._called_dynamic_selectors, shape)
    local m = DD.main_module(t)
    local fwd = W.WasmBuilder.define(m.functions[], DD.make_dynamic_forwarder_signature(t, shape), "forwarder")
    get!(() -> valtype(functions._dynamic_forwarder_functions)(), functions._dynamic_forwarder_functions, target)[shape] = fwd
    return ddt, fwd
end

@testset "dynamic_dispatch_table.dart: outputTargetTable and outputClassIdTable" begin
    local t, mi = translator()
    local m = DD.main_module(t)
    local shape = DD.GetterCallShape(:f)

    # an empty table, every compile's: the walk ends at once and writes nothing
    local empty = DD.DynamicDispatchTable(t)
    DD.build(empty, Set{DD.CallShape}())
    @test DD.output_target_table(empty) === nothing && DD.output_class_id_table(empty) === nothing
    @test !haskey(m.elements[]._function_table_builders, empty._defined_targets_table[]) &&
          !haskey(m.elements[]._expression_table_builders, empty._defined_class_ids_table[])

    # a short run (two slots, under strideElementTableLimit): the element section, slot by slot
    local ddt, fwd = planted(t, mi, shape, 2, 5)
    DD.output_target_table(ddt)
    local targets = ddt._defined_targets_table[]
    local fs = m.elements[]._function_table_builders[targets]._functions
    @test sort!(collect(keys(fs))) == [1, 2] && all(f -> f === fwd, values(fs)) && targets.min_size == 3
    DD.output_class_id_table(ddt)
    local ids = ddt._defined_class_ids_table[]
    local es = m.elements[]._expression_table_builders[ids]._expressions
    @test sort!(collect(keys(es))) == [1, 2] && ids.min_size == 3
    @test all(e -> e.constant_expression && e.module_builder === m, values(es))

    # the slot before the run, empty, and a shape whose dynamic call was never compiled are skipped (_findNextEntry)
    local uncalled = DD.DynamicDispatchTable(t)
    DD.build(uncalled, Set{DD.CallShape}())
    push!(uncalled._table[], DD.TableEntry(mi, 0, DD.SetterCallShape(:f)))
    DD.output_target_table(uncalled); DD.output_class_id_table(uncalled)
    @test !haskey(m.elements[]._function_table_builders, uncalled._defined_targets_table[]) &&
          !haskey(m.elements[]._expression_table_builders, uncalled._defined_class_ids_table[])

    # a run of strideElementTableLimit slots: one fill of the forwarder in the start function, the forwarder declared
    # for its ref.func, and one fill of increasing class ids there
    local long, lfwd = planted(t, mi, DD.GetterCallShape(:g), DD.stride_element_table_limit(), 7)
    DD.output_target_table(long)
    @test !haskey(m.elements[]._function_table_builders, long._defined_targets_table[])
    @test lfwd in m.elements[].declarative_segment_builder._declared_functions && m._start_function !== nothing
    DD.output_class_id_table(long)
    @test !haskey(m.elements[]._expression_table_builders, long._defined_class_ids_table[])

    # a run whose class ids do not follow one another is refused, located (dart's assert)
    local broken, _ = planted(t, mi, DD.GetterCallShape(:h), 2, 3)
    broken._table[][3] = DD.TableEntry(mi, 9, DD.GetterCallShape(:h))
    local e = try; DD.output_target_table(broken); nothing; catch x; x; end
    @test e isa W.RejectionError && e.rejection isa W.Internal &&
          occursin("identical target and consecutive class ids", e.rejection.site)
end

end
