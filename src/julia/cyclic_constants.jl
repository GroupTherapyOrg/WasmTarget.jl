# General Tarjan-SCC cyclic heap constant serialization (dev/MARCH.md 2.2, formal(dev/formal/TarjanCyclicConstant.tla) Complete, NoEarlyRead, Valid, Ends).
#
# Replaces the acyclic-only restriction in `ConstantCreator.ensureConstant` for arbitrary strongly connected
# components of Julia heap constants: mutable structs (with nullable or non-nullable back-edges), mutable
# `Memory`/`Array`/`Vector`/`Dict`/`IdDict`/`Set` backing arrays (`WasmArrayLiteral`), runtime-written structs,
# and immutable structs / `Tuple` / `NamedTuple` / `MemoryRef` embedded inside cycles.
#
# precedent(julia: src/staticdata.c:1485 jl_write_values — object-graph serialization over cyclic heaps).

@quarantine pin"julia/src/staticdata.c:1485 jl_write_values" "a single outgoing field or array-element edge of a cyclic constant node, recording WasmGC mutability, placeholder readiness, and target index in the SCC (formal(dev/formal/TarjanCyclicConstant.tla) Complete, NoEarlyRead, Valid, Ends)" WasmTarget.NirConst struct CyclicEdge
    owner_idx::Int
    edge_pos::Int
    field_idx::Int
    is_array_elem::Bool
    wasm_mutable::Bool
    nullable::Bool
    non_cyclic_dummy::Bool
    slot_type::WasmBuilder.IR.ValueType
    target_const::NirConst
    target_idx::Int
end

@quarantine pin"julia/src/staticdata.c:1485 jl_write_values" "one member object of a nontrivial cyclic constant SCC: a struct/record or a mutable WasmArrayLiteral backing a Memory, with its Wasm type and outgoing edges (formal(dev/formal/TarjanCyclicConstant.tla) Complete, NoEarlyRead, Valid, Ends)" WasmTarget.NirConst struct CyclicSccNode
    constant::NirConst
    is_array::Bool
    is_record::Bool
    wasm_type::WasmBuilder.IR.RefType
    struct_type::Union{WasmBuilder.IR.StructType,Nothing}
    array_type::Union{WasmBuilder.IR.ArrayType,Nothing}
    class_info::Union{Dart2Wasm.ClassInfo,Nothing}
    image_slot::Union{Int32,Nothing}
    edges::Vector{CyclicEdge}
    info_ref::Base.RefValue{Union{Dart2Wasm.ConstantInfo,Nothing}}
end

@quarantine pin"julia/src/staticdata.c:1485 jl_write_values" "a strongly connected component of cyclic Julia constants sharing one lazy WasmGC initializer function that allocates in topological order, closes mutable edges, and atomically publishes all member globals (formal(dev/formal/TarjanCyclicConstant.tla) Complete, NoEarlyRead, Valid, Ends)" WasmTarget.CyclicSccNode struct CyclicSccGroup
    id::Int
    nodes::Vector{CyclicSccNode}
    alloc_order::Vector{Int}
    closing_edges::Vector{CyclicEdge}
    closing_keys::Set{Tuple{Int,Int}}
    external_children::Vector{Dart2Wasm.ConstantInfo}
    defined::Base.RefValue{Bool}
end

@quarantine pin"julia/src/staticdata.c:1485 jl_write_values" "map a NirConst to its ConstantCreator.ensureConstant identity key (StringObject for String, NirConst for mutable/isbits/Symbol/Type/WasmArrayLiteral, HeldStrings for immutable composites that may hold distinct String objects)" Base.ismutable function _cyclic_key(constant::NirConst)::Union{NirConst,Dart2Wasm.StringObject,Dart2Wasm.HeldStrings}
    local value = constant.c.val
    if value isa String
        return Dart2Wasm.StringObject(value)
    elseif ismutable(value) || isbits(value) || value isa Symbol || value isa Type || value isa WasmArrayLiteral
        return constant
    else
        return Dart2Wasm.HeldStrings(constant)
    end
end

@quarantine pin"julia/src/staticdata.c:1485 jl_write_values" "look up a NirConst in constants.constant_info using ConstantCreator.ensureConstant key discipline" Base.get function _cyclic_get_info(constants::Dart2Wasm.Constants, constant::NirConst)::Union{Dart2Wasm.ConstantInfo,Nothing}
    return get(constants.constant_info, _cyclic_key(constant), nothing)
end

@quarantine pin"julia/src/staticdata.c:1485 jl_write_values" "store a NirConst ConstantInfo in constants.constant_info using ConstantCreator.ensureConstant key discipline" WasmTarget.NirConst function _cyclic_set_info!(constants::Dart2Wasm.Constants, constant::NirConst, info::Dart2Wasm.ConstantInfo)::Nothing
    constants.constant_info[_cyclic_key(constant)] = info
    return nothing
end

@quarantine pin"julia/src/staticdata.c:1485 jl_write_values" "O(1) fast filter excluding primitives, isbits values, strings, symbols, modules, types, and isbits-element arrays/memories that can never participate in a reference cycle" Base.isbits function _can_be_in_cycle(@nospecialize(v))::Bool
    v === nothing && return false
    isbits(v) && return false
    (v isa String || v isa Symbol || v isa Module || v isa Type || v isa ConstDataPointer) && return false
    (v isa Array || v isa GenericMemory) && isbitstype(eltype(v)) && return false
    (v isa Core.Binding || v isa Core.GlobalRef) && return false
    return true
end

@quarantine pin"julia/src/staticdata.c:1485 jl_write_values" "whether a non-nullable WasmGC RefType can be given a dummy placeholder during Phase 1 allocation and overwritten in Phase 2 before publication" Base.get function _slot_has_non_cyclic_dummy(translator::Dart2Wasm.Translator, slot_type::WasmBuilder.IR.ValueType)::Bool
    slot_type isa WasmBuilder.IR.RefType || return false
    slot_type.nullable && return false
    local ht = slot_type.heap_type
    if ht isa WasmBuilder.IR.StructType
        local ci = get(translator.class_for_heap_type, ht, nothing)
        ci === nothing && return false
        return !Dart2Wasm.is_cyclic(ci)
    elseif ht isa WasmBuilder.IR.ArrayType
        return true
    end
    return false
end

@quarantine pin"julia/src/staticdata.c:1485 jl_write_values" "extract outgoing NirConst field/element values of a composite constant using the exact same live-memory and field rules as visitInstanceConstant/visitRecordConstant" Base.getfield function _cyclic_children(translator::Dart2Wasm.Translator, statics::CompileStatics, array_cache::Dict{Tuple{Union{NirConst,Dart2Wasm.StringObject,Dart2Wasm.HeldStrings},String},WasmArrayLiteral}, constant::NirConst, at::String)::Vector{NirConst}
    local v = constant.c.val
    if v isa WasmArrayLiteral
        return NirConst[e for e in v.entries]
    elseif (v isa Tuple || v isa NamedTuple)
        local fields = class_instance_fields(typeof(v), at)
        return NirConst[NirConst(Core.Const(getfield(v, f.index))) for f in fields]
    end
    local cls = typeof(v)
    register_constant_class(translator, cls) && return NirConst[]
    constant_unmade(translator, cls) === nothing || return NirConst[]
    haskey(translator.class_info, cls) || return NirConst[]

    local out = NirConst[]
    local key_object = v isa GenericMemory ? memory_constant_object(statics, v) : v
    local key_ckey = _cyclic_key(NirConst(Core.Const(key_object)))
    for field in class_instance_fields(cls, at)
        local fv = if field.index == 0 && cls === Core.SimpleVector
            local arr = get!(array_cache, (key_ckey, field.name)) do
                Dart2Wasm.make_array_of(translator.constants[], eltype(cls), NirConst[NirConst(Core.Const(x)) for x in v]; mutable_ = false).c.val::WasmArrayLiteral
            end
            arr
        elseif field.index == 0 && cls <: GenericMemory && (field.name == "data#owner" || field.name == "data#root")
            nothing
        elseif field.index == 0 && cls <: GenericMemory
            local storage = field.type isa DataType && field.type <: WasmArray ? field.type.parameters[1] : nothing
            storage === nothing && continue
            if field.name == "data"
                get!(array_cache, (key_ckey, field.name)) do
                    Dart2Wasm.make_array_of(translator.constants[], storage,
                        NirConst[NirConst(Core.Const(isassigned(v, k) ? v[k] : nothing)) for k in eachindex(v)];
                        owner = ConstantOwner(key_object, field.name)).c.val::WasmArrayLiteral
                end
            else
                nothing
            end
        elseif cls <: GenericMemoryRef && field.name == "ptr_or_offset"
            nothing
        elseif cls === BigInt && field.index != 0
            nothing
        elseif cls === BigFloat && field.index != 0
            bigfloat_constant_limbs(statics, v)
        elseif cls === Core.TypeName && Symbol(field.name) in TYPENAME_MASKS
            typename_mask(statics, v, Symbol(field.name))
        elseif (local owner_of = memory_owner(v, field.name)) !== nothing
            owner_of(statics, v, field.name, at)
        elseif field.index != 0 && (cls, Symbol(field.name)) in REMADE_POINTER_FIELDS
            fieldtype(cls, field.index)(C_NULL)
        elseif field.index != 0 && (cls, Symbol(field.name)) in TRIM_RESET_FIELDS
            nothing
        elseif field.index != 0 && isdefined(v, field.index)
            local held = image_field(v, field.index)
            if cls === Core.TypeName && Symbol(field.name) in TYPENAME_CACHES && held isa Core.SimpleVector
                nothing
            else
                held
            end
        else
            nothing
        end
        _can_be_in_cycle(fv) && push!(out, NirConst(Core.Const(fv)))
    end
    return out
end

"""
    _plan_scc_order(nodes) -> Tuple{Vector{Int}, Vector{CyclicEdge}, Set{Tuple{Int,Int}}}

Compute a valid topological allocation order and closing edge set for a cyclic SCC,
implementing `dev/formal/TarjanCyclicConstant.tla` (`Complete`, `NoEarlyRead`, `Valid`, `Ends`).

Tier 1 closes only WasmGC-mutable nullable in-SCC edges (zero dummy allocations).
Tier 2 (only if Tier 1 leaves a cycle) also closes WasmGC-mutable non-nullable non-cyclic edges.
If a cycle remains with no closable mutable edge, returns an empty `alloc_order` so the caller
rejects with full constant provenance.
"""
@quarantine pin"julia/src/staticdata.c:1485 jl_write_values" "topological allocation order and feedback closing edge set over a cyclic constant SCC (formal(dev/formal/TarjanCyclicConstant.tla) Complete, NoEarlyRead, Valid, Ends)" Base.push! function _plan_scc_order(nodes::Vector{CyclicSccNode})::Tuple{Vector{Int},Vector{CyclicEdge},Set{Tuple{Int,Int}}}
    local n = length(nodes)
    local function try_kahn(close_keys::Set{Tuple{Int,Int}})::Vector{Int}
        local indeg = zeros(Int, n)
        local dependents = [Int[] for _ in 1:n]
        for u in 1:n
            for e in nodes[u].edges
                e.target_idx == 0 && continue
                (u, e.edge_pos) in close_keys && continue
                # Non-closing edge u -> target requires target allocated before u
                indeg[u] += 1
                push!(dependents[e.target_idx], u)
            end
        end
        local queue = Int[i for i in 1:n if indeg[i] == 0]
        local order = Int[]
        local qhead = 1
        while qhead <= length(queue)
            local cur = queue[qhead]
            qhead += 1
            push!(order, cur)
            for dep in dependents[cur]
                indeg[dep] -= 1
                if indeg[dep] == 0
                    push!(queue, dep)
                end
            end
        end
        return order
    end

    # Tier 1: close WasmGC-mutable nullable in-SCC edges (zero dummy values)
    local close_keys = Set{Tuple{Int,Int}}()
    local closing_edges = CyclicEdge[]
    for u in 1:n
        for e in nodes[u].edges
            if e.target_idx != 0 && e.wasm_mutable && e.nullable
                push!(close_keys, (u, e.edge_pos))
                push!(closing_edges, e)
            end
        end
    end
    local order = try_kahn(close_keys)
    length(order) == n && return (order, closing_edges, close_keys)

    # Tier 2: also allow WasmGC-mutable non-nullable non-cyclic dummy-initializable edges
    for u in 1:n
        for e in nodes[u].edges
            if e.target_idx != 0 && e.wasm_mutable && !e.nullable && e.non_cyclic_dummy && !((u, e.edge_pos) in close_keys)
                push!(close_keys, (u, e.edge_pos))
                push!(closing_edges, e)
            end
        end
    end
    order = try_kahn(close_keys)
    return (order, closing_edges, close_keys)
end

@quarantine pin"julia/src/staticdata.c:1485 jl_write_values" "materialize a nontrivial cyclic SCC into ConstantInfo entries sharing one atomic lazy WasmGC initializer (formal(dev/formal/TarjanCyclicConstant.tla) Complete, NoEarlyRead, Valid, Ends)" Base.getfield function _build_cyclic_scc!(creator::Dart2Wasm.ConstantCreator, comp::Vector{NirConst}, array_cache::Dict{Tuple{Union{NirConst,Dart2Wasm.StringObject,Dart2Wasm.HeldStrings},String},WasmArrayLiteral}, at::String)::Nothing
    local constants = creator.constants
    local translator = constants.translator::Dart2Wasm.Translator
    local accessor = constants._constant_accessor[]
    local statics = accessor.statics
    local n = length(comp)
    local node_idx = Dict{Union{NirConst,Dart2Wasm.StringObject,Dart2Wasm.HeldStrings},Int}()
    for i in 1:n
        node_idx[_cyclic_key(comp[i])] = i
    end

    local nodes = CyclicSccNode[]
    local external_seen = Base.IdSet{Dart2Wasm.ConstantInfo}()
    local external_children = Dart2Wasm.ConstantInfo[]
    local function add_external(sub::Union{Dart2Wasm.ConstantInfo,Nothing})::Nothing
        if sub !== nothing && !(sub in external_seen)
            push!(external_seen, sub)
            push!(external_children, sub)
        end
        return nothing
    end

    for i in 1:n
        local c = comp[i]
        local v = c.c.val
        if v isa WasmArrayLiteral
            local array_type = Dart2Wasm.array_type_for_dart_type(translator, v.element_type; mutable_ = v.mutable)
            local field_type = array_type.element_type[].type
            local elem_slot = WasmBuilder.unpacked(field_type)
            local is_nullable = elem_slot isa WasmBuilder.IR.RefType && elem_slot.nullable
            local has_dummy = _slot_has_non_cyclic_dummy(translator, elem_slot)
            local edges = CyclicEdge[]
            for (k, elem) in enumerate(v.entries)
                local tidx = get(node_idx, _cyclic_key(elem), 0)
                if tidx == 0
                    add_external(Dart2Wasm.ensure_constant(creator, elem))
                end
                push!(edges, CyclicEdge(i, k, k, true, v.mutable, is_nullable, has_dummy, elem_slot, elem, tidx))
            end
            push!(nodes, CyclicSccNode(c, true, false, WasmBuilder.IR.RefType_def(array_type; nullable = false),
                                       nothing, array_type, nothing, nothing, edges, Ref{Union{Dart2Wasm.ConstantInfo,Nothing}}(nothing)))
        elseif (v isa Tuple || v isa NamedTuple)
            local rinfo = Dart2Wasm.get_record_class_info(translator, typeof(v))
            Dart2Wasm.record_class_allocation(translator.functions[], rinfo._class_id)
            local fields = class_instance_fields(typeof(v), at)
            local edges = CyclicEdge[]
            for (epos, f) in enumerate(fields)
                local fidx = translator.field_index[f]
                local slot = WasmBuilder.unpacked(rinfo.struct_.fields[fidx + 1].type)
                local target_c = NirConst(Core.Const(getfield(v, f.index)))
                local tidx = get(node_idx, _cyclic_key(target_c), 0)
                if tidx == 0
                    add_external(Dart2Wasm.ensure_constant(creator, target_c))
                end
                push!(edges, CyclicEdge(i, epos, fidx, false, false, false, false, slot, target_c, tidx))
            end
            push!(nodes, CyclicSccNode(c, false, true, rinfo.non_nullable_type,
                                       rinfo.struct_, nothing, rinfo, nothing, edges, Ref{Union{Dart2Wasm.ConstantInfo,Nothing}}(nothing)))
        else
            local cls = typeof(v)
            local unmade = constant_unmade(translator, cls)
            unmade === nothing || reject!(unmade, at)
            local cinfo = get(translator.class_info, cls, nothing)
            cinfo === nothing && reject!(Internal("$at: cyclic constant class $cls has no class info"), at)
            Dart2Wasm.record_class_allocation(translator.functions[], cinfo._class_id)

            local owner_flags = Dict{ClassField,ClassField}()
            for field in class_instance_fields(cls, at)
                local flag = class_is_set_field(field)
                flag === nothing || (owner_flags[flag] = field)
            end
            local key_object = v isa GenericMemory ? memory_constant_object(statics, v) : v
            local key_ckey = _cyclic_key(NirConst(Core.Const(key_object)))

            if cls <: GenericMemory
                if !any(entry -> entry[1] === v, values(statics.live_memories))
                    haskey(statics.live_memories, v) &&
                        reject!(ProgramError("$at: a Memory constant held whole and by an owner that defines part of it: one constant cannot hold both"), at)
                    Dart2Wasm._unowned_memory(v, at)
                    push!(statics.whole_memories, v)
                end
            end

            local first_field = isprimitivetype(cls) ? Dart2Wasm.FieldIndex_box_value() : Dart2Wasm.FieldIndex_object_field_base()
            local field_count = length(cinfo.struct_.fields)
            local field_by_idx = Dict{Int,ClassField}()
            for field in class_instance_fields(cls, at)
                field_by_idx[translator.field_index[field]] = field
            end

            local edges = CyclicEdge[]
            local epos = 0
            for fidx in first_field:(field_count - 1)
                local field = get(field_by_idx, fidx, nothing)
                field === nothing && reject!(Internal("$at: cyclic constant $cls missing field at index $fidx"), at)
                epos += 1
                local fv = if field.index == 0 && cls === Core.SimpleVector
                    get!(array_cache, (key_ckey, field.name)) do
                        Dart2Wasm.make_array_of(constants, eltype(cls), NirConst[NirConst(Core.Const(x)) for x in v]; mutable_ = false).c.val::WasmArrayLiteral
                    end
                elseif field.index == 0 && cls <: GenericMemory && (field.name == "data#owner" || field.name == "data#root")
                    nothing
                elseif field.index == 0 && cls <: GenericMemory
                    local storage = field.type isa DataType && field.type <: WasmArray ? field.type.parameters[1] :
                        reject!(Internal("$at: Memory field $(field.name) is no wasm array"), at)
                    if field.name == "data"
                        get!(array_cache, (key_ckey, field.name)) do
                            Dart2Wasm.make_array_of(constants, storage,
                                NirConst[NirConst(Core.Const(isassigned(v, k) ? v[k] : nothing)) for k in eachindex(v)];
                                owner = ConstantOwner(key_object, field.name)).c.val::WasmArrayLiteral
                        end
                    elseif field.name == "data#isSet"
                        Dart2Wasm.make_array_of(constants, storage, NirConst[NirConst(Core.Const(Int32(isassigned(v, k)))) for k in eachindex(v)];
                            owner = ConstantOwner(key_object, field.name)).c.val
                    else
                        reject!(Internal("$at: unknown Memory field $(field.name)"), at)
                    end
                elseif cls <: GenericMemoryRef && field.name == "ptr_or_offset"
                    Base.memoryrefoffset(v) - 1
                elseif cls === BigInt && field.index != 0
                    bigint_constant_field(statics, v, field.index, at)
                elseif cls === BigFloat && field.index != 0
                    bigfloat_constant_limbs(statics, v)
                elseif cls === Core.TypeName && Symbol(field.name) in TYPENAME_MASKS
                    typename_mask(statics, v, Symbol(field.name))
                elseif (local owner_of = memory_owner(v, field.name)) !== nothing
                    owner_of(statics, v, field.name, at)
                elseif field.index != 0 && (cls, Symbol(field.name)) in REMADE_POINTER_FIELDS
                    fieldtype(cls, field.index)(C_NULL)
                elseif field.index != 0 && (cls, Symbol(field.name)) in TRIM_RESET_FIELDS
                    nothing
                elseif field.index == 0 && haskey(owner_flags, field)
                    isdefined(v, owner_flags[field].index)
                elseif field.index != 0 && isdefined(v, field.index)
                    local held = image_field(v, field.index)
                    cls === Core.TypeName && Symbol(field.name) in TYPENAME_CACHES && held isa Core.SimpleVector &&
                        (held = typename_cache_pruned(Base.IdSet{DataType}(e for e in Dart2Wasm.type_value_entries(translator) if e !== nothing), v, Symbol(field.name)))
                    held isa field.type ||
                        reject!(Unquarantined("src/julia/cyclic_constants.jl: field $(field.name) of cyclic $cls constant holds $(typeof(held)), outside $(field.type)"), at)
                    held
                else
                    field_may_be_null(cls, field.index) ||
                        reject!(Internal("$at: cyclic constant $cls field $(field.name) is #undef where field_may_be_null is false"), at)
                    nothing
                end
                local target_c = NirConst(Core.Const(fv))
                local tidx = get(node_idx, _cyclic_key(target_c), 0)
                if tidx == 0
                    add_external(Dart2Wasm.ensure_constant(creator, target_c))
                end
                local wfield = cinfo.struct_.fields[fidx + 1]
                local slot = WasmBuilder.unpacked(wfield.type)
                local is_mut = wfield.mutable
                local is_null = slot isa WasmBuilder.IR.RefType && slot.nullable
                local has_dummy = _slot_has_non_cyclic_dummy(translator, slot)
                push!(edges, CyclicEdge(i, epos, fidx, false, is_mut, is_null, has_dummy, slot, target_c, tidx))
            end

            local img = isprimitivetype(cls) ? nothing : image_slot!(statics, translator.component, key_object, at)
            push!(nodes, CyclicSccNode(c, false, false, cinfo.non_nullable_type,
                                       cinfo.struct_, nothing, cinfo, img, edges, Ref{Union{Dart2Wasm.ConstantInfo,Nothing}}(nothing)))
        end
    end

    local alloc_order, closing_edges, closing_keys = _plan_scc_order(nodes)
    if length(alloc_order) < n
        local remaining = String[julia_text(typeof(nodes[i].constant.c.val)) for i in 1:n if !(i in alloc_order)]
        reject!(Unquarantined("src/julia/cyclic_constants.jl: cyclic constant SCC contains an unclosable cycle with no WasmGC-mutable closing edge: [$(join(remaining, " -> "))]"), at)
    end
    for e in closing_edges
        if !e.nullable && e.slot_type isa WasmBuilder.IR.RefType
            add_external(Dart2Wasm.ensure_constant(creator, Dart2Wasm._get_dummy_value_constant(constants, e.slot_type.heap_type)))
        end
    end

    statics.next_global_id[] += 1
    local scc = CyclicSccGroup(statics.next_global_id[], nodes, alloc_order, closing_edges, closing_keys, external_children, Ref(false))

    local function definer(acc::Dart2Wasm._ConstantAccessor, target_module::Union{Nothing,WasmBuilder.ModuleBuilder}, deferred_uses::Union{Nothing,LinkedHashSet{WasmBuilder.ModuleBuilder}}, info::Dart2Wasm.ConstantInfo)::Dart2Wasm.ConstantDefinition
        return _define_scc_group(acc, target_module, deferred_uses, scc, info)
    end

    for i in 1:n
        local node = nodes[i]
        local info = Dart2Wasm.create_constant(creator, node.constant, external_children, node.wasm_type,
            function (_::Dart2Wasm.ConstantInfo, _::WasmBuilder.InstructionsBuilder, _::Bool)
                reject!(Internal("src/julia/cyclic_constants.jl: cyclic SCC constant generator called directly instead of through shared SCC initializer"), at)
            end; can_be_eager = false)
        node.info_ref[] = info
        _cyclic_set_info!(constants, node.constant, info)
        statics.cyclic_scc_definers[_cyclic_key(node.constant)] = definer
    end
    return nothing
end

@quarantine pin"julia/src/staticdata.c:1485 jl_write_values" "emit one shared lazy WasmGC initializer for a cyclic SCC (Phase 1 topological alloc, Phase 2 close mutable edges, Phase 3 atomic publish of all member globals; formal(dev/formal/TarjanCyclicConstant.tla) Complete, NoEarlyRead, Valid, Ends)" Base.length function _define_scc_group(accessor::Dart2Wasm._ConstantAccessor, target_module::Union{Nothing,WasmBuilder.ModuleBuilder}, deferred_uses::Union{Nothing,LinkedHashSet{WasmBuilder.ModuleBuilder}}, scc::CyclicSccGroup, requested::Dart2Wasm.ConstantInfo)::Dart2Wasm.ConstantDefinition
    local translator = accessor.translator::Dart2Wasm.Translator
    local constants = translator.constants[]
    if !scc.defined[]
        local mod = target_module !== nothing ? target_module : Dart2Wasm.main_module(translator)
        local n = length(scc.nodes)
        local globals = Vector{WasmBuilder.GlobalBuilder}(undef, n)
        for i in 1:n
            local info_i = scc.nodes[i].info_ref[]::Dart2Wasm.ConstantInfo
            local gname = Dart2Wasm._constant_name(accessor, info_i.constant)
            globals[i] = Dart2Wasm._create_lazy_global(accessor, mod, gname, info_i)
        end

        # Shared initializer function: void -> void, atomically initializes and publishes all members
        local scc_fn_type = WasmBuilder.define_function(mod.types[], WasmBuilder.IR.ValueType[], WasmBuilder.IR.ValueType[])
        local scc_init_fn = WasmBuilder.define(mod.functions[], scc_fn_type, "scc#$(scc.id) (lazy cyclic group init)")
        local b = WasmBuilder.body(scc_init_fn)

        local locals = Vector{WasmBuilder.IR.Local}(undef, n)
        for i in 1:n
            locals[i] = WasmBuilder.add_local(b, scc.nodes[i].wasm_type)
        end

        local function emit_edge_value(e::CyclicEdge)::Nothing
            if (e.owner_idx, e.edge_pos) in scc.closing_keys
                if e.nullable
                    local rt = e.slot_type::WasmBuilder.IR.RefType
                    WasmBuilder.ref_null(b, WasmBuilder.bottom_type(rt.heap_type))
                else
                    Dart2Wasm.instantiate_dummy_value_constant(constants, b, e.slot_type)
                end
            elseif e.target_idx != 0
                WasmBuilder.local_get(b, locals[e.target_idx])
                Dart2Wasm.convert_type(translator, b, locals[e.target_idx].type, e.slot_type)
            else
                Dart2Wasm.instantiate_constant(constants, b, e.target_const, e.slot_type)
            end
            return nothing
        end

        # Idempotency guard: if globals[1] is already initialized, skip re-allocation so identity & mutations survive
        WasmBuilder.global_get(b, globals[1])
        WasmBuilder.ref_is_null(b)
        WasmBuilder.if_(b)

        # Phase 1: Topological allocation of all SCC members into locals (NoEarlyRead: no globals written yet)
        for idx in scc.alloc_order
            local node = scc.nodes[idx]
            if node.is_array
                local atype = node.array_type::WasmBuilder.IR.ArrayType
                local len = length(node.edges)
                if len <= Dart2Wasm.max_array_new_fixed_length()
                    for e in node.edges
                        emit_edge_value(e)
                    end
                    WasmBuilder.array_new_fixed(b, atype, len)
                    WasmBuilder.local_set(b, locals[idx])
                else
                    atype.element_type[].mutable || reject!(Unquarantined(
                        "src/julia/cyclic_constants.jl _define_scc_group: cyclic immutable array of length $(len) exceeds max_array_new_fixed_length ($(Dart2Wasm.max_array_new_fixed_length()))"),
                        "src/julia/cyclic_constants.jl _define_scc_group")
                    WasmBuilder.i32_const(b, len)
                    WasmBuilder.array_new_default(b, atype)
                    WasmBuilder.local_set(b, locals[idx])
                    for e in node.edges
                        (e.owner_idx, e.edge_pos) in scc.closing_keys && continue
                        e.target_idx == 0 && e.target_const.c.val === nothing && continue
                        WasmBuilder.local_get(b, locals[idx])
                        WasmBuilder.i32_const(b, e.field_idx - 1)
                        emit_edge_value(e)
                        WasmBuilder.array_set(b, atype)
                    end
                end
            else
                local cinfo = node.class_info::Dart2Wasm.ClassInfo
                local stype = node.struct_type::WasmBuilder.IR.StructType
                if node.is_record
                    Dart2Wasm.push_object_header_fields(b, translator, cinfo)
                elseif node.image_slot === nothing
                    Dart2Wasm.push_object_header_fields(b, translator, cinfo)
                else
                    Dart2Wasm.push_object_header_fields(b, translator, cinfo, Int(node.image_slot))
                end
                for e in node.edges
                    emit_edge_value(e)
                end
                WasmBuilder.struct_new(b, stype)
                WasmBuilder.local_set(b, locals[idx])
            end
        end

        # Phase 2: Close all closing mutable edges (struct.set / array.set)
        for e in scc.closing_edges
            local owner_node = scc.nodes[e.owner_idx]
            WasmBuilder.local_get(b, locals[e.owner_idx])
            if e.is_array_elem
                WasmBuilder.i32_const(b, e.field_idx - 1)
                WasmBuilder.local_get(b, locals[e.target_idx])
                Dart2Wasm.convert_type(translator, b, locals[e.target_idx].type, e.slot_type)
                WasmBuilder.array_set(b, owner_node.array_type::WasmBuilder.IR.ArrayType)
            else
                WasmBuilder.local_get(b, locals[e.target_idx])
                Dart2Wasm.convert_type(translator, b, locals[e.target_idx].type, e.slot_type)
                WasmBuilder.struct_set(b, owner_node.struct_type::WasmBuilder.IR.StructType, e.field_idx)
            end
        end

        # Phase 3: Atomic publication of all SCC member globals (Complete + NoEarlyRead)
        for i in 1:n
            WasmBuilder.local_get(b, locals[i])
            WasmBuilder.global_set(b, globals[i])
        end
        WasmBuilder.var"end"(b)
        WasmBuilder.var"end"(b)

        # Create per-member lazy getter wrappers delegating to scc_init_fn
        for i in 1:n
            local info_i = scc.nodes[i].info_ref[]::Dart2Wasm.ConstantInfo
            local gname = Dart2Wasm._constant_name(accessor, info_i.constant)
            local getter_type = WasmBuilder.define_function(mod.types[], WasmBuilder.IR.ValueType[], WasmBuilder.IR.ValueType[info_i.type])
            local getter_fn = WasmBuilder.define(mod.functions[], getter_type, "$gname (scc#$(scc.id) getter)")
            local gb = WasmBuilder.body(getter_fn)
            WasmBuilder.call(gb, scc_init_fn)
            WasmBuilder.global_get(gb, globals[i])
            WasmBuilder.ref_as_non_null(gb)
            WasmBuilder.var"end"(gb)
            Dart2Wasm.set_definition(info_i, Dart2Wasm.GlobalBasedConstantDefinition(globals[i], getter_fn))
        end
        scc.defined[] = true
    end
    return requested._definition::Dart2Wasm.ConstantDefinition
end

"""
    ensure_cyclic_scc_constant(creator, constant) -> Union{Dart2Wasm.ConstantInfo, Nothing}

Run Tarjan's SCC discovery over the reachable unbuilt non-isbits constant graph from `constant`.
Any nontrivial SCCs discovered are materialized bottom-up into lazy SCC constant groups;
acyclic nodes are memoized in `statics.cyclic_checked` so subsequent `ensureConstant` calls
take O(1). Returns the `ConstantInfo` of `constant` if it belonged to an SCC, else `nothing`.
"""
@quarantine pin"julia/src/staticdata.c:1485 jl_write_values" "Tarjan SCC discovery over reachable Julia heap constants, materializing cyclic SCCs bottom-up and memoizing acyclic subgraphs (formal(dev/formal/TarjanCyclicConstant.tla) Complete, NoEarlyRead, Valid, Ends)" Base.Dict function ensure_cyclic_scc_constant(creator::Dart2Wasm.ConstantCreator, constant::NirConst)::Union{Dart2Wasm.ConstantInfo,Nothing}
    local v = constant.c.val
    _can_be_in_cycle(v) || return nothing
    local constants = creator.constants
    local statics = constants._constant_accessor[].statics
    _cyclic_key(constant) in statics.cyclic_checked && return nothing
    local translator = constants.translator::Dart2Wasm.Translator
    local at = "src/julia/cyclic_constants.jl ensure_cyclic_scc_constant"

    local array_cache = Dict{Tuple{Union{NirConst,Dart2Wasm.StringObject,Dart2Wasm.HeldStrings},String},WasmArrayLiteral}()
    local index_map = Dict{Union{NirConst,Dart2Wasm.StringObject,Dart2Wasm.HeldStrings},Int}()
    local lowlink = Dict{Union{NirConst,Dart2Wasm.StringObject,Dart2Wasm.HeldStrings},Int}()
    local stack = NirConst[]
    local on_stack = Set{Union{NirConst,Dart2Wasm.StringObject,Dart2Wasm.HeldStrings}}()
    local next_idx = Ref(0)
    local children_map = Dict{Union{NirConst,Dart2Wasm.StringObject,Dart2Wasm.HeldStrings},Vector{NirConst}}()

    local function strongconnect(u::NirConst)::Nothing
        local uk = _cyclic_key(u)
        next_idx[] += 1
        local idx = next_idx[]
        index_map[uk] = idx
        lowlink[uk] = idx
        push!(stack, u)
        push!(on_stack, uk)

        local kids = _cyclic_children(translator, statics, array_cache, u, at)
        children_map[uk] = kids
        for w in kids
            (_cyclic_get_info(constants, w) !== nothing) && continue
            local wk = _cyclic_key(w)
            wk in statics.cyclic_checked && continue
            if !haskey(index_map, wk)
                strongconnect(w)
                lowlink[uk] = min(lowlink[uk], lowlink[wk])
            elseif wk in on_stack
                lowlink[uk] = min(lowlink[uk], index_map[wk])
            end
        end

        if lowlink[uk] == index_map[uk]
            local comp = NirConst[]
            while true
                local w = pop!(stack)
                local wk = _cyclic_key(w)
                delete!(on_stack, wk)
                push!(comp, w)
                wk == uk && break
            end
            local is_nontrivial = length(comp) > 1 || any(w -> _cyclic_key(w) == uk, children_map[uk])
            if is_nontrivial
                _build_cyclic_scc!(creator, comp, array_cache, at)
            else
                push!(statics.cyclic_checked, uk)
            end
        end
        return nothing
    end

    strongconnect(constant)
    return _cyclic_get_info(constants, constant)
end

@quarantine pin"julia/src/staticdata.c:1485 jl_write_values" "if `info` belongs to a cyclic constant SCC, define its shared lazy group initializer and return its ConstantDefinition; otherwise return nothing" Base.get function define_cyclic_scc_in_module(accessor::Dart2Wasm._ConstantAccessor, target_module::Union{Nothing,WasmBuilder.ModuleBuilder}, deferred_uses::Union{Nothing,LinkedHashSet{WasmBuilder.ModuleBuilder}}, info::Dart2Wasm.ConstantInfo)::Union{Dart2Wasm.ConstantDefinition,Nothing}
    info.constant isa NirConst || return nothing
    local definer = get(accessor.statics.cyclic_scc_definers, _cyclic_key(info.constant), nothing)
    definer === nothing && return nothing
    return definer(accessor, target_module, deferred_uses, info)::Dart2Wasm.ConstantDefinition
end
