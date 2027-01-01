# The image: Julia's own types, functions and methods, read from the session that builds the page's module.

const OVERRIDES = Dict{Tuple{Module,Symbol},Any}()
const NATIVE_OUT = IOBuffer()
page_display!() = (empty!(Base.Multimedia.displays); push!(Base.Multimedia.displays, TextDisplay(NATIVE_OUT)))
"What this session reads a record's rest by."
struct Session <: Lazy; f::Function; end
fill_name!(l::Session, n::PName) = l.f(n)
fill_binding!(l::Session, b::PBinding) = l.f(b)
fill_code(l::Session, m::PMethod) = l.f(m)
const LIFTED = IdDict{Any,Any}()
const NAMES_NT = Ref{Any}(nothing)
const LIFTED_NAMES = IdDict{Any,PName}()
const NATIVE_NAMES = IdDict{PName,Core.TypeName}()

"The page's type for one of Julia's."
function lift(@nospecialize(t))
    t isa Type || t isa TypeVar || t isa Core.TypeofVararg || return lift_value(t)
    return lift_type(t, nothing)
end
struct LEnv; from::TypeVar; to::PVar; up::Union{Nothing,LEnv}; end
function lift_type(@nospecialize(t), env::Union{Nothing,LEnv})
    if t isa TypeVar
        local e = env
        while e !== nothing; e.from === t && return e.to; e = e.up; end
        return get!(() -> PVar(t.name, lift_type(t.lb, env), lift_type(t.ub, env)), LIFTED, t)::PVar
    elseif t isa Core.TypeofVararg
        return PVararg(isdefined(t, :T) ? lift_type(t.T, env) : NAMES.any, isdefined(t, :N) ? lift_type(t.N, env) : NOLENGTH)
    end
    local free = t isa Type && Base.has_free_typevars(t)
    free || (local had = get(LIFTED, t, nothing); had === nothing || return had)
    local out = if t === Union{}; BOTTOM
    elseif t isa Union; PUnion(lift_type(t.a, env), lift_type(t.b, env))
    elseif t isa UnionAll
        local v = PVar(t.var.name, lift_type(t.var.lb, env), lift_type(t.var.ub, env))
        PAll(v, lift_type(t.body, LEnv(t.var, v, env)))
    elseif isdefined(Core, :TypeEq) && t isa Core.TypeEq; PTypeOf(lift_type(t.T, env))
    elseif isdefined(Core, :TypeEgal) && t isa Core.TypeEgal; PTypeOf(lift_type(t.T, env), true)
    elseif t isa DataType
        local n = lift_name(t.name)
        local ps = t.parameters
        n === NAMES.Tuple && return make_type(n, Any[lift_type(p, env) for p in ps])
        local d = make_type(n, Any[lift_type(p, env) for p in ps])
        d.free || (d.native = t)
        if !d.free && isdefined(t, :instance) && t.instance isa Core.Builtin && !(t.instance isa Core.IntrinsicFunction)
            local bn = nameof(t.instance)
            d.instance = PBuiltin(d, something(findfirst(==(bn), BUILTINS), 0), bn)
        end
        d
    else
        return lift_value(t)
    end
    free || (LIFTED[t] = out)
    return out
end
function lift_name(tn::Core.TypeName)::PName
    get(LIFTED_NAMES, tn, nothing) === nothing || return LIFTED_NAMES[tn]
    local n = PName(tn.name, lift_module(tn.module))
    LIFTED_NAMES[tn] = n; NATIVE_NAMES[n] = tn
    local w = tn.wrapper
    n.wrapper = nothing
    n.abstract = isabstracttype(w); n.mutable = ismutabletype(w)
    n.singleton = tn.singletonname
    n.fill = Session() do n
        local T = w; local env = nothing; local vars = PVar[]
        while T isa UnionAll
            local v = PVar(T.var.name, lift_type(T.var.lb, env), lift_type(T.var.ub, env))
            env = LEnv(T.var, v, env); push!(vars, v); T = T.body
        end
        n.vars = vars
        n.super = lift_type(T.super, env)
        n.names = Symbol[s for s in tn.names if s isa Symbol]
        if tn !== Tuple.name && n !== NAMES_NT[]
            n.types = isdefined(T, :types) && !n.abstract ? Any[lift_type(x, env) for x in T.types] : Any[]
        end
        n.ninit = length(n.types) - tn.n_uninitialized
        n.marks = Int(tn.max_methods) | Int(tn.constprop_heuristic) << 8 | Int(tn.concrete_only) << 16
        if n.mutable && T isa DataType
            for i in eachindex(n.types); isconst(T, i) && push!(n.consts, i); Base.isfieldatomic(T, i) && push!(n.atomics, i); end
        end
        n.primitive = T isa DataType && isprimitivetype(T) ? 8 * sizeof(T) : 0
        nothing
    end
    n.wrapper = lift_type(w, nothing)
    return n
end
lift_value(@nospecialize(x)) = lift_object(x)

function init_types!()
    # Any and Tuple come first: every type is made of them
    local a = PName(:Any, lift_module(Core)); a.abstract = true
    LIFTED_NAMES[Any.name] = a; NATIVE_NAMES[a] = Any.name
    NAMES.any = PData(a, Any[], false, nothing, nothing, Int8(0), nothing, Any, mix(a.id, UInt(1)))
    push!(get!(() -> Any[], a.made, UInt(1)), NAMES.any)
    a.wrapper = NAMES.any; a.super = NAMES.any
    LIFTED[Any] = NAMES.any
    local t = PName(:Tuple, lift_module(Core)); LIFTED_NAMES[Tuple.name] = t; NATIVE_NAMES[t] = Tuple.name; NAMES.Tuple = t; t.super = NAMES.any
    t.wrapper = make_type(t, Any[PVararg(NAMES.any, NOLENGTH)])
    LIFTED[Tuple] = t.wrapper
    NAMES.NamedTuple = NAMES_NT[] = lift_name(NamedTuple.body.body.name)
    KINDS.DataType = lift(DataType); KINDS.Union = lift(Union); KINDS.UnionAll = lift(UnionAll); KINDS.TypeofBottom = lift(typeof(Union{}))
    KINDS.TypeEq = isdefined(Core, :TypeEq) ? lift(Core.TypeEq) : KINDS.DataType
    KINDS.TypeEgal = isdefined(Core, :TypeEgal) ? lift(Core.TypeEgal) : KINDS.DataType
    KINDS.TypeVar = lift(TypeVar); KINDS.Vararg = lift(Core.TypeofVararg)
    TYPE[] = lift(Type)
    init_values!()
    return nothing
end

# ---- an object of the building session, as the page holds it --------------------------------------------------------------------------------

const OBJECTS = IdDict{Any,Any}()
function lift_object(@nospecialize(x))
    (x isa Prim || x isa String || x isa Symbol || x === nothing) && return x
    (ptype(x) || x isa PObj || x isa PTuple || x isa PSvec) && return x
    x isa Type && return lift(x)
    x isa TypeVar && return lift(x)
    x isa Core.TypeofVararg && return lift(x)
    x isa Core.TypeName && return lift_name(x)
    x isa Core.IntrinsicFunction && return PIntrinsic(Int(reinterpret(Int32, x)), nameof(x))
    x isa Core.Builtin && return (lift(typeof(x))::PData).instance
    x isa Module && return lift_module(x)
    x isa Core.Binding && return binding(lift_module(x.globalref.mod), x.globalref.name)
    x isa GlobalRef && return PObj(T_.GlobalRef, Any[lift_module(x.mod), x.name, UNDEF])
    if LIFTING_CODE[] && x isa Core.BindingPartition       # how optimized code names a global
        while x isa Core.BindingPartition; x = x.next; end
        return lift_object((x::Core.Binding).globalref)
    end
    LIFTING_CODE[] && x isa Union{Core.MethodInstance,Core.CodeInstance} && return lift_spec(x isa Core.CodeInstance ? Base.get_ci_mi(x) : x)
    (x isa Core.MethodInstance || x isa Core.CodeInstance || x isa Core.MethodTable || x isa Core.MethodCache || x isa Core.TypeMapEntry || x isa Core.TypeMapLevel || x isa Task) && return UNDEF
    x isa Core.SimpleVector && return PSvec(Any[isassigned(x, i) ? lift_object(x[i]) : UNDEF for i in 1:length(x)])
    x isa Tuple && return PTuple(Any[lift_object(y) for y in x], lift(typeof(x)))
    x isa Method && return lift_method(x)
    local t = lift(typeof(x))::PData
    local T = typeof(x)
    if isprimitivetype(T)
        x isa Ptr && return PPtr(t, nothing, UInt(x) < 4096 ? Int(UInt(x)) : 0)      # (an address of the building session is none here; a mark is)
        return PBits(t, UInt128(sizeof(T) == 1 ? reinterpret(UInt8, x) : sizeof(T) == 2 ? reinterpret(UInt16, x) : sizeof(T) == 4 ? reinterpret(UInt32, x) : sizeof(T) == 8 ? reinterpret(UInt64, x) : sizeof(T) == 16 ? reinterpret(UInt128, x) : error("a constant wider than 128 bits: ", T)))
    end
    if !ismutabletype(T) && fieldcount(T) == 0 && Base.issingletontype(T)
        return instance_of(t)
    end
    local keep = ismutabletype(T)
    if keep
        local had = get(OBJECTS, x, nothing)
        had === nothing || return had
    end
    if x isa GenericMemory
        local m = new_mem(t, length(x))
        OBJECTS[x] = m
        for i in 1:length(x); isassigned(x, i) && mem_set!(m, i - 1, lift_object(x[i])); end
        return m
    elseif x isa GenericMemoryRef
        return PRef(t, lift_object(x.mem), Core.memoryrefoffset(x) - 1)
    end
    local f = Vector{Any}(undef, fieldcount(T)); fill!(f, UNDEF)
    local o = PObj(t, f)
    keep && (OBJECTS[x] = o)
    for i in eachindex(f); isdefined(x, i) && (f[i] = lift_field(getfield(x, i), fieldtype(T, i))); end
    if x isa IdDict && x.count > 0
        local t = new_mem(lift(Memory{Any})::PData, length(x.ht))
        for (k, v) in x; t = table_put(t, lift_object(k), lift_object(v), nothing); end
        f[1] = t
    end
    # a table by the hash of its keys: another here, where the key's hash is its identity's
    if x isa Dict && !(keytype(x) <: Union{Prim,String,Symbol}) && x.count > 0
        for i in 1:length(x.slots)                            # (`rehash!` keeps each short hash)
            Base.isslotfilled(x, i) || continue
            mem_set!(f[1], i - 1, (call(Any[lift_object(Base.hashindex), mem_get(f[2], i - 1), length(x.slots)])::PTuple).v[2])
        end
        call(Any[lift_object(Base.rehash!), o, length(x.slots)])
    end
    nameof(T) === :SertagTable && nameof(parentmodule(T)) === :Serialization && place_tags!(f[1]::PMem, f[2]::PMem)
    return o
end

"The standard library Serialization finds a type's tag in a table of its own by object ids, which are others in a page."
function place_tags!(keys::PMem, vals::PMem)::Nothing
    local had = [(mem_get(keys, i), mem_get(vals, i)) for i in 0:keys.n-1]
    local free = first(k for (k, _) in had if k isa PObj && k.type.name.name === :SertagEmpty)
    for i in 0:keys.n-1; mem_set!(keys, i, free); end
    for (k, v) in had
        k === free && continue
        local at = Int(mod1(value_hash(k), keys.n))
        while mem_get(keys, at - 1) !== free; at = mod1(at + 1, keys.n); end
        mem_set!(keys, at - 1, k); mem_set!(vals, at - 1, v)
    end
    return nothing
end
"A field's value; a task of the building session is none of a page's, as in a queue of those waiting."
lift_field(@nospecialize(v), @nospecialize(F)) = v isa Task && Nothing <: F ? nothing : lift_object(v)
const MODULES = IdDict{Module,PModule}()
function lift_module(m::Module)::PModule
    local had = get(MODULES, m, nothing)
    had === nothing || return had
    local p = PModule(nameof(m), nothing, Dict{Symbol,Any}(), Any[], nothing, fresh_id(), 0, ccall(:jl_get_module_edition, UInt32, (Any,), m), something(Base.PkgId(m).uuid, Base.UUID(0)).value, something(Base.moduleloc(m).file, :none))
    MODULES[m] = p
    p.parent = parentmodule(m) === m ? p : lift_module(parentmodule(m))
    p.fill = Session(b -> lift_binding!(b, m))
    return p
end
function lift_binding!(b::PBinding, m::Module)::Nothing
    local n = b.name
    m === Main && n !== :Base && n !== :Core && n !== :Main && return nothing      # (the runtime's own names, not a page's)
    b.exported = Base.isexported(m, n); b.public = Base.ispublic(m, n)
    if m === Core && n === :methodtable                     # the table of all methods: only its name is an object here
        b.kind = CONST; b.value = PObj(lift(Core.MethodTable), Any[nothing, UNDEF, n, lift_module(Core), UNDEF, UNDEF])
        return nothing
    end
    if haskey(OVERRIDES, (m, n))
        b.kind = GLOBAL; b.value = OVERRIDES[(m, n)]
        return nothing
    end
    isdefinedglobal(m, n) || (isbindingresolved_(m, n) && (b.kind = GLOBAL); return nothing)
    # (the same constant from several modules has no one owner)
    local owner = try; Base.binding_module(m, n); catch; m; end
    if owner !== m
        b.how = Int(Base.binding_kind(m, n))
        b.kind = IMPORT; b.target = binding(lift_module(owner), n)
        return nothing
    end
    b.kind = isconst(m, n) ? CONST : GLOBAL
    Base.Compiler.world1_const(GlobalRef(m, n)) && (b.how = FROM_THE_START)
    b.kind == GLOBAL && (b.type = lift(Core.get_binding_type(m, n)))
    b.value = lift_object(getglobal(m, n))
    return nothing
end
isbindingresolved_(m::Module, n::Symbol)::Bool = (local b = ccall(:jl_get_module_binding, Any, (Any, Any, Cint), m, n, 0); b !== nothing && isdefined(b, :partitions) && Base.binding_kind(m, n) in (Base.PARTITION_KIND_GLOBAL, Base.PARTITION_KIND_DECLARED))

const LIFTED_METHODS = IdDict{Method,PMethod}()
function lift_method(m::Method)::PMethod
    get!(LIFTED_METHODS, m) do
        PMethod(m.name, lift_module(m.module), lift(m.sig), Int(m.nargs), m.isva, length(sig_vars(m.sig)), m.file, Int(m.line),
            Session(_ -> lift_code(m)), isdefined(m, :generator) ? lift_generator(m) : nothing, Dict{UInt,Any}(), lift_facts(m))
    end
end
const FACTS = Dict{Any,PSvec}()
function lift_facts(m::Method)::PSvec
    isdefined(m, :source) || return NO_FACTS
    local ci = Base.uncompressed_ast(m)
    local marked = Any[]; for (i, x) in enumerate(ci.ssaflags); x == 0 || append!(marked, Any[i, Int(x)]); end
    local r = isdefined(m, :recursion_relation) ? m.recursion_relation : nothing
    local v = Any[Int(m.nospecialize), m.nospecializeinfer, Int(m.constprop), Int(m.purity), Int(m.max_varargs), Int(m.called), Int(m.nkw), Int(ci.inlining), ci.propagate_inbounds, ci.has_fcall,
        String(copy(ci.slotflags)), Tuple(marked), r]
    return get!(() -> PSvec(Any[v[1:11]; PSvec(marked); r === nothing ? nothing : lift_object(r)]), FACTS, v)
end
const LIFTING_CODE = Ref(false)                              # while optimized code is read, which names the code it calls
const LIFTED_SPECS = IdDict{Any,PSpec}()
lift_spec(mi::Core.MethodInstance)::PSpec = get!(() -> PSpec(lift_method(mi.def), lift(mi.specTypes), Any[lift_parameter(p) for p in mi.sparam_vals], nothing, Any[], true), LIFTED_SPECS, mi)
"A static parameter's value; 1.14 gives a pair where it is any type equal to one."
lift_parameter(@nospecialize(p)) = p isa Core.SimpleVector ? (local v = p[1]; v isa TypeVar && v.lb === v.ub ? lift(v.lb) : lift(v)) : lift(p)
sig_vars(@nospecialize(s)) = (local v = TypeVar[]; while s isa UnionAll; push!(v, s.var); s = s.body; end; v)
lift_code(m::Method)::PCode = !isdefined(m, :source) ? PCode(Op[op(O_REFUSED, "a method of this session without its code")], Int(m.nargs), fill(:x, m.nargs)) : (local ci = Base.uncompressed_ast(m); compile_code(Any[lift_object(s) for s in ci.code], copy(ci.slotnames)))
lift_generator(m::Method) = lift_object(m.generator)

function init_values!()
    T_.prims = PData[lift(T) for T in PRIMS]
    T_.String = lift(String); T_.Symbol = lift(Symbol); T_.Nothing = lift(Nothing); T_.Module = lift(Module); T_.svec = lift(Core.SimpleVector)
    T_.Ptr = lift_name(Ptr.body.name); T_.Memory = lift_name(Memory{Int}.name); T_.MemoryRef = lift_name(MemoryRef{Int}.name); T_.Array = lift_name(Vector{Int}.name)
    T_.TypeName = lift(Core.TypeName); T_.Intrinsic = lift(Core.IntrinsicFunction); T_.Expr = lift(Expr); T_.Function = lift(Function); T_.Builtin = lift(Core.Builtin); T_.Method = lift(Method); T_.Task = lift(Task)
    T_.Binding = lift(Core.Binding); T_.PtrNothing = lift(Ptr{Cvoid}); T_.ArrayAny = lift(Vector{Any}); T_.ArrayPtr = lift(Vector{Ptr{Cvoid}}); T_.MemoryAny = lift(Memory{Any}); T_.MemoryUInt8 = lift(Memory{UInt8})
    T_.SSAValue = lift(Core.SSAValue); T_.SlotNumber = lift(Core.SlotNumber); T_.Argument = lift(Core.Argument); T_.GotoNode = lift(Core.GotoNode); T_.GotoIfNot = lift(Core.GotoIfNot)
    T_.ReturnNode = lift(Core.ReturnNode); T_.EnterNode = lift(Core.EnterNode); T_.NewvarNode = lift(Core.NewvarNode); T_.QuoteNode = lift(QuoteNode); T_.GlobalRef = lift(GlobalRef)
    T_.CodeInfo = lift(Core.CodeInfo); T_.LineNumberNode = lift(LineNumberNode); T_.PhiNode = lift(Core.PhiNode); T_.PhiCNode = lift(Core.PhiCNode); T_.UpsilonNode = lift(Core.UpsilonNode); T_.PiNode = lift(Core.PiNode)
    T_.CPU = lift_object(Core.CPU); T_.BindingPartition = lift(Core.BindingPartition); T_.MethodMatch = lift(Core.MethodMatch)
    for E in (ErrorException, TypeError, BoundsError, FieldError, UndefRefError, UndefVarError, MethodError, DivideError, ArgumentError, StackOverflowError, InitError, Pair)
        KNOWN[nameof(E)] = E === Pair ? lift(Pair{Int,Int}) : lift(E)
    end
    OPTIONS[] = lift_object(Base.JLOptions())
    for n in (:use_compiled_modules, :use_pkgimages); OPTIONS[].f[Base.fieldindex(Base.JLOptions, n)] = Int8(0); end
    page_display!()
    PAGE_OUT[] = lift_object(NATIVE_OUT)
    for n in (:stdout, :stderr); OVERRIDES[(Base, n)] = OVERRIDES[(Core, n)] = PAGE_OUT[]; end
    ROOT.Core = lift_module(Core); ROOT.Base = lift_module(Base); ROOT.Main = lift_module(Main); ROOT.JuliaLowering = lift_module(Base.JuliaLowering)
    return nothing
end
function load_methods!()
    local ms = Method[]; Base.visit(m -> push!(ms, m), Core.methodtable)
    # (a list is asked from its end, the last one defined first: so what errors and `methods` list comes in the order of Julia's own table)
    for m in Iterators.reverse(ms); Base.moduleroot(m.module) === Main || m.dispatch_status == 0 || add_method!(lift_method(m)); end      # (0: another took its place)
    return length(ms)
end

"Julia's type for one of the page's, or a throw where the building session has none."
function native_of(@nospecialize(t), env = nothing)
    if t isa PData
        t.free || t.native === nothing || return t.native
        local ps = Any[native_of(p, env) for p in t.params]
        t.name === NAMES.Tuple && return Tuple{ps...}
        return isempty(ps) ? NATIVE_NAMES[t.name].wrapper : NATIVE_NAMES[t.name].wrapper{ps...}
    end
    t === BOTTOM && return Union{}
    t isa PUnion && return Union{native_of(t.a, env), native_of(t.b, env)}
    t isa PTypeOf && return t.egal ? Core.TypeEgal{native_of(t.T, env)} : Type{native_of(t.T, env)}
    if t isa PAll
        local v = TypeVar(t.var.name, native_of(t.var.lb, env), native_of(t.var.ub, env))
        return UnionAll(v, native_of(t.body, (t.var, v, env)))
    elseif t isa PVar
        while env !== nothing; env[1] === t && return env[2]; env = env[3]; end
        error("a free variable")
    elseif t isa PVararg
        t.N === NOLENGTH && return Vararg{native_of(t.T, env)}
        return Vararg{native_of(t.T, env), native_of(t.N, env)}
    end
    t isa PTuple && return Tuple(Any[native_of(x, env) for x in t.v])
    t isa Union{Prim,Symbol} && return t
    t isa PBits && t.type === lift(typeof(Core.CPU)) && return Core.CPU
    error("no native value")
end
"What `Base._return_type` says. The building session's inference answers until the page runs Julia's own."
function native_return_type(@nospecialize(sig))
    local tt = try; native_of(sig); catch; return NAMES.any; end        # a type of the page's own: inference may always answer `Any`
    local out = Base.Compiler.return_type(tt, Base.get_world_counter())
    INFERRED[tt] = out
    return lift(out)
end
const INFERRED = Dict{Any,Any}()                             # what was asked, in the session's own types
struct Inferred <: ReturnTypes end
return_type(::Inferred, @nospecialize(sig), ::Vector{Any}) = native_return_type(sig)
RETURN_TYPES[] = Inferred()
const NATIVE_METHODS = IdDict{PMethod,Method}()
const EXPANDED = Any[]                                       # the expansions the image has to hold
function native_expansion(m::PMethod, ts::Vector{Any}, sparams::Vector{Any})
    isempty(NATIVE_METHODS) && for (n, p) in LIFTED_METHODS; NATIVE_METHODS[p] = n; end
    haskey(NATIVE_METHODS, m) || return nothing
    local n = NATIVE_METHODS[m]
    local tt = Tuple{Any[native_of(t) for t in ts]...}
    return native_expansion(n, tt)
end
function native_expansion(n::Method, @nospecialize(tt))
    local (_, sp) = ccall(:jl_type_intersection_with_env, Any, (Any, Any), tt, n.sig)::Core.SimpleVector
    local mi = ccall(:jl_specializations_get_linfo, Ref{Core.MethodInstance}, (Any, Any, Any), n, tt, sp)
    local ci = Base.Compiler.retrieve_code_info(mi, Base.get_world_counter())
    ci isa Core.CodeInfo || return nothing
    push!(EXPANDED, (n, tt))
    return compile_code(Any[lift_object(s) for s in ci.code], copy(ci.slotnames))
end
struct ByNative <: Expander end
ready_expansion(::ByNative, m::PMethod, ts::Vector{Any}, sparams::Vector{Any}) = native_expansion(m, ts, sparams)
EXPAND[] = ByNative()
