# Writes the optimized bodies of the image as functions over the page's objects (src/ahead.jl), one text for all, which build/compile.jl
# compiles with the runtime, of these the ones build/select.jl picks. Each statement is what the interpreter does for it, with the types Julia's inference gave its value: a number is
# a number of the function's own, a field of a known type is read at its place, and a settled call is a call.
@isdefined(AHEAD_WORK) || (global const AHEAD_WORK = Tuple{PSpec,Core.CodeInfo,Core.MethodInstance}[])     # (this file may be read again)
const AHEAD_OF = IdDict{PSpec,Int}()
@isdefined(AHEAD_BUILD) || (global const AHEAD_BUILD = Ref(UInt(0)))
const AHEAD_WHY = Dict{String,Int}()

const NUMBERS_OF = Union{Bool,Int8,UInt8,Int16,UInt16,Int32,UInt32,Int64,UInt64,Int128,UInt128,Float32,Float64,Char}
"The type that holds, in this runtime, a value which Julia's inference gave the type `T`."
function host(@nospecialize(T))
    T === Union{} && return Union{}
    T === Any && return Any
    if T isa Union
        local parts = Any[host(U) for U in Base.uniontypes(T)]
        return length(parts) > 3 || Any in parts ? Any : Union{parts...}
    end
    T isa DataType && isconcretetype(T) || (T isa DataType && T <: Tuple && return PTuple; T isa Type && T !== Any && T <: Array && return PObj; return Any)
    T in PRIMS && return T
    T === String && return String
    T === Symbol && return Symbol
    T === Nothing && return Nothing
    T === Module && return PModule
    T === Core.SimpleVector && return PSvec
    T === DataType && return PData
    T === Union && return PUnion
    T === UnionAll && return PAll
    T === TypeVar && return PVar
    T === Method && return PMethod
    T === Core.TypeName && return PName
    T === Core.Binding && return PBinding
    T <: Type && return Any
    (T === Core.IntrinsicFunction || T <: Function || T === Core.TypeofBottom || T === Core.TypeofVararg) && return Any
    T <: Tuple && return PTuple
    T <: Ptr && return PPtr
    T <: GenericMemoryRef && return PRef
    T <: GenericMemory && return PMem
    isprimitivetype(T) && return PBits
    T in (Core.MethodInstance, Core.CodeInstance, Core.MethodTable, Core.MethodCache) && return Any
    isstructtype(T) && return PObj
    return Any
end
"An operation with the place of its constant among its body's."
struct Node; op::Op; at::Int; args::Vector{Node}; end
function noted(o::Op, n::Count)::Node
    local at = gathers(o) ? (n.n += 1) : 0
    return Node(o, at, Node[noted(a, n) for a in o.args])
end
mutable struct Writer
    const io::IOBuffer
    const nodes::Vector{Node}
    const types::Vector{Any}                                 # Julia's, of each statement
    const slots::Vector{Any}                                 # and of each argument
    const loose::BitSet                                      # the merges that may have no value yet
    const uses::Vector{Int}
    const pairs::BitSet                                      # the checked sums kept as two numbers
    const found::BitSet                                      # the references made only to read or write the element they are of
end
"What a function made ahead of time is called with: the arguments its body reads."
struct Callee; id::Int; used::Vector{Int}; types::Vector{Any}; isva::Bool; nargs::Int; open::Bool; end
const CALLEES = IdDict{PSpec,Callee}()

each_op(f, o::Op) = (f(o); for a in o.args; each_op(f, a); end)
widen(@nospecialize(t)) = C.widenconst(t)
used_slots(ops::Vector{Op}) = (local u = BitSet(); for o in ops; each_op(o) do x; x.code == O_SLOT && push!(u, x.a); end; end; collect(u))
slot_types(m::PMethod, mi::Core.MethodInstance) = (local ps = Any[Base.unwrap_unionall(mi.specTypes).parameters...];
    Any[m.isva && i == m.nargs ? Tuple : i <= length(ps) ? (ps[i] isa Core.TypeofVararg ? Any : ps[i] isa Type ? (Base.has_free_typevars(ps[i]) ? Any : ps[i]) : Any) : Any for i in 1:m.nargs])
"Why a body has no function, or nothing."
function no_function(ops::Vector{Op})::Union{Nothing,String}
    for o in ops
        o.code in (O_ENTER, O_LEAVE, O_POPEXC, O_PHIC, O_UPSILON, O_ASSIGN, O_NEWVAR, O_EXC, O_CFUNCTION, O_LATEST, O_DEFINED) && return string("operation ", o.code)
        o.code == O_FOREIGN && length((o.x::PSvec).v) > 1 && ((o.x::PSvec).v[1] === BY_POINTER || outside((o.x::PSvec).v[2])) && return "a C library's function"
    end
    ops[1].code == O_PHI && return "a merge first"
    length(ops) > 20_000 && return "long"
    return nothing
end
symbol_text(s::Symbol) = (local t = String(s); occursin(r"[\"\\\n]", t) || !isvalid(t) || isempty(t) ? string("Symbol(", repr(t), ")") : string(":var\"", t, "\""))
function number_text(@nospecialize(x))
    x isa Bool && return string(x)
    x isa Int64 && return x == typemin(Int64) ? "typemin(Int64)" : string("(", x, ")")
    x isa Char && return string("reinterpret(Char, ", repr(reinterpret(UInt32, x)), ")")
    x isa Float64 && return string("reinterpret(Float64, ", repr(reinterpret(UInt64, x)), ")")
    x isa Float32 && return string("reinterpret(Float32, ", repr(reinterpret(UInt32, x)), ")")
    x isa Float16 && return string("reinterpret(Float16, ", repr(reinterpret(UInt16, x)), ")")
    x isa Unsigned && return x isa UInt128 ? string("((UInt128(", repr((x >> 64) % UInt64), ") << 64) | UInt128(", repr(x % UInt64), "))") : repr(x)
    x isa Int128 && return string("(", number_text(x % UInt128), " % Int128)")
    return string(typeof(x), "(", x, ")")
end
"The type Julia gave an operand, or nothing where the operand is a constant."
type_at(w::Writer, n::Node) = n.op.code == O_SSA ? w.types[n.op.a] : n.op.code == O_SLOT ? w.slots[n.op.a] : nothing
function host_at(w::Writer, n::Node)
    local o = n.op
    o.code == O_SSA && return host(w.types[o.a])
    o.code == O_SLOT && return host(w.slots[o.a])
    o.code == O_CONST && return typeof(o.x)
    return Any
end
"An operand, or a call's own operand, as text."
function text(w::Writer, n::Node, raw::Bool = false)::String
    local o = n.op; local c = o.code
    if c == O_SSA
        return !raw && o.a in w.loose ? string("(v", o.a, "::", host(w.types[o.a]), ")") : string("v", o.a)
    elseif c == O_SLOT
        return string("a", o.a)
    elseif c == O_CONST
        local x = o.x
        n.at > 0 && return string("(k[", n.at, "]::", typeof(x), ")")
        x isa Symbol && return symbol_text(x)
        x === nothing && return "nothing"
        x isa Undef && return "UNDEF"
        x isa PIntrinsic && return string("PIntrinsic(", x.code, ", ", symbol_text(x.name), ")")
        x isa PBuiltin && return string("global_value(ROOT.Core, ", symbol_text(x.name), ")")
        return number_text(x)
    elseif c == O_GLOBAL
        return string("global_of(k[", n.at, "]::PBinding)")
    elseif c == O_SPARAM
        return string("sparam_of(sp, ", o.a, ")")
    elseif c == O_SPDEFINED
        return string("!(sp[", o.a, "] isa PVar)")
    elseif c == O_CALL
        return call_text(w, n)
    elseif c == O_INVOKE
        return invoke_text(w, n)
    elseif c == O_NEW
        return string("new_object(", text(w, n.args[1]), ", ", list(w, n.args[2:end]), ")")
    elseif c == O_SPLATNEW
        return string("new_object(", text(w, n.args[1]), ", copy((", text(w, n.args[2]), "::PTuple).v))")
    elseif c == O_TUPLE
        return string("PTuple(", list(w, n.args), ")")
    elseif c == O_COPYAST
        return string("copy_ast(", text(w, n.args[1]), ")")
    elseif c == O_FOREIGN
        return string("foreign_here(", symbol_text((o.x::PSvec).v[1]), ", ", list(w, n.args), ", NO_FRAME)")
    elseif c == O_FOREIGNGLOBAL
        return string("foreign_global(", symbol_text((o.x::PSvec).v[1]), ")")
    elseif c == O_UNDEFCHECK
        return string("(", as(w, n.args[1], Bool), " ? nothing : ", o.x === Symbol("##getfield##") ? "err(:UndefRefError)" : string("err(:UndefVarError, ", symbol_text(o.x), ", now(), :local)"), ")")
    end
    return string("err(:ErrorException, ", repr(o.x isa String ? o.x : "a page cannot run this statement"), ")")
end
"The arguments of a call after one of its own."
packed(first::String, w::Writer, ns) = length(ns) < 16 ? string("pack", length(ns) + 1, "(", join(vcat(first, String[text(w, n) for n in ns]), ", "), ")") : string("Any[", first, ", ", join((text(w, n) for n in ns), ", "), "]")
list(w::Writer, ns) = length(ns) <= 16 ? string("pack", length(ns), "(", join((text(w, n) for n in ns), ", "), ")") : string("Any[", join((text(w, n) for n in ns), ", "), "]")
"An operand as a value of a type of this runtime."
as(w::Writer, n::Node, @nospecialize(H)) = host_at(w, n) <: H ? text(w, n) : string("(", text(w, n), "::", H, ")")
function invoke_text(w::Writer, n::Node)::String
    local s = n.op.x::PSpec
    local c = get(CALLEES, s, nothing)
    c === nothing && return string("run_spec(k[", n.at, "]::PSpec, ", list(w, n.args), ")")
    local given = String[]
    for i in c.used
        push!(given, c.isva && i == c.nargs ? string("PTuple(", list(w, n.args[i:end]), ")") : as(w, n.args[i], host(c.types[i])))
    end
    c.open && return string("run_spec(k[", n.at, "]::PSpec, ", list(w, n.args), ")")
    local whole = list(w, n.args)
    # (between marks: the callee's number, the call where it has no function, and where it has)
    return string("\x01", c.id, "\x02run_spec(k[", n.at, "]::PSpec, ", whole, ")\x02(s = k[", n.at, "]::PSpec; q = ahead_of(s); q === nothing ? run_spec(s, ", whole, ") : fn", c.id, "(q, s.sparams", isempty(given) ? "" : ", ", join(given, ", "), "))\x03")
end
const OWN_FIELDS = Dict{Any,Dict{Symbol,String}}(PData => Dict(:name => "name"), PName => Dict(:wrapper => "wrapper", :module => "mod", :name => "name"), PVar => Dict(:name => "name", :lb => "lb", :ub => "ub"),
    PAll => Dict(:var => "var", :body => "body"), PUnion => Dict(:a => "a", :b => "b"), PMem => Dict(:length => "n"), PRef => Dict(:mem => "mem"), PMethod => Dict(:name => "name", :module => "mod", :sig => "sig", :isva => "isva"),
    PBinding => Dict{Symbol,String}())
"Where a field of a type is, from 1; 0 where only the runtime can tell."
function place_of(@nospecialize(T), n::Node)::Int
    n.op.code == O_CONST && T isa DataType && isconcretetype(T) || return 0
    local x = n.op.x
    x isa Symbol && !(T <: Tuple) && return Base.fieldindex(T, x, false)
    return x isa Int && 1 <= x <= fieldcount(T) ? x : 0
end
is_native_mutable(@nospecialize(T)) = T isa DataType && isconcretetype(T) && ismutabletype(T)
const BY_IDENTITY = Union{NUMBERS_OF,Float16,Symbol,Nothing,PModule,PName,PBinding,PMethod,String}
function same_text(w::Writer, a::Node, b::Node)::String
    local H, G = host_at(w, a), host_at(w, b)
    (H <: BY_IDENTITY && H !== Union{} || G <: BY_IDENTITY && G !== Union{} || is_native_mutable(type_at(w, a)) && H === PObj || is_native_mutable(type_at(w, b)) && G === PObj) &&
        return string("(", text(w, a), " === ", text(w, b), ")")
    return string("values_egal(", text(w, a), ", ", text(w, b), ")")
end
function isa_text(w::Writer, a::Node, t::Node)::String
    local T = t.op.code == O_CONST ? t.op.x : nothing
    local x = text(w, a)
    if T isa PData
        local c = code_of(T)
        c > 0 && return string("(", x, " isa ", PRIMS[c], ")")
        for (U, H) in ((T_.String, "String"), (T_.Symbol, "Symbol"), (T_.Nothing, "Nothing"), (T_.Module, "PModule"), (T_.svec, "PSvec"), (KINDS.DataType, "PData"), (KINDS.Union, "PUnion"), (KINDS.UnionAll, "PAll"),
                (T_.Method, "PMethod"), (T_.TypeName, "PName"), (KINDS.TypeVar, "PVar"), (T_.Binding, "PBinding"), (KINDS.Vararg, "PVararg"))
            T === U && return string("(", x, " isa ", H, ")")
        end
        if concrete(T) && T.name !== NAMES.Tuple && !is_kind(T) && T !== T_.Intrinsic && !(T.instance isa PBuiltin)
            local H = T.name === T_.Memory ? "PMem" : T.name === T_.MemoryRef ? "PRef" : T.name === T_.Ptr ? "PPtr" : filled(T.name).primitive > 0 ? "PBits" : "PObj"
            local simple = a.op.code == O_SSA && !(a.op.a in w.loose) || a.op.code == O_SLOT
            return simple ? string("(", x, " isa ", H, " && ", x, ".type === ", text(w, t), ")") : string("(let x = ", x, "; x isa ", H, " && x.type === ", text(w, t), "; end)")
        end
    end
    return string("is_a(", x, ", ", text(w, t), ")")
end
"The kind of element a reference's memory is known to have."
element_type(@nospecialize(T)) = T isa DataType && isconcretetype(T) && T <: GenericMemoryRef ? T.parameters[2] : nothing
function call_text(w::Writer, n::Node)::String
    local f = callee(n.args[1].op); local a = n.args[2:end]
    f isa PIntrinsic && return intrinsic_text(w, f, a)
    f isa PBuiltin || return string("call_at(k[", n.at, "]::Site, ", list(w, n.args), ")")
    local c = f.code; local m = length(a)
    local T = m > 0 ? type_at(w, a[1]) : nothing
    local H = m > 0 ? host_at(w, a[1]) : Any
    if c == 1 && m == 2
        return same_text(w, a[1], a[2])
    elseif c == 2 && m >= 2
        local i = place_of(T, a[2])
        if H === PObj && i > 0 && T !== GlobalRef
            local F = fieldtype(T, i)
            i <= Base.datatype_fieldcount(T) - T.name.n_uninitialized || isbitstype(F) || Base.isbitsunion(F) || return string("field_of(", text(w, a[1]), ", ", i, ")")
            return string("field(", text(w, a[1]), ", ", i, ")")
        elseif H === PTuple && T !== nothing && a[2].op.code == O_CONST && a[2].op.x isa Int
            return string("element(", text(w, a[1]), ", ", a[2].op.x, ")")
        elseif H === PTuple && host_at(w, a[2]) === Int64
            return string("element(", text(w, a[1]), ", ", text(w, a[2]), ")")
        elseif haskey(OWN_FIELDS, H) && a[2].op.code == O_CONST && haskey(OWN_FIELDS[H], a[2].op.x)
            return string(text(w, a[1]), ".", OWN_FIELDS[H][a[2].op.x])
        elseif a[2].op.code == O_CONST && a[2].op.x isa Symbol
            return string("field_at_site(k[", n.at, "]::Site, ", text(w, a[1]), ", ", text(w, a[2]), ")")
        end
        return string("get_field(", text(w, a[1]), ", ", text(w, a[2]), ")")
    elseif c == 3
        return string("PTuple(", list(w, a), ")")
    elseif c == 4 && m == 2 && a[2].op.code == O_CONST && ptype(a[2].op.x)
        return isa_text(w, a[1], a[2])
    elseif c == 5 && m == 1
        return string("type_of(", text(w, a[1]), ")")
    elseif (c == 6 || c == 66) && H === PRef
        local q = element_type(T) === UInt8 ? "read_byte" : "read_ref"
        return a[1].op.code == O_SSA && a[1].op.a in w.found ? string(q === "read_ref" ? "read" : q, "_at(", place_text(w, a[1].op.a), ")") : string(q, "(", text(w, a[1]), ")")
    elseif c == 7 && m == 1 && H === PMem
        return string("ref_to(", text(w, a[1]), ")")
    elseif c == 7 && m >= 2 && (H === PMem || H === PRef)
        return string("ref_at(", place_text(w, a), ")")
    elseif c == 8 && H === PRef && m >= 2 && element_type(T) !== nothing
        local E = element_type(T); local v = a[2]; local V = type_at(w, v)
        if V !== nothing ? V <: E : E isa Type && is_a(v.op.x, lift(E))
            local t = v.op.code == O_SSA || v.op.code == O_SLOT || v.op.code == O_CONST ? text(w, v) : nothing
            local at_place = a[1].op.code == O_SSA && a[1].op.a in w.found
            t === nothing || return string("(", at_place ? (E === UInt8 ? "write_byte_at(" : "write_at(") : E === UInt8 ? "write_byte(" : "write_ref(", at_place ? place_text(w, a[1].op.a) : text(w, a[1]), ", ",
                E === UInt8 ? as(w, v, UInt8) : t, "); ", t, ")")
        end
    elseif c == 9 && m >= 3
        local i = place_of(T, a[2]); local v = a[3]
        if H === PObj && i > 0 && is_native_mutable(T) && !isconst(T, i) && T !== Task
            local E = fieldtype(T, i); local V = type_at(w, v)
            if (V !== nothing ? V <: E : v.op.code == O_CONST && !(v.op.x isa Undef) && is_a(v.op.x, lift(E)))
                return string("(set_at!(", text(w, a[1]), ", ", i, ", ", text(w, v), "); ", text(w, v), ")")
            end
        end
        return string("set_field!(", text(w, a[1]), ", ", text(w, a[2]), ", ", text(w, v), ")")
    elseif c == 10 && m >= 2
        local i = place_of(T, a[2])
        H === PObj && i > 0 && T !== GlobalRef && return string("!(field(", text(w, a[1]), ", ", i, ") isa Undef)")
        return string("field_defined(", text(w, a[1]), ", ", text(w, a[2]), ")")
    elseif c == 11
        return string("apply_type(", text(w, a[1]), ", ", list(w, a[2:end]), ")")
    elseif c == 12 && m == 2
        return string("subtype(", text(w, a[1]), ", ", text(w, a[2]), ")")
    elseif c == 14
        return string("PSvec(", list(w, a), ")")
    elseif c == 15 && m == 1
        return string("page_throw(", text(w, a[1]), ")")
    elseif c == 16 && m == 2
        return string("checked_isa(", text(w, a[1]), ", ", text(w, a[2]), ")")
    elseif c == 17 && m == 3 && H === Bool
        return string("(", text(w, a[1]), " ? ", text(w, a[2]), " : ", text(w, a[3]), ")")
    elseif c == 23 && m >= 2 && H === PData
        return string("new_mem(", text(w, a[1]), ", ", as(w, a[2], Int64), ")")
    elseif c == 24 && H === PRef
        return string("(", text(w, a[1]), ".at + 1)")
    elseif c == 30 && H === PSvec
        return string("length(", text(w, a[1]), ".v)")
    elseif c == 31 && H === PSvec
        return string("svec_at(", text(w, a[1]), ", ", as(w, a[2], Int64), ")")
    elseif c == 32 && H === Symbol
        return string("PObj(T_.Expr, pack2(", text(w, a[1]), ", new_vector(T_.ArrayAny, ", list(w, a[2:end]), ")))")
    end
    return string("finish(builtin(", c, ", ", packed("nothing", w, a), "))")
end
"A reference and how far from it, of the call that makes a new one."
place_text(w::Writer, a::Vector{Node}) = string(host_at(w, a[1]) === PMem ? "ref_to(" : "(", text(w, a[1]), "), ", as(w, a[2], Int64))
place_text(w::Writer, i::Int) = place_text(w, w.nodes[i].args[2:end])
"Whether the value of a statement is a reference that is used once, to read or to write its element."
function only_found(w::Writer, i::Int, by::Vector{Int})::Bool
    local n = w.nodes[i]; local o = n.op
    o.code == O_CALL && w.uses[i] == 1 && host(w.types[i]) === PRef || return false
    local f = callee(o.args[1]); f isa PBuiltin && f.code == 7 && length(o.args) >= 3 && host_at(w, n.args[2]) in (PMem, PRef) || return false
    local u = w.nodes[by[i]]; u.op.code == O_CALL && length(u.args) >= 2 || return false
    u.args[2].op.code == O_SSA && u.args[2].op.a == i || return false
    local g = callee(u.args[1].op); g isa PBuiltin || return false
    (g.code == 6 || g.code == 66) && return true
    g.code == 8 && length(u.args) >= 3 || return false
    local E = element_type(w.types[i]); local v = u.args[3]; local V = type_at(w, v)
    v.op.code in (O_SSA, O_SLOT, O_CONST) && E !== nothing || return false
    return V !== nothing ? V <: E : E isa Type && is_a(v.op.x, lift(E))
end
function intrinsic_text(w::Writer, f::PIntrinsic, a::Vector{Node})::String
    local c = f.code; local m = length(a)
    local hs = Any[host_at(w, x) for x in a]
    local known(k) = hs[k] <: NUMBERS_OF && isconcretetype(hs[k])
    local plain_(name) = string("Core.Intrinsics.", name, "(", join((text(w, x) for x in a), ", "), ")")
    if (c == 0 || c in (51, 52, 53, 56, 57, 58, 59)) && m == 2 && a[1].op.code == O_CONST && a[1].op.x isa PData && known(2)
        local k = code_of(a[1].op.x)
        # (a number of the runtime's own type; a Bool's bits are one)
        if k > 0 && PRIMS[k] <: NUMBERS_OF
            local T, X = PRIMS[k], hs[2]
            local okay = c == 0 ? sizeof(T) == sizeof(X) && T !== Bool && X !== Bool : c == 51 || c == 52 ? sizeof(T) > sizeof(X) : c == 53 ? sizeof(T) < sizeof(X) || T === Bool && X !== Bool :
                c == 58 ? T <: AbstractFloat && X <: AbstractFloat && sizeof(T) < sizeof(X) : c == 59 ? T <: AbstractFloat && X <: AbstractFloat && sizeof(T) > sizeof(X) : T <: AbstractFloat && X !== Bool && X !== Char
            okay && return string("Core.Intrinsics.", f.name, "(", T, ", ", text(w, a[2]), ")")
        end
        return string("converted(", c, ", ", text(w, a[1]), ", ", text(w, a[2]), ")")
    elseif m == 2 && known(1) && known(2)
        local X, Y = hs[1], hs[2]
        local whole = !(X <: AbstractFloat) && !(Y <: AbstractFloat)
        (2 <= c <= 4 || 40 <= c <= 42 || 25 <= c <= 30) && whole && sizeof(X) == sizeof(Y) && (X !== Bool || 25 <= c <= 30 && Y === Bool || 40 <= c <= 42 && Y === Bool) && return plain_(f.name)
        44 <= c <= 46 && whole && X !== Bool && return plain_(f.name)
        5 <= c <= 8 && whole && X !== Bool && a[2].op.code == O_CONST && !iszero(a[2].op.x) && a[2].op.x != -1 && return plain_(f.name)
        (10 <= c <= 13 || 31 <= c <= 34) && X === Y && X <: AbstractFloat && return plain_(f.name)
        60 <= c <= 65 && whole && X === Y && X !== Bool && return string("(let x = ", plain_(f.name), "; PTuple(Any[x[1], x[2]]); end)")
    elseif m == 1 && known(1)
        local X = hs[1]
        c == 43 && !(X <: AbstractFloat) && return plain_(f.name)
        (c == 1 || c == 47 && sizeof(X) > 1 || 48 <= c <= 50) && !(X <: AbstractFloat) && X !== Bool && return plain_(f.name)
        (c == 9 || c == 70) && X <: AbstractFloat && return plain_(f.name)
    end
    (25 <= c <= 30 || 1 <= c <= 8 || 40 <= c <= 50 || c == 72 || 60 <= c <= 69) && 1 <= m <= 2 && return string("integer(", c, ", ", text(w, a[1]), ", ", text(w, a[min(m, 2)]), ")")
    return string("intrinsic(", c, ", ", packed("nothing", w, a), ")")
end
is_checked(o::Op) = o.code == O_CALL && (local f = callee(o.args[1]); f isa PIntrinsic && 60 <= f.code <= 65)

function write_new(w::Writer, i::Int, n::Node)::String
    local T = widen(w.types[i])
    if host(T) === PObj && n.args[1].op.code == O_CONST && n.args[1].op.x isa PData && T !== GlobalRef && T !== Task && fieldcount(T) == length(n.args) - 1 > 0
        local fit = all(1:fieldcount(T)) do j
            local x = n.args[j+1]; local V = type_at(w, x); local E = fieldtype(T, j)
            V !== nothing ? V <: E : x.op.code == O_CONST && !(x.op.x isa Undef) && is_a(x.op.x, lift(E))
        end
        fit && return string("PObj(", text(w, n.args[1]), ", ", list(w, n.args[2:end]), ")")
    end
    return text(w, n)
end
function write_statement(w::Writer, i::Int)::Bool             # whether what follows it may run
    local n = w.nodes[i]; local o = n.op; local T = w.types[i]
    o.code == O_REFUSED && (println(w.io, "return ", o.x == "unreachable code was reached" ? "unreachable_code()" : text(w, n)); return false)
    if o.code in (O_CONST, O_SSA, O_SLOT) && w.uses[i] == 0 && T !== Union{}
        return true
    end
    i in w.found && return true
    if i in w.pairs
        println(w.io, "v", i, " = Core.Intrinsics.", (callee(o.args[1])::PIntrinsic).name, "(", join((text(w, x) for x in n.args[2:end]), ", "), ")")
        return true
    end
    local x = if o.code == O_CALL && length(n.args) == 3 && n.args[2].op.code == O_SSA && n.args[2].op.a in w.pairs
        string("v", n.args[2].op.a, "[", n.args[3].op.x, "]")
    else
        o.code == O_NEW ? write_new(w, i, n) : text(w, n)
    end
    if T === Union{}
        println(w.io, x, "; return unreachable_code()")
        return false
    elseif w.uses[i] == 0
        println(w.io, x)
    else
        local H = host(T)
        H === Any ? println(w.io, "v", i, " = ", x) : println(w.io, "v", i, " = (", x, ")::", H)
    end
    return true
end
function write_edge(w::Writer, b::Int, e::Int, to::Int, starts::Vector{Bool})::Nothing # the merges at `to`, from the block of the statements b to e
    local moves = Tuple{Int,String}[]
    for i in to:length(w.nodes)
        i > to && starts[i] && break                         # (the next block's merges are not this one's)
        local o = w.nodes[i].op
        o.code == O_PHI || (o.code == O_CONST || o.code == O_GLOBAL ? continue : break)
        w.uses[i] == 0 && continue
        local H = host(w.types[i])
        local j = findfirst(v -> b <= v.op.b <= e, w.nodes[i].args)
        local none = H <: NUMBERS_OF && isconcretetype(H) ? (H === Bool ? "false" : string("zero_number(", H, ")")) : H === Nothing ? "nothing" : i in w.loose ? "UNDEF" : ""
        if j === nothing || w.nodes[i].args[j].op.code == O_REFUSED
            none == "" || push!(moves, (i, none))            # (a value of a known type that nothing reads on this path)
        else
            local v = w.nodes[i].args[j]
            push!(moves, (i, i in w.loose || host_at(w, v) <: H ? text(w, v, i in w.loose) : as(w, v, H)))
        end
    end
    if length(moves) == 1
        println(w.io, "v", moves[1][1], " = ", moves[1][2])
    elseif !isempty(moves)
        for (i, x) in moves; println(w.io, "t", i, " = ", x); end
        for (i, _) in moves; println(w.io, "v", i, " = t", i); end
    end
    return nothing
end
function write_body(io::IOBuffer, c::Callee, spec::PSpec, src::Core.CodeInfo, ops::Vector{Op})::Nothing
    local count = Count(0); local nodes = Node[noted(o, count) for o in ops]
    local n = length(ops)
    local w = Writer(io, nodes, Any[widen(t) for t in src.ssavaluetypes], c.types, BitSet(), zeros(Int, n), BitSet(), BitSet())
    for (i, o) in enumerate(ops), a in o.args; each_op(x -> x.code == O_SSA && (w.uses[x.a] += 1), a); end
    for (i, o) in enumerate(ops); o.code == O_SSA && (w.uses[o.a] += 1); end
    for (i, o) in enumerate(ops)
        is_checked(o) && all(a -> host_at(w, a) <: NUMBERS_OF && isconcretetype(host_at(w, a)) && host_at(w, a) === host_at(w, nodes[i].args[2]) && host_at(w, a) !== Bool, nodes[i].args[2:end]) && push!(w.pairs, i)
    end
    for i in collect(w.pairs)
        local reads = 0
        for o in ops
            o.code == O_CALL && length(o.args) == 3 && o.args[2].code == O_SSA && o.args[2].a == i && o.args[3].code == O_CONST && o.args[3].x isa Int && (local f = callee(o.args[1]); f isa PBuiltin && f.code == 2) && (reads += 1)
        end
        reads == w.uses[i] || delete!(w.pairs, i)
    end
    local by = zeros(Int, n)                                 # who uses each value last
    for (i, o) in enumerate(ops); each_op(x -> x.code == O_SSA && (by[x.a] = i), o); end
    for i in 1:n; only_found(w, i, by) && push!(w.found, i); end
    local starts = fill(false, n + 1); starts[1] = true
    local named = fill(false, n + 1)
    for (i, o) in enumerate(ops)
        (o.code == O_GOTO || o.code == O_IFNOT) && (starts[o.a] = named[o.a] = true)
        ends_block(o.code) && (starts[i+1] = true)
    end
    local into = zeros(Int, n + 1)                           # how many ways lead to each block
    for (i, o) in enumerate(ops)
        (o.code == O_GOTO || o.code == O_IFNOT) && (into[o.a] += 1)
        starts[i+1] && !(o.code in (O_GOTO, O_RETURN, O_REFUSED)) && w.types[i] !== Union{} && (into[i+1] += 1)
    end
    local ways(i::Int) = (while !starts[i]; i -= 1; end; into[i])
    while true                                               # a merge that may have no value gives none to another
        local had = length(w.loose)
        for (i, m) in enumerate(nodes)
            m.op.code == O_PHI && !(i in w.loose) || continue
            local H = host(w.types[i])
local plain_value = H <: NUMBERS_OF && isconcretetype(H) || H === Nothing
            # (nor is a value of the merge's type where Julia knows, by what is asked after it, that it is not read)
            (!plain_value && length(m.args) < ways(i) || any(v -> v.op.code == O_REFUSED ? !plain_value : v.op.code == O_SSA && v.op.a in w.loose || !(host_at(w, v) <: H), m.args)) && push!(w.loose, i)
        end
        length(w.loose) == had && break
    end
    # (a merge at a block entered by falling through, from a statement that is no jump, has that edge too)
    println(io, "#= ", c.id, " ", replace(string(spec.method.mod.name, ".", spec.method.name, " ", spec.method.file, ":", spec.method.line), "=#" => ""), " =#")
    println(io, "@noinline function fn", c.id, "(k::Vector{Any}, sp::Vector{Any}", join(string(", @nospecialize(a", i, host(c.types[i]) === Any ? "" : string("::", host(c.types[i])), ")") for i in c.used), ")")
    for (i, o) in enumerate(ops)
        o.code == O_PHI && w.uses[i] > 0 && (local H = i in w.loose ? Any : host(w.types[i]); H === Any || H === Union{} || println(io, "local v", i, "::", H))
    end
    local from, live = 1, true
    for i in 1:n
        if starts[i]
            i > 1 && live && write_edge(w, from, i - 1, i, starts)
            from = i; live = true
            named[i] && println(io, "@label L", i)
        end
        live || continue
        local o = ops[i]
        if o.code == O_GOTO
            write_edge(w, from, i, o.a, starts); println(io, "@goto L", o.a); live = false
        elseif o.code == O_IFNOT
            println(io, "if ", as(w, nodes[i].args[1], Bool)); println(io, "else"); write_edge(w, from, i, o.a, starts); println(io, "@goto L", o.a, "\nend")
        elseif o.code == O_RETURN
            println(io, "return ", as(w, nodes[i].args[1], host(widen(src.rettype)) === Union{} ? Any : host(widen(src.rettype)))); live = false
        elseif o.code != O_PHI
            live = write_statement(w, i)
        end
    end
    println(io, "end")
    return nothing
end
"The functions written to `path`: all, or for a try of the generator those of `only`, numbered the same."
function write_ahead(path::String, only::Union{Nothing,Set{Int}} = nothing)::Nothing
    local kept = Tuple{Callee,PSpec,Core.CodeInfo,Vector{Op}}[]
    empty!(CALLEES); empty!(AHEAD_OF); empty!(AHEAD_WHY)
    for (spec, src, mi) in AHEAD_WORK
        local ops = Op[plain(o) for o in (spec.code::PCode).ops]
        local why = src.ssavaluetypes isa Vector{Any} && length(ops) == length(src.code) ? no_function(ops) : "no types"
        why === nothing && spec.valid && haskey(CALLEES, spec) && (why = "twice")
        why === nothing || (AHEAD_WHY[why] = get(AHEAD_WHY, why, 0) + 1; continue)
        local m = spec.method::PMethod
        local reads = Ref(false)
        for o in ops; each_op(x -> x.code in (O_SPARAM, O_SPDEFINED) && (reads[] = true), o); end
        local c = Callee(length(kept) + 1, used_slots(ops), slot_types(m, mi), m.isva, m.nargs, reads[] && any(p -> p isa PVar || p isa PSvec, spec.sparams))
        CALLEES[spec] = c; AHEAD_OF[spec] = c.id
        push!(kept, (c, spec, src, ops))
    end
    local io = IOBuffer()
    println(io, "# Written by build/ahead.jl: the optimized code of Julia's compiler, and of what the image was trained on, as functions of the page's objects.")
    println(io, "const NO_FRAME = Frame(PCode(Op[], 0, Symbol[]), Any[], Any[], Any[], nothing, 0, 0)\nzero_number(::Type{T}) where {T} = zero(T)\nzero_number(::Type{Char}) = reinterpret(Char, UInt32(0))")
    for (c, spec, src, ops) in kept; only === nothing || c.id in only || continue; write_body(io, c, spec, src, ops); end
    local n = length(kept)
    println(io, "#= calls =#")                               # how the interpreter calls each, a line for each
    for (c, _, _, _) in kept
        println(io, "return fn", c.id, "(k, sp", join(string(", ", c.isva && j == c.nargs ? string("PTuple(a[", j, ":end])") : host(c.types[j]) === Any ? string("a[", j, "]") : string("a[", j, "]::", host(c.types[j]))) for j in c.used), ")")
    end
    local body = String(take!(io))
    AHEAD_BUILD[] == 0 && (AHEAD_BUILD[] = hash(body) | 1)
    write(path, body, "#= build ", string(AHEAD_BUILD[]; base = 10), " =#\n")
    println(only === nothing ? n : length(only), " functions, ", length(body), " bytes of text; without: ", join(["$v ($k)" for (k, v) in sort!(collect(AHEAD_WHY); by = p -> -last(p))], ", "))
    return nothing
end
