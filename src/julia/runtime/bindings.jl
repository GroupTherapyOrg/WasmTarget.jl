# Julia's module-binding queries at run time: jl_is_const (julia/src/module.c:1800), jl_is_binding_deprecated (:1853) and
# jl_boundp (:1468, Julia's isdefinedglobal builtin, julia/src/builtins.c:1353 jl_f_isdefinedglobal), each Julia's answer
# for a (module, name) pair at the program's world. Julia's image keeps each module's bindings, pruned to what the image
# reaches (julia/src/staticdata.c:2694 jl_prune_module_bindings), and its runtime answers a query from the module it
# holds. A WasmTarget module holds no Module's bindings; its closed world has one world, so a pair's answers are fixed:
# the module binding table, one function made after every body is compiled (module_binding_answers), answers each pair
# of every Module constant by every Symbol constant the module holds with the facts the compiling process reads at the
# program's world (src/julia/nir.jl NirBinding's one constructor, the one reader of a binding's facts), and a pair outside it ends the
# program at the fatal arm, located, never "no binding" (D9: native Julia answers from the whole module). dart has no
# counterpart: a dart program reflects on no top-level binding at run time.

# the answers' bits: a pair's jl_is_const, jl_is_binding_deprecated and jl_boundp(m, s, 1) (isdefinedglobal)
@quarantine pin"julia/src/module.c:1800 jl_is_const" "a pair's jl_is_const answer, one bit of the module binding table's" Core.UInt32 const BINDING_IS_CONST = UInt32(1)
@quarantine pin"julia/src/module.c:1853 jl_is_binding_deprecated" "a pair's jl_is_binding_deprecated answer, one bit of the module binding table's" Core.UInt32 const BINDING_DEPRECATED = UInt32(2)
@quarantine pin"julia/src/module.c:1468 jl_boundp" "a pair's jl_boundp(m, s, 1) answer, Julia's isdefinedglobal, one bit of the module binding table's" Core.UInt32 const BINDING_DEFINED = UInt32(4)
@quarantine pin"julia/src/module.c:1524 jl_get_module_binding" "whether the module holds a binding for the pair (jl_get_module_binding(m, s, 0) not NULL), one bit of the module binding table's" Core.UInt32 const BINDING_EXISTS = UInt32(8)
@quarantine pin"julia/src/module.c:1524 jl_get_module_binding" "whether the pair's Binding is an entry of the table, every class of its object graph numbered (dev/formal/BindingEntries.tla), one bit of the module binding table's" Core.UInt32 const BINDING_ENTRY = UInt32(16)

"""
    binding_answers(b) -> UInt32

A binding's answers as the module binding table holds them, its facts at the program's world (NirBinding: `constant`,
`deprecated`, `defined`), each one bit.
"""
@quarantine pin"julia/src/module.c:1800 jl_is_const" "the facts the compiling process reads for a pair at the program's world (NirBinding), each query's answer a bit" Core.UInt32 binding_answers(b)::UInt32 =
    (b.constant ? BINDING_IS_CONST : 0x00000000) | (b.deprecated ? BINDING_DEPRECATED : 0x00000000) | (b.defined ? BINDING_DEFINED : 0x00000000)

"""
    module_binding_answers(m, s) -> UInt32

The answers of Julia's binding queries for the pair (m, s), the module binding table's entry (binding_answers' bits).
The intrinsifier lowers a call to a call of the table's one function, made once every constant is (src/intrinsics.jl),
and a pair outside the table to the fatal arm; natively no table exists, so the body raises.
"""
@quarantine pin"julia/src/staticdata.c:2694 jl_prune_module_bindings" "Julia's image keeps a module's bindings, pruned to what it reaches, and its runtime answers a query from them; a WasmTarget module holds the answers of each pair of its Module and Symbol constants at the program's world in one function" Core.UInt32 @noinline module_binding_answers(m::Module, s::Symbol)::UInt32 =
    _wasm_only(UInt32)

@quarantine pin"julia/src/module.c:1800 jl_is_const" "Julia's runtime answers whether a binding is constant at the task's world; the closed world's one world answers it from the module binding table" Base.Cint jl_is_const(m::Module, s::Symbol)::Cint =
    Cint(module_binding_answers(m, s) & BINDING_IS_CONST != 0x00000000)

@quarantine pin"julia/src/module.c:1853 jl_is_binding_deprecated" "Julia's runtime answers whether a binding is deprecated at the task's world; the closed world's one world answers it from the module binding table" Base.Cint jl_is_binding_deprecated(m::Module, s::Symbol)::Cint =
    Cint(module_binding_answers(m, s) & BINDING_DEPRECATED != 0x00000000)

# Julia's isdefinedglobal(m, s), jl_f_isdefinedglobal's jl_boundp(m, s, 1) (julia/src/builtins.c:1353, :1383)
@quarantine pin"julia/src/builtins.c:1353 jl_f_isdefinedglobal" "Julia's isdefinedglobal builtin answers jl_boundp(m, s, 1) at the task's world; the closed world's one world answers it from the module binding table" Core.Bool jl_f_isdefinedglobal(m::Module, s::Symbol)::Bool =
    module_binding_answers(m, s) & BINDING_DEFINED != 0x00000000

"""
    module_binding_table(translator, at) -> FunctionBuilder

The module binding table's one function, `(Module, Symbol) -> i32`: defined at its first call, its body made by a linking
action once every body is compiled (_make_module_binding_table), as dart2wasm outputs its whole-program tables after code
generation and its linking actions (translator.dart:544-553).
"""
@quarantine pin"dart2wasm/lib/translator.dart:524 Translator.translate" "dart2wasm outputs its whole-program tables after code generation (dispatchTable.output(), translator.dart:550); the module binding table's body is made in a linking action once every body is compiled, its pairs the final constants" Base.push! function module_binding_table(t, at::String)::WasmBuilder.FunctionBuilder
    local statics = t.constants[]._constant_accessor[].statics
    local made = statics.binding_table[]
    made === nothing || return made
    statics.binding_table_made[] && reject!(Internal("src/julia/runtime/bindings.jl module_binding_table: a call of the module binding table made after its body"), at)
    local inputs = WasmBuilder.IR.ValueType[WasmBuilder.with_nullability(Dart2Wasm.translate_type(t, Module), false),
                                            WasmBuilder.with_nullability(Dart2Wasm.translate_type(t, Symbol), false)]
    local fn = WasmBuilder.define(Dart2Wasm.main_module(t).functions[],
        WasmBuilder.define_function(Dart2Wasm.types_builder(t), inputs, WasmBuilder.IR.ValueType[WasmBuilder.IR.NumType_i32]), "module binding table")
    statics.binding_table[] = fn
    push!(t.linking_actions, () -> _make_module_binding_table(t, fn))
    return fn
end

"""
    _make_module_binding_table(translator, fn)

The table's body: for every Module constant and every Symbol constant the module holds (its constants once every body is
compiled, each order its full name's), the pair's answers at the program's world (binding_answers of
src/julia/nir.jl's NirBinding constructor, the one reader of a binding's facts), compared by identity, as Julia's runtime looks a
binding up by its module and its interned name (julia/src/module.c:1524 jl_get_module_binding); -1 past every pair.
After it no Module or Symbol constant is made (ensureConstant refuses one, Internal).
formal(dev/formal/ModuleBindingTable.tla): Sound, Answered
"""
@quarantine pin"julia/src/module.c:1524 jl_get_module_binding" "Julia's runtime finds a binding by its module and interned name; the table compares the pair against each pair of the module's constants by identity" Core.GlobalRef function _make_module_binding_table(t, fn)::Nothing
    local statics = t.constants[]._constant_accessor[].statics
    statics.binding_table_made[] = true
    local consts = t.constants[]
    local vals = Any[k.c.val for k in keys(consts.constant_info) if k isa NirConst]
    local mods = sort!(Module[v for v in vals if v isa Module]; by = m -> join(fullname(m), "."))
    local syms = sort!(Symbol[v for v in vals if v isa Symbol]; by = String)
    local world = t.component.world
    # each pair's binding as the module holds it, read before NirBinding's GlobalRef, which makes one (julia/src/module.c:1139 jl_module_globalref)
    local objects = statics.binding_object_table[]
    local entries = Dict{Tuple{Module,Symbol},Core.Binding}()
    local answers = Dict{Tuple{Module,Symbol},UInt32}()
    local unset = Dict{Tuple{Module,Symbol},GlobalRef}()
    for m in mods, s in syms
        local p = ccall(:jl_get_module_binding, Ptr{Cvoid}, (Any, Any, Cint), m, s, 0)
        local bits = UInt32(0)
        if p != C_NULL
            bits |= BINDING_EXISTS
            if objects !== nothing
                local B = unsafe_pointer_to_objref(p)::Core.Binding
                # the partition the program's world reads, made where Julia's runtime makes it (module.c:402)
                Base.invoke_in_world(world, () -> ccall(:jl_get_binding_partition, Any, (Any, UInt), B, world))
                if haskey(consts.constant_info, NirConst(Core.Const(B))) || _binding_graph_numbered(t, B)
                    bits |= BINDING_ENTRY
                    entries[(m, s)] = B
                end
            end
        end
        local binding = NirBinding(world, GlobalRef(m, s))
        answers[(m, s)] = bits | binding_answers(binding)
        # a global declared without a value holds one from the program's first assignment of it
        binding.defined || (unset[(m, s)] = nir_owner_ref(world, binding.ref))
    end
    _pair_switch(t, fn, mods, syms, consts) do b, m, s
        WasmBuilder.i32_const(b, Int(answers[(m, s)]))
        if haskey(unset, (m, s))
            static_field_is_set(t, unset[(m, s)], b)
            WasmBuilder.i32_const(b, Int(BINDING_DEFINED))
            WasmBuilder.i32_mul(b)
            WasmBuilder.i32_or(b)
        end
    end
    WasmBuilder.i32_const(WasmBuilder.body(fn), -1)
    WasmBuilder.var"end"(WasmBuilder.body(fn))
    if objects !== nothing
        local ofn = objects
        _pair_switch(t, ofn, mods, syms, consts; only = p -> haskey(entries, p)) do b, m, s
            Dart2Wasm.instantiate_constant(consts, b, NirConst(Core.Const(entries[(m, s)])), t.class_info[Core.Binding].non_nullable_type)
        end
        WasmBuilder.unreachable(WasmBuilder.body(ofn))
        WasmBuilder.var"end"(WasmBuilder.body(ofn))
    end
    return nothing
end


# a table function's switch over the pairs: each Module constant compared by identity, then each Symbol constant, the
# pair's value pushed by `value` and returned (the pairs `only` keeps)
@quarantine pin"julia/src/module.c:1524 jl_get_module_binding" "Julia's runtime finds a binding by its module and interned name; a table function compares the pair against each pair of the module's constants by identity" Core.Module function _pair_switch(value::Function, t, fn, mods::Vector{Module}, syms::Vector{Symbol}, consts; only::Function = _ -> true)::Nothing
    local b = WasmBuilder.body(fn)
    local lm, ls = WasmBuilder.locals(fn)[1], WasmBuilder.locals(fn)[2]
    for m in mods
        any(s -> only((m, s)), syms) || continue
        WasmBuilder.local_get(b, lm)
        Dart2Wasm.instantiate_constant(consts, b, NirConst(Core.Const(m)), lm.type)
        WasmBuilder.ref_eq(b)
        WasmBuilder.if_(b)
        for s in syms
            only((m, s)) || continue
            WasmBuilder.local_get(b, ls)
            Dart2Wasm.instantiate_constant(consts, b, NirConst(Core.Const(s)), ls.type)
            WasmBuilder.ref_eq(b)
            WasmBuilder.if_(b)
            value(b, m, s)
            WasmBuilder.return_(b)
            WasmBuilder.var"end"(b)
        end
        WasmBuilder.var"end"(b)
    end
    return nothing
end

# whether a global the program declares without a value holds one now: its flag, or its reference not null, set by its first assignment
# (_generate_setter). One no code of the program reads or writes has no definition, and never holds one
@quarantine pin"julia/src/module.c:1468 jl_boundp" "whether a global has a value as the program runs, which Julia's runtime reads in its binding; a WasmTarget module keeps it as dart keeps whether a static field is initialized" Base.get function static_field_is_set(t, field::GlobalRef, b)::Nothing
    local definition = get(t.dart_globals[]._definitions, field, nothing)
    if definition === nothing
        WasmBuilder.i32_const(b, 0)
    elseif definition.initialized_flag !== nothing
        Dart2Wasm.read_global(t.globals[], b, definition.initialized_flag)
    else
        read(definition, t, b)
        WasmBuilder.ref_is_null(b)
        WasmBuilder.i32_eqz(b)
    end
    return nothing
end

"""
    module_binding_object_table(translator, at) -> FunctionBuilder

The table's second function, `(Module, Symbol) -> (ref Core.Binding)`, the pair's Binding constant (src/constants.jl builds
it with its GlobalRef, allocate-then-set) for each entry (BINDING_ENTRY): defined at its first call, before the table's
body, which makes both (_make_module_binding_table).
"""
@quarantine pin"dart2wasm/lib/translator.dart:524 Translator.translate" "dart2wasm outputs its whole-program tables after code generation (translator.dart:550); the table's Binding entries are made with its answers once every body is compiled" Core.Binding function module_binding_object_table(t, at::String)::WasmBuilder.FunctionBuilder
    local statics = t.constants[]._constant_accessor[].statics
    local made = statics.binding_object_table[]
    made === nothing || return made
    module_binding_table(t, at)   # the answers, which make both bodies
    statics.binding_table_made[] && reject!(Internal("src/julia/runtime/bindings.jl module_binding_object_table: a call of the table's Binding entries made after its body"), at)
    local inputs = WasmBuilder.IR.ValueType[WasmBuilder.with_nullability(Dart2Wasm.translate_type(t, Module), false),
                                            WasmBuilder.with_nullability(Dart2Wasm.translate_type(t, Symbol), false)]
    local fn = WasmBuilder.define(Dart2Wasm.main_module(t).functions[],
        WasmBuilder.define_function(Dart2Wasm.types_builder(t), inputs, WasmBuilder.IR.ValueType[t.class_info[Core.Binding].non_nullable_type]), "module binding table (bindings)")
    statics.binding_object_table[] = fn
    return fn
end

# the names a type holds: its variables', and those that are its parameters
@quarantine pin"julia/src/staticdata.c:2694 jl_prune_module_bindings" "a type constant brings the names of its variables" Core.TypeVar function type_variables(@nospecialize(T))::Vector{Symbol}
    T isa UnionAll && return push!(type_variables(T.body), T.var.name)
    T isa TypeVar && return Symbol[T.name]
    T isa Union && return append!(type_variables(T.a), type_variables(T.b))
    T isa Core.TypeofVararg && return isdefined(T, :T) ? type_variables(T.T) : Symbol[]
    # a named tuple's names are a parameter, a tuple of them
    T isa Symbol && return Symbol[T]
    return T isa Union{DataType,Tuple} ? reduce(append!, Any[type_variables(p) for p in (T isa Tuple ? T : T.parameters)]; init = Symbol[]) : Symbol[]
end

"""
    _binding_graph_numbered(translator, B) -> Bool

Whether the Binding B's object graph, which its constant brings (its GlobalRef, its partitions, each partition's
restriction value, a backedges field Julia's trimmed image resets aside), holds only classes the closed world numbered and
constants a link-time constant may read: every struct of a class with class info, every Module and Symbol already a
constant (the table's pairs; none is made after the table, ensureConstant), every type value one whose constant the
closed world makes; and the program reads no object's identity (its image ids are a table made before). Else the pair's
binding query ends at the fatal arm (the lead's ruling, 2026-11-26).
formal(dev/formal/BindingEntries.tla): NoUnnumbered, AnsweredNumbered
"""
@quarantine pin"julia/src/staticdata.c:2694 jl_prune_module_bindings" "Julia's image keeps the bindings it reaches with their object graph; a link-time constant brings no class the closed world did not number, so a Binding enters the table only where its graph is numbered" Core.isdefined function _binding_graph_numbered(t, B::Core.Binding)::Bool
    local statics = t.constants[]._constant_accessor[].statics
    statics.reads_identity[] === true && return false
    local consts = t.constants[]
    local seen = Base.IdSet{Any}()
    local stack = Any[B]
    while !isempty(stack)
        local x = pop!(stack)
        x in seen && continue
        push!(seen, x)
        if x isa Union{Module,Symbol}
            haskey(consts.constant_info, NirConst(Core.Const(x))) || return false
        elseif x isa Type
            type_value_unmade(t, x) === nothing || return false
            # a DataType's constant is its class's, which the closed world numbered or not (Constants._makeInterfaceTypeConstant)
            x isa DataType && !haskey(t.class_id_numbering[].class_ids, x) && return false
            x isa Union && push!(stack, x.a, x.b)
            # a type's variables bring their names
            append!(stack, type_variables(x))
        elseif isbitstype(typeof(x))
            haskey(t.class_info, typeof(x)) || return false
        else
            local T = typeof(x)
            T isa DataType && isstructtype(T) && haskey(t.class_info, T) || return false
            for i in 1:nfields(x)
                (T, fieldname(T, i)) in TRIM_RESET_FIELDS && continue
                isdefined(x, i) && push!(stack, getfield(x, i))
            end
        end
    end
    return true
end

"""
    module_binding_object(m, s) -> Core.Binding

The pair's Binding, the module binding table's entry: the intrinsifier lowers a call to the table's answers, the fatal
arm where the module holds no binding for the pair (one Julia's runtime would make at run time, julia/src/module.c:1524
jl_get_module_binding's alloc) or where its Binding is no entry (its graph holds a class the closed world did not
number), else the table's Binding (module_binding_object_table); natively no table exists, so the body raises.
"""
@quarantine pin"julia/src/module.c:1524 jl_get_module_binding" "Julia's runtime finds or makes a module's binding; the closed world's module answers a pair's Binding from its table, the fatal arm where it holds none" Core.Binding @noinline module_binding_object(m::Module, s::Symbol)::Core.Binding =
    _wasm_only(Core.Binding)

@quarantine pin"julia/src/module.c:1524 jl_get_module_binding" "Julia's runtime finds a module's binding, making it where alloc asks and none is held; the closed world's module answers it from the table, which makes none at run time" Core.Binding jl_get_module_binding(m::Module, s::Symbol, alloc::Cint)::Core.Binding =
    module_binding_object(m, s)

# whether the table holds the pair's Binding object: the intrinsifier lowers a call to the table's answers, no for a pair outside it
@quarantine pin"julia/src/module.c:1524 jl_get_module_binding" "Julia's runtime looks a pair up in the module; the closed world's module asks its table whether it holds the pair's Binding" Core.Bool @noinline module_binding_held(m::Module, s::Symbol)::Bool =
    _wasm_only(Bool)

# the bindings made as the program runs, each held once so that a pair's GlobalRef is one object: a list, newest first, and the one
# cell that holds it, none before the first
@quarantine pin"julia/src/module.c:1524 jl_get_module_binding" "Julia's module keeps the bindings made for its names; a WasmTarget module keeps those its table does not hold" Core.GlobalRef struct MadeBinding
    globalref::GlobalRef
    before::Union{Nothing,MadeBinding}
end
@quarantine pin"julia/src/module.c:1524 jl_get_module_binding" "the cell of the bindings a module made" Core.Nothing mutable struct MadeBindings
    last::Union{Nothing,MadeBinding}
end
@quarantine pin"julia/src/module.c:1524 jl_get_module_binding" "no binding is made before the program runs" Core.nothing const made_bindings = MadeBindings(nothing)

# new_binding: the GlobalRef of a Binding with no value and no partitions. Julia's Binding also holds its GlobalRef, a const field
# only C sets after the object is made; this one's is never set, and a read of it raises UndefRefError
@eval begin
@quarantine pin"julia/src/module.c:769 new_binding" "a new binding's GlobalRef, the binding empty" Core.GlobalRef function new_binding(m::Module, s::Symbol)::GlobalRef
    local b = $(Expr(:new, Core.Binding))
    return $(Expr(:new, Core.GlobalRef, :m, :s, :b))
end
end

@quarantine pin"julia/src/module.c:1137 jl_module_globalref" "Julia's runtime answers the GlobalRef of a module's binding, made where the module holds none; the closed world's module reads it from the table's Binding, and makes one, kept, for a pair the table does not hold" Core.GlobalRef function jl_module_globalref(m::Module, s::Symbol)::GlobalRef
    module_binding_held(m, s) && return module_binding_object(m, s).globalref
    local at = made_bindings.last
    while at !== nothing
        at.globalref.mod === m && at.globalref.name === s && return at.globalref
        at = at.before
    end
    local made = new_binding(m, s)
    made_bindings.last = MadeBinding(made, made_bindings.last)
    return made
end

"""
    jl_get_binding_partition(b, world) -> Core.BindingPartition

The binding's partition covering `world` (julia/src/module.c:402 jl_get_binding_partition, its walk
jl_get_binding_partition__): the list from the newest, each partition's `next` older, the first whose min_world the
world reaches, answered where its max_world covers the world too. Where none does, Julia's runtime makes one at run time
(jl_implicit_import_resolved), which the closed world's module does not: the fatal arm, located (the table's Binding holds
the partition of the program's world, made in the compiling process before the constant).
"""
@quarantine pin"julia/src/module.c:402 jl_get_binding_partition" "Julia's runtime walks a binding's partitions to the one covering the world, making one where none does; the closed world's module walks them, the fatal arm where none covers it" Core.BindingPartition function jl_get_binding_partition(b::Core.Binding, world::UInt)::Core.BindingPartition
    isdefined(b, :partitions) || binding_partition_gap()
    local p = b.partitions
    while true
        if world >= p.min_world
            world <= p.max_world && return p
            break
        end
        isdefined(p, :next) || break
        # (Julia 1.14 ends the list with its binding)
        local older = p.next
        older isa Core.BindingPartition || break
        p = older
    end
    binding_partition_gap()
end

# the fatal arm of a world no partition of a table's Binding covers: the intrinsifier lowers a call to it (src/intrinsics.jl)
@quarantine pin"julia/src/module.c:381 jl_get_binding_partition_" "Julia's runtime makes a binding's partition for a world none covers; the closed world's module makes none, the fatal arm" Core.Union @noinline binding_partition_gap()::Union{} =
    _wasm_only(Union{})

@quarantine pin"julia/src/julia_internal.h:1015 jl_bpart_get_kind" "a binding partition's kind, its kind word's low four bits" Core.BindingPartition jl_bpart_get_kind(p::Core.BindingPartition)::UInt8 =
    UInt8(p.kind & 0x000000000000000f)

# jl_bpart_get_restriction_value: the partition's restriction, UndefRefError where it holds none (Julia's own getfield
# raises it for an undefined field, as the C's jl_throw(jl_undefref_exception))
@quarantine pin"julia/src/module.c:1015 jl_bpart_get_restriction_value" "a binding partition's restriction value, UndefRefError where it holds none" Core.BindingPartition jl_bpart_get_restriction_value(p::Core.BindingPartition)::Any =
    p.restriction
