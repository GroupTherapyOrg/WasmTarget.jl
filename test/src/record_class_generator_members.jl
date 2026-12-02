# dart2wasm's record class generator (record_class_generator.dart) and the class info collector's record classes
# (class_info.dart:510, :633), where a Julia record has no counterpart (src/record_class_generator.jl,
# src/class_info.jl): the record class dart generates per shape and the members it gives it beside its runtime type.
# A Julia record is a Tuple type, a class of its own with Base's ==, hash and show, or, held open, the record class of
# its arity, laid out as any class. Each definition takes the construct it would generate as a NoCounterpart, which no
# value inhabits, so no call is written; each row of the no-counterpart table it reads names itself.
module RecordClassGeneratorMembersTest

using Test
using WasmTarget

const W = WasmTarget
const D = WasmTarget.Dart2Wasm

@testset "record_class_generator.dart, class_info.dart: a generated record class and its members take a NoCounterpart" begin
    # (definition, the position of its NoCounterpart among its signature's parameters, the function first)
    for (f, k) in ((D.generate_class_for_record_type, 3), (D.visit_record_type, 3), (D._generate_constructor, 3),
                   (D._generate_hash_code, 3), (D._generate_to_string, 3), (D._generate_equals, 3),
                   (D._generate_check_record_type, 3), (D._generate_masqueraded_record_runtime_type, 3),
                   (D._create_struct_for_record_class, 4), (D._generate_record_fields, 3))
        @test only(methods(f)).sig.parameters[k] === W.NoCounterpart
    end
    @test W.NoCounterpart <: Any && fieldtype(W.NoCounterpart, 1) === Union{}
    # each row the definitions read rejects naming itself, Internal
    for row in ("Record", "Record.hashCode", "Record.==", "Record.toString", "Record._checkRecordType", "Record._masqueradedRecordRuntimeType")
        local e = try; W.no_counterpart_rejection(row, "record_class_generator.dart", "record_class_generator"); nothing; catch x; x; end
        @test e isa W.RejectionError && e.rejection isa W.Internal && occursin("the no-counterpart table's $row row, no counterpart", e.rejection.site)
    end
    # _recordRuntimeType, the one member a record class has, is generated: its reference made by the generator
    local g = D._RecordClassGenerator(Dict{D.RecordShape,DataType}())
    local r = D._generate_record_runtime_type(g, D.RecordShape(2, String[]), D._generate_fields(g, D.RecordShape(2, String[])))
    @test r isa W.RecordMemberReference && r.cls === W.TupleRecord{2} && r.member isa W.RecordRuntimeType
end

end
