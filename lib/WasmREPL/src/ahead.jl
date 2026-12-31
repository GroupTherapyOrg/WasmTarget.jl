# Optimized code compiled ahead of time. Native Julia's parser, lowering, inference and optimizer are machine code in its system image, made by
# the compiler they are; here `build/ahead.jl` writes each body the image holds as a function over the page's own objects, and WasmTarget
# compiles those with the rest of this runtime. The image says which function a body has (`PCode.fast` below 0). A body whose code was dropped, or
# has no function, is run by the interpreter.
#
# A function is given the constants of its body, in the order `gather!` meets them, then the static parameters, then the arguments it uses.

"Whether the written function takes this constant from the body, and does not hold it itself."
held(@nospecialize(x))::Bool = !(x isa Prim || x isa Nothing || x isa Symbol || x isa Undef || x isa PIntrinsic || x isa PBuiltin)
gathers(o::Op)::Bool = o.code == O_CONST ? held(o.x) : o.code == O_GLOBAL || o.code == O_CALL || o.code == O_INVOKE
function gather!(k::Vector{Any}, o::Op)::Nothing
    gathers(o) && push!(k, o.x)
    for a in o.args; gather!(k, a); end
    return nothing
end
function consts_of(c::PCode)::Vector{Any}
    local had = c.consts
    had === nothing || return had
    local k = Any[]
    for o in c.ops; gather!(k, o); end
    c.consts = k
    return k
end
"The constants of a settled callee's own function, or nothing where it has none, or no longer."
function ahead_of(s::PSpec)::Union{Nothing,Vector{Any}}
    s.valid || return nothing
    local c = s.code
    c === nothing && return nothing
    local code = c isa PCode ? c : spec_code(s)
    return code.fast < 0 ? consts_of(code) : nothing
end
# (both are defined again by the file build/ahead.jl writes)
"The build that wrote the functions: the image has the same number, or its bodies are interpreted."
ahead_build()::UInt = UInt(0)
"Whether a body has a function: of the thousands the image holds, those that ran often while the image was tried (build/select.jl)."
has_ahead(id::Int)::Bool = false
run_ahead(id::Int, k::Vector{Any}, sp::Vector{Any}, a::Vector{Any}) = err(:ErrorException, string("no function ", id))

# ---- what the functions call ----------------------------------------------------------------------------------------------------------

@noinline unreachable_code()::Union{} = err(:ErrorException, "unreachable code was reached")
@noinline page_throw(@nospecialize(x))::Union{} = (WHERE[] = copy(STACK); throw(PageThrow(x)))
function global_of(b0::PBinding)
    local b = b0.kind == IMPORT ? b0.target::PBinding : b0
    local v = b.kind == CONST ? b.value : binding_value(b)
    v isa Undef && undef_var(b0)
    return v
end
function sparam_of(sp::Vector{Any}, i::Int)
    local v = sp[i]
    v isa PVar && err(:UndefVarError, v.name, NOW, :static_parameter)
    return v
end
"A field of an object of a known type, which has it; and one that may not be set."
@inline field(x::PObj, i::Int) = @inbounds x.f[i]
@inline set_at!(x::PObj, i::Int, @nospecialize(v))::Nothing = (@inbounds x.f[i] = v; nothing)
@noinline function field_of(x::PObj, i::Int)
    local v = x.f[i]
    v isa Undef && return late_field(x, i)
    return v
end
"A field of a value whose type only the call tells: most places read a field of one type."
function field_at_site(s::Site, @nospecialize(x), name::Symbol)
    if x isa PObj
        if s.type !== x.type
            local i = field_at(x.type, name)
            1 <= i <= length(x.f) || return get_field(x, name)
            s.type = x.type; s.at = i
        end
        local v = x.f[s.at]
        return v isa Undef ? get_field(x, name) : v
    end
    return x isa PModule ? global_value(x, name) : get_field(x, name)
end
@noinline function element(x::PTuple, i::Int)
    1 <= i <= length(x.v) || bounds(x, i)
    return x.v[i]
end
@noinline function svec_at(x::PSvec, i::Int)
    1 <= i <= length(x.v) || bounds(x, i)
    return x.v[i]
end
@noinline function ref_at(r::PRef, i::Int)::PRef
    local at = r.at + i - 1
    0 <= at < r.mem.n || bounds(r, i)
    return PRef(r.type, r.mem, at)
end
@noinline function read_ref(r::PRef)
    r.at < r.mem.n || bounds(r.mem, 1)
    local v = mem_get(r.mem, r.at)
    v isa Undef && err(:UndefRefError)
    return v
end
@noinline function read_byte(r::PRef)::UInt8
    r.at < r.mem.n || bounds(r.mem, 1)
    return r.mem.b[r.at+1]
end
"Store a value known to be of the memory's element type."
@noinline function write_ref(r::PRef, @nospecialize(v))::Nothing
    r.at < r.mem.n || bounds(r.mem, 1)
    mem_set!(r.mem, r.at, v)
    return nothing
end
@noinline function write_byte(r::PRef, v::UInt8)::Nothing
    r.at < r.mem.n || bounds(r.mem, 1)
    r.mem.b[r.at+1] = v
    return nothing
end
# (an element read or written where it is found, with no reference made)
@noinline function read_at(r::PRef, i::Int)
    local m = r.mem; local at = r.at + i - 1
    0 <= at < m.n || bounds(r, i)
    local v = mem_get(m, at)
    v isa Undef && err(:UndefRefError)
    return v
end
@noinline function read_byte_at(r::PRef, i::Int)::UInt8
    local m = r.mem; local at = r.at + i - 1
    0 <= at < m.n || bounds(r, i)
    return m.b[at+1]
end
@noinline function write_at(r::PRef, i::Int, @nospecialize(v))::Nothing
    local m = r.mem; local at = r.at + i - 1
    0 <= at < m.n || bounds(r, i)
    mem_set!(m, at, v)
    return nothing
end
@noinline function write_byte_at(r::PRef, i::Int, v::UInt8)::Nothing
    local m = r.mem; local at = r.at + i - 1
    0 <= at < m.n || bounds(r, i)
    m.b[at+1] = v
    return nothing
end
function checked_isa(@nospecialize(x), @nospecialize(T))
    is_a(x, T) || type_error(:typeassert, T, x)
    return x
end
# The arguments of a call as the interpreter takes them, made in one place for each count: a function of its own arrays has code for each, and the
# whole-program analysis follows each by itself.
@noinline pack0()::Vector{Any} = Any[]
@noinline pack1(@nospecialize(x1))::Vector{Any} = Any[x1]
@noinline pack2(@nospecialize(x1), @nospecialize(x2))::Vector{Any} = Any[x1, x2]
@noinline pack3(@nospecialize(x1), @nospecialize(x2), @nospecialize(x3))::Vector{Any} = Any[x1, x2, x3]
@noinline pack4(@nospecialize(x1), @nospecialize(x2), @nospecialize(x3), @nospecialize(x4))::Vector{Any} = Any[x1, x2, x3, x4]
@noinline pack5(@nospecialize(x1), @nospecialize(x2), @nospecialize(x3), @nospecialize(x4), @nospecialize(x5))::Vector{Any} = Any[x1, x2, x3, x4, x5]
@noinline pack6(@nospecialize(x1), @nospecialize(x2), @nospecialize(x3), @nospecialize(x4), @nospecialize(x5), @nospecialize(x6))::Vector{Any} = Any[x1, x2, x3, x4, x5, x6]
@noinline pack7(@nospecialize(x1), @nospecialize(x2), @nospecialize(x3), @nospecialize(x4), @nospecialize(x5), @nospecialize(x6), @nospecialize(x7))::Vector{Any} = Any[x1, x2, x3, x4, x5, x6, x7]
@noinline pack8(@nospecialize(x1), @nospecialize(x2), @nospecialize(x3), @nospecialize(x4), @nospecialize(x5), @nospecialize(x6), @nospecialize(x7), @nospecialize(x8))::Vector{Any} = Any[x1, x2, x3, x4, x5, x6, x7, x8]
@noinline pack9(@nospecialize(x1), @nospecialize(x2), @nospecialize(x3), @nospecialize(x4), @nospecialize(x5), @nospecialize(x6), @nospecialize(x7), @nospecialize(x8), @nospecialize(x9))::Vector{Any} = Any[x1, x2, x3, x4, x5, x6, x7, x8, x9]
@noinline pack10(@nospecialize(x1), @nospecialize(x2), @nospecialize(x3), @nospecialize(x4), @nospecialize(x5), @nospecialize(x6), @nospecialize(x7), @nospecialize(x8), @nospecialize(x9), @nospecialize(x10))::Vector{Any} = Any[x1, x2, x3, x4, x5, x6, x7, x8, x9, x10]
@noinline pack11(@nospecialize(x1), @nospecialize(x2), @nospecialize(x3), @nospecialize(x4), @nospecialize(x5), @nospecialize(x6), @nospecialize(x7), @nospecialize(x8), @nospecialize(x9), @nospecialize(x10), @nospecialize(x11))::Vector{Any} = Any[x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11]
@noinline pack12(@nospecialize(x1), @nospecialize(x2), @nospecialize(x3), @nospecialize(x4), @nospecialize(x5), @nospecialize(x6), @nospecialize(x7), @nospecialize(x8), @nospecialize(x9), @nospecialize(x10), @nospecialize(x11), @nospecialize(x12))::Vector{Any} = Any[x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12]
@noinline pack13(@nospecialize(x1), @nospecialize(x2), @nospecialize(x3), @nospecialize(x4), @nospecialize(x5), @nospecialize(x6), @nospecialize(x7), @nospecialize(x8), @nospecialize(x9), @nospecialize(x10), @nospecialize(x11), @nospecialize(x12), @nospecialize(x13))::Vector{Any} = Any[x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13]
@noinline pack14(@nospecialize(x1), @nospecialize(x2), @nospecialize(x3), @nospecialize(x4), @nospecialize(x5), @nospecialize(x6), @nospecialize(x7), @nospecialize(x8), @nospecialize(x9), @nospecialize(x10), @nospecialize(x11), @nospecialize(x12), @nospecialize(x13), @nospecialize(x14))::Vector{Any} = Any[x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14]
@noinline pack15(@nospecialize(x1), @nospecialize(x2), @nospecialize(x3), @nospecialize(x4), @nospecialize(x5), @nospecialize(x6), @nospecialize(x7), @nospecialize(x8), @nospecialize(x9), @nospecialize(x10), @nospecialize(x11), @nospecialize(x12), @nospecialize(x13), @nospecialize(x14), @nospecialize(x15))::Vector{Any} = Any[x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15]
@noinline pack16(@nospecialize(x1), @nospecialize(x2), @nospecialize(x3), @nospecialize(x4), @nospecialize(x5), @nospecialize(x6), @nospecialize(x7), @nospecialize(x8), @nospecialize(x9), @nospecialize(x10), @nospecialize(x11), @nospecialize(x12), @nospecialize(x13), @nospecialize(x14), @nospecialize(x15), @nospecialize(x16))::Vector{Any} = Any[x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16]
