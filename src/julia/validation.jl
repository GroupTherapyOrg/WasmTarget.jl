# The builder's validity by construction (dev/CHARTER.md C7, MAP K7.1): every instruction a module holds was
# verified where it was emitted. Two halves. IR.Instructions' one inner constructor takes the builder whose
# emission the list is and refuses any other list (src/wasm_builder/ir/instructions.jl), so no Instructions
# exists that an InstructionsBuilder did not record through its `_add`, after its verifying checks. And each
# concrete instruction type is paired with the member of dart's InstructionsBuilder that adds it, read at the
# pin, whose port must exist and make it: an instruction type with no ported builder member refuses the load.

# the member of dart's InstructionsBuilder that `ir.X` is written in, for each class X the class's body names
# as a construction (`ir.X(`), a tear-off of its constructor (`ir.X.new`) or a static member (`ir.X.i8x16Splat`,
# dart's const instances of V128Instruction): X => [(member, line)]. Members sit at column 2 of the class's
# body, dart's formatter's column; the classes that are no instruction are dropped by the caller
@quarantine pin"pkg/wasm_builder/lib/src/builder/instructions.dart:363 InstructionsBuilder._add" "every member of dart's builder that emits an instruction adds its ir class through one method (pkg/wasm_builder/lib/src/builder/instructions.dart:363 InstructionsBuilder._add); Julia differs: the pairing of each class with its member is read from the pinned class body when the package loads" Base.eachmatch function _dart_builder_adds(lines::Vector{String})::Dict{String,Vector{Tuple{String,Int}}}
    local out = Dict{String,Vector{Tuple{String,Int}}}()
    local start = _class_line(lines, "InstructionsBuilder")
    start == 0 && throw(ConstructionViolation("InstructionsBuilder", "the pinned builder/instructions.dart declares no class InstructionsBuilder"))
    local member_rx = r"^  (?:static\s+|external\s+)*(?:[\w<>?,\[\] .$]+\s+)?(?:get\s+|set\s+)?([A-Za-z_$][\w$]*)\s*(?:<[^()]*>)?\s*(?:\(|=>|\{)"
    local current = nothing
    for i in start+1:length(lines)
        local l = lines[i]
        l == "}" && break
        if startswith(l, "  ") && !startswith(l, "   ")
            local s = lstrip(l)
            if !(isempty(s) || startswith(s, "//") || startswith(s, "/*") || startswith(s, "*") || s[1] in ('}', '@', ')'))
                local m = match(member_rx, l)
                m === nothing || (current = (String(m[1]), i))
            end
        end
        current === nothing && continue
        for x in eachmatch(r"\bir\.([A-Z][\w$]*)\s*(?:\(|\.[a-z_$][\w$]*)", l)
            local v = get!(() -> Tuple{String,Int}[], out, String(x[1]))
            current in v || push!(v, current)
        end
    end
    return out
end

# the instruction classes dart reads back from a module's bytes, each named by `X.deserialize` in
# ir/instruction.dart: a class no builder member adds is one only deserialization makes (dart's CatchAllLegacy)
@quarantine pin"pkg/wasm_builder/lib/src/ir/instruction.dart:87 Instruction.deserialize" "dart makes an instruction its builder never adds only by reading it back (pkg/wasm_builder/lib/src/ir/instruction.dart:87 Instruction.deserialize); Julia differs: the classes it names are read from the pinned file when the package loads" Base.eachmatch function _dart_deserialized(lines::Vector{String})::Set{String}
    local out = Set{String}()
    for l in lines, x in eachmatch(r"\b([A-Z][\w$]*)\.deserialize\s*\(", l)
        push!(out, String(x[1]))
    end
    return out
end

# whether lowered `code` names the type `T` or a constant instance of it, by any operand: a call of its
# constructor, a tear-off passed as an argument, or a const instance read (`IR.V128Instruction_i8x16_splat`),
# each operand resolved to its binding as construction.jl's `_binding` resolves one
@quarantine pin"precedent(julia: base/reflection.jl:1062 bodyfunction)" "a method's lowered body is read for the binding it names, as Julia's reflection reads a keyword method's lowered body for the body function it calls (precedent(julia: base/reflection.jl:1062 bodyfunction))" Core.Expr function _code_names(code::Vector{Any}, T::DataType)::Bool
    local hit(x) = let v = _binding(code, x)
        v === T || v isa T
    end
    local walk(x) = hit(x) || (x isa Expr && any(walk, x.args))
    return any(walk, code)
end

"""
    instruction_pairing_faults(ir, root, adds, deserialized, ports) -> Vector{String}

The pairing of each concrete subtype `T` of `root` that the module `ir` defines with the builder member
that emits it: `adds[nameof(T)]` lists the members of dart's InstructionsBuilder that add `ir.T` (read at
the pin, `_dart_builder_adds`), and `ports[member]` the methods of each member's ported definition. `T` is
paired when one of its members has a port whose lowered code names `T` (`_code_names`). A `T` no dart member
adds is paired only when dart makes it by deserialization alone (`deserialized`, `_dart_deserialized`).
Returns one fault for each `T` that is not paired.

precedent(rust: wasmparser's `VisitOperator` trait, its methods generated by `for_each_operator!`, so an
operator without its validating visitor is a compile error). Julia differs: a type has no required
methods, so the load reads the method table and the pinned builder.
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/instructions.dart:363 InstructionsBuilder._add" "each instruction class is added by the builder member that verifies it, through one method (pkg/wasm_builder/lib/src/builder/instructions.dart:363 InstructionsBuilder._add); Julia differs: a type has no required methods, so each concrete instruction type is paired with its member's port by the method table when the package loads" Base.isconcretetype function instruction_pairing_faults(ir::Module, root::DataType, adds::Dict{String,Vector{Tuple{String,Int}}}, deserialized::Set{String}, ports::Dict{String,Vector{Method}})::Vector{String}
    local out = String[]
    for n in names(ir; all = true)
        isdefined(ir, n) || continue
        local T = getglobal(ir, n)
        (T isa DataType && isconcretetype(T) && T <: root && parentmodule(T) === ir && nameof(T) === n) || continue
        local members = get(adds, string(n), Tuple{String,Int}[])
        if isempty(members)
            string(n) in deserialized ||
                push!(out, "$ir.$n: no member of dart's InstructionsBuilder adds ir.$n, and dart does not read it back by deserialization")
            continue
        end
        local paired = false
        for (member, _) in members, m in get(ports, member, Method[])
            isdefined(m, :source) || continue
            _code_names(Base.uncompressed_ast(m).code, T) && (paired = true; break)
        end
        paired || push!(out, "$ir.$n: no ported body of its builder member$(length(members) == 1 ? "" : "s") " *
                             join(("InstructionsBuilder.$member (builder/instructions.dart:$line)" for (member, line) in members), ", ") * " makes it")
    end
    return out
end

"""
    instruction_builder_ports(mod) -> Dict{String,Vector{Method}}

The ported members of dart's InstructionsBuilder in `mod`: each member's name (dart's, as its `@parity`
anchor writes it) => the methods its definition made, matched to the definition when the package loads
(`_attribute!`). An `@unported` stub is no port.
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/instructions.dart:363 InstructionsBuilder._add" "the members of dart's instruction builder that add their instructions through one method (pkg/wasm_builder/lib/src/builder/instructions.dart:363 InstructionsBuilder._add), each found by the anchor of its port; Julia differs: a port's methods are those its definition's evaluation made, recorded when the package loads" Base.Method function instruction_builder_ports(mod::Module)::Dict{String,Vector{Method}}
    _attribute!(mod)
    local ports = Dict{String,Vector{Method}}()
    for e in REGISTRY
        (e isa ParityEntry && e.ported && _within(e.mod, mod)) || continue
        local a = parse_anchor(e.anchor)
        (a !== nothing && a.pin === :dart && a.unit == "wasm_builder/lib/src/builder/instructions.dart" &&
         startswith(a.symbol, "InstructionsBuilder.")) || continue
        append!(get!(() -> Method[], ports, a.symbol[length("InstructionsBuilder.")+1:end]), e.methods)
    end
    return ports
end

"""
    check_instructions_built(mod, sdk) -> Int

The check of the builder's validity by construction (C7, K7.1). `IR.Instructions` has one constructor
method, and it takes the instruction builder first (`AbstractInstructionsBuilder`, InstructionsBuilder its one
subtype), so every Instructions is a builder's emission; and every concrete `IR.Instruction` type is paired
with its ported builder member (`instruction_pairing_faults`), read at `sdk`, the pinned checkout. Throws a
`ConstructionViolation` listing the faults.

precedent(rust: "parse, don't validate", a type whose one constructor validates; wasmparser's
`VisitOperator`, an operator's validator required by the trait). Julia differs: it has no private
constructor and no required methods, so the constructor checks its list by identity against the builder's
records, and the load checks the constructor table and the pairing.
"""
@quarantine pin"pkg/wasm_builder/lib/src/builder/instructions.dart:276 InstructionsBuilder.forceBuild" "an Instructions is made by its builder's build alone (pkg/wasm_builder/lib/src/builder/instructions.dart:276 InstructionsBuilder.forceBuild), each instruction added by its verifying member; Julia differs: the constructor table and the pairing are checked when the package loads" Base.methods function check_instructions_built(mod::Module, sdk::String)::Int
    local IR = mod.WasmBuilder.IR
    local out = String[]
    local ms = collect(methods(IR.Instructions))
    if length(ms) != 1
        push!(out, "IR.Instructions has $(length(ms)) constructor methods, where its one takes the instruction builder")
    else
        local ps = Base.unwrap_unionall(only(ms).sig).parameters
        (length(ps) >= 2 && ps[2] === mod.AbstractInstructionsBuilder) ||
            push!(out, "IR.Instructions' constructor does not take the instruction builder first")
    end
    local ports = instruction_builder_ports(mod)
    local path(f) = joinpath(sdk, "pkg", "wasm_builder", "lib", "src", f)
    local builder = get!(() -> readlines(path("builder/instructions.dart")), _PIN_LINES, path("builder/instructions.dart"))
    local instruction = get!(() -> readlines(path("ir/instruction.dart")), _PIN_LINES, path("ir/instruction.dart"))
    append!(out, instruction_pairing_faults(IR, IR.Instruction, _dart_builder_adds(builder), _dart_deserialized(instruction), ports))
    empty!(_PIN_LINES)
    isempty(out) || throw(ConstructionViolation("InstructionsBuilder", join(out, "; ")))
    return 0
end

# checked when every definition exists and the pinned checkout is there (src/WasmTarget.jl)
@quarantine pin"pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints" "the instruction builder's assertion, run when the package loads, as dart's analyzer runs each registered lint rule and collects its diagnostics (pkg/analyzer/lib/src/dart/analysis/library_analyzer.dart:400 LibraryAnalyzer._computeLints); Julia differs: one method of construction_check per check, dispatched on its Val tag when the package loads, runs it over WasmTarget's records and the pinned checkout, and the load stops at the first check that fails" Base.Val construction_check(::Val{:InstructionsBuilder})::Int =
    check_instructions_built(@__MODULE__, something(_pin_sdk()))
