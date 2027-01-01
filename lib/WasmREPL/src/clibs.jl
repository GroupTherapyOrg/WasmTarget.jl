# The C libraries Base calls: GMP for big integers, PCRE2 for regular expressions. The runtime calls the same libraries by its own Julia,
# which WasmTarget compiles with ports of them.

# ---- GMP: a number is read out of its page object, worked on as this Julia's own, and written back ---------------------------------------

const MPZ = Base.GMP.MPZ
big_object(@nospecialize(x))::PObj = as_ptr(x).base::PObj
function read_big(@nospecialize(x))::BigInt
    local o = big_object(x)
    local size = Int(o.f[2]::Int32); local n = abs(size)
    local out = BigInt(0)
    n == 0 && return out
    local d = o.f[3]::PPtr
    MPZ.realloc2!(out, 64n)
    for i in 1:n; unsafe_store!(out.d, load(d, T_.prims[9]::PData, i - 1)::UInt64, i); end
    out.size = size
    return out
end
"Write a number back, with room for `bits` of it at least."
function write_big!(@nospecialize(x), v::BigInt, bits::Int = 1)::Nothing
    local o = big_object(x); local n = abs(Int(v.size))
    local room = max(n, (bits + 63) >> 6, 1)
    local m = new_mem(make_type(T_.Memory, Any[:not_atomic, T_.prims[9], T_.CPU]), room)
    GC.@preserve v for i in 1:n; m.w[i] = unsafe_load(v.d, i); end
    o.f[1] = Int32(room); o.f[2] = Int32(v.size)
    o.f[3] = PPtr(field_types(o.type)[3]::PData, m, 0)
    return nothing
end
ulong(@nospecialize(x))::Culong = (prim_bits(x) % UInt64) % Culong
slong(@nospecialize(x))::Clong = (prim_bits(x) % Int64) % Clong

"What `f` makes of its operands, for the functions that write one number."
function big_answer(f::Symbol, a::Vector{Any})::Union{Nothing,BigInt}
    f === :init ? BigInt(0) :
    f === :set_ui ? BigInt(ulong(a[3])) :
    f === :set_si ? BigInt(slong(a[3])) :
    f === :set_d ? BigInt(trunc(a[3]::Float64)) :
    f === :fac_ui ? MPZ.fac_ui(ulong(a[3])) :
    f === :ui_sub ? MPZ.ui_sub(ulong(a[3]), read_big(a[4])) :
    f === :set ? read_big(a[3]) :
    f === :neg ? MPZ.neg(read_big(a[3])) :
    f === :com ? MPZ.com(read_big(a[3])) :
    f === :sqrt ? MPZ.sqrt(read_big(a[3])) :
    f === :add ? MPZ.add(read_big(a[3]), read_big(a[4])) :
    f === :sub ? MPZ.sub(read_big(a[3]), read_big(a[4])) :
    f === :mul ? MPZ.mul(read_big(a[3]), read_big(a[4])) :
    f === :fdiv_q ? MPZ.fdiv_q(read_big(a[3]), read_big(a[4])) :
    f === :tdiv_q ? MPZ.tdiv_q(read_big(a[3]), read_big(a[4])) :
    f === :cdiv_q ? cld(read_big(a[3]), read_big(a[4])) :
    f === :fdiv_r ? MPZ.fdiv_r(read_big(a[3]), read_big(a[4])) :
    f === :tdiv_r ? MPZ.tdiv_r(read_big(a[3]), read_big(a[4])) :
    f === :cdiv_r ? mod(read_big(a[3]), -read_big(a[4])) :
    f === :gcd ? MPZ.gcd(read_big(a[3]), read_big(a[4])) :
    f === :lcm ? MPZ.lcm(read_big(a[3]), read_big(a[4])) :
    f === :and ? MPZ.and(read_big(a[3]), read_big(a[4])) :
    f === :ior ? MPZ.ior(read_big(a[3]), read_big(a[4])) :
    f === :xor ? MPZ.xor(read_big(a[3]), read_big(a[4])) :
    f === :add_ui ? MPZ.add_ui(read_big(a[3]), ulong(a[4])) :
    f === :sub_ui ? MPZ.sub_ui(read_big(a[3]), ulong(a[4])) :
    f === :mul_ui ? MPZ.mul_ui(read_big(a[3]), ulong(a[4])) :
    f === :mul_si ? MPZ.mul_si(read_big(a[3]), slong(a[4])) :
    f === :mul_2exp ? MPZ.mul_2exp(read_big(a[3]), ulong(a[4])) :
    f === :fdiv_q_2exp ? MPZ.fdiv_q_2exp(read_big(a[3]), ulong(a[4])) :
    f === :pow_ui ? MPZ.pow_ui(read_big(a[3]), ulong(a[4])) :
    f === :bin_ui ? MPZ.bin_ui(read_big(a[3]), ulong(a[4])) :
    f === :powm ? MPZ.powm(read_big(a[3]), read_big(a[4]), read_big(a[5])) : nothing
end
limbs_count(p::PPtr, n::Int)::Int = (local k = 0; for i in 0:n-1; k += count_ones(load(p, T_.prims[9], i)::UInt64); end; k)
function gmp(n::Symbol, a::Vector{Any})
    local s = String(n)
    if startswith(s, "__gmpz_")
        local f = Symbol(s[8:end])
        local x = big_answer(f, a)
        x === nothing || (write_big!(a[2], x); return nothing)
        f === :clear && return nothing
        if f === :init2
            write_big!(a[2], BigInt(0), count_of(a[3])); return nothing
        elseif f === :realloc2
            write_big!(a[2], read_big(a[2]), count_of(a[3])); return nothing
        elseif f === :cmp
            return Int32(cmp(read_big(a[2]), read_big(a[3])))
        elseif f === :cmp_ui
            return Int32(cmp(read_big(a[2]), ulong(a[3])))
        elseif f === :cmp_si
            return Int32(cmp(read_big(a[2]), slong(a[3])))
        elseif f === :cmp_d
            return Int32(cmp(read_big(a[2]), a[3]::Float64))
        elseif f === :get_d
            return MPZ.get_d(read_big(a[2]))
        elseif f === :popcount
            return MPZ.popcount(read_big(a[2])) % UInt64
        elseif f === :scan0
            return MPZ.scan0(read_big(a[2]), ulong(a[3])) % UInt64
        elseif f === :scan1
            return MPZ.scan1(read_big(a[2]), ulong(a[3])) % UInt64
        elseif f === :tstbit
            return Int32(MPZ.tstbit(read_big(a[2]), ulong(a[3])))
        elseif f === :setbit
            write_big!(a[2], MPZ.setbit!(read_big(a[2]), ulong(a[3]))); return nothing
        elseif f === :sizeinbase
            return UInt64(MPZ.sizeinbase(read_big(a[2]), count_of(a[3])))
        elseif f === :get_str
            local v = read_big(a[4]); local out = as_ptr(a[2])
            local t = string(abs(v); base = count_of(a[3]))
            signbit(v) && (t = "-" * t)
            for i in 1:ncodeunits(t); set_byte!(out.base, out.at + i - 1, codeunit(t, i)); end
            set_byte!(out.base, out.at + ncodeunits(t), 0x00)
            return a[2]
        elseif f === :set_str
            local v = tryparse(BigInt, c_string(as_ptr(a[3])); base = count_of(a[4]))
            v === nothing && return Int32(-1)
            write_big!(a[2], v)
            return Int32(0)
        elseif f === :tdiv_qr
            local q, r = MPZ.tdiv_qr(read_big(a[4]), read_big(a[5]))
            write_big!(a[2], q); write_big!(a[3], r); return nothing
        elseif f === :gcdext
            local g, u, v = MPZ.gcdext(read_big(a[5]), read_big(a[6]))
            write_big!(a[2], g); write_big!(a[3], u); write_big!(a[4], v); return nothing
        elseif f === :invert
            local v, m = read_big(a[3]), read_big(a[4])
            iszero(m) || gcd(v, m) != 1 && return Int32(0)
            write_big!(a[2], isone(abs(m)) ? BigInt(0) : invmod(v, m)); return Int32(1)
        elseif f === :limbs_write
            local o = big_object(a[2]); local k = count_of(a[3])
            local m = new_mem(make_type(T_.Memory, Any[:not_atomic, T_.prims[9], T_.CPU]), max(k, 1))
            for i in 1:abs(Int(o.f[2]::Int32)); i <= k && (m.w[i] = load(o.f[3]::PPtr, T_.prims[9]::PData, i - 1)::UInt64); end
            o.f[1] = Int32(m.n); o.f[3] = PPtr(field_types(o.type)[3]::PData, m, 0)
            return o.f[3]
        elseif f === :limbs_finish
            local o = big_object(a[2]); local k = count_of(a[3]); local d = o.f[3]::PPtr; local size = abs(k)
            while size > 0 && load(d, T_.prims[9]::PData, size - 1) === UInt64(0); size -= 1; end
            o.f[2] = Int32(k < 0 ? -size : size); return nothing
        end
    elseif n === :__gmpn_popcount
        local p = as_ptr(a[2])
        return limbs_count(p, count_of(a[3])) % UInt64
    elseif n === :__gmpn_cmp
        local p, q = as_ptr(a[2]), as_ptr(a[3])
        for i in count_of(a[4])-1:-1:0
            local x, y = load(p, T_.prims[9]::PData, i)::UInt64, load(q, T_.prims[9]::PData, i)::UInt64
            x == y || return Int32(x > y ? 1 : -1)
        end
        return Int32(0)
    end
    err(:ErrorException, string("the page has no C function `", n, "`"))
end

# ---- PCRE2: its objects are its own, and a program holds their addresses -------------------------------------------------------------------

const PCRE = Base.PCRE.PCRE_LIB
function c_ptr(@nospecialize(x))::Ptr{Cvoid}
    local b = as_ptr(x).base
    b isa CMemory && return b.p
    b === nothing || err(:ErrorException, "an address of a C library was expected")
    return C_NULL
end
from_c(@nospecialize(T), p::Ptr{Cvoid})::PPtr = p == C_NULL ? PPtr(T::PData, nothing, 0) : PPtr(T::PData, CMemory(p), 0)
"The `n` bytes at a pointer, as text."
function region(p::PPtr, n::Int)::String
    local b = p.base
    b isa String && p.at == 0 && n == ncodeunits(b) && return b
    return bytes_string(p, n)
end
function pcre(n::Symbol, a::Vector{Any})
    local rt = a[1]
    if n === :pcre2_match_8
        local s = region(as_ptr(a[3]), count_of(a[4]))
        return ccall((:pcre2_match_8, PCRE), Cint, (Ptr{Cvoid}, Ptr{UInt8}, Csize_t, Csize_t, UInt32, Ptr{Cvoid}, Ptr{Cvoid}),
            c_ptr(a[2]), s, ncodeunits(s), count_of(a[5]) % Csize_t, a[6]::UInt32, c_ptr(a[7]), C_NULL)
    elseif n === :pcre2_compile_8
        local s = region(as_ptr(a[2]), count_of(a[3])); local code, at = Ref{Cint}(0), Ref{Csize_t}(0)
        local re = ccall((:pcre2_compile_8, PCRE), Ptr{Cvoid}, (Ptr{UInt8}, Csize_t, UInt32, Ref{Cint}, Ref{Csize_t}, Ptr{Cvoid}), s, ncodeunits(s), a[4]::UInt32, code, at, C_NULL)
        store!(as_ptr(a[5]), T_.prims[6]::PData, code[], 0); store!(as_ptr(a[6]), T_.prims[9]::PData, at[] % UInt64, 0)
        return from_c(rt, re)
    elseif n === :pcre2_jit_compile_8
        return Int32(Base.PCRE.ERROR_JIT_BADOPTION)          # no JIT: Base goes on without
    elseif n === :pcre2_pattern_info_8
        if count_of(a[3]) == Int(Base.PCRE.INFO_NAMETABLE)
            local t = Ref{Ptr{UInt8}}(C_NULL)
            local rc = ccall((:pcre2_pattern_info_8, PCRE), Cint, (Ptr{Cvoid}, UInt32, Ptr{Cvoid}), c_ptr(a[2]), a[3]::UInt32, t)
            local o = as_ptr(a[4]).base::PObj; o.f[1] = from_c(field_types(o.type)[1], Ptr{Cvoid}(t[]))
            return rc
        end
        local x = Ref{UInt32}(0)
        local rc = ccall((:pcre2_pattern_info_8, PCRE), Cint, (Ptr{Cvoid}, UInt32, Ptr{Cvoid}), c_ptr(a[2]), a[3]::UInt32, x)
        store!(as_ptr(a[4]), T_.prims[7]::PData, x[], 0)
        return rc
    elseif n === :pcre2_get_ovector_count_8
        return ccall((:pcre2_get_ovector_count_8, PCRE), UInt32, (Ptr{Cvoid},), c_ptr(a[2]))
    elseif n === :pcre2_get_ovector_pointer_8
        return from_c(rt, Ptr{Cvoid}(ccall((:pcre2_get_ovector_pointer_8, PCRE), Ptr{Csize_t}, (Ptr{Cvoid},), c_ptr(a[2]))))
    elseif n === :pcre2_match_data_create_from_pattern_8
        return from_c(rt, ccall((:pcre2_match_data_create_from_pattern_8, PCRE), Ptr{Cvoid}, (Ptr{Cvoid}, Ptr{Cvoid}), c_ptr(a[2]), C_NULL))
    elseif n === :pcre2_match_data_free_8
        ccall((:pcre2_match_data_free_8, PCRE), Cvoid, (Ptr{Cvoid},), c_ptr(a[2])); return nothing
    elseif n === :pcre2_code_free_8
        ccall((:pcre2_code_free_8, PCRE), Cvoid, (Ptr{Cvoid},), c_ptr(a[2])); return nothing
    elseif n === :pcre2_get_error_message_8
        local b = zeros(UInt8, count_of(a[4])); local out = as_ptr(a[3])
        local rc = ccall((:pcre2_get_error_message_8, PCRE), Cint, (Cint, Ptr{UInt8}, Csize_t), a[2]::Int32, b, length(b))
        for i in 1:min(length(b), max(rc, 0) + 1); set_byte!(out.base, out.at + i - 1, b[i]); end
        return rc
    elseif n === :pcre2_substring_number_from_name_8
        return ccall((:pcre2_substring_number_from_name_8, PCRE), Cint, (Ptr{Cvoid}, Cstring), c_ptr(a[2]), text_of(a[3]))
    elseif n === :pcre2_substring_length_bynumber_8
        local x = Ref{Csize_t}(0)
        local rc = ccall((:pcre2_substring_length_bynumber_8, PCRE), Cint, (Ptr{Cvoid}, Cint, Ref{Csize_t}), c_ptr(a[2]), count_of(a[3]) % Cint, x)
        store!(as_ptr(a[4]), T_.prims[9]::PData, x[] % UInt64, 0)
        return rc
    elseif n === :pcre2_jit_stack_create_8 || n === :pcre2_match_context_create_8
        return PPtr(rt::PData, nothing, 16)                  # what a match without JIT makes no use of
    elseif n === :pcre2_jit_stack_assign_8 || n === :pcre2_jit_stack_free_8 || n === :pcre2_match_context_free_8
        return nothing
    end
    err(:ErrorException, string("the page has no C function `", n, "`"))
end
