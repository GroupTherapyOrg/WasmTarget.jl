# Packages' images: what loading a package from its source made, in a file that the next page reads instead. It is to this runtime what a `.ji` file is to
# Julia (julia/src/staticdata.c, `jl_create_system_image` with a worklist, and `jl_restore_incremental`), and Julia's rules for those are its rules:
# `__init__` runs when a package is loaded, and not as its file is made; what a package does to another's values is not kept; and a file goes with
# the very files of the packages it was made with.
#
# A file holds the package's own modules, types, functions and methods, and the methods it adds to others' functions. Its records are those of the
# page's image (image.jl) and go on from that image's in number. One kind more names a record of another package's file.

const PACKAGE_FORMAT = 2
"A package's file, open: what it is called (its folder among the packages), which writing of it this is, and what it was made with."
mutable struct PackageImage
    const key::String
    const name::String
    const uuid::UInt128
    const build::UInt
    const image::Image
    const uses::Vector{Tuple{String,String,UInt128,UInt,UInt}}  # the key, the name, the UUID and the writing of each, and that of its compiled code
    const code::UInt               # which writing of compiled code it has, 0 for none (compiled.jl)
    const code_from::Int
    from::Int                      # where its roots are; 0 once they are read
    ready::Vector{PModule}         # whose `__init__` is still to run
end
const PACKAGES = Dict{String,PackageImage}()
"What the page's image is, for the files that count on it."
const IMAGE_MARK = Ref(UInt(0))
function image_mark()::UInt
    IMAGE_MARK[] == 0 || return IMAGE_MARK[]
    local h = mix(UInt(length(IMAGE.bytes)), UInt(length(IMAGE.records)))
    for i in 1:997:length(IMAGE.bytes); h = mix(h, UInt(IMAGE.bytes[i])); end
    return IMAGE_MARK[] = h
end

# ---- while a package is loaded from its source -----------------------------------------------------------------------------------

function begin_recording!(key::String, name::String, uuid::UInt128)::Nothing
    push!(RECORDINGS, Recording(key, name, uuid, _ids[], PModule[], PMethod[], PModule[], RESTORING[]))
    RESTORING[] = false
    # what it makes has identities no other package's has, and no page's own
    key == "" || (_ids[] = mix(mix(text_hash(key), (uuid >> 64) % UInt), uuid % UInt) & 0x7fffffff00000000 | 0x4000000000000000)
    return nothing
end
"Its end: its file, or nothing where it has none or `why` there can be none; then its `__init__`s."
function end_recording!(loaded::Bool)::Union{Nothing,Vector{UInt8}}
    local x = pop!(RECORDINGS)
    RESTORING[] = x.restoring
    local bytes = nothing
    if loaded && x.key != ""
        bytes = try
            write_package(x)
        catch e
            e isa NotWritten || rethrow()
            NOT_WRITTEN[x.key] = e.why
            nothing
        end
    end
    _ids[] = x.ids
    loaded && run_inits(x.ready)
    return bytes
end
"Why a package has no file."
const NOT_WRITTEN = Dict{String,String}()
struct NotWritten <: Exception; why::String; end

# ---- writing ----------------------------------------------------------------------------------------------------------------------

"Where an object of an image has its record."
struct Placed; from::Image; at::Int; end
const PLACED = IdDict{Any,Placed}()
"Which records of each image are in `PLACED`, as far as they have been read."
const NOTED = IdDict{Any,Vector{Bool}}()
function note_places!(p::Image)::Nothing
    local noted = get!(() -> fill(false, length(p.records)), NOTED, p)::Vector{Bool}
    for i in eachindex(noted)
        noted[i] || isassigned(p.objects, i) || continue
        noted[i] && continue
        noted[i] = true
        local x = p.objects[i]
        p.bytes[p.records[i]+1] == R_THERE % UInt8 && continue            # (it only names another file's)
        x isa Kept_ && (PLACED[x] = Placed(p, i))
    end
    return nothing
end
"What is itself, and not only what it holds."
const Kept_ = Union{PObj,PTuple,PMem,PVar,PData,PUnion,PAll,PTypeOf,PModule,PMethod,PSpec,PName}

"A part of an object that its record names by another's number, as it is read later: the methods of a name, its fields, a binding, a method's code."
struct Part; kind::Int; of::Any; end
const PART_LIST, PART_REST, PART_BINDING, PART_CODE, PART_SPEC, PART_ANSWER = 1:6
mutable struct Writer
    const image::Image
    const queue::Vector{Any}                                 # an object for each record, or a part of one
    const index::IdDict{Any,Int}
    const texts::Dict{String,Int}
    const symbols::Dict{Symbol,Int}
    const list::Vector{Symbol}
    const modules::Vector{PModule}                           # the package's
    const needs::Vector{PackageImage}                        # the packages it has to do with, and theirs
    const uses::Vector{PackageImage}                         # those of them whose records it names
    const out::Vector{UInt8}
    code::Any                                                # what compiled code goes with it (a `KeptCode`), once all else is written
end
const Out_ = Vector{UInt8}
function put_number!(o::Out_, x::Int)::Nothing
    local u = x % UInt64
    while u >= 0x80; push!(o, (u % UInt8) | 0x80); u >>= 7; end
    push!(o, u % UInt8)
    return nothing
end
put_int!(o::Out_, x::Int)::Nothing = put_number!(o, (x << 1) ⊻ (x >> 63))
put_word!(o::Out_, x::UInt64)::Nothing = (for k in 0:7; push!(o, (x >> 8k) % UInt8); end; nothing)
put_text!(o::Out_, s::String)::Nothing = (put_number!(o, ncodeunits(s)); append!(o, codeunits(s)); nothing)
function symbol_number(w::Writer, s::Symbol)::Int
    local k = get(w.symbols, s, 0)
    k > 0 && return k
    push!(w.list, s)
    return w.symbols[s] = length(w.list)
end
put_symbol!(w::Writer, s::Symbol)::Nothing = put_number!(w.out, symbol_number(w, s))
new_record!(w::Writer, @nospecialize(x))::Int = (push!(w.queue, x); w.image.before + length(w.queue))
put_part!(w::Writer, kind::Int, @nospecialize(x))::Nothing = put_number!(w.out, new_record!(w, Part(kind, x)))

package_of(p::Placed)::String = (for q in values(PACKAGES); q.image === p.from && return q.name; end; "of another image")
"The number of an object's record: one of the page's image, one of this file, or one that names another package's."
function object_number(w::Writer, @nospecialize(x))::Int
    local had = get(w.index, x, 0)
    had > 0 && return had
    local p = get(PLACED, x, nothing)
    if p isa Placed
        p.from === IMAGE && return p.at
        # (a type of Base's that another package happened to be the first to name is no reason to need that package)
        any(u -> u.image === p.from, w.needs) && return w.index[x] = new_record!(w, p)
        # (but what can change is one object, which a copy would not be)
        x isa PObj && x.type.name.mutable && x.type.instance !== x || x isa PMem && x.n > 0 || x isa PSpec || x isa PMethod || x isa PName || x isa PModule || (p = nothing)
        p === nothing || throw(NotWritten(string("it holds a value of the package ", package_of(get(PLACED, x, nothing)::Placed), ", which it does not name")))
    end
    local k = new_record!(w, x)
    w.index[x] = k
    return k
end
function put_value!(w::Writer, @nospecialize(x))::Nothing
    local o = w.out
    x === nothing && return put_number!(o, 3)
    x === true && return put_number!(o, 1 << 2 | 3)
    x === false && return put_number!(o, 2 << 2 | 3)
    x isa Undef && return put_number!(o, 3 << 2 | 3)
    x isa PBottomType && return put_number!(o, 4 << 2 | 3)
    x isa NoLength && return put_number!(o, 5 << 2 | 3)
    x === GONE && return put_number!(o, 6 << 2 | 3)
    x isa Symbol && return put_number!(o, symbol_number(w, x) << 2 | 1)
    x isa Int && -(1 << 40) < x < (1 << 40) && return put_number!(o, ((x << 1) ⊻ (x >> 63)) << 2 | 2)
    x isa PObj && x.type === T_.Task && return put_number!(o, 3)             # (as Julia: a task ends with its session)
    if x isa String
        local k = get(w.texts, x, 0)
        k > 0 || (k = w.texts[x] = new_record!(w, x))
        return put_number!(o, k << 2)
    end
    return put_number!(o, (x isa Kept_ ? object_number(w, x) : new_record!(w, x)) << 2)
end
put_values!(w::Writer, xs::Vector{Any})::Nothing = (put_number!(w.out, length(xs)); for x in xs; put_value!(w, x); end; nothing)
put_own_id!(w::Writer, @nospecialize(x))::Nothing = (local id = get(_object_ids, x, nothing); id isa UInt ? (push!(w.out, 0x01); put_word!(w.out, id)) : push!(w.out, 0x00); nothing)

"An operation as image.jl's `read_op!` reads it."
function put_op!(w::Writer, x::Op, here::Int, in_phi::Bool)::Nothing
    local o, code, v = w.out, x.code, x.x isa Site ? nothing : x.x
    local a = code == O_SSA ? here - x.a : code == O_GOTO || code == O_IFNOT || code == O_ENTER ? x.a - here : x.a
    local b = in_phi && x.b != 0 ? here - x.b : x.b
    local n = length(x.args)
    put_number!(o, code | (x.a != 0) << 6 | (x.b != 0) << 7 | (v !== nothing) << 8 | min(n, 7) << 9)
    x.a == 0 || put_int!(o, a)
    x.b == 0 || put_int!(o, b)
    v === nothing || put_value!(w, v)
    n < 7 || put_number!(o, n - 7)
    for y in x.args; put_op!(w, y, here, code == O_PHI); end
    return nothing
end
function put_code!(w::Writer, c::PCode)::Nothing
    c.nslots == length(c.names) || throw(NotWritten("code whose slots have no names"))
    put_number!(w.out, length(c.names)); for n in c.names; put_symbol!(w, n); end
    put_number!(w.out, length(c.ops)); for i in eachindex(c.ops); put_op!(w, c.ops[i], i, false); end
    return nothing
end
own_module(w::Writer, m::PModule)::Bool = any(x -> x === m, w.modules)
own_methods_of(w::Writer, xs)::Vector{Any} = xs isa Vector{Any} ? Any[m for m in xs if own_module(w, (m::PMethod).mod)] : Any[]
put_list!(w::Writer, xs::Vector{Any})::Nothing = isempty(xs) ? put_number!(w.out, 0) : put_part!(w, PART_LIST, xs)

of_session(@nospecialize(b))::Bool = b isa CMemory || b isa Library || b isa CFunction      # (what a pointer may point into that the next session has not)
function put_record!(w::Writer, @nospecialize(x))::Nothing
    local o = w.out
    if x isa Placed
        local k = findfirst(u -> u.image === x.from, w.uses)
        if k === nothing
            for p in w.needs; p.image === x.from && push!(w.uses, p); end
            k = length(w.uses)
        end
        put_number!(o, R_THERE); put_number!(o, k::Int); put_number!(o, x.at)
    elseif x isa Part
        local y = x.of
        if x.kind == PART_LIST; put_values!(w, y::Vector{Any})
        elseif x.kind == PART_CODE; put_code!(w, y::PCode)
        elseif x.kind == PART_SPEC; put_spec_code!(w, y::PSpec)
        elseif x.kind == PART_ANSWER; put_answer!(w, y::PObj)
        elseif x.kind == PART_REST
            local n = y::PName
            put_values!(w, Any[v for v in n.vars]); put_value!(w, n.super); put_values!(w, Any[s for s in n.names]); put_values!(w, n.types)
            put_number!(o, n.primitive); put_number!(o, n.ninit)
            put_values!(w, Any[c for c in n.consts]); put_values!(w, Any[c for c in n.atomics]); put_number!(o, n.marks)
        else
            local b = y::PBinding
            put_number!(o, b.kind | b.exported << 3 | b.public << 4); put_int!(o, b.how)
            if b.kind == IMPORT
                local t = b.target::PBinding
                put_value!(w, t.mod); put_symbol!(w, t.name)
            else
                put_value!(w, b.type); put_value!(w, b.value)
            end
        end
    elseif x isa String; put_number!(o, R_STRING); put_text!(o, x)
    elseif x isa Prim
        put_number!(o, R_PRIM); put_number!(o, prim_code(x))
        local u = prim_bits(x); for k in 0:15; push!(o, (u >> 8k) % UInt8); end
    elseif x isa PBits
        isempty(x.words) || throw(NotWritten("a constant wider than 128 bits"))
        put_number!(o, R_BITS); put_value!(w, x.type); for k in 0:15; push!(o, (x.bits >> 8k) % UInt8); end
    elseif x isa PPtr
        local b = x.base
        put_number!(o, R_PTR); put_value!(w, x.type); put_value!(w, of_session(b) ? nothing : b isa Callback ? b.f : b); put_int!(o, of_session(b) ? 0 : x.at)
    elseif x isa PVar; put_number!(o, R_VAR); put_symbol!(w, x.name); put_value!(w, x.lb); put_value!(w, x.ub)
    elseif x isa PData
        put_number!(o, R_DATA); put_value!(w, x.name); put_values!(w, x.params); put_number!(o, 0)
    elseif x isa PUnion; put_number!(o, R_UNION); put_value!(w, x.a); put_value!(w, x.b)
    elseif x isa PAll; put_number!(o, R_ALL); put_value!(w, x.var); put_value!(w, x.body)
    elseif x isa PVararg; put_number!(o, R_VARARG); put_value!(w, x.T); put_value!(w, x.N)
    elseif x isa PTypeOf; put_number!(o, R_TYPEOF); put_number!(o, x.egal ? 1 : 0); put_value!(w, x.T)
    elseif x isa PTuple; put_number!(o, R_TUPLE); put_values!(w, x.v)
    elseif x isa PSvec; put_number!(o, R_SVEC); put_values!(w, x.v)
    elseif x isa PObj
        if x.type.instance === x
            put_number!(o, R_INSTANCE); put_value!(w, x.type)
        else
            put_number!(o, R_OBJ); put_value!(w, x.type); put_number!(o, length(x.f)); put_own_id!(w, x); for y in x.f; put_value!(w, y); end
        end
    elseif x isa PMem; put_memory!(w, x)
    elseif x isa PRef; put_number!(o, R_REF); put_value!(w, x.type); put_value!(w, x.mem); put_int!(o, x.at)
    elseif x isa PModule; put_module!(w, x)
    elseif x isa PBinding; put_number!(o, R_BINDING); put_value!(w, x.mod); put_symbol!(w, x.name)
    elseif x isa PIntrinsic; put_number!(o, R_INTRINSIC); put_number!(o, x.code); put_symbol!(w, x.name)
    elseif x isa PBuiltin; put_number!(o, R_BUILTIN); put_value!(w, x.type)
    elseif x isa PMethod; put_method!(w, x)
    elseif x isa PName; put_name!(w, x)
    elseif x isa PSpec; put_spec!(w, x)
    else throw(NotWritten(string("a value of the runtime's own kind ", nameof(typeof(x))))) end
    return nothing
end
function put_memory!(w::Writer, x::PMem)::Nothing
    local o, T = w.out, x.type.params[2]
    if x.kind > 3
        put_number!(o, R_NUMBERS); put_value!(w, x.type); put_number!(o, x.n); put_own_id!(w, x)
        for u in x.w, k in 0:mem_width(x)-1; push!(o, (u >> 8k) % UInt8); end
    elseif isempty(x.v) && x.n > 0
        put_number!(o, R_BYTES); put_value!(w, x.type); put_number!(o, x.n); put_own_id!(w, x); append!(o, x.b)
    elseif x.n > 0 && any(t -> t === T, T_.prims)
        put_number!(o, R_NUMBERS); put_value!(w, x.type); put_number!(o, x.n); put_own_id!(w, x)
        for y in x.v, k in 0:elem_width(T)-1; push!(o, byte_of(y, k, T)); end
    else
        put_number!(o, R_MEM); put_value!(w, x.type); put_number!(o, x.n); put_own_id!(w, x)
        local k = 1
        while k <= x.n
            local n = 1; while k + n <= x.n && x.v[k+n] === x.v[k]; n += 1; end
            put_number!(o, n); put_value!(w, x.v[k]); k += n
        end
    end
    return nothing
end
function put_module!(w::Writer, m::PModule)::Nothing
    own_module(w, m) || throw(NotWritten(string("it has to do with the module ", m.name, ", which has no file")))
    local o = w.out
    put_number!(o, R_MODULE); put_symbol!(w, m.name); put_word!(o, m.id); put_number!(o, Int(m.edition)); put_number!(o, m.counter)
    put_word!(o, (m.uuid >> 64) % UInt64); put_word!(o, m.uuid % UInt64); put_symbol!(w, m.file); put_value!(w, m.parent)
    put_values!(w, Any[u for u in m.usings])
    local bs = PBinding[]
    for (_, b) in m.bindings; (b::PBinding).kind == GUARD && !b.exported && !b.public || push!(bs, b); end
    sort!(bs; by = b -> String(b.name))                      # (the same file for the same package)
    put_number!(o, length(bs))
    for b in bs; put_symbol!(w, b.name); put_part!(w, PART_BINDING, b); end
    return nothing
end
function put_method!(w::Writer, x::PMethod)::Nothing
    local o = w.out
    put_number!(o, R_METHOD); put_symbol!(w, x.name); put_value!(w, x.mod); put_value!(w, x.sig); put_number!(o, x.nargs); put_number!(o, x.isva ? 1 : 0); put_number!(o, x.nparams)
    put_symbol!(w, x.file); put_number!(o, max(x.line, 0)); put_part!(w, PART_CODE, code_of_method(x)); put_value!(w, x.generator); put_value!(w, x.facts)
    put_number!(o, 0)                                        # (a generated function is asked again: what it says may be by another package's methods)
    put_number!(o, 0)
    return nothing
end
function put_name!(w::Writer, x::PName)::Nothing
    local o = w.out
    filled(x)
    x.mod isa PModule && own_module(w, x.mod::PModule) || throw(NotWritten(string("it has to do with the type ", x.name, ", which no file holds")))
    put_number!(o, R_NAME); put_symbol!(w, x.name); put_word!(o, x.id); put_value!(w, x.mod); put_number!(o, x.abstract | x.mutable << 1)
    put_list!(w, own_methods_of(w, methods_of(x))); put_list!(w, own_methods_of(w, constructors_of(x)))
    put_value!(w, x.singleton); put_part!(w, PART_REST, x); put_value!(w, x.wrapper)
    return nothing
end

"The name whose methods a method is among, or nothing where its function may be of any."
function method_home(m::PMethod)::Union{Nothing,PName}
    local f = unwrap_all((unwrap_all(m.sig)::PData).params[1])
    f isa PData && return f.name
    f isa PTypeOf || return nothing
    local t = unwrap_all(f.T)
    return t isa PData ? t.name : nothing
end
root_of(m::PModule)::PModule = m.parent isa PModule && m.parent !== m ? root_of(m.parent::PModule) : m
"The packages that a package's modules name, and all that those were made with."
function needs_of(modules::Vector{PModule})::Vector{PackageImage}
    local out = PackageImage[]
    local function add!(p::PackageImage)
        any(q -> q === p, out) && return nothing
        push!(out, p)
        for (key, _, _, _) in p.uses; haskey(PACKAGES, key) && add!(PACKAGES[key]); end
        return nothing
    end
    local function met!(@nospecialize(m))
        m isa PModule || return nothing
        local r = root_of(m)
        for p in values(PACKAGES); p.uuid == r.uuid && p.name == String(r.name) && add!(p); end
        return nothing
    end
    for m in modules
        for u in m.usings; met!(u); end
        for (_, b) in m.bindings
            b = b::PBinding
            b.kind == IMPORT ? met!((b.target::PBinding).mod) : met!(b.value)
        end
    end
    return out
end
"Write what is waiting, and what that leads to."
function put_records!(w::Writer, sizes::Vector{Int})::Nothing
    while length(sizes) < length(w.queue)
        local from = length(w.out)
        put_record!(w, w.queue[length(sizes)+1])
        push!(sizes, length(w.out) - from)
    end
    return nothing
end
writing_mark(bytes::Out_, from::Int)::UInt = (local h = UInt(length(bytes)); for i in from:length(bytes); h = (h ⊻ bytes[i]) * 0x100000001b3; end; h)
function write_package(x::Recording)::Vector{UInt8}
    note_places!(IMAGE)
    for p in values(PACKAGES); note_places!(p.image); end
    local im = Image(); im.before = length(IMAGE.records)
    local w = Writer(im, Any[], IdDict{Any,Int}(), Dict{String,Int}(), Dict{Symbol,Int}(), Symbol[], x.modules, needs_of(x.modules), PackageImage[], UInt8[], nothing)
    # what the file begins with: the modules, those with an `__init__`, and the methods of others' functions
    put_values!(w, Any[m for m in x.modules]); put_values!(w, Any[m for m in x.ready])
    local others = Any[]
    for m in x.methods
        local home = method_home(m)
        own_module(w, m.mod) || throw(NotWritten(string("it gives the module ", m.mod.name, " a method")))
        home isa PName && !haskey(PLACED, home) || push!(others, m)
    end
    put_values!(w, others)
    local roots = copy(w.out); empty!(w.out)
    local sizes = Int[]
    put_records!(w, sizes)
    local build = writing_mark(w.out, 1)
    local code_roots, code = UInt8[], UInt(0)
    if GENERATING[]
        local records, bytes = length(w.queue), length(w.out)
        try
            local kept = w.code = kept_code(w)
            put_kept!(w, kept)
            code_roots = w.out[bytes+1:end]; resize!(w.out, bytes)
            put_records!(w, sizes)
            code = writing_mark(w.out, bytes + 1)
        catch e                                              # (then it goes without)
            e isa NotWritten || rethrow()
            NOT_WRITTEN[x.key] = string("its compiled code: ", e.why)
            resize!(w.queue, records); resize!(sizes, records); resize!(w.out, bytes); empty!(code_roots)
            filter!(q -> last(q) <= im.before + records, w.index)
        end
    end
    local o = UInt8['J', 'L', 'P', 'K']
    put_number!(o, PACKAGE_FORMAT); put_word!(o, image_mark()); put_text!(o, x.key); put_text!(o, x.name); put_word!(o, (x.uuid >> 64) % UInt64); put_word!(o, x.uuid % UInt64); put_word!(o, build); put_word!(o, code)
    for p in w.needs; any(u -> u === p, w.uses) || push!(w.uses, p); end        # (the first are those whose records it names)
    put_number!(o, length(w.uses))
    for p in w.uses; put_text!(o, p.key); put_text!(o, p.name); put_word!(o, (p.uuid >> 64) % UInt64); put_word!(o, p.uuid % UInt64); put_word!(o, p.build); put_word!(o, p.code); end
    put_number!(o, length(w.list)); for s in w.list; put_text!(o, String(s)); end
    put_number!(o, length(sizes)); for n in sizes; put_number!(o, n); end
    put_number!(o, length(roots))
    append!(o, w.out); append!(o, roots); append!(o, code_roots)
    # the page goes on with what it made, as if it had read it from there
    local p = open_package(o)::PackageImage
    for (y, k) in w.index; local i = k - im.before; w.queue[i] === y && (p.image.objects[i] = y); end
    for u in w.uses; push!(p.image.uses, u.image); end
    p.from = 0
    PACKAGES[x.key] = p
    return o
end

# ---- reading ----------------------------------------------------------------------------------------------------------------------

text!(r::Reader)::String = (local n = Int(number!(r)); r.at += n; String(r.from.bytes[r.at-n+1:r.at]))
"A package's file, or nothing where it was written for another image."
function open_package(bytes::Vector{UInt8})::Union{Nothing,PackageImage}
    local im = Image(); im.bytes = bytes; im.before = length(IMAGE.records)
    local r = Reader(4, im)
    length(bytes) > 20 && bytes[1:4] == UInt8['J', 'L', 'P', 'K'] && number!(r) == PACKAGE_FORMAT && word!(r) == image_mark() || return nothing
    local key, name = text!(r), text!(r)
    local uuid = UInt128(word!(r)) << 64 | word!(r)
    local build, code = word!(r), word!(r)
    local uses = Tuple{String,String,UInt128,UInt,UInt}[]
    for _ in 1:Int(number!(r)); local k, n = text!(r), text!(r); local u = UInt128(word!(r)) << 64 | word!(r); local b = word!(r); push!(uses, (k, n, u, b, word!(r))); end
    local ns = Int(number!(r))
    im.symbols = Vector{Int32}(undef, ns); im.names = fill(:none, ns); im.named = fill(false, ns)
    for i in 1:ns; im.symbols[i] = r.at % Int32; local n = Int(number!(r)); r.at += n; end
    local no = Int(number!(r))
    im.records = Vector{Int32}(undef, no); im.objects = Vector{Any}(undef, no)
    local at = 0
    for i in 1:no; im.records[i] = at % Int32; at += Int(number!(r)); end
    local roots = Int(number!(r))
    for i in 1:no; im.records[i] += r.at % Int32; end
    return PackageImage(key, name, uuid, build, im, uses, code, r.at + at + roots, r.at + at, PModule[])
end
"Load a package from its file, once those it was made with are loaded: its modules, or nothing where one of those is another than it was."
function restore_package!(p::PackageImage)::Union{Nothing,Vector{Any}}
    p.from > 0 || return nothing
    local same = p.code != 0
    for (key, _, _, build, code) in p.uses
        local u = get(PACKAGES, key, nothing)
        u isa PackageImage && u.from == 0 && u.build == build || return (empty!(p.image.uses); nothing)
        push!(p.image.uses, u.image)
        same = same && u.code == code
    end
    local r = Reader(p.from, p.image)
    p.from = 0
    local modules, ready, methods = values!(r), values!(r), values!(r)
    PACKAGES[p.key] = p
    RESTORING[] = true
    for m in methods; add_method!(m::PMethod); end
    RESTORING[] = false
    same && restore_code!(p, Reader(p.code_from, p.image))
    forget_calls!()
    p.ready = PModule[m::PModule for m in ready]
    return modules
end

# ---- what Base asks (build/loading.jl) ------------------------------------------------------------------------------------------

package_path(key::String)::String = string("/home/web_user/.julia/compiled/v1.14/", key, ".image")
"Files found for packages not loaded yet."
const FOUND = Dict{String,PackageImage}()
"The packages a package's file was made with, each a name and a UUID, for Base to load first; or nothing where there is no file."
function package_uses(key::String)::Union{Nothing,PSvec}
    haskey(PACKAGES, key) && return nothing
    local f = file_at(package_path(key))
    local p = f === nothing ? nothing : open_package(f.bytes)
    if p === nothing
        local bytes = shipped_package(key)
        bytes === nothing || (p = open_package(bytes))
    end
    p === nothing && return nothing
    FOUND[key] = p
    local out = Any[]
    for (_, name, uuid, _) in p.uses; push!(out, name); push!(out, uuid); end
    return PSvec(out)
end
"The file the page's server has for a package."
shipped_package(key::String)::Union{Nothing,Vector{UInt8}} = FAST[] ? fetched(string("package:", key)) : nothing
function restore_package(key::String)::Union{Nothing,PObj}
    local p = FOUND[key]
    delete!(FOUND, key)
    local modules = restore_package!(p)
    return modules === nothing ? nothing : new_vector(T_.ArrayAny, modules)
end
start_package(key::String)::Nothing = (local p = PACKAGES[key]; local ready = p.ready; p.ready = PModule[]; local outer = RESTORING[]; RESTORING[] = true; try; run_inits(ready); finally; RESTORING[] = outer; end; nothing)
"Keep the file of the package that was loaded, or say why it has none."
function finish_recording(loaded::Bool)::Union{Nothing,String}
    local key = last(RECORDINGS).key
    local bytes = end_recording!(loaded)
    bytes === nothing && return loaded && key != "" ? NOT_WRITTEN[key] : nothing
    local path = package_path(key)
    local up = folder(path); local missing_ = String[]
    while !haskey(FILES, up); push!(missing_, up); up = folder(up); end
    for d in missing_; FILES[d] = new_file(true); end
    local f = FILES[path] = new_file(false)
    append!(f.bytes, bytes)
    return get(NOT_WRITTEN, key, nothing)                    # (where it lacks its compiled code)
end
