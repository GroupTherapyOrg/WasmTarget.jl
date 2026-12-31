# The closed world's calls Julia dispatches at run time, resolved by type flow: which concrete types reach each operand
# (dart's TFA, pkg/vm/lib/transformations/type_flow), the method each combination dispatches to (julia/src/gf.c
# jl_apply_generic), and the call rewritten to Julia's own union split over them (Compiler/src/ssair/inlining.jl
# ir_inline_unionsplit!). A value the analysis cannot follow is never guessed: the calls stay the trim verifier's
# errors, rejected at their statements.

# what a set of types holds: Julia 1.14's type of one type value (`Core.TypeEgal{Int}`) is no `DataType`, as `Type{Int}` is before
@quarantine pin"julia/Compiler/src/typeutils.jl:12 hasuniquerep" "the type of a set's types" Core.DataType const FlowType = @static VERSION < v"1.14-" ? DataType : Type

"""
The types an analysis meets, numbered as it meets them, dart's classId of a TFClass: a set of them is one of numbers, whose union is of
words and not of types.
"""
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:27 TFClass" "the number a set knows a type by, dart's classId; Julia differs: a program lists no types, so each is numbered when it is met" Base.IdDict struct FlowIds
    ids::IdDict{FlowType,Int}
    types::Vector{FlowType}
    # the arrays told apart: each by the number of its type and its own (flow_instance!), and those of each type
    arrays::Dict{Tuple{Int,Int},Int}
    made::Vector{Int}
    of_type::Dict{Int,BitSet}
    FlowIds() = new(IdDict{FlowType,Int}(), FlowType[], Dict{Tuple{Int,Int},Int}(), Int[], Dict{Int,BitSet}())
end
@quarantine pin"julia/base/lock.jl:950 OncePerTask" "the numbers of the analysis under way, each analysis its own (TypeFlow)" Base.OncePerTask const FLOW_IDS = Base.OncePerTask{Base.RefValue{FlowIds}}(() -> Ref(FlowIds()))
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:27 TFClass" "a type's number, given it when it is first met" Base.get function flow_id!(ids::FlowIds, @nospecialize(T))::Int
    local id = get(ids.ids, T, 0)
    id == 0 || return id
    push!(ids.types, T)
    return ids.ids[T] = length(ids.types)
end
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:1195 ConcreteType" "the number of one array of a type, by which a set knows it as it knows a type; dart makes each ConcreteType with its attributes once" Base.get function flow_array!(ids::FlowIds, type::Int, id::Int)::Int
    local known = get(ids.arrays, (type, id), 0)
    known == 0 || return known
    push!(ids.made, id)
    push!(get!(BitSet, ids.of_type, type), length(ids.made))
    return ids.arrays[(type, id)] = length(ids.made)
end

"""
The concrete types that reach a value, dart's SetType, and for each array type among them which arrays (flow_tracked): `made` has a number for
each (flow_array!), or for the 0 of one of that type made nobody knows where. A type put in by itself is of 0, so what does not follow an
array loses which it is and never says a wrong one.
"""
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:564 SetType" "the concrete types that reach a value, dart's SetType; Julia differs: a concrete type is its DataType, so the set is one of types, and an array's elements have types of their own" Base.BitSet mutable struct FlowSet <: AbstractSet{FlowType}
    const ids::FlowIds
    const types::BitSet
    made::Union{Nothing,BitSet}
    FlowSet() = new(FLOW_IDS()[], BitSet(), nothing)
end
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:564 SetType" "how many types a set has" Base.length Base.length(s::FlowSet)::Int = length(s.types)
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:564 SetType" "whether a set has no type" Base.isempty Base.isempty(s::FlowSet)::Bool = isempty(s.types)
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:564 SetType" "whether a set has a type" Base.in Base.in(@nospecialize(T), s::FlowSet)::Bool = get(s.ids.ids, T, 0) in s.types
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:564 SetType" "a set's types, one after another" Base.iterate function Base.iterate(s::FlowSet, state...)::Union{Nothing,Tuple{FlowType,Tuple{UInt64,Int}}}
    local next = iterate(s.types, state...)
    return next === nothing ? nothing : (s.ids.types[next[1]], next[2])
end
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:564 SetType" "a type put in a set, an array's as one made anywhere" Base.push! Base.push!(s::FlowSet, @nospecialize(T))::FlowSet = flow_tracked(T) ? flow_instance!(s, T, 0) : (push!(s.types, flow_id!(s.ids, exact_type(T))); s)
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:564 SetType" "a type taken out of a set" Base.delete! function Base.delete!(s::FlowSet, @nospecialize(T))::FlowSet
    local type = get(s.ids.ids, T, 0)
    delete!(s.types, type)
    s.made === nothing || !haskey(s.ids.of_type, type) || setdiff!(s.made, s.ids.of_type[type])
    return s
end
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:564 SetType" "one set joined into another, dart's SetType.union" Base.union! function Base.union!(s::FlowSet, other::FlowSet)::FlowSet
    # (a set of an analysis within another's is of its own numbers)
    s.ids === other.ids || return foldl((s, T) -> flow_keep!(s, other, T), other; init = s)
    union!(s.types, other.types)
    other.made === nothing || (s.made === nothing ? (s.made = copy(other.made)) : union!(s.made, other.made))
    return s
end
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:564 SetType" "a set like another" Base.copy Base.copy(s::FlowSet)::FlowSet = union!(FlowSet(), s)
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:564 SetType" "the types of a set a test does not hold for taken out" Base.filter! function Base.filter!(f, s::FlowSet)::FlowSet
    for T in collect(s)
        f(T) || delete!(s, T)
    end
    return s
end
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:564 SetType" "the types of a set a test holds for" Base.filter Base.filter(f, s::FlowSet)::FlowSet = filter!(f, copy(s))
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:564 SetType" "a set emptied" Base.empty! Base.empty!(s::FlowSet)::FlowSet = (empty!(s.types); s.made = nothing; s)

# whether objects of a type are told apart by where they are made: an array, its memory and a reference into it, of an element type that names no
# concrete type of its elements, a Ref of such a type, and an object of Base's own that holds one, a table, a view or a closure (WALA's isContainer, the class libraries'
# collections and arrays)
@quarantine pin"julia/base/lock.jl:950 OncePerTask" "each type is asked about once for the task that compiles, never in the package's image" Base.OncePerTask const TRACKED_TYPES =
    Base.OncePerTask{IdDict{DataType,Bool}}(IdDict{DataType,Bool})
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:564 SetType" "the types whose objects hold what their type does not say; Julia differs: dart's arrays are classes of its library, analysed as one" Core.GenericMemory function flow_tracked(@nospecialize(T))::Bool
    T isa DataType && isconcretetype(T) && !(T <: Tuple) || return false
    local array = T.name === Base.typename(Array)
    # (a Ref of any value is a container of one: DataFrames hands each of its functions' arguments on in one)
    T.name === Base.typename(Base.RefValue) && return !flow_known(T.parameters[1])
    if array || T.name === Base.typename(GenericMemory) || T.name === Base.typename(GenericMemoryRef)
        local E = T.parameters[array ? 1 : 2]
        return E isa Type && !flow_known(E)
    end
    isbitstype(T) || T.name.module === Core || Base.moduleroot(T.name.module) !== Base || T <: Type ? (return false) : nothing
    local known = TRACKED_TYPES()
    haskey(known, T) && return known[T]
    # (one that holds its own type is asked about while it is being asked about)
    known[T] = false
    return known[T] = any(flow_tracked, fieldtypes(T))
end
# whether a static type says all a set of its values would: it names their types, and none of these is an array told apart
@quarantine pin"julia/base/runtime_internals.jl:918 isdispatchelem" "whether a static type says all the analysis would of its values" Base.uniontypes flow_settled(@nospecialize(t))::Bool =
    flow_known(t) && (t isa Union ? !any(flow_tracked, Base.uniontypes(t)) : !flow_tracked(t))

# the array `id` of type T put in a set
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:1195 ConcreteType" "a concrete type with what is known of the value beside it, as dart's ConcreteType has its attributes" Base.push! function flow_instance!(s::FlowSet, @nospecialize(T), id::Int)::FlowSet
    local type = flow_id!(s.ids, T)
    push!(s.types, type)
    s.made === nothing && (s.made = BitSet())
    push!(s.made, flow_array!(s.ids, type, id))
    return s
end
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:1195 ConcreteType" "values of one concrete type, with which of its arrays they are" Base.union! function flow_instance!(s::FlowSet, @nospecialize(T), ids::BitSet)::FlowSet
    local type = flow_id!(s.ids, T)
    push!(s.types, type)
    s.made === nothing && (s.made = BitSet())
    union!(s.made, (flow_array!(s.ids, type, id) for id in ids))
    return s
end
# which arrays of type T a set has, 0 alone for a type not told apart
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:1195 ConcreteType" "what is known of the values of one type in a set" Base.get function flow_made(s::FlowSet, @nospecialize(T))::BitSet
    local out = BitSet()
    local type = get(s.ids.ids, T, 0)
    s.made === nothing || !haskey(s.ids.of_type, type) || foreach(n -> push!(out, s.ids.made[n]), intersect(s.made, s.ids.of_type[type]))
    return isempty(out) ? push!(out, 0) : out
end
# type T of one set put in another as it is there; by itself where it is not
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:1195 ConcreteType" "one type of a set, with what is known of its values" Base.push! function flow_keep!(out::FlowSet, from, @nospecialize(T))::FlowSet
    from isa FlowSet && flow_tracked(T) && T in from || return push!(out, T)
    # (by their numbers as they are, in sets of one analysis)
    local type = from.ids.ids[T]
    if out.ids === from.ids && from.made !== nothing && haskey(from.ids.of_type, type)
        local these = intersect(from.made, from.ids.of_type[type])
        if !isempty(these)
            push!(out.types, type)
            out.made === nothing ? (out.made = these) : union!(out.made, these)
            return out
        end
    end
    for id in flow_made(from, T)
        flow_instance!(out, T, id)
    end
    return out
end
# how much a set says, which grows with it
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:564 SetType" "whether a set grew" Base.length flow_size(s::FlowSet)::Int = length(s) + (s.made === nothing ? 0 : length(s.made))

# the set of one type. A vector written of it would be Base.vect's of that type: a method Julia compiles for each, and looks up by comparing it
# with every one before, in a time that doubles with each union of a tuple in a tuple
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:1195 ConcreteType" "a set of one concrete type, dart's ConcreteType, which is a type by itself" Base.push! flow_alone(@nospecialize(T))::FlowSet = push!(FlowSet(), T)

# these types, each once, in their order: told apart as objects, which concrete types are. `==` of two asks jl_subtype both ways, in the same
# doubling time
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:564 SetType" "types told apart by identity, as dart's SetType tells its classes by their ids" Base.IdSet function flow_distinct(types::Vector{Any})::Vector{Any}
    local seen, out = Base.IdSet{Any}(), Any[]
    for T in types
        T in seen || (push!(seen, T); push!(out, T))
    end
    return out
end

"""A type no program has: in a FlowSet, a value the analysis could not follow reached it, dart's UnknownType; `Why` says which."""
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:1736 UnknownType" "the member of a set that stands for any type at all, dart's UnknownType" Core.Symbol struct UnknownFlow{Why}
    UnknownFlow(why::String) = UnknownFlow{Symbol(why)}
end

"""
An array's elements, one slot per element type and array `made` (flow_instance!). That of 0 holds what every array of the element type does, for
a read of one made nobody knows where, and that of -1 what was stored in such a one, which any may be.
"""
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1173 _FieldValue" "the slot of an array's elements; Julia differs: dart's arrays are classes with fields, Julia's a Memory with none" Core.GenericMemory struct MemorySlot
    eltype::Type
    made::Int
    # (read from the type itself: `eltype` of a type only run time knows is a call Julia looks up each time)
    MemorySlot(@nospecialize(M), made::Int = 0) = new(M isa DataType && M.name === Base.typename(GenericMemory) ? M.parameters[2] : eltype(M), made)
    # the same elements', of other arrays
    MemorySlot(slot::MemorySlot, made::Int) = new(slot.eltype, made)
end

"""A concrete type's field, dart's _FieldValue: every object of the type shares the types stored, but an array's memory, which is by array (MemorySlot)."""
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1173 _FieldValue" "the slot of a field, by its owner and index; Julia differs: a tuple's fields have no name" Core.DataType struct FieldSlot
    owner::DataType
    index::Int
    made::Int
    FieldSlot(@nospecialize(owner), index::Int, made::Int = 0) = new(owner, index, made)
end

"""
The slots a read may go through where many arrays reach it (`made`, their numbers): the elements of each, or for an `index` that field. What
they hold together is one set (flow_pool!), so a read of a hundred arrays is not a hundred reads.
"""
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1173 _FieldValue" "a field read of any of several objects; Julia differs: dart's analysis has one value for every object of a class" Base.BitSet struct PooledSlot
    owner::DataType
    index::Int
    made::BitSet
    PooledSlot(@nospecialize(owner), index::Int, made::BitSet) = new(owner, index, made)
end
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1173 _FieldValue" "two reads of the same objects are one" Base.isequal Base.isequal(a::PooledSlot, b::PooledSlot)::Bool = a.owner === b.owner && a.index == b.index && a.made == b.made
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1173 _FieldValue" "two reads of the same objects are one" Base.hash Base.hash(a::PooledSlot, h::UInt)::UInt = hash(a.made, hash(a.index, hash(objectid(a.owner), h)))

"""A body and the context it is walked in (flow_entered), dart's _Invocation: what reads a set."""
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:83 _Invocation" "a body analysed for one of its callers' arguments" Core.CodeInstance mutable struct FlowNode
    const body::Core.CodeInstance
    const context::Int
end

"""Where an array is made, or a method that makes one called: the statement of a body, in the context the body is walked in, and the array's type."""
@quarantine pin"pkg/vm/lib/transformations/type_flow/summary_collector.dart:3156 ConstantAllocationCollector" "the place an object is made; Julia differs: dart's analysis has one value for every object of a class" Core.Method struct FlowSite
    method::Union{Method,Module}
    context::Int
end

"""Every exception the program throws, one slot: what a catch may see."""
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1173 _FieldValue" "the slot of the exceptions thrown; Julia differs: dart's catch reads its variable as any allocated class, Julia's exceptions are what its throws were given" Core.Exception const ThrownSlot = Val{Exception}

"""A global a program may assign, dart's static field: what it holds when the program starts, and every value assigned to it."""
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1173 _FieldValue" "the slot of a global, dart's of a static field, by the module that owns it and its name" Core.Module struct GlobalSlot
    owner::Module
    name::Symbol
    # the binding a module reads (nir_owner_ref): its own display stack, not the compiling session's, and the owner's where it imports one
    function GlobalSlot(world::UInt, g::GlobalRef)
        local read = nir_owner_ref(world, g)
        return new(Base.binding_module(read.mod, read.name), read.name)
    end
end

"""Every value a SimpleVector holds, one slot: Julia's runtime makes one of a type's parameters, its fields' types and their names."""
@quarantine pin"julia/src/julia.h:163 jl_svec_t" "the slot of the elements of the runtime's vectors of values, which declare no element type" Core.SimpleVector const VectorSlot = Val{Core.SimpleVector}

@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1173 _FieldValue" "what holds a set of types: an array's elements, a field, a global, or the exceptions thrown" Core.Union @closed const FlowSlot = Union{MemorySlot,FieldSlot,GlobalSlot,ThrownSlot,VectorSlot}

# the concrete types an entry point's parameters are declared of, and those their fields and elements are: a host passes objects
# of these, whose fields hold what no code of the program shows
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:2008 TypeFlowAnalysis" "the types an entry point is given, dart's addRawCall's; Julia differs: a host's object may come from code outside the program" Core.DataType function flow_given(entries::Vector{Any})::Base.IdSet{DataType}
    local todo = Any[]
    for x in entries
        x isa Core.MethodInstance && append!(todo, (Base.unwrap_unionall(x.specTypes)::DataType).parameters[2:end])
    end
    return flow_reached!(Base.IdSet{DataType}(), todo)
end
# these types and what an object of them holds
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:2008 TypeFlowAnalysis" "the types a host's object holds others of" Base.fieldtypes function flow_reached!(given::Base.IdSet{DataType}, todo::Vector{Any})::Base.IdSet{DataType}
    # the types met of which no object is, a Pair{Kept} or a Tuple{Kept,Any}: one that is holds what they say
    local open = Base.IdSet{Any}()
    while !isempty(todo)
        for T in Base.uniontypes(Base.unwrapva(pop!(todo)))
            if T isa DataType && isconcretetype(T)
                T in given && continue
                push!(given, T)
                T <: GenericMemory ? push!(todo, eltype(T)) : append!(todo, fieldtypes(T))
            elseif T isa TypeVar
                push!(todo, T.ub)
            elseif T isa UnionAll
                push!(todo, Base.unwrap_unionall(T))
            elseif T isa DataType && !(T in open)
                push!(open, T)
                T <: Tuple || T <: NamedTuple ? append!(todo, filter(p -> p isa Union{Type,TypeVar,Core.TypeofVararg}, collect(Any, T.parameters))) :
                    T <: GenericMemory ? push!(todo, T.parameters[2]) : isabstracttype(T) || Base.isType(T) || append!(todo, Base.datatype_fieldtypes(T))
            end
        end
    end
    return given
end

"""
The state of the analysis, grown until nothing changes: the types stored in each slot (dart's _FieldValue), returned
by each method instance and by each open call (an _Invocation's result), and passed to each parameter Julia left
abstract; `blurred`, the owners a write it could not follow may have changed, each with where; `asked`,
the slots, parameters and results read, one nothing visible fills being unknown; `given`, the types of the objects a host
may pass an entry point;
`lengths`, the signatures of the open calls whose method turns on the length of a tuple, one of their arguments;
`lost`, why an open call could not be resolved; `readers`, the bodies each set was read by, dart's dependent invocations,
`stale`, those to walk again since one of theirs grew, dart's pending ones, `whole`, whether every body is, `walked`, those walked
at least once, and `walking`, the one being walked, which reads a set for itself; `unpassed`, the parameters read that no call seen
passes; `apart`, whether a tuple of open values has a type for each combination of theirs whatever their number, and `joined`,
whether one was given a single type instead (flow_tuples); `named`, the types whose parameters' values were read (flow_type_values!);
`bare`, for a set that holds a type value by its kind alone, where the type itself was first lost, `roots`, the same of a value unknown
for want of one, `dropped`, that of the operand being read, and `drops`, those of the operands of the last open call (flow_since);
`instances`, how many bodies each method was reached with, and `general`, the methods past the limit of them, whose calls share one body
from then on (dart's _SelectorApproximation), kept from one attempt at the program to the next;
`takes`, whether a method may take a type as an argument (flow_takes);
`traced`, the types of each statement of the body `tracing` once they were followed whole, with where one was first lost, and `cut`, the
statements met again while being followed, `loops`, the types of those and of what was followed through them, as far as they are known, and
`looping`, whether one of these grew (flow_trace!);
`context`, that of the body being walked (flow_entered), `nodes`, each body's contexts met, `contexts`, those each method instance is entered in,
`merged`, the instances entered in one whatever they are given, `receivers`, the parameter an instance has its context by (flow_receiver),
`gathers`, the varargs methods whose tuple of them is read, `answers`, what inference says each body answers; `operands`, the sets of the last open call's (flow_cases); `sites`, where each array
is made, by its number, `numbers`, those by place, and `objects`, those of the arrays the program's constants hold; `fitting`, what each slot holds of a
declared type, with the size it was found at (flow_fitting); `alive`, the statements of each body, by its context, that may run (flow_alive!);
`entries`, the program's roots, the runtime's ports, and the methods whose address it takes, `called`, the instances a body of `listed` calls, and `entered`, those a
statement that may run does (flow_unreached); `rested`, whether the analysis came to its end; `walks`, how many times a body was walked, in all;
`holders`, the types of Base's wrappers made over a tuple of open type (held_open); `values`, the constants a parameter of a body takes, or (0) it
answers, each as the Val of it, where a type is made of one (flow_values!); `pools`, what the slots of many arrays hold together, and `pooled`,
the pools each set is part of (flow_pool!); `families`, the types of the program a method takes that
is for each of a family of types (flow_family); `matched`, the methods each signature was found to select, and `shares`, which types of each call's
operands share one body, by the numbers of the types: a body is walked for each of its contexts, and most ask the same;
`stopping`, whether a call it cannot resolve ends the program where it is reached (Julia's `--trim=unsafe-warn`) and does not refuse it.
"""
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:2008 TypeFlowAnalysis" "dart's TypeFlowAnalysis holds the values of fields and invocations between passes; Julia differs: its bodies are inferred CodeInfos, whose concrete statement types are the answer already" Core.MethodInstance mutable struct TypeFlow
    world::UInt
    trim_patches::Bool
    slots::Dict{FlowSlot,FlowSet}
    results::Dict{Union{Tuple{Core.MethodInstance,Int},Tuple{Core.CodeInstance,Int,Int}},FlowSet}
    params::Dict{Tuple{Core.MethodInstance,Int,Int},FlowSet}
    asked::Set{Union{Tuple{Core.MethodInstance,Int},Tuple{Core.MethodInstance,Int,Int},FlowSlot}}
    scanned::Base.IdSet{Any}
    reached::Base.IdSet{Core.MethodInstance}
    blurred::Vector{Pair{Type,String}}
    lengths::Base.IdSet{Type}
    lost::Union{Nothing,String}
    changed::Bool
    texts::IdDict{Union{Type,Core.MethodInstance,Method},String}
    given::Base.IdSet{DataType}
    readers::IdDict{FlowSet,Base.IdSet{FlowNode}}
    stale::Base.IdSet{FlowNode}
    whole::Bool
    walked::Base.IdSet{FlowNode}
    walking::Union{Nothing,FlowNode}
    unpassed::Set{Tuple{Core.MethodInstance,Int,Int}}
    apart::Bool
    joined::Bool
    named::Base.IdSet{Any}
    stopping::Bool
    refused::Dict{Int,FlowSet}
    joins::Dict{Int,Vector{DataType}}
    # the bodies that read a field of a tuple of so many elements (flow_from_joins)
    joined_for::Dict{Int,Base.IdSet{FlowNode}}
    bare::IdDict{FlowSet,String}
    roots::Dict{Symbol,String}
    dropped::String
    drops::Vector{String}
    instances::IdDict{Method,Int}
    general::Base.IdSet{Method}
    takes::IdDict{Method,Dict{Int,IdDict{FlowType,Bool}}}
    traced::Dict{Int,Pair{FlowSet,String}}
    tracing::Union{Nothing,Core.CodeInstance}
    cut::BitSet
    loops::Dict{Tuple{Core.CodeInstance,Int},FlowSet}
    looping::Bool
    bodiless::Base.IdSet{Core.MethodInstance}
    context::Int
    nodes::IdDict{Core.CodeInstance,Vector{FlowNode}}
    contexts::IdDict{Core.MethodInstance,Vector{Int}}
    merged::Base.IdSet{Core.MethodInstance}
    receivers::IdDict{Core.MethodInstance,Int}
    gathers::Base.IdSet{Core.MethodInstance}
    callers::IdDict{Core.MethodInstance,Base.IdSet{FlowNode}}
    answers::IdDict{Core.MethodInstance,Type}
    operands::Vector{FlowSet}
    sites::Vector{FlowSite}
    numbers::Dict{Tuple{Core.CodeInstance,Int,Int,Type},Int}
    objects::Dict{UInt,Int}
    widened::Base.IdSet{FlowType}
    fitting::IdDict{FlowSet,IdDict{Type,Pair{Int,FlowSet}}}
    alive::Dict{Tuple{Core.CodeInstance,Int},BitSet}
    entries::Base.IdSet{Union{Core.MethodInstance,Method}}
    listed::Base.IdSet{Core.CodeInstance}
    called::Base.IdSet{Core.MethodInstance}
    entered::Base.IdSet{Core.MethodInstance}
    rested::Bool
    walks::Int
    holders::Base.IdSet{DataType}
    values::Dict{Tuple{Core.MethodInstance,Int},FlowSet}
    pools::Dict{PooledSlot,FlowSet}
    pooled::IdDict{FlowSet,Vector{FlowSet}}
    families::Vector{Pair{Type,FlowSet}}
    matched::IdDict{DataType,Union{Nothing,Vector{Pair{DataType,Core.MethodMatch}}}}
    shares::Dict{Vector{Int},Tuple{Dict{Int,FlowSet},Vector{Vector{FlowType}},Bool}}
    TypeFlow(world::UInt, trim_patches::Bool, entries::Vector{Any}, apart::Bool, stopping::Bool, general::Base.IdSet{Method}) = (FLOW_IDS()[] = FlowIds(); new(world, trim_patches, Dict{FlowSlot,FlowSet}(),
        Dict{Union{Tuple{Core.MethodInstance,Int},Tuple{Core.CodeInstance,Int,Int}},FlowSet}(), Dict{Tuple{Core.MethodInstance,Int,Int},FlowSet}(), Set{Union{Tuple{Core.MethodInstance,Int},Tuple{Core.MethodInstance,Int,Int},FlowSlot}}(), Base.IdSet{Any}(), Base.IdSet{Core.MethodInstance}(), Pair{Type,String}[], Base.IdSet{Type}(), nothing, false, IdDict{Union{Type,Core.MethodInstance,Method},String}(), flow_given(entries),
        IdDict{FlowSet,Base.IdSet{FlowNode}}(), Base.IdSet{FlowNode}(), true, Base.IdSet{FlowNode}(), nothing, Set{Tuple{Core.MethodInstance,Int,Int}}(), apart, false, Base.IdSet{Any}(), stopping, Dict{Int,FlowSet}(), Dict{Int,Vector{DataType}}(), Dict{Int,Base.IdSet{FlowNode}}(),
        IdDict{FlowSet,String}(), Dict{Symbol,String}(), "", String[], IdDict{Method,Int}(), general, IdDict{Method,Dict{Int,IdDict{FlowType,Bool}}}(), Dict{Int,Pair{FlowSet,String}}(), nothing, BitSet(),
        Dict{Tuple{Core.CodeInstance,Int},FlowSet}(), false, Base.IdSet{Core.MethodInstance}(),
        0, IdDict{Core.CodeInstance,Vector{FlowNode}}(), IdDict{Core.MethodInstance,Vector{Int}}(mi => [0] for mi in entries if mi isa Core.MethodInstance), Base.IdSet{Core.MethodInstance}(), IdDict{Core.MethodInstance,Int}(),
        Base.IdSet{Core.MethodInstance}(), IdDict{Core.MethodInstance,Base.IdSet{FlowNode}}(), IdDict{Core.MethodInstance,Type}(), FlowSet[], FlowSite[], Dict{Tuple{Core.CodeInstance,Int,Int,Type},Int}(), Dict{UInt,Int}(), Base.IdSet{FlowType}(), IdDict{FlowSet,IdDict{Type,Pair{Int,FlowSet}}}(),
        Dict{Tuple{Core.CodeInstance,Int},BitSet}(), union!(Base.IdSet{Union{Core.MethodInstance,Method}}(), (mi for mi in entries if mi isa Core.MethodInstance)), Base.IdSet{Core.CodeInstance}(), Base.IdSet{Core.MethodInstance}(), Base.IdSet{Core.MethodInstance}(), false, 0, Base.IdSet{DataType}(),
        Dict{Tuple{Core.MethodInstance,Int},FlowSet}(), Dict{PooledSlot,FlowSet}(), IdDict{FlowSet,Vector{FlowSet}}(), Pair{Type,FlowSet}[],
        IdDict{DataType,Union{Nothing,Vector{Pair{DataType,Core.MethodMatch}}}}(), Dict{Vector{Int},Tuple{Dict{Int,FlowSet},Vector{Vector{FlowType}},Bool}}()))
end

# a set's types in one order, their texts', so that a program compiles to the same module each time; each text is made once
@quarantine pin"pkg/vm/lib/transformations/type_flow/utils.dart:133 isSorted" "a set of types is walked in one order, dart's SetType sorted by class id; Julia differs: a type has no number before its program is known, so its text orders it" Base.sort! function flow_sorted(flow::TypeFlow, set::FlowSet)::Vector{Any}
    return sort!(collect(Any, set); by = T -> flow_name(flow, T))
end

# a type's text, or a method's or its instance's, each made once, and without the aliases Julia looks for in every module's names: for a union it
# intersects each with the whole of it, in a time that doubles with each member
@quarantine pin"julia/base/show.jl:969 _show_type" "a type's text without its aliases" Base.show function flow_name(flow::TypeFlow, @nospecialize(x))::String
    haskey(flow.texts, x) || (flow.texts[x] = sprint(show, x; context = :compact => false))
    return flow.texts[x]
end
# the same for a message, cut where a reader would stop
@quarantine pin"julia/base/show.jl:969 _show_type" "a type's text in a refusal" Base.first function flow_text(flow::TypeFlow, @nospecialize(x))::String
    local text = flow_name(flow, x)
    return length(text) > 400 ? "$(first(text, 400))..." : text
end

# dart's limits (config.dart TFAConfiguration): the invocations of one selector, and here of one call
@quarantine pin"pkg/vm/lib/transformations/type_flow/config.dart:6 TFAConfiguration" "dart's maxInterfaceInvocationsPerSelector, past which it approximates; Julia differs: an approximate call has no body to compile, so past it the call is rejected" Core.Int64 const MAX_CASES_PER_CALL = Core.Int64(1000)
@quarantine pin"pkg/vm/lib/transformations/type_flow/config.dart:6 TFAConfiguration" "a bound of the analysis, dart's TFAConfiguration; Julia differs: types are values, and a method that takes each needs one body for all" Core.Int64 const MAX_TYPES_PER_CASE = Core.Int64(4)
# past as many combinations of its values' types a tuple is of one type, as past as many Julia's inference no longer splits a call
# (Compiler/src/types.jl:240 max_union_splitting)
@quarantine pin"julia/Compiler/src/types.jl:237 InferenceParams" "the combinations of types Julia's inference makes a call apart for, its max_union_splitting" Core.Int64 const MAX_TUPLE_TYPES = Core.Int64(4)

# the combinations of types a call has a body for each of where a call left unresolved ends the program alone, as many as the elements
# Julia's inference takes a splat apart for
@quarantine pin"julia/Compiler/src/types.jl:237 InferenceParams" "the tuple types one call is made for in a program that may stop, Julia's max_tuple_splat" Core.Int64 const MAX_STOPPING_CASES = Core.Int64(32)

# the types a tuple of open length lists for its elements (flow_gathered)
@quarantine pin"julia/Compiler/src/types.jl:237 InferenceParams" "a bound of a tuple type's elements, Julia's max_tuple_splat" Core.Int64 const MAX_GATHERED_TYPES = Core.Int64(64)

# How many times the analysis may walk a body, in all: a count and not a time, so that a program is compiled or refused alike on every machine.
# Each other limit bounds one thing that grows, and this what they leave: a program under every one of them whose types grow a few at a time
@quarantine pin"pkg/vm/lib/transformations/type_flow/config.dart:6 TFAConfiguration" "a bound of the analysis's whole work; Julia differs: past dart's limits an invocation is approximated, so its analysis ends, and where a program is refused past them its reason is owed" Core.Int64 const MAX_WALKS = Core.Int64(400_000)

# the bodies one method is reached with before its calls share one: each is a body to infer and to emit. A method that calls itself with one
# argument less at a time (print's own recursion) has as many as its arguments' types have combinations
@quarantine pin"pkg/vm/lib/transformations/type_flow/config.dart:6 TFAConfiguration" "dart's maxDirectInvocationsPerSelector and maxInterfaceInvocationsPerSelector, 10 and 1000, past which an invocation is approximated" Core.Int64 const MAX_INSTANCES_PER_METHOD = Core.Int64(100)

# how many combinations these types make, counted past every limit but not past what an Int holds
@quarantine pin"julia/Compiler/src/typeutils.jl:261 switchtupleunion" "the number of a call's combinations of types, compared with the limits above" Core.Int64 function flow_count(parts::AbstractVector)::Int
    local n = 1
    for part in parts
        n = min(n * length(part), 1_000_000)
    end
    return n
end

@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:1736 UnknownType" "a value the analysis cannot follow, dart's UnknownType; Julia differs: it ends the analysis, since a call on it could reach any method" Core.String function flow_lost!(flow::TypeFlow, why::String)::Nothing
    flow.lost === nothing && (flow.lost = why)
    return nothing
end

@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:1736 UnknownType" "a value the analysis cannot follow joins its set as unknown, dart's UnknownType, and only a call it reaches is lost" Base.push! function flow_unknown!(out::FlowSet, why::String)::Nothing
    any(t -> t <: UnknownFlow, out) || push!(out, UnknownFlow(why))
    return nothing
end

# where the type of a type value was first lost: past it the analysis has the value's kind, and what is refused for want of the type is often
# far from there. The first reason an operand meets is kept, beside the sets and never in them, so no set grows for it
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:1736 UnknownType" "why a type value is known by its kind alone; Julia differs: dart's types are no values" Base.isempty function flow_dropped!(flow::TypeFlow, why::String)::Nothing
    isempty(flow.dropped) && (flow.dropped = get(flow.roots, Symbol(why), why))
    return nothing
end
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:1736 UnknownType" "what a refusal says of a type lost before the call it names" Base.isempty flow_since(why::String, root::String)::String =
    isempty(root) || occursin(root, why) ? why : "$why; a type it turns on was first lost at $root"

# the set held for `key`, read by the body being walked, which is walked again when it grows
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:54 _DependencyTracker.addDependentInvocation" "a value read makes its reader depend on it" Base.push! function flow_held(flow::TypeFlow, table::Dict{K,FlowSet}, key::K)::FlowSet where {K}
    local s = get!(FlowSet, table, key)
    flow.walking === nothing || push!(get!(Base.IdSet{FlowNode}, flow.readers, s), flow.walking)
    haskey(flow.bare, s) && flow_dropped!(flow, flow.bare[s])
    return s
end

# a call of a varargs method, whose caller gathers the trailing arguments for it only once the method's body asks what they hold
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:54 _DependencyTracker.addDependentInvocation" "the bodies that call a varargs method are walked again when it asks for its gathered arguments" Base.push! function flow_calls!(flow::TypeFlow, callee::Core.MethodInstance)::Nothing
    callee in flow.gathers || flow.walking === nothing || push!(get!(Base.IdSet{FlowNode}, flow.callers, callee), flow.walking)
    return nothing
end

# a set grew: the bodies that read it are walked again
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:64 _DependencyTracker.invalidateDependentInvocations" "a value that grew has its readers processed again" Base.union! function flow_grown!(flow::TypeFlow, s::FlowSet)::Nothing
    flow.changed = true
    haskey(flow.readers, s) && union!(flow.stale, flow.readers[s])
    haskey(flow.pooled, s) || return nothing
    # what the pools it is part of hold, and only where one grew, their readers
    for pool in flow.pooled[s]
        local n = flow_size(pool)
        haskey(flow.bare, s) && !haskey(flow.bare, pool) && (flow.bare[pool] = flow.bare[s])
        union!(pool, s)
        flow_size(pool) == n || flow_grown!(flow, pool)
    end
    return nothing
end

# what any body may turn on changed: each is walked again
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:64 _DependencyTracker.invalidateDependentInvocations" "a change no one value holds has every body processed again" Core.Nothing function flow_grown!(flow::TypeFlow)::Nothing
    flow.changed = flow.whole = true
    return nothing
end

# a write whose owner is not known: every slot of an owner it may be is unknown from here on
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:1736 UnknownType" "the owners a write the analysis cannot follow may touch; Julia differs: a type may be made at run time, which dart's cannot" Base.push! function flow_blur!(flow::TypeFlow, @nospecialize(T::Type), why::String)::Nothing
    for (blurred, _) in flow.blurred
        blurred == T && return nothing
    end
    push!(flow.blurred, T => why)
    flow_grown!(flow)
    return nothing
end

# What a tuple's field holds by the tuples of one type for many (flow_joined) that may be read as one of its type. One a method's signature
# narrowed is held as what it was, so an element may be a tuple of many types itself
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1173 _FieldValue" "a field read of a tuple that was made as one of a wider type" Core.fieldtype function flow_from_joins(flow::TypeFlow, slot::FieldSlot)::FlowSet
    local out = FlowSet()
    Base.isvatuple(slot.owner) && return out
    local declared = fieldtype(slot.owner, slot.index)
    flow.walking === nothing || push!(get!(Base.IdSet{FlowNode}, flow.joined_for, fieldcount(slot.owner)), flow.walking)
    for J in get(Vector{DataType}, flow.joins, fieldcount(slot.owner))
        slot.owner <: J && slot.owner !== J || continue
        local held = flow_held(flow, flow.slots, FieldSlot(J, slot.index))
        union!(out, flow_fitting(flow, held, declared))
    end
    return out
end
# One type for many tuples (flow_joined), held where only those of a declared type are: the part of it these are of, whose elements are what the
# whole holds of their types (flow_from_joins). DataFrames keeps the columns it widens in a `Ref{NTuple{<:Any,AbstractVector}}`: read back as the
# whole, they would hold each value some other tuple of as many does. Nothing where none of them is of the declared type
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:785 SetType.intersection" "the tuples of one type for many that a static type takes" Base.typeintersect function flow_within(@nospecialize(T), @nospecialize(declared))::Union{Nothing,FlowType}
    (declared === Any || declared === Tuple || T <: declared) && return T
    local part = typeintersect(T, declared)
    part === Union{} && return nothing
    return part isa DataType && part <: Tuple && !Base.has_free_typevars(part) ? part : T
end
# those of a slot's types a field declared `declared` may hold, found again only where the slot has grown since: it never loses one, and a
# pass reads the same fields of the same tuples from every body that takes one
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:785 SetType.intersection" "the types of a set within a static type" Base.uniontypes function flow_fitting(flow::TypeFlow, held::FlowSet, declared::Type)::FlowSet
    local known = get!(IdDict{Type,Pair{Int,FlowSet}}, flow.fitting, held)
    local found = get(known, declared, nothing)
    found !== nothing && first(found) == flow_size(held) && return last(found)
    local out = FlowSet()
    for T in held
        if T <: Tuple && !(T <: UnknownFlow) && !isconcretetype(T)
            local part = flow_within(T, declared)
            part === nothing || push!(out, part)
        elseif flow_fits(flow_erased(T), declared)
            flow_keep!(out, held, T)
        elseif T in flow.holders && any(u -> !isconcretetype(u) && Base.unwrap_unionall(u) isa DataType && Base.typename(u) === Base.typename(T), Base.uniontypes(declared))
            # a wrapper made of what was found of a tuple (held_open), where inference has another type of the same wrapper
            flow_unknown!(out, "a $(Base.typename(T).name) over a tuple of open type, where inference knows more of the tuple")
        end
    end
    known[declared] = flow_size(held) => out
    return out
end

@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1173 _FieldValue" "a slot's types, dart's _FieldValue.getValue, unknown too where a write the analysis could not follow may have reached it" Base.typeintersect function flow_read!(out::FlowSet, flow::TypeFlow, slot::FlowSlot)::Nothing
    # the exception stack's entries, pushed by each throw (jl_push_excstack), are the exceptions thrown
    slot isa FieldSlot && slot.owner === jl_excstack_slot_t && return flow_read!(out, flow, ThrownSlot())
    push!(flow.asked, slot)
    union!(out, flow_held(flow, flow.slots, slot))
    # one array holds what was stored in it, and what was in one that may be any
    slot isa MemorySlot && slot.made > 0 && union!(out, flow_held(flow, flow.slots, MemorySlot(slot, -1)))
    slot isa FieldSlot && slot.made > 0 && union!(out, flow_held(flow, flow.slots, FieldSlot(slot.owner, slot.index, -1)))
    slot isa ThrownSlot && return nothing
    slot isa FieldSlot && slot.owner <: Tuple && union!(out, flow_from_joins(flow, slot))
    # nothing is stored in a SimpleVector once made; a type's holds types, and names
    slot isa VectorSlot && (push!(union!(out, flow_kinds(Type)), TypeVar, typeof(Vararg), Symbol); return nothing)
    # a global starts as the session that compiles holds it (nir_binding_value)
    if slot isa GlobalSlot && Base.invokelatest(isdefinedglobal, slot.owner, slot.name)
        local v = Base.invoke_in_world(flow.world, getglobal, slot.owner, slot.name)
        flow_constant!(flow, v)
        flow_join!(flow, flow.slots, slot, flow_object!(FlowSet(), flow, v))
        flow_object!(out, flow, v)
    end
    local owner = slot isa FieldSlot ? slot.owner : slot isa GlobalSlot ? Core.Binding : MemoryRef{slot.eltype}
    for (T, why) in flow.blurred
        typeintersect(owner, T) === Union{} || flow_unknown!(out, why)
    end
    return nothing
end

# what the slots of many arrays hold together, read by the body being walked. It is made once and grows with each of them (flow_grown!), so its
# readers are walked again where it grows, not where any one of the arrays does
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:54 _DependencyTracker.addDependentInvocation" "a value read makes its reader depend on it; Julia differs: the value is that of several objects" Base.get! function flow_pool!(flow::TypeFlow, slot::PooledSlot)::FlowSet
    if !haskey(flow.pools, slot)
        local pool = flow.pools[PooledSlot(slot.owner, slot.index, copy(slot.made))] = FlowSet()
        local one(id::Int)::FlowSlot = slot.index == 0 ? MemorySlot(slot.owner, id) : FieldSlot(slot.owner, slot.index, id)
        local parts = FlowSlot[one(id) for id in slot.made]
        foreach(part -> push!(flow.asked, part), parts)
        # one array holds what was stored in it, and what was in one that may be any (flow_read!)
        any(>(0), slot.made) && push!(parts, slot.index == 0 ? MemorySlot(GenericMemory{:not_atomic,eltype(slot.owner),Core.CPU}, -1) : one(-1))
        for part in parts
            local held = get!(FlowSet, flow.slots, part)
            haskey(flow.bare, held) && !haskey(flow.bare, pool) && (flow.bare[pool] = flow.bare[held])
            union!(pool, held)
            push!(get!(Vector{FlowSet}, flow.pooled, held), pool)
        end
    end
    return flow_held(flow, flow.pools, slot)
end
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1173 _FieldValue" "the types of several slots, each as flow_read! has it" Base.typeintersect function flow_read!(out::FlowSet, flow::TypeFlow, slot::PooledSlot)::Nothing
    union!(out, flow_pool!(flow, slot))
    local owner = slot.index == 0 ? MemoryRef{eltype(slot.owner)} : slot.owner
    for (T, why) in flow.blurred
        typeintersect(owner, T) === Union{} || flow_unknown!(out, why)
    end
    return nothing
end

# What a slot declared `declared` holds. Where that names its types, these are they, and the slot tells which arrays those among them are: any,
# where a write the analysis could not follow, or an object made by the host or the runtime, may have put one there
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1173 _FieldValue" "the types a slot holds, dart's _FieldValue.getValue within the field's static type" Base.isvatuple function flow_take!(out::FlowSet, flow::TypeFlow, slot::Union{FlowSlot,PooledSlot}, @nospecialize(declared))::Nothing
    local field = slot isa FieldSlot || slot isa PooledSlot && slot.index > 0
    # a tuple of open length lists its elements' types itself (flow_gathered), a kind among them
    (flow_settled(declared) || field && Base.isvatuple(slot.owner)) && return flow_add!(out, declared)
    if !flow_known(declared)
        Base.unwrap_unionall(declared) isa DataType && declared <: Tuple && declared !== Tuple || return flow_read!(out, flow, slot)
        local whole = FlowSet()
        flow_read!(whole, flow, slot)
        for T in whole
            local part = T <: UnknownFlow || !(T <: Tuple) || isconcretetype(T) ? T : flow_within(T, declared)
            part === nothing || flow_keep!(out, whole, part)
        end
        return nothing
    end
    # a reference's memory is the one it points into
    field && slot.owner <: GenericMemoryRef && flow_tracked(declared) && (flow_instance!(out, declared, slot.made); return nothing)
    local held = FlowSet()
    flow_read!(held, flow, slot)
    local unseen = field && (slot.owner <: Array ? 0 in slot.made : slot.owner in flow.given || slot.owner !== Expr && parentmodule(slot.owner) === Core && !(slot.owner <: Union{Tuple,NamedTuple,Pair}))
    return flow_named!(out, held, declared, unseen)
end
# the values of a static type that names their types, by what was found to reach them: which arrays those among them are, any where one was lost
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:564 SetType" "a set within a static type, dart's SetType.intersection" Base.uniontypes function flow_named!(out::FlowSet, found::FlowSet, @nospecialize(t), any_array::Bool)::Nothing
    for T in found
        any_array |= T <: UnknownFlow
    end
    for T in Base.uniontypes(t)
        if !flow_tracked(T) || any_array
            push!(out, T)
        elseif T in found
            flow_keep!(out, found, T)
        end
    end
    return nothing
end
# types stored in a slot: in one array's, and in that of every array of its type
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1251 _FieldValue.setValue" "types stored in a slot; Julia differs: an array has one of its own" Core.isa function flow_store!(flow::TypeFlow, slot::FlowSlot, types::FlowSet)::Nothing
    flow_join!(flow, flow.slots, slot, types)
    slot isa MemorySlot && (flow_join!(flow, flow.slots, MemorySlot(slot, slot.made == 0 ? -1 : 0), types))
    slot isa FieldSlot && flow_tracked(slot.owner) && flow_join!(flow, flow.slots, FieldSlot(slot.owner, slot.index, slot.made == 0 ? -1 : 0), types)
    return nothing
end

# the number of the array of type T the statement `pc` of a body makes, or for a T of Nothing of the call there that makes one
@quarantine pin"pkg/vm/lib/transformations/type_flow/summary_collector.dart:3156 ConstantAllocationCollector" "one object for each place that makes it; Julia differs: dart's analysis has one value for every object of a class" Base.push! function flow_site!(flow::TypeFlow, ci::Core.CodeInstance, pc::Int, @nospecialize(T::Type))::Int
    haskey(flow.numbers, (ci, flow.context, pc, T)) && return flow.numbers[(ci, flow.context, pc, T)]
    # past the limit the rest of a type a body makes are one
    local made = T === Nothing ? 0 : count(key -> key[1] === ci && key[2] == flow.context && key[4] === T, keys(flow.numbers))
    made < MAX_SITES || pc == 0 || return flow.numbers[(ci, flow.context, pc, T)] = flow_site!(flow, ci, 0, T)
    push!(flow.sites, FlowSite(Core.Compiler.get_ci_mi(ci).def, flow.context))
    return flow.numbers[(ci, flow.context, pc, T)] = length(flow.sites)
end
# how many arrays of one type a body makes that are told apart
@quarantine pin"pkg/vm/lib/transformations/type_flow/config.dart:6 TFAConfiguration" "a bound of the analysis, dart's TFAConfiguration; the number is that of the objects of a class WALA tells apart in a method, ZeroXInstanceKeys' SMUSH_LIMIT" Core.Int64 const MAX_SITES = Core.Int64(25)
# a value the program holds, as its type, an array of its own number
@quarantine pin"pkg/vm/lib/transformations/type_flow/summary_collector.dart:3156 ConstantAllocationCollector" "a constant object is itself, dart's ConstantAllocationCollector" Core.Typeof function flow_object!(out::FlowSet, flow::TypeFlow, @nospecialize(v))::FlowSet
    local T = Core.Typeof(v)
    flow_tracked(T) || return push!(out, T)
    local held = v isa GenericMemoryRef ? v.mem : v
    # (by its address, which it keeps: the code that holds it is kept)
    if !haskey(flow.objects, objectid(held))
        push!(flow.sites, FlowSite(Main, 0))
        flow.objects[objectid(held)] = length(flow.sites)
    end
    return flow_instance!(out, T, flow.objects[objectid(held)])
end

# Which array a method's body is walked for: the first of the arrays told apart that it takes. 0 for one that takes none and answers one, walked for
# each call, and -1 for any other, walked once. Only Base's methods are, and those that stand for a splat: they are the containers' own, which every part of a program shares, and
# analysed once they would give each array what all of them hold. That is the policy of WALA's ContainerContextSelector (a container's method by its
# receiver, one that makes or copies an array by its call), its isContainer the class libraries' collections
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:83 _Invocation" "the argument a method is analysed apart for; Julia differs: dart's analysis has an invocation for each set of argument types, which say nothing of an array's elements" Base.moduleroot function flow_receiver(flow::TypeFlow, callee::Core.MethodInstance)::Int
    haskey(flow.receivers, callee) && return flow.receivers[callee]
    local m = callee.def
    local at = -1
    # Julia's own splat is a builtin, which each call of has an answer of its own: the methods that stand for it are entered by call, or by
    # the array the arguments are gathered in (src/julia/apply_iterate.jl)
    local splat = m isa Method && m.module === parentmodule(apply_segments)
    if splat && m.name === :apply_segments
        at = 0
    elseif splat && m.name in (:apply_args, :enter_varargs, :trailing_arguments)
        at = something(findfirst(flow_tracked, collect(Any, (Base.unwrap_unionall(callee.specTypes)::DataType).parameters)), -1)
    # (Julia's parser is in Base too, a program that uses containers: its methods are walked as a program's own are)
    elseif m isa Method && (Base.moduleroot(m.module) in (Base, Core) && m.module !== Base.JuliaSyntax || isdefined(m, :external_mt)) && !haskey(flow.contexts, callee)
        local declared = (Base.unwrap_unionall(callee.specTypes)::DataType).parameters
        local first_array = findfirst(flow_tracked, collect(Any, declared))
        # what writes an array to a stream is a method of the stream, no container's. Base's own of an expression make arrays and hand them
        # to each other without end, each a context of its own for every method on the way
        first_array !== nothing && any(k -> declared[k] isa Type && declared[k] <: IO, 2:first_array-1) && return flow.receivers[callee] = -1
        at = something(first_array, flow_tracked(get(flow.answers, callee, Any)) ? 0 : -1)
    end
    at == -1 && m isa Method && !splat && (at = flow_taken_apart(m, callee))
    return flow.receivers[callee] = at
end
# The parameter a method that calls itself is marked not to be specialized on, -1 for none. Its one body takes a value apart and calls itself with
# the parts, so walked once for all types it would make each type again of its own answers, without end: it is walked for each type it is given.
# So is Base's own that reads a tuple, `getindex(t::Tuple, i::Int)`: every part of a program shares it, and walked once it would answer each
# what any tuple of the program holds, as an array's would (flow_receiver)
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:83 _Invocation" "an invocation for each type of the argument, as dart's analysis has; the mark and the call of itself are Julia's" Base.uncompressed_ir function flow_taken_apart(m::Method, callee::Core.MethodInstance)::Int
    (m.nospecialize == 0 || m.isva || isdefined(m, :generator) || !isdefined(m, :source)) && return -1
    local declared = (Base.unwrap_unionall(callee.specTypes)::DataType).parameters
    local at = findfirst(k -> 2 <= k <= 32 && (m.nospecialize >> (k - 2)) & 1 == 1 && !flow_settled(declared[k]) && !flow_tracked(declared[k]), eachindex(declared))
    at === nothing && return -1
    local itself(@nospecialize(x)) = x isa GlobalRef ? x.name === m.name : x isa Expr ? any(itself, x.args) : x isa Core.ReturnNode ? isdefined(x, :val) && itself(x.val) : false
    return declared[at] isa Type && declared[at] <: Tuple && Base.moduleroot(m.module) === Base || any(itself, Base.uncompressed_ir(m).code) ? at : -1
end
# The contexts a call enters a method in, each with what it gives the parameter the method is walked for: an array's number, or that of the call.
# One a method in the chain of contexts before it has already is that one's, so the chain ends (WALA's findRecursiveMatchingContext)
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:83 _Invocation" "the invocations of a method a call makes" Base.push! function flow_entered(flow::TypeFlow, callee::Core.MethodInstance, given::Function, ci::Core.CodeInstance, pc::Int)::Vector{Pair{Int,Union{Nothing,FlowSet}}}
    local whole = Pair{Int,Union{Nothing,FlowSet}}[0 => nothing]
    callee in flow.merged && return whole
    local at = flow_receiver(flow, callee)
    at == -1 && return whole
    local within(id::Int)::Int = begin
        local c = id
        while c > 0
            flow.sites[c].method === callee.def && return flow.sites[c].context
            c = flow.sites[c].context
        end
        id
    end
    at == 0 && return Pair{Int,Union{Nothing,FlowSet}}[within(flow_site!(flow, ci, pc, Nothing)) => nothing]
    local T = (Base.unwrap_unionall(callee.specTypes)::DataType).parameters[at]
    local set = given(at)::FlowSet
    if !flow_tracked(T)
        # (one type for many tuples has fields of its own to be read)
        (length(set) > MAX_CONTEXTS || any(t -> !flow_known(t) && !(t isa DataType && t <: Tuple && !(t <: UnknownFlow)), set)) && return whole
        return Pair{Int,Union{Nothing,FlowSet}}[flow_type_context!(flow, t) => flow_alone(t) for t in flow_sorted(flow, set)]
    end
    T in set || return Pair{Int,Union{Nothing,FlowSet}}[]
    local ids = flow_made(set, T)
    length(ids) > MAX_CONTEXTS && return whole
    local out = Pair{Int,Union{Nothing,FlowSet}}[]
    for id in ids
        local c = within(id)
        local k = findfirst(p -> first(p) == c, out)
        k === nothing ? push!(out, c => flow_instance!(FlowSet(), T, id)) : flow_instance!(last(out[k]), T, id)
    end
    return out
end
# the context of the calls with an argument of a type
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:83 _Invocation" "the invocation for an argument of a type" Base.objectid function flow_type_context!(flow::TypeFlow, @nospecialize(T))::Int
    return get!(flow.objects, objectid(T)) do
        push!(flow.sites, FlowSite(Main, 0))
        length(flow.sites)
    end
end
# a method is entered in a context, which its body is then walked in; past the limit in one for all
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1060 _SelectorApproximation" "an invocation made, and past the limit of them one for all, dart's _SelectorApproximation" Base.push! function flow_enter!(flow::TypeFlow, callee::Core.MethodInstance, context::Int)::Nothing
    get(flow.receivers, callee, -1) == -1 && return nothing
    local known = get!(Vector{Int}, flow.contexts, callee)
    context in known && return nothing
    push!(known, context)
    flow.changed = true
    length(known) > MAX_CONTEXTS && flow_merge!(flow, callee)
    return nothing
end
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1060 _SelectorApproximation" "one invocation for every call of a method, dart's _SelectorApproximation" Base.push! function flow_merge!(flow::TypeFlow, callee::Core.MethodInstance)::Nothing
    push!(flow.merged, callee)
    flow.contexts[callee] = [0]
    return flow_grown!(flow)
end
# past as many arrays a method is walked in one context for all of them
@quarantine pin"pkg/vm/lib/transformations/type_flow/config.dart:6 TFAConfiguration" "a bound of the invocations of one method, dart's maxInterfaceInvocationsPerSelector" Core.Int64 const MAX_CONTEXTS = Core.Int64(1000)
# the contexts a body is walked in
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:83 _Invocation" "the invocations of a method" Base.get flow_contexts(flow::TypeFlow, mi::Core.MethodInstance)::Vector{Int} =
    get(flow.receivers, mi, -1) == -1 ? [0] : get(Vector{Int}, flow.contexts, mi)
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:83 _Invocation" "one invocation of a method" Base.push! function flow_node(flow::TypeFlow, ci::Core.CodeInstance, context::Int)::FlowNode
    local known = get!(Vector{FlowNode}, flow.nodes, ci)
    for node in known
        node.context == context && return node
    end
    return last(push!(known, FlowNode(ci, context)))
end
# a body's statements are read as in one context from here on
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:83 _Invocation" "the invocation being processed" Core.Nothing function flow_within_context!(flow::TypeFlow, context::Int)::Nothing
    flow.context = context
    flow.tracing = nothing
    return nothing
end
# what an open call was found to answer, whatever the context
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:83 _Invocation" "the result of a call, of every invocation of the body it is in" Base.union! function flow_result(flow::TypeFlow, ci::Core.CodeInstance, pc::Int)::FlowSet
    local out = FlowSet()
    for c in flow_contexts(flow, Core.Compiler.get_ci_mi(ci))
        haskey(flow.results, (ci, pc, c)) && union!(out, flow.results[(ci, pc, c)])
    end
    return out
end

# whether a static type names every concrete type of its values. A tuple of a length only run time knows, each element of a
# known type, counts as one: its values differ in length alone, and what a method does with one is the same for each
@quarantine pin"julia/base/runtime_internals.jl:918 isdispatchelem" "whether a static type names every concrete type of its values" Base.isdispatchelem flow_known(@nospecialize(t))::Bool =
    # (a Union by its members alone: its own exact type is made of theirs, once for each level)
    t isa Union ? flow_known(t.a) && flow_known(t.b) : t === Union{} || t isa Type && Base.isdispatchelem(exact_type(t)) ||
    t isa DataType && t <: Tuple && Base.isvatuple(t) && all(p -> flow_known(Base.unwrapva(p)), t.parameters)

# whether a type is one of the kinds of types, which stands for a type value nothing more is known of
@quarantine pin"julia/src/julia.h:1713 jl_is_kind" "the kinds of types, as Julia's runtime names them" Base.any flow_kind(@nospecialize(t))::Bool =
    any(K -> t === K, TYPE_KINDS)

# whether each member of a static type is one a set holds as it is: a concrete type, or a kind of type
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:564 SetType" "whether a static type's members can stand in a set by themselves" Base.uniontypes flow_listed(@nospecialize(t))::Bool =
    all(p -> flow_known(p) || flow_kind(p), Base.uniontypes(t))

# whether a set can hold each element of a tuple of open length by its declared type alone: one listed, or a tuple of a known length, whose
# fields hold what its type does not name (flow_fill!)
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:564 SetType" "whether the elements of a tuple of open length can stand in a set by themselves" Base.uniontypes flow_elemental(@nospecialize(t))::Bool =
    all(p -> flow_listed(p) || p isa DataType && p <: Tuple && !Base.isvatuple(p), Base.uniontypes(t))

# whether the analysis has no slot for what a field of a value of this type holds
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:1736 UnknownType" "the type of a value whose fields the analysis cannot follow, which a refusal names" Base.isvatuple function flow_unread(@nospecialize(T))::Bool
    T isa DataType || return !Base.isType(T)
    T <: Tuple && return Base.isvatuple(T) && !all(p -> flow_elemental(Base.unwrapva(p)), T.parameters)
    return !Base.isType(T) && !isconcretetype(T)
end

# the kinds the type values of a static type may be of
@quarantine pin"julia/src/julia.h:1713 jl_is_kind" "the kinds of types, as Julia's runtime names them" Core.DataType flow_kinds(@nospecialize(t))::Vector{DataType} =
    DataType[K for K in TYPE_KINDS if holds_kind(t, K)]

# the methods a call of signature `sig` dispatches to, each with the part of `sig` it takes. One where every argument's type
# is concrete. A tuple of open length may divide by its length (prod's method of the empty tuple, and of any other): each
# part the most specific method's, tried in that order. Nothing where two methods tie, or one's static parameter names
# the length
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the method a call's run-time types select, over the program's overlaid method table" Core.Compiler.findsup function flow_match(@nospecialize(sig), table::WasmMethodTable)::Union{Nothing,Vector{Pair{DataType,Core.MethodMatch}}}
    local out = Pair{DataType,Core.MethodMatch}[]
    if known_signature(sig)
        local match = Core.Compiler.findsup(sig, table)[1]
        match === nothing || push!(out, sig => match)
        return out
    end
    local found = Core.Compiler.findall(sig, table; limit = 8)
    found === nothing || found.ambig ? (return nothing) : nothing
    for m in found.matches
        local part = m.spec_types
        part isa DataType && part <: m.method.sig && !any(t -> t isa Core.TypeofVararg, m.sparams) && !reads_open_parameter(m, table.world) &&
            all(p -> flow_known(p) || flow_kind(p) || p isa DataType && p <: Tuple, part.parameters) || return nothing
        push!(out, part => m)
    end
    return out
end

# the same, found once for an analysis, whose world and table are one
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the method a call's types select, remembered as the runtime's cache of calls does" Base.haskey flow_match(flow::TypeFlow, @nospecialize(sig), table::WasmMethodTable)::Union{Nothing,Vector{Pair{DataType,Core.MethodMatch}}} =
    haskey(flow.matched, sig) ? flow.matched[sig] : (flow.matched[sig] = flow_match(sig, table))

# whether a type of the program is one a method for each of a family of types (`::Type{Named{S}} where S`) takes
@quarantine pin"julia/src/subtype.c:2348 jl_subtype" "whether a type value is of a family a method takes" Core.Compiler.has_free_typevars flow_member(@nospecialize(x), @nospecialize(F))::Bool =
    x isa Type && !Core.Compiler.has_free_typevars(x) && Type{x} <: F
# The methods of a call given a type nothing more is known of than its kind, where one takes a family of types and reads which it is: a module
# holds the types its program names (flow.named), so each of the family is a part of its own, tried first, and any other type is the next
# method's. Nothing where a method is not told from the others so
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the method a type value selects as the program runs, among the types the program names" Core.Compiler.findall function flow_family(flow::TypeFlow, @nospecialize(sig), table::WasmMethodTable)::Union{Nothing,Vector{Pair{DataType,Core.MethodMatch}}}
    any(flow_kind, sig.parameters) || return nothing
    local found = Core.Compiler.findall(sig, table; limit = 8)
    found === nothing || found.ambig ? (return nothing) : nothing
    local out = Pair{DataType,Core.MethodMatch}[]
    for m in found.matches
        local part = m.spec_types
        local open = Int[k for (k, p) in enumerate((Base.unwrap_unionall(part)::DataType).parameters) if !(flow_known(p) || flow_kind(p) || p isa DataType && p <: Tuple)]
        if isempty(open)
            part isa DataType && part <: m.method.sig && !any(t -> t isa Core.TypeofVararg, m.sparams) && !reads_open_parameter(m, table.world) || return nothing
            push!(out, part => m)
            continue
        end
        length(open) == 1 && length(sig.parameters) == length((Base.unwrap_unionall(part)::DataType).parameters) && flow_kind(sig.parameters[only(open)]) || return nothing
        local F = Base.rewrap_unionall((Base.unwrap_unionall(part)::DataType).parameters[only(open)], part)
        F <: Type || return nothing
        local at = findfirst(p -> first(p) == F, flow.families)
        at === nothing && (push!(flow.families, Pair{Type,FlowSet}(F, union!(FlowSet(), (Type{x} for x in flow.named if flow_member(x, F))))); at = length(flow.families))
        local held = last(flow.families[at])
        flow.walking === nothing || push!(get!(Base.IdSet{FlowNode}, flow.readers, held), flow.walking)
        length(held) > MAX_CASES_PER_CALL && return nothing
        for T in flow_sorted(flow, held)
            local own = flow_match(flow, Tuple{(k == only(open) ? T : p for (k, p) in enumerate(sig.parameters))...}, table)
            own === nothing && return nothing
            append!(out, own)
        end
    end
    return out
end

@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:564 SetType" "a static type's concrete members added to a set" Base.push! function flow_add!(out::FlowSet, @nospecialize(t))::Nothing
    t isa Union && (flow_add!(out, t.a); flow_add!(out, t.b); return nothing)
    t === Union{} || push!(out, t)
    return nothing
end

@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1173 _FieldValue" "types joined into a slot, dart's _FieldValue.setValue, noting whether the slot grew" Base.union! function flow_join!(flow::TypeFlow, table::Dict{K,FlowSet}, key::K, types::FlowSet)::Nothing where {K}
    local s = get!(FlowSet, table, key)
    table === flow.params && delete!(flow.unpassed, key)
    local n = flow_size(s)
    isempty(flow.dropped) || haskey(flow.bare, s) || !any(T -> flow_kind(T) && !(T in s), types) || (flow.bare[s] = flow.dropped)
    union!(s, types)
    flow_size(s) == n && return nothing
    flow_grown!(flow, s)
    for T in types
        T <: UnknownFlow || flow_type_values!(flow, Base.isType(T) ? T.parameters[1] : T)
    end
    return nothing
end

@quarantine pin"julia/Compiler/src/optimize.jl:420 argextype" "an operand's static type, as Julia's optimizer reads it" Core.Compiler.argextype flow_type(@nospecialize(a), src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState})::Type =
    (t = Core.Compiler.argextype(a isa GlobalRef ? nir_stream_ref(a) : a, src, sp); t isa Core.Const ? Core.Typeof(t.val) : Core.Compiler.widenconst(t))

@quarantine pin"julia/Compiler/src/optimize.jl:420 argextype" "an operand's value where inference holds its Const" Core.Compiler.argextype flow_const(@nospecialize(a), src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState})::Union{Some{Any},Nothing} =
    (t = Core.Compiler.argextype(a isa GlobalRef ? nir_stream_ref(a) : a, src, sp); t isa Core.Const ? Some{Any}(t.val) : nothing)

@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:2227 get_ci_mi" "an invoke's MethodInstance, given directly or by its CodeInstance" Core.Compiler.get_ci_mi flow_target(@nospecialize(x))::Core.MethodInstance =
    x isa Core.MethodInstance ? x : Core.Compiler.get_ci_mi(x::Core.CodeInstance)

@quarantine pin"julia/base/expr.jl:38 isexpr" "a statement's expression, under its slot assignment if it has one" Base.Meta.isexpr function flow_rhs(@nospecialize(st))::Any
    local e = Meta.isexpr(st, :(=)) ? st.args[2] : st
    # `Module.name`, a call of getglobal, reads the global it names, as NIR has it (src/julia/nir.jl nir_getglobal_ref)
    Meta.isexpr(e, :call) && length(e.args) >= 3 && (e.args[1] === Core.getglobal || e.args[1] === Core.getfield && length(e.args) == 3 ||
        e.args[1] isa GlobalRef && (e.args[1].name === :getglobal || e.args[1].name === :getfield && length(e.args) == 3)) || return e
    local plain(@nospecialize(x)) = x isa QuoteNode ? x.value : x isa GlobalRef && isdefinedglobal(x.mod, x.name) ? getglobal(x.mod, x.name) : x
    local mod, name = plain(e.args[2]), plain(e.args[3])
    return mod isa Module && name isa Symbol && plain(e.args[1]) in (Core.getglobal, Core.getfield) ? GlobalRef(mod, name) : e
end

# the values among a type's parameters (an array's number of dimensions), and among those of every type it leads to, which a program
# may read from one it only knows as it runs
@quarantine pin"julia/src/julia.h:626 jl_datatype_t" "a type's parameters are values its SimpleVector holds, and a program reaches its supertype's and its fields' types'" Base.datatype_fieldtypes function flow_type_values!(flow::TypeFlow, @nospecialize(T))::Nothing
    local todo = Any[T]
    while !isempty(todo)
        local x = pop!(todo)
        x in flow.named && continue
        push!(flow.named, x)
        for (F, held) in flow.families
            flow_member(x, F) && (push!(held, Type{x}); flow_grown!(flow, held))
        end
        if x isa DataType
            append!(todo, x.parameters)
            push!(todo, x.super)
            x.name === Tuple.name || append!(todo, Base.datatype_fieldtypes(x))
        elseif x isa UnionAll
            push!(todo, x.var, x.body)
        elseif x isa Union
            push!(todo, x.a, x.b)
        elseif Base.isType(x)
            append!(todo, x.parameters)
        elseif x isa TypeVar
            push!(todo, x.lb, x.ub)
        elseif x isa typeof(Vararg)
            isdefined(x, :T) && push!(todo, x.T)
            isdefined(x, :N) && push!(todo, x.N)
        elseif !(x isa Core.TypeofBottom)
            flow_join!(flow, flow.slots, VectorSlot(), flow_alone(Core.Typeof(x)))
        end
    end
    return nothing
end

# the slots a constant's objects hold: a program reads what its constants were built with
@quarantine pin"pkg/vm/lib/transformations/type_flow/summary_collector.dart:3156 ConstantAllocationCollector" "a constant's object graph fills the slots it holds, dart's ConstantAllocationCollector" Base.nfields function flow_constant!(flow::TypeFlow, @nospecialize(v))::Nothing
    local todo = Any[v]
    while !isempty(todo)
        local x = pop!(todo)
        x isa Type && flow_type_values!(flow, x)
        x isa Union{Type,Module,Symbol,String,Method,Core.MethodInstance,Core.CodeInstance,Core.TypeName} && continue
        isbits(x) && continue
        x in flow.scanned && continue
        push!(flow.scanned, x)
        if x isa Core.SimpleVector
            flow_join!(flow, flow.slots, VectorSlot(), foldl((out, y) -> flow_object!(out, flow, y), x; init = FlowSet()))
            append!(todo, x)
        elseif x isa GenericMemory
            local E = eltype(x)
            isbitstype(E) && continue
            for i in eachindex(x)
                isassigned(x, i) || continue
                flow_settled(E) || flow_store!(flow, MemorySlot(typeof(x), only(flow_made(flow_object!(FlowSet(), flow, x), typeof(x)))), flow_object!(FlowSet(), flow, x[i]))
                push!(todo, x[i])
            end
        else
            for k in 1:nfields(x)
                isdefined(x, k) || continue
                local y = image_field(x, k)
                flow_settled(fieldtype(typeof(x), k)) || x isa GenericMemoryRef || flow_store!(flow, FieldSlot(typeof(x), k, only(flow_made(flow_object!(FlowSet(), flow, x), typeof(x)))), flow_object!(FlowSet(), flow, y))
                push!(todo, y)
            end
        end
    end
    return nothing
end

# the type an object of static type `T` has at run time: a tuple of type values holds their kinds, (Int,) a Tuple{DataType}
@quarantine pin"julia/src/jltypes.c:2477 jl_inst_arg_tuple_type" "a tuple's run-time type, whose parameters are its values' typeof, where inference names a type value's own Type{T}" Core.Tuple flow_owner(@nospecialize(T))::Type =
    T isa DataType && T <: Tuple && !Base.isvatuple(T) && any(Base.isType, T.parameters) ?
        Tuple{Any[Base.isType(p) && !(p.parameters[1] isa TypeVar) ? typeof(p.parameters[1]) : p for p in T.parameters]...} : T

# a tuple type of a variable, NTuple{3,T} where T<:Real, as the tuple type of the variables' bounds, which holds every value of it; any
# other type as it is
@quarantine pin"julia/src/subtype.c:2348 jl_subtype" "a tuple type is covariant, so one of its variables' bounds holds its values" Base.isvarargtype function covering_tuple(@nospecialize(T))::Type
    T isa UnionAll && T <: Tuple || return T
    local body = covering_tuple(T.body)
    body isa DataType || return T
    local bound(@nospecialize(p)) = p === T.var ? T.var.ub : !Base.isvarargtype(p) ? p :
        isdefined(p, :N) && p.N !== T.var ? Vararg{p.T === T.var ? T.var.ub : p.T,p.N} : Vararg{p.T === T.var ? T.var.ub : p.T}
    local covered = Tuple{Any[bound(p) for p in body.parameters]...}
    return T <: covered ? covered : T
end

# the slots a read or a write may touch, each with its declared type: an array's elements, or the named field of
# each owner (every field where the index is computed); nothing where the owner itself is unknown. The owners of a value
# inference left abstract are the types that reach it, dart's receiver set (`seen`: the statements being followed)
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1173 _FieldValue" "the slots of a field access, dart's _FieldValue per field; Julia differs: an array is a Memory, one slot per element type, and a tuple's field may be picked by a computed index" Base.fieldtype function flow_slots(flow::TypeFlow, @nospecialize(f), e::Expr, ci::Core.CodeInstance, src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState}, seen::BitSet)::Union{Nothing,Vector{Pair{Union{FlowSlot,PooledSlot},Type}}}
    local o = flow_type(e.args[2], src, sp)
    if !(f === Core.getfield || f === Core.setfield!)
        # one body for arrays of many types reads by a reference into any of them
        local slots = Pair{Union{FlowSlot,PooledSlot},Type}[]
        local reach = flow_owners(flow, ci, src, sp, e.args[2], seen)
        for S in flow_sorted(flow, reach)
            S isa DataType && S <: GenericMemoryRef || return nothing
            # (a loop: a generator that held the type would be one Julia compiles for each)
            local ids = flow_made(reach, S)
            f === Core.memoryrefget && length(ids) > 1 && (push!(slots, PooledSlot(fieldtype(S, :mem), 0, ids) => S.parameters[2]); continue)
            for id in ids
                push!(slots, MemorySlot(fieldtype(S, :mem), id) => S.parameters[2])
            end
        end
        return slots
    end
    local c = flow_const(e.args[3], src, sp)
    local out = Pair{Union{FlowSlot,PooledSlot},Type}[]
    local owners = Any[covering_tuple(S) for S in Base.uniontypes(o)]
    local reach = FlowSet()
    if !all(S -> !flow_tracked(S) && isconcretetype(flow_owner(S)) || flow_settled(S), owners)
        reach = flow_owners(flow, ci, src, sp, e.args[2], seen)
        any(t -> t <: UnknownFlow, reach) && return nothing
        owners = flow_sorted(flow, reach)
    end
    for S in owners
        # a tuple whose length only run time knows holds one of its elements' types at each position
        S isa DataType && S <: Tuple && Base.isvatuple(S) && all(p -> flow_elemental(Base.unwrapva(p)), S.parameters) && (push!(out, FieldSlot(S, 1) => flow_united(Any[Base.unwrapva(p) for p in S.parameters])); continue)
        # one of several types at each position holds one of that position's, a type value or a deeper tuple by what its field holds (flow_fill!)
        if S isa DataType && S <: Tuple && !isconcretetype(flow_owner(S)) && !Base.isvatuple(S)
            for k in 1:fieldcount(S)
                (c === nothing || c.value === k) && push!(out, FieldSlot(S, k) => fieldtype(S, k))
            end
            continue
        end
        # a type value's fields are its kind's
        local T = Base.isType(S) && !(S.parameters[1] isa TypeVar) ? typeof(S.parameters[1]) : flow_owner(S)
        T isa DataType && isconcretetype(T) || return nothing
        # a Module's field is a global of it, which no slot has; where the value may be another's as well, the read made there raises for a
        # Module (visit_instance_get's site check), and answers nothing
        T <: Module && (o <: Module ? (return nothing) : continue)
        for k in 1:fieldcount(T)
            c === nothing || c.value === k || c.value === fieldname(T, k) || continue
            local ids = flow_made(reach, T)
            f === Core.getfield && length(ids) > 1 && (push!(out, PooledSlot(T, k, ids) => fieldtype(Base.isType(S) ? T : S, k)); continue)
            for id in ids
                push!(out, FieldSlot(T, k, id) => fieldtype(Base.isType(S) ? T : S, k))
            end
        end
    end
    return out
end

# The constants a value may be, each as the Val of it, where one is made a type of (`Val(backend)`): dart keeps a constant beside its class in
# every set, and here a parameter or a result keeps its own only once it is asked for. Unknown where the value is no constant of the program.
# `known` holds those of each statement met in one walk of the body, one set for a statement on every path to it, as flow_trace! has. One in a
# loop answers its own as they stand, and the walk is made again until none of them grows
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:1195 ConcreteType" "a value's constant, dart's ConcreteType's attribute; Julia differs: a type may be made of it" Core.Compiler.valid_tparam function flow_values!(out::FlowSet, flow::TypeFlow, ci::Core.CodeInstance, src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState}, @nospecialize(a), known::Dict{Int,FlowSet} = Dict{Int,FlowSet}(), seen::BitSet = BitSet())::Nothing
    local constant = flow_const(a, src, sp)
    if constant !== nothing
        Core.Compiler.valid_tparam(constant.value) ? push!(out, Val{constant.value}) : flow_unknown!(out, "a value no type is made of")
        return nothing
    end
    local t = flow_type(a, src, sp)
    t === Bool && (push!(out, Val{true}, Val{false}); return nothing)
    local from = FlowSet()
    local outermost, before = false, 0
    local mi = Core.Compiler.get_ci_mi(ci)
    local why = "a value only run time knows in $(flow_text(flow, mi.def))"
    if a isa Core.Argument
        union!(from, flow_valued(flow, mi, a.n))
    elseif a isa Core.SSAValue
        if a.id in seen
            union!(out, get!(FlowSet, known, a.id))
            return nothing
        end
        outermost, before = isempty(seen), sum(flow_size, values(known); init = 0)
        push!(seen, a.id)
        local e = flow_rhs(src.code[a.id])
        if e isa Core.PiNode
            flow_values!(from, flow, ci, src, sp, e.val, known, seen)
        elseif e isa Core.PhiNode
            foreach(i -> isassigned(e.values, i) && flow_values!(from, flow, ci, src, sp, e.values[i], known, seen), eachindex(e.values))
        elseif Meta.isexpr(e, :invoke)
            union!(from, flow_valued(flow, flow_target(e.args[1]), 0))
        elseif Meta.isexpr(e, :call)
            local f = flow_const(e.args[1], src, sp)
            if f !== nothing && f.value === Core.ifelse
                foreach(x -> flow_values!(from, flow, ci, src, sp, x, known, seen), e.args[3:4])
            elseif f !== nothing && f.value === Core.typeassert
                flow_values!(from, flow, ci, src, sp, e.args[2], known, seen)
            else
                # kept by its statement, as a call's types are: a loop's call may take a type made of what it answered before
                union!(from, flow_valued(flow, mi, -a.id))
            end
        else
            flow_unknown!(from, why)
        end
    else
        flow_unknown!(from, why)
    end
    filter!(V -> V <: UnknownFlow || V.parameters[1] isa t, from)
    if a isa Core.SSAValue
        union!(get!(FlowSet, known, a.id), from)
        outermost && sum(flow_size, values(known); init = 0) > before && return flow_values!(out, flow, ci, src, sp, a, known, BitSet())
    end
    union!(out, from)
    return nothing
end
# what a call no method answers gives is of the types found for it: a value where each has one, and none where no code gives any
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:1195 ConcreteType" "a value's constant, dart's ConcreteType's attribute, of a type that has one value" Base.issingletontype function flow_instances(flow::TypeFlow, mi::Core.MethodInstance, types::FlowSet)::FlowSet
    local out = FlowSet()
    all(T -> !(T <: UnknownFlow) && Base.issingletontype(T), types) ? foreach(T -> push!(out, Val{T.instance}), types) : flow_unknown!(out, "a value only run time knows in $(flow_text(flow, mi.def))")
    return out
end
# the constant tuples made of one constant of each set, unknown where one is or they are many
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:1195 ConcreteType" "a value's constant, dart's ConcreteType's attribute: the tuple a varargs body gathers of them" Base.tuple function flow_gathered(parts::Vector{FlowSet})::FlowSet
    local out = FlowSet()
    any(isempty, parts) && return out
    for s in parts, V in s
        V <: UnknownFlow && (push!(out, V); return out)
    end
    prod(length, parts; init = 1) > MAX_GATHERED_TYPES && (flow_unknown!(out, "a tuple of many constants"); return out)
    for picked in Iterators.product((collect(Any, s) for s in parts)...)
        push!(out, Val{tuple((V.parameters[1] for V in picked)...)})
    end
    return out
end
# the constants a body's parameter takes, or (0) it answers, or (below 0) a call of its own does, by its statement. The first to ask has every body walked again, those that give it among them
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:54 _DependencyTracker.addDependentInvocation" "a value read makes its reader depend on it" Base.haskey function flow_valued(flow::TypeFlow, mi::Core.MethodInstance, k::Int)::FlowSet
    if !haskey(flow.values, (mi, k))
        flow.values[(mi, k)] = FlowSet()
        k > 0 && mi in flow.entries && flow_unknown!(flow.values[(mi, k)], "a value only run time knows, given to $(flow_text(flow, mi.def))")
        # (a call's is given by the body that asks)
        k < 0 && flow.walking !== nothing ? flow_grown!(flow, flow_held(flow, flow.values, (mi, k))) : flow_grown!(flow)
    end
    return flow_held(flow, flow.values, (mi, k))
end
# An object with no fields whose type is made of one value only run time knows, and what it may be: the statement that makes its type, the value,
# and each constant the value may be with the object of its type. Nothing for any other `new`, and where a constant is unknown
@quarantine pin"julia/src/datatype.c:1627 jl_new_structv" "an object's type is a value, which dart's allocations name" Core.apply_type function flow_picked(flow::TypeFlow, ci::Core.CodeInstance, src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState}, @nospecialize(e))::Union{Nothing,Tuple{Core.SSAValue,Any,Vector{Pair{Any,Any}}}}
    Meta.isexpr(e, :new) && length(e.args) == 1 && e.args[1] isa Core.SSAValue || return nothing
    local applied = flow_rhs(src.code[e.args[1].id])
    Meta.isexpr(applied, :call) && flow_const(applied.args[1], src, sp) === Some{Any}(Core.apply_type) || return nothing
    local parts = Any[flow_const(a, src, sp) for a in applied.args[2:end]]
    local open = findall(isnothing, parts)
    length(open) == 1 && only(open) > 1 || return nothing
    local value = applied.args[1 + only(open)]
    local t = flow_type(value, src, sp)
    t === Symbol || isbitstype(t) || return nothing
    # (the type made has no other use)
    local uses(@nospecialize(x))::Int = x === e.args[1] ? 1 : x isa Expr ? sum(uses, x.args; init = 0) : x isa Union{Core.PiNode,Core.ReturnNode,Core.UpsilonNode} && isdefined(x, :val) ? uses(x.val) :
        x isa Core.PhiNode ? count(i -> isassigned(x.values, i) && x.values[i] === e.args[1], eachindex(x.values)) : 0
    sum(uses, src.code) == 1 || return nothing
    local held = FlowSet()
    flow_values!(held, flow, ci, src, sp, value)
    any(V -> V <: UnknownFlow, held) && return nothing
    length(held) > MAX_GATHERED_TYPES && return nothing
    local out = Pair{Any,Any}[]
    for V in flow_sorted(flow, held)
        local constant = V.parameters[1]
        local made = try
            Core.apply_type((k == only(open) ? constant : something(parts[k]) for k in eachindex(parts))...)
        catch
            return nothing
        end
        Base.issingletontype(made) || return nothing
        push!(out, constant => made.instance)
    end
    return (e.args[1], value, out)
end
# such an object as the program runs: the one of the constant the value is
@quarantine pin"julia/Compiler/src/ssair/ir.jl:673 insert_node!" "the object is one of those the program's constants make, picked by comparing the value with each; past them all it is none, and the assertion raises" Core.Compiler.insert_node! function put_picked!(ir::Core.Compiler.IRCode, pc::Int, @nospecialize(T::Type), picked::Tuple{Core.SSAValue,Any,Vector{Pair{Any,Any}}})::Nothing
    local (applied, value, cases) = picked
    local put!(@nospecialize(st), @nospecialize(t)) = Core.Compiler.insert_node!(ir, pc, Core.Compiler.NewInstruction(st, t))
    local chosen::Any = nothing
    for (constant, made) in cases
        local same = put!(Expr(:call, GlobalRef(Core, :(===)), value, Core.Compiler.quoted(constant)), Bool)
        chosen = put!(Expr(:call, GlobalRef(Core, :ifelse), same, Core.Compiler.quoted(made), chosen), Any)
    end
    Core.Compiler.setindex!(ir.stmts[pc], Expr(:call, GlobalRef(Core, :typeassert), chosen, T), :stmt)
    Core.Compiler.setindex!(ir.stmts[pc], Core.Compiler.IR_FLAG_NULL, :flag)
    Core.Compiler.setindex!(ir.stmts[applied.id], nothing, :stmt)
    return nothing
end

# the types of the object a `new` makes: the one its static type names, or those of the type values that reach it; nothing
# where one is unknown
@quarantine pin"julia/src/datatype.c:1627 jl_new_structv" "an object's type is a value, which dart's allocations name" Core.DataType function flow_new_types(flow::TypeFlow, ci::Core.CodeInstance, src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState}, e::Expr, seen::BitSet)::Union{Vector{DataType},Nothing}
    local T = flow_type(e.args[1], src, sp)
    Base.isType(T) && isconcretetype(T.parameters[1]) && T.parameters[1] !== DataType && return DataType[T.parameters[1]]
    local picked = flow_picked(flow, ci, src, sp, e)
    picked === nothing || return DataType[typeof(made) for (_, made) in last(picked)]
    local s = FlowSet()
    flow_of!(s, flow, ci, src, sp, e.args[1], copy(seen))
    all(V -> Base.isType(V) && V.parameters[1] isa DataType && isconcretetype(V.parameters[1]) && fieldcount(V.parameters[1]) >= length(e.args) - 1, s) || return nothing
    return DataType[V.parameters[1] for V in s]
end

# how many fields `fieldtype` knows of a type: none of one it raises for, nothing where their number is open
@quarantine pin"julia/src/builtins.c:1258 jl_f_fieldtype" "how many positions a field's type may be asked at" Base.datatype_fieldcount flow_field_count(@nospecialize(T))::Union{Int,Nothing} =
    T isa Union{UnionAll,Union} ? nothing : !(T isa DataType) || isabstracttype(T) && !(T <: Union{Tuple,NamedTuple}) ? 0 : Base.datatype_fieldcount(T)

# the types a parameterized type may be, one for each combination of the values that reach its parameters; nothing where one
# is unknown, or past the limit
@quarantine pin"julia/src/builtins.c:1547 jl_f_apply_type" "the types made of the type values that reach a call, which dart's analysis, whose types are no values, has none of" Core.fieldtype function flow_applied(flow::TypeFlow, ci::Core.CodeInstance, src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState}, e::Expr, seen::BitSet)::Union{FlowSet,Nothing}
    local parts = Vector{Any}[]
    for a in e.args[2:end]
        local c = flow_const(a, src, sp)
        c === nothing || (push!(parts, Any[c.value]); continue)
        # a field's type at a position, or of a name, run time gives is any field's
        length(parts) == 1 && flow_const(e.args[1], src, sp) === Some{Any}(Core.fieldtype) && flow_type(a, src, sp) in (Int, Symbol) &&
            begin
                local counts = Any[flow_field_count(T) for T in only(parts)]
                any(isnothing, counts) && return nothing
                push!(parts, collect(Any, 1:maximum(counts; init = 0)))
                continue
            end
        local s = FlowSet()
        flow_of!(s, flow, ci, src, sp, a, copy(seen))
        all(T -> Base.isType(T) && !Core.Compiler.has_free_typevars(T.parameters[1]), s) || return nothing
        push!(parts, Any[T.parameters[1] for T in s])
    end
    flow_count(parts) > MAX_CASES_PER_CALL && return nothing
    local out = FlowSet()
    for values in Iterators.product(parts...)
        # a combination its bounds refuse raises Julia's TypeError
        try
            local made = something(flow_const(e.args[1], src, sp))(values...)
            push!(out, Core.Typeof(made))
        catch
        end
    end
    return out
end

# a type value as its kind, which is all a tuple's own type says of it, (Int,) a Tuple{DataType}; any other type as it is
@quarantine pin"julia/src/jltypes.c:2477 jl_inst_arg_tuple_type" "a tuple's run-time type, whose parameters are its values' typeof" Core.typeof flow_erased(@nospecialize(T))::Type =
    Base.isType(T) && !(T.parameters[1] isa TypeVar) ? typeof(T.parameters[1]) : T

# How deep tuples are followed in one another, and how deep a type holds them. A list whose tuples hold what the list holds has no end of
# them; Julia's inference limits the depth of the types it makes for the same reason (tuple_depth of limit_type_size)
@quarantine pin"julia/Compiler/src/typelimits.jl:17 limit_type_size" "how deep the type of a tuple in a tuple is followed" Core.Int64 const MAX_TUPLE_DEPTH = Core.Int64(3)
@quarantine pin"julia/Compiler/src/typelimits.jl:17 limit_type_size" "how deep a type holds tuples in one another" Base.unwrapva function flow_depth(@nospecialize(T))::Int
    T isa Union && return max(flow_depth(T.a), flow_depth(T.b))
    T isa DataType && T <: Tuple && !(T <: UnknownFlow) || return 0
    return 1 + maximum(p -> flow_depth(Base.unwrapva(p)), T.parameters; init = 0)
end
# how deep a type holds named tuples in one another. A named tuple's fields are read by the names of its type, so none stands for many as a
# tuple does: a loop that puts each in the next makes types without end, and past this many the tuple they are made of is followed no more
@quarantine pin"julia/Compiler/src/typelimits.jl:17 limit_type_size" "how deep the type of a named tuple in a named tuple is followed" Core.Int64 const MAX_NAMED_DEPTH = Core.Int64(8)
@quarantine pin"julia/Compiler/src/typelimits.jl:17 limit_type_size" "how deep a type holds named tuples in one another" Core.NamedTuple function flow_named_depth(@nospecialize(T))::Int
    T isa Union && return max(flow_named_depth(T.a), flow_named_depth(T.b))
    T isa DataType && T <: NamedTuple && isconcretetype(T) || return 0
    return 1 + maximum(flow_named_depth, fieldtypes(T); init = 0)
end
# an element of a new tuple, one too deep, or of more types than a call is made apart for, as the tuple type of its length alone, whose
# fields hold what its own do. Unions in a tuple in a tuple are what no question about a type may meet: jl_subtype tries each with each,
# in a time that doubles with every one
@quarantine pin"julia/Compiler/src/typelimits.jl:17 limit_type_size" "a tuple type past the depth limit is widened" Core.Tuple function flow_widened!(flow::TypeFlow, @nospecialize(T))::Type
    local many = flow_combinations(T) > MAX_TUPLE_TYPES
    # one of open length has no fields to hold what it does: the field it is put in keeps it
    Base.isvatuple(T) && return many ? Tuple : T
    flow_depth(T) >= MAX_TUPLE_DEPTH || many || return T
    local wide = Tuple{Any[Any for _ in T.parameters]...}
    # once in a pass: where a field of T grows after, the body read here is read again in the next (flow.readers)
    T in flow.widened && return wide
    push!(flow.widened, T)
    flow_fill!(flow, flow_alone(wide), Any[flow_element(flow, flow_alone(T), k) for k in 1:fieldcount(T)])
    return wide
end

# whether a tuple's field of type `declared` may hold a value of type `E`. A tuple type of many is not asked about: it fits where it is one of
# the types declared, and where one of them is a tuple type of its length, or any value's, it may
@quarantine pin"julia/src/subtype.c:2348 jl_subtype" "whether a value fits a field, answered of a tuple type of many by its length" Base.uniontypes function flow_fits(@nospecialize(E), @nospecialize(declared))::Bool
    flow_combinations(E) > MAX_TUPLE_TYPES || return E <: declared
    for D in Base.uniontypes(declared)
        (D === E || D === Any || D === Tuple || D isa DataType && D <: Tuple && (Base.isvatuple(D) || Base.isvatuple(E) || fieldcount(D) == fieldcount(E))) && return true
    end
    return false
end

# What a new tuple holds, by the types it may have: its type names each element's but a type value's, of which it says the kind alone, so
# those are kept by its fields, as dart keeps a record's. `parts` are the types of each element
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1173 _FieldValue" "a tuple's fields hold the type values its type does not name, dart's _FieldValue of a record's field" Core.fieldtype function flow_fill!(flow::TypeFlow, made::FlowSet, parts::Vector)::Nothing
    for V in made
        V isa DataType && V <: Tuple && !(V <: UnknownFlow) && !Base.isvatuple(V) || continue
        local open = false
        for k in 1:fieldcount(V)
            local declared = fieldtype(V, k)
            flow_settled(declared) && continue
            open |= !flow_listed(declared) || any(T -> !(T <: UnknownFlow) && flow_kind(flow_erased(T)), parts[k])
            # (loops here and in flow_from_joins: a closure that captures a type has a type of its own, looked up as in flow_alone)
            local fitting = FlowSet()
            for T in parts[k]
                (T <: UnknownFlow || flow_fits(flow_erased(T), declared)) && flow_keep!(fitting, parts[k], T)
            end
            flow_join!(flow, flow.slots, FieldSlot(V, k), fitting)
        end
        open && !isconcretetype(V) || continue
        # a tuple of one type for many may be read as one of those it stands for (flow_read!)
        local known = get!(Vector{DataType}, flow.joins, fieldcount(V))
        any(J -> J === V, known) && continue
        push!(known, V)
        flow.changed = true
        haskey(flow.joined_for, fieldcount(V)) && union!(flow.stale, flow.joined_for[fieldcount(V)])
    end
    return nothing
end

# The union of these types. Julia's own takes `Tuple{T}` into `Tuple{T,T,Vararg{T}}`, leaves nothing in its place, and reads that place for the
# next such type: `Union{Tuple{Int}, Tuple{String}, Tuple{Int,Int,Vararg{Int}}, Tuple{String,String,Vararg{String}}}` ends the process, in Julia
# 1.12.7 and by itself. Each is taken in here first, so that Julia finds none to take
@quarantine pin"julia/src/jltypes.c:599 merge_vararg_unions" "Union{Tuple{T}, Tuple{T,T,Vararg{T}}} is Tuple{T,Vararg{T}}; Julia's reads a type it removed where two are so merged" Base.uniontypes function flow_united(types)::Type
    local parts = Any[]
    for T in types
        append!(parts, Base.uniontypes(T))
    end
    local least(@nospecialize(T)) = T isa DataType && T <: Tuple && length(T.parameters) > 1 && Base.isvatuple(T) &&
        all(p -> p === Base.unwrapva(T.parameters[end]), T.parameters[1:end-1]) ? length(T.parameters) - 1 : 0
    local longer = filter(T -> least(T) > 0, parts)
    isempty(longer) && return Union{parts...}
    filter!(T -> least(T) == 0, parts)
    for M in longer
        local n, T = least(M), Base.unwrapva(M.parameters[end])
        while n > 0
            local k = findfirst(P -> P === Tuple{Any[T for _ in 1:n-1]...}, parts)
            k === nothing && break
            deleteat!(parts, k)
            n -= 1
        end
        push!(parts, Tuple{Any[T for _ in 1:n]..., Vararg{T}})
    end
    return Union{parts...}
end

# the one type of a tuple of values of many types, each element any of its own: a tuple held where its type is open is the record of its
# length whatever they are
@quarantine pin"julia/src/jltypes.c:2477 jl_inst_arg_tuple_type" "one tuple type for many, past a few of them" Core.Tuple function flow_joined(flow::TypeFlow, parts::Vector)::DataType
    flow.joined = true
    # counted before any union is made: to make one Julia asks of each two members whether one is a subtype of the other, in a time that
    # doubles with each union in a tuple in it
    local whole = foldl((n, part) -> min(n * sum(T -> flow_combinations(flow_erased(T)), part; init = 0), 1_000_000), parts; init = 1)
    whole > MAX_CASES_PER_CALL || return flow_owner(Tuple{(flow_united(Any[flow_erased(T) for T in part]) for part in parts)...})::DataType
    # Past the combinations a call can be made for apart, a union tells a call nothing, but it tells tuples apart: the columns of a table and
    # what was looked up in each, both `Any`, would be tuples of one type, and each hold what the other does. So elements of a few types in all
    # are each a union of them all, a type that grows no oftener than they are
    local all_of = flow_distinct(Any[flow_erased(T) for part in parts for T in part])
    length(all_of) <= MAX_LOOKUP_TYPES && all(T -> isconcretetype(T) && !(T <: Tuple), all_of) &&
        return flow_owner(Tuple{(length(part) == 1 ? flow_erased(only(part)) : flow_united(all_of) for part in parts)...})::DataType
    # an element of many types is of the type Julia joins
    # them to, its own kept by the field. An element of a few stays a union of them, but where the tuple is of too many all the same, as ten
    # elements of three each are of 59,049
    local joined(part) = foldl(typejoin, (flow_erased(T) for T in part))
    local kept = Any[length(part) > Core.Compiler.MAX_TYPEUNION_LENGTH ? joined(part) : flow_united(Any[flow_erased(T) for T in part]) for part in parts]
    flow_combinations(Tuple{kept...}) > MAX_CASES_PER_CALL && (kept = Any[joined(part) for part in parts])
    return flow_owner(Tuple{kept...})::DataType
end

# how many tuples of one type each a tuple type of unions stands for, those of the tuples in it with them, counted as flow_count does.
# Asked of the same types at each pass, so each is counted once, by plain loops: a function given a type is compiled for that type
@quarantine pin"julia/base/lock.jl:950 OncePerTask" "each type is counted once for the task that compiles, never in the package's image" Base.OncePerTask const COUNTED_TYPES =
    Base.OncePerTask{IdDict{DataType,Int}}(IdDict{DataType,Int})
@quarantine pin"julia/Compiler/src/typeutils.jl:296 unioncomplexity" "how much a type's unions, one in another, make of it" Base.isvatuple function flow_combinations(@nospecialize(T))::Int
    T isa DataType && T <: Tuple || return 1
    local counted = COUNTED_TYPES()
    local n = get(counted, T, 0)
    n > 0 && return n
    # one of open length by the types its elements may be of
    local open = Base.isvatuple(T)
    n = open ? 0 : 1
    for p in T.parameters
        local held = 0
        for part in Base.uniontypes(open ? Base.unwrapva(p) : p)
            held = min(held + flow_combinations(part), 1_000_000)
        end
        n = min(open ? n + held : n * held, 1_000_000)
    end
    return counted[T] = max(n, 1)
end

# the run-time types of a tuple of values inference left abstract: one for each combination of its elements' types, each
# holding exactly those types, so reading a field of one needs no slot; past a few, one type for them all, whose elements are any of
# theirs. Nothing where an element is unknown, or, each combination apart, past the limit
@quarantine pin"julia/src/jltypes.c:2477 jl_inst_arg_tuple_type" "a tuple's run-time type is the tuple of its elements' types; Julia differs: dart's analysis gives every record of a shape one class" Core.Tuple function flow_tuples(flow::TypeFlow, ci::Core.CodeInstance, src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState}, e::Expr, seen::BitSet)::Union{Nothing,FlowSet}
    local parts = Vector{Any}[]
    for k in 2:length(e.args)
        local s = FlowSet()
        flow_of!(s, flow, ci, src, sp, e.args[k], copy(seen))
        any(t -> t <: UnknownFlow || flow_named_depth(t) > MAX_NAMED_DEPTH, s) && return nothing
        # by their kinds, as the tuple's type has them: which types they are its fields keep (flow_fill!)
        push!(parts, flow_distinct(Any[flow_widened!(flow, flow_erased(T)) for T in s]))
    end
    local combinations = flow_count(parts)
    if combinations > MAX_TUPLE_TYPES && !flow.apart
        return flow_alone(flow_joined(flow, parts))
    end
    combinations > MAX_CASES_PER_CALL && return nothing
    return union!(FlowSet(), (flow_owner(Tuple{types...})::DataType for types in Iterators.product(parts...)))
end

# why flow_tuples found none: what makes an element unknown, or the combinations past the limit. A value unknown because
# another is keeps that one's reason, never a reason made of it: one made anew each time a recursive body is read would be a
# new member of the set each time, and the analysis would not end
@quarantine pin"pkg/vm/lib/transformations/type_flow/types.dart:1736 UnknownType" "what the refusal of a call says of a tuple the analysis cannot follow" Core.String function flow_tuples_why(flow::TypeFlow, ci::Core.CodeInstance, src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState}, e::Expr, seen::BitSet)::String
    for k in 2:length(e.args)
        local s = FlowSet()
        flow_of!(s, flow, ci, src, sp, e.args[k], copy(seen))
        for t in flow_sorted(flow, s)
            t <: UnknownFlow && return String(t.parameters[1]::Symbol)
            flow_named_depth(t) > MAX_NAMED_DEPTH && return "a named tuple in $(flow_text(flow, Core.Compiler.get_ci_mi(ci).def)) that holds named tuples more than $MAX_NAMED_DEPTH deep, a type of its own at each"
        end
    end
    return "a tuple in $(flow_text(flow, Core.Compiler.get_ci_mi(ci).def)) of more than $MAX_CASES_PER_CALL combinations of types"
end

# the tuple a splat into Julia's tuple builtin makes (jl_f__apply_iterate then jl_f_tuple), its length known only at run
# time: the type of every such tuple of the values its segments hold. Why there is none where a segment's values are unknown
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "the type of a tuple gathered from segments" Core.Tuple function flow_gathered(flow::TypeFlow, ci::Core.CodeInstance, src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState}, e::Expr, seen::BitSet)::Union{String,Type}
    local elements, unknown = FlowSet(), "a splat of values of unknown type"
    for a in e.args[4:end]
        # the plain arguments beside a splat, which Julia's inliner gathers in an svec
        local listed = a isa Core.SSAValue ? flow_rhs(src.code[a.id]) : nothing
        if Meta.isexpr(listed, :call) && flow_const(listed.args[1], src, sp) === Some{Any}(Core.svec)
            foreach(value -> flow_of!(elements, flow, ci, src, sp, value, copy(seen)), listed.args[2:end])
            continue
        end
        local reach = FlowSet()
        flow_of!(reach, flow, ci, src, sp, a, copy(seen))
        for S in reach
            S isa DataType && !(S <: UnknownFlow) || return unknown
            if S <: Tuple
                # an element of a declared type that names no concrete one is what the tuples of the type hold there
                for (k, p) in enumerate(S.parameters)
                    if flow_listed(Base.unwrapva(p)) || Base.isvatuple(S) && flow_elemental(Base.unwrapva(p))
                        flow_add!(elements, Base.unwrapva(p))
                    elseif Base.isvarargtype(p)
                        return unknown
                    else
                        flow_read!(elements, flow, FieldSlot(S, k))
                    end
                end
            elseif S <: Union{Array,GenericMemory}
                flow_known(eltype(S)) ? flow_add!(elements, eltype(S)) : flow_elements!(elements, flow, S, flow_made(reach, S))
            else
                return unknown
            end
        end
    end
    any(t -> t <: UnknownFlow, elements) && return unknown
    # a tuple of open length keeps its elements' types itself, so none may be one that stands for many: flow_widened! could not say which
    any(T -> Base.isvatuple(T) && flow_combinations(T) > MAX_TUPLE_TYPES, elements) && return "a splat of tuples of open length, each of values of many types,"
    local told = FlowSet()
    for T in elements
        push!(told, flow_widened!(flow, T))
    end
    # its type lists them, and Julia asks of two such whether they are equal in a time that doubles with each: of 44 it did not end
    local listed = sum(flow_combinations, told; init = 0)
    listed > MAX_GATHERED_TYPES && return "a splat into a tuple of open length, of values of $listed types ($MAX_GATHERED_TYPES at most),"
    return isempty(told) ? Tuple{} : Tuple{Vararg{flow_union(told)}}
end

# what these arrays of one type hold: an array's elements are its memory's
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1173 _FieldValue" "the types an array's elements are of" Core.GenericMemory function flow_elements!(out::FlowSet, flow::TypeFlow, @nospecialize(S), ids::BitSet)::Nothing
    local memories = FlowSet()
    S <: Array ? flow_take!(memories, flow, PooledSlot(S, 1, ids), fieldtype(S, 1)) : flow_instance!(memories, S, ids)
    for M in memories
        flow_take!(out, flow, PooledSlot(GenericMemory{M.parameters...}, 0, flow_made(memories, M)), eltype(S))
    end
    return nothing
end

@quarantine pin"julia/src/rtutils.c:189 jl_bounds_error" "the one body of a runtime raiser, which takes a value of any type" Base.only flow_raiser(flow::TypeFlow, path::Tuple{Vararg{Symbol}}, name::Symbol)::Core.MethodInstance =
    _entry_specialization(only(methods(_runtime_entry_function(@__MODULE__, path, name)::Function)).sig, flow.world)::Core.MethodInstance

# what a MethodError raised for a call of the types `f` and `args` holds, given to the runtime's thrower as its arguments
@quarantine pin"julia/src/gf.c:3057 jl_method_error" "the function and the arguments' tuple a MethodError holds" Core.MethodInstance function flow_method_error!(flow::TypeFlow, fs::FlowSet, args::Union{Nothing,FlowSet}, why::String = "")::Nothing
    local thrower = flow_raiser(flow, (), :throw_method_error)::Core.MethodInstance
    flow_join!(flow, flow.params, (thrower, 2, 0), fs)
    args === nothing && (args = FlowSet(); flow_unknown!(args, isempty(why) ? "the arguments of a call with no method" : why))
    for T in args
        flow.apart || T <: UnknownFlow || !(T <: Tuple) || unsized(T) ? flow_join!(flow, flow.params, (thrower, 3, 0), flow_alone(T)) : push!(get!(FlowSet, flow.refused, length(T.parameters)), T)
    end
    return nothing
end
# the types of the `k`th element of tuples of these types, the type values among them by what their fields hold
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1173 _FieldValue" "the types a tuple's field holds, dart's _FieldValue.getValue" Core.fieldtype function flow_element(flow::TypeFlow, tuples::FlowSet, k::Int)::FlowSet
    local out = FlowSet()
    for T in tuples
        local declared = fieldtype(T, k)
        flow_known(declared) ? flow_take!(out, flow, FieldSlot(T, k), declared) : union!(out, flow_held(flow, flow.slots, FieldSlot(T, k)))
    end
    return out
end
# The arguments' tuples a pass's MethodErrors hold, given to their thrower after it: each combination of a refused call's types is a
# tuple of its own, so past a few the tuples of a length are one type, as those a program makes are (flow_tuples)
@quarantine pin"julia/src/gf.c:3057 jl_method_error" "one tuple type for the arguments of many calls refused" Core.fieldtype function flow_refused!(flow::TypeFlow)::Nothing
    for L in sort!(collect(keys(flow.refused)))
        local held = flow.refused[L]
        local given = held
        if length(held) > MAX_TUPLE_TYPES
            given = flow_alone(flow_joined(flow, Any[flow_distinct(Any[U for T in held for U in Base.uniontypes(fieldtype(T, k))]) for k in 1:L]))
            flow_fill!(flow, given, Any[flow_element(flow, held, k) for k in 1:L])
        end
        flow_join!(flow, flow.params, (flow_raiser(flow, (), :throw_method_error)::Core.MethodInstance, 3, 0), given)
    end
    return nothing
end

# the checks the code generator writes into a body, and the runtime's raiser each fails to, with the position of the value it
# is given: an index out of bounds, a value not of its place's type, and a failed typeassert or an operand that is no type.
# No statement calls them, so the values they raise with are read from the statements whose checks they are (flow_checked)
@quarantine pin"pkg/vm/lib/transformations/type_flow/native_code.dart:144 PragmaEntryPointsVisitor.visitProcedure" "dart's entry points take whatever is allocated; Julia differs: an error's fields are printed by the methods of their types, so what reaches them is followed" Core.Symbol const GENERATED_RAISERS = Tuple{Tuple{Vararg{Symbol}},Symbol,Int,Core.Symbol}[
    ((), :throw_bounds_error, 2, :bounds), ((), :jl_type_error, 4, :value), ((), :throw_field_name_error, 2, :name), ((:Runtime,), :_TypeError__throw_as_check_error, 2, :assert),
    ((:Runtime,), :_as_subtype, 2, :assert), ((:Runtime,), :_as_interface_subtype0, 2, :assert),
    ((:Runtime,), :_throw_interface_type_as_check_error0, 2, :assert), ((), :jl_typechk_type, 3, :assert),
    # the scope a region's enter stores in the task, and the one before it, which its leave and a catch store again
    ((), :jl_enter_scope, 2, :scope), ((), :jl_set_scope, 2, :scope)]

# the operands a statement's generated checks may raise with, each with its check's kind
@quarantine pin"julia/src/codegen.cpp:4064 emit_builtin_call" "the checks of a builtin's operands, where their static types do not prove them" Core.typeassert function flow_checked(@nospecialize(e), src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState})::Vector{Pair{Core.Symbol,Any}}
    local out = Pair{Core.Symbol,Any}[]
    local fits(@nospecialize(a), @nospecialize(T)) = flow_type(a, src, sp) <: T
    if e isa Core.GotoIfNot
        fits(e.cond, Bool) || push!(out, :value => e.cond)
    elseif e isa Core.EnterNode && isdefined(e, :scope)
        push!(out, :scope => e.scope, :scope => nothing)
    elseif Meta.isexpr(e, :new)
        local T = flow_type(e.args[1], src, sp)
        T = Base.isType(T) ? T.parameters[1] : T
        for k in 2:length(e.args)
            T isa DataType && isconcretetype(T) && fits(e.args[k], fieldtype(T, k - 1)) || push!(out, :value => e.args[k])
        end
    elseif Meta.isexpr(e, :call) && (f = flow_const(e.args[1], src, sp)) !== nothing
        local g = something(f)
        # cglobal's operand may be an expression of a name and its library, no value
        local o = length(e.args) > 1 && g !== Core.Intrinsics.cglobal ? flow_type(e.args[2], src, sp) : Any
        # a check its own constant flag leaves out
        local unchecked(n::Int) = length(e.args) >= n && flow_const(e.args[n], src, sp) === Some{Any}(false)
        g === Core.getfield && !fits(e.args[3], Union{Int,Symbol}) && push!(out, :name => e.args[3])
        if g === Core.getfield || g === Core.setfield!
            # a field its name asks for is there or raises the type's FieldError; one of a known struct is in bounds or not
            local k = flow_const(e.args[3], src, sp)
            (k === nothing ? fits(e.args[3], Symbol) || g === Core.getfield && fits(e.args[3], Int) && unchecked(4) : something(k) isa Symbol || isconcretetype(o) && 1 <= something(k) <= fieldcount(o)) || push!(out, :bounds => e.args[2])
        elseif g === Core._svec_ref || g === Core.memoryrefnew && length(e.args) > 2 && !unchecked(4) || (g === Core.memoryrefget && !unchecked(4)) || (g === Core.memoryrefset! && !unchecked(5))
            push!(out, :bounds => e.args[2])
        end
        if g === Core.setfield!
            local k = flow_const(e.args[3], src, sp)
            local ft = isconcretetype(o) && o isa DataType && k !== nothing && something(k) isa Union{Int,Symbol} && Base.hasfield(o, something(k) isa Int ? get(fieldnames(o), something(k), :_) : something(k)) ?
                fieldtype(o, something(k)) : Union{}
            fits(e.args[4], ft) || push!(out, :value => e.args[4])
        elseif g === Core.memoryrefset!
            fits(e.args[3], o isa DataType && o <: GenericMemoryRef && isconcretetype(o) ? o.parameters[2] : Union{}) || push!(out, :value => e.args[3])
        elseif g === Core._typevar
            append!(out, (:value => a for a in e.args[2:end]))
        end
        if g in (Core.memoryrefget, Core.memoryrefset!, Core.memoryrefnew, Core.memoryrefoffset, Core.memoryref_isassigned)
            fits(e.args[2], Union{GenericMemoryRef,GenericMemory}) || push!(out, :value => e.args[2])
        elseif g === Core.typeassert
            local asserted = flow_const(e.args[3], src, sp)
            asserted !== nothing && something(asserted) isa Type && fits(e.args[2], something(asserted)) || push!(out, :assert => e.args[2])
        elseif g === Core.isa || g === Core.:(<:)
            for a in (g === Core.isa ? e.args[3:end] : e.args[2:end])
                fits(a, Type) || push!(out, :assert => a)
            end
        end
    end
    return out
end

# the types that reach the owner of a field access. A value that reaches itself through the field (a list's next) is a loop (flow_trace!)
@quarantine pin"pkg/vm/lib/transformations/type_flow/summary.dart:84 Parameter" "the receiver's types, dart's receiver argument of a field read, a set of its own" Base.copy function flow_owners(flow::TypeFlow, ci::Core.CodeInstance, src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState}, @nospecialize(a), seen::BitSet)::FlowSet
    local s = FlowSet()
    flow_of!(s, flow, ci, src, sp, a, copy(seen))
    return s
end

# whether an intrinsic answers a value of its first operand's type, as Julia's inference says of it
@quarantine pin"julia/Compiler/src/tfuncs.jl:2759 builtin_tfunction" "the intrinsics whose answer inference gives their first operand's type" Core.IntrinsicFunction flow_first_operand(f::Core.IntrinsicFunction)::Bool =
    (id = Int(reinterpret(Int32, f)) + 1; isassigned(Core.Compiler.T_IFUNC, id) &&
        Core.Compiler.T_IFUNC[id][3] in (Core.Compiler.math_tfunc, Core.Compiler.shift_tfunc, Core.Compiler.and_int_tfunc, Core.Compiler.or_int_tfunc, Core.Compiler.not_tfunc))

@quarantine pin"pkg/vm/lib/transformations/type_flow/summary_collector.dart:553 SummaryCollector" "the types that reach an operand: its static type where that names them all, else what flows to it (flow_trace!)" Base.union! function flow_of!(out::FlowSet, flow::TypeFlow, ci::Core.CodeInstance, src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState}, @nospecialize(a), seen::BitSet)::Nothing
    local t = flow_type(a, src, sp)
    flow_settled(t) && return flow_add!(out, t)
    if flow_known(t)
        # of types it names, arrays among them: which ones is followed
        local held = flow_const(a, src, sp)
        held === nothing || (flow_object!(out, flow, held.value); return nothing)
        local found = FlowSet()
        flow_trace!(found, flow, ci, src, sp, a, t, seen)
        return flow_named!(out, found, t, false)
    end
    t <: Type || return flow_trace!(out, flow, ci, src, sp, a, t, seen)
    # a type value: the types that reach it, or where one cannot be followed, whatever is of the kinds its static type has
    local traced = FlowSet()
    flow_trace!(traced, flow, ci, src, sp, a, t, seen)
    local lost = findfirst(x -> x <: UnknownFlow, collect(traced))
    lost === nothing || flow_dropped!(flow, String(collect(traced)[lost].parameters[1]::Symbol))
    union!(out, lost === nothing ? traced : flow_kinds(t))
    return nothing
end

@quarantine pin"pkg/vm/lib/transformations/type_flow/summary_collector.dart:553 SummaryCollector" "the types that reach an operand, followed back through its definition as dart's summary of a body does; Julia differs: the body is SSA already, so its statements are the summary" Core.SSAValue function flow_trace!(out::FlowSet, flow::TypeFlow, ci::Core.CodeInstance, src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState}, @nospecialize(a), @nospecialize(t), seen::BitSet)::Nothing
    local mi = Core.Compiler.get_ci_mi(ci)
    if a isa Core.Argument
        # the tuple a varargs method gathers its trailing arguments in, slot 0
        return flow_parameter!(out, flow, mi, flow_is_varargs(mi, a.n) ? 0 : a.n)
    end
    a isa Core.SSAValue || return flow_follow!(out, flow, ci, src, sp, a, t, seen)
    # each statement once in a walk of its body, as dart's summary has one value for it: one many tuples and reads reach would else be
    # followed again on each path to it. One met while it is followed, a loop's tuple of its own last value, answers its types as they
    # stand, and the outermost is followed again until none of these grows: what it answers is then the same whatever was asked before it,
    # so the rewriting of a call finds what the passes found. What was followed through one still in a loop is not kept
    flow.tracing === ci || (empty!(flow.traced); empty!(flow.loops); flow.tracing = ci)
    if !haskey(flow.traced, a.id)
        a.id in seen && (push!(flow.cut, a.id); union!(out, get!(FlowSet, flow.loops, (ci, a.id))); return nothing)
        local outermost, before, dropped, looping = isempty(seen), copy(flow.cut), flow.dropped, flow.looping
        empty!(flow.cut)
        flow.dropped = ""
        local whole = FlowSet()
        local grew = false
        while true
            # (from nothing each time: what an earlier turn could not know yet is no answer)
            outermost && (flow.looping = false; empty!(whole))
            flow_follow!(whole, flow, ci, src, sp, a, t, outermost ? BitSet() : seen)
            # one in a loop, or reached through one, is kept as far as it is known, for whoever meets it again
            if !isempty(flow.cut)
                local known = get!(FlowSet, flow.loops, (ci, a.id))
                local n = flow_size(known)
                union!(known, whole)
                # one that grew in this turn is in a loop still: what was reached through it, itself too, is followed again in the next, not kept
                flow_size(known) == n ? delete!(flow.cut, a.id) : (flow.looping = true)
            end
            outermost && flow.looping || break
            grew = true
        end
        # what grew in a walk begun inside another's (one asks for an operand by itself) grew for that one too, which may have read it before
        outermost && (push!(seen, a.id); flow.looping = looping || grew)
        (outermost || isempty(flow.cut)) && (flow.traced[a.id] = whole => flow.dropped)
        union!(out, whole)
        outermost ? copy!(flow.cut, before) : union!(flow.cut, before)
        isempty(dropped) || (flow.dropped = dropped)
        return nothing
    end
    local whole, why = flow.traced[a.id]
    isempty(why) || flow_dropped!(flow, why)
    union!(out, whole)
    return nothing
end

# Which way a branch may go, by the types that reach what it tests: 0x01 where the test may be false, 0x02 where it may be true, neither while
# nothing has reached it. The tests are those dart's analysis evaluates, IsNull, a type check and Not (summary.dart:772 UnaryOp): here an
# identity, `isa`, `<:` of two types, and `!`. As the sets grow an answer only gains
@quarantine pin"pkg/vm/lib/transformations/type_flow/summary.dart:792 UnaryOperation" "what a test answers, by the types that reach it; Julia differs: a test is a call of a builtin" Core.isa function flow_outcome(flow::TypeFlow, ci::Core.CodeInstance, src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState}, @nospecialize(a), alive::BitSet, seen::BitSet)::UInt8
    local known = flow_const(a, src, sp)
    known === nothing || return known.value === true ? 0x02 : known.value === false ? 0x01 : 0x03
    a isa Core.SSAValue && !(a.id in seen) || return 0x03
    push!(seen, a.id)
    local e = flow_rhs(src.code[a.id])
    if e isa Core.PhiNode
        local may = 0x00
        for i in eachindex(e.values)
            e.edges[i] == 0 || Int(e.edges[i]) in alive || continue
            may |= isassigned(e.values, i) ? flow_outcome(flow, ci, src, sp, e.values[i], alive, copy(seen)) : 0x03
        end
        return may
    end
    e isa Core.PiNode && return flow_outcome(flow, ci, src, sp, e.val, alive, seen)
    local f = Meta.isexpr(e, :call) ? flow_const(e.args[1], src, sp) : nothing
    f === nothing && return 0x03
    if f.value === Core.Intrinsics.not_int && length(e.args) == 2
        local may = flow_outcome(flow, ci, src, sp, e.args[2], alive, seen)
        return (may & 0x01) << 1 | may >> 1
    end
    (f.value === Core.isa || f.value === Core.:(===) || f.value === Core.:(<:)) && length(e.args) == 3 || return 0x03
    local dropped = flow.dropped
    local left, right = FlowSet(), FlowSet()
    flow_of!(left, flow, ci, src, sp, e.args[2], BitSet())
    local tested = f.value === Core.isa ? flow_const(e.args[3], src, sp) : nothing
    f.value === Core.isa || flow_of!(right, flow, ci, src, sp, e.args[3], BitSet())
    flow.dropped = dropped
    f.value === Core.isa && !(tested !== nothing && tested.value isa Type) && return 0x03
    (any(T -> T <: UnknownFlow, left) || any(T -> T <: UnknownFlow, right) || length(left) * length(right) > 10 * MAX_CASES_PER_CALL) && return 0x03
    local may = 0x00
    for T in left
        if f.value === Core.isa
            may |= flow_tested(T, tested.value)
        else
            for S in right
                may |= f.value === Core.:(===) ? flow_same(T, S) : flow_under(T, S)
                may == 0x03 && return may
            end
        end
        may == 0x03 && return may
    end
    return may
end
# whether a value of a type of a set is of the type it is tested for
@quarantine pin"pkg/vm/lib/transformations/type_flow/summary.dart:678 TypeCheck" "a type check of one type of a set" Base.typeintersect function flow_tested(@nospecialize(T), @nospecialize(tested))::UInt8
    if Base.isType(T)
        T.parameters[1] isa TypeVar && return 0x03
        return T.parameters[1] isa tested ? 0x02 : 0x01
    end
    T <: tested && return 0x02
    return isconcretetype(T) && !flow_kind(T) || typeintersect(T, tested) === Union{} ? 0x01 : 0x03
end
# whether a value of one type of a set may be, or must be, that of another's
@quarantine pin"julia/src/builtins.c:243 jl_egal__bitstag" "two values of these types compared" Base.issingletontype function flow_same(@nospecialize(T), @nospecialize(S))::UInt8
    local types = Base.isType(T) + Base.isType(S)
    if types == 2
        local x, y = T.parameters[1], S.parameters[1]
        x isa DataType && y isa DataType && isconcretetype(x) && isconcretetype(y) || return 0x03
        return x === y ? 0x02 : 0x01
    elseif types == 1
        local x, other = Base.isType(T) ? (T.parameters[1], S) : (S.parameters[1], T)
        return x isa TypeVar || !(x isa Type) || typeof(x) === other ? 0x03 : 0x01
    end
    T === S && return Base.issingletontype(T) ? 0x02 : 0x03
    return T isa DataType && S isa DataType && (T.name !== S.name && !isabstracttype(T) && !isabstracttype(S) || isconcretetype(T) && isconcretetype(S)) ? 0x01 : 0x03
end
# whether a type value is a subtype of another
@quarantine pin"julia/src/builtins.c:572 jl_f_issubtype" "two type values compared" Base.isType function flow_under(@nospecialize(T), @nospecialize(S))::UInt8
    Base.isType(T) && Base.isType(S) && T.parameters[1] isa Type && S.parameters[1] isa Type || return 0x03
    return T.parameters[1] <: S.parameters[1] ? 0x02 : 0x01
end
"""
    flow_alive!(flow, ci, src, sp) -> BitSet

The statements of a body that may run, by the ways its branches may go for the types that reach them. Dart gives each statement of a summary
the condition it runs under, and one whose condition is false, or not known yet, is skipped (summary.dart:1067 Summary.apply); here a body
keeps its branches, so a statement runs where a way to it does. What does not run stores, calls and answers nothing.
"""
@quarantine pin"pkg/vm/lib/transformations/type_flow/summary.dart:1026 Summary" "the statements that run, dart's by the condition of each; Julia differs: a body is its control flow graph" Core.GotoIfNot function flow_alive!(flow::TypeFlow, ci::Core.CodeInstance, src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState})::BitSet
    local alive = get!(BitSet, flow.alive, (ci, flow.context))
    push!(alive, 1)
    while true
        local held = length(alive)
        for pc in eachindex(src.code)
            pc in alive || continue
            local e = src.code[pc]
            if e isa Core.GotoNode
                push!(alive, e.label)
            elseif e isa Core.GotoIfNot
                local may = flow_outcome(flow, ci, src, sp, e.cond, alive, BitSet())
                may & 0x01 == 0 || push!(alive, e.dest)
                may & 0x02 == 0 || push!(alive, pc + 1)
            elseif !(e isa Core.ReturnNode)
                e isa Core.EnterNode && e.catch_dest != 0 && push!(alive, e.catch_dest)
                pc < length(src.code) && push!(alive, pc + 1)
            end
        end
        length(alive) == held && return alive
        # what was followed took the edges of a phi that ran before: it is followed again
        flow.tracing = nothing
    end
end
# whether a statement of a body may run in any context the body is entered in; where the analysis did not run to its end, each may
@quarantine pin"pkg/vm/lib/transformations/type_flow/summary.dart:333 Call" "whether a statement was found to run, dart's kReachable" Base.any flow_runs(flow::TypeFlow, ci::Core.CodeInstance, pc::Int)::Bool =
    !flow.rested || any(c -> !haskey(flow.alive, (ci, c)) || pc in flow.alive[(ci, c)], flow_contexts(flow, Core.Compiler.get_ci_mi(ci)))
# the instances a body calls, whether or not the call may run; and the methods whose address it takes, which C, or the host, may call
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:2008 TypeFlowAnalysis" "the calls of a body, listed once; Julia differs: a body is in the closed world before the analysis finds whether a call reaches it" Base.methods function flow_list!(flow::TypeFlow, ci::Core.CodeInstance, src::Core.CodeInfo, table::WasmMethodTable)::Nothing
    ci in flow.listed && return nothing
    push!(flow.listed, ci)
    local sp = Core.Compiler.sptypes_from_meth_instance(Core.Compiler.get_ci_mi(ci))
    for pc in eachindex(src.code)
        local e = flow_rhs(src.code[pc])
        if Meta.isexpr(e, :invoke) || Meta.isexpr(e, :invoke_modify)
            push!(flow.called, flow_target(e.args[1]))
        elseif Meta.isexpr(e, :call) && src.ssavaluetypes isa Vector{Any} && src.ssavaluetypes[pc] === Union{}
            local thrower = _must_throw_resolution(src, sp, pc, table)
            thrower isa Core.MethodInstance && push!(flow.called, thrower)
        elseif Meta.isexpr(e, :cfunction)
            local f = flow_const(e.args[2], src, sp)
            f === nothing || foreach(m -> push!(flow.entries, m), Base.methods(f.value isa QuoteNode ? f.value.value : f.value))
        end
    end
    return nothing
end
# Whether no statement that may run calls a body: dart analyses a procedure when a call reaches it. One no statement calls at all is a root, and so are
# the entries, what C may call, and the runtime's ports, which foreign calls become (check_subset)
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:2008 TypeFlowAnalysis" "whether no call reaches a body, dart's isMemberUsed the other way round" Core.isdefined function flow_unreached(flow::TypeFlow, mi::Core.MethodInstance)::Bool
    mi in flow.called && !(mi in flow.entered) && !(mi in flow.entries) && !(mi in flow.reached) || return false
    local m = mi.def
    return m isa Method && !(m in flow.entries) && !isdefined(m, :ccallable)
end
# a call that may run enters a body
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:2008 TypeFlowAnalysis" "a procedure a call reaches is analysed" Base.push! function flow_entering!(flow::TypeFlow, mi::Core.MethodInstance)::Nothing
    mi in flow.entered && return nothing
    push!(flow.entered, mi)
    flow.changed = true
    return nothing
end

@quarantine pin"pkg/vm/lib/transformations/type_flow/summary_collector.dart:553 SummaryCollector" "what one statement of a body answers, by what flows to its operands (flow_trace!)" Base.union! function flow_follow!(out::FlowSet, flow::TypeFlow, ci::Core.CodeInstance, src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState}, @nospecialize(a), @nospecialize(t::Type), seen::BitSet)::Nothing
    local mi = Core.Compiler.get_ci_mi(ci)
    local from = FlowSet()
    if a isa Core.SSAValue
        push!(seen, a.id)
        local e = flow_rhs(src.code[a.id])
        if e isa Core.PhiNode || e isa Core.PhiCNode
            # (from the ways that run to it)
            local alive = get(flow.alive, (ci, flow.context), nothing)
            for i in eachindex(e.values)
                local way = e isa Core.PhiNode ? Int(e.edges[i]) : isassigned(e.values, i) && e.values[i] isa Core.SSAValue ? e.values[i].id : 0
                alive === nothing || way == 0 || way in alive || continue
                isassigned(e.values, i) && flow_of!(from, flow, ci, src, sp, e.values[i], seen)
            end
        elseif e isa Core.PiNode || e isa Core.UpsilonNode
            isdefined(e, :val) && flow_of!(from, flow, ci, src, sp, e.val, seen)
        elseif e isa Core.SSAValue || e isa Core.Argument || e isa GlobalRef
            flow_of!(from, flow, ci, src, sp, e, seen)
        elseif Meta.isexpr(e, :invoke)
            local callee = flow_target(e.args[1])
            # fieldtype's port (src/julia/runtime/jltypes.jl): the field types of the types that reach it, where they are known
            local made = callee.def === only(methods(PACKAGE.jl_get_fieldtype)) ?
                flow_applied(flow, ci, src, sp, Expr(:call, Core.fieldtype, e.args[3:4]...), copy(seen)) : nothing
            if callee.def === only(methods(PACKAGE.Runtime.unsafe_cast))
                # the runtime's unchecked cast answers the value it is given
                flow_of!(from, flow, ci, src, sp, e.args[4], copy(seen))
            elseif callee.def === only(methods(PACKAGE.jl_new_unionall))
                # the new UnionAll, which the code generator makes: the body read here asks Julia's runtime for one, whose port is its caller
                push!(from, UnionAll)
            elseif made === nothing
                for (c, _) in flow_entered(flow, callee, k -> flow_owners(flow, ci, src, sp, e.args[k + 1], seen), ci, a.id)
                    push!(flow.asked, (callee, c))
                    union!(from, flow_held(flow, flow.results, (callee, c)))
                end
            else
                union!(from, made)
            end
        elseif Meta.isexpr(e, :call)
            local f = flow_const(e.args[1], src, sp)
            if f === nothing || !(f.value isa Core.Builtin)
                union!(from, flow_held(flow, flow.results, (ci, a.id, flow.context)))
            elseif f.value === Core.getfield && e.args[2] isa Core.Argument && flow_is_varargs(mi, e.args[2].n)
                # the argument the varargs parameter gathers at the index read, any of them where only run time knows it
                local declared = (Base.unwrap_unionall(mi.specTypes)::DataType).parameters
                local at = length(e.args) >= 3 ? flow_const(e.args[3], src, sp) : nothing
                local read = at !== nothing && at.value isa Int && at.value > 0 ? (e.args[2].n + at.value - 1 for _ in 1:1) :
                    e.args[2].n:max(length(declared), maximum(key -> key[2], keys(flow.params); init = 0))
                for k in read
                    k < length(declared) || k == length(declared) && !Core.Compiler.isvarargtype(declared[k]) || haskey(flow.params, (mi, k, flow.context)) && !((mi, k, flow.context) in flow.unpassed) || k == first(read) || continue
                    k <= length(declared) && flow_settled(declared[k]) ? flow_add!(from, declared[k]) : flow_parameter!(from, flow, mi, k)
                end
            elseif f.value === Core._svec_ref
                flow_read!(from, flow, VectorSlot())
            elseif f.value === Core.getfield || f.value === Core.memoryrefget
                local slots = flow_slots(flow, f.value, e, ci, src, sp, seen)
                if slots === nothing
                    local owners = flow_sorted(flow, flow_owners(flow, ci, src, sp, e.args[2], copy(seen)))
                    local lost = findfirst(T -> T <: UnknownFlow, owners)
                    local open = @something findfirst(flow_unread, owners) findfirst(T -> T <: Module, owners) Some(nothing)
                    lost === nothing || return flow_unknown!(out, String(owners[lost].parameters[1]::Symbol))
                    local why = open === nothing ? "" : ", which may be a $(flow_text(flow, owners[open]))"
                    return flow_unknown!(out, "a read from a value of type $(flow_text(flow, flow_type(e.args[2], src, sp))) in $(flow_text(flow, mi.def))$why")
                end
                for (key, declared) in slots
                    flow_take!(from, flow, key, declared)
                end
            elseif f.value === Core.tuple
                local made = flow_tuples(flow, ci, src, sp, e, copy(seen))
                made === nothing && return flow_unknown!(out, flow_tuples_why(flow, ci, src, sp, e, seen))
                union!(from, made)
            elseif f.value === Core.typeof
                local reach = FlowSet()
                flow_of!(reach, flow, ci, src, sp, e.args[2], copy(seen))
                for S in reach
                    # a type value's type is its kind; that of a tuple of open length only run time names
                    local V = Base.isType(S) && !(S.parameters[1] isa TypeVar) ? typeof(S.parameters[1]) : S <: UnknownFlow ? S : flow_owner(S)
                    S <: UnknownFlow || isconcretetype(V) || flow_dropped!(flow, "the type of a tuple whose elements' types only run time knows in $(flow_text(flow, mi.def))")
                    push!(from, S <: UnknownFlow ? S : isconcretetype(V) ? Core.Typeof(V) : DataType)
                end
            elseif f.value === Core.apply_type || f.value === Core.fieldtype
                local made = flow_applied(flow, ci, src, sp, e, seen)
                # a field's type is a type, whatever the struct's
                if made === nothing && f.value === Core.apply_type
                    local why = "a type made of parameters of unknown value in $(flow_text(flow, mi.def))"
                    isempty(flow.dropped) || get!(flow.roots, Symbol(why), flow.dropped)
                    return flow_unknown!(out, why)
                end
                made === nothing && flow_dropped!(flow, "the type of a field of a type only run time knows in $(flow_text(flow, mi.def))")
                union!(from, something(made, flow_kinds(Type)))
            elseif f.value === Core._apply_iterate && flow_const(e.args[3], src, sp) === Some{Any}(Core.tuple)
                local made = flow_gathered(flow, ci, src, sp, e, seen)
                made isa String && return flow_unknown!(out, "$made in $(flow_text(flow, mi.def))")
                push!(from, made)
            elseif f.value === Core.typeassert || f.value === Core.compilerbarrier || f.value === Core.ifelse
                # one of its operands: the value a typeassert checks, what a compilerbarrier hides, ifelse's either
                for k in (f.value === Core.typeassert ? (2:2) : f.value === Core.compilerbarrier ? (3:3) : (3:4))
                    flow_of!(from, flow, ci, src, sp, e.args[k], copy(seen))
                end
            elseif f.value === Core.memoryrefnew || f.value === Core.memoryrefoffset
                # a reference into the memory it is given, or beside the reference it is given (tfuncs.jl memoryref_tfunc)
                f.value === Core.memoryrefoffset && (push!(out, Int); return nothing)
                local given = FlowSet()
                flow_of!(given, flow, ci, src, sp, e.args[2], copy(seen))
                for S in given
                    S <: UnknownFlow || S <: GenericMemoryRef ? flow_keep!(from, given, S) : S <: GenericMemory && isconcretetype(S) || continue
                    S <: GenericMemory && flow_tracked(S) ? flow_instance!(from, GenericMemoryRef{S.parameters...}, flow_made(given, S)) :
                        S <: GenericMemory && push!(from, GenericMemoryRef{S.parameters...})
                end
            elseif f.value === Core.memorynew && flow_tracked(t)
                flow_instance!(from, t, flow_site!(flow, ci, a.id, t))
            elseif f.value === Core.setfield! || f.value === Core.memoryrefset!
                # a store answers the value stored
                flow_of!(from, flow, ci, src, sp, e.args[f.value === Core.setfield! ? 4 : 3], copy(seen))
            elseif f.value isa Core.IntrinsicFunction && flow_first_operand(f.value)
                # an intrinsic of numbers answers one of its first operand's type; of any other value it raises
                local given = FlowSet()
                flow_of!(given, flow, ci, src, sp, e.args[2], copy(seen))
                union!(from, filter(T -> T <: UnknownFlow || isprimitivetype(T), given))
            else
                return flow_unknown!(out, "the result of $(f.value) in $(flow_text(flow, mi.def))")
            end
        elseif Meta.isexpr(e, :new)
            local made = flow_new_types(flow, ci, src, sp, e, seen)
            # (one that ends the program answers nothing)
            made === nothing && return flow.stopping ? nothing : flow_unknown!(out, "an object of a type made at run time in $(flow_text(flow, mi.def))")
            for T in made
                flow_tracked(T) ? flow_instance!(from, T, flow_site!(flow, ci, a.id, T)) : push!(from, T)
            end
        elseif Meta.isexpr(e, :the_exception)
            flow_read!(from, flow, ThrownSlot())
        elseif flow_host_name(e) === :weakRefGet
            # the host answers an object a weak reference was made to (src/julia/runtime/gc.jl jl_weak_t), or nothing
            push!(from, Nothing)
            flow_read!(from, flow, FieldSlot(jl_weak_t, 2))
        elseif Meta.isexpr(e, :foreigncall) && flow_port(flow, e) !== nothing
            local callee = something(flow_port(flow, e))
            push!(flow.asked, (callee, 0))
            union!(from, flow_held(flow, flow.results, (callee, 0)))
        else
            flow.stopping && unmade(e, src, sp) !== nothing && return nothing
            return flow_unknown!(out, "a $(e isa Expr ? e.head : typeof(e)) statement in $(flow_text(flow, mi.def))")
        end
    elseif a isa GlobalRef
        flow_read!(from, flow, GlobalSlot(flow.world, a))
    else
        return flow_unknown!(out, "the operand $a in $(flow_text(flow, mi.def))")
    end
    for x in from
        if x <: UnknownFlow || x <: t
            flow_keep!(out, from, x)
        elseif x <: Tuple && !isconcretetype(x)
            local part = flow_within(x, t)
            part === nothing || push!(out, part)
        elseif flow_kind(x)
            # some of the types of that kind
            local part = typeintersect(x, t)
            part === Union{} || push!(out, flow_known(part) && (part isa DataType || Base.isType(part)) ? part : x)
        end
    end
    return nothing
end

# the port a foreign call of Julia's own runtime calls (src/julia/subset.jl libjulia_ports), nothing where it has none
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a foreign call of Julia's runtime is a call of its port, whose parameters take what the call passes" Base.methods function flow_port(flow::TypeFlow, e::Expr)::Union{Nothing,Core.MethodInstance}
    local name = foreign_name(e)
    name === nothing && return nothing
    local ports = libjulia_ports(name)
    return isempty(ports) ? nothing : _entry_specialization(only(methods(first(ports))).sig, flow.world)
end

# the ports only foreign calls enter, by their methods, found when one is first asked for
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the methods of the one table's ports, looked up by the method" Base.OncePerProcess const FOREIGN_PORT_METHODS =
    Base.OncePerProcess{Base.IdSet{Method}}(() -> Base.IdSet{Method}(only(methods(first(ports))) for (_, (arm, ports)) in runtime_port_rows() if arm === :library_port))
# whether a body is a port only foreign calls enter (the arm :library_port): one none of them that may run gives a parameter is entered by none
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a function of Julia's runtime, or of a library, that a foreign call alone calls" Core.Method function flow_foreign_port(mi::Core.MethodInstance)::Bool
    local m = mi.def
    m isa Method || return false
    return m in FOREIGN_PORT_METHODS()
end

# the name of the function of the host's `dart` module a statement calls, nothing where it calls none
@quarantine pin"julia/src/ccall.cpp:571 interpret_symbol_arg" "a foreign call of the host's own functions names their module" Core.QuoteNode function flow_host_name(@nospecialize(e))::Union{Nothing,Symbol}
    Meta.isexpr(e, :foreigncall) || return nothing
    local target = foreign_target(e)
    # `(name, "dart")`, a call of tuple in lowered code
    local parts = target isa QuoteNode ? target.value : Meta.isexpr(target, :call) && length(target.args) == 3 ? Tuple(a isa QuoteNode ? a.value : a for a in target.args[2:3]) : target
    return parts isa Tuple{Symbol,String} && parts[2] == "dart" ? parts[1] : nothing
end

@quarantine pin"julia/Compiler/src/inferenceresult.jl:111 va_process_argtypes" "whether a body's argument is its method's varargs parameter, the tuple of every argument past the others" Core.Method flow_is_varargs(mi::Core.MethodInstance, n::Int)::Bool =
    mi.def isa Method && mi.def.isva && n == mi.def.nargs

@quarantine pin"pkg/vm/lib/transformations/type_flow/summary.dart:84 Parameter" "the types passed to a parameter, dart's Parameter, noted as asked for so one no visible call passes becomes unknown" Base.union! function flow_parameter!(out::FlowSet, flow::TypeFlow, mi::Core.MethodInstance, k::Int)::Nothing
    # some are filled only once something asks for them: a gathered tuple, a generated raiser's value
    local key = (mi, k, flow.context)
    if k == 0 && !(mi in flow.gathers)
        push!(flow.gathers, mi)
        haskey(flow.callers, mi) && union!(flow.stale, flow.callers[mi])
    end
    if !(key in flow.asked)
        push!(flow.asked, key)
        flow.changed = true
        # (a raiser's by any call, so each body is walked again; what other parameters hold, the calls gave them unasked)
        any(((path, name, _, _),) -> flow_raiser(flow, path, name) === mi, GENERATED_RAISERS) && flow_grown!(flow)
    end
    haskey(flow.params, key) || push!(flow.unpassed, key)
    union!(out, flow_held(flow, flow.params, key))
    return nothing
end

# the fields a kind of type declares Any that hold a type or a type variable
@quarantine pin"julia/src/julia.h:508 jl_tvar_t" "Julia declares a variable's bounds, a UnionAll's body and a Union's members Any" Core.TypeVar const KIND_TYPE_FIELDS =
    ((TypeVar, 2), (TypeVar, 3), (UnionAll, 2), (Union, 1), (Union, 2), (Core.TypeofVararg, 1),
     (VERSION < v"1.14-" ? () : ((Core.TypeEq, 1), (Core.TypeEgal, 1)))...)

# the nodes of Julia's code, which a program makes or its constants hold, never the runtime
@quarantine pin"julia/src/julia.h:508 jl_tvar_t" "Core declares the nodes of code as it does the runtime's objects" Core.QuoteNode const CODE_NODES =
    (QuoteNode, LineNumberNode, Core.GotoNode, Core.GotoIfNot, Core.ReturnNode, Core.PiNode, Core.PhiNode, Core.PhiCNode, Core.UpsilonNode, Core.EnterNode,
     Core.CodeInfo, Core.DebugInfo)

# at rest, what was read but nothing visible gives: a parameter no call of the closed world passes (a runtime root's, a
# foreign call's port's), the result of a method with no body in it, and a slot no write fills. Each is unknown, never empty.
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:2008 TypeFlowAnalysis" "the entry points' parameters, which dart's addRawCall seeds with their static types; Julia differs: the runtime's own calls are not in the closed world, so a parameter with no caller is unknown" Base.haskey function flow_close!(flow::TypeFlow, codeinfos::Vector{Any})::Nothing
    local bodies = Base.IdSet{Core.MethodInstance}()
    for (_, ci, _) in flow_bodies(codeinfos)
        push!(bodies, Core.Compiler.get_ci_mi(ci))
    end
    # a body no call was seen to enter with an array of its own is walked for any
    for mi in bodies
        # (no body calls it, so none but itself is walked for it)
        isempty(flow_contexts(flow, mi)) && !flow_unreached(flow, mi) && (push!(flow.merged, mi); flow.contexts[mi] = [0]; flow.changed = true)
    end
    # each step by itself, and the passes run between: a slot is often empty for a body not walked yet or a parameter not known yet, which
    # fill it once they are, and one taken for any array is taken so for good
    flow.changed && return nothing
    for (key, held) in flow.values
        # what a body not of the program answers, or one no call was seen to enter is given
        isempty(held) && !flow_unreached(flow, first(key)) && (last(key) > 0 || !(first(key) in bodies)) || continue
        flow_unknown!(held, "a value only run time knows in $(flow_text(flow, first(key).def))")
        flow_grown!(flow, held)
    end
    flow.changed && return nothing
    local unfilled = Pair{Union{MemorySlot,FieldSlot},Type}[]
    for key in collect(flow.asked)
        # a program that throws nothing has a catch no exception enters
        key isa Union{ThrownSlot,VectorSlot} && continue
        # what no call reaches is given nothing
        key isa Tuple && first(key) isa Core.MethodInstance && flow_unreached(flow, first(key)) && continue
        # a global no code assigns has no value: each read of it raises UndefVarError
        key isa GlobalSlot && continue
        if key isa Union{MemorySlot,FieldSlot}
            local s = get!(FlowSet, flow.slots, key)
            # a slot whose types are known and nothing visible fills holds some array of them
            local named = key isa FieldSlot ? fieldtype(key.owner, key.index) : key.eltype
            flow_known(named) && (isempty(s) && key.made >= 0 && push!(unfilled, key => named); continue)
            local what = key isa FieldSlot ? "field $(key.index) of $(flow_text(flow, key.owner))" : "an array of $(flow_text(flow, key.eltype))"
            # an array no code stores in has no element to read: each read of one raises UndefRefError. One an entry point is given is the host's
            if key isa MemorySlot
                (isempty(s) && key.made <= 0 || key.made == 0 && !any(T -> T <: UnknownFlow, s)) && any(T -> T <: GenericMemory && eltype(T) === key.eltype, flow.given) &&
                    (flow_unknown!(s, "an element of $what an entry point is given, which no visible code fills"); flow_grown!(flow, s))
                continue
            end
            # a field of a struct an entry point is given holds what the host put there, whatever the program stores in others of its type
            if key.made == 0 && !isempty(s) && key.owner in flow.given && !(key.owner <: Tuple) && (parentmodule(key.owner) !== Core || key.owner <: Union{NamedTuple,Pair} || key.owner in CODE_NODES)
                local kinds = named <: Type ? flow_kinds(named) : FlowSet()
                if named <: Type
                    issubset(kinds, s) || (union!(s, kinds); get!(flow.bare, s, "$what an entry point is given"); flow_grown!(flow, s))
                elseif !any(T -> T <: UnknownFlow, s)
                    flow_unknown!(s, "$what an entry point is given, which no visible code fills")
                    flow_grown!(flow, s)
                end
                continue
            end
            # a field that holds types, of a tuple made elsewhere or of a type the runtime keeps, holds some kind of type
            local declared = isempty(s) && key isa FieldSlot && !Base.isvatuple(key.owner) ? fieldtype(key.owner, key.index) : Any
            # and so does a field of a kind that Julia declares Any: a variable's bounds, a body, a Union's members
            isempty(s) && key == FieldSlot(typeof(Vararg), 2) && (push!(s, Int, TypeVar); flow_grown!(flow, s); continue)
            isempty(s) && key isa FieldSlot && (key.owner, key.index) in KIND_TYPE_FIELDS && (push!(union!(s, flow_kinds(Type)), TypeVar); flow_grown!(flow, s); continue)
            # a part of one type for many tuples (flow_within) holds what the whole does
            isempty(s) && key isa FieldSlot && key.owner <: Tuple && !isconcretetype(key.owner) && !isempty(flow_from_joins(flow, key)) && continue
            declared <: Type && (union!(s, flow_kinds(declared)); get!(flow.bare, s, "$what, which no visible code fills"); flow_grown!(flow, s); continue)
            # Outside the program's code only the runtime makes objects, of Core's types but a WeakRef, a MethodError (its thrower's), a NamedTuple, a Pair (boot.jl's, which no C code makes) and the nodes of code (CODE_NODES), and a host passes only those an
            # entry point takes: a field of any
            # other type that no code fills is one of no object, or unset, and each read of it raises (dart's allocated classes,
            # analysis.dart:1654 _ClassHierarchyCache.addAllocatedClass)
            key isa FieldSlot && !(key.owner <: Tuple) && !(key.owner in flow.given) && (parentmodule(key.owner) !== Core || key.owner === WeakRef || key.owner === MethodError || key.owner <: Union{NamedTuple,Pair} || key.owner in CODE_NODES) && continue
            isempty(s) && !(key.owner <: Tuple && !isempty(flow_from_joins(flow, key))) && (flow_unknown!(s, "$what, which no visible code fills"); flow_grown!(flow, s))
            continue
        end
        local why = "a $(length(key) == 3 ? "parameter $(key[2]) of" : "result of") $(flow_text(flow, key[1])) that no visible code gives"
        if length(key) == 3
            # every MethodError's thrower is called where flow_method_error! says; a program with no such call never throws one
            key[1].def isa Method && key[1].def.name === :throw_method_error && key[1].def.module === (@__MODULE__) && continue
            any(((path, name, k, _),) -> k == key[2] && flow_raiser(flow, path, name) === key[1], GENERATED_RAISERS) && continue
            flow_foreign_port(key[1]) && continue
            (!haskey(flow.params, key) || key in flow.unpassed) && (delete!(flow.unpassed, key); flow_unknown!(get!(FlowSet, flow.params, key), why); flow_grown!(flow, flow.params[key]))
        elseif !(key[1] in bodies) && isempty(get!(FlowSet, flow.results, key))
            flow_unknown!(flow.results[key], why)
            flow_grown!(flow, flow.results[key])
        end
    end
    flow.changed && return nothing
    for (key, named) in unfilled
        flow_add!(flow.slots[key], named)
        flow_grown!(flow, flow.slots[key])
    end
    return nothing
end

# A value the analysis cannot follow, narrowed to one type (`x isa T`, `x::T`): an object of it that a host may have made, as one an entry point is
# given is, whose fields hold what no visible code put there
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:2008 TypeFlowAnalysis" "the types an entry point is given, met where the program tells them apart; Julia differs: a host's object may come from code outside the program" Base.isconcretetype function flow_narrowed!(flow::TypeFlow, @nospecialize(T), types_of::F, @nospecialize(x))::Nothing where {F}
    # (each member of a Union, and what a type of no object of its own says its objects hold)
    # (an object of the runtime's own types is made by its own code alone, a finalizer's record)
    local told = Any[S for S in Base.uniontypes(T) if !(S isa DataType && (isabstracttype(S) || parentmodule(S) === (@__MODULE__) || isconcretetype(S) && (isbitstype(S) || S in flow.given)))]
    (isempty(told) || !any(S -> S <: UnknownFlow, types_of(x))) && return nothing
    local before = copy(flow.given)
    flow_reached!(flow.given, told)
    length(flow.given) == length(before) && return nothing
    for (key, held) in flow.slots
        key isa FieldSlot && key.owner in flow.given && !(key.owner in before) && flow_grown!(flow, held)
    end
    return nothing
end

# whether Julia dispatches this statement at run time: a call of no builtin that no
# must-throw rewriting resolves
@quarantine pin"julia/Compiler/src/verifytrim.jl:169 verify_codeinstance!" "an open call, the trim verifier's unresolved call" Core.IntrinsicFunction flow_is_open(table::WasmMethodTable, @nospecialize(e), src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState}, pc::Int)::Bool =
    Meta.isexpr(e, :call) && !(flow_type(e.args[1], src, sp) <: Union{Core.Builtin,Core.IntrinsicFunction}) &&
    ((src.ssavaluetypes::Vector{Any})[pc] !== Union{} || _must_throw_resolution(src, sp, pc, table) === nothing)

# whether a type is, or is made of, a closure's that holds a variable as `Any` (captured_type): one of another call's types holds its own
@quarantine pin"julia/base/lock.jl:950 OncePerTask" "each type is asked about once for the task that compiles, never in the package's image" Base.OncePerTask const CAPTURING_TYPES =
    Base.OncePerTask{IdDict{FlowType,Bool}}(IdDict{FlowType,Bool})
@quarantine pin"julia/base/boot.jl:352 _typeof_captured_variable" "whether a type names a closure of a variable whose type only run time knows" Base.unwrap_unionall function captures_open(@nospecialize(T))::Bool
    T = Base.unwrap_unionall(Base.unwrapva(T))
    T isa Union && return captures_open(T.a) || captures_open(T.b)
    (T isa DataType || Base.isType(T)) && !isempty(T.parameters) || return false
    local known = CAPTURING_TYPES()
    haskey(known, T) && return known[T]
    # (one named in its own parameters is asked about while it is being asked about)
    known[T] = false
    local closure = T <: Function && startswith(String(T.name.name), "#")
    for P in T.parameters
        (closure && P === Any || P isa Union{Type,Core.TypeofVararg} && captures_open(P)) && return known[T] = true
    end
    return false
end
# The body of a case whose answer the code after the call reads as inference typed it. Inference read the method once for the call's static types,
# and a closure made there holds as `Any` what one made by the body for the values' own types holds by theirs: two types. Such a call enters
# the body inference read
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:600 abstract_call_method" "the body of a call is the one its result was inferred from" Core.Compiler.specialize_method function flow_inferred(flow::TypeFlow, target::Core.MethodInstance, match::Core.MethodMatch, @nospecialize(typed), @nospecialize(sig))::Core.MethodInstance
    captures_open(typed) && haskey(flow.answers, target) && !(flow.answers[target] <: typed) || return target
    local found = ccall(:jl_type_intersection_with_env, Any, (Any, Any), sig, match.method.sig)::Core.SimpleVector
    return Core.Compiler.specialize_method(match.method, found[1], found[2]::Core.SimpleVector)::Core.MethodInstance
end

# whether a method never reads its `k`th argument, one it takes to be chosen by, or to pass over (`refpools::Any,  # Ignored`)
@quarantine pin"julia/base/lock.jl:950 OncePerTask" "each method is asked about once for the task that compiles, never in the package's image" Base.OncePerTask const UNREAD_ARGUMENTS =
    Base.OncePerTask{Dict{Tuple{Method,Int},Bool}}(Dict{Tuple{Method,Int},Bool})
@quarantine pin"julia/base/runtime_internals.jl:1691 uncompressed_ir" "an argument no statement of the method's lowered code names" Base.uncompressed_ir function flow_passed_over(m::Method, k::Int)::Bool
    return get!(UNREAD_ARGUMENTS(), (m, k)) do
        isdefined(m, :source) && !isdefined(m, :generator) || return false
        local reads(@nospecialize(x)) = x isa Union{Core.SlotNumber,Core.Argument} ? (x isa Core.Argument ? x.n : x.id) == k : x isa Expr ? any(reads, x.args) :
            x isa Core.ReturnNode ? isdefined(x, :val) && reads(x.val) : x isa Core.GotoIfNot ? reads(x.cond) : x isa Core.EnterNode && isdefined(x, :scope) && reads(x.scope)
        !any(reads, Base.uncompressed_ir(m).code)
    end
end

# the body a case of a run-time call enters: its own types', but for a parameter that values of several types reach and that is marked
# `@nospecialize`, which every case shares one body on, as the mark asks and as Julia's compiler gives it (gf.c:1043 jl_compilation_sig), or
# that the method never reads
@quarantine pin"julia/src/gf.c:1043 jl_compilation_sig" "a parameter a method asks not to be specialized on, by its bit in the method" Core.Compiler.specialize_method function flow_specialization(match::Core.MethodMatch, operands::Vector{Vector{Any}})::Core.MethodInstance
    local m = match.method
    local declared = m.sig
    # a function of types alone is a constant for each types, though Julia marks some of them @nospecializeinfer, which
    # specialize_method answers with the one body they share
    joins_types(m) && return ccall(:jl_specializations_get_linfo, Ref{Core.MethodInstance}, (Any, Any, Any), m, match.spec_types, match.sparams)
    local own = Core.Compiler.specialize_method(match)
    declared isa DataType && match.spec_types isa DataType && !m.isva || return own
    local types = Any[match.spec_types.parameters...]
    local shared(k::Int) = 2 <= k && length(operands[k]) > 1 && !isconcretetype(declared.parameters[k]) && (k <= 32 && (m.nospecialize >> (k - 2)) & 1 == 1 || flow_passed_over(m, k))
    any(shared, eachindex(types)) || return own
    return Core.Compiler.specialize_method(m, Tuple{(shared(k) ? declared.parameters[k] : types[k] for k in eachindex(types))...}, Core.svec())::Core.MethodInstance
end

# what a method declares of its `k`th argument, one its last parameter gathers among them
@quarantine pin"julia/src/gf.c:1043 jl_compilation_sig" "a method's declared parameter, its varargs one's for each argument that gathers" Base.unwrapva function flow_declared(m::Method, k::Int)::Union{Type,TypeVar}
    local ps = (Base.unwrap_unionall(m.sig)::DataType).parameters
    return Base.unwrapva(ps[min(k, length(ps))])
end

# the body a method has for any of many types of these arguments, each as the method declares it, or of a variable's bound where the
# method never reads the variable (flow_unread)
@quarantine pin"julia/src/gf.c:1043 jl_compilation_sig" "the one body of a method for the arguments it is not specialized on" Core.Compiler.specialize_method function flow_general(match::Core.MethodMatch, wide::Dict{Int,FlowSet})::Core.MethodInstance
    local m = match.method
    local declared(k::Int) = something(flow_closed(m, k), flow_declared(m, k) isa TypeVar ? flow_declared(m, k).ub : flow_declared(m, k))
    local sig = Tuple{(haskey(wide, k) ? declared(k) : match.spec_types.parameters[k] for k in eachindex(match.spec_types.parameters))...}
    any(k -> Base.has_free_typevars(flow_declared(m, k)), keys(wide)) || return Core.Compiler.specialize_method(m, sig, match.sparams)::Core.MethodInstance
    local env = ccall(:jl_type_intersection_with_env, Any, (Any, Any), sig, m.sig)::Core.SimpleVector
    return Core.Compiler.specialize_method(m, sig, env[2]::Core.SimpleVector)::Core.MethodInstance
end

# The call of the operand types `types`, `t` in the place of the `k`th. A function of its own, as `flow_alike` is: a closure over a type is
# of a type of its own, which Julia would compile for each
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:110 abstract_call_gf_by_type" "a call's signature, with one operand's type in place of all its types" Base.copy function flow_call_with(types::Vector{Any}, k::Int, @nospecialize(t::Any))::Type
    local given = copy(types)
    given[k] = t
    return Tuple{given...}
end
# whether each of these methods takes any value of type `t` as its `k`th argument and names no static parameter of it
@quarantine pin"julia/src/gf.c:1043 jl_compilation_sig" "whether the methods of a call do not tell a type apart" Base.isdefined function flow_alike(ms::Vector{Method}, k::Int, @nospecialize(t::Any))::Bool
    for m in ms
        # a method whose answer is its argument types' own has a body for each (stands_in), and so does the interpreter's own code for a
        # call, which is written by them
        (stands_in(m, Tuple) || m.module === WasmInterpreterPackage) && return false
        # Julia writes a generated function's body for the types themselves
        isdefined(m, :generator) && return false
        local P = flow_closed(m, k)
        P !== nothing && t <: P || return false
    end
    return true
end
# What a method declares of its `k`th argument alone, whatever its others are: the declared type, each variable in it one the method never
# reads and names nowhere else (`x::X where X`, `cols::NTuple{<:Any,AbstractVector}`). Nothing where a variable is read, or ties two arguments
@quarantine pin"julia/src/gf.c:1043 jl_compilation_sig" "a parameter's type with the variables it asks nothing of taken in" Core.UnionAll function flow_closed(m::Method, k::Int)::Union{Nothing,Type}
    local P = flow_declared(m, k)
    P isa TypeVar && return !Base.has_free_typevars(P.ub) && flow_unread(m, P) ? P.ub : nothing
    Base.has_free_typevars(P) || return P
    k < length((Base.unwrap_unionall(m.sig)::DataType).parameters) || !m.isva || return nothing
    local sig, closed = m.sig, P
    local vars = TypeVar[]
    while sig isa UnionAll
        flow_names(P, sig.var) && push!(vars, sig.var)
        sig = sig.body
    end
    for v in reverse(vars)
        !Base.has_free_typevars(v.ub) && v.lb === Union{} && flow_unread(m, v) || return nothing
        closed = UnionAll(v, closed)
    end
    return Base.has_free_typevars(closed) ? nothing : closed
end
# whether a method's body never reads this static parameter of its, which then only asks for a body for each type (`x::X where X`)
@quarantine pin"julia/base/runtime_internals.jl:1691 uncompressed_ir" "a static parameter no statement of the method's lowered code names" Base.uncompressed_ir function flow_unread(m::Method, P::TypeVar)::Bool
    isdefined(m, :source) && !isdefined(m, :generator) || return false
    local n, sig = 0, m.sig
    while sig isa UnionAll
        n += 1
        sig.var === P && break
        sig = sig.body
    end
    local reads(@nospecialize(x)) = x isa Expr && (x.head === :static_parameter && x.args[1] == n || any(reads, x.args)) ||
        x isa Core.ReturnNode && isdefined(x, :val) && reads(x.val) || x isa Core.GotoIfNot && reads(x.cond)
    # the variable is one argument's alone: another's type that named it would tell their types apart together
    local alone, named = 0, 0
    for T in (Base.unwrap_unionall(m.sig)::DataType).parameters
        Base.unwrapva(T) === P ? (alone += 1) : (named += flow_names(T, P))
    end
    return alone + named == 1 && !any(reads, Base.uncompressed_ir(m).code)
end
@quarantine pin"julia/src/jltypes.c:273 jl_has_typevar" "whether a type names a variable" Core.TypeVar function flow_names(@nospecialize(T), P::TypeVar)::Bool
    T === P && return true
    T isa TypeVar && return flow_names(T.lb, P) || flow_names(T.ub, P)
    T isa Union && return flow_names(T.a, P) || flow_names(T.b, P)
    T isa UnionAll && return flow_names(T.var, P) || flow_names(T.body, P)
    T isa Core.TypeofVararg && return isdefined(T, :T) && flow_names(T.T, P) || isdefined(T, :N) && flow_names(T.N, P)
    return (T isa DataType || Base.isType(T)) && any(S -> flow_names(S, P), T.parameters)
end
@quarantine pin"julia/src/subtype.c:2348 jl_subtype" "whether one of these methods takes every call of a signature" Core.Method function flow_covered(ms::Vector{Method}, @nospecialize(sig::Any))::Bool
    for m in ms
        sig <: m.sig && return true
    end
    return false
end

# past this many types an operand is no union in a method lookup: Julia's own intersects each union with the variables of every method, in a
# time that doubles with each member, and its inference looks up no union past max_union_splitting
@quarantine pin"julia/Compiler/src/types.jl:237 InferenceParams" "how many types an operand of a method lookup is a union of" Core.Int64 const MAX_LOOKUP_TYPES = Core.Int64(8)
@quarantine pin"julia/src/subtype.c:4702 jl_type_intersection_with_env" "whether a method's parameter may hold a value of one type, by itself" Base.typeintersect function flow_takes(flow::TypeFlow, m::Method, k::Int, t::FlowType)::Bool
    # (by identity, as a concrete type has one object)
    local known = get!(IdDict{FlowType,Bool}, get!(Dict{Int,IdDict{FlowType,Bool}}, flow.takes, m), k)
    haskey(known, t) || (known[t] = typeintersect(t, Base.rewrap_unionall(flow_declared(m, k), m.sig)) !== Union{})
    return known[t]
end
@quarantine pin"julia/src/subtype.c:4702 jl_type_intersection_with_env" "whether a method's parameter may hold a value of one of these types" Base.isempty function flow_takes_one(flow::TypeFlow, m::Method, k::Int, types::Vector{Any})::Bool
    flow_declared(m, k) === Any && return !isempty(types)
    for t in types
        flow_takes(flow, m, k, t::FlowType) && return true
    end
    return false
end
# The methods a call of operands of these types may enter: those Julia finds for each operand's types joined, less those one of whose
# parameters takes no type of its operand
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:342 find_method_matches" "the methods a call may enter, its operands' types looked up joined and then each by itself" Core.Compiler.findall function flow_candidates(operands::Vector{Vector{Any}}, flow::TypeFlow, table::WasmMethodTable)::Union{Nothing,Vector{Method}}
    local whole = Any[length(types) > MAX_LOOKUP_TYPES ? foldl(typejoin, types) : flow_united(types) for types in operands]
    local out = Method[]
    # (many functions joined are any `Function`, whose methods are every function's: each is looked up by itself)
    for F in (length(operands[1]) > MAX_LOOKUP_TYPES ? operands[1] : whole[1:1])
        local found = Core.Compiler.findall(Tuple{F,whole[2:end]...}, table; limit = typemax(Int32) % Int)
        found === nothing && return nothing
        for match in found.matches
            local takes = !(match.method in out)
            for k in eachindex(operands)
                takes = takes && flow_takes_one(flow, match.method, k, operands[k])
                takes || break
            end
            takes && push!(out, match.method)
        end
    end
    return out
end
# those of a call, where they are few
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:342 find_method_matches" "the few methods a call may enter" Core.Compiler.findall function flow_few(operands::Vector{Vector{Any}}, flow::TypeFlow, table::WasmMethodTable)::Vector{Method}
    if any(types -> length(types) > MAX_LOOKUP_TYPES, operands)
        local ms = flow_candidates(operands, flow, table)
        return ms === nothing || length(ms) > 8 ? Method[] : ms
    end
    local found = Core.Compiler.findall(Tuple{(flow_united(types) for types in operands)...}, table; limit = 8)
    return found === nothing ? Method[] : Method[m.method for m in found.matches]
end
# whether one of these methods takes every call of operands of these types, each by itself: one whose parameters share no variable
@quarantine pin"julia/src/subtype.c:2348 jl_subtype" "whether one of these methods takes every call of these types" Core.Method function flow_covered(ms::Vector{Method}, operands::Vector{Vector{Any}}, k::Int, @nospecialize(t::Any), owned::Vector{Pair{Any,Vector{Method}}}, taking::Dict{Tuple{Method,Int},Bool})::Bool
    # a call of one of several functions: each function's own methods, one that has none for these types being Julia's MethodError
    if length(operands[1]) > 1
        for (F, own) in owned
            local met = false
            local taken = false
            for m in own
                m in ms || continue
                met = true
                taken = flow_takes_all(m, operands, k, t, F, taking)
                taken && break
            end
            met && !taken && return false
        end
        return true
    end
    for m in ms
        flow_takes_all(m, operands, k, t, operands[1][1], taking) && return true
    end
    return false
end
# whether one method takes them, of a call of the function `F`. What it takes of the other operands is asked once for all the types of the `k`th
@quarantine pin"julia/src/subtype.c:2348 jl_subtype" "whether a method takes every call of these types" Base.rewrap_unionall function flow_takes_all(m::Method, operands::Vector{Vector{Any}}, k::Int, @nospecialize(t::Any), @nospecialize(F::Any), taking::Dict{Tuple{Method,Int},Bool})::Bool
    get!(() -> flow_unties(m), taking, (m, 0)) || return false
    (k == 1 ? t : F) <: Base.rewrap_unionall(flow_declared(m, 1), m.sig) || return false
    for j in 2:length(operands)
        j == k && continue
        if !haskey(taking, (m, j))
            local declared = Base.rewrap_unionall(flow_declared(m, j), m.sig)
            local each = true
            # (in loops: a closure over a type is of a type of its own, compiled for each)
            for u in operands[j]
                each = u <: declared
                each || break
            end
            taking[(m, j)] = each
        end
        taking[(m, j)] || return false
    end
    return k == 1 || t <: Base.rewrap_unionall(flow_declared(m, k), m.sig)
end
# whether each variable of a method's signature is named by one parameter alone
@quarantine pin"julia/src/subtype.c:2348 jl_subtype" "whether a method's parameters are each asked by themselves" Core.TypeVar function flow_unties(m::Method)::Bool
    local vars, sig = TypeVar[], m.sig
    while sig isa UnionAll
        push!(vars, sig.var)
        sig = sig.body
    end
    for P in vars
        local named = 0
        for T in (sig::DataType).parameters
            named += flow_names(T, P)
        end
        named <= 1 || return false
    end
    return true
end

# the operands every method of a call gathers into its varargs, of a call of one function. A method asks to be compiled for each of them by a
# length of its own (`Vararg{T,N} where N`), which Julia's heuristics heed (jl_va_tuple_kind is JL_VARARG_UNBOUND otherwise)
@quarantine pin"julia/src/gf.c:1043 jl_compilation_sig" "the arguments a method's last parameter gathers" Base.isvarargtype function flow_varargs(operands::Vector{Vector{Any}}, flow::TypeFlow, table::WasmMethodTable)::Vector{Int}
    length(operands[1]) == 1 && flow_count(operands) > MAX_TUPLE_TYPES || return Int[]
    local ms = flow_few(operands, flow, table)
    local unbound(m::Method) = m.isva && (P = last((Base.unwrap_unionall(m.sig)::DataType).parameters); Base.isvarargtype(P) && !isdefined(P, :N))
    isempty(ms) || !all(unbound, ms) ? Int[] : collect(maximum(m -> Int(m.nargs), ms):length(operands))
end

# whether a call may enter a method whose calls share one body
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1060 _SelectorApproximation" "a selector with more invocations than the limit has the next approximated" Base.any function flow_is_general(flow::TypeFlow, operands::Vector{Vector{Any}}, table::WasmMethodTable)::Bool
    # (none where each is held apart, the attempt after one whose shared bodies left a call unresolved)
    (flow.apart || isempty(flow.general)) && return false
    length(operands[1]) == 1 && flow_count(operands) > MAX_TYPES_PER_CASE || return false
    return any(m -> m in flow.general, flow_few(operands, flow, table))
end

# Where the operands' types have too many combinations, the types of an operand among which no method of the call tells apart: they are
# one case, `Any`, tried after those of the types that select another method, and the method one body for them all, as Julia compiles
# one it is asked not to specialize. A method tells no types apart whose parameter there takes each of them and names no static
# parameter; the same methods for each type, one of them taking the call whatever the other operands, are then chosen among by those
# alone. Answers the shared types by operand, `operands` left with `Any` for them. The arguments a method gathers (`cs...`) are a tuple's
# values, and past as many combinations as a tuple's types are held apart for (flow_tuples) their types are shared too
@quarantine pin"julia/src/gf.c:1043 jl_compilation_sig" "a parameter many types reach, on which Julia's heuristics do not specialize either" Base.get function flow_shared!(operands::Vector{Vector{Any}}, flow::TypeFlow, table::WasmMethodTable)::Dict{Int,FlowSet}
    flow_count(operands) > MAX_TUPLE_TYPES || return Dict{Int,FlowSet}()
    local ids = FLOW_IDS()[]
    local asked = Int[length(flow.general)]
    for types in operands
        push!(asked, -length(types))
        for t in types
            push!(asked, flow_id!(ids, t))
        end
    end
    local known = get(flow.shares, asked, nothing)
    if known === nothing
        local joined = flow.joined
        flow.joined = false
        local given = copy(operands)
        local found = flow_sharing!(given, flow, table)
        known = flow.shares[asked] = (found, Vector{FlowType}[Vector{FlowType}(types) for types in given], flow.joined)
        flow.joined = joined
    end
    for k in eachindex(operands)
        operands[k] = Vector{Any}(known[2][k])
    end
    known[3] && (flow.joined = true)
    return Dict{Int,FlowSet}(k => copy(types) for (k, types) in known[1])
end
# (what flow_shared! remembers of the calls of the same types)
@quarantine pin"julia/src/gf.c:1043 jl_compilation_sig" "the types of a parameter many types reach, on which Julia's heuristics do not specialize either" Core.Compiler.findall function flow_sharing!(operands::Vector{Vector{Any}}, flow::TypeFlow, table::WasmMethodTable)::Dict{Int,FlowSet}
    local shared = Dict{Int,FlowSet}()
    local gathered = flow.apart ? Int[] : flow_varargs(operands, flow, table)
    # a program that may stop holds every package's code its calls could reach: its bodies are shared sooner, and so are those of a method
    # with more of them than the limit
    local usual = flow.stopping ? MAX_STOPPING_CASES : MAX_CASES_PER_CALL
    local general = flow_is_general(flow, operands, table)
    # (but tuples stay apart up to the usual limit: a body for tuples of any length reads elements only a length tells, which a program that
    # may stop, stops at)
    local apart_tuples = general && !flow.stopping && flow_count(operands) <= usual
    local limit = general ? MAX_TYPES_PER_CASE : usual
    local many() = flow_count(operands) > limit
    local listed = flow_count(operands[gathered]) > MAX_TUPLE_TYPES
    # every type of an operand, those shared so far among them
    local given = copy(operands)
    many() || listed || return shared
    local each = any(types -> length(types) > MAX_LOOKUP_TYPES, operands) ? flow_candidates(operands, flow, table) : nothing
    # the methods of each of several functions
    local owned = Pair{Any,Vector{Method}}[]
    for F in (each === nothing || length(operands[1]) == 1 ? () : operands[1])
        local own = Method[]
        for m in each
            F <: Base.rewrap_unionall(flow_declared(m, 1), m.sig) && push!(own, m)
        end
        push!(owned, F => own)
    end
    # what each method takes of `given`, which stays as it is
    local taking = Dict{Tuple{Method,Int},Bool}()
    local whole = Any[each !== nothing && length(types) > MAX_LOOKUP_TYPES ? Any : flow_united(types) for types in operands]
    for k in sort(2:length(operands); by = k -> (!(listed && k in gathered), -length(operands[k])))
        many() || listed && k in gathered || break
        local groups = Pair{Vector{Method},Vector{Any}}[]
        for t in operands[k]
            apart_tuples && t isa DataType && t <: Tuple && continue
            local ms = Method[]
            if each === nothing
                local sig = flow_call_with(whole, k, t)
                local found = Core.Compiler.findall(sig, table; limit = typemax(Int32) % Int)
                found === nothing || found.ambig && continue
                append!(ms, (m.method for m in found.matches))
                flow_covered(ms, sig) || continue
            else
                for m in each
                    # (nor one the other operands rule out: a tuple of another length than theirs)
                    flow_takes(flow, m, k, t) && typeintersect(flow_call_with(whole, k, t), m.sig) !== Union{} && push!(ms, m)
                end
                flow_covered(ms, given, k, t, owned, taking) || continue
            end
            flow_alike(ms, k, t) || continue
            local at = findfirst(g -> first(g) == ms, groups)
            at === nothing ? push!(groups, ms => Any[t]) : push!(last(groups[at]), t)
        end
        isempty(groups) && continue
        local most = last(argmax(g -> length(last(g)), groups))
        length(most) > 1 || continue
        shared[k] = union!(FlowSet(), most)
        listed && k in gathered && (flow.joined = true)
        operands[k] = Any[Any[t for t in operands[k] if !(t in shared[k])]; Any]
    end
    return shared
end

# The tuples of one length given to a method that shares one body (flow_is_general), or to one of Base's wrappers of an iterator, are one type past a
# few of them, each element any of its own, as those a program makes are (flow_tuples): the body knows how many they are. Only where the method tells
# none of them apart
@quarantine pin"julia/src/jltypes.c:2477 jl_inst_arg_tuple_type" "one tuple type for the many a method's one body takes" Core.fieldtype function flow_joined_tuples!(operands::Vector{Vector{Any}}, flow::TypeFlow, table::WasmMethodTable)::Nothing
    (flow.apart || length(operands[1]) != 1) && return nothing
    any(types -> count(T -> T <: Tuple, types) > MAX_TYPES_PER_CASE, operands) || return nothing
    local wraps = Base.isType(operands[1][1]) && operands[1][1].parameters[1] in (Base.Iterators.Zip, Base.Iterators.Enumerate, Base.Generator)
    wraps || flow_is_general(flow, operands, table) || return nothing
    local ms = wraps ? Method[] : flow_few(operands, flow, table)
    for k in 2:length(operands)
        local groups = Dict{Int,FlowSet}()
        for T in operands[k]
            T isa DataType && T <: Tuple && !(T <: UnknownFlow) && !Base.isvatuple(T) && fieldcount(T) > 0 || continue
            wraps || flow_alike(Method[m for m in ms if flow_takes(flow, m, k, T)], k, T) || continue
            push!(get!(FlowSet, groups, fieldcount(T)), T)
        end
        for L in sort!(collect(keys(groups)))
            local held = groups[L]
            length(held) > MAX_TYPES_PER_CASE || continue
            local joined = flow_joined(flow, Any[flow_distinct(Any[U for T in held for U in Base.uniontypes(fieldtype(T, i))]) for i in 1:L])
            flow_fill!(flow, flow_alone(joined), Any[flow_element(flow, held, i) for i in 1:L])
            operands[k] = Any[Any[T for T in operands[k] if !(T in held)]; joined]
        end
    end
    return nothing
end

# Where the operands' types have too many combinations, the types of an operand no method of the call takes, whatever the other
# operands (isless of a text and a paragraph): each call of one is Julia's MethodError, as a combination no method takes is, and
# they are no case
@quarantine pin"julia/src/gf.c:3057 jl_method_error" "the operand types a call has no method for, told apart before the combinations are made" Core.Compiler.findall function flow_untaken!(operands::Vector{Vector{Any}}, flow::TypeFlow, table::WasmMethodTable)::Nothing
    for k in 2:length(operands)
        flow_count(operands) > MAX_CASES_PER_CALL || break
        local each = any(types -> length(types) > MAX_LOOKUP_TYPES, operands) ? flow_candidates(operands, flow, table) : nothing
        local whole = each === nothing ? Any[flow_united(types) for types in operands] : Any[]
        local out = Any[]
        for t in operands[k]
            if each === nothing
                local found = Core.Compiler.findall(flow_call_with(whole, k, t), table; limit = 8)
                found !== nothing && isempty(found.matches) && push!(out, t)
            else
                local taken = false
                for m in each
                    taken = taken || flow_takes(flow, m, k, t)
                end
                taken || push!(out, t)
            end
        end
        isempty(out) && continue
        local args = Vector{Any}[j == k ? out : operands[j] for j in 2:length(operands)]
        local held = flow_count(args) > 10 * MAX_CASES_PER_CALL ? nothing : union!(FlowSet(), (flow_owner(Tuple{types...}) for types in Iterators.product(args...)))
        held === nothing || flow_fill!(flow, held, args)
        flow_method_error!(flow, union!(FlowSet(), operands[1]), held)
        local left = union!(Base.IdSet{Any}(), out)
        filter!(t -> !(t in left), operands[k])
    end
    return nothing
end

# the types a tuple type of several types at some position stands for (flow_tuples), one for each combination of theirs: what a call
# whose method turns on the tuple's own type is made for. Nothing for any other type, or past the limit, a lower one where a call left
# unresolved is a stop of its own (`Config(trim = :unsafe_warn)`): it ends the program there, so the rest need not be refused for it. The
# answer is nothing as soon as one element's is, or the count is past the limit, and no more is read or put in order: tuples of many types
# hold each other, and each call of one asks this of every combination
@quarantine pin"julia/Compiler/src/tfuncs.jl:1992 tuple_tfunc" "a tuple type of unions as the tuple types its values have, at the one call that needs them" Base.Iterators.product function flow_apart(flow::TypeFlow, @nospecialize(T), limit::Int, depth::Int = 0)::Union{Nothing,Vector{Any}}
    T isa DataType && T <: Tuple && !isconcretetype(T) && !Base.isvatuple(T) && !(T <: UnknownFlow) || return nothing
    local parts, count = Vector{Any}[], 1
    for (k, p) in enumerate(T.parameters)
        local listed, held = Any[], Base.uniontypes(p)
        # an element whose types its tuple's own does not list: those the field holds, which may be tuples of the same type again
        if !all(q -> isconcretetype(q) || q isa DataType && q <: Tuple, held)
            depth >= MAX_TUPLE_DEPTH && return nothing
            local read = FlowSet()
            flow_read!(read, flow, FieldSlot(T, k))
            for q in read
                q <: UnknownFlow && return nothing
            end
            held = flow_distinct(Any[flow_erased(q) for q in flow_sorted(flow, read)])
        end
        length(held) * count > limit && return nothing
        for q in held
            isconcretetype(q) && (push!(listed, q); continue)
            local inner = flow_apart(flow, q, limit, depth + 1)
            inner === nothing && return nothing
            append!(listed, inner)
            length(listed) * count > limit && return nothing
        end
        count *= length(listed)
        count == 0 && return listed
        push!(parts, listed)
    end
    return append!(Any[], (Tuple{types...} for types in Iterators.product(parts...)))
end

# what the target of an open call takes before the call's own operands: a call by a tuple's length is made through sized_call
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the call made for each length of a tuple, as the one call the program wrote" Base.unwrap_unionall flow_before(target::Core.MethodInstance)::Vector{Any} =
    target.def isa Method && target.def.name === :sized_call && parentmodule(target.def) === parentmodule(sized_call) ?
        Any[sized_call, (Base.unwrap_unionall(target.specTypes)::DataType).parameters[2].instance] :
    target.def isa Method && target.def === only(methods(constant_call)) ? Any[constant_call, (Base.unwrap_unionall(target.specTypes)::DataType).parameters[2].instance] :
    target.def isa Method && target.def === only(methods(hold_open)) ? Any[hold_open, (Base.unwrap_unionall(target.specTypes)::DataType).parameters[2].parameters[1]] : Any[]

# where a call the type flow cannot resolve ends the program, seen by no catch, and says why: Julia built with `--trim=unsafe-warn`
# warns of the same calls and fails where one is reached. It stands for the case in the analysis alone; the statement written for it
# is the runtime's fatal itself (rewrite_open_calls!)
@quarantine pin"julia/src/task.c:727 jl_no_exc_handler" "a call of no known method ends the program where it is reached, Julia's --trim=unsafe-warn" Base.C_NULL @noinline function stopped_call(::Val)::Union{}
    ccall(:jl_no_exc_handler, Union{}, (Any, Ptr{Cvoid}), "WasmTarget: a call whose method was not found", C_NULL)
end
@quarantine pin"julia/src/task.c:727 jl_no_exc_handler" "the stop of one call, told apart by why it was not resolved" Core.Compiler.specialize_method flow_stop(flow::TypeFlow, why::String)::Core.MethodInstance =
    Core.Compiler.specialize_method(Base._which(Tuple{typeof(stopped_call),Val{Core.Symbol(why)}}; world = flow.world))::Core.MethodInstance
# why a case's target is a stop, nothing where it is a method
@quarantine pin"julia/src/task.c:727 jl_no_exc_handler" "why a call was not resolved, read back from its stop" Base.unwrap_unionall function stop_reason(target::Core.MethodInstance)::Union{Nothing,String}
    target.def isa Method && target.def.name === :stopped_call && parentmodule(target.def) === parentmodule(stopped_call) || return nothing
    return string((Base.unwrap_unionall(target.specTypes)::DataType).parameters[2].parameters[1])
end

# a tuple's type with the types its elements were found to have, where its own leaves them open; nothing where one is not known
@quarantine pin"julia/Compiler/src/tfuncs.jl:1992 tuple_tfunc" "a tuple type that names its elements' types, each a union of those found" Base.uniontypes function flow_spelled(flow::TypeFlow, @nospecialize(T), depth::Int = 0)::Union{Nothing,FlowType}
    isconcretetype(T) && return T
    T isa DataType && T <: Tuple && !(T <: UnknownFlow) && depth < MAX_TUPLE_DEPTH || return nothing
    local parts = Any[]
    for (k, p) in enumerate(T.parameters)
        local held = Base.uniontypes(Base.unwrapva(p))
        if !all(q -> isconcretetype(q) || q isa DataType && q <: Tuple, held)
            local read = FlowSet()
            flow_read!(read, flow, FieldSlot(T, k))
            any(q -> q <: UnknownFlow, read) && return nothing
            held = Any[flow_erased(q) for q in flow_sorted(flow, read)]
        end
        local found = Any[flow_spelled(flow, q, depth + 1) for q in held]
        any(isnothing, found) && return nothing
        push!(parts, p isa Core.TypeofVararg ? (isdefined(p, :N) ? Vararg{Union{found...},p.N} : Vararg{Union{found...}}) : Union{found...})
    end
    return Tuple{parts...}
end
# whether a call of these types makes a wrapper of a tuple of open type: zip's own tuple, of the iterators, is of a length its type says
@quarantine pin"julia/base/iterators.jl:367 zip" "whether a call makes a wrapper of a tuple of open type" Base.isvatuple function holds_open(types::Union{Tuple,Vector{Any}})::Bool
    local W = Base.isType(types[1]) ? types[1].parameters[1] : nothing
    local open(@nospecialize(T)) = T isa DataType && T <: Tuple && !isconcretetype(T) && !(T <: UnknownFlow)
    return W === Base.Iterators.Zip ? length(types) == 2 && open(types[2]) && !Base.isvatuple(types[2]) : W === Base.Iterators.Enumerate ? length(types) == 2 && open(types[2]) :
        W === Base.Generator && length(types) == 3 && isconcretetype(types[2]) && !(types[2] <: Type) && open(types[3])
end
# The call that makes one of Base's wrappers of an iterator over a tuple of open type (src/julia/runtime/iterators.jl), `types` its operands'
# own and `typed` what inference has of them; nothing for any other call. The wrapper is of the types the elements were found to have: as a value's
# own type is, they are within whatever inference has of it, which a type saying less would not be (flow_fitting looks)
@quarantine pin"julia/base/iterators.jl:367 zip" "a wrapper of an iterator of one type whatever the tuple's own; Julia differs: dart's generic classes are no names of a value's type" Base.isconcretetype function held_open(flow::TypeFlow, types::Vector{Any}, typed::Vector{Any})::Union{Nothing,DataType}
    holds_open(types) || return nothing
    local W = types[1].parameters[1]
    local of = W === Base.Generator ? Any[flow_spelled(flow, types[3]), types[2]] : Any[flow_spelled(flow, types[2])]
    of[1] === nothing && return nothing
    local held = W{of...}
    isconcretetype(held) || return nothing
    push!(flow.holders, held)
    return Tuple{typeof(hold_open),Core.Typeof(held),Core.Typeof(W),typed[2:end]...}
end

# Base's loop for a call that compares or hashes tuples (src/julia/runtime/tuples.jl), where the tuples' types are open or more than a call is made
# apart for; nothing for any other call, or where a method the program or a package adds may take one of the tuples
@quarantine pin"julia/base/tuple.jl:530 isequal" "the calls Base has a loop over a tuple for" Base.hash function flow_looped(operands::Vector{Vector{Any}}, flow::TypeFlow)::Union{Nothing,Function}
    length(operands[1]) == 1 && length(operands) == 3 || return nothing
    local F = only(operands[1])
    local entered = F === typeof(isequal) || F === typeof(Base._isequal) ? tuple_isequal : F === typeof(==) || F === typeof(Base._eq) ? tuple_equal :
        F === typeof(hash) ? tuple_hash : F === typeof(<) ? tuple_less : F === typeof(isless) ? tuple_isless : return nothing
    local held = Vector{Any}[Any[T for T in types if T <: Tuple && !(T <: UnknownFlow)] for types in operands[2:end]]
    entered === tuple_hash ? !isempty(held[1]) && operands[3] == Any[UInt] || (return nothing) : any(isempty, held) && return nothing
    any(types -> length(types) > MAX_TUPLE_TYPES || any(T -> !isconcretetype(T), types), held) || return nothing
    local own = Core.Compiler.findall(Tuple{F,Tuple,entered === tuple_hash ? UInt : Tuple}, WasmMethodTable(flow.world, flow.trim_patches); limit = typemax(Int32) % Int)
    return own !== nothing && all(m -> m.method.module === Base, own.matches) ? entered : nothing
end

# the method each combination of an open call's operand types dispatches to, and the types of an operand the case is one body for,
# where they are several; a combination no method takes is left out, Julia's MethodError at run time
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the method a call's run-time types select, over the program's overlaid method table" Base.Iterators.product function flow_cases(flow::TypeFlow, ci::Core.CodeInstance, src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState}, e::Expr, pc::Int)::Vector{Tuple{DataType,Core.MethodInstance,Dict{Int,FlowSet}}}
    local table = WasmMethodTable(flow.world, flow.trim_patches)
    local out = Tuple{DataType,Core.MethodInstance,Dict{Int,FlowSet}}[]
    local operands = Vector{Any}[]
    # (an operand may ask of another call's cases, by a value a type is made of: this call's own are kept apart until all are known)
    local sets, drops = FlowSet[], String[]
    # a combination not resolved: the program is refused, or stops where the combination, or any, is met
    local lose!(why::String, types::DataType = NTuple{length(e.args),Any}, wide::Dict{Int,FlowSet} = Dict{Int,FlowSet}()) =
        (why = flow_since(why, join(first(filter(!isempty, drops), 1)));
         flow.stopping ? push!(out, (types, flow_stop(flow, why), wide)) : flow_lost!(flow, why); nothing)
    for a in e.args
        local s = FlowSet()
        flow.dropped = ""
        flow_of!(s, flow, ci, src, sp, a, BitSet())
        push!(drops, flow.dropped)
        for t in s
            t <: UnknownFlow && (drops[end] = get(flow.roots, t.parameters[1], ""); lose!("$(t.parameters[1]), which $(flow_text(flow, Core.Compiler.get_ci_mi(ci).def)) calls $(flow_text(flow, flow_type(e.args[1], src, sp))) with"); return out)
        end
        push!(operands, flow_sorted(flow, s))
        push!(sets, s)
    end
    copy!(flow.drops, drops)
    copy!(flow.operands, sets)
    # (a method may take a family of types: each that reaches a call that knows some by their kind alone is one the program names)
    for s in sets
        (any(flow_kind, s) || count(Base.isType, s) > MAX_TYPES_PER_CASE) && foreach(T -> Base.isType(T) && flow_type_values!(flow, T.parameters[1]), collect(s))
    end
    # many type values one method takes are one case, of their kind, but where the method's answer is each type's own
    local one_case(types) = (found = @something(flow_match(flow, Tuple{types...}, table), flow_family(flow, Tuple{types...}, table), Some(nothing)); found !== nothing && !any(p -> stands_in(last(p).method, last(p).spec_types), found))
    if any(o -> count(Base.isType, o) > MAX_TYPES_PER_CASE, operands)
        local kinds = Vector{Any}[flow_distinct(Any[Base.isType(T) ? typeof(T.parameters[1]) : T for T in o]) for o in operands]
        flow_count(kinds) <= MAX_CASES_PER_CALL && all(one_case, Iterators.product(kinds...)) && (operands = kinds)
    end
    # tuples whose types are many or open are one case, compared or hashed by a loop
    local looped = flow_looped(operands, flow)
    local tuples = Dict{Int,FlowSet}()
    if looped !== nothing
        for k in 2:length(operands)
            local held = union!(FlowSet(), Iterators.filter(T -> T <: Tuple, operands[k]))
            isempty(held) || (tuples[k] = held; operands[k] = Any[Any[T for T in operands[k] if !(T <: Tuple)]; Tuple])
        end
        local entry = Tuple{typeof(looped),(k in keys(tuples) ? Tuple : UInt for k in 2:length(operands))...}
        push!(out, (Tuple{operands[1][1],entry.parameters[2:end]...}, Core.Compiler.specialize_method(Base._which(entry; world = flow.world))::Core.MethodInstance, tuples))
    end
    flow_joined_tuples!(operands, flow, table)
    flow_untaken!(operands, flow, table)
    local shared = flow_shared!(operands, flow, table)
    if flow_count(operands) > MAX_CASES_PER_CALL
        lose!("a call of $(first(operands[1])) with $(join(length.(operands), " x ")) type combinations in $(flow_text(flow, Core.Compiler.get_ci_mi(ci)))")
        return out
    end
    local entered = flow_const(e.args[1], src, sp) == Some{Any}(Base.Broadcast.broadcasted) ? broadcast_entry(Any[flow_type(a, src, sp) for a in e.args[2:end]]) : nothing
    local refused = IdDict{Type,FlowSet}()
    for types in Iterators.product(operands...)
        if looped !== nothing && any(k -> types[k] === Tuple, keys(tuples))
            all(k -> types[k] === Tuple, keys(tuples)) && continue
            # a tuple and another value, whose one method takes any tuple
            local held = merge!(Dict{Int,FlowSet}(k => shared[k] for k in keys(shared) if types[k] === Any), Dict{Int,FlowSet}(k => tuples[k] for k in keys(tuples) if types[k] === Tuple))
            local by = Core.Compiler.findall(Tuple{types...}, table; limit = 8)
            by !== nothing && !by.ambig && length(by.matches) == 1 && by.matches[1].fully_covers && lowered_primitive(by.matches[1].method) === nothing ||
                (lose!("a run-time call $(flow_text(flow, Tuple{types...})) in $(flow_text(flow, Core.Compiler.get_ci_mi(ci))), whose method turns on a type only run time knows", Tuple{types...}, held); continue)
            push!(out, (Tuple{types...}, flow_general(by.matches[1], held), held))
            continue
        end
        # a broadcast over a tuple whose own type only run time knows (src/julia/runtime/broadcast.jl): the function inference entered, or where
        # the types it had said nothing, the one these say
        if types[1] === typeof(Base.Broadcast.broadcasted) && length(types) > 2 && !(types[2] <: Base.Broadcast.BroadcastStyle)
            local entry = entered === nothing && !any(T -> T <: UnknownFlow, types) ? broadcast_entry(Any[types[3:end]...], T -> T <: Tuple && !isconcretetype(T)) : entered
            if entry !== nothing
                local open = Tuple{typeof(entry),types[2:end]...}
                push!(out, (Tuple{types...}, Core.Compiler.specialize_method(Base._which(open; world = flow.world))::Core.MethodInstance, Dict{Int,FlowSet}()))
                continue
            end
        end
        local wide = Dict{Int,FlowSet}(k => shared[k] for k in keys(shared) if types[k] === Any)
        if !isempty(wide)
            local one = Tuple{(haskey(wide, k) ? first(wide[k]) : types[k] for k in eachindex(types))...}
            local found = flow_match(flow, one, table)
            # one of several functions that has no method for any of them (flow_covered): Julia's MethodError
            if found !== nothing && isempty(found) && length(operands[1]) > 1
                # the same for each function called with these, of which there may be hundreds: made once
                local held = get!(refused, Tuple{types[2:end]...}) do
                    local given = Any[haskey(wide, k) ? flow_sorted(flow, wide[k]) : Any[types[k]] for k in 2:length(types)]
                    local made = flow_alone(flow_joined(flow, given))
                    flow_fill!(flow, made, given)
                    made
                end
                flow_method_error!(flow, flow_alone(types[1]), held)
                continue
            end
            found !== nothing && length(found) == 1 && first(only(found)) == one ||
                (lose!("a run-time call of many types, $(flow_text(flow, one)) among them, in $(flow_text(flow, Core.Compiler.get_ci_mi(ci))), whose method turns on a type only run time knows", Tuple{types...}, wide); continue)
            local match = last(only(found))
            lowered_primitive(match.method) === nothing || (lose!("a run-time call of $(match.method.name), lowered at its call", Tuple{types...}, wide); continue)
            push!(out, (Tuple{types...}, flow_general(match, wide), wide))
            continue
        end
        local sig = Tuple{types...}
        local matches = flow_match(flow, sig, table)
        matches === nothing && (matches = flow_family(flow, sig, table))
        # a method whose answer is its arguments' types, given a tuple of open length: they do not say it until the length is known
        matches !== nothing && sized_operand(sig) !== nothing && any(p -> stands_in(last(p).method, last(p).spec_types), matches) && (matches = nothing)
        # (a wrapper holds a tuple of any length)
        matches === nothing && !holds_open(types) && sized_operand(flow_signature(e, src, sp)) !== nothing && push!(flow.lengths, flow_signature(e, src, sp))
        local covered, holder = false, nothing
        if matches === nothing
            # (Base's wrappers of an iterator, which only hold the tuple, are made of its open type instead where its types are many: held_open)
            holder = held_open(flow, Any[types...], Any[flow_type(a, src, sp) for a in e.args])
            local limit = flow.stopping || holder !== nothing ? MAX_STOPPING_CASES : MAX_CASES_PER_CALL
            local each = Any[something(flow_apart(flow, T, limit), Any[T]) for T in types]
            local alone = 1 < flow_count(each) <= limit ? append!(Any[], (flow_match(flow, Tuple{one...}, table) for one in Iterators.product(each...))) : Any[nothing]
            # each combination dispatches by itself, those of no method among them
            any(isnothing, alone) || all(isempty, alone) || (matches = reduce(append!, alone; init = Pair{DataType,Core.MethodMatch}[]))
            covered = !any(isempty, filter(!isnothing, alone))
        end
        if matches === nothing && holder !== nothing
            push!(out, (sig, Core.Compiler.specialize_method(Base._which(holder; world = flow.world))::Core.MethodInstance, wide))
            continue
        end
        # a length only type flow sees is the call's to split (sized_call)
        if matches === nothing && sized_operand(sig) !== nothing && sized_operand(flow_signature(e, src, sp)) === nothing
            push!(out, (sig, sized_call_of(Any[], sig, flow.world).args[1]::Core.MethodInstance, wide))
            continue
        end
        matches === nothing && (lose!("a run-time call $(flow_text(flow, sig)) in $(flow_text(flow, Core.Compiler.get_ci_mi(ci))), whose method turns on a type or a length only run time knows", sig); continue)
        for p in matches
            first(p) === sig && (covered = true)
        end
        covered ||
            (local held = flow_alone(flow_owner(Tuple{types[2:end]...})); flow_fill!(flow, held, Any[Any[T] for T in types[2:end]]); flow_method_error!(flow, flow_alone(types[1]), held))
        for (part, match) in matches
            lowered_primitive(match.method) === nothing || (lose!("a run-time call of $(match.method.name), lowered at its call", part); continue)
            local typed = flow_type(Core.SSAValue(pc), src, sp)
            local written = typed <: Type && typed !== Union{} && !one_type(typed) && !stands_in(match.method, Tuple) ? Any[flow_const(a, src, sp) for a in e.args[2:end]] : Any[]
            push!(out, (part, any(c -> c !== nothing && something(c) isa Union{Int,Bool}, written) ? constant_call_of(written, part, flow.world) :
                flow_inferred(flow, flow_specialization(match, operands), match, typed, flow_signature(e, src, sp)), wide))
        end
    end
    # a method Julia made no body of for these types is no case
    if !isempty(flow.bodiless)
        local cases = copy(out)
        empty!(out)
        for (types, target, wide) in cases
            target in flow.bodiless ? lose!("a run-time call $(flow_text(flow, types)) in $(flow_text(flow, Core.Compiler.get_ci_mi(ci))), of a method that has no body for these types", types, wide) :
                push!(out, (types, target, wide))
        end
    end
    # the shared cases after those of one type each
    isempty(shared) && isempty(tuples) || sort!(out; by = c -> length(c[3]))
    return out
end

@quarantine pin"julia/Compiler/src/typeinfer.jl:1451 compile!" "the closed world's bodies, each CodeInstance beside its CodeInfo" Core.CodeInfo flow_bodies(codeinfos::Vector{Any})::Vector{Tuple{Int,Core.CodeInstance,Core.CodeInfo}} =
    Tuple{Int,Core.CodeInstance,Core.CodeInfo}[(i, codeinfos[i]::Core.CodeInstance, codeinfos[i + 1]::Core.CodeInfo) for i in 1:(length(codeinfos) - 1)
     if codeinfos[i] isa Core.CodeInstance && codeinfos[i + 1] isa Core.CodeInfo]

# one pass over the closed world: what each statement stores, passes and returns; the methods its open calls reach. A body is walked
# once, and again when a set it read has grown
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1835 _WorkList" "a pass of the analysis over every body, repeated until no slot grows, dart's work list" Core.ReturnNode function flow_pass!(flow::TypeFlow, codeinfos::Vector{Any})::Vector{Any}
    local table = WasmMethodTable(flow.world, flow.trim_patches)
    local met = Any[]
    # the raisers whose value something reads
    local raised = Tuple{Core.MethodInstance,Int,Symbol}[(flow_raiser(flow, path, name), k, kind) for (path, name, k, kind) in GENERATED_RAISERS if (flow_raiser(flow, path, name), k, 0) in flow.asked]
    local whole = flow.whole
    flow.whole = false
    empty!(flow.widened)
    # what each body answers, by which a method is analysed for its call (flow_receiver)
    for (_, ci, src) in flow_bodies(codeinfos)
        local mi = Core.Compiler.get_ci_mi(ci)
        flow_list!(flow, ci, src, table)
        haskey(flow.answers, mi) || (flow.answers[mi] = Core.Compiler.widenconst(ci.rettype); flow_receiver(flow, mi))
    end
    for (_, ci, src) in flow_bodies(codeinfos), context in copy(flow_contexts(flow, Core.Compiler.get_ci_mi(ci)))
        local node = flow_node(flow, ci, context)
        whole || node in flow.stale || !(node in flow.walked) || continue
        flow_unreached(flow, Core.Compiler.get_ci_mi(ci)) && continue
        delete!(flow.stale, node)
        push!(flow.walked, node)
        flow.walks += 1
        flow.walking = node
        flow_within_context!(flow, context)
        local mi = Core.Compiler.get_ci_mi(ci)
        # the thrower of a MethodError is in every program: where no call may be of no method, it is never called (dart analyses a procedure
        # when a call reaches it), so nothing it throws reaches a catch
        mi === flow_raiser(flow, (), :throw_method_error) && isempty(flow_held(flow, flow.params, (mi, 2, 0))) && continue
        local sp = Core.Compiler.sptypes_from_meth_instance(mi)
        # the tuple a varargs body gathers says by its type what it holds, but not which arrays: its fields are asked for all the same, since
        # the body may only hand it on, whole, to one that takes them out
        if mi.def isa Method && mi.def.isva
            local gathered = flow_type(Core.Argument(Int(mi.def.nargs)), src, sp)
            flow_settled(gathered) && gathered isa DataType && gathered <: Tuple && any(p -> flow_known(p) && !flow_settled(p), gathered.parameters) && flow_parameter!(FlowSet(), flow, mi, 0)
        end
        local types_of(@nospecialize(a)) = (s = FlowSet(); flow.dropped = ""; flow_of!(s, flow, ci, src, sp, a, BitSet()); s)
        # the constants passed to the parameters of a body that ask for them (flow_values!), `shift` before the first operand's
        local pass_values!(callee::Core.MethodInstance, operands::Vector{Any}, shift::Int = 0) = isempty(flow.values) || begin
            local values_of(k::Int) = (held = FlowSet(); flow_values!(held, flow, ci, src, sp, operands[k]); held)
            local gathers = callee.def isa Method && callee.def.isva ? Int(callee.def.nargs) : typemax(Int)
            for k in eachindex(operands)
                k + shift < gathers && haskey(flow.values, (callee, k + shift)) && flow_join!(flow, flow.values, (callee, k + shift), values_of(k))
            end
            # what a varargs body gathers is the tuple of them
            haskey(flow.values, (callee, gathers)) && flow_join!(flow, flow.values, (callee, gathers), flow_gathered(FlowSet[values_of(k) for k in max(1, gathers - shift):length(operands)]))
        end
        # why the types of some operand are not known, where they are not
        local lost_in(operands::Vector{Any}) = begin
            for a in operands, T in flow_sorted(flow, types_of(a))
                T <: UnknownFlow && return String(T.parameters[1]::Symbol)
            end
            ""
        end
        local store!(@nospecialize(f), e::Expr, @nospecialize(v)) = begin
            local slots = flow_slots(flow, f, e, ci, src, sp, BitSet())
            slots === nothing && return flow_blur!(flow, flow_type(e.args[2], src, sp), "a write to a value of type $(flow_text(flow, flow_type(e.args[2], src, sp))) in $(flow_text(flow, mi.def))")
            # (what it stores, asked for once: a write through a value of any type is one to a slot of each type found there)
            local stored, why = nothing, ""
            for (key, declared) in slots
                (flow_settled(declared) || key isa FieldSlot && key.owner <: GenericMemoryRef) && continue
                stored === nothing && (stored = types_of(v); why = flow.dropped)
                flow.dropped = why
                flow_store!(flow, key, stored)
            end
        end
        # what a call gives the parameters its method was not specialized on
        # the tuple types of these operands, their fields filled
        local made_of(operands::Vector{Any}) = begin
            local made = flow_tuples(flow, ci, src, sp, Expr(:call, Core.tuple, operands...), BitSet())
            local parts, why = Any[], ""
            for a in operands
                push!(parts, types_of(a))
                isempty(why) && (why = flow.dropped)
            end
            flow.dropped = why
            made === nothing || flow_fill!(flow, made, parts)
            made
        end
        local pass!(callee::Core.MethodInstance, operands::Vector{Any}, pc::Int) = begin
            local declared = (Base.unwrap_unionall(callee.specTypes)::DataType).parameters
            flow_entering!(flow, callee)
            pass_values!(callee, operands)
            # each operand's types, asked for once for all the contexts the callee is walked in
            local passed = Vector{Union{Nothing,Pair{FlowSet,String}}}(nothing, length(operands))
            local types_at(k::Int) = begin
                passed[k] === nothing && (passed[k] = types_of(operands[k]) => flow.dropped)
                flow.dropped = last(passed[k])
                first(passed[k])
            end
            for (c, received) in flow_entered(flow, callee, k -> types_of(operands[k]), ci, pc)
              flow_enter!(flow, callee, c)
              for k in eachindex(operands)
                k <= length(declared) && flow_settled(declared[k]) || flow_join!(flow, flow.params, (callee, k, c), received !== nothing && k == flow.receivers[callee] ? received : types_at(k))
              end
              callee.def isa Method && callee.def.isva && flow_calls!(flow, callee)
              if callee in flow.gathers
                local rest = made_of(operands[callee.def.nargs:end])
                flow_join!(flow, flow.params, (callee, 0, c), rest === nothing ? (u = FlowSet(); flow_unknown!(u, "the varargs tuple of $(flow_text(flow, callee.def))"); u) : rest)
              end
            end
        end
        # one array's elements are the other's too
        local copied!(into::FlowSet, from::FlowSet) = begin
            local memory(@nospecialize(S)) = S <: GenericMemory ? S : GenericMemory{S.parameters...}
            for S in from, T in into
                S <: Union{GenericMemory,GenericMemoryRef} && T <: Union{GenericMemory,GenericMemoryRef} && isconcretetype(S) && isconcretetype(T) && !flow_settled(eltype(memory(T))) || continue
                local held = FlowSet()
                flow_take!(held, flow, PooledSlot(memory(S), 0, flow_made(from, S)), eltype(memory(S)))
                foreach(id -> flow_store!(flow, MemorySlot(memory(T), id), held), flow_made(into, T))
            end
        end
        local alive = flow_alive!(flow, ci, src, sp)
        # (a call of the runtime's unchecked cast becomes a cast where it stands: its body, which asserts, is never run)
        local checked = !isempty(raised) && mi.def !== only(methods(PACKAGE.Runtime.unsafe_cast))
        for pc in eachindex(src.code)
            pc in alive || continue
            local e = flow_rhs(src.code[pc])
            # a body Julia folded to a constant is its return alone, with no statement types
            src.ssavaluetypes isa Vector{Any} && src.ssavaluetypes[pc] isa Core.Const && flow_constant!(flow, src.ssavaluetypes[pc].val)
            for a in (e isa Expr ? e.args : e isa Core.PhiNode || e isa Core.PhiCNode ? Any[e.values[i] for i in eachindex(e.values) if isassigned(e.values, i)] :
                      e isa Union{Core.ReturnNode,Core.PiNode,Core.UpsilonNode} && isdefined(e, :val) ? Any[e.val] : Any[e])
                local c = a isa QuoteNode ? Some{Any}(a.value) : a isa GlobalRef ? flow_const(a, src, sp) : a isa Union{Core.SSAValue,Core.Argument,Expr} ? nothing : Some{Any}(a)
                c === nothing || flow_constant!(flow, c.value)
            end
            if checked
                for (kind, a) in flow_checked(e, src, sp), (raiser, k, raises) in raised
                    kind === raises || continue
                    local given = types_of(a)
                    # a reference out of bounds raises with the array it points into
                    kind === :bounds && foreach(S -> foreach(id -> flow_instance!(given, GenericMemory{S.parameters...}, id), flow_made(given, S)), DataType[S for S in given if flow_tracked(S) && S <: GenericMemoryRef])
                    kind === :bounds && foreach(S -> push!(given, GenericMemory{S.parameters...}), DataType[S for S in given if S <: GenericMemoryRef && isconcretetype(S) && !flow_tracked(S)])
                    flow_join!(flow, flow.params, (raiser, k, 0), given)
                end
            end
            e isa Core.PiNode && flow_narrowed!(flow, Core.Compiler.widenconst(e.typ), types_of, e.val)
            Meta.isexpr(e, :call) && haskey(flow.values, (mi, -pc)) && !flow_is_open(table, e, src, sp, pc) &&
                flow_join!(flow, flow.values, (mi, -pc), flow_instances(flow, mi, types_of(Core.SSAValue(pc))))
            Meta.isexpr(e, :call) && length(e.args) == 3 && flow_const(e.args[1], src, sp) === Some{Any}(Core.typeassert) &&
                flow_narrowed!(flow, Core.Compiler.widenconst(flow_type(Core.SSAValue(pc), src, sp)), types_of, e.args[2])
            if e isa Core.ReturnNode
                isdefined(e, :val) && flow_join!(flow, flow.results, (mi, context), types_of(e.val))
                isdefined(e, :val) && haskey(flow.values, (mi, 0)) && (held = FlowSet(); flow_values!(held, flow, ci, src, sp, e.val); flow_join!(flow, flow.values, (mi, 0), held))
            elseif Meta.isexpr(e, :new) || Meta.isexpr(e, :splatnew)
                local made = Meta.isexpr(e, :new) ? flow_new_types(flow, ci, src, sp, e, BitSet()) : nothing
                if made === nothing
                    # in a program that may stop, the statement ends it (rewrite_open_calls!): there is no such object
                    flow.stopping && continue
                    local T = flow_type(e.args[1], src, sp)
                    T = Base.isType(T) ? T.parameters[1] : T
                    flow_blur!(flow, T isa DataType && isconcretetype(T) && T !== DataType ? T : flow_type(Core.SSAValue(pc), src, sp), "an object of a type made at run time in $(flow_text(flow, mi.def))")
                    continue
                end
                for T in made, k in 2:length(e.args)
                    flow_settled(fieldtype(T, k - 1)) || flow_store!(flow, FieldSlot(T, k - 1, flow_tracked(T) ? flow_site!(flow, ci, pc, T) : 0), types_of(e.args[k]))
                end
            elseif Meta.isexpr(e, :invoke)
                local callee = flow_target(e.args[1])
                # what the runtime's thrower is given is what a catch sees
                callee.def isa Method && callee.def.module === Runtime && callee.def.name in (:Error__throw_with_current_stack_trace, :Error__throw) &&
                    !(mi.def isa Method && mi.def.name === :Error__throw_with_current_stack_trace) && flow_join!(flow, flow.slots, ThrownSlot(), types_of(e.args[3]))
                pass!(callee, e.args[2:end], pc)
                # these two store in the memory they are given, lowered where they are called
                callee.def === only(methods(PACKAGE.wasm_memory_copy!)) && copied!(types_of(e.args[3]), types_of(e.args[4]))
                if callee.def === only(methods(PACKAGE.wasm_memory_fill!))
                    local filled = flow_slots(flow, Core.memoryrefset!, Expr(:call, Core.memoryrefset!, e.args[3:4]...), ci, src, sp, BitSet())
                    filled === nothing ? flow_blur!(flow, flow_type(e.args[3], src, sp), "a write to a value of type $(flow_text(flow, flow_type(e.args[3], src, sp))) in $(flow_text(flow, mi.def))") :
                        foreach(((key, declared),) -> flow_settled(declared) || flow_store!(flow, key, types_of(e.args[4])), filled)
                end
            elseif flow_is_open(table, e, src, sp, pc)
                local cases = flow_cases(flow, ci, src, sp, e, pc)
                local drops, sets = copy(flow.drops), copy(flow.operands)
                for (sig, target, wide) in cases
                    # one that ends the program answers nothing and enters no body
                    stop_reason(target) === nothing || continue
                    haskey(flow.values, (mi, -pc)) && flow_join!(flow, flow.values, (mi, -pc), flow_valued(flow, target, 0))
                    flow.dropped = ""
                    # what the case passes to a parameter the method was not specialized on
                    local declared = (Base.unwrap_unionall(target.specTypes)::DataType).parameters
                    local shift = length(flow_before(target))
                    # (a function that holds the call's type is of a type of its own, compiled anew: it holds the list of its parts)
                    local given = sig.parameters
                    local passed(k::Int) = begin
                        local out = FlowSet()
                        # one body for every type of a kind is given the types the call has: a method that only hands a type on, a keyword
                        # call's, enters another that turns on it. Past the limit it is any type of that kind
                        local values = flow_kind(given[k]) ? Any[T for T in sets[k] if Base.isType(T) && typeof(T.parameters[1]) === given[k]] : Any[]
                        if !isempty(values) && !(given[k] in sets[k]) && length(values) <= MAX_GATHERED_TYPES
                            foreach(T -> push!(out, T), values)
                            return out
                        end
                        haskey(wide, k) || return flow_keep!(out, sets[k], given[k])
                        for T in wide[k]
                            flow_keep!(out, sets[k], T)
                        end
                        out
                    end
                    # one with no body yet may answer an array: the call is read again once it has one. What it passes is kept all the same, for
                    # by then the call may be of other types and enter another body, and this one of no caller is still read (flow_close!)
                    pass_values!(target, e.args, shift)
                    local bodied = haskey(flow.answers, target) || target in flow.reached
                    bodied || push!(flow.stale, node)
                    for (c, received) in (bodied ? flow_entered(flow, target, k -> passed(k - shift), ci, pc) : (0 => nothing,))
                        flow.dropped = ""
                        if bodied
                            flow_enter!(flow, target, c)
                            push!(flow.asked, (target, c))
                            flow_join!(flow, flow.results, (ci, pc, context), flow_held(flow, flow.results, (target, c)))
                        end
                        for k in 2-min(shift, 1):length(sig.parameters)
                            flow.dropped = drops[k]
                            k + shift <= length(declared) && flow_settled(declared[k + shift]) || flow_join!(flow, flow.params, (target, k + shift, c), received !== nothing && k + shift == flow.receivers[target] ? received : passed(k))
                        end
                        flow.dropped = join(first(filter(!isempty, drops), 1))
                        target.def.isva && flow_calls!(flow, target)
                        if target in flow.gathers
                            local rest = Any[passed(k) for k in target.def.nargs-shift:length(sig.parameters)]
                            local gathered = FlowSet()
                            local kinds = Any[flow_distinct(Any[flow_widened!(flow, flow_erased(T)) for T in part]) for part in rest]
                            flow_count(kinds) > MAX_TUPLE_TYPES && !flow.apart ? push!(gathered, flow_joined(flow, kinds)) :
                            flow_count(kinds) > MAX_CASES_PER_CALL ? flow_unknown!(gathered, "the varargs tuple of $(flow_text(flow, target.def))") :
                                union!(gathered, (flow_owner(Tuple{types...})::DataType for types in Iterators.product(kinds...)))
                            flow_fill!(flow, gathered, rest)
                            flow_join!(flow, flow.params, (target, 0, c), gathered)
                        end
                    end
                    target in flow.reached && continue
                    push!(flow.reached, target)
                    push!(met, target)
                    target.def isa Method || continue
                    local n = flow.instances[target.def] = get(flow.instances, target.def, 0) + 1
                    # its calls are read again, to share one body
                    n > MAX_INSTANCES_PER_METHOD && !(target.def in flow.general) && (push!(flow.general, target.def); flow_grown!(flow))
                end
            elseif Meta.isexpr(e, :call)
                local f = flow_const(e.args[1], src, sp)
                if f === nothing || !(f.value isa Core.Builtin)
                    # a call Julia proved to throw: of no method, which becomes the MethodError, or of the one method that throws
                    # (_rewrite_must_throw_calls!)
                    local thrower = _must_throw_resolution(src, sp, pc, table)
                    thrower === :throw_methoderror &&
                        flow_method_error!(flow, types_of(e.args[1]), made_of(e.args[2:end]), lost_in(e.args[2:end]))
                    thrower isa Core.MethodInstance && pass!(thrower, e.args, pc)
                end
                f === nothing && continue
                if f.value === Core.throw
                    flow_join!(flow, flow.slots, ThrownSlot(), types_of(e.args[2]))
                elseif f.value === Core.throw_methoderror
                    flow_join!(flow, flow.slots, ThrownSlot(), flow_alone(MethodError))
                    flow_method_error!(flow, types_of(e.args[2]), made_of(e.args[3:end]), lost_in(e.args[3:end]))
                elseif f.value === Core.tuple
                    # what a new tuple holds, by the type it has at run time; one of unknown parts may be any tuple type
                    local T = flow_owner(flow_type(Core.SSAValue(pc), src, sp))
                    if T isa DataType && isconcretetype(T)
                        for k in 2:length(e.args)
                            flow_settled(fieldtype(T, k - 1)) || flow_join!(flow, flow.slots, FieldSlot(T, k - 1), types_of(e.args[k]))
                        end
                    elseif made_of(e.args[2:end]) === nothing
                        flow_blur!(flow, T, flow_tuples_why(flow, ci, src, sp, e, BitSet()))
                    end
                elseif f.value === Core.svec
                    for value in e.args[2:end]
                        flow_join!(flow, flow.slots, VectorSlot(), types_of(value))
                    end
                elseif f.value === Core.apply_type
                    # a parameter that is no type is a value the type then holds
                    for value in e.args[3:end]
                        flow_join!(flow, flow.slots, VectorSlot(), filter!(T -> !(T <: Type || T <: TypeVar || T <: UnknownFlow), types_of(value)))
                    end
                elseif f.value === Core.finalizer
                    # the builtin's port takes the object, then the function (src/julia/subset.jl runtime_port_rows)
                    local port = _entry_specialization(only(methods(first(libjulia_ports(Core.finalizer)))).sig, flow.world)
                    flow_join!(flow, flow.params, (port, 2, 0), types_of(e.args[3]))
                    flow_join!(flow, flow.params, (port, 3, 0), types_of(e.args[2]))
                elseif f.value === Core.setfield!
                    store!(f.value, e, e.args[4])
                elseif f.value === Core.memoryrefset!
                    store!(f.value, e, e.args[3])
                elseif f.value === Core._expr
                    # an Expr keeps its arguments in a Vector{Any} (julia/src/builtins.c:1670 jl_f__expr)
                    local memory, array = flow_site!(flow, ci, pc, Memory{Any}), flow_site!(flow, ci, pc, Vector{Any})
                    for value in e.args[3:end]
                        flow_store!(flow, MemorySlot(Memory{Any}, memory), types_of(value))
                    end
                    flow_store!(flow, FieldSlot(Vector{Any}, 1, array), flow_instance!(FlowSet(), MemoryRef{Any}, memory))
                    flow_store!(flow, FieldSlot(Expr, 2), flow_instance!(FlowSet(), Vector{Any}, array))
                elseif f.value === Core.setglobal! && length(e.args) >= 4
                    local owner, name = flow_const(e.args[2], src, sp), flow_const(e.args[3], src, sp)
                    if owner !== nothing && name !== nothing && owner.value isa Module && name.value isa Symbol
                        flow_join!(flow, flow.slots, GlobalSlot(flow.world, GlobalRef(owner.value, name.value)), types_of(e.args[4]))
                    else
                        flow_blur!(flow, Core.Binding, "an assignment of a global named at run time in $(flow_text(flow, mi.def))")
                    end
                elseif f.value in (Core.swapglobal!, Core.modifyglobal!, Core.replaceglobal!, Core.setglobalonce!)
                    flow_blur!(flow, Core.Binding, "$(f.value) in $(flow_text(flow, mi.def))")
                elseif f.value in (Core.swapfield!, Core.modifyfield!, Core.replacefield!, Core.setfieldonce!, Core.memoryrefswap!, Core.memoryrefmodify!,
                                   Core.memoryrefreplace!, Core.memoryrefsetonce!)
                    all(a -> flow_known(flow_type(a, src, sp)), e.args) || flow_blur!(flow, flow_type(e.args[2], src, sp), "$(f.value) in $(flow_text(flow, mi.def))")
                elseif f.value in (Core.Intrinsics.pointerset, Core.Intrinsics.atomic_pointerset, Core.Intrinsics.atomic_pointerswap, Core.Intrinsics.atomic_pointerreplace,
                                   Core.Intrinsics.atomic_pointermodify)
                    # whose element or field it is, a pointer does not say; one to plain data holds no object whose type could be told
                    local P = Core.Compiler.widenconst(flow_type(e.args[2], src, sp))
                    P isa DataType && P <: Ptr && isbitstype(P.parameters[1]) || flow_blur!(flow, Any, "a write through a pointer in $(flow_text(flow, mi.def))")
                end
            elseif Meta.isexpr(e, :invoke_modify)
                flow_entering!(flow, flow_target(e.args[1]))
                all(a -> flow_known(flow_type(a, src, sp)), e.args[2:end]) || flow_blur!(flow, Any, "a modifying write in $(flow_text(flow, mi.def))")
            elseif Meta.isexpr(e, :foreigncall) && foreign_name(e) === :jl_genericmemory_copyto
                copied!(types_of(e.args[6]), types_of(e.args[8]))
            elseif Meta.isexpr(e, :foreigncall)
                # a rethrow throws its operand and writes nothing
                foreign_name(e) === :jl_rethrow_other && (flow_join!(flow, flow.slots, ThrownSlot(), types_of(e.args[6])); continue)
                # the host's own functions keep what they are given and write to none of it
                flow_host_name(e) === nothing || continue
                local port = flow_port(flow, e)
                if port !== nothing
                    # one only a call met here reaches has no body yet
                    if !haskey(flow.answers, port) && !(port in flow.reached)
                        push!(flow.entries, port)
                        push!(flow.reached, port)
                        push!(met, port)
                    end
                    for k in 1:length(e.args[3])
                        flow_join!(flow, flow.params, (port, k + 1, 0), types_of(e.args[5 + k]))
                    end
                    continue
                end
                all(a -> flow_known(flow_type(a, src, sp)), e.args[6:end]) || flow_blur!(flow, Any, "the foreign call $(e.args[1]) in $(flow_text(flow, mi.def))")
            end
        end
    end
    flow.walking = nothing
    return met
end

"""
    resolve_open_calls!(flow, codeinfos, infer!) -> Bool

Grows the closed world until it holds every method an open call reaches: passes until no slot grows, each new method
inferred by `infer!`. False where a value could not be followed (`flow.lost`), the calls then the verifier's errors. The first
pass and the last walk every body, so what the analysis answers is at rest however its passes came to it.
"""
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:2008 TypeFlowAnalysis" "dart's TypeFlowAnalysis.process, run to its fixpoint; Julia differs: a method met is inferred by Julia before the next pass" Base.isempty function resolve_open_calls!(flow::TypeFlow, codeinfos::Vector{Any}, infer!)::Bool
    flow.whole = true
    flow.rested = false
    local bodied, seen = Base.IdSet{Core.MethodInstance}(), 0
    while true
        flow.changed = false
        flow.lost = nothing
        local whole = flow.whole
        local met = flow_pass!(flow, codeinfos)
        flow_refused!(flow)
        flow.lost === nothing || return false
        length(flow.reached) > 10 * MAX_CASES_PER_CALL && (flow_lost!(flow, "more than $(10 * MAX_CASES_PER_CALL) methods reached by run-time calls, $(flow_most(flow))"); return false)
        # (each body is read again as the types that reach it grow, so a larger program has more to read)
        flow.walks > MAX_WALKS + 100 * length(codeinfos) && (flow_lost!(flow, "a program whose types still grew after $(flow.walks) readings of its $(length(codeinfos) ÷ 2) method bodies, $(flow_most(flow))"); return false)
        isempty(met) && !flow.changed && !whole && (flow.whole = true; continue)
        isempty(met) && !flow.changed && flow_close!(flow, codeinfos)
        isempty(met) && !flow.changed && return (flow.rested = true)
        isempty(met) && continue
        infer!(met)
        # Julia makes no body where a generated function's types are open or its generator throws, and infer! keeps none of a function answered
        # by its types alone: a program that may stop, stops there, and any other is narrowed first (rewrite_open_calls!)
        for k in seen+1:length(codeinfos)
            codeinfos[k] isa Core.CodeInstance && push!(bodied, Core.Compiler.get_ci_mi(codeinfos[k]))
        end
        seen = length(codeinfos)
        for target in met
            target in bodied || !flow.stopping && called_by_types(target) || (push!(flow.bodiless, target); flow_grown!(flow))
        end
    end
end

# a set's types as one type, Any where the analysis lost one
@quarantine pin"pkg/vm/lib/transformations/type_flow/transformer.dart:564 AnnotateKernel._setInferredType" "a set of types as the type a later phase reads" Base.any flow_union(s::FlowSet)::Type =
    any(t -> t <: UnknownFlow, s) ? Any : flow_united(s)

# whether a type holds each of a set's, one the analysis lost being any. Each by itself: a union of thousands takes minutes to make
@quarantine pin"julia/src/subtype.c:2348 jl_subtype" "each type of a set under one type" Base.all function flow_within(s::FlowSet, @nospecialize(T::Type))::Bool
    # (T is held, not captured: a closure over a type is of a type of its own)
    local under = Ref{Type}(T)
    return all(S -> S <: UnknownFlow ? Any === under[] : S <: under[], s)
end

# the signature of an open call, as inference looks its methods up
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:110 abstract_call_gf_by_type" "an open call's signature, the type Julia's inference finds its methods by" Core.Compiler.argtypes_to_type flow_signature(e::Expr, src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState})::Type =
    Core.Compiler.argtypes_to_type(Any[Core.Compiler.argextype(a, src, sp) for a in e.args])

"""
    counted_splats(flow, codeinfos, counted) -> IdDict{Type,Bool}

The signatures of the calls Julia compiles for each length they meet: an open call whose method turns on the length of a
tuple it is given (`flow.lengths`), and the splats whose number of arguments the program needs in a type: a splat's varargs method that returns
a type its arguments' number is part of, or in which, or in a method it hands them to, a call is given a value of such a type. Each is
then called for each number of arguments (counted_args_source). Where `counted` has them all, the splats into tuples. Beside each, whether it is its answer's type that turns on the number.
"""
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the splats whose calls Julia compiles for each number of arguments they meet" Core.Compiler.singleton_type function counted_splats(flow::TypeFlow, codeinfos::Vector{Any}, counted::IdDict{Type,Bool})::IdDict{Type,Bool}
    local table = WasmMethodTable(flow.world, flow.trim_patches)
    local bodies = Dict{Core.MethodInstance,Tuple{Core.CodeInstance,Core.CodeInfo}}()
    for (_, ci, src) in flow_bodies(codeinfos)
        bodies[Core.Compiler.get_ci_mi(ci)] = (ci, src)
    end
    local enters(mi::Core.MethodInstance, f::Function) = mi.def isa Method && Core.Compiler.singleton_type((Base.unwrap_unionall(mi.specTypes)::DataType).parameters[1]) === f
    local open_type(@nospecialize(T)) = !flow_known(T) && unsized(T)
    local apart = Ref(false)
    local function turns(mi::Core.MethodInstance, seen::Base.IdSet{Core.MethodInstance})::Bool
        mi in seen && return false
        push!(seen, mi)
        local found = get(bodies, mi, nothing)
        found === nothing && return false
        local ci, src = found
        open_type(Core.Compiler.widenconst(ci.rettype)) && return (apart[] = true)
        local sp = Core.Compiler.sptypes_from_meth_instance(mi)
        for pc in eachindex(src.code)
            local e = flow_rhs(src.code[pc])
            if flow_is_open(table, e, src, sp, pc) && any(a -> unsized(flow_type(a, src, sp)), e.args[2:end])
                # one method takes the call whatever the length: the number turns on it only where it does in that method
                local sig = Tuple{Any[flow_type(a, src, sp) for a in e.args]...}
                local taken = flow_match(flow, sig, table)
                taken !== nothing && length(taken) == 1 && first(only(taken)) == sig || return true
                any(m -> m.def === last(only(taken)).method && unsized(Base.unwrap_unionall(m.specTypes)) && turns(m, seen), collect(keys(bodies))) && return true
                continue
            end
            Meta.isexpr(e, :invoke) || continue
            local called = e.args[1] isa Core.CodeInstance ? Core.Compiler.get_ci_mi(e.args[1]) : e.args[1]::Core.MethodInstance
            (enters(called, enter_varargs) || unsized(Base.unwrap_unionall(called.specTypes))) && turns(called, seen) && return true
        end
        return false
    end
    local out = IdDict{Type,Bool}()
    for mi in keys(bodies)
        enters(mi, apply_segments) || enters(mi, apply_args) || continue
        apart[] = false
        turns(mi, Base.IdSet{Core.MethodInstance}()) && (out[marked_signature(mi.specTypes.parameters[2])] = apart[])
    end
    for sig in flow.lengths
        out[sig] = false
    end
    all(S -> haskey(counted, S), keys(out)) || return out
    # the length is in a type by no call seen here, a type made of a tuple's own (t .+ 1): the tuples the program splats into being
    # are then made by their lengths
    for (mi, (_, src)) in bodies
        mi.def isa Method && parentmodule(mi.def) === parentmodule(apply_args) && continue
        local sp = Core.Compiler.sptypes_from_meth_instance(mi)
        for pc in eachindex(src.code)
            local e = flow_rhs(src.code[pc])
            Meta.isexpr(e, :call) && length(e.args) >= 4 && Core.Compiler.singleton_type(flow_type(e.args[1], src, sp)) === Core._apply_iterate || continue
            splat_call(e.args[2:end], a -> Core.Compiler.argextype(a, src, sp), a -> a isa Core.SSAValue ? src.code[a.id] : nothing, flow.world, S -> (S.parameters[1] === typeof(Core.tuple) && (out[S] = true); false))
        end
    end
    return out
end

# the call that one by a tuple's length stands for (sized_call_of): its signature, and what each length's call returns
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the call made for each length of a tuple, as the one call the program wrote" Base.unwrap_unionall function flow_sized(flow::TypeFlow, @nospecialize(e))::Union{Nothing,Tuple{Type,FlowSet}}
    Meta.isexpr(e, :invoke) || return nothing
    local mi = flow_target(e.args[1])
    mi.def isa Method && mi.def.name === :sized_call && parentmodule(mi.def) === parentmodule(sized_call) || return nothing
    return Tuple{(Base.unwrap_unionall(mi.specTypes)::DataType).parameters[3:end]...}, get(FlowSet, flow.results, (mi, 0))
end

# the splat that a call of its port stands for (splat_call): the signature inference meets it under, its last parameter the Vararg, and what
# the port's body returns
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "the call of the gathered arguments, as the one splat the program wrote" Base.unwrap_unionall function flow_splat(flow::TypeFlow, @nospecialize(e))::Union{Nothing,Pair{Type,Type}}
    Meta.isexpr(e, :invoke) || return nothing
    local mi = flow_target(e.args[1])
    mi.def isa Method && mi.def.name in (:apply_segments, :apply_args) && parentmodule(mi.def) === parentmodule(apply_segments) || return nothing
    local found = FlowSet()
    for c in flow_contexts(flow, mi)
        union!(found, get(FlowSet, flow.results, (mi, c)))
    end
    # a body whose type inference gave needs no walk to be answered
    local answer = !isempty(found) ? flow_answer(found) : e.args[1] isa Core.CodeInstance ? Core.Compiler.widenconst(e.args[1].rettype) : Any
    return Pair{Type,Type}(marked_signature((Base.unwrap_unionall(mi.specTypes)::DataType).parameters[2]), answer)
end

# the types a call was found to return as one answer, `Any` past the types an answer may be of: a union of more would be made only to be
# dropped (answer_call), and one of thousands takes minutes to make
@quarantine pin"pkg/vm/lib/transformations/type_flow/transformer.dart:564 AnnotateKernel._setInferredType" "the type found for a call, where it is narrow enough to keep" Base.uniontypes function flow_answer(found::FlowSet)::Type
    length(found) > MAX_ANSWER_TYPES && !any(flow_kind, found) && return Any
    local answer = flow_union(found)
    return length(Base.uniontypes(answer)) > MAX_ANSWER_TYPES ? Any : answer
end

"""
    flow_answers(flow, codeinfos, counted) -> Union{FlowAnswers,Nothing}

What a finished analysis found where inference answered `Any`: what each open call returns, and what each untyped array
element or field holds. Nothing where no answer is narrower than `Any`.
"""
@quarantine pin"pkg/vm/lib/transformations/type_flow/transformer.dart:564 AnnotateKernel._setInferredType" "the types the analysis found, kept for the later phase" Base.push! function flow_answers(flow::TypeFlow, codeinfos::Vector{Any}, counted::IdDict{Type,Bool})::Union{FlowAnswers,Nothing}
    local table = WasmMethodTable(flow.world, flow.trim_patches)
    local answers = FlowAnswers(counted)
    for (_, ci, src) in flow_bodies(codeinfos)
        push!(answers.bodies, Core.Compiler.get_ci_mi(ci))
        local sp = Core.Compiler.sptypes_from_meth_instance(Core.Compiler.get_ci_mi(ci))
        for pc in eachindex(src.code)
            local e = flow_rhs(src.code[pc])
            flow_is_open(table, e, src, sp, pc) && push!(answers.calls, flow_signature(e, src, sp) => flow_answer(flow_result(flow, ci, pc)))
            local sized = flow_sized(flow, e)
            sized === nothing || push!(answers.calls, first(sized) => flow_answer(last(sized)))
            local splat = flow_splat(flow, e)
            splat === nothing || push!(answers.calls, splat)
        end
    end
    for slot in keys(flow.slots)
        # a tuple's fields are no assumption: Julia's optimizer removes most tuples before this analysis reads the program, so inference,
        # which reads it before the optimizer, meets tuples whose values were never seen here
        slot isa MemorySlot || slot isa FieldSlot && !(slot.owner <: Tuple) || continue
        # an array's own elements have no answer: inference has one for each element type
        slot.made == 0 && !flow_known(slot isa MemorySlot ? slot.eltype : fieldtype(slot.owner, slot.index)) || continue
        local s = FlowSet()
        flow_read!(s, flow, slot)
        length(s) > MAX_ANSWER_TYPES && continue
        local found = flow_union(s)
        (found === Any || found === Union{}) && continue
        # one answer for every array of a type would mix what each was found to hold: where some hold less, their elements' calls stay the analysis's
        slot isa MemorySlot && found isa Union && any(p -> first(p) isa MemorySlot && first(p).eltype === slot.eltype && first(p).made > 0 && 0 < length(last(p)) < length(s), flow.slots) && continue
        slot isa MemorySlot ? (answers.elements[slot.eltype] = found) : (answers.fields[(slot.owner, slot.index)] = found)
    end
    return all(c -> last(c) === Any, answers.calls) && isempty(answers.elements) && isempty(answers.fields) ? nothing : answers
end

"""
    answers_hold(answers, flow, codeinfos) -> Bool

Whether every type the second inference assumed covers what the analysis of its own closed world finds: each open call's
results within the answer for its signature and within the type inferred for the call, each slot's types within the slot's. A run of the program then never leaves
the assumptions: its first step that would is a call or a write this check has seen.
"""
@quarantine pin"julia/src/subtype.c:2348 jl_subtype" "the assumptions of the second inference are checked against its own analysis; Julia differs: dart's analysis and its later phases read one program, never inferred again" Core.Compiler.sptypes_from_meth_instance function answers_hold(answers::FlowAnswers, flow::TypeFlow, codeinfos::Vector{Any})::Bool
    # an analysis that lost a value found nothing to check them against
    flow.lost === nothing || return false
    local table = WasmMethodTable(flow.world, flow.trim_patches)
    for (_, ci, src) in flow_bodies(codeinfos)
        local sp = Core.Compiler.sptypes_from_meth_instance(Core.Compiler.get_ci_mi(ci))
        for pc in eachindex(src.code)
            local e = flow_rhs(src.code[pc])
            local sized = flow_sized(flow, e)
            sized !== nothing || flow_is_open(table, e, src, sp, pc) || continue
            local found = sized === nothing ? flow_result(flow, ci, pc) : last(sized)
            local answer = answer_call(answers, sized === nothing ? flow_signature(e, src, sp) : first(sized))
            # and within the type inference gave the call, which may come of a body no call enters (answers_calls)
            local typed = Core.Compiler.widenconst((src.ssavaluetypes::Vector{Any})[pc])
            flow_within(found, answer) && flow_within(found, typed) || return false
        end
    end
    local held(slot::Union{MemorySlot,FieldSlot}, @nospecialize(T::Type)) = (s = FlowSet(); flow_read!(s, flow, slot); flow_within(s, T))
    return all(((E, T),) -> held(MemorySlot(GenericMemory{:not_atomic,E,Core.CPU}), T), collect(answers.elements)) &&
           all((((O, k), T),) -> held(FieldSlot(O, k), T), collect(answers.fields))
end

# how many times a program is inferred under assumptions before it stands as first inferred
@quarantine pin"julia/Compiler/src/types.jl:199 InferenceParams" "Julia bounds its inference's repeated work by constants of this size (max_union_splitting)" Core.Int const ANSWER_ROUNDS = Core.Int(4)
# a program whose run-time calls reach more methods than this is built as first inferred: each round infers it whole again, for types that
# make its code tighter and never change what it answers
@quarantine pin"pkg/vm/lib/transformations/type_flow/config.dart:6 TFAConfiguration" "dart's largeSummarySize, past which the analysis is coarser" Core.Int const MAX_ANSWERED_METHODS = Core.Int(2000)

"""
    widen_answers(answers) -> Union{FlowAnswers,Nothing}

The assumptions with every store they missed (note_store!) let in, and without the answers a call was found outside of (note_answer!),
and with the reads they answered short (short_reads!) let in, for another inference; none where they missed none. A
field past Julia's own limit on a union's types is no longer assumed, so each field widens at most that often.
"""
@quarantine pin"pkg/vm/lib/transformations/type_flow/analysis.dart:1251 _FieldValue.setValue" "a field whose value grew is read again by what depended on it; Julia differs: the program is inferred again whole" Base.copy! function widen_answers(answers::FlowAnswers)::Union{FlowAnswers,Nothing}
    isempty(answers.missed) && isempty(answers.outside) && isempty(answers.short) && return nothing
    local wider = FlowAnswers(answers.counted)
    copy!(wider.calls, answers.calls)
    append!(wider.calls, answers.short)
    union!(wider.refused, answers.refused, answers.outside)
    copy!(wider.elements, answers.elements)
    union!(wider.bodies, answers.bodies)
    for (slot, found) in answers.fields
        local all_stored = Union{found, get(answers.missed, slot, Union{})}
        flow_known(all_stored) && length(Base.uniontypes(all_stored)) <= MAX_ANSWER_TYPES && (wider.fields[slot] = all_stored)
    end
    return wider
end

"""
    inflate_owned_ir!(body, mi) -> IRCode

A body's IR with its line information owned by `mi`, as the optimizer's own (Compiler/src/optimize.jl:1116), which
inflate_ir! leaves out and writing the body back needs. It carries the lines through and answers nothing from them
(LOCATION_READERS, src/julia/nir.jl).
"""
@quarantine pin"julia/Compiler/src/ssair/legacy.jl:22 inflate_ir!" "an inferred body's IR, ready for Julia's inliner and to be written back" Core.Compiler.inflate_ir! function inflate_owned_ir!(body::Core.CodeInfo, mi::Core.MethodInstance)::Core.Compiler.IRCode
    local ir = Core.Compiler.inflate_ir!(body, mi)
    ir.debuginfo.def = mi
    return ir
end

"""
    open_operands(e, known) -> Vector{Tuple{Int,DataType}}

The operands of a call whose values may be of several types by what inference knows, only one of which the call takes there, each with that
type: for an intrinsic the other operand's, of two alike, or the one of a size the conversion is from; for a method's body the type
it is compiled for. Julia's inference holds a test of a tuple
(`(x, y) isa Tuple{Int,Int}`) of the tuple and not of what was put in it, so what the test proved of `y` is not in its type; Julia's
codegen leaves the call to its runtime, which reads the value's own type and refuses any other.
"""
@quarantine pin"julia/src/runtime_intrinsics.c:1032 jl_intrinsic_cvt" "an intrinsic of a value whose type only run time knows reads it as the one type it takes there, and refuses any other" Core.Intrinsics.trunc_int function open_operands(@nospecialize(e), known::Function)::Vector{Tuple{Int,DataType}}
    local none = Tuple{Int,DataType}[]
    local type_of(@nospecialize(a)) = (t = known(a); t isa Core.Const ? Core.Typeof(t.val) : Core.Compiler.widenconst(t))
    if Meta.isexpr(e, :invoke)
        local mi = flow_target(e.args[1])
        mi.specTypes isa DataType || return none
        local takes_at = mi.specTypes.parameters
        return Tuple{Int,DataType}[(k, takes_at[k - 1]) for k in 3:min(length(e.args), length(takes_at) + 1)
                                   if isconcretetype(takes_at[k - 1]) && (T = type_of(e.args[k]); T isa Union && takes_at[k - 1] <: T)]
    end
    Meta.isexpr(e, :call) && length(e.args) == 3 || return none
    # an intrinsic is a value and has no type of its own
    local callee = known(e.args[1])
    callee isa Core.Const && callee.val isa Core.IntrinsicFunction || return none
    local f = callee.val
    local primitive(@nospecialize(T)) = T isa DataType && isconcretetype(T) && isprimitivetype(T)
    local x, y = type_of(e.args[2]), type_of(e.args[3])
    if Base.isType(x) && primitive(x.parameters[1])
        y isa Union || return none
        local to = sizeof(x.parameters[1])
        local takes(@nospecialize(T)) = primitive(T) && (f === Core.Intrinsics.trunc_int ? sizeof(T) > to : f === Core.Intrinsics.sext_int || f === Core.Intrinsics.zext_int ? sizeof(T) < to :
                                                         f === Core.Intrinsics.bitcast ? sizeof(T) == to : false)
        local from = filter(takes, Base.uniontypes(y))
        return length(from) == 1 ? [(3, only(from))] : none
    end
    f in (Core.Intrinsics.eq_int, Core.Intrinsics.ne_int, Core.Intrinsics.slt_int, Core.Intrinsics.sle_int, Core.Intrinsics.ult_int, Core.Intrinsics.ule_int,
          Core.Intrinsics.add_int, Core.Intrinsics.sub_int, Core.Intrinsics.mul_int, Core.Intrinsics.and_int, Core.Intrinsics.or_int, Core.Intrinsics.xor_int) || return none
    # (`Any` is what Julia's inliner says of a static parameter it leaves to be read, a tuple's length)
    (x isa Union || x === Any) && primitive(y) && y <: x && return [(2, y)]
    (y isa Union || y === Any) && primitive(x) && x <: y && return [(3, x)]
    return none
end

"""
    assert_open_operands!(ir) -> IRCode

Each such operand by a test of its one type (open_operands).
"""
@quarantine pin"julia/src/runtime_intrinsics.c:1032 jl_intrinsic_cvt" "an intrinsic of a value whose type only run time knows reads it as the one type it takes there, and refuses any other" Core.Compiler.insert_node! function assert_open_operands!(ir::Core.Compiler.IRCode)::Core.Compiler.IRCode
    local asserted = false
    for pc in 1:length(ir.stmts)
        local e = ir.stmts[pc][:stmt]
        local found = open_operands(e, a -> Core.Compiler.argextype(a, ir))
        isempty(found) && continue
        e = copy(e)
        for (k, T) in found
            e.args[k] = Core.Compiler.insert_node!(ir, pc, Core.Compiler.NewInstruction(Expr(:call, GlobalRef(Core, :typeassert), e.args[k], T), T))
        end
        Core.Compiler.setindex!(ir.stmts[pc], e, :stmt)
        asserted = true
    end
    return asserted ? Core.Compiler.compact!(ir) : ir
end

# a type value's kind and a run-time tuple's length are all a test in the module need tell of a type the flow holds
@quarantine pin"pkg/vm/lib/transformations/type_flow/transformer.dart:564 AnnotateKernel._setInferredType" "the types a value is tested for as the program runs, V8's CanBeAsserted" Core.Tuple function assertable(found::FlowSet)::Type
    local many = length(found) > MAX_CASES_PER_CALL ÷ 10
    return flow_united(Any[T <: Tuple && !isconcretetype(T) ? Tuple : many ? flow_erased(T) : T for T in found])
end

"""
    assert_flow!(ir, flow, ci, src, sp, table, interp) -> IRCode

The checks of `Config(assert_types = true)`: each operand of an open call is of a type the flow found to reach it, and each value read
from a field or an array, where inference was given the flow's answer for it, is of that type. The value is read as inference types it without
those answers (`interp`), tested, and only then taken as the narrower type; one that differs ends the program (wt_assert_type). The flow is
checked by the program itself, where answers_hold checks one analysis of it against another.
"""
@quarantine pin"sdk/lib/_internal/wasm/common/type.dart:1730 _verifyOptimizedTypeCheck" "what the compiler found is checked again as the program runs, as verifyTypeChecks does for an optimized type test; the place of each check is that of the AssertType in V8 (src/compiler/add-type-assertions-reducer.cc InsertAssertion)" Core.isa function assert_flow!(ir::Core.Compiler.IRCode, flow::TypeFlow, ci::Core.CodeInstance, src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState}, table::WasmMethodTable, interp::WasmInterpreter)::Core.Compiler.IRCode
    local put!(pc::Int, @nospecialize(st), @nospecialize(T)) = Core.Compiler.insert_node!(ir, pc, Core.Compiler.NewInstruction(st, T))
    local check!(pc::Int, @nospecialize(value), @nospecialize(T::Type), what::String) = begin
        local holds = put!(pc, Expr(:call, GlobalRef(Core, :isa), value, T), Bool)
        put!(pc, Expr(:foreigncall, QuoteNode(:wt_assert_type), Nothing, Core.svec(Bool, Any), 0, QuoteNode(:ccall), holds, "$what is of none of the types found for it, $(flow_text(flow, T))"), Nothing)
    end
    for pc in eachindex(src.code)
        local e = flow_rhs(src.code[pc])
        Meta.isexpr(e, :call) && flow_runs(flow, ci, pc) || continue
        if flow_is_open(table, e, src, sp, pc)
            for k in eachindex(e.args)
                e.args[k] isa Union{Core.SSAValue,Core.Argument} || continue
                local found = FlowSet()
                for c in flow_contexts(flow, Core.Compiler.get_ci_mi(ci))
                    haskey(flow.alive, (ci, c)) && !(pc in flow.alive[(ci, c)]) && continue
                    flow_within_context!(flow, c)
                    flow_of!(found, flow, ci, src, sp, e.args[k], BitSet())
                end
                any(T -> T <: UnknownFlow, found) && continue
                local T = assertable(found)
                flow_type(e.args[k], src, sp) <: T || check!(pc, e.args[k], T, k == 1 ? "a function called" : "argument $(k - 1) of a call of $(flow_text(flow, flow_type(e.args[1], src, sp)))")
            end
            continue
        end
        local f = flow_const(e.args[1], src, sp)
        f !== nothing && (f.value === Core.getfield || f.value === Core.memoryrefget) || continue
        # what a varargs parameter gathers is typed by the call, never by an answer (and its slot's type is its first argument's)
        e.args[2] isa Core.Argument && flow_is_varargs(Core.Compiler.get_ci_mi(ci), e.args[2].n) && continue
        local typed = Core.Compiler.widenconst((src.ssavaluetypes::Vector{Any})[pc])
        local declared = Core.Compiler.widenconst(Core.Compiler.builtin_tfunction(interp, f.value, Any[Core.Compiler.argextype(a, src, sp) for a in e.args[2:end]], nothing))
        (typed === Union{} || declared <: typed) && continue
        local read = put!(pc, copy(e), declared)
        check!(pc, read, typed, f.value === Core.getfield ? "a field read" : "an element read")
        Core.Compiler.setindex!(ir.stmts[pc], Core.PiNode(read, typed), :stmt)
    end
    return ir
end

# a statement's flag past those of Julia's own (IR_FLAG_NULL and on), which marks an open call while the checks beside it are put in
@quarantine pin"julia/Compiler/src/optimize.jl:18 IR_FLAG_NULL" "a statement's flag, of no meaning to Julia's optimizer" Core.UInt32 const OPEN_CALL_FLAG = Core.UInt32(1) << 31

# the methods with the most bodies, for the refusal of a program with too many
@quarantine pin"pkg/vm/lib/transformations/type_flow/config.dart:6 TFAConfiguration" "what grew past a limit is named" Base.sort! function flow_most(flow::TypeFlow)::String
    local most = sort!(collect(Pair{Method,Int}, flow.instances); by = p -> (-last(p), string(first(p))))
    return join(("$n of $(flow_text(flow, m))" for (m, n) in first(most, 3)), ", ")
end

# the statement that ends the program, saying why
@quarantine pin"julia/src/task.c:727 jl_no_exc_handler" "a call of no known method ends the program where it is reached, Julia's --trim=unsafe-warn" Base.C_NULL flow_stop_statement(why::String)::Expr =
    Expr(:foreigncall, QuoteNode(:jl_no_exc_handler), Union{}, Core.svec(Any, Ptr{Cvoid}), 0, QuoteNode(:ccall), "WasmTarget: $why", QuoteNode(C_NULL), QuoteNode(C_NULL))

# After a statement that never answers comes nothing: the rest of its block goes, the edges out of it, and each block no other way reaches,
# as Julia's own interpreter over optimized IR does where it finds one (ir_abstract_constant_propagation), by the same functions. What a
# catch reads of a variable (PhiCNode) loses the values stored there, which that interpreter does not model
@quarantine pin"julia/Compiler/src/ssair/irinterp.jl:66 kill_block!" "a call found never to answer after its body was optimized ends its block" Core.Compiler.kill_block! function end_blocks!(ir::Core.Compiler.IRCode, ends::Vector{Int})::Core.Compiler.IRCode
    isempty(ends) && return ir
    local reach = Core.Compiler.CFGReachability(ir.cfg, Core.Compiler.construct_domtree(ir))
    local put!(pc::Int, stmt) = (Core.Compiler.setindex!(ir.stmts[pc], stmt, :stmt); Core.Compiler.setindex!(ir.stmts[pc], Union{}, :type); Core.Compiler.setindex!(ir.stmts[pc], Core.Compiler.IR_FLAG_NULL, :flag))
    local drop_edge!(from::Int, to::Int) = for pc in ir.cfg.blocks[to].stmts
        local phi = ir.stmts[pc][:stmt]
        phi === nothing && continue
        phi isa Core.PhiNode || break
        local kept = findall(!=(from), phi.edges)
        Core.Compiler.setindex!(ir.stmts[pc], Core.PhiNode(phi.edges[kept], phi.values[kept]), :stmt)
    end
    for pc in ends
        local b = Core.Compiler.block_for_inst(ir, pc)
        Core.Compiler.bb_unreachable(reach, b) && continue
        for to in copy(ir.cfg.blocks[b].succs)
            Core.Compiler.kill_edge!(reach, ir.cfg, b, to, drop_edge!, Core.Compiler.kill_block!(ir))
        end
        local final = last(ir.cfg.blocks[b].stmts)
        foreach(k -> put!(k, nothing), pc+1:final-1)
        pc == final ? Core.Compiler.insert_node!(ir, pc, Core.Compiler.NewInstruction(Core.ReturnNode(), Union{}), true) : put!(final, Core.ReturnNode())
    end
    for pc in 1:length(ir.stmts)
        local caught = ir.stmts[pc][:stmt]
        caught isa Core.PhiCNode || continue
        local live = filter(v -> !(v isa Core.SSAValue) || ir.stmts[v.id][:stmt] isa Core.UpsilonNode, caught.values)
        length(live) == length(caught.values) || Core.Compiler.setindex!(ir.stmts[pc], Core.PhiCNode(live), :stmt)
    end
    return Core.Compiler.compact!(ir)
end

# puts the statement that ends the program at `pc`
@quarantine pin"julia/src/task.c:727 jl_no_exc_handler" "a statement no code can be made for ends the program where it is reached" Core.Compiler.setindex! function put_stop!(ir::Core.Compiler.IRCode, pc::Int, why::String)::Nothing
    Core.Compiler.setindex!(ir.stmts[pc], flow_stop_statement(why), :stmt)
    Core.Compiler.setindex!(ir.stmts[pc], Union{}, :type)
    Core.Compiler.setindex!(ir.stmts[pc], Core.Compiler.IR_FLAG_NULL, :flag)
    return nothing
end

# What the analysis found never to run ends the program where a branch would enter it, so that an analysis gone wrong is heard: dart's tree shaker
# puts a throw of this text in its place. The statement goes before the first of each block that only such a branch leads to (after what
# the block merges), and what follows it is dropped with the rest (end_blocks!)
@quarantine pin"pkg/vm/lib/transformations/type_flow/transformer.dart:1330 _TreeShakerPass1" "the text of the stop put where code was found never to run" Core.String const SKIPPED = Core.String("code the analysis found never to run was reached")
@quarantine pin"pkg/vm/lib/transformations/type_flow/transformer.dart:1330 _TreeShakerPass1" "code found never to run is replaced by a stop, dart's _makeUnreachableCall" Core.Compiler.insert_node! function stop_skipped!(ir::Core.Compiler.IRCode, flow::TypeFlow, ci::Core.CodeInstance)::Nothing
    local runs(b::Int) = flow_runs(flow, ci, first(ir.cfg.blocks[b].stmts))
    for b in eachindex(ir.cfg.blocks)
        !runs(b) && any(from -> from == 0 || runs(from), ir.cfg.blocks[b].preds) || continue
        local pcs = ir.cfg.blocks[b].stmts
        local at = findfirst(pc -> !(ir.stmts[pc][:stmt] isa Union{Core.PhiNode,Core.PhiCNode}), pcs)
        Core.Compiler.insert_node!(ir, at === nothing ? last(pcs) : pcs[at], Core.Compiler.NewInstruction(flow_stop_statement(SKIPPED), Union{}), at === nothing)
    end
    return nothing
end

# why no code makes what a statement makes: an object of a type only run time knows that a tuple gives its fields, a builtin of as many
# values as only run time knows (`Tuple{types...}`), which Julia's runtime makes at the call. Nothing for any other statement, and for the
# tuple of such values, which has code (applies_tuple); and a call of a body that only stands in for an answer
@quarantine pin"julia/src/datatype.c:1664 jl_new_structt" "an object's type is a value, which dart's allocations name" Core._apply_iterate function unmade(@nospecialize(e), src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState})::Union{Nothing,String}
    Meta.isexpr(e, :splatnew) && return "an object of a type made at run time"
    if Meta.isexpr(e, :invoke)
        local called = flow_target(e.args[1])
        return called.def isa Method && stands_in(called.def, called.specTypes) ? "a call of $(called.def.name), whose answer turns on types only run time knows" : nothing
    end
    Meta.isexpr(e, :call) && length(e.args) >= 3 && Core.Compiler.singleton_type(flow_type(e.args[1], src, sp)) === Core._apply_iterate || return nothing
    local f = Core.Compiler.singleton_type(flow_type(e.args[3], src, sp))
    return f isa Core.Builtin && f !== Core.tuple ? "a call of $f with as many values as only run time knows" : nothing
end

# in a program that may stop, each such statement ends it where it is reached. Adds why to `stops`
@quarantine pin"julia/src/datatype.c:1664 jl_new_structt" "an object's type is a value, which dart's allocations name" Core.Compiler.replace_code_newstyle! function stop_unmade!(stops::Vector{String}, codeinfos::Vector{Any})::Nothing
    for (i, ci, src) in flow_bodies(codeinfos)
        local mi = Core.Compiler.get_ci_mi(ci)
        local sp = Core.Compiler.sptypes_from_meth_instance(mi)
        local found = Pair{Int,String}[]
        for pc in eachindex(src.code)
            local why = unmade(src.code[pc], src, sp)
            why === nothing || push!(found, pc => "$why in $(mi.def)")
        end
        isempty(found) && continue
        local body = copy(src)
        local ir = inflate_owned_ir!(body, mi)
        for (pc, why) in found
            why in stops || push!(stops, why)
            put_stop!(ir, pc, why)
        end
        Core.Compiler.replace_code_newstyle!(body, end_blocks!(ir, Int[pc for (pc, _) in found]))
        codeinfos[i + 1] = body
    end
    return nothing
end

# the cases of an open call in every context its body is walked in: the body is one
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the methods a call's run-time types select, whatever the invocation" Base.append! function flow_all_cases(flow::TypeFlow, ci::Core.CodeInstance, src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState}, e::Expr, pc::Int)::Vector{Pair{DataType,Core.MethodInstance}}
    local out, seen = Pair{DataType,Core.MethodInstance}[], Base.IdSet{DataType}()
    for c in flow_contexts(flow, Core.Compiler.get_ci_mi(ci))
        flow.rested && haskey(flow.alive, (ci, c)) && !(pc in flow.alive[(ci, c)]) && continue
        flow_within_context!(flow, c)
        local fresh = Pair{DataType,Core.MethodInstance}[sig => target for (sig, target, _) in flow_cases(flow, ci, src, sp, e, pc) if !(sig in seen)]
        union!(seen, (first(p) for p in fresh))
        append!(out, fresh)
    end
    return out
end

# The types a parameterized type may be, each a constant for the types that make it, where inference knows a parameter only as some type and
# the flow which: Julia finds or makes the type as the program runs, and a module holds those it may be. Nothing for any other statement, where
# one is unknown, and where a combination raises
@quarantine pin"julia/src/builtins.c:1547 jl_f_apply_type" "the types made of the type values that reach a call, which dart's analysis, whose types are no values, has none of" Core.apply_type function applied_cases(flow::TypeFlow, ci::Core.CodeInstance, src::Core.CodeInfo, sp::Vector{Core.Compiler.VarState}, @nospecialize(e), pc::Int)::Union{Nothing,Vector{Core.Compiler.InliningCase}}
    flow.rested && Meta.isexpr(e, :call) && flow_const(e.args[1], src, sp) === Some{Any}(Core.apply_type) || return nothing
    all(a -> flow_const(a, src, sp) !== nothing || all(one_type, Base.uniontypes(flow_type(a, src, sp))), e.args[2:end]) && return nothing
    local out, seen = Core.Compiler.InliningCase[], Base.IdSet{DataType}()
    for c in flow_contexts(flow, Core.Compiler.get_ci_mi(ci))
        haskey(flow.alive, (ci, c)) && !(pc in flow.alive[(ci, c)]) && continue
        flow_within_context!(flow, c)
        local parts = Vector{Any}[]
        for a in e.args[2:end]
            local known = flow_const(a, src, sp)
            local s = FlowSet()
            known === nothing ? flow_of!(s, flow, ci, src, sp, a, BitSet()) : push!(s, Core.Typeof(known.value))
            all(T -> Base.isType(T) && !Core.Compiler.has_free_typevars(T.parameters[1]) || known !== nothing, s) || return nothing
            push!(parts, known === nothing ? Any[T => T.parameters[1] for T in s] : Any[only(s) => known.value])
        end
        flow_count(parts) > MAX_CASES_PER_CALL && return nothing
        for given in Iterators.product(parts...)
            local sig = Tuple{typeof(Core.apply_type),(first(p) for p in given)...}
            sig in seen && continue
            push!(seen, sig)
            local made = try
                Core.apply_type((last(p) for p in given)...)
            catch
                return nothing
            end
            push!(out, Core.Compiler.InliningCase(sig, Core.Compiler.ConstantCase(Core.Compiler.quoted(made), (VERSION >= v"1.14-" ? () : (ci,))...)))
        end
    end
    return isempty(out) ? nothing : out
end

"""
    rewrite_open_calls!(flow, codeinfos, assert_types) -> Vector{String}

Each open call becomes Julia's union split over the methods it reaches, and Core.throw_methoderror past them, by
Julia's own batch_inline! over a copy of the body. Answers why each call that ends the program was not resolved (`flow.stopping`).
"""
@quarantine pin"julia/Compiler/src/ssair/inlining.jl:526 ir_inline_unionsplit!" "an open call split over its run-time types by Julia's inliner itself, its cases the flow analysis's" Core.Compiler.batch_inline! function rewrite_open_calls!(flow::TypeFlow, codeinfos::Vector{Any}, assert_types::Bool)::Vector{String}
    local stops = String[]
    local table = WasmMethodTable(flow.world, flow.trim_patches)
    # a body no call reaches is none of the program's, as dart's tree shaker leaves it out
    flow.rested && deleteat!(codeinfos, sort!(Int[k for (i, ci, _) in flow_bodies(codeinfos) if flow_unreached(flow, Core.Compiler.get_ci_mi(ci)) for k in (i, i + 1)]))
    local caches = IdDict{Core.MethodInstance,Core.CodeInstance}()
    for (_, ci, _) in flow_bodies(codeinfos)
        caches[Core.Compiler.get_ci_mi(ci)] = ci
    end
    # the types a call has here are those the passes found, which gave each method a body: one with none is the analysis answering two ways
    local body_of(target::Core.MethodInstance, caller::Core.MethodInstance)::Core.CodeInstance =
        haskey(caches, target) ? caches[target] :
        called_by_types(target) ? reject!(Unquarantined("src/julia/type_flow.jl rewrite_open_calls!: a call of $(target.def.name) in $(flow_text(flow, caller.def)), whose answer turns on types only run time knows"), flow_text(flow, caller)) :
        reject!(Internal("src/julia/type_flow.jl rewrite_open_calls!: $(flow_text(flow, target)), which no pass reached"), flow_text(flow, caller))
    local interp = WasmInterpreter(flow.world; inf_params = Core.Compiler.InferenceParams(; force_enable_inference = true), leaves = Core.Method[p.method for p in LOWERED_PRIMITIVES], trim_patches = flow.trim_patches)
    for (i, ci, src) in flow_bodies(codeinfos)
        local mi = Core.Compiler.get_ci_mi(ci)
        local sp = Core.Compiler.sptypes_from_meth_instance(mi)
        local todo = Pair{Int,Any}[]
        for pc in eachindex(src.code)
            local e = flow_rhs(src.code[pc])
            flow_runs(flow, ci, pc) || continue
            local applied = applied_cases(flow, ci, src, sp, e, pc)
            applied === nothing || push!(todo, pc => Core.Compiler.UnionSplit(true, false, flow_signature(e, src, sp), applied))
            flow_is_open(table, e, src, sp, pc) || continue
            local atype = flow_signature(e, src, sp)
            local cases = Core.Compiler.InliningCase[Core.Compiler.InliningCase(sig, Core.Compiler.InvokeCase(stop_reason(target) === nothing ? body_of(target, mi) : target, Core.Compiler.Effects(), Core.Compiler.NoCallInfo()))
                                                     for (sig, target) in flow_all_cases(flow, ci, src, sp, e, pc)]
            # inference typed the call and the flow resolved it: where what a method answers can never be of the type the code after reads, one
            # of the two entered another function than the other, and the program would end where Julia's goes on
            local typed = src.ssavaluetypes isa Vector{Any} ? Core.Compiler.widenconst(src.ssavaluetypes[pc]) : Any
            for c in cases
                local entered = c.item.invoke
                (typed === Any || typed === Union{} || !(entered isa Core.CodeInstance) || entered.rettype === Union{}) && continue
                entered.rettype <: typed || typeintersect(entered.rettype, typed) !== Union{} ||
                    reject!(Internal("src/julia/type_flow.jl rewrite_open_calls!: a call typed $typed enters $(flow_text(flow, Core.Compiler.get_ci_mi(entered))), which answers $(entered.rettype)"), flow_text(flow, mi))
            end
            push!(todo, pc => Core.Compiler.UnionSplit(true, false, atype, cases))
        end
        # an object whose type is made of a value the analysis knows the constants of
        local picks = Pair{Int,Any}[]
        flow.rested && for pc in eachindex(src.code)
            local e = flow_rhs(src.code[pc])
            Meta.isexpr(e, :new) && length(e.args) == 1 && flow_runs(flow, ci, pc) || continue
            local found = nothing
            for c in flow_contexts(flow, mi)
                flow_within_context!(flow, c)
                local picked = flow_picked(flow, ci, src, sp, e)
                picked === nothing && (found = nothing; break)
                found = found === nothing ? picked : (first(picked), picked[2], union(last(found), last(picked)))
            end
            found === nothing || push!(picks, pc => found)
        end
        # an object of a type the analysis does not know is not made
        local unknown = flow.stopping ? Int[pc for pc in eachindex(src.code) if Meta.isexpr(flow_rhs(src.code[pc]), :new) && flow_runs(flow, ci, pc) && any(c -> (flow_within_context!(flow, c); flow_new_types(flow, ci, src, sp, flow_rhs(src.code[pc]), BitSet()) === nothing), flow_contexts(flow, mi))] : Int[]
        local skipped = flow.rested ? !all(pc -> flow_runs(flow, ci, pc), eachindex(src.code)) : false
        !assert_types && !skipped && isempty(todo) && isempty(unknown) && isempty(picks) && all(e -> isempty(open_operands(flow_rhs(e), a -> Core.Compiler.argextype(a isa GlobalRef ? nir_stream_ref(a) : a, src, sp))), src.code) && continue
        local body = copy(src)
        local ir = inflate_owned_ir!(body, mi)
        for pc in unknown
            local stop = flow_stop(flow, "an object of a type made at run time in $(flow_text(flow, mi.def))")
            Core.Compiler.setindex!(ir.stmts[pc], Expr(:invoke, stop, stopped_call, (Base.unwrap_unionall(stop.specTypes)::DataType).parameters[2].instance), :stmt)
            Core.Compiler.setindex!(ir.stmts[pc], Union{}, :type)
            Core.Compiler.setindex!(ir.stmts[pc], Core.Compiler.IR_FLAG_NULL, :flag)
        end
        foreach(((pc, picked),) -> put_picked!(ir, pc, flow_type(Core.SSAValue(pc), src, sp), picked), picks)
        # (a body Julia folded to a constant has no statement types)
        if (assert_types || skipped || !isempty(picks)) && src.ssavaluetypes isa Vector{Any}
            # the checks move the statements after them, and the inliner reads a body whole: each open call is marked, and found again
            foreach(((pc, _),) -> Core.Compiler.add_flag!(ir.stmts[pc], OPEN_CALL_FLAG), todo)
            assert_types && (ir = assert_flow!(ir, flow, ci, src, sp, table, interp))
            skipped && stop_skipped!(ir, flow, ci)
            ir = Core.Compiler.compact!(ir)
            local marked = Int[pc for pc in 1:length(ir.stmts) if Core.Compiler.has_flag(ir.stmts[pc], OPEN_CALL_FLAG)]
            length(marked) == length(todo) || reject!(Internal("src/julia/type_flow.jl rewrite_open_calls!: $(length(todo)) open calls, $(length(marked)) of them beside their checks"), string(mi))
            foreach(pc -> Core.Compiler.sub_flag!(ir.stmts[pc], OPEN_CALL_FLAG), marked)
            todo = Pair{Int,Any}[pc => last(call) for (pc, call) in zip(marked, todo)]
        end
        isempty(todo) || (ir = Core.Compiler.batch_inline!(ir, todo, false, interp))
        ir = assert_open_operands!(ir)
        local ends = Int[]
        for pc in 1:length(ir.stmts)
            local e = ir.stmts[pc][:stmt]
            Meta.isexpr(e, :foreigncall) && length(e.args) >= 6 && e.args[6] == flow_stop_statement(SKIPPED).args[6] && push!(ends, pc)
            Meta.isexpr(e, :invoke) || continue
            local why = stop_reason(flow_target(e.args[1]))
            if why !== nothing
                why in stops || push!(stops, why)
                put_stop!(ir, pc, why)
            elseif !(e.args[1] isa Core.CodeInstance && e.args[1].rettype === Union{})
                continue
            end
            local after = pc < length(ir.stmts) ? ir.stmts[pc+1][:stmt] : nothing
            after isa Core.ReturnNode && !isdefined(after, :val) || push!(ends, pc)
        end
        Core.Compiler.replace_code_newstyle!(body, end_blocks!(ir, ends))
        # an inserted invoke carries the open call's type; its own is its method's. One made through sized_call takes that first
        for pc in eachindex(body.code)
            local e = body.code[pc]
            if Meta.isexpr(e, :invoke) && !isempty(flow_before(flow_target(e.args[1]))) && flow_const(e.args[2], body, sp) != Some{Any}(first(flow_before(flow_target(e.args[1]))))
                body.code[pc] = e = Expr(:invoke, e.args[1], flow_before(flow_target(e.args[1]))..., e.args[2:end]...)
            end
            Meta.isexpr(e, :invoke) && e.args[1] isa Core.CodeInstance && !flow_known((body.ssavaluetypes::Vector{Any})[pc]) &&
                (body.ssavaluetypes[pc] = Core.Compiler.widenconst(e.args[1].rettype))
        end
        codeinfos[i + 1] = body
    end
    return stops
end
