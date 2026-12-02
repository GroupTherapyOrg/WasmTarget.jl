# The forward declarations the ported wasm_builder needs where its parts point back at their owner
# through concrete classes only: IR.Module, which every function, global, table, memory and tag
# names as its `enclosingModule` (module.dart:12, "the data structures are cyclic"); ModuleBuilder,
# which every part builder names (builder/module.dart:20, "cyclic dependencies"); and
# InstructionsBuilder, whose patch points name the builder of their patch (instructions.dart:4996).
# A cycle through a dart abstract class needs none: that class is the abstract type (BaseFunction,
# Global, DefType, …).

"""
    AbstractModule

The forward declaration of `WasmBuilder.IR.Module`, its one subtype: the type of a part's
`enclosing_module` field, declared before the parts so the Module that holds them can follow
(include_dart refuses two declarations that need each other).

precedent(c: a forward-declared struct, `struct Module;`; ocaml: a signature before its
implementation). Julia's differs: it has no forward declaration, so an abstract type stands for the
struct and its one subtype is checked by reflection when the package loads.
"""
@quarantine pin"wasm_builder/lib/src/ir/module.dart:12 Module" "stands for wasm_builder's Module, which the IR's back-pointers name before it is declared; Julia differs: Julia has no forward struct declaration, so an abstract type stands for the struct and its one subtype is checked by reflection when the package loads" Core.DataType abstract type AbstractModule end

"""
    AbstractModuleBuilder

The forward declaration of `WasmBuilder.ModuleBuilder`, its one subtype, as `AbstractModule` is
IR.Module's: the type of a part builder's `moduleBuilder` field.

precedent(c: a forward-declared struct; ocaml: a signature before its implementation). Julia's
differs: it has no forward declaration, so an abstract type stands for the struct and its one
subtype is checked by reflection when the package loads.
"""
@quarantine pin"wasm_builder/lib/src/builder/module.dart:24 ModuleBuilder" "stands for wasm_builder's ModuleBuilder, which the builders' back-pointers name before it is declared; Julia differs: Julia has no forward struct declaration, so an abstract type stands for the struct and its one subtype is checked by reflection when the package loads" Core.DataType abstract type AbstractModuleBuilder end

"""
    AbstractInstructionsBuilder

The forward declaration of `WasmBuilder.InstructionsBuilder`, its one subtype, as `AbstractModule` is
IR.Module's: the type of a patchable region's `patchBuilder`, which the builder's patch points hold.

precedent(c: a forward-declared struct; ocaml: a signature before its implementation). Julia's
differs: it has no forward declaration, so an abstract type stands for the struct and its one
subtype is checked by reflection when the package loads.
"""
@quarantine pin"wasm_builder/lib/src/builder/instructions.dart:172 InstructionsBuilder" "stands for wasm_builder's InstructionsBuilder, which a patchable region's builder names before it is declared; Julia differs: Julia has no forward struct declaration, so an abstract type stands for the struct and its one subtype is checked by reflection when the package loads" Core.DataType abstract type AbstractInstructionsBuilder end

"""
    check_closed_hierarchy(abstract_, subtypes_, mod) -> Int

An abstract type's closed hierarchy: each of `subtypes_` subtypes `abstract_`, and no other type does among
those bound in every module loaded when the package loads, Main and `mod` (the package, while it loads),
with their submodules; a parametric type is read through its UnionAll, so `X{T}` cannot escape. Throws a
`ConstructionViolation` naming the first other subtype.

precedent(julia: InteractiveUtils.subtypes, which reads every loaded module's bindings the same
way). Julia's differs from a forward-declared struct or a dart class's fixed implementations: an abstract
type stays open to any module, so the check reads them all where the package loads (A45S3).
"""
@quarantine pin"julia/stdlib/InteractiveUtils/src/InteractiveUtils.jl:303 subtypes" "an abstract type's subtypes, found over every loaded module's bindings, as InteractiveUtils' subtypes walks Base.loaded_modules_array; Julia differs: an abstract type stays open to any module, so the check refuses the load unless its subtypes are exactly the ones named" Base.loaded_modules_array function check_closed_hierarchy(abstract_::DataType, subtypes_::Tuple{Vararg{DataType}}, mod::Module)::Int
    local roots = Module[Base.loaded_modules_array(); Main; mod]
    local named = join(string.(subtypes_), ", ")
    for sole in subtypes_
        sole <: abstract_ || throw(ConstructionViolation(string(nameof(abstract_)), "$sole does not subtype it"))
    end
    local seen = Base.IdSet{Module}()
    local walk(m::Module) = begin
        m in seen && return
        push!(seen, m)
        for n in names(m; all = true)
            isdefined(m, n) || continue
            local b = getglobal(m, n)
            if b isa Module
                parentmodule(b) === m && b !== m && walk(b)
            else
                local t = b isa UnionAll ? Base.unwrap_unionall(b) : b
                t isa DataType && t !== abstract_ && !any(s -> t.name === s.name, subtypes_) && t <: abstract_ &&
                    throw(ConstructionViolation(string(nameof(abstract_)), "$m.$n subtypes it, where its subtypes are exactly $named"))
            end
        end
    end
    foreach(walk, roots)
    return 0
end

"""
    check_forward(forward, sole, mod) -> Int

A forward declaration's check: `sole` subtypes `forward`, and no other type does among those bound
in every module loaded when the package loads, Main and `mod` (the package, while it loads), with
their submodules (check_closed_hierarchy, with `sole` the one subtype). Throws a `ConstructionViolation`
naming the first other subtype.
"""
@quarantine pin"julia/stdlib/InteractiveUtils/src/InteractiveUtils.jl:303 subtypes" "a forward declaration's one subtype, found over every loaded module's bindings, as InteractiveUtils' subtypes walks Base.loaded_modules_array; Julia differs: dart's analyzer resolves the one declared class, where an abstract type stays open to any module, so the check refuses the load unless its subtypes are exactly the one struct" WasmTarget.check_closed_hierarchy check_forward(forward::DataType, sole::DataType, mod::Module)::Int =
    check_closed_hierarchy(forward, (sole,), mod)

# checked when every definition exists (src/WasmTarget.jl calls it after include_dart)
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "AbstractModule's assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics; Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, and the load stops at the first check that fails" Base.Val construction_check(::Val{:AbstractModule})::Int = check_forward(AbstractModule, WasmBuilder.IR.Module, @__MODULE__)
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "AbstractModuleBuilder's assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics; Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, and the load stops at the first check that fails" Base.Val construction_check(::Val{:AbstractModuleBuilder})::Int = check_forward(AbstractModuleBuilder, WasmBuilder.ModuleBuilder, @__MODULE__)
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "AbstractInstructionsBuilder's assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics; Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, and the load stops at the first check that fails" Base.Val construction_check(::Val{:AbstractInstructionsBuilder})::Int = check_forward(AbstractInstructionsBuilder, WasmBuilder.InstructionsBuilder, @__MODULE__)

"""
    AbstractClosures

The forward declaration of `Dart2Wasm.Closures`, its one subtype: the type of a Lambda's
`enclosing_member_closures`, declared before Lambda so that Closures, which maps each function to
its Lambda, can follow (closures.dart:1327 and :1440 name each other).

precedent(c: a forward-declared struct; ocaml: a signature before its implementation). Julia's
differs: it has no forward declaration, so an abstract type stands for the struct and its one
subtype is checked by reflection when the package loads.
"""
@quarantine pin"dart2wasm/lib/closures.dart:1440 Closures" "stands for dart2wasm's Closures, which a Lambda's back-pointer names before it is declared; Julia differs: Julia has no forward struct declaration, so an abstract type stands for the struct and its one subtype is checked by reflection when the package loads" Core.DataType abstract type AbstractClosures end

# checked when every definition exists (src/WasmTarget.jl calls it after include_dart)
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "AbstractClosures's assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics; Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, and the load stops at the first check that fails" Base.Val construction_check(::Val{:AbstractClosures})::Int = check_forward(AbstractClosures, Dart2Wasm.Closures, @__MODULE__)

"""
    AbstractLambda

The forward declaration of `Dart2Wasm.Lambda`, its one subtype: the type of a LambdaCallTarget's
`_lambda`, declared before LambdaCallTarget so that Lambda, which holds its call target, can follow
(closures.dart:1327 and code_generator.dart:6217 name each other).

precedent(c: a forward-declared struct; ocaml: a signature before its implementation). Julia's
differs: it has no forward declaration, so an abstract type stands for the struct and its one
subtype is checked by reflection when the package loads.
"""
@quarantine pin"dart2wasm/lib/closures.dart:1327 Lambda" "stands for dart2wasm's Lambda, which a LambdaCallTarget's back-pointer names before it is declared; Julia differs: Julia has no forward struct declaration, so an abstract type stands for the struct and its one subtype is checked by reflection when the package loads" Core.DataType abstract type AbstractLambda end

# checked when every definition exists (src/WasmTarget.jl calls it after include_dart)
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "AbstractLambda's assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics; Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, and the load stops at the first check that fails" Base.Val construction_check(::Val{:AbstractLambda})::Int = check_forward(AbstractLambda, Dart2Wasm.Lambda, @__MODULE__)

"""
    AbstractDispatchTable

The forward declaration of `Dart2Wasm.DispatchTable`, its one subtype: the type of a SelectorInfo's
`dispatch_table`, declared before SelectorInfo so that DispatchTable, which maps each id to its
SelectorInfo, can follow (dispatch_table.dart:30 and :396 name each other).

precedent(c: a forward-declared struct; ocaml: a signature before its implementation). Julia's
differs: it has no forward declaration, so an abstract type stands for the struct and its one
subtype is checked by reflection when the package loads.
"""
@quarantine pin"dart2wasm/lib/dispatch_table.dart:396 DispatchTable" "stands for dart2wasm's DispatchTable, which a SelectorInfo's back-pointer names before it is declared; Julia differs: Julia has no forward struct declaration, so an abstract type stands for the struct and its one subtype is checked by reflection when the package loads" Core.DataType abstract type AbstractDispatchTable end

# checked when every definition exists (src/WasmTarget.jl calls it after include_dart)
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "AbstractDispatchTable's assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics; Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, and the load stops at the first check that fails" Base.Val construction_check(::Val{:AbstractDispatchTable})::Int = check_forward(AbstractDispatchTable, Dart2Wasm.DispatchTable, @__MODULE__)
