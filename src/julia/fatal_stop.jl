# How a gap reported at run time (src/intrinsics.jl's fatal arm) says where it is and why. A module has many such places, one for
# each case a pointer access or a table does not hold, and their texts repeat each other: where, a statement's inline chain, is
# one text for all of its cases, and why is one text for every statement of a kind. Each text lies once among the constants' bytes
# (as src/intrinsics.jl's type_text keeps a type's), and one function of the module joins the two and prints the line, so a place costs
# four numbers and a call.

"""The code of a module's one function that prints a gap's report: where it is, then why, each text a start and a length."""
@quarantine pin"dart2wasm/lib/types.dart:1074 AsCheckerCodeGenerator" "dart's as checker is one function a type, called where the check is written; a gap's report is one function a module, dart's own errors being thrown by its runtime" Dart2Wasm.CodeGenerator struct FatalStopCodeGenerator <: Dart2Wasm.CodeGenerator
    translator::Dart2Wasm.KernelNodes
end
@quarantine pin"dart2wasm/lib/types.dart:1094 AsCheckerCodeGenerator.generate" "the function of a module's gap reports: a String of the two texts, printed as dart's debugRuntimePrint prints" Dart2Wasm.generate function Dart2Wasm.generate(self::FatalStopCodeGenerator, b::WasmBuilder.InstructionsBuilder,
        param_locals::Vector{WasmBuilder.IR.Local}, return_label::Union{Nothing,WasmBuilder.Label})::Nothing
    local t = self.translator
    local segment = Dart2Wasm.byte_segment(t.constants[], b.module_builder)
    local array_type = Dart2Wasm.array_type_for_dart_type(t, WasmI8; mutable_ = true)
    local text = WasmBuilder.add_local(b, WasmBuilder.IR.RefType_def(array_type; nullable = false))
    WasmBuilder.local_get(b, param_locals[2])
    WasmBuilder.local_get(b, param_locals[4])
    WasmBuilder.i32_add(b)
    WasmBuilder.array_new_default(b, array_type)
    WasmBuilder.local_set(b, text)
    for part in 0:1
        WasmBuilder.local_get(b, text)
        part == 0 ? WasmBuilder.i32_const(b, 0) : WasmBuilder.local_get(b, param_locals[2])
        WasmBuilder.local_get(b, param_locals[2 * part + 1])
        WasmBuilder.local_get(b, param_locals[2 * part + 2])
        WasmBuilder.array_new_data(b, array_type, segment)
        WasmBuilder.i32_const(b, 0)
        WasmBuilder.local_get(b, param_locals[2 * part + 2])
        WasmBuilder.array_copy(b, array_type, array_type)
    end
    local info = t.class_info[String]
    Dart2Wasm.push_object_header_fields(b, t, info)
    WasmBuilder.local_get(b, text)
    WasmBuilder.struct_new(b, info.struct_)
    local print_function = Dart2Wasm.get_function(t.functions[], Dart2Wasm.print_to_console(t))
    Dart2Wasm.convert_type(t, b, info.non_nullable_type, print_function.type.inputs[1])
    Dart2Wasm.call_function(t, print_function, b)
    WasmBuilder.var"end"(b)
    return nothing
end

"""
    fatal_stop(translator, b, text) -> Nothing

Print the report `text`, `WasmTarget rejects <where>: <why>`, at run time.
"""
@quarantine pin"dart2wasm/lib/code_generator.dart:3390 AstCodeGenerator.debugRuntimePrint" "dart's debugRuntimePrint instantiates its message where it is printed; a gap's report is two texts kept once a module" Base.findfirst function fatal_stop(t::Dart2Wasm.KernelNodes, b::WasmBuilder.InstructionsBuilder, text::String)::Nothing
    local m = b.module_builder
    local rtt = t.types[].rtt[]
    local segment = Dart2Wasm.byte_segment(t.constants[], m)
    # an inlined call is placed by its file's path, one of the machine that compiles: the module names the file alone, as a log
    # record does (src/patch/logging.jl source_file_name)
    text = replace(text, r"(?<= at )(?:[A-Za-z]:|~)?[/\\][^:\n]*[/\\]" => "")
    local cut = findfirst("]: ", text)
    local n = cut === nothing ? 0 : last(cut)
    for part in (text[1:n], text[nextind(text, n):end])
        haskey(rtt.type_text_starts, part) ||
            (rtt.type_text_starts[part] = length(segment); WasmBuilder.append(segment, Vector{UInt8}(codeunits(part))))
        WasmBuilder.i32_const(b, Int(rtt.type_text_starts[part]))
        WasmBuilder.i32_const(b, ncodeunits(part))
    end
    local f = get!(rtt.fatal_stops, m) do
        local i32 = WasmBuilder.IR.NumType_i32
        local made = WasmBuilder.define(m.functions[], WasmBuilder.define_function(Dart2Wasm.types_builder(t),
            WasmBuilder.IR.ValueType[i32, i32, i32, i32], WasmBuilder.IR.ValueType[]), "WasmTarget: report a gap")
        Dart2Wasm.add(t.compilation_queue[], Dart2Wasm.CompilationTask(made, FatalStopCodeGenerator(t)))
        made
    end
    Dart2Wasm.call_function(t, f, b)
    return nothing
end
