# The values of a running page. Numbers, characters, strings, symbols, modules and `nothing` are the module's own; an object of any other
# type is a record of its type and its fields, as Julia's runtime holds one (julia/src/julia.h jl_value_t), whatever types the page adds.

struct Undef end
const UNDEF = Undef()
mutable struct PObj; const type::PData; const f::Vector{Any}; end
"A tuple; its type is worked out when something asks."
mutable struct PTuple; const v::Vector{Any}; type::Any; end
PTuple(v::Vector{Any}) = PTuple(v, nothing)
"A `Memory`: bytes where its elements are of one byte; a word for each where they are other numbers, `kind` the place of their type in `PRIMS`; else its elements."
mutable struct PMem; const type::PData; const n::Int; const b::Vector{UInt8}; const w::Vector{UInt64}; const kind::Int; const v::Vector{Any}; ref::Any; end
const NO_BYTES, NO_WORDS, NO_VALUES = UInt8[], UInt64[], Any[]
PMem(t::PData, n::Int, b::Vector{UInt8}, v::Vector{Any}) = PMem(t, n, b, NO_WORDS, isempty(b) ? 0 : 3, v, nothing)
"A `MemoryRef`, `at` its position from 0."
struct PRef; type::PData; mem::PMem; at::Int; end
"A `Ptr`: a place, counted in bytes, in what it points into; into nothing, an address."
struct PPtr; type::PData; base::Any; at::Int; end
"Memory of a C library, as the base of a page pointer into it."
mutable struct CMemory; const p::Ptr{Cvoid}; end
"A C library that is no part of the page (library.jl), `id` the browser's number for it; as the base of a page pointer, its memory, where a place is an address."
mutable struct Library; const name::String; const id::Int32; const functions::Dict{Symbol,Int32}; const views::Vector{Any}; ready::Bool; end
"What a pointer to C's function points to: one of the program's (`@cfunction`), with the types C calls it by and its place in each library; or one of a library's own."
mutable struct Callback; const f::Any; const result::Any; const params::Vector{Any}; const places::Dict{Int32,Int}; end
mutable struct CFunction; const name::Symbol; const lib::Union{Nothing,Library}; end
"A value of a primitive type that the module has none of its own for: its lowest 128 bits and, of a wider one, all of them, 64 to a word, the lowest first."
struct PBits; type::PData; bits::UInt128; words::Vector{UInt64}; end
PBits(t::PData, u::UInt128) = PBits(t, u, NO_WORDS)
struct PIntrinsic; code::Int; name::Symbol; end
struct PBuiltin; type::PData; code::Int; name::Symbol; end
struct PSvec; v::Vector{Any}; end
# `f(x, xs...) = ... xs... ...` as one method for each count of `xs`: a method of a list is one for each type its values have together
macro each_count(from, to, def)
    local with(e, vs, sig) = !(e isa Expr) ? e : Expr(e.head, reduce(vcat, Any[Meta.isexpr(a, :...) && a.args[1] === :xs ? Any[sig ? :(@nospecialize($v)) : v for v in vs] : Any[with(a, vs, sig)] for a in e.args]; init = Any[])...)
    return esc(Expr(:block, (Expr(:(=), with(def.args[1], vs, true), with(def.args[2], vs, false)) for n in from:to for vs in (Symbol[Symbol(:x, k) for k in 1:n],))...))
end
@each_count 0 8 psvec(xs...) = PSvec(Any[xs...])
Base.length(x::PSvec)::Int = length(x.v)
Base.getindex(x::PSvec, i::Int) = x.v[i]
Base.iterate(x::PSvec, i::Int = 1) = i > length(x.v) ? nothing : (x.v[i], i + 1)
"A module of the page."
mutable struct PModule
    const name::Symbol
    parent::Any
    const bindings::Dict{Symbol,Any}
    const usings::Vector{PModule}
    fill::Union{Nothing,Lazy}      # what finds a name the image has not given yet
    const id::UInt
    counter::Int                   # numbers for the names made in it
    edition::UInt32                # of Julia's syntax
    uuid::UInt128                  # its package's, or 0
    const file::Symbol
end
const GUARD, GLOBAL, CONST, IMPORT = 0, 1, 2, 3
"One name of a module (`Core.Binding`)."
mutable struct PBinding
    const mod::PModule
    const name::Symbol
    kind::Int
    value::Any
    type::Any                      # what may be assigned
    target::Union{Nothing,PBinding}                    # where an imported one is
    exported::Bool
    public::Bool
    how::Int                       # Base.PARTITION_KIND_*, or -1 for what `kind` says; and FROM_THE_START
    users::Any                     # the `CodeInstance`s that counted on it
end
PBinding(m::PModule, n::Symbol, kind::Int, @nospecialize(v), @nospecialize(T), target, exported::Bool, public::Bool, how::Int) = PBinding(m, n, kind, v, T, target, exported, public, how, nothing)
"A statement or an operand of lowered code."
struct Op; code::Int; a::Int; b::Int; x::Any; args::Vector{Op}; end
"`fast`: its WebAssembly function made in the page (emit.jl), below 0 the one made ahead of time (ahead.jl), whose constants are `consts`; or 0.
`types_at`: where the image says what its statements are, until it is asked; `runs`: how much work it did."
mutable struct PCode; const ops::Vector{Op}; const nslots::Int; const names::Vector{Symbol}; fast::Int; consts::Union{Nothing,Vector{Any}}; lines::Any; direct::Vector{UInt8}; types_at::Int; types_in::Any; runs::Int; end
const NO_KINDS = UInt8[]
PCode(ops::Vector{Op}, nslots::Int, names::Vector{Symbol}) = PCode(ops, nslots, names, 0, nothing, nothing, NO_KINDS, 0, nothing, 0)
mutable struct PMethod
    const name::Symbol
    const mod::PModule
    const sig::Any
    const nargs::Int
    const isva::Bool
    const nparams::Int
    const file::Symbol
    const line::Int
    code::Any                      # a PCode, or what gives one
    generator::Any
    const expanded::Dict{UInt,Any}
    specs::Any                     # its PSpecs, or what gives them
    facts::PSvec                   # what its code says of it (src/compiler.jl)
    const instances::Vector{Any}   # its `MethodInstance`s
    external::Any                  # the table it is in, where that is not the one of all methods (foreign.jl)
end
PMethod(name::Symbol, m::PModule, @nospecialize(sig), nargs::Int, isva::Bool, nparams::Int, file::Symbol, line::Int, @nospecialize(code), @nospecialize(gen), had::Dict{UInt,Any}, facts::PSvec) =
    PMethod(name, m, sig, nargs, isva, nparams, file, line, code, gen, had, nothing, facts, Any[], nothing)
"Julia's optimized code of a method for some types of its arguments (`Core.CodeInstance`), and who was optimized counting on it."
mutable struct PSpec
    const method::Union{Nothing,PMethod}     # or nothing: only a call's types, that some code was optimized by
    const types::Any
    const sparams::Vector{Any}
    code::Any                      # a PCode, what gives one, or nothing: the method's own code answers
    callers::Any
    valid::Bool
    answer::Any                    # what Julia's inference said of the call as the image was made: an `Answer`, what gives one, or nothing
    whole::Int                     # the number of its whole function (whole.jl), 0 where nobody asked, -1 for none
end
PSpec(m, @nospecialize(types), ps::Vector{Any}, @nospecialize(code), @nospecialize(callers), valid::Bool) = PSpec(m, types, ps, code, callers, valid, nothing, 0)
PSpec(m, @nospecialize(types), ps::Vector{Any}, @nospecialize(code), @nospecialize(callers), valid::Bool, @nospecialize(answer)) = PSpec(m, types, ps, code, callers, valid, answer, 0)
"A `CodeInstance` of the image: its return type, exception type, constant and effects, and the code a caller may inline."
struct Answer
    said::Vector{Any}              # return type, exception type, whether there is a constant, the constant, effects, whether a call is its constant
    code::Union{Nothing,PCode}
    types::Vector{Any}             # of its statements
    flags::Vector{Any}
    facts::Vector{Any}             # slotflags, nargs, propagate_inbounds, has_fcall, nospecializeinfer, isva, inlining, constprop, purity, inlining_cost
end
"The world a program is in, as Julia counts them: another with each definition that can change what code means. 1 is the one Julia starts in, which its
compiler asks about."
now()::UInt64 = WORLD[] % UInt64 + UInt64(1)
mutable struct Frame
    const code::PCode
    const slots::Vector{Any}
    const ssa::Vector{Any}
    const sparams::Vector{Any}
    const method::Any              # or nothing, for top-level code
    const home::Any                # whose module this is
    leaving::Int
    next::Int
    at::Int                        # the statement that runs
    turns::Int                     # how often it went back to one
    caller::Union{Nothing,Frame}   # who goes on when it returns, where one loop runs both
    counted::Any                   # the `Cached` its turns are counted for, if any
end
Frame(code::PCode, slots::Vector{Any}, ssa::Vector{Any}, sparams::Vector{Any}, @nospecialize(m), leaving::Int, next::Int) = Frame(code, slots, ssa, sparams, m, nothing, leaving, next, 0, 0, nothing, nothing)
"A frame of the stack, and the statement it was at."
struct Place; frame::Frame; at::Int; end
const STACK = Frame[]                                      # what runs, the innermost last
trace()::Vector{Place} = Place[Place(f, f.at) for f in STACK]
frame_name(p::Place)::String = frame_name(p.frame)
frame_name(f::Frame)::String = f.method isa PMethod ? String((f.method::PMethod).name) : "top-level scope"
const KNOWN = Dict{Symbol,Any}()
known(n::Symbol)::PData = KNOWN[n]
@each_count 0 6 err(n::Symbol, xs...) = throw(thrown!(PageThrow(make_error(n, Any[xs...]))))
function make_error(n::Symbol, xs::Vector{Any})
    local T = known(n)
    while length(xs) < length(field_types(T)); push!(xs, UNDEF); end
    return PObj(T, xs)
end
"What an interpreted program threw."
struct PageThrow <: Exception; value::Any; places::Vector{Place}; end
PageThrow(@nospecialize(x)) = PageThrow(x, unwinding!(trace()))
"The last error thrown: a whole function that catches one asks for it (whole.jl)."
const THROWN = Ref{Union{Nothing,PageThrow}}(nothing)
thrown!(p::PageThrow)::PageThrow = (THROWN[] = p; p)

const Prim = Union{Bool,Int8,UInt8,Int16,UInt16,Int32,UInt32,Int64,UInt64,Int128,UInt128,Float16,Float32,Float64,Char}
const PRIMS = (Bool, Int8, UInt8, Int16, UInt16, Int32, UInt32, Int64, UInt64, Int128, UInt128, Float16, Float32, Float64, Char)

# the types the runtime itself names
mutable struct Wellknown
    prims::Vector{PData}
    String::PData; Symbol::PData; Nothing::PData; Module::PData; svec::PData; Ptr::PName; Memory::PName; MemoryRef::PName; Array::PName
    TypeName::PData; BindingPartition::PData; MethodMatch::PData; Intrinsic::PData; Expr::PData; Function::PData; Builtin::PData; Method::PData; Task::PData; Binding::PData; PtrNothing::PData; MemoryUInt8::PData; CPU::PBits; ArrayAny::PData; ArrayPtr::PData; MemoryAny::PData; SSAValue::PData; SlotNumber::PData; Argument::PData; GotoNode::PData
    GotoIfNot::PData; ReturnNode::PData; EnterNode::PData; NewvarNode::PData; QuoteNode::PData; GlobalRef::PData; CodeInfo::PData; LineNumberNode::PData; PhiNode::PData; PhiCNode::PData; UpsilonNode::PData; PiNode::PData
    Wellknown() = new()
end
const T_ = Wellknown()

function type_of(@nospecialize(x))
    x isa PObj && return x.type
    x isa Int64 && return T_.prims[8]
    x isa Bool && return T_.prims[1]
    x isa PTuple && return tuple_of(x)
    x isa Nothing && return T_.Nothing
    x isa Float64 && return T_.prims[14]
    x isa String && return T_.String
    x isa Symbol && return T_.Symbol
    x isa UInt8 && return T_.prims[3]
    x isa Char && return T_.prims[15]
    x isa PRef && return x.type
    x isa PMem && return x.type
    x isa PPtr && return x.type
    x isa UInt64 && return T_.prims[9]
    x isa Int32 && return T_.prims[6]
    x isa UInt32 && return T_.prims[7]
    x isa PBits && return x.type
    ptype(x) && return kind_of(x)
    x isa PSvec && return T_.svec
    x isa PModule && return T_.Module
    x isa Int8 && return T_.prims[2]
    x isa Int16 && return T_.prims[4]
    x isa UInt16 && return T_.prims[5]
    x isa Int128 && return T_.prims[10]
    x isa UInt128 && return T_.prims[11]
    x isa Float16 && return T_.prims[12]
    x isa Float32 && return T_.prims[13]
    x isa PVar && return KINDS.TypeVar
    x isa PVararg && return KINDS.Vararg
    x isa PName && return T_.TypeName
    x isa PIntrinsic && return T_.Intrinsic
    x isa PMethod && return T_.Method
    x isa PBuiltin && return x.type
    x isa PBinding && return T_.Binding
    err(:ErrorException, string("the page holds a value of no type of its own: ", typeof(x)))
end
tuple_of(x::PTuple) = (local t = x.type; t === nothing ? (x.type = tuple_type(Any[type_of(e) for e in x.v])) : t)::PData
"The type a value is called with: a type's is `Type{T}`."
call_type(@nospecialize(x)) = ptype(x) ? exactly(x) : type_of(x)

function is_a(@nospecialize(x), @nospecialize(T))::Bool
    T === NAMES.any && return true
    T === TYPE[] && return ptype(x)                          # (what printing a type asks of every global)
    if !(x isa PObj) && ptype(x)
        T isa PTypeOf && return T.egal ? same_type(x, T.T) : types_equal(x, T.T)
        T isa PData && return (local k = kind_of(x)::PData; T === k || subtype(k, T))
        T isa PUnion && return is_a(x, T.a) || is_a(x, T.b)
        return subtype(exactly(x), T)
    end
    local t = type_of(x)::PData
    return t === T || (T isa PData && T.name === t.name && !T.free && concrete(T) ? false : subtype(t, T))
end

# ---- `===` and object ids ------------------------------------------------------------------------------------------------------

all_egal(a::Vector{Any}, b::Vector{Any})::Bool = length(a) == length(b) && (for i in eachindex(a); values_egal(a[i], b[i]) || return false; end; true)
function values_egal(@nospecialize(a), @nospecialize(b))::Bool
    a === b && return true
    if a isa PObj
        b isa PObj || return false
        return a.type === b.type && !filled(a.type.name).mutable && all_egal(a.f, b.f)
    elseif a isa PTuple
        return b isa PTuple && all_egal(a.v, b.v)
    elseif a isa PRef
        return b isa PRef && a.type === b.type && a.mem === b.mem && a.at == b.at
    elseif a isa PPtr
        return b isa PPtr && a.type === b.type && address(a) == address(b)
    elseif a isa PSvec
        return b isa PSvec && all_egal(a.v, b.v)
    elseif ptype(a)
        return ptype(b) && same_type(a, b)
    elseif a isa PVararg
        return b isa PVararg && same_type(a, b)
    elseif a isa PBits
        return b isa PBits && a.type === b.type && a.bits == b.bits && a.words == b.words
    end
    return false
end
const _object_ids = IdDict{Any,UInt}()
hash_values(xs::Vector{Any}, h::UInt)::UInt = (for x in xs; h = mix(value_hash(x), h); end; h)
function value_hash(@nospecialize(x))::UInt
    x isa Prim && return mix(prim_bits(x) % UInt, UInt(prim_code(x)))
    x isa String && return text_hash(x)
    x isa Symbol && return objectid(x)
    x isa PObj && return filled(x.type.name).mutable ? get!(fresh_id, _object_ids, x) : hash_values(x.f, x.type.id)
    x isa PTuple && return hash_values(x.v, UInt(29))
    x isa PSvec && return hash_values(x.v, UInt(37))
    x isa PPtr && return mix(address(x) % UInt, UInt(41))
    x isa PRef && return mix(value_hash(x.mem), x.at % UInt)
    x isa PBits && return (local h = mix(x.bits % UInt, x.type.id); for u in x.words; h = mix(u % UInt, h); end; h)
    x isa Nothing && return UInt(43)
    (ptype(x) || x isa PVararg) && return hash_type(x)
    x isa PIntrinsic && return UInt(47) + x.code % UInt
    x isa Undef && return UInt(53)
    x isa NoLength && return UInt(59)
    (x isa PModule || x isa PName) && return x.id
    x isa PBuiltin && return x.type.id
    return get!(fresh_id, _object_ids, x)
end

# ---- numbers as bits ----------------------------------------------------------------------------------------------------------------

prim_code(@nospecialize(x))::Int = x isa Int64 ? 8 : x isa Bool ? 1 : x isa Float64 ? 14 : x isa UInt8 ? 3 : x isa Int32 ? 6 : x isa UInt32 ? 7 : x isa UInt64 ? 9 : x isa Char ? 15 :
    x isa Int8 ? 2 : x isa Int16 ? 4 : x isa UInt16 ? 5 : x isa Int128 ? 10 : x isa UInt128 ? 11 : x isa Float16 ? 12 : x isa Float32 ? 13 : 0
function prim_bits(@nospecialize(x))::UInt128
    x isa Int64 && return (x % UInt64) % UInt128
    x isa UInt64 && return x % UInt128
    x isa Bool && return x % UInt128
    x isa UInt8 && return x % UInt128
    x isa Int32 && return (x % UInt32) % UInt128
    x isa UInt32 && return x % UInt128
    x isa Char && return reinterpret(UInt32, x) % UInt128
    x isa Float64 && return reinterpret(UInt64, x) % UInt128
    x isa Int8 && return (x % UInt8) % UInt128
    x isa Int16 && return (x % UInt16) % UInt128
    x isa UInt16 && return x % UInt128
    x isa Int128 && return x % UInt128
    x isa UInt128 && return x
    x isa PIntrinsic && return x.code % UInt128
    x isa Float16 && return reinterpret(UInt16, x) % UInt128
    x isa Float32 && return reinterpret(UInt32, x) % UInt128
    x isa PBits && return x.bits
    x isa PPtr && return address(x) % UInt64 % UInt128
    throw(ArgumentError("no bits of a number"))
end
"The same of a number no wider than 64 bits (`is_small` of its place in `PRIMS`), in one word."
is_small(c::Int)::Bool = 1 <= c <= 9 || c == 15
function small_bits(@nospecialize(x))::UInt64
    x isa Int64 && return x % UInt64
    x isa UInt64 && return x
    x isa Bool && return x % UInt64
    x isa UInt8 && return x % UInt64
    x isa Int32 && return (x % UInt32) % UInt64
    x isa UInt32 && return x % UInt64
    x isa Char && return reinterpret(UInt32, x) % UInt64
    x isa Int8 && return (x % UInt8) % UInt64
    x isa Int16 && return (x % UInt16) % UInt64
    return (x::UInt16) % UInt64
end
function of_small(c::Int, u::UInt64)
    c == 8 && return u % Int64
    c == 1 && return u & 1 == 1
    c == 3 && return u % UInt8
    c == 9 && return u
    c == 15 && return reinterpret(Char, u % UInt32)
    c == 6 && return (u % UInt32) % Int32
    c == 7 && return u % UInt32
    c == 2 && return (u % UInt8) % Int8
    c == 4 && return (u % UInt16) % Int16
    return u % UInt16
end
const WIDTHS = Int[8, 8, 8, 16, 16, 32, 32, 64, 64, 128, 128, 16, 32, 64, 32]
function of_code(c::Int, u::UInt128)
    c == 8 && return (u % UInt64) % Int64
    c == 1 && return u & 1 == 1
    c == 3 && return u % UInt8
    c == 9 && return u % UInt64
    c == 14 && return reinterpret(Float64, u % UInt64)
    c == 15 && return reinterpret(Char, u % UInt32)
    c == 6 && return (u % UInt32) % Int32
    c == 7 && return u % UInt32
    c == 2 && return (u % UInt8) % Int8
    c == 4 && return (u % UInt16) % Int16
    c == 5 && return u % UInt16
    c == 10 && return u % Int128
    c == 11 && return u
    c == 12 && return reinterpret(Float16, u % UInt16)
    return reinterpret(Float32, u % UInt32)
end
code_of(T::PData)::Int = (local n = T.name; n.prim < 0 ? (n.prim = find_code(T)) : n.prim)
find_code(T::PData)::Int = (for i in 1:15; T_.prims[i] === T && return i; end; 0)
bit_width(T::PData)::Int = (local c = code_of(T); c > 0 ? WIDTHS[c] : filled(T.name).primitive)
function of_bits(T::PData, u::UInt128)
    local c = code_of(T)
    c > 0 && return of_code(c, u)
    T.name === T_.Ptr && return pointed(T, u % Int64)
    local w = bit_width(T)
    w == 0 && throw(ArgumentError("not a primitive type: $(show_type(T))"))
    w > 128 && return of_words(T, UInt64[u % UInt64, (u >> 64) % UInt64])
    return PBits(T, w >= 128 ? u : u & ((UInt128(1) << w) - 1))
end

"How many bytes a number of `w` bits takes where it is held: a power of two up to 16, more in steps of 16 (datatype.c jl_new_primitivetype)."
bytes_of(w::Int)::Int = (local n = cld(w, 8); local a = min(nextpow(2, n), 16); cld(n, a) * a)
"The bits of a number of any width, 64 to a word, the lowest first."
function words_of(@nospecialize(x))::Vector{UInt64}
    x isa PBits && !isempty(x.words) && return x.words
    local u = prim_bits(x)
    return UInt64[u % UInt64, (u >> 64) % UInt64]
end
"The number of type `T` with these bits, cut or filled up with zeros to its width."
function of_words(T::PData, ws::Vector{UInt64})
    local w = bit_width(T); local n = max(cld(w, 64), 2)
    local v = UInt64[i <= length(ws) ? ws[i] : UInt64(0) for i in 1:n]
    local u = UInt128(v[1]) | UInt128(v[2]) << 64
    w <= 128 && return of_bits(T, u)
    w & 63 == 0 || (v[n] &= UInt64(1) << (w & 63) - UInt64(1))
    return PBits(T, u, v)
end

# ---- pointers -----------------------------------------------------------------------------------------------------------------------------

# What a program turns into a number needs an address: each thing pointed into has a range of its own, past every address of a C library
struct Pointed; from::Int; to::Int; base::Any; end
const ADDRESSES = Pointed[]
const ADDRESS_OF = IdDict{Any,Int}()
base_bytes(@nospecialize(b))::Int = b isa String ? ncodeunits(b) + 1 : b isa PMem ? b.n * mem_width(b) : b isa CMemory ? 1 << 20 : b isa Library ? 1 << 32 : 8
function address(p::PPtr)::Int
    p.base === nothing && return p.at
    p.base === LAST_PLACE.base && return LAST_PLACE.from + p.at         # (a string is found by its whole text, so a search asks once)
    local a = get(ADDRESS_OF, p.base, 0)
    if a == 0
        a = isempty(ADDRESSES) ? 1 << 50 : last(ADDRESSES).to
        length(ADDRESSES) >= MOST_ADDRESSES && forget_addresses!()
        push!(ADDRESSES, Pointed(a, (a + base_bytes(p.base) + 32) & ~15, p.base))
        ADDRESS_OF[p.base] = a
    end
    LAST_PLACE.base = p.base; LAST_PLACE.from = a
    return a + p.at
end
"The object whose address was asked last."
mutable struct Asked; base::Any; from::Int; end
const LAST_PLACE = Asked(UNDEF, 0)
"How many objects are kept for their addresses: past it, the older half is let go. (A pointer holds its object; only a number made of one does not.)"
const MOST_ADDRESSES = 100_000
function forget_addresses!()::Nothing
    for i in 1:MOST_ADDRESSES÷2; delete!(ADDRESS_OF, ADDRESSES[i].base); end
    deleteat!(ADDRESSES, 1:MOST_ADDRESSES÷2)
    return nothing
end
function pointed(T::PData, a::Int)::PPtr
    local lo, hi = 1, length(ADDRESSES)
    while lo <= hi
        local m = (lo + hi) >> 1
        local p = ADDRESSES[m]
        a < p.from ? (hi = m - 1) : a >= p.to ? (lo = m + 1) : return PPtr(T, p.base, a - p.from)
    end
    return PPtr(T, nothing, a)
end
elem_type(m::PMem) = m.type.params[2]
elem_width(@nospecialize(T))::Int = T isa PData ? (local w = bit_width(T); w > 0 ? bytes_of(w) : T === NAMES.any || !(is_bits(T) || held_inline(T)) ? 8 : size_of(T)) : T isa PUnion && isbits_union(T) ? maximum(elem_width, union_parts(T)) : 8
has_values(m::PMem)::Bool = isempty(m.b) && isempty(m.w)
mem_width(m::PMem)::Int = m.kind > 3 ? WIDTHS[m.kind] >> 3 : isempty(m.b) && m.n > 0 ? elem_width(elem_type(m)) : 1
isbits_union(u::PUnion)::Bool = (for p in union_parts(u); p isa PData && is_bits(p) || return false; end; true)
function is_bits(T::PData)::Bool
    T.bits >= 0 && return T.bits == 1
    T.bits = 0                                          # (a type that holds itself is none)
    local b = plain_bits(T)
    T.bits = b
    return b
end
function plain_bits(T::PData)::Bool
    concrete(T) || return false
    may_inline(T.name) || return false
    (T === T_.String || T === T_.Symbol || T === T_.Module || T === T_.svec || T.name === T_.Memory || T === KINDS.DataType || T === KINDS.Union || T === KINDS.UnionAll) && return false
    T.name.primitive > 0 && return true
    for t in field_types(T); (t isa PData ? is_bits(t) : t isa PUnion && isbits_union(t)) || return false; end
    return true
end
"Julia's `isbitstype`: plain bits with no union inside, whose kind is no bits of its value."
all_bits(T::PData)::Bool = is_bits(T) && all(t -> t isa PData && all_bits(t), T.name.primitive > 0 ? NO_VALUES : field_types(T))
"Whether an immutable type's values may lie inside what holds them (`jl_typename_t.mayinlinealloc`). Julia decides it once, as the type is defined
(builtins.c `jl_f__typebody`): not where a field or the supertype can refer to the type itself, and not for some of its own types (jltypes.c)."
function may_inline(n::PName)::Bool
    get!(MAY_INLINE, n.id) do
        filled(n)
        (n.abstract || n.mutable) && return false
        (n === NAMES.Tuple || n === NAMES.NamedTuple || n.primitive > 0) && return true
        n.mod === ROOT.Core && n.name in (:Union, :UnionAll, :Intersect, :TypeEq, :TypeEgal, :TypeofVararg, :GlobalRef, :DebugInfo) && return false
        isempty(n.types) || !refers_to(n.super, n, false, true) || return false
        return !any(t -> refers_to(t, n, true, true), n.types)
    end
end
const MAY_INLINE = Dict{UInt,Bool}()
"builtins.c `references_name`: whether a field of type `x` may refer to the type named `n`, which has no layout yet."
function refers_to(@nospecialize(x), n::PName, layout::Bool, free::Bool)::Bool
    free && !has_free(x) && (free = false)
    while x isa PAll
        (refers_to(x.var.lb, n, false, free) || refers_to(x.var.ub, n, false, free)) && return true
        x = x.body
    end
    x isa PUnion && return refers_to(x.a, n, layout, free) || refers_to(x.b, n, layout, free)
    x isa PVararg && return refers_to(x.T, n, layout, free) || refers_to(x.N, n, layout, free)
    x isa PTypeOf && return refers_to(x.T, n, true, free)    # (`Type` is abstract: it has no layout)
    x isa PData || return false
    layout && x.name === n && return true
    layout = x.name === n || x.name === T_.Memory || !one_layout(x.name)
    layout || (layout = free && any(t -> !(t isa PVar) && has_free(t), x.name.types))
    return any(t -> refers_to(t, n, layout, free), x.params)
end
"jltypes.c `jl_has_fixed_layout`, of a type's wrapper: whether its values lie the same way whatever its parameters are."
one_layout(n::PName)::Bool = (filled(n); n.primitive > 0 || !(n.abstract || n === NAMES.Tuple || n === NAMES.NamedTuple) && !any(t -> by_parameters(t, nothing), n.types))
"jltypes.c `layout_uses_free_typevars`."
function by_parameters(@nospecialize(x), bound::Union{Nothing,Bound})::Bool
    x isa PVar && return !bound_in(x, bound)
    x isa PAll && return by_parameters(x.body, Bound(x.var, bound))
    x isa PUnion && return by_parameters(x.a, bound) || by_parameters(x.b, bound)
    x isa PVararg && return by_parameters(x.N, bound) || by_parameters(x.T, bound)
    x isa PData && !concrete(x) && may_inline(x.name) && !one_layout(x.name) || return false
    x.name === NAMES.Tuple && return true
    return any(t -> by_parameters(t, bound), x.name === NAMES.NamedTuple ? x.params : field_types(x))
end
"Whether a value of this type is plain bits where it is held."
bits_inside(@nospecialize(t))::Bool = t isa PData ? is_bits(t) : t isa PUnion && isbits_union(t)
"Whether a value of this type lies inside what holds it, though it refers to others."
held_inline(@nospecialize(t))::Bool = t isa PData && !is_bits(t) && concrete(t) && may_inline(t.name) && all_set(t) &&
    !(t === T_.String || t === T_.Symbol || t === T_.Module || t === T_.svec || t.name === T_.Memory || t === KINDS.DataType || t === KINDS.Union || t === KINDS.UnionAll)
"Whether every field of a value is set as it is made: one that may not be is kept by reference (datatype.c jl_datatype_isinlinealloc)."
all_set(T::PData)::Bool = T.name === NAMES.Tuple || T.name === NAMES.NamedTuple || T.name.ninit >= length(T.name.types)
"How many references a value of this type holds, those of the values inside it among them."
references(T::PData)::Int = (local n = 0; for t in field_types(T); bits_inside(t) || (n += held_inline(t) ? references(t::PData) : 1); end; n)
"Whether a field of this type has a byte after it, which says of which type of a union its value is."
has_tag(@nospecialize(t))::Bool = t isa PUnion && isbits_union(t)
function size_of(T::PData)::Int       # with C's padding (datatype.c jl_compute_field_offsets)
    local w = bit_width(T)
    w > 0 && return bytes_of(w)
    local at = 0; local al = 1
    for t in field_types(T)
        local s = elem_width(t); local a = align_of(t)
        al = max(al, a)
        at = (at + a - 1) ÷ a * a + s + has_tag(t)
    end
    return (at + al - 1) ÷ al * al
end
align_of(@nospecialize(t))::Int = t isa PData ? (local w = bit_width(t); w > 0 ? min(nextpow(2, cld(w, 8)), 16) : is_bits(t) || held_inline(t) ? maximum(align_of, field_types(t); init = 1) : 8) : t isa PUnion && isbits_union(t) ? maximum(align_of, union_parts(t)) : 8

const LAYOUTS = Dict{UInt,PMem}()
has_layout(x::PData)::Bool = concrete(x) || x.name === T_.Memory || one_layout(x.name)
"What `DataType.layout` points at (julia.h jl_datatype_layout_t): the header, then each field's size and place, in 32 bits each."
function layout_of(T::PData)::PMem
    get!(LAYOUTS, T.id) do
        local u8, u16, u32 = UInt8[], x -> reinterpret(UInt8, UInt16[x]), x -> reinterpret(UInt8, UInt32[x])
        local array = T.name === T_.Memory || T.name === T_.MemoryRef
        local E = array ? T.params[2] : T
        local inline = E isa PData && is_bits(E); local union = E isa PUnion && isbits_union(E)
        local ts = array || T.name.primitive > 0 || T === T_.String || T === T_.Symbol || T === T_.Module || T === T_.svec ? Any[] : field_types(T)
        local size, align = array ? (elem_width(E), align_of(E)) : (T === T_.String || T === T_.Symbol || T === T_.svec || T === T_.Module ? 8 : size_of(T), maximum(align_of, ts; init = isempty(ts) && T.name.primitive > 0 ? align_of(T) : 1))
        local boxed = isempty(ts) ? 0 : references(T)
        local filled_ = sum(t -> elem_width(t) + has_tag(t), ts; init = 0)
        local padding = !isempty(ts) && (filled_ < size || any(t -> t isa PData && is_bits(t) && layout_of(t).b[17+2] & 0x01 == 0x01, ts))
        local flags = (padding ? 1 : 0) | 2 << 1 | (array ? (inline ? 0 : union ? 2 : 1) << 3 : 0) | (is_bits(T) && !padding ? 1 << 7 : 0)
        append!(u8, u32(size)); append!(u8, u32(length(ts))); append!(u8, u32(array ? 1 : boxed)); append!(u8, u32(0xffffffff)); append!(u8, u16(align)); append!(u8, u16(flags))
        for (i, t) in enumerate(ts)
            append!(u8, u32(elem_width(t) << 1 | (bits_inside(t) || held_inline(t) ? 0 : 1)))
            append!(u8, u32(offset_of(T, i)))
        end
        PMem(T_.MemoryUInt8, length(u8), u8, Any[])
    end
end
"How numbers of this type are kept in a memory: 1 to 3 as bytes, more as words, 0 as values."
stored_kind(@nospecialize(T))::Int = T isa PData ? (local k = code_of(T); k == 10 || k == 11 || k == 12 ? 0 : k) : 0
function new_mem(type::PData, n::Int)::PMem
    n < 0 && throw(ArgumentError("invalid GenericMemory size: the number of elements is either negative or too large for system address width"))
    local T = type.params[2]
    local k = stored_kind(T)
    k > 0 && n > 0 && return k <= 3 ? PMem(type, n, zeros(UInt8, n), NO_WORDS, k, NO_VALUES, nothing) : PMem(type, n, NO_BYTES, zeros(UInt64, n), k, NO_VALUES, nothing)
    local v = Vector{Any}(undef, n)
    fill!(v, T isa PData && is_bits(T) ? zero_of(T) : UNDEF)
    return PMem(type, n, NO_BYTES, v)
end
@inline word_value(k::Int, u::UInt64) = k == 8 ? u % Int64 : k == 14 ? reinterpret(Float64, u) : k == 9 ? u : of_code(k, u % UInt128)
@inline word_of(@nospecialize(x))::UInt64 = x isa Int64 ? x % UInt64 : x isa Float64 ? reinterpret(UInt64, x) : x isa UInt64 ? x : prim_bits(x) % UInt64
function zero_of(T::PData)
    bit_width(T) > 0 && return of_bits(T, UInt128(0))
    T.name === NAMES.Tuple && return PTuple(Any[zero_of(t::PData) for t in T.params], T)
    T.instance === nothing || return T.instance
    T === T_.Nothing && return nothing
    T.name === T_.Ptr && return PPtr(T, nothing, 0)
    return PObj(T, Any[t isa PData ? zero_of(t) : zero_of(first(union_parts(t))::PData) for t in field_types(T)])
end
@inline function mem_get(m::PMem, i::Int)       # i from 0
    local k = m.kind
    k > 3 && return word_value(k, m.w[i + 1])
    k > 0 && return k == 3 ? m.b[i + 1] : k == 2 ? m.b[i + 1] % Int8 : m.b[i + 1] != 0x00
    return m.v[i + 1]
end
@inline function mem_set!(m::PMem, i::Int, @nospecialize(x))::Nothing
    if m.kind > 3; m.w[i + 1] = word_of(x)
    elseif m.kind == 0; m.v[i + 1] = x
    else; m.b[i + 1] = x isa UInt8 ? x : x isa Bool ? UInt8(x) : (x::Int8) % UInt8; end
    return nothing
end

function get_byte(@nospecialize(b), at::Int)::UInt8
    if b isa String
        return at < ncodeunits(b) ? codeunit(b, at + 1) : 0x00
    elseif b isa PMem
        isempty(b.b) || return b.b[at + 1]
        local w = mem_width(b)
        b.kind > 3 && return (b.w[at ÷ w + 1] >> (8(at % w))) % UInt8
        return byte_of(b.v[at ÷ w + 1], at % w, elem_type(b))
    elseif b isa Symbol
        return get_byte(String(b), at)
    elseif b isa PObj                                          # a Ref, a struct passed by its address
        return byte_of(b, at, b.type)
    elseif b isa CMemory
        return unsafe_load(Ptr{UInt8}(b.p), at + 1)
    elseif b isa Library
        return peek(b, at, 1) % UInt8
    elseif is_prim(b) || b isa PTuple                          # a value in a Ref{Any}, read where it lies
        return byte_of(b, at, type_of(b))
    end
    err(:ErrorException, "a pointer into nothing was read")
end
function byte_of(@nospecialize(x), at::Int, @nospecialize(T))::UInt8
    x isa PBits && !isempty(x.words) && return at >> 3 < length(x.words) ? (x.words[at >> 3 + 1] >> (8(at & 7))) % UInt8 : 0x00
    (x isa Prim || x isa PBits || x isa PPtr || x isa PIntrinsic) && return (prim_bits(x) >> (8at)) % UInt8
    local off = 0
    local fs = x isa PTuple ? x.v : (x::PObj).f
    local ts = field_types(type_of(x)::PData)
    for i in 1:min(length(ts), length(fs))
        local t, y = ts[i], fs[i]
        local a, s = align_of(t), elem_width(t)
        off = (off + a - 1) ÷ a * a
        off <= at < off + s && return byte_of(y, at - off, t)
        at == off + s && has_tag(t) && return ((findfirst(p -> type_of(y) === p, union_parts(t))::Int) - 1) % UInt8
        off += s + has_tag(t)
    end
    return 0x00
end
function set_byte!(@nospecialize(b), at::Int, u::UInt8)::Nothing
    if b isa String
        at < ncodeunits(b) || return nothing                   # the zero byte C ends a text with, which this one has none of
        GC.@preserve b unsafe_store!(pointer(b), u, at + 1)
    elseif b isa PMem
        isempty(b.b) || (b.b[at + 1] = u; return nothing)
        local w = mem_width(b)
        if b.kind > 3
            local s = 8(at % w)
            b.w[at ÷ w + 1] = b.w[at ÷ w + 1] & ~(UInt64(0xff) << s) | UInt64(u) << s
            return nothing
        end
        b.v[at ÷ w + 1] = with_byte(b.v[at ÷ w + 1], at % w, u)
    elseif b isa PObj
        local off = 0
        for (i, t) in enumerate(field_types(b.type))
            local a, s = align_of(t), elem_width(t)
            off = (off + a - 1) ÷ a * a
            off <= at < off + s && (b.f[i] = with_byte(b.f[i], at - off, u); return nothing)
            off += s + has_tag(t)
        end
    elseif b isa Library
        poke(b, at, UInt128(u), 1)
    else
        err(:ErrorException, "a pointer into nothing was written")
    end
    return nothing
end
function with_byte(@nospecialize(x), at::Int, u::UInt8)
    if !(x isa Prim || x isa PBits || x isa PPtr)
        local T = type_of(x)::PData
        is_bits(T) || err(:ErrorException, "a byte of a reference was written")
        local bytes = UInt8[byte_of(x, k, T) for k in 0:elem_width(T)-1]
        bytes[at + 1] = u
        return from_bytes(bytes, 0, T)
    end
    if x isa PBits && !isempty(x.words)
        local ws = copy(x.words); local s = 8(at & 7)
        at >> 3 < length(ws) && (ws[at >> 3 + 1] = ws[at >> 3 + 1] & ~(UInt64(0xff) << s) | UInt64(u) << s)
        return of_words(x.type, ws)
    end
    return of_bits(type_of(x)::PData, prim_bits(x) & ~(UInt128(0xff) << (8at)) | UInt128(u) << (8at))
end
function load(p::PPtr, T::PData, i::Int)       # i from 0, in elements
    local b = p.base
    if b isa PMem && isempty(b.b) && b.n > 0
        local w = mem_width(b); local at = p.at + i * elem_width(T)
        at % w == 0 && (elem_type(b) === T || !is_bits(T)) && return mem_get(b, at ÷ w)
        b.kind > 3 && at % w == 0 && elem_width(T) == w && stored_kind(T) > 3 && return word_value(stored_kind(T), b.w[at ÷ w + 1])
    elseif b isa Library
        return take(b, p.at + i * elem_width(T), T)
    elseif b isa PSvec                                         # (a length, then the values)
        return b.v[(p.at + 8i) ÷ 8]
    elseif b isa PObj && p.at == 0 && i == 0 && T.name === T_.Ptr && length(b.f) == 1 && !is_bits(field_types(b.type)[1])
        return b.f[1] isa Undef ? PPtr(T, nothing, 0) : PPtr(T, b.f[1], 0)      # (the slot of a Ref{Any} holds an address, also of a pointer)
    elseif b isa PObj && p.at == 0 && i == 0 && length(b.f) == 1 && type_of(b.f[1]) === T
        return b.f[1]
    end
    local w = elem_width(T)
    w == 1 && return of_bits(T, UInt128(get_byte(b, p.at + i)))
    return from_bytes(UInt8[get_byte(b, p.at + i * w + k) for k in 0:w-1], 0, T)
end
"The value of type `T` whose bytes start at `from`."
function from_bytes(bytes::Vector{UInt8}, from::Int, T::PData)
    local w = bit_width(T)
    if w > 0
        if w > 128
            local ws = zeros(UInt64, cld(w, 64))
            for k in 0:cld(w, 8)-1; ws[k >> 3 + 1] |= UInt64(bytes[from + k + 1]) << (8(k & 7)); end
            return of_words(T, ws)
        end
        local u = UInt128(0)
        for k in 0:cld(w, 8)-1; u |= UInt128(bytes[from + k + 1]) << (8k); end
        return of_bits(T, u)
    end
    local at = 0; local vs = Any[]
    for t in field_types(T)
        local a = align_of(t); at = (at + a - 1) ÷ a * a
        local s = elem_width(t)
        push!(vs, from_bytes(bytes, from + at, (has_tag(t) ? union_parts(t)[bytes[from+at+s+1]+1] : t)::PData)); at += s + has_tag(t)
    end
    return T.name === NAMES.Tuple ? PTuple(vs, T) : T.instance === nothing ? PObj(T, vs) : T.instance
end
function store!(p::PPtr, T::PData, @nospecialize(x), i::Int)::Nothing
    local b = p.base
    local w = elem_width(T)
    if b isa PMem && isempty(b.b) && b.n > 0
        local mw = mem_width(b); local at = p.at + i * w
        at % mw == 0 && (elem_type(b) === T || !is_bits(T)) && (mem_set!(b, at ÷ mw, x); return nothing)
        b.kind > 3 && at % mw == 0 && w == mw && stored_kind(T) > 3 && (b.w[at ÷ mw + 1] = word_of(x); return nothing)
    elseif b isa PObj && p.at == 0 && i == 0 && length(b.f) == 1 && (b.f[1] isa Undef || type_of(b.f[1]) === T)
        b.f[1] = x
        return nothing
    elseif b isa Library
        return put_c(Crossing(b), p.at + i * w, x, T)
    end
    for k in 0:w-1; set_byte!(b, p.at + i * w + k, byte_of(x, k, T)); end
    return nothing
end

# ---- fields ------------------------------------------------------------------------------------------------------------------------------------

function field_at(T::PData, @nospecialize(name))::Int
    name isa Int && return name
    name isa Symbol || type_error(:getfield, T_.Symbol, name)
    if T.name === NAMES.Tuple; return 0; end
    local ns = T.name === NAMES.NamedTuple ? field_names(T) : filled(T.name).names
    for i in eachindex(ns); ns[i] === name && return i; end
    return 0
end
bounds(@nospecialize(x), @nospecialize(i)) = err(:BoundsError, x, i)
no_field(@nospecialize(x), name) = err(:FieldError, type_of(x), name)
undef_ref() = err(:UndefRefError)
"A field not set: a `GlobalRef`'s binding, which is looked up when it is asked for, or none."
function late_field(x::PObj, i::Int)
    x.type === T_.GlobalRef && i == 3 || undef_ref()
    return x.f[3] = binding(x.f[1]::PModule, x.f[2]::Symbol)
end
function get_field(@nospecialize(x), @nospecialize(name))
    if x isa PObj
        local i = name isa Int ? name : field_at(x.type, name)
        1 <= i <= length(x.f) || (name isa Symbol ? no_field(x, name) : bounds(x, name))
        local v = x.f[i]
        v isa Undef && return late_field(x, i)
        return v
    elseif x isa PTuple
        name isa Int || err(:FieldError, type_of(x), name)
        1 <= name <= length(x.v) || bounds(x, name)
        return x.v[name]
    end
    local n = name isa Int ? (local ns = field_names(type_of(x)::PData); 1 <= name <= length(ns) ? ns[name] : bounds(x, name)) : name::Symbol
    local v = record_field(x, n)
    v isa Undef && (n in field_names(type_of(x)::PData) ? undef_ref() : no_field(x, n))
    return v
end
# the fields of what the page holds as records of its own
function record_field(@nospecialize(x), n::Symbol)
    if x isa PRef
        n === :mem && return x.mem
        n === :ptr_or_offset && return PPtr(T_.PtrNothing, x.mem, x.at * mem_width(x.mem))
    elseif x isa PMem
        n === :length && return x.n
        n === :ptr && return PPtr(T_.PtrNothing, x, 0)
    elseif x isa PData
        n === :name && return x.name
        n === :parameters && return PSvec(copy(x.params))
        n === :super && return super_of(x)
        n === :types && return PSvec(Any[t for t in field_types(x)])
        n === :instance && return instance_of(x)
        n === :hash && return hash_type(x) % Int32
        n === :flags && return type_flags(x)
        n === :layout && return PPtr(T_.PtrNothing, has_layout(x) ? layout_of(x) : nothing, 0)
    elseif x isa PName
        n === :name && return x.name
        n === :module && return x.mod
        n === :names && return PSvec(Any[n for n in filled(x).names])
        n === :wrapper && return x.wrapper
        n === :singletonname && return x.singleton === nothing ? x.name : x.singleton
        n === :n_uninitialized && return Int32(length(filled(x).types) - x.ninit)
        n === :flags && return UInt8((filled(x).abstract ? 1 : 0) | (x.mutable ? 2 : 0) | (x.abstract || x.mutable ? 0 : 4))
        n === :atomicfields && return field_bits(filled(x), x.atomics)
        n === :constfields && return field_bits(filled(x), x.consts)
        n === :max_methods && return UInt8(filled(x).marks & 0xff)
        n === :constprop_heuristic && return UInt8(filled(x).marks >> 8 & 0xff)
        n === :concrete_only && return filled(x).marks >> 16 != 0
        n === :max_args && return Int32(0)
        n === :hash && return (x.id % Int64)
    elseif x isa PUnion
        n === :a && return x.a
        n === :b && return x.b
    elseif x isa PAll
        n === :var && return x.var
        n === :body && return x.body
    elseif x isa PVar
        n === :name && return x.name
        n === :lb && return x.lb
        n === :ub && return x.ub
    elseif x isa PVararg
        n === :T && return x.T
        n === :N && return x.N isa NoLength ? UNDEF : x.N
    elseif x isa PTypeOf
        n === :T && return x.T
    elseif x isa PModule
        return global_value(x, n)
    elseif x isa PBinding
        n === :globalref && return PObj(T_.GlobalRef, Any[x.mod, x.name, x])
        n === :flags && return UInt8((x.exported ? 1 : 0) | (x.public ? 2 : 0))
        n === :value && return binding_value(x)
        n === :partitions && return partition(x, now())
    elseif x isa PMethod
        n === :name && return x.name
        n === :module && return x.mod
        n === :sig && return x.sig
        n === :nargs && return Int32(x.nargs)
        n === :isva && return x.isva
        n === :file && return x.file
        n === :line && return Int32(x.line)
        n === :slot_syms && return string(join(code_of_method(x).names, '\0'), '\0')
        n === :primary_world && return UInt64(1)
        n === :nkw && return Int32(fact(x, F_NKW))
        n === :nospecialize && return Int32(fact(x, F_NOSPECIALIZE))
        n === :nospecializeinfer && return x.facts.v[F_NOSPECIALIZEINFER]
        n === :constprop && return UInt8(fact(x, F_CONSTPROP))
        n === :purity && return UInt16(fact(x, F_PURITY))
        n === :max_varargs && return UInt8(fact(x, F_VARARGS))
        n === :called && return Int32(fact(x, F_CALLED))
        n === :did_scan_source && return made_here(x) ? 0x02 : 0x03          # (without its first bit, inference asks for jl_scan_method_source_now)
        n === :is_for_opaque_closure && return false
        n === :dispatch_status && return 0x01
        n === :source && x.generator !== nothing && only_generated(x) && return UNDEF
        n === :source && return x.facts.v[F_SLOTS]::String   # (its slots' flags, which is what is asked of the string itself; its code, by jl_uncompress_ir)
        n === :debuginfo && return lines_of(x)
        n === :recursion_relation && return (local r = x.facts.v[F_RECURSION]; r === nothing ? UNDEF : r)
        n === :generator && return x.generator === nothing ? UNDEF : x.generator
        n === :interferences && return new_mem(T_.MemoryAny, 0)
        n === :external_mt && return x.external === nothing ? UNDEF : x.external
    end
    return UNDEF
end
const MUTATION_FREE, IDENTITY_FREE = 0x0100, 0x0200
"A bit for each field, as the C runtime keeps them, or no memory where none is marked."
function field_bits(n::PName, marked::Vector{Int})::PPtr
    isempty(marked) && return PPtr(T_.PtrNothing, nothing, 0)
    local m = new_mem(T_.MemoryUInt8, 4 * cld(length(n.types), 32))
    for i in marked; m.b[(i-1)>>3+1] |= 0x01 << ((i - 1) & 7); end
    return PPtr(T_.PtrNothing, m, 0)
end
"A type's flags (julia.h jl_datatype_t: hasfreetypevars, isconcretetype, isdispatchtuple, isbitstype, has_concrete_subtype, isprimitivetype, ismutationfree, isidentityfree)."
function type_flags(x::PData)::UInt16
    x.flags >= 0 && return UInt16(x.flags)
    local n = filled(x.name); local whole = concrete(x)
    local out = UInt16((x.free ? 1 : 0) | (whole ? 2 : 0) | (all_bits(x) ? 8 : 0) | (n.primitive != 0 ? 0x0080 : 0))
    x.name === NAMES.Tuple && all(dispatched, x.params) && (out |= 0x0004)
    x.name === NAMES.Tuple && !all(p -> p !== BOTTOM && (p isa PVararg ? p.T !== BOTTOM : ptype(p) || p isa PVar), x.params) || (out |= 0x0020)
    # (what a type that holds itself reads of itself: that there can be one, as Julia starts from (julia/src/datatype.c jl_compute_field_offsets). A
    # GlobalRef holds a Binding, which holds a GlobalRef, and the first asked of is not to make the other one impossible)
    x.flags = Int(out)
    if x === T_.String || x === T_.Symbol || x === T_.Module
        out |= MUTATION_FREE | IDENTITY_FREE
    elseif x === T_.svec
        out |= IDENTITY_FREE
    elseif x === KINDS.DataType || x === KINDS.Union || x === KINDS.UnionAll || x === T_.TypeName || x === KINDS.TypeEgal || x === KINDS.TypeEq || x.name === T_.Ptr && whole
        out |= MUTATION_FREE
    elseif whole && x.name !== T_.Memory
        local ts = n.primitive != 0 ? Any[] : field_types(x)
        local mutation, identity = true, !n.mutable
        for (i, t) in enumerate(ts)
            mutation &= (!n.mutable || i in n.consts) && free_of(t, MUTATION_FREE)
            identity &= free_of(t, IDENTITY_FREE)
            i <= n.ninit && (t === BOTTOM || t isa PData && type_flags(t) & 0x0020 == 0) && (out &= ~0x0020)
        end
        n.mutable && isempty(ts) && x === T_.Task && (mutation = false)
        out |= (mutation ? MUTATION_FREE : 0x0000) | (identity ? IDENTITY_FREE : 0x0000)
    end
    x.flags = Int(out)
    return out
end
dispatched(@nospecialize(p))::Bool = p isa PTypeOf ? p.egal || p.T isa PBottomType : p isa PData && !is_kind(p) && concrete(p)
free_of(@nospecialize(t), what::UInt16)::Bool = (t = unwrap_all(t); t isa PUnion ? free_of(t.a, what) && free_of(t.b, what) : t isa PData && type_flags(t) & what != 0)
function field_defined(@nospecialize(x), @nospecialize(name))::Bool
    if x isa PObj
        local i = name isa Int ? name : field_at(x.type, name)
        return 1 <= i <= length(x.f) && (!(x.f[i] isa Undef) || x.type === T_.GlobalRef)
    elseif x isa PTuple
        return name isa Int && 1 <= name <= length(x.v)
    end
    x isa PModule && return global_defined(x, name::Symbol)
    x isa PVararg && name === :N && return !(x.N isa NoLength)
    x isa PData && name === :instance && return !(instance_of(x) isa Undef)
    if name isa Int
        local ns = field_names(type_of(x)::PData)
        1 <= name <= length(ns) || return false
        name = ns[name]
        x isa PData && name === :instance && return !(instance_of(x) isa Undef)
    end
    return !(record_field(x, name::Symbol) isa Undef)
end
function set_field!(@nospecialize(x), @nospecialize(name), @nospecialize(v))
    x isa PMethod && name === :recursion_relation && return (x.facts = PSvec(copy(x.facts.v)); x.facts.v[F_RECURSION] = v)       # (alike methods share their facts)
    x isa PObj || err(:ErrorException, "setfield!: immutable struct of type $(show_type(type_of(x))) cannot be changed")
    filled(x.type.name).mutable || err(:ErrorException, "setfield!: immutable struct of type $(x.type.name.name) cannot be changed")
    local i = name isa Int ? name : field_at(x.type, name)
    1 <= i <= length(x.f) || (name isa Symbol ? no_field(x, name) : bounds(x, name))
    local T = field_types(x.type)[i]
    i in x.type.name.consts && err(:ErrorException, "setfield!: const field .$(field_names(x.type)[i]) of type $(x.type.name.name) cannot be changed")
    is_a(v, T) || type_error(:setfield!, T, v)
    x.f[i] = v
    return v
end
type_error(f::Symbol, @nospecialize(T), @nospecialize(v)) = err(:TypeError, f, "", T, v)

function instance_of(T::PData)
    T === KINDS.TypeofBottom && return BOTTOM
    T.instance === nothing || return T.instance
    T === T_.Nothing && return nothing
    concrete(T) && T.name !== T_.Memory && may_inline(T.name) && T.name.primitive == 0 && !(T === T_.String || T === T_.Symbol || T === T_.Module || T === T_.svec) || return UNDEF
    local fs = Any[]                                         # (the one value of a type whose fields' types have one value each)
    for t in field_types(T)
        t isa PData || return UNDEF
        local f = instance_of(t)
        f isa Undef && return UNDEF
        push!(fs, f)
    end
    return T.instance = T.name === NAMES.Tuple ? PTuple(fs, T) : PObj(T, fs)
end
"`new(T, args...)` (`jl_new_structv`)."
function new_object(@nospecialize(T), args::Vector{Any})
    T isa PData && concrete(T) || type_error(:new, KINDS.DataType, T)
    local d = T::PData
    d.name === NAMES.Tuple && return PTuple(args, d)
    local ts = field_types(d)
    length(args) > length(ts) && err(:ErrorException, "invalid struct allocation")
    for i in eachindex(args)
        is_a(args[i], ts[i]) || type_error(:new, ts[i], args[i])
    end
    isempty(ts) && !d.name.mutable && return instance_of(d)
    if d.name === T_.MemoryRef
        err(:ErrorException, "a MemoryRef is made by memoryrefnew")
    end
    local f = Vector{Any}(undef, length(ts))
    for i in eachindex(ts)
        f[i] = i <= length(args) ? args[i] : ts[i] isa PData && is_bits(ts[i]) ? zero_of(ts[i]) : UNDEF
    end
    return PObj(d, f)
end

