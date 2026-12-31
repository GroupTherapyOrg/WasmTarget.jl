# SPDX-License-Identifier: LGPL-3.0-or-later
# This file holds functions of GMP 6.3.0 and MPFR 4.2.2 translated from C to Julia, so it is under their licence, the GNU Lesser
# General Public License, version 3 or later (src/lib/LICENSE.mpfr, src/lib/LICENSE.gpl3), and not under the rest of the package's.
# Copyright (C) 1991-2025 Free Software Foundation, Inc.
#
# libmpfr's functions Base.MPFR calls (julia/base/mpfr.jl), MPFR 4.2.2, the version Julia links: MPFR's own compiled C, linked into
# the program (src/julia/wasm_link.jl) over a copy of its operands, one port a function (dev/clib/ports.jl, src/julia/runtime/
# libgmp_libmpfr.jl); here the copies, and the functions whose arguments are more than numbers.
#
# A BigFloat is a Memory of limbs that begins with MPFR's struct, the precision, the sign, the exponent and the address of its
# significand, 8 bytes each (BigFloatLayout), then the significand's limbs. The library is compiled with the 64-bit `long` of the
# Julia it matches (dev/clib/long64.h), so its struct is that one word for word but for the address, 32 bits in the fourth word's
# low half. That word is the library's alone here: Base stores there a pointer into the Memory, which a Memory of limbs
# cannot hold in a module (src/patch/mpfr.jl), and nothing reads it.

@quarantine pin"julia/base/mpfr.jl:1043 _precision_with_base_2" "the limbs of a BigFloat's significand, by its precision" Core.Int mpfr_limbs(prec::UInt64)::Int = Int((prec + 0x3f) >> 6)
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "an operand or a result of MPFR's own code is a copy in the C libraries' memory" Base.unsafe_load @noinline function mpfr_operand(k::UInt32, x::Ptr{BigFloat})::UInt32
    local p = Ptr{UInt64}(x)
    local prec = unsafe_load(p, 1)
    local n = mpfr_limbs(prec)
    n >= 1 << 27 && gmp_overflow_in_mpz()
    local a = c_room(k, (32 + 8 * n) % UInt32)
    c_store64(a, prec)
    c_store64(a + UInt32(8), unsafe_load(p, 2))
    c_store64(a + UInt32(16), unsafe_load(p, 3))
    c_store64(a + UInt32(24), UInt64(a + UInt32(32)))
    for i in 0:n - 1
        c_store64(a + ((32 + 8 * i) % UInt32), unsafe_load(p, 5 + i))
    end
    return a
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "a result of MPFR's own code, copied out of the C libraries' memory" Base.unsafe_store! @noinline function mpfr_take(x::Ptr{BigFloat}, k::UInt32)::Nothing
    local a = c_room(k, UInt32(0))
    local p = Ptr{UInt64}(x)
    local n = mpfr_limbs(unsafe_load(p, 1))
    unsafe_store!(p, c_load64(a + UInt32(8)), 2)
    unsafe_store!(p, c_load64(a + UInt32(16)), 3)
    for i in 0:n - 1
        unsafe_store!(p, c_load64(a + ((32 + 8 * i) % UInt32)), 5 + i)
    end
    return nothing
end
# the memory a large number took is freed once every result of the call is read
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "what a large number left in the C libraries' memory is freed" Base.unsafe_load mpfr_done(x::Ptr{BigFloat})::Nothing =
    mpfr_limbs(unsafe_load(Ptr{UInt64}(x), 1)) > 1 << 16 ? c_trim() : nothing

@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "BigFloat's constructor calls libmpfr's mpfr_custom_get_size (MPFR 4.2.2 src/stack_interface.c), the bytes of a significand" Base.Csize_t @noinline mpfr_custom_get_size(prec::Clong)::Csize_t = Csize_t(8 * mpfr_limbs(prec % UInt64))
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "Base's frexp calls libmpfr's mpfr_frexp, MPFR's own, the exponent through a pointer" Base.unsafe_store! @noinline function mpfr_frexp(e::Ptr{Clong}, y::Ptr{BigFloat}, x::Ptr{BigFloat}, rnd::Int32)::Int32
    local out = c_room(UInt32(2), UInt32(8))
    local r = ccall((:mpfr_frexp, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32), out, mpfr_operand(UInt32(0), y), mpfr_operand(UInt32(1), x), rnd)
    unsafe_store!(e, c_load64(out) % Clong)
    mpfr_take(y, UInt32(0))
    mpfr_done(y)
    return r
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "Base's tryparse calls libmpfr's mpfr_set_str, MPFR's own, over a copy of the text" Core.Ptr @noinline function mpfr_set_str(z::Ptr{BigFloat}, s::Cstring, base::Int32, rnd::Int32)::Int32
    local r = ccall((:mpfr_set_str, "julia_c"), Int32, (UInt32, UInt32, Int32, Int32), mpfr_operand(UInt32(0), z), c_string_in(UInt32(1), Ptr{UInt8}(s)), base, rnd)
    mpfr_take(z, UInt32(0))
    mpfr_done(z)
    return r
end
# mpfr_strtofr tells where the number ends in the text, which a package's reader of numbers asks for (Parsers.jl's, of a BigFloat)
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_strtofr, MPFR's own, over a copy of the text; where it stopped is told as a place in the text given" Base.unsafe_store! @noinline function mpfr_strtofr(z::Ptr{BigFloat}, s::Cstring, stop::Ptr{Ptr{UInt8}}, base::Int32, rnd::Int32)::Int32
    local text = c_string_in(UInt32(1), Ptr{UInt8}(s))
    local at = c_room(UInt32(2), UInt32(8))
    local r = ccall((:mpfr_strtofr, "julia_c"), Int32, (UInt32, UInt32, UInt32, Int32, Int32), mpfr_operand(UInt32(0), z), text, at, base, rnd)
    mpfr_take(z, UInt32(0))
    unsafe_store!(stop, Ptr{UInt8}(s) + (c_load32(at) - text))
    mpfr_done(z)
    return r
end
@quarantine pin"julia/base/mpfr.jl:1216 string_mpfr" "Base's string_mpfr calls libmpfr's mpfr_asprintf, MPFR's own, of one number; its text is copied out and freed" Base.unsafe_store! @noinline function mpfr_asprintf(out::Ptr{Ptr{UInt8}}, format::Ptr{UInt8}, x::Ptr{BigFloat})::Int32
    local text = c_room(UInt32(2), UInt32(8))
    local n = ccall((:wt_mpfr_asprintf, "julia_c"), Int32, (UInt32, UInt32, UInt32), text, c_string_in(UInt32(1), format), mpfr_operand(UInt32(0), x))
    n < 0 && return n
    local a = c_load32(text)
    unsafe_store!(out, Ptr{UInt8}(c_string_out(a)))
    c_free(a)
    return n
end
@quarantine pin"julia/base/mpfr.jl:1216 string_mpfr" "libmpfr's mpfr_free_str of a text mpfr_asprintf's port copied out, which the collector frees" Core.Nothing @noinline mpfr_free_str(p::Ptr{UInt8})::Nothing = nothing
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "Printf's _snprintf calls libmpfr's mpfr_snprintf, MPFR's own, of one number, into at most n bytes" Base.min @noinline function mpfr_snprintf(out::Ptr{UInt8}, n::Csize_t, format::Ptr{UInt8}, x::Ptr{BigFloat})::Int32
    local text = c_room(UInt32(2), n % UInt32)
    local len = ccall((:wt_mpfr_snprintf, "julia_c"), Int32, (UInt32, UInt32, UInt32, UInt32), text, n % UInt32, c_string_in(UInt32(1), format), mpfr_operand(UInt32(0), x))
    len >= 0 && n > 0 && c_copy_out(out, text, min(Int(len) + 1, Int(n)))
    return len
end
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_get_version, its text copied out" Core.UInt32 @noinline mpfr_get_version()::Ptr{Int8} = c_string_out(ccall((:mpfr_get_version, "julia_c"), UInt32, ()))
@quarantine pin"julia/base/mpfr.jl:246 rounding_raw" "libmpfr's mpfr_get_patches, its text copied out" Core.UInt32 @noinline mpfr_get_patches()::Ptr{Int8} = c_string_out(ccall((:mpfr_get_patches, "julia_c"), UInt32, ()))
