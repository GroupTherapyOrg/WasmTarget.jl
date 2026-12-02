# The spec's module validation that dart's builder leaves to the engine, as one table (dev/CHARTER.md C7, MAP
# K7.2): each rule of WebAssembly's validation that WasmTarget's builder refuses at the emitting line, beyond
# dart's own checks (D10), is a row naming its section of the spec (WebAssembly Core 3.0, the edition
# src/wasm_builder/serialize/sections.jl cites) and its one implementing check, a predicate defined here.
# Each site of src/wasm_builder that refuses under a rule calls that rule's predicate, and refuses as it did:
# its rejection, its message and its location are the site's. The table replaces the "beyond dart's checks
# (D10)" comments that stated each rule where it was checked; the predicate holds the rule's one statement.
#
# dart has no counterpart: its builder asserts what it checks and leaves the rest to the engine. The table
# follows wasmparser's Validator (rust: wasm-tools' validator, one method per section of the module, each
# owning that section's rules), as a closed table read when the package loads. Julia differs: a NamedTuple
# whose keys are fixed by its type closes the rules, and the load reads the method table for each rule's one
# check and its callers in the builder.

# one rule of the spec's validation, its section and its one implementing check
@quarantine pin"pkg/wasm_builder/lib/src/builder/module.dart:85 ModuleBuilder.forceBuild" "one rule of the spec's module validation that dart's builder leaves to the engine (pkg/wasm_builder/lib/src/builder/module.dart:85 ModuleBuilder.forceBuild builds the module and checks none of them), a row naming its spec section and its one implementing check; Julia differs: dart has no table of the spec's rules, so the row is WasmTarget's, its check a predicate the builder's sites call" Core.DataType struct SpecRule
    section::String
    rule::String
    check::Function
end

"""
    spec_name_valid(name) -> Bool

The spec's names (WebAssembly Core 3.0, Binary Format › Values › Names, and Appendix › Custom Sections ›
Name Section): a name is the UTF-8 encoding of its characters, so a name the module or its name section
writes is valid UTF-8.
"""
@quarantine pin"pkg/wasm_builder/lib/src/serialize/sections.dart:861 NameSection.serializeContents" "the spec's names are valid UTF-8, refused where each name is recorded and checked again where the name section writes it (pkg/wasm_builder/lib/src/serialize/sections.dart:861 NameSection.serializeContents); Julia differs: a String may hold any bytes, so the predicate reads its encoding" Base.isvalid spec_name_valid(name::String)::Bool = isvalid(name)

"""
    spec_memory_limits_valid(min, max) -> Bool

The spec's memory types (Validation › Types › Memory Types, Limits): a 32-bit memory's limits lie within
2^16 pages, the minimum at most the maximum.
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/memories.dart:18 MemoriesBuilder.define" "the spec's memory limits, refused where a memory is defined or imported (pkg/wasm_builder/lib/src/builder/memories.dart:18 MemoriesBuilder.define); Julia differs: dart's builder leaves them to the engine" Base.isnothing spec_memory_limits_valid(min::Int, max::Union{Int,Nothing})::Bool =
    0 <= min <= 65536 && (isnothing(max) || min <= max <= 65536)

"""
    spec_table_limits_valid(min, max) -> Bool

The spec's table types (Validation › Types › Table Types, Limits): the minimum at most the maximum.
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/tables.dart:18 TablesBuilder.define" "the spec's table limits, refused where a table is defined or imported (pkg/wasm_builder/lib/src/builder/tables.dart:18 TablesBuilder.define); Julia differs: dart's builder leaves them to the engine" Base.isnothing spec_table_limits_valid(min::Int, max::Union{Int,Nothing})::Bool =
    0 <= min && (isnothing(max) || min <= max)

"""
    spec_table_element_defaultable(nullable) -> Bool

The spec's tables (Validation › Modules › Tables): a table with no initializer holds a defaultable
reference type, a nullable one.
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/tables.dart:18 TablesBuilder.define" "the spec's table without an initializer holds a defaultable element type, refused where a table is defined or imported (pkg/wasm_builder/lib/src/builder/tables.dart:18 TablesBuilder.define); Julia differs: dart's builder leaves it to the engine" Core.Bool spec_table_element_defaultable(nullable::Bool)::Bool = nullable

"""
    spec_tag_results_valid(results) -> Bool

The spec's tag types (Validation › Types › Tag Types): an exception tag's function type has no results.
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/tags.dart:27 TagsBuilder.define" "the spec's tag types, refused where a tag is defined or imported (pkg/wasm_builder/lib/src/builder/tags.dart:27 TagsBuilder.define); Julia differs: dart's builder leaves them to the engine" Base.isempty spec_tag_results_valid(results::AbstractVector)::Bool = isempty(results)

"""
    spec_element_expression_constant(constant_expression) -> Bool

The spec's element segments (Validation › Modules › Element Segments): each element's expression is a
constant expression.
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/elements.dart:138 ActiveExpressionSegmentBuilder.setExpressionAt" "the spec's element expressions are constant, refused where an expression is set (pkg/wasm_builder/lib/src/builder/elements.dart:138 ActiveExpressionSegmentBuilder.setExpressionAt); Julia differs: dart's builder leaves it to the engine" Core.Bool spec_element_expression_constant(constant_expression::Bool)::Bool = constant_expression

"""
    spec_constant_global_get_valid(constant_expression, mutable) -> Bool

The spec's constant expressions (Validation › Instructions › Constant Expressions): a `global.get` in one
reads an immutable global.
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/instructions.dart:1063 InstructionsBuilder.global_get" "the spec's constant expressions read immutable globals, refused at the global.get (pkg/wasm_builder/lib/src/builder/instructions.dart:1063 InstructionsBuilder.global_get); Julia differs: dart's builder leaves it to the engine" Core.Bool spec_constant_global_get_valid(constant_expression::Bool, mutable::Bool)::Bool =
    !(constant_expression && mutable)

"""
    spec_expression_ended(complete) -> Bool

The spec's expressions (Binary Format › Instructions › Expressions): a function body or constant
expression ends with its `end`, so it is built only once complete.
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/instructions.dart:276 InstructionsBuilder.forceBuild" "the spec's expressions end with their end, refused where the instructions are built (pkg/wasm_builder/lib/src/builder/instructions.dart:276 InstructionsBuilder.forceBuild); Julia differs: dart's builder leaves it to the engine" Core.Bool spec_expression_ended(complete::Bool)::Bool = complete

"""
    spec_br_table_arities_valid(arities) -> Bool

The spec's `br_table` (Validation › Instructions › Control Instructions): every target label takes the
same number of values.
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/instructions.dart:887 InstructionsBuilder.br_table" "the spec's br_table targets of one arity, refused at the br_table (pkg/wasm_builder/lib/src/builder/instructions.dart:887 InstructionsBuilder.br_table); Julia differs: dart's builder leaves it to the engine" Base.allequal spec_br_table_arities_valid(arities::Vector{Int})::Bool = allequal(arities)

"""
    spec_call_indirect_table_valid(holds_functions) -> Bool

The spec's `call_indirect` (Validation › Instructions › Control Instructions): the table, table 0 when
none is named, holds function references.
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/instructions.dart:960 InstructionsBuilder.call_indirect" "the spec's call_indirect through a table of function references, refused at the call_indirect (pkg/wasm_builder/lib/src/builder/instructions.dart:960 InstructionsBuilder.call_indirect); Julia differs: dart's builder leaves it to the engine" Core.Bool spec_call_indirect_table_valid(holds_functions::Bool)::Bool = holds_functions

"""
    spec_memarg_offset_valid(offset) -> Bool

The spec's memory instructions (Validation › Instructions › Memory Instructions, memarg): a 32-bit
memory's offset is a u32.
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/instructions.dart:1136 InstructionsBuilder._addMemoryInstruction" "the spec's memarg offset of a 32-bit memory, refused where a memory instruction is added (pkg/wasm_builder/lib/src/builder/instructions.dart:1136 InstructionsBuilder._addMemoryInstruction); Julia differs: dart's builder leaves it to the engine" Core.Int spec_memarg_offset_valid(offset::Int)::Bool = 0 <= offset < 2^32

"""
    spec_aggregate_write_valid(mutable) -> Bool

The spec's aggregate instructions (Validation › Instructions › Aggregate Reference Instructions):
`struct.set`, `array.set`, `array.fill` and `array.copy` write a mutable field or element.
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/instructions.dart:1696 InstructionsBuilder.struct_set" "the spec's writes of a mutable field or element, refused at struct.set, array.set, array.copy and array.fill (pkg/wasm_builder/lib/src/builder/instructions.dart:1696 InstructionsBuilder.struct_set); Julia differs: dart's builder leaves it to the engine" Core.Bool spec_aggregate_write_valid(mutable::Bool)::Bool = mutable

"""
    spec_array_copy_storage_valid(source_is_subtype) -> Bool

The spec's `array.copy` (Validation › Instructions › Aggregate Reference Instructions): the source's
storage type is a subtype of the destination's.
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/instructions.dart:1852 InstructionsBuilder.array_copy" "the spec's array.copy from a subtype's storage, refused at the array.copy (pkg/wasm_builder/lib/src/builder/instructions.dart:1852 InstructionsBuilder.array_copy); Julia differs: dart's builder leaves it to the engine" Core.Bool spec_array_copy_storage_valid(source_is_subtype::Bool)::Bool = source_is_subtype

"""
    spec_lane_valid(lane, lanes) -> Bool

The spec's vector instructions (Validation › Instructions › Vector Instructions, laneidx): an extract or
replace lane's index lies below its shape's number of lanes.
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/instructions.dart:4435 InstructionsBuilder.i8x16_extract_lane_s" "the spec's lane index below its shape's lanes, refused at each extract_lane and replace_lane (pkg/wasm_builder/lib/src/builder/instructions.dart:4435 InstructionsBuilder.i8x16_extract_lane_s); Julia differs: dart's builder leaves it to the engine" Core.Int spec_lane_valid(lane::Int, lanes::Int)::Bool = 0 <= lane < lanes

"""
    spec_shuffle_lanes_valid(lanes) -> Bool

The spec's `i8x16.shuffle` (Validation › Instructions › Vector Instructions): each lane index selects
one of the two vectors' 32 bytes.
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/instructions.dart:4974 InstructionsBuilder.i8x16_shuffle" "the spec's shuffle lanes below 32, refused at the i8x16.shuffle (pkg/wasm_builder/lib/src/builder/instructions.dart:4974 InstructionsBuilder.i8x16_shuffle); Julia differs: dart's builder leaves it to the engine" Base.all spec_shuffle_lanes_valid(lanes::Vector{Int})::Bool = all(l -> 0 <= l < 32, lanes)

"""
    spec_throw_ref_operand() -> RefType

The spec's `throw_ref` (Validation › Instructions › Control Instructions): its operand is an exnref, the
operand type its builder member verifies with the stack's (dart pops nothing and checks nothing, A45S1).
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/instructions.dart:836 InstructionsBuilder.throw_ref" "the spec's throw_ref takes an exnref, verified at the throw_ref (pkg/wasm_builder/lib/src/builder/instructions.dart:836 InstructionsBuilder.throw_ref); Julia differs: dart's builder pops nothing and checks nothing" Base.getproperty spec_throw_ref_operand()::WasmBuilder.IR.RefType = getproperty(WasmBuilder.IR, :RefType_exn)(nullable = true)

"""
    spec_ref_func_declared(refs, f) -> Bool

The spec's module validation (Validation › Modules › Modules, the context's C.refs): a function body's
`ref.func` names a function the module references outside function bodies, by an export, an element
segment or a global initializer.
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/module.dart:85 ModuleBuilder.forceBuild" "the spec's C.refs holds each function a body's ref.func names, refused where the module is built (pkg/wasm_builder/lib/src/builder/module.dart:85 ModuleBuilder.forceBuild); Julia differs: dart's builder leaves it to the engine" Base.IdSet spec_ref_func_declared(refs::Base.IdSet, f)::Bool = f in refs

"""
    spec_data_segment_own(segments, segment) -> Bool

The spec's `array.new_data` (Validation › Instructions › Aggregate Reference Instructions): its data
index names one of the module's own data segments (C.datas).
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/module.dart:85 ModuleBuilder.forceBuild" "the spec's array.new_data of the module's own data segment, refused where the module is built (pkg/wasm_builder/lib/src/builder/module.dart:85 ModuleBuilder.forceBuild); Julia differs: dart's builder leaves it to the engine" Base.IdSet spec_data_segment_own(segments::Base.IdSet, segment)::Bool = segment in segments

"""
    SPEC_VALIDATION

The rules of the spec's validation that WasmTarget's builder refuses beyond dart's checks: rule => its
section of WebAssembly Core 3.0 (https://webassembly.github.io/spec/core/), the rule, and its one
implementing check, the predicate each refusing site of src/wasm_builder calls. Closed: the NamedTuple's
keys are its type. `construction_check(Val(:SPEC_VALIDATION))` asserts at load that each row's check is a
predicate of this file that no other row shares, that this file defines no rule's predicate outside the
table, and that the builder calls each one.

precedent(rust: wasmparser's `Validator`, wasm-tools' validator, one method per section of the module,
each owning that section's rules). Julia differs: the table is a NamedTuple read when the package loads,
each row's check a predicate the builder's sites call where dart's builder checks nothing.
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/module.dart:85 ModuleBuilder.forceBuild" "the spec's module validation that dart's builder leaves to the engine (pkg/wasm_builder/lib/src/builder/module.dart:85 ModuleBuilder.forceBuild checks none of it), one closed table of rules, each naming its spec section and its one implementing check; Julia differs: dart has no such table, so the rules are WasmTarget's, read when the package loads" Core.NamedTuple const SPEC_VALIDATION::NamedTuple = (
    names = SpecRule("Binary Format › Values › Names; Appendix › Custom Sections › Name Section",
        "a name is valid UTF-8, refused where it is recorded", spec_name_valid),
    memory_limits = SpecRule("Validation › Types › Memory Types",
        "a 32-bit memory's limits lie within 2^16 pages, min <= max", spec_memory_limits_valid),
    table_limits = SpecRule("Validation › Types › Table Types",
        "a table's limits have min <= max", spec_table_limits_valid),
    table_element_defaultable = SpecRule("Validation › Modules › Tables",
        "a table with no initializer holds a defaultable (nullable) reference type", spec_table_element_defaultable),
    tag_type = SpecRule("Validation › Types › Tag Types",
        "an exception tag's function type has no results", spec_tag_results_valid),
    element_constant = SpecRule("Validation › Modules › Element Segments",
        "an element's expression is a constant expression", spec_element_expression_constant),
    constant_global_get = SpecRule("Validation › Instructions › Constant Expressions",
        "a global.get in a constant expression reads an immutable global", spec_constant_global_get_valid),
    expression_end = SpecRule("Binary Format › Instructions › Expressions",
        "a function body or constant expression ends with its end", spec_expression_ended),
    br_table_arity = SpecRule("Validation › Instructions › Control Instructions › br_table",
        "every target label of a br_table takes the same number of values", spec_br_table_arities_valid),
    call_indirect_table = SpecRule("Validation › Instructions › Control Instructions › call_indirect",
        "call_indirect's table holds function references", spec_call_indirect_table_valid),
    memarg_offset = SpecRule("Validation › Instructions › Memory Instructions › memarg",
        "a 32-bit memory's offset is a u32", spec_memarg_offset_valid),
    aggregate_write = SpecRule("Validation › Instructions › Aggregate Reference Instructions",
        "struct.set, array.set, array.copy and array.fill write a mutable field or element", spec_aggregate_write_valid),
    array_copy_storage = SpecRule("Validation › Instructions › Aggregate Reference Instructions › array.copy",
        "array.copy's source storage type is a subtype of its destination's", spec_array_copy_storage_valid),
    lane_index = SpecRule("Validation › Instructions › Vector Instructions › extract_lane, replace_lane",
        "a lane index lies below its shape's number of lanes", spec_lane_valid),
    shuffle_lanes = SpecRule("Validation › Instructions › Vector Instructions › i8x16.shuffle",
        "each shuffle lane index selects one of the two vectors' 32 bytes", spec_shuffle_lanes_valid),
    throw_ref_operand = SpecRule("Validation › Instructions › Control Instructions › throw_ref",
        "throw_ref takes an exnref", spec_throw_ref_operand),
    ref_func_declared = SpecRule("Validation › Modules › Modules (C.refs)",
        "a body's ref.func names a function an export, element segment or global initializer references", spec_ref_func_declared),
    data_segment_own = SpecRule("Validation › Instructions › Aggregate Reference Instructions › array.new_data",
        "array.new_data names one of the module's own data segments", spec_data_segment_own),
)

"""
    spec_table_faults(table, file, defined, callers) -> Vector{String}

The faults of a table of spec rules (`SPEC_VALIDATION`): a row whose section or rule is empty; a check
another row shares; a check with a method defined outside `file`; a predicate of `defined` (the rules'
predicates `file` defines) that no row names, a rule stated outside the table; and a row whose check no
method of the builder calls, a rule the builder never refuses. `callers` maps each check to the methods
whose lowered code calls it (`spec_check_callers`).
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/module.dart:85 ModuleBuilder.forceBuild" "the table of the spec's rules that dart's builder leaves to the engine (pkg/wasm_builder/lib/src/builder/module.dart:85 ModuleBuilder.forceBuild) is closed and each rule has its one check; Julia differs: a function may be defined anywhere, so the load reads each check's methods and its callers" Base.methods function spec_table_faults(table::NamedTuple, file::String, defined::Vector{Function}, callers::IdDict{Function,Vector{String}})::Vector{String}
    local out = String[]
    local seen = IdDict{Function,Symbol}()
    for (k, row) in pairs(table)
        row isa SpecRule || (push!(out, "$k: not a SpecRule"); continue)
        (isempty(strip(row.section)) || isempty(strip(row.rule))) && push!(out, "$k: no spec section or rule")
        haskey(seen, row.check) && push!(out, "$k: its check $(nameof(row.check)) is $(seen[row.check])'s too, where each rule has its one check")
        seen[row.check] = k
        for m in methods(row.check)
            normpath(string(m.file)) == normpath(file) ||
                push!(out, "$k: its check $(nameof(row.check)) has a method at $(m.file):$(m.line), outside $(basename(file))")
        end
        isempty(get(callers, row.check, String[])) && push!(out, "$k: no method of the builder calls its check $(nameof(row.check))")
    end
    for f in defined
        haskey(seen, f) || push!(out, "$(nameof(f)): a rule's predicate in $(basename(file)) that no row of the table names")
    end
    return out
end

# the methods of `root` and its submodules whose lowered code calls one of `checks`: check => ["name at file:line"]
@quarantine pin"precedent(julia: base/reflection.jl:1062 bodyfunction)" "a method's lowered body is read for the functions it calls, as Julia's reflection reads a keyword method's lowered body for the body function it calls (precedent(julia: base/reflection.jl:1062 bodyfunction))" Base.uncompressed_ast function spec_check_callers(root::Module, checks::Vector{Function})::IdDict{Function,Vector{String}}
    local out = IdDict{Function,Vector{String}}(f => String[] for f in checks)
    Base.visit(Core.methodtable) do m
        (m isa Method && _within(m.module, root) && isdefined(m, :source)) || return
        local code = Base.uncompressed_ast(m).code
        local walk(x) = if x isa Expr
            if x.head === :call && !isempty(x.args)
                local f = _binding(code, x.args[1])
                f isa Function && haskey(out, f) && push!(out[f], "$(m.name) at $(m.file):$(m.line)")
            end
            foreach(walk, x.args)
        end
        foreach(walk, code)
    end
    return out
end

"""
    check_spec_validation(mod) -> Int

The check of the spec's validation table (C7, K7.2): `SPEC_VALIDATION`'s faults (`spec_table_faults`), its
checks' callers read in `mod.WasmBuilder`. Throws a `ConstructionViolation` listing them.

precedent(rust: wasmparser's `Validator`, one method per section owning its rules). Julia differs: the
table is a NamedTuple, and the load reads each rule's one check and the builder's calls of it.
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/module.dart:85 ModuleBuilder.forceBuild" "the spec's rules dart's builder leaves to the engine (pkg/wasm_builder/lib/src/builder/module.dart:85 ModuleBuilder.forceBuild), checked as one table when the package loads; Julia differs: the table, its checks and their callers are read by reflection" Base.names function check_spec_validation(mod::Module)::Int
    local file = joinpath(@__DIR__, "spec_validation.jl")
    local defined = Function[]
    for n in names(mod; all = true)
        startswith(string(n), "spec_") && isdefined(mod, n) || continue
        local f = getglobal(mod, n)
        f isa Function && n !== :spec_table_faults && n !== :spec_check_callers &&
            any(m -> normpath(string(m.file)) == normpath(file), methods(f)) && push!(defined, f)
    end
    local checks = Function[row.check for row in SPEC_VALIDATION]
    local out = spec_table_faults(SPEC_VALIDATION, file, defined, spec_check_callers(mod.WasmBuilder, checks))
    isempty(out) || throw(ConstructionViolation("SPEC_VALIDATION", join(out, "; ")))
    return 0
end

# checked when every definition exists (src/WasmTarget.jl)
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the spec table's assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics (pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints); Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads" Base.Val construction_check(::Val{:SPEC_VALIDATION})::Int =
    check_spec_validation(@__MODULE__)
