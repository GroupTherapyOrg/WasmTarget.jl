# C libraries that are no part of the page (`[site]/libraries`): a file of WebAssembly each, which the browser gets when a program first calls one.
# A library keeps a memory of its own, and its C is laid out as on the 64-bit machine the program counts on: numbers, pointers and structs have the
# size and the places Julia gives them. A call copies what it is given a pointer to into that memory and back out, and a pointer the library returns
# points into it (`Library`, the base of a page pointer), for `unsafe_load` to read where it lies.

@noinline host_library()::Int32 = ccall((:library, "julia_fast"), Int32, ())                                     # (the bytes before are its name)
@noinline host_ready(lib::Int32)::Int32 = ccall((:library_ready, "julia_fast"), Int32, (Int32,), lib)
@noinline host_function(lib::Int32)::Int32 = ccall((:library_function, "julia_fast"), Int32, (Int32,), lib)      # (and here a function's)
@noinline host_data(lib::Int32)::Int32 = ccall((:library_data, "julia_fast"), Int32, (Int32,), lib)              # (the address of what it has of a name, or 0)
@noinline host_give_int(x::Int32)::Nothing = ccall((:give_int, "julia_fast"), Cvoid, (Int32,), x)
@noinline host_give_long(low::Int32, high::Int32)::Nothing = ccall((:give_long, "julia_fast"), Cvoid, (Int32, Int32), low, high)
@noinline host_give_number(x::Float64)::Nothing = ccall((:give_number, "julia_fast"), Cvoid, (Float64,), x)
@noinline host_call(f::Int32)::Int32 = ccall((:library_call, "julia_fast"), Int32, (Int32,), f)
@noinline host_low(k::Int32)::Int32 = ccall((:taken_low, "julia_fast"), Int32, (Int32,), k)                      # (what it returned, or is called back with)
@noinline host_high(k::Int32)::Int32 = ccall((:taken_high, "julia_fast"), Int32, (Int32,), k)
@noinline host_number(k::Int32)::Float64 = ccall((:taken_number, "julia_fast"), Float64, (Int32,), k)
@noinline host_peek(lib::Int32, at::Int32)::Int32 = ccall((:peek, "julia_fast"), Int32, (Int32, Int32), lib, at)
@noinline host_peek_byte(lib::Int32, at::Int32)::Int32 = ccall((:peek_byte, "julia_fast"), Int32, (Int32, Int32), lib, at)
@noinline host_poke(lib::Int32, at::Int32, x::Int32)::Nothing = ccall((:poke, "julia_fast"), Cvoid, (Int32, Int32, Int32), lib, at, x)
@noinline host_poke_byte(lib::Int32, at::Int32, x::Int32)::Nothing = ccall((:poke_byte, "julia_fast"), Cvoid, (Int32, Int32, Int32), lib, at, x)
@noinline host_callback(lib::Int32, k::Int32)::Int32 = ccall((:library_callback, "julia_fast"), Int32, (Int32, Int32), lib, k)      # (the bytes: its types)
@noinline host_place(f::Int32)::Int32 = ccall((:library_place, "julia_fast"), Int32, (Int32,), f)                # (where its own functions' table has one)

@noinline host_library_file()::Int32 = ccall((:library_file, "julia_fast"), Int32, ())                           # (the bytes before are its own)

const LIBRARIES_OF_FILES = Tuple{Tuple{Int,Float64},Library}[]
const LIBRARIES = Dict{String,Union{Nothing,Library}}()      # by the name a program gives; nothing where the site has none
const FILES_OPEN = Library[]                                 # (several libraries may be one file: SuiteSparse's)
"What a library is called on every system: of `@rpath/libz.1.dylib`, `libz.so.1` and `libz-1.dll`, `libz`."
function short_name(name::String)::String
    local file = String(last(split(name, '/')))
    local k = 1
    while k <= ncodeunits(file) && codeunit(file, k) != UInt8('.') && !(codeunit(file, k) == UInt8('-') && k < ncodeunits(file) && codeunit(file, k + 1) in UInt8('0'):UInt8('9')); k += 1; end
    return file[1:k-1]
end
"Whether the page's own files have a library here: one that a package carries or a program downloaded."
function library_file(name::String)::Union{Nothing,PageFile}
    isempty(FILES) && return nothing
    local f = get(FILES, whole_path(name), nothing)
    return f !== nothing && !f.dir && length(f.bytes) > 8 && f.bytes[1] == 0x00 && f.bytes[2] == UInt8('a') && f.bytes[3] == UInt8('s') && f.bytes[4] == UInt8('m') ? f : nothing
end
"The library of a name, which may be a file's (`libcholmod.5.dylib`, `@rpath/libz.1.dylib`): a file of the page's, or else one of its site."
function library(name::String)::Union{Nothing,Library}
    local file = library_file(name)
    if file !== nothing                                       # (by which file it is: one written anew is another library)
        for (id, l) in LIBRARIES_OF_FILES; id == (file.id, file.changed) && return l; end
        FAST[] || return nothing
        for b in file.bytes; host_byte(Int32(b)); end
        push!(FILES_OPEN, Library(short_name(name), host_library_file(), Dict{Symbol,Int32}(), Any[], false))
        push!(LIBRARIES_OF_FILES, ((file.id, file.changed), last(FILES_OPEN)))
        return last(FILES_OPEN)
    end
    get!(LIBRARIES, name) do
        FAST[] || return nothing
        local short = short_name(name)
        for b in codeunits(short); host_byte(Int32(b)); end
        local id = host_library()
        id == -1 && return nothing
        for l in FILES_OPEN; l.id == id && return l; end
        push!(FILES_OPEN, Library(short, id, Dict{Symbol,Int32}(), Any[], false))
        return last(FILES_OPEN)
    end
end
"A library is downloaded as a program first asks for something of it: most that a package names are never called."
function ready(l::Library)
    l.ready && return
    host_ready(l.id) == 0 || err(:ErrorException, string("could not load library \"", l.name, "\"\nit could not be downloaded, or is no library a page can use"))
    l.ready = true
    return
end
"A function of a library, by the browser's number for it; -1 where it has none of the name."
function library_function(l::Library, f::Symbol)::Int32
    get!(l.functions, f) do
        ready(l)
        for b in codeunits(String(f)); host_byte(Int32(b)); end
        host_function(l.id)
    end
end
"What the first operand of a `ccall` names its library by, a name or an object that `dlopen` takes, or nothing where it names none."
function library_operand(@nospecialize(target))
    local x = nothing                                         # (of `(:name,)` and of `:name` none)
    if target isa PObj && target.type === T_.Expr
        local parts = array_elems(target.f[2]::PObj)
        x = length(parts) == 2 ? parts[2] : length(parts) == 1 && (local q = parts[1]; q isa PObj && q.type === T_.QuoteNode && q.f[1] isa PTuple) ? parts[1] : nothing
    elseif target isa PTuple && length(target.v) == 2
        x = target.v[2]
    elseif target isa PObj && target.type === T_.QuoteNode && target.f[1] isa PTuple
        x = target
    end
    x isa PObj && x.type === T_.QuoteNode && (x = x.f[1])
    x isa PTuple && length(x.v) == 2 && (x = x.v[2])
    x isa PBinding && (x = binding_value(x))
    x isa PObj && x.type === T_.BindingPartition && (x = binding_value(binding_of(x)))      # (how optimized code names a global)
    x isa PObj && x.type === T_.GlobalRef && (x = global_value(x.f[1]::PModule, x.f[2]::Symbol))
    return x
end
"Julia's own libraries, which a page has as part of it."
const OF_THE_PAGE = ("libjulia", "libjulia-internal", "libjulia-codegen", "libblastrampoline", "libopenblas", "libopenblas64_", "libgmp", "libmpfr", "libpcre2-8", "libopenlibm", "libopenspecfun", "libutf8proc", "libuv", "libgcc_s", "libgfortran", "libquadmath", "libstdc++", "libssp", "libwinpthread", "libgomp", "libatomic", "libc", "libm")
"Whether the first operand of a `ccall` names a library that is no part of the page."
function outside(@nospecialize(target))::Bool
    local x = library_operand(target)
    x === nothing && return false
    local name = library_path(x)
    return name === nothing || !(short_name(name) in OF_THE_PAGE) || library_file(name) !== nothing
end
"The library that is meant: an object, a `LazyLibrary` or one of a package's own kind, is opened by Julia's `dlopen`, which runs what it has to run first (runtime_ccall.cpp ijl_lazy_load_and_lookup)."
function library_of(@nospecialize(x))::Library
    local l = x isa String ? library(x) : x isa Symbol ? library(String(x)) : get(OPENED, x, nothing)::Union{Nothing,Library}
    if l === nothing && !(x isa String || x isa Symbol)
        local b = as_ptr(call(Any[global_value(global_value(global_value(ROOT.Base, :Libc)::PModule, :Libdl)::PModule, :dlopen), x])).base
        b isa Library && (OPENED[x] = l = b)
    end
    l === nothing && err(:ErrorException, string("could not load library \"", (local name = library_path(x); name === nothing ? "of an object" : name), "\"\nthe page's site has no library of this name"))
    return l
end
const OPENED = IdDict{Any,Library}()
"A library as `dlopen` may be given it: a name, or a `LazyLibrary`, which has one."
function library_path(@nospecialize(x))::Union{Nothing,String}
    x isa String && return x
    x isa Symbol && return String(x)
    x isa PObj || return nothing
    for name in (:path, :pieces, :name)
        name in field_names(x.type) && return library_path(get_field(x, name))
    end
    return nothing
end
library_path(x::PTuple)::Union{Nothing,String} = isempty(x.v) ? nothing : library_path(last(x.v))

# ---- its memory ---------------------------------------------------------------------------------------------------------------------------------

peek(l::Library, at::Int)::UInt64 = UInt64(host_peek(l.id, at % Int32) % UInt32) | UInt64(host_peek(l.id, (at + 4) % Int32) % UInt32) << 32
poke(l::Library, at::Int, u::UInt64)::Nothing = (host_poke(l.id, at % Int32, u % Int32); host_poke(l.id, (at + 4) % Int32, (u >> 32) % Int32))
"`n` bytes of a number, the lowest first."
function peek(l::Library, at::Int, n::Int)::UInt128
    n == 8 && return UInt128(peek(l, at))
    n == 4 && return UInt128(host_peek(l.id, at % Int32) % UInt32)
    n == 16 && return UInt128(peek(l, at)) | UInt128(peek(l, at + 8)) << 64
    local u = UInt128(0)
    for k in 0:n-1; u |= UInt128(host_peek_byte(l.id, (at + k) % Int32) % UInt8) << 8k; end
    return u
end
function poke(l::Library, at::Int, u::UInt128, n::Int)::Nothing
    n == 8 && return poke(l, at, u % UInt64)
    n == 4 && return host_poke(l.id, at % Int32, u % Int32)
    for k in 0:n-1; host_poke_byte(l.id, (at + k) % Int32, Int32((u >> 8k) % UInt8)); end
    return nothing
end

"A call of a library: the objects it was given pointers into, and where the copy of each begins."
struct Crossing; lib::Library; bases::Vector{Any}; starts::Vector{Int}; sizes::Vector{Int}; end
Crossing(l::Library) = Crossing(l, Any[], Int[], Int[])
const MALLOC, FREE = :malloc, :free
function allocate(l::Library, n::Int)::Int
    host_give_long(max(n, 8) % Int32, Int32(0))
    host_call(library_function(l, MALLOC)) == 2 || err(:OutOfMemoryError)
    local a = Int(host_low(Int32(0)) % UInt32)
    0 < a < STAND_INS || err(:OutOfMemoryError)
    return a
end
release(l::Library, a::Int)::Nothing = (host_give_long(a % Int32, Int32(0)); host_call(library_function(l, FREE)); nothing)
held_bytes(@nospecialize(b))::Int = b isa String ? ncodeunits(b) + 1 : b isa Symbol ? held_bytes(String(b)) : b isa PMem ? b.n * mem_width(b) : b isa PObj ? size_of(b.type) : size_of(type_of(b)::PData)
# An object that holds objects of Julia's is no C data: a library that is given one keeps its address and gives it back to a function of the program's. It
# is given an address of its own past what a library's memory reaches, so that one that did read there would stop.
const STAND_INS = 0xf0000000 % Int
const STOOD_FOR = Any[]
const STANDS_AT = IdDict{Any,Int}()
function stand_in(b::PObj)::Int
    local at = get(STANDS_AT, b, 0)
    if at == 0
        length(STOOD_FOR) < 1 << 24 - 2 || err(:OutOfMemoryError)
        push!(STOOD_FOR, b)
        at = STAND_INS + 16 * (length(STOOD_FOR) - 1)
        STANDS_AT[b] = at
    end
    return at
end
holds_objects(T::PData)::Bool = (for t in field_types(T); t isa PData && (t.name === T_.Ptr || bit_width(t) > 0 || is_bits(t)) || return true; end; false)
"The address a library is given for a pointer: in its own memory as it is, else in the copy of what it points into, made with the first."
function crossed(c::Crossing, p::PPtr)::Int
    local b = p.base
    b === nothing && return p.at
    b isa Library && return b === c.lib ? p.at : err(:ErrorException, string("a pointer into the memory of ", b.name, " was given to ", c.lib.name))
    b isa Callback && return callback_place(c.lib, b)
    b isa CFunction && return (b.lib === nothing || b.lib === c.lib ? Int(host_place(library_function(c.lib, b.name))) :
        err(:ErrorException, string("the function `", b.name, "` of another library was given to ", c.lib.name)))
    for k in eachindex(c.bases); c.bases[k] === b && return c.starts[k] + p.at; end
    b isa CMemory && err(:ErrorException, string("a pointer into the memory of a library of the page's own was given to ", c.lib.name))
    b isa PObj && p.at == 0 && holds_objects(b.type) && return stand_in(b)
    local n = held_bytes(b); local a = allocate(c.lib, n)
    push!(c.bases, b); push!(c.starts, a); push!(c.sizes, n)
    copy_in(c, a, b)
    return a + p.at
end
function copy_in(c::Crossing, a::Int, @nospecialize(b))::Nothing
    local l = c.lib
    if b isa Symbol; return copy_in(c, a, String(b))
    elseif b isa String
        local n = ncodeunits(b)
        for i in 0:n; host_poke_byte(l.id, (a + i) % Int32, i < n ? Int32(codeunit(b, i + 1)) : Int32(0)); end
    elseif b isa PMem
        local w = mem_width(b)
        if !isempty(b.b); for i in 0:b.n-1; host_poke_byte(l.id, (a + i) % Int32, Int32(b.b[i+1])); end
        elseif b.kind > 3; for i in 0:b.n-1; poke(l, a + w * i, UInt128(b.w[i+1]), w); end
        else; for i in 0:b.n-1; put_c(c, a + w * i, b.v[i+1], elem_type(b)); end; end
    else
        put_fields(c, a, b, type_of(b)::PData)
    end
    return nothing
end
function put_fields(c::Crossing, at::Int, @nospecialize(x), T::PData)::Nothing
    T.name.primitive > 0 && return put_c(c, at, x, T)
    local fs = x isa PTuple ? x.v : x isa PObj ? x.f : NO_VALUES
    for (i, t) in enumerate(field_types(T)); i <= length(fs) && put_c(c, at + offset_of(T, i), fs[i], t); end
    return nothing
end
"A value written as C has it."
function put_c(c::Crossing, at::Int, @nospecialize(x), @nospecialize(T))::Nothing
    x isa Undef && return poke(c.lib, at, UInt128(0), elem_width(T))
    if T isa PData && T.name === T_.Ptr
        return poke(c.lib, at, UInt128(crossed(c, as_ptr(x))), 8)
    elseif T isa PData && bit_width(T) > 0
        return poke(c.lib, at, x isa PBits && is_text_pointer(T) ? UInt128(crossed(c, as_ptr(x))) : prim_bits(x), bytes_of(bit_width(T)))
    elseif T isa PData && is_bits(T)
        return put_fields(c, at, x, T)
    end
    err(:ErrorException, string("a C library cannot be given a `", show_type(T), "`, which is no C type"))
end
"The value of a type that lies at an address of a library's memory. A pointer into a copy of the call's points into what was copied."
function take(l::Library, at::Int, @nospecialize(T), c::Union{Nothing,Crossing} = nothing)
    if T isa PData && T.name === T_.Ptr
        return pointer_back(l, T, peek(l, at) % Int, c)
    elseif T isa PData && bit_width(T) > 0
        local w = bytes_of(bit_width(T))
        w > 16 && return of_words(T, UInt64[peek(l, at + 8k) for k in 0:w>>3-1])
        return of_bits(T, is_text_pointer(T) ? UInt128(address(pointer_back(l, T_.PtrNothing, peek(l, at) % Int, c))) : peek(l, at, w))
    elseif T isa PData && concrete(T)
        T.instance === nothing || return T.instance
        local vs = Any[take(l, at + offset_of(T, i), t, c) for (i, t) in enumerate(field_types(T))]
        return T.name === NAMES.Tuple ? PTuple(vs, T) : PObj(T, vs)
    end
    err(:ErrorException, string("a C library's memory holds no `", show_type(T), "`"))
end
is_text_pointer(T::PData)::Bool = T.name.name === :Cstring || T.name.name === :Cwstring
function pointer_back(l::Library, T::PData, a::Int, c::Union{Nothing,Crossing})::PPtr
    a == 0 && return PPtr(T, nothing, 0)
    a >> 32 == 0 || return pointed(T, a)                      # (an address of the page's, which the library was given to keep)
    a >= STAND_INS && (a - STAND_INS) >> 4 < length(STOOD_FOR) && return PPtr(T, STOOD_FOR[(a-STAND_INS)>>4+1], a & 15)
    c === nothing || for k in eachindex(c.bases); c.starts[k] <= a <= c.starts[k] + c.sizes[k] && return PPtr(T, c.bases[k], a - c.starts[k]); end
    return PPtr(T, l, a)
end
function copy_out(c::Crossing, a::Int, @nospecialize(b))::Nothing
    local l = c.lib
    if b isa PMem
        local w = mem_width(b)
        if !isempty(b.b); for i in 0:b.n-1; b.b[i+1] = host_peek_byte(l.id, (a + i) % Int32) % UInt8; end
        elseif b.kind > 3; for i in 0:b.n-1; b.w[i+1] = peek(l, a + w * i, w) % UInt64; end
        else; for i in 0:b.n-1; b.v[i+1] = take(l, a + w * i, elem_type(b), c); end; end
    elseif b isa PObj && filled(b.type.name).mutable
        for (i, t) in enumerate(field_types(b.type)); b.f[i] = take(l, a + offset_of(b.type, i), t, c); end
    end
    return nothing
end

# What `unsafe_wrap` makes an array of is a copy. What a program writes to it reaches the library before the next call, or as the function it called
# back returns; the array is its own from then on.
struct View; at::Int; mem::PMem; had::PMem; end
function view_of(l::Library, E::PData, at::Int, n::Int)::PMem
    local all = (local m = new_mem(make_type(T_.Memory, Any[:not_atomic, E, T_.CPU]), n); copy_out(Crossing(l), at, m); m)
    local had = PMem(all.type, n, copy(all.b), copy(all.w), all.kind, copy(all.v), nothing)
    push!(l.views, View(at, all, had))
    return all
end
function write_views(l::Library)::Nothing
    for v_ in l.views
        local v = v_::View
        local m, had = v.mem, v.had; local w = mem_width(m)
        for i in 0:m.n-1
            if !isempty(m.b); m.b[i+1] == had.b[i+1] || host_poke_byte(l.id, (v.at + i) % Int32, Int32(m.b[i+1]))
            elseif m.kind > 3; m.w[i+1] == had.w[i+1] || poke(l, v.at + w * i, UInt128(m.w[i+1]), w)
            else; m.v[i+1] === had.v[i+1] || put_c(Crossing(l), v.at + w * i, m.v[i+1], elem_type(m)); end
        end
    end
    empty!(l.views)
    return nothing
end

# ---- calls --------------------------------------------------------------------------------------------------------------------------------------

"A `ccall` of a function the page has none of its own for: `x` what the call says (`foreign_op`), `a` the type of its result, then its operands."
function outside_call(x::PSvec, a::Vector{Any})
    local n = x.v[1]::Symbol
    length(x.v) < 3 && err(:ErrorException, string("the page has no C function `", n, "`"))
    if n === BY_POINTER
        local f = as_ptr(a[2]).base; local l = f isa CFunction ? f.lib : nothing
        if f isa Callback                                     # one of the program's own, which needs no library between
            local out = call(pushfirst!(a[3:end], f.f))
            return f.result === T_.Nothing ? nothing : out
        end
        l === nothing && err(:ErrorException, "a page can call a C function by its address where `dlsym` or `@cfunction` gave it")
        local n = (f::CFunction).name
        return call_library(l, library_function(l, n), n, a[1], (x.v[3]::PSvec).v, deleteat!(copy(a), 2))
    end
    outside(x.v[2]) || err(:ErrorException, string("the page has no C function `", n, "`"))
    local l = library_of(library_operand(x.v[2]))
    local f = library_function(l, n)
    f < 0 && err(:ErrorException, string("could not load symbol \"", n, "\":\nthe library ", l.name, " has no function of this name"))
    return call_library(l, f, n, a[1], (x.v[3]::PSvec).v, a)
end
"`cglobal` of a name: of a library's that is no part of the page, where its data lies or its function."
function foreign_global(x::PSvec)::PPtr
    local n = x.v[1]::Symbol
    length(x.v) > 1 && outside(x.v[2]) || return foreign_global(n)
    local l = library_of(library_operand(x.v[2]))
    local there = library_symbol(l, n)
    there === nothing && err(:ErrorException, string("could not load symbol \"", n, "\":\nthe library ", l.name, " has nothing of this name"))
    return there
end
"Where a library has what it calls by a name, a function or its data, or nothing."
function library_symbol(l::Library, n::Symbol)::Union{Nothing,PPtr}
    library_function(l, n) >= 0 && return PPtr(T_.PtrNothing, CFunction(n, l), 0)
    for b in codeunits(String(n)); host_byte(Int32(b)); end
    local at = Int(host_data(l.id) % UInt32)
    return at == 0 ? nothing : PPtr(T_.PtrNothing, l, at)
end
struct Passed; kind::Int; bits::UInt64; number::Float64; end
function passed(c::Crossing, @nospecialize(x), @nospecialize(T))::Passed
    T isa PVar && (T = type_of(x))
    T isa PData && T.name === T_.Ptr && return Passed(2, crossed(c, as_ptr(x)) % UInt64, 0.0)
    if T isa PData && bit_width(T) > 0
        local w = bit_width(T); local k = code_of(T)
        k == 14 && return Passed(3, UInt64(0), x::Float64)
        k == 13 && return Passed(4, UInt64(0), Float64(x::Float32))
        is_text_pointer(T) && return Passed(2, crossed(c, as_ptr(x)) % UInt64, 0.0)
        local u = prim_bits(x) % UInt64
        w <= 32 && return Passed(1, k == 2 ? (u % Int8) % UInt64 : k == 4 ? (u % Int16) % UInt64 : u, 0.0)
        w == 64 && return Passed(2, u, 0.0)
    elseif T isa PData && is_bits(T)                          # a struct: of one number, that number; of more, the address of a copy (WebAssembly's C ABI)
        local ts = field_types(T)
        length(ts) == 1 && return passed(c, x isa PTuple ? x.v[1] : (x::PObj).f[1], ts[1])
        local at = allocate(c.lib, size_of(T))
        push!(c.bases, GONE); push!(c.starts, at); push!(c.sizes, 0)
        put_c(c, at, x, T)
        return Passed(2, at % UInt64, 0.0)
    elseif !(T isa PData) || !concrete(T)                     # (a `Ref`, whose pointer the call has by now)
        return Passed(2, crossed(c, as_ptr(x)) % UInt64, 0.0)
    end
    err(:ErrorException, string("a C library cannot be given a `", show_type(T), "`"))
end
pass(p::Passed)::Nothing = p.kind == 1 ? host_give_int(p.bits % Int32) : p.kind == 2 ? host_give_long(p.bits % Int32, (p.bits >> 32) % Int32) : host_give_number(p.number)
function call_library(l::Library, f::Int32, n::Symbol, @nospecialize(rt), ts::Vector{Any}, a::Vector{Any})
    write_views(l)
    local c = Crossing(l)
    local by_address = rt isa PData && bit_width(rt) == 0 && rt !== T_.Nothing && is_bits(rt) && length(field_types(rt)) > 1
    local result = by_address ? allocate(l, size_of(rt)) : 0
    local ps = Passed[passed(c, a[i+1], i <= length(ts) ? ts[i] : type_of(a[i+1])) for i in 1:length(a)-1]
    by_address && host_give_long(result % Int32, Int32(0))
    for p in ps; pass(p); end
    local kind = host_call(f)
    write_views(l)
    if kind < 0
        local e = THROWN_BACK[]
        THROWN_BACK[] = nothing
        kind == -3 && e !== nothing && throw(e)
        err(:ErrorException, kind == -2 ? string("`", n, "` of the library ", l.name, " takes other arguments than these") : string("the library ", l.name, " stopped in `", n, "`"))
    end
    local low, high = host_low(Int32(0)) % UInt32, host_high(Int32(0)) % UInt32; local number = host_number(Int32(0))
    for k in eachindex(c.bases); copy_out(c, c.starts[k], c.bases[k]); end
    local out = by_address ? take(l, result, rt, c) : returned(l, rt, UInt64(low) | UInt64(high) << 32, number, c, n)
    for s in c.starts; release(l, s); end
    by_address && release(l, result)
    return out
end
"What a number that C gave is, of the type Julia says it is."
function returned(l::Library, @nospecialize(T), u::UInt64, number::Float64, c::Union{Nothing,Crossing}, n::Symbol)
    T === T_.Nothing && return nothing
    if T isa PData && T.name === T_.Ptr
        return pointer_back(l, T, u % Int, c)
    elseif T isa PData && bit_width(T) > 0
        local k = code_of(T)
        k == 14 && return number
        k == 13 && return Float32(number)
        is_text_pointer(T) && return of_bits(T, UInt128(address(pointer_back(l, T_.PtrNothing, u % Int, c))))
        return of_bits(T, UInt128(bit_width(T) < 64 ? u & (UInt64(1) << bit_width(T) - UInt64(1)) : u))
    elseif T isa PData && is_bits(T) && length(field_types(T)) == 1
        local x = returned(l, field_types(T)[1], u, number, c, n)
        return T.name === NAMES.Tuple ? PTuple(Any[x], T) : PObj(T, Any[x])
    end
    err(:ErrorException, string("the C function `", n, "` returns a `", show_type(T), "`, which a page cannot read"))
end

# ---- functions of the program's that a library calls (`@cfunction`) ----------------------------------------------------------------------------

const CALLBACKS = Tuple{Callback,Library}[]
const MADE_FOR = IdDict{Any,Vector{Callback}}()
"What `@cfunction` makes of a function, `e` its expression: the same for the same types."
function callback(@nospecialize(f), @nospecialize(e))::Callback
    local a = array_elems((e::PObj).f[2]::PObj)
    local result, params = a[3], (a[4]::PSvec).v
    local all = get!(() -> Callback[], MADE_FOR, f)
    for b in all; same_type(b.result, result) && length(b.params) == length(params) && same_types(b.params, params) && return b; end
    push!(all, Callback(f, result, params, Dict{Int32,Int}()))
    return last(all)
end
const THROWN_BACK = Ref{Any}(nothing)                        # what one threw, on its way out through the library
letter(@nospecialize(T))::Char = T === T_.Nothing ? 'v' : !(T isa PData) || !concrete(T) ? 'l' : code_of(T) == 14 ? 'd' : code_of(T) == 13 ? 'f' : 0 < bit_width(T) <= 32 ? 'i' :
    bit_width(T) == 64 || T.name === T_.Ptr ? 'l' : err(:ErrorException, string("a C library cannot call a function of a `", show_type(T), "`"))
"Where a library's table of functions has one of the program's: put there the first time."
function callback_place(l::Library, b::Callback)::Int
    get!(b.places, l.id) do
        push!(CALLBACKS, (b, l))
        host_byte(Int32(letter(b.result)))
        for t in b.params; host_byte(Int32(letter(t))); end
        Int(host_callback(l.id, (length(CALLBACKS) - 1) % Int32))
    end
end
const CALLED_FROM = Ref{Union{Nothing,Library}}(nothing)     # the library that a function of the program's is called by, as it runs
"""
What C's `malloc` gives: memory of the page's, or, in a function a library calls, of that library's. The library may have asked for it
to use it itself (zlib does, of CodecZlib).
"""
function allocated(T::PData, n::Int, zeros::Bool = false)::PPtr
    local l = CALLED_FROM[]
    l === nothing && return PPtr(T, new_mem(T_.MemoryUInt8, n), 0)
    local a = allocate(l, n)
    zeros && for i in 0:8:n-1; poke(l, a + i, UInt128(0), min(8, n - i)); end
    return PPtr(T, l, a)
end
function allocated_again(T::PData, p::PPtr, n::Int)::PPtr
    local b = p.base
    if b isa Library
        host_give_long(p.at % Int32, Int32(0)); host_give_long(max(n, 8) % Int32, Int32(0))
        host_call(library_function(b, :realloc)) == 2 || err(:OutOfMemoryError)
        return PPtr(T, b, Int(host_low(Int32(0)) % UInt32))
    end
    b === nothing && return allocated(T, n)
    local old = b::PMem; local new = new_mem(T_.MemoryUInt8, n)
    for i in 0:min(n, old.n)-1; new.b[i+1] = old.b[i+1]; end
    return PPtr(T, new, 0)
end
"C's `free`: the page's memory is collected, a library's is given back to it."
freed(p::PPtr)::Nothing = (local b = p.base; b isa Library && p.at != 0 && release(b, p.at); nothing)
"A library calls one (src/fast.mjs): its arguments are with the browser, which is given the result; 1 where it threw."
function called_back(k::Int32)::Int32
    local b, l = CALLBACKS[k+1]
    local before = CALLED_FROM[]
    CALLED_FROM[] = l
    try
        local args = Any[b.f]
        for (i, T) in enumerate(b.params)
            local j = (i - 1) % Int32
            push!(args, returned(l, T, UInt64(host_low(j) % UInt32) | UInt64(host_high(j) % UInt32) << 32, host_number(j), nothing, :callback))
        end
        local out = call(args)
        write_views(l)
        b.result === T_.Nothing || pass(passed(Crossing(l), out, b.result))
        CALLED_FROM[] = before
        return Int32(0)
    catch e
        CALLED_FROM[] = before
        THROWN_BACK[] = e isa PageThrow ? e : PageThrow(host_error(e))
        return Int32(1)
    end
end
