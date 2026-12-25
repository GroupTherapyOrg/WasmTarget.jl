# libpcre2-8's functions, the ones Base's PCRE module calls (julia/base/pcre.jl), over PCRE2 10.44 itself, the version Julia
# links: its C compiled to wasm (dev/clib/build.sh) and linked into the program (src/julia/wasm_link.jl). Base's own
# `Regex`, `match`, `eachmatch`, `replace` and the rest are compiled as Base wrote them; each function here is the port one of
# their foreign calls names (src/julia/subset.jl runtime_port_rows).
#
# The design is WasmCompat.jl's (ext/WasmCompatPCRE2Ext.jl, JuliaWASM, MIT). PCRE2 keeps a memory of its own, and its pointers
# are addresses in it: patterns and subjects are copied in and results copied out. What Base holds stays Julia's: a compiled
# pattern is a `pcre2_real_code_8` object and the match data a `pcre2_real_match_data_8`, each by the pointer of the object, and
# the ovector and the name table Base reads through pointers are Julia arrays, copied from PCRE2's memory. Three things differ
# from a native call:
#
# - No JIT. Base compiles every pattern with MATCH_INVALID_UTF, and without the JIT PCRE2 then checks the subject's UTF-8 on every
#   match from the start offset to its end, so `eachmatch` over a long subject would take quadratic time. A subject is checked
#   once, when it is copied in; a valid one is matched, at a character boundary, by a twin of the pattern compiled without that
#   option, which is told not to check. Natively the JIT refuses `\C` in UTF mode, and so does pcre2_jit_compile_8 here.
# - A subject stays in PCRE2's memory until another is matched; pcre2_substring_copy_bynumber_8 copies from the subject Base
#   passed, which Base keeps while it uses the match data.
# - A module runs no finalizer, so no Regex frees its pattern: compiled patterns are kept by pattern and options, and each is
#   compiled once.

# PCRE2's functions, on wasm32: addresses and sizes are 32 bits (src/julia/runtime/c_library.jl)
@quarantine pin"julia/base/pcre.jl:155 compile" "PCRE2's own function, on wasm32, whose pointers and sizes are 32 bits" Core.UInt32 pcre2_lib_compile(pattern::UInt32, len::UInt32, options::UInt32, errorcode::UInt32, erroroffset::UInt32, ccontext::UInt32)::UInt32 =
    ccall((:pcre2_compile_8, "julia_c"), UInt32, (UInt32, UInt32, UInt32, UInt32, UInt32, UInt32), pattern, len, options, errorcode, erroroffset, ccontext)
@quarantine pin"julia/base/pcre.jl:129 info" "PCRE2's own function, on wasm32, whose pointers and sizes are 32 bits" Core.UInt32 pcre2_lib_pattern_info(code::UInt32, what::UInt32, where_::UInt32)::Int32 =
    ccall((:pcre2_pattern_info_8, "julia_c"), Int32, (UInt32, UInt32, UInt32), code, what, where_)
@quarantine pin"julia/base/pcre.jl:226 create_match_data" "PCRE2's own function, on wasm32, whose pointers and sizes are 32 bits" Core.UInt32 pcre2_lib_match_data_create(code::UInt32, gcontext::UInt32)::UInt32 =
    ccall((:pcre2_match_data_create_from_pattern_8, "julia_c"), UInt32, (UInt32, UInt32), code, gcontext)
@quarantine pin"julia/base/pcre.jl:226 create_match_data" "PCRE2's own function, on wasm32, whose pointers and sizes are 32 bits" Core.UInt32 pcre2_lib_match_data_free(md::UInt32)::Nothing =
    ccall((:pcre2_match_data_free_8, "julia_c"), Cvoid, (UInt32,), md)
@quarantine pin"julia/base/pcre.jl:149 ovec_ptr" "PCRE2's own function, on wasm32, whose pointers and sizes are 32 bits" Core.UInt32 pcre2_lib_ovector_pointer(md::UInt32)::UInt32 =
    ccall((:pcre2_get_ovector_pointer_8, "julia_c"), UInt32, (UInt32,), md)
@quarantine pin"julia/base/pcre.jl:143 ovec_length" "PCRE2's own function, on wasm32, whose pointers and sizes are 32 bits" Core.UInt32 pcre2_lib_ovector_count(md::UInt32)::UInt32 =
    ccall((:pcre2_get_ovector_count_8, "julia_c"), UInt32, (UInt32,), md)
@quarantine pin"julia/base/pcre.jl:204 _exec" "PCRE2's own function, on wasm32, whose pointers and sizes are 32 bits" Core.UInt32 pcre2_lib_match(code::UInt32, subject::UInt32, len::UInt32, start::UInt32, options::UInt32, md::UInt32, mcontext::UInt32)::Int32 =
    ccall((:pcre2_match_8, "julia_c"), Int32, (UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32), code, subject, len, start, options, md, mcontext)
@quarantine pin"julia/base/pcre.jl:239 substring_length_bynumber" "PCRE2's own function, on wasm32, whose pointers and sizes are 32 bits" Core.UInt32 pcre2_lib_substring_length(md::UInt32, number::UInt32, len::UInt32)::Int32 =
    ccall((:pcre2_substring_length_bynumber_8, "julia_c"), Int32, (UInt32, UInt32, UInt32), md, number, len)
@quarantine pin"julia/base/pcre.jl:233 substring_number_from_name" "PCRE2's own function, on wasm32, whose pointers and sizes are 32 bits" Core.UInt32 pcre2_lib_substring_number(code::UInt32, name::UInt32)::Int32 =
    ccall((:pcre2_substring_number_from_name_8, "julia_c"), Int32, (UInt32, UInt32), code, name)
@quarantine pin"julia/base/pcre.jl:190 err_message" "PCRE2's own function, on wasm32, whose pointers and sizes are 32 bits" Core.UInt32 pcre2_lib_error_message(errorcode::Int32, buffer::UInt32, len::UInt32)::Int32 =
    ccall((:pcre2_get_error_message_8, "julia_c"), Int32, (Int32, UInt32, UInt32), errorcode, buffer, len)

# a compiled pattern: PCRE2's address of it, what it was compiled from, its twin without MATCH_INVALID_UTF (state 0 not compiled, 1
# compiled, -1 none), what pcre2_jit_compile_8 answers, and its name table once copied
@quarantine pin"julia/base/regex.jl:23 Regex" "PCRE2's compiled pattern, which Base's Regex holds by a pointer" Core.String mutable struct pcre2_real_code_8
    const address::UInt32
    const pattern::String
    const options::UInt32
    twin::UInt32
    twin_state::Int8
    const jit::Cint
    nametable::Union{Nothing,Vector{UInt8}}
end
# match data: PCRE2's address of it and of its ovector, Julia's copy of the ovector, and the subject last matched
@quarantine pin"julia/base/regex.jl:629 RegexAndMatchData" "PCRE2's match data, which Base holds by a pointer" Core.Ptr mutable struct pcre2_real_match_data_8
    address::UInt32
    const ovector_address::UInt32
    const ovector::Vector{UInt}
    subject::Ptr{UInt8}
end
# the module's one PCRE2: 64 bytes for out-parameters, every compiled pattern, and the subject in PCRE2's memory with its
# length, address, room and whether it is valid UTF-8
@quarantine pin"julia/base/regex.jl:23 Regex" "what a process keeps in malloc'd memory for PCRE2 is kept for the module's one instance" Core.Ptr mutable struct pcre2_state_t
    scratch::UInt32
    const codes::Dict{Tuple{String,UInt32},pcre2_real_code_8}
    subject::Ptr{UInt8}
    len::UInt
    address::UInt32
    room::UInt
    valid::Bool
end
@quarantine pin"julia/base/pcre.jl:34 get_local_match_context" "PCRE2's state of a module's one instance" Core.Ptr const pcre2_state =
    pcre2_state_t(0x00000000, Dict{Tuple{String,UInt32},pcre2_real_code_8}(), Ptr{UInt8}(0), UInt(0), 0x00000000, UInt(0), false)
@quarantine pin"julia/base/pcre.jl:155 compile" "an out-parameter of PCRE2's is a place in its own memory" Core.UInt32 @noinline function pcre2_scratch()::UInt32
    pcre2_state.scratch == 0 && (pcre2_state.scratch = c_malloc(UInt32(64)))
    return pcre2_state.scratch
end
@quarantine pin"julia/base/pcre.jl:155 compile" "a pattern is compiled from a copy in PCRE2's memory, freed after; the address, or 0 with the error's code and offset in the scratch" Base.max @noinline function pcre2_compile_text(pattern::Ptr{UInt8}, n::Int, options::UInt32)::UInt32
    local text = c_malloc(max(n, 1) % UInt32)
    c_copy_in(text, pattern, n)
    local s = pcre2_scratch()
    local address = pcre2_lib_compile(text, n % UInt32, options, s, s + UInt32(4), UInt32(0))
    c_free(text)
    return address
end
@quarantine pin"julia/base/pcre.jl:129 info" "a pattern's 32-bit property, read through PCRE2's memory; 0 where it has none" Core.UInt32 function pcre2_info32(address::UInt32, what::UInt32)::UInt32
    local s = pcre2_scratch()
    c_store64(s, UInt64(0))
    return pcre2_lib_pattern_info(address, what, s) == 0 ? c_load32(s) : UInt32(0)
end
@quarantine pin"julia/base/pcre.jl:155 compile" "the compiled pattern a pointer Base holds is of" Base.unsafe_pointer_to_objref pcre2_code(p::Ptr{Cvoid})::pcre2_real_code_8 = Runtime.unsafe_cast(pcre2_real_code_8, unsafe_pointer_to_objref(p))
@quarantine pin"julia/base/pcre.jl:226 create_match_data" "the match data a pointer Base holds is of" Base.unsafe_pointer_to_objref pcre2_match_data(p::Ptr{Cvoid})::pcre2_real_match_data_8 = Runtime.unsafe_cast(pcre2_real_match_data_8, unsafe_pointer_to_objref(p))

@quarantine pin"julia/base/pcre.jl:155 compile" "libpcre2-8's pcre2_compile_8, run in PCRE2's own memory" Base.unsafe_string @noinline function pcre2_compile_8(pattern::Ptr{UInt8}, len::UInt, options::UInt32, errorcode::Ptr{Cint}, erroroffset::Ptr{UInt}, ccontext::Ptr{Cvoid})::Ptr{Cvoid}
    local text = unsafe_string(pattern, len)
    local held = get(pcre2_state.codes, (text, options), nothing)
    held === nothing || return pointer_from_objref(held)
    local address = pcre2_compile_text(pattern, Int(len), options)
    if address == 0
        local s = pcre2_scratch()
        unsafe_store!(errorcode, reinterpret(Int32, c_load32(s)))
        unsafe_store!(erroroffset, UInt(c_load32(s + UInt32(4))))
        return C_NULL
    end
    # the JIT does not support \C in UTF mode, natively an error of pcre2_jit_compile_8
    local utf = pcre2_info32(address, Base.PCRE.INFO_ALLOPTIONS) & Base.PCRE.UTF != 0
    local jit = utf && pcre2_info32(address, Base.PCRE.INFO_HASBACKSLASHC) != 0 ? Cint(-68) #= PCRE2_ERROR_JIT_UNSUPPORTED =# : Base.PCRE.ERROR_JIT_BADOPTION
    local code = pcre2_real_code_8(address, text, options, UInt32(0), Int8(0), jit, nothing)
    pcre2_state.codes[(text, options)] = code
    return pointer_from_objref(code)
end
@quarantine pin"julia/base/pcre.jl:170 jit_compile" "libpcre2-8's pcre2_jit_compile_8: a module has no JIT, which Base takes as PCRE2 built without one" Core.Int32 @noinline pcre2_jit_compile_8(code::Ptr{Cvoid}, options::UInt32)::Cint = pcre2_code(code).jit
@quarantine pin"julia/base/pcre.jl:155 compile" "libpcre2-8's pcre2_code_free_8: a compiled pattern is kept for the next Regex of its pattern and options" Core.Nothing @noinline pcre2_code_free_8(code::Ptr{Cvoid})::Nothing = nothing
@quarantine pin"julia/base/pcre.jl:155 compile" "a pattern compiled without MATCH_INVALID_UTF, for subjects known valid; 0 where there is none" Base.pointer @noinline function pcre2_twin(c::pcre2_real_code_8)::UInt32
    if c.twin_state == 0
        # MATCH_INVALID_UTF alone means UTF mode, which the twin keeps
        local options = (c.options & ~Base.PCRE.MATCH_INVALID_UTF) | Base.PCRE.UTF
        c.twin = pcre2_compile_text(pointer(c.pattern), ncodeunits(c.pattern), options)
        c.twin_state = c.twin == 0 ? Int8(-1) : Int8(1)
    end
    return c.twin
end
@quarantine pin"julia/base/pcre.jl:259 capture_names" "a pattern's name table, copied from PCRE2's memory once" Base.Vector @noinline function pcre2_nametable(c::pcre2_real_code_8)::Vector{UInt8}
    local held = c.nametable
    held === nothing || return held
    local n = Int(pcre2_info32(c.address, Base.PCRE.INFO_NAMECOUNT)) * Int(pcre2_info32(c.address, Base.PCRE.INFO_NAMEENTRYSIZE))
    local table = pcre2_info32(c.address, Base.PCRE.INFO_NAMETABLE)
    local copied = Vector{UInt8}(undef, n)
    for i in 1:n
        copied[i] = c_load8(table + ((i - 1) % UInt32)) % UInt8
    end
    c.nametable = copied
    return copied
end
@quarantine pin"julia/base/pcre.jl:129 info" "libpcre2-8's pcre2_pattern_info_8, its answer widened to the size it has natively: a size_t for the sizes, a pointer for the name table" Base.unsafe_store! @noinline function pcre2_pattern_info_8(code::Ptr{Cvoid}, what::UInt32, where_::Ptr{Cvoid})::Cint
    local c = pcre2_code(code)
    if what == Base.PCRE.INFO_NAMETABLE
        unsafe_store!(Ptr{Ptr{UInt8}}(where_), pointer(pcre2_nametable(c)))
        return Cint(0)
    end
    local s = pcre2_scratch()
    c_store64(s, UInt64(0))
    local rc = pcre2_lib_pattern_info(c.address, what, s)
    rc == 0 || return rc
    if what == Base.PCRE.INFO_SIZE || what == Base.PCRE.INFO_FRAMESIZE || what == Base.PCRE.INFO_JITSIZE
        unsafe_store!(Ptr{UInt}(where_), UInt(c_load32(s)))
    else
        unsafe_store!(Ptr{UInt32}(where_), c_load32(s))
    end
    return Cint(0)
end
@quarantine pin"julia/base/pcre.jl:233 substring_number_from_name" "libpcre2-8's pcre2_substring_number_from_name_8, the name a copy in PCRE2's memory" Base.unsafe_string @noinline function pcre2_substring_number_from_name_8(code::Ptr{Cvoid}, name::Cstring)::Cint
    local text = unsafe_string(name)
    local n = ncodeunits(text)
    local a = c_malloc((n + 1) % UInt32)
    c_copy_in(a, pointer(text), n)
    c_store8(a + (n % UInt32), UInt32(0))
    local rc = pcre2_lib_substring_number(pcre2_code(code).address, a)
    c_free(a)
    return rc
end
# the subject in PCRE2's memory, copied unless it is the one last matched: a string's bytes do not change, and the pointer held
# here keeps the string
@quarantine pin"julia/base/pcre.jl:204 _exec" "a subject is matched from a copy in PCRE2's memory, its UTF-8 checked once" Base.isvalid @noinline function pcre2_stage(subject::Ptr{UInt8}, len::UInt)::Nothing
    local st = pcre2_state
    st.room != 0 && st.len == len && st.subject == subject && return nothing
    if st.room == 0 || st.room < len
        st.room == 0 || c_free(st.address)
        st.room = max(len, UInt(64))
        st.address = c_malloc(st.room % UInt32)
    end
    local ascii = c_copy_in(st.address, subject, Int(len))
    st.valid = ascii || isvalid(unsafe_string(subject, len))
    st.subject = subject
    st.len = len
    return nothing
end
@quarantine pin"julia/base/pcre.jl:226 create_match_data" "libpcre2-8's pcre2_match_data_create_from_pattern_8, with Julia's copy of the ovector Base reads" Base.pointer_from_objref @noinline function pcre2_match_data_create_from_pattern_8(code::Ptr{Cvoid}, gcontext::Ptr{Cvoid})::Ptr{Cvoid}
    local md = pcre2_lib_match_data_create(pcre2_code(code).address, UInt32(0))
    md == 0 && return C_NULL
    local ovector = Vector{UInt}(undef, 2 * Int(pcre2_lib_ovector_count(md)))
    return pointer_from_objref(pcre2_real_match_data_8(md, pcre2_lib_ovector_pointer(md), ovector, Ptr{UInt8}(0)))
end
@quarantine pin"julia/base/pcre.jl:220 exec_r_data" "libpcre2-8's pcre2_match_data_free_8" Core.UInt32 @noinline function pcre2_match_data_free_8(match_data::Ptr{Cvoid})::Nothing
    local d = pcre2_match_data(match_data)
    d.address == 0 || pcre2_lib_match_data_free(d.address)
    d.address = UInt32(0)
    return nothing
end
@quarantine pin"julia/base/pcre.jl:143 ovec_length" "libpcre2-8's pcre2_get_ovector_count_8" Core.UInt32 @noinline pcre2_get_ovector_count_8(match_data::Ptr{Cvoid})::UInt32 = (length(pcre2_match_data(match_data).ovector) >> 1) % UInt32
@quarantine pin"julia/base/pcre.jl:149 ovec_ptr" "libpcre2-8's pcre2_get_ovector_pointer_8: the ovector copied, an unset group's offsets widened from 32 bits" Base.pointer @noinline function pcre2_get_ovector_pointer_8(match_data::Ptr{Cvoid})::Ptr{UInt}
    local d = pcre2_match_data(match_data)
    local v = d.ovector
    for k in 1:length(v) >> 1
        local w = c_load64(d.ovector_address + ((8 * (k - 1)) % UInt32))
        local from, to = w % UInt32, (w >> 32) % UInt32
        v[2k - 1] = from == typemax(UInt32) ? Base.PCRE.UNSET : UInt(from)
        v[2k] = to == typemax(UInt32) ? Base.PCRE.UNSET : UInt(to)
    end
    return pointer(v)
end
@quarantine pin"julia/base/pcre.jl:204 _exec" "libpcre2-8's pcre2_match_8 over the subject's copy, by the pattern's twin where the subject is valid UTF-8 and the match starts at a character" Base.min @noinline function pcre2_match_8(code::Ptr{Cvoid}, subject::Ptr{UInt8}, len::UInt, start::UInt, options::UInt32, match_data::Ptr{Cvoid}, mcontext::Ptr{Cvoid})::Cint
    local c = pcre2_code(code)
    local d = pcre2_match_data(match_data)
    pcre2_stage(subject, len)
    local address, flags = c.address, options
    if pcre2_state.valid && c.options & Base.PCRE.MATCH_INVALID_UTF != 0 && (start >= len || unsafe_load(subject, start + 1) & 0xc0 != 0x80)
        local twin = pcre2_twin(c)
        twin == 0 || ((address, flags) = (twin, options | Base.PCRE.NO_UTF_CHECK))
    end
    d.subject = subject
    return pcre2_lib_match(address, pcre2_state.address, len % UInt32, min(start, UInt(typemax(UInt32))) % UInt32, flags, d.address, UInt32(0))
end
@quarantine pin"julia/base/pcre.jl:239 substring_length_bynumber" "libpcre2-8's pcre2_substring_length_bynumber_8" Base.unsafe_store! @noinline function pcre2_substring_length_bynumber_8(match_data::Ptr{Cvoid}, number::Cint, len::Ptr{UInt})::Cint
    local s = pcre2_scratch()
    local rc = pcre2_lib_substring_length(pcre2_match_data(match_data).address, reinterpret(UInt32, number), s)
    rc == 0 && unsafe_store!(len, UInt(c_load32(s)))
    return rc
end
@quarantine pin"julia/base/pcre.jl:250 substring_copy_bynumber" "libpcre2-8's pcre2_substring_copy_bynumber_8, from the subject Base matched" Base.unsafe_copyto! @noinline function pcre2_substring_copy_bynumber_8(match_data::Ptr{Cvoid}, number::UInt32, buffer::Ptr{UInt8}, bufflen::Ptr{UInt})::Cint
    local d = pcre2_match_data(match_data)
    local s = pcre2_scratch()
    local rc = pcre2_lib_substring_length(d.address, number, s)
    rc < 0 && return rc
    local size = UInt(c_load32(s))
    size + 1 > unsafe_load(bufflen) && return Base.PCRE.ERROR_NOMEMORY
    local left = Int(c_load32(d.ovector_address + UInt32(8) * number))
    unsafe_copyto!(buffer, d.subject + left, Int(size))
    unsafe_store!(buffer, 0x00, Int(size) + 1)
    unsafe_store!(bufflen, size)
    return Cint(0)
end
@quarantine pin"julia/base/pcre.jl:190 err_message" "libpcre2-8's pcre2_get_error_message_8, the message copied out with its NUL, cut to the buffer as C's is" Base.unsafe_store! @noinline function pcre2_get_error_message_8(errorcode::Cint, buffer::Ptr{UInt8}, bufflen::UInt)::Cint
    local n = min(bufflen, UInt(typemax(UInt32))) % UInt32
    local text = c_malloc(max(n, UInt32(1)))
    local rc = pcre2_lib_error_message(errorcode, text, n)
    local m = rc >= 0 ? Int(rc) + 1 : rc == Base.PCRE.ERROR_NOMEMORY ? Int(n) : 0
    for k in 1:m
        unsafe_store!(buffer, c_load8(text + ((k - 1) % UInt32)) % UInt8, k)
    end
    c_free(text)
    return rc
end
