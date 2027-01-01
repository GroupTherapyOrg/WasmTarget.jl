# The image: Julia's own types, methods and values in one array of bytes, each record read when something first asks for it. It is to the
# page what the system image is to Julia (julia/src/staticdata.c), written by build/write.jl and packed by build/pack.jl.
#
# A reference is a number whose two low bits say what it is: a record, a symbol, a small integer, or one of the few values below.

const IMAGE_FORMAT = 10
const R_STRING, R_PRIM, R_BITS, R_PTR, R_VAR, R_DATA, R_UNION, R_ALL, R_VARARG, R_TYPEOF, R_TUPLE, R_SVEC, R_OBJ, R_MEM, R_REF, R_MODULE, R_BINDING, R_METHOD,
    R_NAME, R_INTRINSIC, R_BUILTIN, R_INSTANCE, R_BYTES, R_NUMBERS, R_SPEC, R_THERE = 1:26

mutable struct Image
    bytes::Vector{UInt8}
    records::Vector{Int32}         # where each record is,
    symbols::Vector{Int32}         # and each symbol
    shapes::Vector{Int}            # which fields the operations of each shape have
    objects::Vector{Any}           # those read
    names::Vector{Symbol}
    named::Vector{Bool}
    # a package's (src/package.jl): its records come after as many of the page's image, and `uses` are the packages' images it names records of
    before::Int
    uses::Vector{Image}
    specs::Dict{Int,Int}           # where the compiled code of its methods is, by the method's record (src/compiled.jl)
end
Image() = Image(UInt8[], Int32[], Int32[], Int[], Any[], Symbol[], Bool[], 0, Image[], Dict{Int,Int}())
"The page's own."
const IMAGE = Image()
"The record that holds the rest of another."
struct AtImage <: Lazy; from::Image; record::Int; end
place(p::Image, i::Int)::Int = Int(p.records[i-p.before])

mutable struct Reader; at::Int; const from::Image; end
Reader(l::AtImage) = Reader(place(l.from, l.record), l.from)
function number!(r::Reader)::UInt64
    local x, shift, b = UInt64(0), 0, r.from.bytes
    while true
        local u = b[r.at += 1]
        x |= UInt64(u & 0x7f) << shift
        u < 0x80 && return x
        shift += 7
    end
end
int!(r::Reader)::Int = (local x = number!(r); (x >> 1) % Int ⊻ -((x & 1) % Int))
function long!(r::Reader)::UInt128
    local x = UInt128(0)
    for k in 0:15; x |= UInt128(r.from.bytes[r.at += 1]) << (8k); end
    return x
end
word!(r::Reader)::UInt = (local x = UInt(0); for k in 0:7; x |= UInt(r.from.bytes[r.at += 1]) << (8k); end; x)
function symbol(p::Image, i::Int)::Symbol
    p.named[i] && return p.names[i]
    local r = Reader(Int(p.symbols[i]), p)
    local n = Int(number!(r))
    p.named[i] = true
    return p.names[i] = Symbol(String(p.bytes[r.at+1:r.at+n]))
end
symbol!(r::Reader)::Symbol = symbol(r.from, Int(number!(r)))
function value!(r::Reader)
    local x = number!(r)
    local tag, i = x & 3, (x >> 2) % Int
    tag == 0 && return record(r.from, i)
    tag == 1 && return symbol(r.from, i)
    tag == 2 && return (i >> 1) ⊻ -(i & 1)
    return i == 0 ? nothing : i == 1 ? true : i == 2 ? false : i == 3 ? UNDEF : i == 4 ? BOTTOM : i == 5 ? NOLENGTH : i == 6 ? GONE : err(:ErrorException, string("a damaged image: a value ", i))
end
function values!(r::Reader)::Vector{Any}
    local out = Vector{Any}(undef, Int(number!(r)))
    for i in eachindex(out); out[i] = value!(r); end
    return out
end

function record(p::Image, i::Int)
    i <= p.before && return record(IMAGE, i)
    i -= p.before
    isassigned(p.objects, i) && return p.objects[i]
    local r = Reader(Int(p.records[i]), p)
    local kind = Int(number!(r))
    local x = kind == R_OBJ ? read_object!(r, i) : kind == R_MEM || kind == R_BYTES || kind == R_NUMBERS ? read_memory!(r, i, kind) : kind == R_NAME ? read_name!(r, i) :
        kind == R_MODULE ? read_module!(r, i) : kind == R_TUPLE ? read_tuple!(r, i) : kind == R_SVEC ? read_svec!(r, i) : read_plain!(r, kind)
    # what it holds may have led back to it: then it has been read already, and is that one
    isassigned(p.objects, i) && return p.objects[i]
    p.objects[i] = x
    x isa PMethod && !isempty(p.specs) && (local k = get(p.specs, i, 0); k > 0 && (x.specs = AtImage(p, k)))
    return x
end
function own_id!(r::Reader, @nospecialize(x))::Nothing
    r.from.bytes[r.at += 1] == 0x00 || (_object_ids[x] = word!(r))
    return nothing
end
function read_object!(r::Reader, i::Int)::PObj
    local t = value!(r)::PData
    local n = Int(number!(r))
    local x = PObj(t, Vector{Any}(undef, n))
    r.from.objects[i] = x
    own_id!(r, x)
    for k in 1:n; x.f[k] = value!(r); end
    return x
end
function read_memory!(r::Reader, i::Int, kind::Int)::PMem
    local t = value!(r)::PData
    local n = Int(number!(r))
    local m = new_mem(t, n)
    r.from.objects[i] = m
    own_id!(r, m)
    if kind == R_BYTES
        copyto!(m.b, 1, r.from.bytes, r.at + 1, n)
    elseif kind == R_NUMBERS
        local T = t.params[2]::PData; local c = code_of(T); local w = elem_width(T)
        for k in 1:n
            if m.kind > 3
                local u = UInt64(0)
                for j in 0:w-1; u |= UInt64(r.from.bytes[r.at += 1]) << (8j); end
                m.w[k] = u
                continue
            end
            local x = UInt128(0)
            for j in 0:w-1; x |= UInt128(r.from.bytes[r.at += 1]) << (8j); end
            mem_set!(m, k - 1, of_code(c, x))
        end
    else
        local k = 0
        while k < n                                          # runs of the same value, most of a table being empty
            local times = Int(number!(r)); local v = value!(r)
            for _ in 1:times; mem_set!(m, k, v); k += 1; end
        end
    end
    return m
end
function read_tuple!(r::Reader, i::Int)::PTuple
    local n = Int(number!(r))
    local x = PTuple(Vector{Any}(undef, n), nothing)
    r.from.objects[i] = x
    for k in 1:n; x.v[k] = value!(r); end
    return x
end
function read_svec!(r::Reader, i::Int)::PSvec
    local x = PSvec(Vector{Any}(undef, Int(number!(r))))
    r.from.objects[i] = x
    for k in eachindex(x.v); x.v[k] = value!(r); end
    return x
end
function read_plain!(r::Reader, kind::Int)
    if kind == R_STRING
        local n = Int(number!(r))
        return String(r.from.bytes[r.at+1:r.at+n])
    elseif kind == R_PRIM
        local c = Int(number!(r))
        return of_code(c, long!(r))
    elseif kind == R_BITS
        local t = value!(r)::PData
        return PBits(t, long!(r))
    elseif kind == R_PTR
        local t = value!(r)::PData; local base = value!(r)
        return PPtr(t, base, int!(r))
    elseif kind == R_VAR
        local n = symbol!(r); local lb = value!(r)
        return PVar(n, lb, value!(r))
    elseif kind == R_DATA
        local n = value!(r)::PName
        local d = make_type(n, values!(r))
        local c = Int(number!(r))
        c == 0 || d.instance isa PBuiltin || (d.instance = PBuiltin(d, c - 1, symbol!(r)))
        return d
    elseif kind == R_UNION
        local a = value!(r)
        return PUnion(a, value!(r))
    elseif kind == R_ALL
        local v = value!(r)::PVar
        return PAll(v, value!(r))
    elseif kind == R_VARARG
        local T = value!(r)
        return PVararg(T, value!(r))
    elseif kind == R_TYPEOF
        local egal = number!(r) == 1
        return PTypeOf(value!(r), egal)
    elseif kind == R_REF
        local t = value!(r)::PData; local m = value!(r)::PMem
        return PRef(t, m, int!(r))
    elseif kind == R_BINDING
        local m = value!(r)::PModule
        return binding(m, symbol!(r))
    elseif kind == R_INTRINSIC
        local c = Int(number!(r))
        return PIntrinsic(c, symbol!(r))
    elseif kind == R_BUILTIN
        return (value!(r)::PData).instance
    elseif kind == R_INSTANCE
        return instance_of(value!(r)::PData)
    elseif kind == R_THERE                                   # (one of another package's)
        local there = r.from.uses[Int(number!(r))]
        return record(there, there.before + Int(number!(r)))
    elseif kind == R_METHOD
        local name = symbol!(r); local m = value!(r)::PModule; local sig = value!(r)
        local nargs, isva, nparams = Int(number!(r)), number!(r) == 1, Int(number!(r))
        local file = symbol!(r); local line = Int(number!(r)); local code = Int(number!(r)); local gen = value!(r)
        local x = PMethod(name, m, sig, nargs, isva, nparams, file, line, AtImage(r.from, code), gen, Dict{UInt,Any}(), value!(r)::PSvec)
        for _ in 1:Int(number!(r)); local h = word!(r); x.expanded[h] = AtImage(r.from, Int(number!(r))); end
        local specs = Int(number!(r)); specs == 0 || (x.specs = AtImage(r.from, specs))
        return x
    elseif kind == R_SPEC
        local m = value!(r)::Union{Nothing,PMethod}; local types = value!(r); local ps = values!(r); local code, callers, answer = Int(number!(r)), Int(number!(r)), Int(number!(r))
        return PSpec(m, types, ps, code == 0 ? nothing : AtImage(r.from, code), callers == 0 ? nothing : AtImage(r.from, callers), true, answer == 0 ? nothing : AtImage(r.from, answer))
    end
    err(:ErrorException, string("a damaged image: a record of kind ", kind))
end
function read_name!(r::Reader, i::Int)::PName
    local name = symbol!(r); local id = word!(r)
    local n = PName(name, nothing, id)
    r.from.objects[i] = n
    # every other type is made of these two, which the writer puts first
    if r.from !== IMAGE
    elseif i == 1
        NAMES.any = PData(n, Any[], false, nothing, nothing, Int8(0), nothing, nothing, mix(n.id, UInt(1)))
        push!(get!(() -> Any[], n.made, UInt(1)), NAMES.any)
        record(IMAGE, 2)
    elseif i == 2
        NAMES.Tuple = n
    end
    n.mod = value!(r)
    local flags = Int(number!(r))
    n.abstract = flags & 1 != 0; n.mutable = flags & 2 != 0
    local ms, cs = Int(number!(r)), Int(number!(r))
    ms == 0 || (n.methods = AtImage(r.from, ms)); cs == 0 || (n.constructors = AtImage(r.from, cs))
    n.singleton = value!(r)
    n.fill = AtImage(r.from, Int(number!(r)))
    n.wrapper = value!(r)
    return n
end
function fill_name!(l::AtImage, n::PName)::Nothing
    local r = Reader(l)
    n.vars = PVar[v::PVar for v in values!(r)]
    n.super = value!(r)
    n.names = symbols(values!(r))
    n.types = values!(r)
    n.primitive = Int(number!(r)); n.ninit = Int(number!(r))
    append!(n.consts, Int[x::Int for x in values!(r)]); append!(n.atomics, Int[x::Int for x in values!(r)]); n.marks = Int(number!(r))
    return nothing
end
function fill_methods(l::AtImage, ::PName)::Vector{Any}
    return values!(Reader(l))
end
function read_module!(r::Reader, i::Int)::PModule
    local name = symbol!(r); local id = word!(r); local edition = number!(r) % UInt32; local counter = Int(number!(r))
    local places = Dict{Symbol,Int}()
    local m = PModule(name, nothing, Dict{Symbol,Any}(), PModule[], ModuleImage(r.from, places), id, counter, edition, UInt128(word!(r)) << 64 | word!(r), symbol!(r))
    r.from.objects[i] = m
    r.from === IMAGE || (MADE_HERE[id] = true)
    m.parent = value!(r)
    for u in values!(r); push!(m.usings, u::PModule); end
    for _ in 1:Int(number!(r)); local s = symbol!(r); places[s] = Int(number!(r)); end
    return m
end
"Where each of a module's names is."
struct ModuleImage <: Lazy; from::Image; places::Dict{Symbol,Int}; end
function fill_binding!(l::ModuleImage, b::PBinding)::Nothing
    local at = get(l.places, b.name, 0)
    at == 0 && return nothing
    local r = Reader(place(l.from, at), l.from)
    local flags = Int(number!(r))
    b.kind = flags & 7; b.exported = flags & 8 != 0; b.public = flags & 16 != 0
    b.how = int!(r)
    if b.kind == IMPORT
        local m = value!(r)::PModule
        b.target = binding(m, symbol!(r))
    else
        b.type = value!(r)
        b.value = value!(r)
    end
    return nothing
end
"Every name of a module read from the image."
function all_names!(m::PModule)::Nothing
    local l = m.fill
    l isa ModuleImage && !isempty(l.places) || return nothing
    for n in keys(l.places); binding(m, n); end
    empty!(l.places)                                         # (none is left to find)
    return nothing
end
fill_code(l::AtImage, ::PMethod)::PCode = read_code!(Reader(l))
const AHEAD = Ref(false)                                     # whether the image and the functions made ahead of time are of one build
function fill_code(l::AtImage, s::PSpec)::PCode
    local r = Reader(l)
    local code = read_code!(r)
    local id = Int(number!(r))
    if l.from !== IMAGE
        id == 0 || (code.types_at = r.at; code.types_in = l.from)
        return code
    end
    AHEAD[] && has_ahead(id) ? (code.fast = -id) : (code.types_at = r.at)
    local k = isempty(WHOLE_OF) ? 0 : get(WHOLE_OF, l.record, 0)
    s.whole = k > 0 ? k : -1
    k > 0 && (code.fast = -k; code.types_at = 0; WHOLE_SPECS[k] = s)
    return code
end
image_types(at::Int, @nospecialize(from))::Vector{Any} = values!(Reader(at, from isa Image ? from : IMAGE))
function fill_answer(l::AtImage)::Answer
    local r = Reader(l)
    local said = values!(r)
    number!(r) == 0 && return Answer(said, nothing, Any[], Any[], Any[])
    local code = read_code!(r); local types = values!(r); local flags = values!(r)
    return Answer(said, code, types, flags, values!(r))
end
fill_specs(l::AtImage)::Vector{Any} = values!(Reader(l))
function read_code!(r::Reader)::PCode
    local names = Vector{Symbol}(undef, Int(number!(r)))
    for i in eachindex(names); names[i] = symbol!(r); end
    local ops = Vector{Op}(undef, Int(number!(r)))
    for i in eachindex(ops); ops[i] = read_op!(r, i, false); end
    return PCode(ops, length(names), names)
end
"""
An operation of statement `here`. Its shape says its code (6 bits), whether it has an `a`, a `b` and an `x`, and how many operands (7: how many more
follows). Another statement is named by how far it is: one whose value is used, one jumped to, and where each value that a phi merges comes from.
"""
function read_op!(r::Reader, here::Int, in_phi::Bool)::Op
    local s = Int(number!(r)); s = isempty(r.from.shapes) ? s : r.from.shapes[s+1]      # (a package's image says the shape itself)
    local code = s & 63
    local a = s & 64 == 0 ? 0 : int!(r)
    s & 64 == 0 || (code == O_SSA ? (a = here - a) : code == O_GOTO || code == O_IFNOT || code == O_ENTER ? (a += here) : nothing)
    local b = s & 128 == 0 ? 0 : int!(r)
    in_phi && s & 128 != 0 && (b = here - b)
    local x = s & 256 == 0 ? nothing : value!(r)
    code == O_CALL && (x = Site())
    local n = s >> 9
    n == 7 && (n += Int(number!(r)))
    n == 0 && return Op(code, a, b, x, NO_OPS)
    local args = Vector{Op}(undef, n)
    for i in 1:n; args[i] = read_op!(r, here, code == O_PHI); end
    return Op(code, a, b, x, args)
end

const ANSWERS = Dict{UInt,Any}()                             # what inference said of the calls the image was built with
const ASKED = Dict{UInt,Any}()                               # and of those Julia's inference was asked about in the page, in the world of `ASKED_AT`
const ASKED_AT = Ref(0)
"What `Base._return_type` says of a call: what the building session's inference said, or Julia's inference says in the page."
function recorded_return_type(@nospecialize(sig), ask::Vector{Any})
    local h = hash_type(sig)
    local had = get(ANSWERS, h, nothing)
    had === nothing || return value!(Reader(place(IMAGE, had::Int), IMAGE))
    ASKED_AT[] == WORLD[] || (empty!(ASKED); ASKED_AT[] = WORLD[])
    return get!(() -> inferred_return_type(ask), ASKED, h)
end
"`ask`: Julia's `_return_type`, its interpreter and the call's types."
function inferred_return_type(ask::Vector{Any})
    COMPILING[] && return NAMES.any
    local depth, caught, count = length(STACK), length(EXCEPTIONS), COUNTS[2]
    local nested, deep = NESTED[], depth_now()
    COMPILING[] = true
    try
        return in_world(true, ask)
    catch e
        e isa PageThrow || rethrow()
        resize!(STACK, depth); resize!(EXCEPTIONS, caught); NESTED[] = nested; to_depth!(deep)
        return NAMES.any
    finally
        COMPILING[] = false; COUNTS[2] = count
    end
end

# the runtime's own names for types, in the order both sides go through them
for (T, x) in ((:Names, :NAMES), (:Kinds, :KINDS), (:Wellknown, :T_), (:Root, :ROOT))
    local fs = [f for f in fieldnames(eval(T)) if !(f in (:any, :Tuple) && T === :Names) && f !== :prims]
    @eval read_roots!(r::Reader, ::Type{$T})::Nothing = ($([:($x.$f = value!(r)::$(fieldtype(eval(T), f))) for f in fs]...); nothing)
    @eval root_count(::Type{$T})::Int = $(length(fs))
    @eval roots_of(::Type{$T})::Vector{Any} = Any[$([:($x.$f) for f in fs]...)]
end
function read_roots!(r::Reader)::Nothing
    read_roots!(r, Names); read_roots!(r, Kinds)
    T_.prims = PData[t::PData for t in values!(r)]
    read_roots!(r, Wellknown); read_roots!(r, Root)
    TYPE[] = value!(r); OPTIONS[] = value!(r); PAGE_OUT[] = value!(r)
    START_FILES[] = String[x::String for x in values!(r)]
    for _ in 1:Int(number!(r)); local n = symbol!(r); KNOWN[n] = value!(r); end
    return nothing
end

"Open an image: the types the runtime itself names, and where everything else is."
function open_image!(bytes::Vector{UInt8})::Nothing
    IMAGE.bytes = bytes
    local r = Reader(4, IMAGE)
    bytes[1:4] == UInt8['J', 'L', 'P', 'G'] && number!(r) == IMAGE_FORMAT || error("this is no image of this runtime")
    _ids[] = word!(r)
    local made = word!(r)
    AHEAD[] = made != 0 && made == ahead_build()
    IMAGE.shapes = Int[Int(number!(r)) for _ in 1:Int(number!(r))]
    local ns = Int(number!(r))
    IMAGE.symbols = Vector{Int32}(undef, ns); IMAGE.names = fill(:none, ns); IMAGE.named = fill(false, ns)
    for i in 1:ns; IMAGE.symbols[i] = r.at % Int32; local n = Int(number!(r)); r.at += n; end
    local no = Int(number!(r))
    IMAGE.records = Vector{Int32}(undef, no); IMAGE.objects = Vector{Any}(undef, no)
    local at = 0
    for i in 1:no; IMAGE.records[i] = at % Int32; at += Int(number!(r)); end      # (how long each is; the first begins after the last length)
    for i in 1:no; IMAGE.records[i] += r.at % Int32; end
    r.at += at
    value!(r); value!(r)                                     # the names of Any and Tuple (read_name!)
    read_roots!(r)
    append!(OPEN_METHODS, values!(r))
    for _ in 1:Int(number!(r)); local h = word!(r); ANSWERS[h] = Int(number!(r)); end
    for _ in 1:Int(number!(r)); local h = word!(r); WATCHED[h] = AtImage(r.from, Int(number!(r))); end
    return nothing
end
