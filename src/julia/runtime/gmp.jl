# SPDX-License-Identifier: LGPL-3.0-or-later
# This file holds functions of GMP 6.3.0 translated from C to Julia, so it is under their licence, the GNU Lesser General Public License,
# version 3 or later (src/lib/LICENSE.gmp, src/lib/LICENSE.gpl3), and not under the rest of the package's. Copyright (C) 1991-2024
# Free Software Foundation, Inc.
#
# libgmp's mpz functions Base.GMP calls (julia/base/gmp.jl's MPZ module, each a ccall of `(:__gmpz_<op>, libgmp)`), GMP 6.3.0,
# the version Julia links. Two kinds. Those that take one pass over their limbs (allocation, sign, comparison, sums, a product
# with one limb or of short numbers) are ported here word for word (mpz/init2.c, mpz/realloc.c, mpz/aors.h, mpz/aors_ui.h,
# mpz/mul_i.h, mpn/generic/mul_1.c, mpz/cmp_si.c, mpz/scan1.c, mpz/clear.c, ...), with GMP_NAIL_BITS 0 and a 64-bit limb, Julia's
# Limb (julia/base/gmp.jl:52 BITS_PER_LIMB): copying the operands would cost as much as the work. The rest, where GMP's
# algorithms are the point, are GMP's own compiled C, linked into the program (src/julia/wasm_link.jl), over a copy of their
# operands (mpz_operand, mpz_result, mpz_take); their ports are written by dev/clib/ports.jl
# (src/julia/runtime/libgmp_libmpfr.jl).
#
# Each takes its mpz_t as Base passes it, a Ptr{BigInt} to the BigInt (MPZ.mpz_t is Ref{BigInt}, converted by
# jl_value_ptr: the managed pointer whose base is the BigInt itself, src/julia/classes.jl object_pointer_base), and
# reads and writes its three fields through that pointer at Julia's layout of BigInt (`alloc::Cint`, `size::Cint`,
# `d::Ptr{Limb}`, julia/base/gmp.jl:64 BigInt; GMP's __mpz_struct `_mp_alloc`, `_mp_size`, `_mp_d`), as GMP's ALLOC,
# SIZ and PTR macros read the struct. The limbs `d` points to are the memory Julia's allocator gives GMP:
# julia/base/gmp.jl:117 GMP.__init__ sets GMP's memory functions to jl_gc_counted_malloc,
# jl_gc_counted_realloc_with_old_size and jl_gc_counted_free_with_size (julia/src/gc-stock.c:3759, :3801, :3793),
# malloc, realloc and free counted toward collection; here a Memory{Limb}, the managed pointer to its first element
# keeping it alive as Julia's BigInt keeps its malloc'd limbs until its finalizer frees them.

# Julia's layout of BigInt, the byte offset of each of its fields (julia/src/datatype.c jl_get_field_offset): GMP's
# __mpz_struct, read through the mpz_t pointer
@quarantine pin"julia/base/gmp.jl:64 BigInt" "an mpz_t is a pointer to Julia's BigInt, whose three fields are GMP's __mpz_struct; GMP's ALLOC, SIZ and PTR read them through the pointer, at Julia's layout of BigInt" Base.fieldoffset const GMP_MPZ_FIELD_OFFSETS::NTuple{3,UInt} = (fieldoffset(BigInt, 1), fieldoffset(BigInt, 2), fieldoffset(BigInt, 3))

# GMP's ALLOC(x), SIZ(x) and PTR(x) of an mpz_t (gmp-impl.h), read and written through the pointer, each pinned to Base's own
# access of that field: GMP.__init__ writes ZERO's and ONE's alloc, size and d (julia/base/gmp.jl:122), iszero reads size
# and mpn_popcount reads d
@quarantine pin"julia/base/gmp.jl:108 __init__" "GMP's ALLOC, SIZ and PTR macros (gmp-impl.h) read an mpz_t's _mp_alloc, _mp_size and _mp_d, Julia's BigInt fields alloc, size and d, through the pointer Base passes" Base.unsafe_load @inline gmp_alloc(x::Ptr{BigInt})::Cint = unsafe_load(Ptr{Cint}(x + GMP_MPZ_FIELD_OFFSETS[1]))
@quarantine pin"julia/base/gmp.jl:722 iszero" "GMP's SIZ macro (gmp-impl.h) reads an mpz_t's _mp_size, Julia's BigInt field size, through the pointer Base passes" Base.unsafe_load @inline gmp_siz(x::Ptr{BigInt})::Cint = unsafe_load(Ptr{Cint}(x + GMP_MPZ_FIELD_OFFSETS[2]))
@quarantine pin"julia/base/gmp.jl:225 mpn_popcount" "GMP's PTR macro (gmp-impl.h) reads an mpz_t's _mp_d, Julia's BigInt field d, through the pointer Base passes" Base.unsafe_load @inline gmp_ptr(x::Ptr{BigInt})::Ptr{Base.GMP.Limb} = unsafe_load(Ptr{Ptr{Base.GMP.Limb}}(x + GMP_MPZ_FIELD_OFFSETS[3]))
@quarantine pin"julia/base/gmp.jl:108 __init__" "GMP's ALLOC macro (gmp-impl.h) written: an mpz_t's _mp_alloc, Julia's BigInt field alloc, through the pointer Base passes" Base.unsafe_store! @inline gmp_set_alloc!(x::Ptr{BigInt}, v::Cint)::Nothing = (unsafe_store!(Ptr{Cint}(x + GMP_MPZ_FIELD_OFFSETS[1]), v); nothing)
@quarantine pin"julia/base/gmp.jl:108 __init__" "GMP's SIZ macro (gmp-impl.h) written: an mpz_t's _mp_size, Julia's BigInt field size, through the pointer Base passes" Base.unsafe_store! @inline gmp_set_siz!(x::Ptr{BigInt}, v::Cint)::Nothing = (unsafe_store!(Ptr{Cint}(x + GMP_MPZ_FIELD_OFFSETS[2]), v); nothing)
@quarantine pin"julia/base/gmp.jl:108 __init__" "GMP's PTR macro (gmp-impl.h) written: an mpz_t's _mp_d, Julia's BigInt field d, through the pointer Base passes" Base.unsafe_store! @inline gmp_set_ptr!(x::Ptr{BigInt}, p::Ptr{Base.GMP.Limb})::Nothing = (unsafe_store!(Ptr{Ptr{Base.GMP.Limb}}(x + GMP_MPZ_FIELD_OFFSETS[3]), p); nothing)

# GMP's __GMP_ALLOCATE_FUNC_LIMBS(n), Julia's jl_gc_counted_malloc of n limbs (julia/base/gmp.jl:117 sets it as GMP's
# allocate function): new memory of n limbs, here a Memory{Limb}, its first element's managed pointer the address
@quarantine pin"julia/src/gc-stock.c:3759 jl_gc_counted_malloc" "GMP allocates an mpz_t's limbs by the allocate function Julia sets (julia/base/gmp.jl:117), jl_gc_counted_malloc; a wasm module has no malloc, so the limbs are a Memory{Limb}, the pointer to its first element their address" Base.pointer @noinline gmp_allocate_limbs(n::Int)::Ptr{Base.GMP.Limb} = pointer(Memory{Base.GMP.Limb}(undef, n))

# GMP's __GMP_REALLOCATE_FUNC_LIMBS(p, old, new), Julia's jl_gc_counted_realloc_with_old_size (julia/src/gc-stock.c:3801,
# C's realloc): new memory of `new` limbs holding the first min(old, new) limbs of p
@quarantine pin"julia/src/gc-stock.c:3801 jl_gc_counted_realloc_with_old_size" "GMP grows an mpz_t's limbs by the reallocate function Julia sets (julia/base/gmp.jl:117), jl_gc_counted_realloc_with_old_size, C's realloc keeping the old contents; here a new Memory{Limb} the old limbs are copied into" Base.unsafe_copyto! @noinline function gmp_reallocate_limbs(p::Ptr{Base.GMP.Limb}, old::Int, new::Int)::Ptr{Base.GMP.Limb}
    local q = gmp_allocate_limbs(new)
    unsafe_copyto!(q, p, min(old, new))
    return q
end

# GMP's MPZ_OVERFLOW, an mpz_t too large for its int-sized _mp_size: Julia's GMP calls the overflow function
# julia/base/gmp.jl:134 GMP.__init__ sets, jl_throw_out_of_memory_error, raising OutOfMemoryError
@quarantine pin"julia/base/gmp.jl:108 __init__" "GMP's MPZ_OVERFLOW calls the alloc overflow function Julia's GMP.__init__ sets (julia/base/gmp.jl:134), jl_throw_out_of_memory_error" Core.OutOfMemoryError @noinline gmp_overflow_in_mpz()::Union{} = throw(OutOfMemoryError())

# mpz/realloc.c _mpz_realloc: never zero space; a first allocation where ALLOC is 0, else a reallocation, a value
# that no longer fits cleared to 0
@quarantine pin"julia/base/gmp.jl:159 realloc2!" "GMP's _mpz_realloc (mpz/realloc.c), which MPZ_REALLOC calls where an mpz_t's alloc is too small, Base's realloc2! the same library's" Base.max function gmp_mpz_realloc(m::Ptr{BigInt}, new_alloc::Int)::Ptr{Base.GMP.Limb}
    new_alloc = max(new_alloc, 1)
    new_alloc > typemax(Cint) && gmp_overflow_in_mpz()
    local mp = if gmp_alloc(m) == 0
        gmp_allocate_limbs(new_alloc)
    else
        local r = gmp_reallocate_limbs(gmp_ptr(m), Int(gmp_alloc(m)), new_alloc)
        abs(Int(gmp_siz(m))) > new_alloc && gmp_set_siz!(m, Cint(0))
        r
    end
    gmp_set_ptr!(m, mp)
    gmp_set_alloc!(m, Cint(new_alloc))
    return mp
end

# mpz/init2.c mpz_init2: room for `bits` bits, rounded down except 0, at least one limb; the value 0
@quarantine pin"julia/base/gmp.jl:157 init2!" "Base's init2! calls libgmp's __gmpz_init2 (GMP 6.3.0 mpz/init2.c), every BigInt's constructor (julia/base/gmp.jl:69); a wasm module has no libgmp, so its body is ported" Base.GMP.BITS_PER_LIMB @noinline function __gmpz_init2(x::Ptr{BigInt}, bits::Culong)::Nothing
    bits -= Culong(bits != 0)
    local new_alloc = 1 + Int(bits ÷ Culong(Base.GMP.BITS_PER_LIMB))
    new_alloc > typemax(Cint) && gmp_overflow_in_mpz()
    gmp_set_ptr!(x, gmp_allocate_limbs(new_alloc))
    gmp_set_alloc!(x, Cint(new_alloc))
    gmp_set_siz!(x, Cint(0))
    return nothing
end

# mpn/generic/mul_1.c mpn_mul_1: {rp, n} = {up, n} * vl, returning the high limb; rp may be up
@quarantine pin"julia/base/gmp.jl:200 mul_si!" "GMP's mpn_mul_1 (mpn/generic/mul_1.c), which mpz_mul_si calls (mpz/mul_i.h); Base's mul_si! the libgmp function that calls it" Base.widemul function gmp_mpn_mul_1(rp::Ptr{Base.GMP.Limb}, up::Ptr{Base.GMP.Limb}, n::Int, vl::Base.GMP.Limb)::Base.GMP.Limb
    local cl = Base.GMP.Limb(0)
    for i in 1:n
        local ul = unsafe_load(up, i)
        local p = widemul(ul, vl)        # umul_ppmm (hpl, lpl, ul, vl)
        local hpl = (p >> Base.GMP.BITS_PER_LIMB) % Base.GMP.Limb
        local lpl = p % Base.GMP.Limb
        lpl += cl
        cl = Base.GMP.Limb(lpl < cl) + hpl
        unsafe_store!(rp, lpl, i)
    end
    return cl
end

# mpz/mul_i.h, compiled as mpz_mul_si (mpz/mul_si.c): prod = mult * small_mult, small_mult a signed long; prod may be
# mult. A zero factor is 0; else the magnitude's mpn_mul_1 into room for one more limb, the carry its top limb, the
# sign the factors' signs' exclusive or (GMP_NAIL_BITS 0, so every magnitude fits a limb)
@quarantine pin"julia/base/gmp.jl:200 mul_si!" "Base's mul_si! calls libgmp's __gmpz_mul_si (GMP 6.3.0 mpz/mul_i.h, mpz/mul_si.c), BigInt's product with a Clong (julia/base/gmp.jl:563); a wasm module has no libgmp, so its body is ported" Base.unsigned @noinline function __gmpz_mul_si(prod::Ptr{BigInt}, mult::Ptr{BigInt}, small_mult::Clong)::Nothing
    local sign_product = Int(gmp_siz(mult))
    if sign_product == 0 || small_mult == 0
        gmp_set_siz!(prod, Cint(0))
        return nothing
    end
    local size = abs(sign_product)
    local sml = unsigned(small_mult) # MULTIPLICAND_ABS, ABS_CAST(unsigned long, small_mult)
    small_mult < 0 && (sml = -sml)
    # MPZ_REALLOC(prod, size + 1)
    local pp = size + 1 > gmp_alloc(prod) ? gmp_mpz_realloc(prod, size + 1) : gmp_ptr(prod)
    local cy = gmp_mpn_mul_1(pp, gmp_ptr(mult), size, Base.GMP.Limb(sml))
    unsafe_store!(pp, cy, size + 1)
    size += Int(cy != 0)
    gmp_set_siz!(prod, Cint((sign_product < 0) ⊻ (small_mult < 0) ? -size : size))
    return nothing
end

# mpz/cmp_si.c _mpz_cmp_si: the difference of the sizes where they differ or u is 0, else the low limb against |v|,
# the answer's sign the size's
@quarantine pin"julia/base/gmp.jl:245 cmp_si" "Base's cmp_si calls libgmp's __gmpz_cmp_si (GMP 6.3.0 mpz/cmp_si.c), BigInt's comparison with a Clong (julia/base/gmp.jl:619); a wasm module has no libgmp, so its body is ported" Base.unsigned @noinline function __gmpz_cmp_si(u::Ptr{BigInt}, v_digit::Clong)::Cint
    local usize = Int(gmp_siz(u))
    local vsize = Int(v_digit > 0) - Int(v_digit < 0)
    (usize == 0) | (usize != vsize) && return Cint(usize - vsize)
    local u_digit = unsafe_load(gmp_ptr(u), 1)
    local absv_digit = unsigned(v_digit)   # ABS_CAST(unsigned long, v_digit)
    v_digit < 0 && (absv_digit = -absv_digit)
    u_digit == absv_digit && return Cint(0)
    return u_digit > absv_digit ? Cint(usize) : Cint(-usize)
end

# mpz/scan1.c mpz_scan1: the index of the first 1 bit at or past starting_bit, in two's complement for a negative u;
# ~0 where a nonnegative u has none. Limbs are indexed from 1 (unsafe_load's), p the 0-based limb index of GMP's
# pointer arithmetic
@quarantine pin"julia/base/gmp.jl:577 trailing_zeros" "Base's MPZ.scan1 (julia/base/gmp.jl:194) calls libgmp's __gmpz_scan1 (GMP 6.3.0 mpz/scan1.c), BigInt's trailing_zeros; a wasm module has no libgmp, so its body is ported" Base.trailing_zeros @noinline function __gmpz_scan1(u::Ptr{BigInt}, starting_bit::Culong)::Culong
    local u_ptr = gmp_ptr(u)
    local size = Int(gmp_siz(u))
    local abs_size = abs(size)
    local u_end = abs_size - 1
    local starting_limb = starting_bit ÷ Culong(Base.GMP.BITS_PER_LIMB)
    # past the end there's no 1 bit for u >= 0, or an immediate 1 bit for u < 0 (u == 0 among them)
    starting_limb >= abs_size && return size >= 0 ? ~Culong(0) : starting_bit
    local p = Int(starting_limb)
    local limb = unsafe_load(u_ptr, p + 1)
    local shift = Int(starting_bit % Culong(Base.GMP.BITS_PER_LIMB))
    if starting_bit == 0 || size >= 0
        if starting_bit != 0
            # mask to 0 all bits before starting_bit
            limb &= typemax(Base.GMP.Limb) << shift
            # the high limb zero after masking: no 1 bit after starting_bit
            limb == 0 && p == u_end && return ~Culong(0)
        end
        # search_nonzero (the short cut's entry where starting_bit is 0, its limb already read)
        while limb == 0
            p += 1
            limb = unsafe_load(u_ptr, p + 1)
        end
    else
        # a nonzero limb before ours puts us in the ones complement region
        local zero_below = starting_limb == 0 || all(k -> unsafe_load(u_ptr, k) == 0, 1:Int(starting_limb))
        if zero_below
            if limb == 0
                # seeking the first nonzero bit, the same for u and -u: search_nonzero
                while limb == 0
                    p += 1
                    limb = unsafe_load(u_ptr, p + 1)
                end
                return Culong(p) * Culong(Base.GMP.BITS_PER_LIMB) + Culong(trailing_zeros(limb))
            end
            # adjust so the ~limb searching for a 0 bit implies becomes -limb
            limb -= Base.GMP.Limb(1)
        end
        # seeking a 0 bit: mask to 1 all bits before starting_bit
        limb |= (Base.GMP.Limb(1) << shift) - Base.GMP.Limb(1)
        # a limb not all ones; past the end, the zero immediately past it
        while limb == typemax(Base.GMP.Limb)
            p == u_end && return Culong(abs_size) * Culong(Base.GMP.BITS_PER_LIMB)
            p += 1
            limb = unsafe_load(u_ptr, p + 1)
        end
        # seeking the low 1 bit
        limb = ~limb
    end
    return Culong(p) * Culong(Base.GMP.BITS_PER_LIMB) + Culong(trailing_zeros(limb))
end

# mpz/clear.c mpz_clear: the limbs freed where any were allocated (__GMP_FREE_FUNC_LIMBS, Julia's
# jl_gc_counted_free_with_size), the finalizer every BigInt registers (julia/base/gmp.jl:71, `finalizer(cglobal((:__gmpz_clear,
# libgmp)), b)`). The limbs are a Memory{Limb} the collector frees once no pointer holds it, so freeing is a store of
# nothing: the function is the address the finalizer list holds, which no finalizer of a module runs (src/julia/runtime/
# gc.jl ptls_finalizers)
@quarantine pin"julia/src/gc-stock.c:3793 jl_gc_counted_free_with_size" "GMP's mpz_clear (mpz/clear.c) frees an mpz_t's limbs by the free function Julia sets (julia/base/gmp.jl:117), jl_gc_counted_free_with_size; a wasm module's limbs are a Memory{Limb} its collector frees, so the port frees nothing" Core.Nothing @noinline __gmpz_clear(x::Ptr{BigInt})::Nothing = nothing

# mpz/realloc2.c mpz_realloc2: change allocation to hold `bits` bits (at least 1 limb), clearing size if it no longer fits
@quarantine pin"julia/base/gmp.jl:159 realloc2!" "Base's realloc2! calls libgmp's __gmpz_realloc2 (GMP 6.3.0 mpz/realloc2.c), BigInt's limb reservation (julia/base/gmp.jl:335); a wasm module has no libgmp, so its body is ported" Base.GMP.BITS_PER_LIMB @noinline function __gmpz_realloc2(x::Ptr{BigInt}, bits::Culong)::Nothing
    bits -= Culong(bits != 0)
    local new_alloc = 1 + Int(bits ÷ Culong(Base.GMP.BITS_PER_LIMB))
    new_alloc > typemax(Cint) && gmp_overflow_in_mpz()
    local old_alloc = Int(gmp_alloc(x))
    if new_alloc != old_alloc
        local mp = old_alloc == 0 ? gmp_allocate_limbs(new_alloc) : gmp_reallocate_limbs(gmp_ptr(x), old_alloc, new_alloc)
        abs(Int(gmp_siz(x))) > new_alloc && gmp_set_siz!(x, Cint(0))
        gmp_set_ptr!(x, mp)
        gmp_set_alloc!(x, Cint(new_alloc))
    end
    return nothing
end

# mpz/set_si.c mpz_set_si: set dest to a signed Clong value (used by BigInt(::Integer) on LLP64 Windows where Clong is Int32)
@quarantine pin"julia/base/gmp.jl:316 BigInt" "Base's MPZ.set_si! (julia/base/gmp.jl:217) calls libgmp's __gmpz_set_si (GMP 6.3.0 mpz/set_si.c), BigInt(::Union{Clong,Int32}); a wasm module has no libgmp, so its body is ported" Base.unsigned @noinline function __gmpz_set_si(dest::Ptr{BigInt}, val::Clong)::Nothing
    local size = Cint(0)
    local vl = Base.GMP.Limb(0)
    if val > 0
        vl = Base.GMP.Limb(unsigned(val))
        size = Cint(1)
    elseif val < 0
        vl = Base.GMP.Limb(-unsigned(val))
        size = Cint(-1)
    end
    local dp = gmp_alloc(dest) < 1 ? gmp_mpz_realloc(dest, 1) : gmp_ptr(dest)
    unsafe_store!(dp, vl, 1)
    gmp_set_siz!(dest, size)
    return nothing
end

# mpz/cmp.c mpz_cmp: compare two mpz_t values (used by Base.cmp(::BigInt, ::Int64) on LLP64 Windows where Int64 is not ClongMax)
@quarantine pin"julia/base/gmp.jl:244 cmp" "Base's cmp calls libgmp's __gmpz_cmp (GMP 6.3.0 mpz/cmp.c), BigInt's comparison with a BigInt (julia/base/gmp.jl:618); a wasm module has no libgmp, so its body is ported" Base.abs @noinline function __gmpz_cmp(u::Ptr{BigInt}, v::Ptr{BigInt})::Cint
    local usize = Int(gmp_siz(u))
    local vsize = Int(gmp_siz(v))
    local dsize = usize - vsize
    dsize != 0 && return Cint(dsize > 0 ? 1 : -1)
    local asize = abs(usize)
    local up = gmp_ptr(u)
    local vp = gmp_ptr(v)
    for i in asize:-1:1
        local ul = unsafe_load(up, i)
        local vl = unsafe_load(vp, i)
        if ul != vl
            local cmp_mag = ul > vl ? 1 : -1
            return Cint(usize >= 0 ? cmp_mag : -cmp_mag)
        end
    end
    return Cint(0)
end

# mpn/generic/addmul_1.c mpn_addmul_1: {rp, n} += {up, n} * vl, returning the carry limb
@quarantine pin"julia/base/gmp.jl:200 mul_si!" "GMP's mpn_addmul_1 (mpn/generic/addmul_1.c), which mpn_mul_basecase calls for mpz_mul (mpz/mul.c)" Base.widemul function gmp_mpn_addmul_1(rp::Ptr{Base.GMP.Limb}, up::Ptr{Base.GMP.Limb}, n::Int, vl::Base.GMP.Limb)::Base.GMP.Limb
    local cl = Base.GMP.Limb(0)
    for i in 1:n
        local ul = unsafe_load(up, i)
        local p = widemul(ul, vl)
        local hpl = (p >> Base.GMP.BITS_PER_LIMB) % Base.GMP.Limb
        local lpl = p % Base.GMP.Limb
        lpl += cl
        cl = Base.GMP.Limb(lpl < cl) + hpl
        local rl = unsafe_load(rp, i)
        lpl += rl
        cl += Base.GMP.Limb(lpl < rl)
        unsafe_store!(rp, lpl, i)
    end
    return cl
end

# The operands of a call into GMP's own code: a copy of the mpz_t `x` in the room `k` (its __mpz_struct on wasm32, alloc, size and
# the address of its limbs, 12 bytes, then its limbs), which GMP only reads
@quarantine pin"julia/base/gmp.jl:154 gmpz" "an operand of GMP's own code is read in the C libraries' memory" Core.UInt32 @noinline function mpz_operand(k::UInt32, x::Ptr{BigInt})::UInt32
    local siz = gmp_siz(x)
    local n = abs(Int(siz))
    n >= 1 << 27 && gmp_overflow_in_mpz()
    local a = c_room(k, (16 + 8 * n) % UInt32)
    mpz_copy_in(a, a + UInt32(16), siz, x)
    return a
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "an operand's __mpz_struct at `a` and its limbs at `d`" Base.unsafe_load @noinline function mpz_copy_in(a::UInt32, d::UInt32, siz::Cint, x::Ptr{BigInt})::Nothing
    local n = abs(Int(siz))
    c_store32(a, n % UInt32)
    c_store32(a + UInt32(4), siz % UInt32)
    c_store32(a + UInt32(8), d)
    n == 0 && return nothing
    local p = gmp_ptr(x)
    for i in 0:n - 1
        c_store64(d + ((8 * i) % UInt32), unsafe_load(p, i + 1))
    end
    return nothing
end
# the mpz_t `k` GMP writes a result in, and that result copied to `x`, whose limbs grow where it does not fit
@quarantine pin"julia/base/gmp.jl:154 gmpz" "a result of GMP's own code is written in an mpz_t of the C libraries' memory" Core.UInt32 mpz_result(k::UInt32)::UInt32 = ccall((:wt_mpz, "julia_c"), UInt32, (UInt32,), k)
@quarantine pin"julia/base/gmp.jl:154 gmpz" "a result of GMP's own code, copied out of the C libraries' memory" Base.unsafe_store! @noinline function mpz_take(x::Ptr{BigInt}, k::UInt32)::Nothing
    local a = mpz_result(k)
    local siz = c_load32(a + UInt32(4)) % Cint
    local n = abs(Int(siz))
    if n != 0
        local d = c_load32(a + UInt32(8))
        gmp_siz(x) == 0 || gmp_set_siz!(x, Cint(0))
        local p = if n > gmp_alloc(x)
            local fresh = gmp_allocate_limbs(n)
            gmp_set_ptr!(x, fresh)
            gmp_set_alloc!(x, Cint(n))
            fresh
        else
            gmp_ptr(x)
        end
        for i in 0:n - 1
            unsafe_store!(p, c_load64(d + ((8 * i) % UInt32)), i + 1)
        end
    end
    gmp_set_siz!(x, siz)
    return nothing
end
# after a result was taken: the memory a large one left
@quarantine pin"julia/base/gmp.jl:154 gmpz" "what a large number left in the C libraries' memory is freed" Base.abs mpz_done(x::Ptr{BigInt})::Nothing = abs(Int(gmp_siz(x))) > 1 << 16 ? c_trim() : nothing
# a result of more than 2^30 bytes, which a memory of 4 GiB cannot compute: OutOfMemoryError, as Julia's GMP raises where malloc fails
@quarantine pin"julia/base/gmp.jl:154 gmpz" "a result too large for the C libraries' memory raises before the call, as Julia's GMP raises where an allocation fails" Core.Float64 mpz_fits(bits::Float64)::Nothing = bits > 8.589934592e9 ? gmp_overflow_in_mpz() : nothing

# mpz/mul.c mpz_mul: w = u * v. Short numbers by mpn_mul_basecase into fresh limbs where w is an operand, as mpz_mul's TMP; from
# MUL_TOOM22_THRESHOLD (mpn/generic/gmp-mparam.h's default, 30) by GMP's own mpz_mul
@quarantine pin"julia/base/gmp.jl:200 mul_si!" "Base's MPZ.mul! (julia/base/gmp.jl:171) calls libgmp's __gmpz_mul (GMP 6.3.0 mpz/mul.c, mpn/generic/mul_basecase.c), BigInt's product with a BigInt; short operands by its basecase, ported, long ones by GMP's own code" Base.abs @noinline function __gmpz_mul(w::Ptr{BigInt}, u::Ptr{BigInt}, v::Ptr{BigInt})::Nothing
    local usize = Int(gmp_siz(u))
    local vsize = Int(gmp_siz(v))
    if usize == 0 || vsize == 0
        gmp_set_siz!(w, Cint(0))
        return nothing
    end
    local sign_product = usize ⊻ vsize
    local un = abs(usize)
    local vn = abs(vsize)
    if min(un, vn) >= 30
        ccall((:__gmpz_mul, "julia_c"), Cvoid, (UInt32, UInt32, UInt32), mpz_result(UInt32(0)), mpz_operand(UInt32(1), u), mpz_operand(UInt32(2), v))
        mpz_take(w, UInt32(0))
        return mpz_done(w)
    end
    local up = gmp_ptr(u)
    local vp = gmp_ptr(v)
    if un < vn
        un, vn = vn, un
        up, vp = vp, up
    end
    local wsize = un + vn
    local aliased = (w == u) || (w == v)
    local rp = aliased ? gmp_allocate_limbs(wsize) : (wsize > gmp_alloc(w) ? gmp_mpz_realloc(w, wsize) : gmp_ptr(w))
    unsafe_store!(rp, gmp_mpn_mul_1(rp, up, un, unsafe_load(vp, 1)), un + 1)
    for j in 2:vn
        local cy = gmp_mpn_addmul_1(rp + (j - 1) * sizeof(Base.GMP.Limb), up, un, unsafe_load(vp, j))
        unsafe_store!(rp, cy, un + j)
    end
    wsize -= Int(unsafe_load(rp, wsize) == 0)
    if aliased
        gmp_set_ptr!(w, rp)
        gmp_set_alloc!(w, Cint(un + vn))
    end
    gmp_set_siz!(w, Cint(sign_product < 0 ? -wsize : wsize))
    return nothing
end

# mpn/generic/add_n.c, sub_n.c, add_1.c and sub_1.c with gmp.h's mpn_add and mpn_sub: {rp, un} = {up, un} +- {vp, vn}, un >= vn,
# returning the carry or the borrow; rp may be up or vp
@quarantine pin"julia/base/gmp.jl:159 realloc2!" "GMP's mpn_add (gmp.h, mpn/generic/add_n.c), which mpz_add and mpz_sub call (mpz/aors.h)" Base.unsafe_load function gmp_mpn_add(rp::Ptr{Base.GMP.Limb}, up::Ptr{Base.GMP.Limb}, un::Int, vp::Ptr{Base.GMP.Limb}, vn::Int)::Base.GMP.Limb
    local cy = Base.GMP.Limb(0)
    for i in 1:un
        local ul = unsafe_load(up, i)
        local vl = i <= vn ? unsafe_load(vp, i) : Base.GMP.Limb(0)
        local sl = ul + vl
        local rl = sl + cy
        cy = Base.GMP.Limb((sl < ul) | (rl < sl))
        unsafe_store!(rp, rl, i)
    end
    return cy
end
@quarantine pin"julia/base/gmp.jl:159 realloc2!" "GMP's mpn_sub (gmp.h, mpn/generic/sub_n.c), which mpz_add and mpz_sub call (mpz/aors.h)" Base.unsafe_load function gmp_mpn_sub(rp::Ptr{Base.GMP.Limb}, up::Ptr{Base.GMP.Limb}, un::Int, vp::Ptr{Base.GMP.Limb}, vn::Int)::Base.GMP.Limb
    local cy = Base.GMP.Limb(0)
    for i in 1:un
        local ul = unsafe_load(up, i)
        local vl = i <= vn ? unsafe_load(vp, i) : Base.GMP.Limb(0)
        local sl = ul - vl
        local rl = sl - cy
        cy = Base.GMP.Limb((sl > ul) | (rl > sl))
        unsafe_store!(rp, rl, i)
    end
    return cy
end
# mpn/generic/cmp.c mpn_cmp, the sign of {up, n} - {vp, n}; and libgmp's __gmpn_cmp itself, which Base's mpn_cmp calls
@quarantine pin"julia/base/gmp.jl:249 mpn_cmp" "Base's mpn_cmp calls libgmp's __gmpn_cmp (GMP 6.3.0 mpn/generic/cmp.c), one pass over the limbs" Base.unsafe_load @noinline function __gmpn_cmp(up::Ptr{Base.GMP.Limb}, vp::Ptr{Base.GMP.Limb}, n::Clong)::Cint
    for i in n:-1:1
        local ul = unsafe_load(up, i)
        local vl = unsafe_load(vp, i)
        ul == vl || return ul > vl ? Cint(1) : Cint(-1)
    end
    return Cint(0)
end
@quarantine pin"julia/base/gmp.jl:224 mpn_popcount" "Base's mpn_popcount calls libgmp's __gmpn_popcount (GMP 6.3.0 mpn/generic/popham.c), one pass over the limbs" Base.count_ones @noinline function __gmpn_popcount(p::Ptr{Base.GMP.Limb}, n::Csize_t)::Culong
    local r = Culong(0)
    for i in 1:Int(n)
        r += count_ones(unsafe_load(p, i)) % Culong
    end
    return r
end
# mpz/aors.h, mpz_add and mpz_sub: w = u + v, v the limbs `vp` of the signed size `vsize` (mpz_sub's negated); w may be u or v
@quarantine pin"julia/base/gmp.jl:159 realloc2!" "GMP's mpz_add and mpz_sub (GMP 6.3.0 mpz/aors.h), one body over a signed size" Base.abs @noinline function gmp_mpz_aors(w::Ptr{BigInt}, u::Ptr{BigInt}, vp::Ptr{Base.GMP.Limb}, vsize::Int)::Nothing
    local usize = Int(gmp_siz(u))
    local up = gmp_ptr(u)
    if abs(usize) < abs(vsize)
        usize, vsize = vsize, usize
        up, vp = vp, up
    end
    local un, vn = abs(usize), abs(vsize)
    # if not space for w (and possible carry), increase space; u's and v's limbs stay the ones read above where w is u or v
    local wp = un + 1 > gmp_alloc(w) ? gmp_mpz_realloc(w, un + 1) : gmp_ptr(w)
    local wsize = un
    if usize ⊻ vsize < 0
        # different signs: the sign of the larger in absolute value
        if un != vn
            gmp_mpn_sub(wp, up, un, vp, vn)
        elseif __gmpn_cmp(up, vp, Clong(un)) < 0
            gmp_mpn_sub(wp, vp, un, up, un)
            usize = -usize
        else
            gmp_mpn_sub(wp, up, un, vp, un)
        end
        while wsize > 0 && unsafe_load(wp, wsize) == 0
            wsize -= 1
        end
    else
        local cy = gmp_mpn_add(wp, up, un, vp, vn)
        unsafe_store!(wp, cy, un + 1)
        wsize = un + Int(cy)
    end
    gmp_set_siz!(w, Cint(usize < 0 ? -wsize : wsize))
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "Base's MPZ.add! calls libgmp's __gmpz_add (GMP 6.3.0 mpz/aors.h, mpz/add.c)" Core.Nothing @noinline __gmpz_add(w::Ptr{BigInt}, u::Ptr{BigInt}, v::Ptr{BigInt})::Nothing = gmp_mpz_aors(w, u, gmp_ptr(v), Int(gmp_siz(v)))
@quarantine pin"julia/base/gmp.jl:154 gmpz" "Base's MPZ.sub! calls libgmp's __gmpz_sub (GMP 6.3.0 mpz/aors.h, mpz/sub.c)" Core.Nothing @noinline __gmpz_sub(w::Ptr{BigInt}, u::Ptr{BigInt}, v::Ptr{BigInt})::Nothing = gmp_mpz_aors(w, u, gmp_ptr(v), -Int(gmp_siz(v)))
# mpz/aors_ui.h and mpz/ui_sub.c: the unsigned long as a number of one limb, or none
@quarantine pin"julia/base/gmp.jl:154 gmpz" "a Culong operand of GMP's is a number of one limb" Base.unsafe_store! function gmp_ui_limb(v::Culong)::Ptr{Base.GMP.Limb}
    local p = gmp_allocate_limbs(1)
    unsafe_store!(p, v, 1)
    return p
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "Base's MPZ.add_ui! calls libgmp's __gmpz_add_ui (GMP 6.3.0 mpz/aors_ui.h)" Core.Int @noinline __gmpz_add_ui(w::Ptr{BigInt}, u::Ptr{BigInt}, v::Culong)::Nothing = gmp_mpz_aors(w, u, gmp_ui_limb(v), Int(v != 0))
@quarantine pin"julia/base/gmp.jl:154 gmpz" "Base's MPZ.sub_ui! calls libgmp's __gmpz_sub_ui (GMP 6.3.0 mpz/aors_ui.h)" Core.Int @noinline __gmpz_sub_ui(w::Ptr{BigInt}, u::Ptr{BigInt}, v::Culong)::Nothing = gmp_mpz_aors(w, u, gmp_ui_limb(v), -Int(v != 0))
@quarantine pin"julia/base/gmp.jl:191 ui_sub!" "Base's ui_sub! calls libgmp's __gmpz_ui_sub (GMP 6.3.0 mpz/ui_sub.c), u - v as the negative of v - u" Core.Int @noinline function __gmpz_ui_sub(w::Ptr{BigInt}, u::Culong, v::Ptr{BigInt})::Nothing
    gmp_mpz_aors(w, v, gmp_ui_limb(u), -Int(u != 0))
    gmp_set_siz!(w, -gmp_siz(w))
    return nothing
end
# mpz/mul_i.h, compiled as mpz_mul_ui
@quarantine pin"julia/base/gmp.jl:154 gmpz" "Base's MPZ.mul_ui! calls libgmp's __gmpz_mul_ui (GMP 6.3.0 mpz/mul_i.h)" Base.abs @noinline function __gmpz_mul_ui(prod::Ptr{BigInt}, mult::Ptr{BigInt}, small_mult::Culong)::Nothing
    local sign_product = Int(gmp_siz(mult))
    if sign_product == 0 || small_mult == 0
        gmp_set_siz!(prod, Cint(0))
        return nothing
    end
    local size = abs(sign_product)
    local up = gmp_ptr(mult)
    local pp = size + 1 > gmp_alloc(prod) ? gmp_mpz_realloc(prod, size + 1) : gmp_ptr(prod)
    local cy = gmp_mpn_mul_1(pp, up, size, Base.GMP.Limb(small_mult))
    unsafe_store!(pp, cy, size + 1)
    size += Int(cy != 0)
    gmp_set_siz!(prod, Cint(sign_product < 0 ? -size : size))
    return nothing
end
# mpz/set.c, mpz/neg.c: w's limbs a copy of u's, its size u's or the opposite
@quarantine pin"julia/base/gmp.jl:154 gmpz" "GMP's mpz_set and mpz_neg (GMP 6.3.0 mpz/set.c, mpz/neg.c), one body over the size w is given" Base.unsafe_copyto! function gmp_mpz_set(w::Ptr{BigInt}, u::Ptr{BigInt}, usize::Cint)::Nothing
    local size = abs(Int(usize))
    if w != u && size != 0
        local up = gmp_ptr(u)
        local wp = size > gmp_alloc(w) ? gmp_mpz_realloc(w, size) : gmp_ptr(w)
        unsafe_copyto!(wp, up, size)
    end
    gmp_set_siz!(w, usize)
    return nothing
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "Base's MPZ.set! calls libgmp's __gmpz_set (GMP 6.3.0 mpz/set.c)" Core.Nothing @noinline __gmpz_set(w::Ptr{BigInt}, u::Ptr{BigInt})::Nothing = gmp_mpz_set(w, u, gmp_siz(u))
@quarantine pin"julia/base/gmp.jl:154 gmpz" "Base's MPZ.neg! calls libgmp's __gmpz_neg (GMP 6.3.0 mpz/neg.c)" Core.Nothing @noinline __gmpz_neg(w::Ptr{BigInt}, u::Ptr{BigInt})::Nothing = gmp_mpz_set(w, u, -gmp_siz(u))
# mpz/set_ui.c
@quarantine pin"julia/base/gmp.jl:154 gmpz" "Base's MPZ.set_ui! calls libgmp's __gmpz_set_ui (GMP 6.3.0 mpz/set_ui.c)" Base.unsafe_store! @noinline function __gmpz_set_ui(dest::Ptr{BigInt}, val::Culong)::Nothing
    local dp = gmp_alloc(dest) < 1 ? gmp_mpz_realloc(dest, 1) : gmp_ptr(dest)
    unsafe_store!(dp, val, 1)
    gmp_set_siz!(dest, Cint(val != 0))
    return nothing
end
# mpz/cmp_ui.c
@quarantine pin"julia/base/gmp.jl:246 cmp_ui" "Base's cmp_ui calls libgmp's __gmpz_cmp_ui (GMP 6.3.0 mpz/cmp_ui.c)" Base.unsafe_load @noinline function __gmpz_cmp_ui(u::Ptr{BigInt}, v_digit::Culong)::Cint
    local un = gmp_siz(u)
    un == 0 && return -Cint(v_digit != 0)
    un == 1 || return un
    local ul = unsafe_load(gmp_ptr(u), 1)
    return ul > v_digit ? Cint(1) : ul < v_digit ? Cint(-1) : Cint(0)
end
# mpz/init.c: no limbs until the number is given some
@quarantine pin"julia/base/gmp.jl:156 init!" "Base's init! calls libgmp's __gmpz_init (GMP 6.3.0 mpz/init.c)" Base.Cint @noinline function __gmpz_init(x::Ptr{BigInt})::Nothing
    gmp_set_ptr!(x, gmp_allocate_limbs(1))
    gmp_set_alloc!(x, Cint(1))
    gmp_set_siz!(x, Cint(0))
    return nothing
end
# mpz/limbs_write.c and mpz/limbs_finish.c: room for n limbs, and the size of a number whose limbs its caller wrote
@quarantine pin"julia/base/gmp.jl:267 limbs_write!" "Base's limbs_write! calls libgmp's __gmpz_limbs_write (GMP 6.3.0 mpz/limbs_write.c)" Core.Int @noinline __gmpz_limbs_write(x::Ptr{BigInt}, n::Clong)::Ptr{Base.GMP.Limb} = n > gmp_alloc(x) ? gmp_mpz_realloc(x, Int(n)) : gmp_ptr(x)
@quarantine pin"julia/base/gmp.jl:268 limbs_finish!" "Base's limbs_finish! calls libgmp's __gmpz_limbs_finish (GMP 6.3.0 mpz/limbs_finish.c)" Base.abs @noinline function __gmpz_limbs_finish(x::Ptr{BigInt}, xs::Clong)::Nothing
    local xn = abs(xs)
    local p = gmp_ptr(x)
    while xn > 0 && unsafe_load(p, xn) == 0
        xn -= 1
    end
    gmp_set_siz!(x, Cint(xs < 0 ? -xn : xn))
    return nothing
end

# What the calls of GMP's own code need beside dev/clib/ports.jl's: a size widened from wasm32's size_t, texts copied in and out,
# a number changed in place, a result whose size is bounded before the call
@quarantine pin"julia/base/gmp.jl:162 sizeinbase" "Base's sizeinbase calls libgmp's __gmpz_sizeinbase, whose size_t is 32 bits on wasm32" Core.UInt32 @noinline __gmpz_sizeinbase(x::Ptr{BigInt}, base::Cint)::Csize_t =
    Csize_t(ccall((:__gmpz_sizeinbase, "julia_c"), UInt32, (UInt32, Int32), mpz_operand(UInt32(1), x), base))
@quarantine pin"julia/base/gmp.jl:252 get_str!" "Base's get_str! calls libgmp's __gmpz_get_str, GMP's own, its text copied out" Core.UInt32 @noinline function __gmpz_get_str(str::Ptr{Cchar}, base::Cint, x::Ptr{BigInt})::Ptr{Cchar}
    local a = mpz_operand(UInt32(1), x)
    local n = ccall((:__gmpz_sizeinbase, "julia_c"), UInt32, (UInt32, Int32), a, abs(base))
    local text = c_room(UInt32(2), n + UInt32(2))
    ccall((:__gmpz_get_str, "julia_c"), UInt32, (UInt32, Int32, UInt32), text, base, a)
    local len = 0
    while c_load8(text + (len % UInt32)) != 0
        len += 1
    end
    # without its NUL: the text goes to a String of its length (julia/base/gmp.jl string), which natively has one past its end
    c_copy_out(Ptr{UInt8}(str), text, len)
    len > 1 << 19 && c_trim()
    return str
end
@quarantine pin"julia/base/gmp.jl:253 set_str!" "Base's set_str! calls libgmp's __gmpz_set_str, GMP's own, over a copy of the text" Core.UInt32 @noinline function __gmpz_set_str(x::Ptr{BigInt}, str::Ptr{UInt8}, base::Cint)::Cint
    local rc = ccall((:__gmpz_set_str, "julia_c"), Int32, (UInt32, UInt32, Int32), mpz_result(UInt32(0)), c_string_in(UInt32(1), str), base)
    rc == 0 && mpz_take(x, UInt32(0))
    mpz_done(x)
    return rc
end
# mpn/generic/set_str.c, of digits already turned to their values, which a package's reader of numbers calls (Parsers.jl's): the
# limbs they make, no more bytes than there are digits
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpn_set_str, GMP's own, over a copy of the digits, its limbs copied out" Core.UInt32 @noinline function __gmpn_set_str(rp::Ptr{Base.GMP.Limb}, str::Ptr{UInt8}, n::Csize_t, base::Cint)::Clong
    local digits = c_room(UInt32(1), n % UInt32)
    c_copy_in(digits, str, Int(n))
    local limbs = c_room(UInt32(2), (n + 0x20) % UInt32)
    local size = ccall((:__gmpn_set_str, "julia_c"), Int64, (UInt32, UInt32, UInt32, Int32), limbs, digits, n % UInt32, base)
    for i in 1:Int(size)
        unsafe_store!(rp, c_load64(limbs + ((8 * (i - 1)) % UInt32)), i)
    end
    return size
end
@quarantine pin"julia/base/gmp.jl:270 setbit!" "Base's setbit! calls libgmp's __gmpz_setbit, GMP's own, over a number it may grow" Core.UInt32 @noinline function __gmpz_setbit(x::Ptr{BigInt}, bit::Culong)::Nothing
    mpz_fits(Float64(bit))
    ccall((:__gmpz_set, "julia_c"), Cvoid, (UInt32, UInt32), mpz_result(UInt32(0)), mpz_operand(UInt32(1), x))
    ccall((:__gmpz_setbit, "julia_c"), Cvoid, (UInt32, UInt64), mpz_result(UInt32(0)), bit)
    mpz_take(x, UInt32(0))
    return mpz_done(x)
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "Base's MPZ.mul_2exp! calls libgmp's __gmpz_mul_2exp, GMP's own, a result it could not hold raising first" Core.UInt32 @noinline function __gmpz_mul_2exp(w::Ptr{BigInt}, u::Ptr{BigInt}, v::Culong)::Nothing
    gmp_siz(u) == 0 || mpz_fits(64.0 * abs(Int(gmp_siz(u))) + Float64(v))
    ccall((:__gmpz_mul_2exp, "julia_c"), Cvoid, (UInt32, UInt32, UInt64), mpz_result(UInt32(0)), mpz_operand(UInt32(1), u), v)
    mpz_take(w, UInt32(0))
    return mpz_done(w)
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "Base's MPZ.pow_ui! calls libgmp's __gmpz_pow_ui, GMP's own, a result it could not hold raising first" Core.UInt32 @noinline function __gmpz_pow_ui(w::Ptr{BigInt}, u::Ptr{BigInt}, v::Culong)::Nothing
    # 1 and -1 stay of one limb, where GMP would make room for every power as if they grew
    if abs(gmp_siz(u)) == 1 && unsafe_load(gmp_ptr(u)) == 1
        return __gmpz_set_si(w, gmp_siz(u) < 0 && isodd(v) ? Clong(-1) : Clong(1))
    end
    gmp_siz(u) == 0 || mpz_fits((64.0 * max(abs(Int(gmp_siz(u))) - 1, 0) + 1.0) * Float64(v))
    ccall((:__gmpz_pow_ui, "julia_c"), Cvoid, (UInt32, UInt32, UInt64), mpz_result(UInt32(0)), mpz_operand(UInt32(1), u), v)
    mpz_take(w, UInt32(0))
    return mpz_done(w)
end
# the numbers Combinatorics.jl and Primes.jl ask libgmp for, by how many bits each has at most: n/k factors under n, the golden ratio's n-th power, and
# the primes up to n, whose product is under 2.8^n (Rosser and Schoenfeld 1962)
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_2fac_ui, GMP's own, a result it could not hold raising first" Core.UInt32 @noinline function __gmpz_2fac_ui(w::Ptr{BigInt}, n::Culong)::Nothing
    mpz_fits((Float64(n) / 2 + 1) * (8 * sizeof(n) - leading_zeros(n)))
    ccall((:__gmpz_2fac_ui, "julia_c"), Cvoid, (UInt32, UInt64), mpz_result(UInt32(0)), n)
    mpz_take(w, UInt32(0))
    return mpz_done(w)
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_mfac_uiui, GMP's own, a result it could not hold raising first" Core.UInt32 @noinline function __gmpz_mfac_uiui(w::Ptr{BigInt}, n::Culong, k::Culong)::Nothing
    mpz_fits((Float64(n) / max(k, 1) + 1) * (8 * sizeof(n) - leading_zeros(n)))
    ccall((:__gmpz_mfac_uiui, "julia_c"), Cvoid, (UInt32, UInt64, UInt64), mpz_result(UInt32(0)), n, k)
    mpz_take(w, UInt32(0))
    return mpz_done(w)
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_fib_ui, GMP's own, a result it could not hold raising first" Core.UInt32 @noinline function __gmpz_fib_ui(w::Ptr{BigInt}, n::Culong)::Nothing
    mpz_fits(0.6943 * Float64(n))
    ccall((:__gmpz_fib_ui, "julia_c"), Cvoid, (UInt32, UInt64), mpz_result(UInt32(0)), n)
    mpz_take(w, UInt32(0))
    return mpz_done(w)
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_lucnum_ui, GMP's own, a result it could not hold raising first" Core.UInt32 @noinline function __gmpz_lucnum_ui(w::Ptr{BigInt}, n::Culong)::Nothing
    mpz_fits(0.6943 * Float64(n) + 1)
    ccall((:__gmpz_lucnum_ui, "julia_c"), Cvoid, (UInt32, UInt64), mpz_result(UInt32(0)), n)
    mpz_take(w, UInt32(0))
    return mpz_done(w)
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "libgmp's __gmpz_primorial_ui, GMP's own, a result it could not hold raising first" Core.UInt32 @noinline function __gmpz_primorial_ui(w::Ptr{BigInt}, n::Culong)::Nothing
    mpz_fits(1.4855 * Float64(n))
    ccall((:__gmpz_primorial_ui, "julia_c"), Cvoid, (UInt32, UInt64), mpz_result(UInt32(0)), n)
    mpz_take(w, UInt32(0))
    return mpz_done(w)
end
@quarantine pin"julia/base/gmp.jl:154 gmpz" "Base's MPZ.fac_ui! calls libgmp's __gmpz_fac_ui, GMP's own, a result it could not hold raising first" Core.UInt32 @noinline function __gmpz_fac_ui(w::Ptr{BigInt}, n::Culong)::Nothing
    mpz_fits(Float64(n) * max(8 * sizeof(n) - leading_zeros(n) - 2, 0))
    ccall((:__gmpz_fac_ui, "julia_c"), Cvoid, (UInt32, UInt64), mpz_result(UInt32(0)), n)
    mpz_take(w, UInt32(0))
    return mpz_done(w)
end

# libgmp's mpq functions Base.GMP.MPQ calls: an mpq_t is Base's _MPQ, two mpz_t's fields in a row (julia/base/gmp.jl:925), its
# numerator's at its start and its denominator's at num's size past it; two results in a row are GMP's own mpq_t
@quarantine pin"julia/base/gmp.jl:925 _MPQ" "an mpq_t is two mpz_t in a row, its denominator's fields read as a BigInt's through the pointer Base passes" Base.fieldoffset const GMP_MPQ_DEN_OFFSET::UInt = fieldoffset(Base.GMP.MPQ._MPQ, 4)
@quarantine pin"julia/base/gmp.jl:923 gmpq" "the numerator of an mpq_t, read as an mpz_t" Core.Ptr gmp_num(x::Ptr{Base.GMP.MPQ._MPQ})::Ptr{BigInt} = Ptr{BigInt}(x)
@quarantine pin"julia/base/gmp.jl:923 gmpq" "the denominator of an mpq_t, read as an mpz_t" Core.Ptr gmp_den(x::Ptr{Base.GMP.MPQ._MPQ})::Ptr{BigInt} = Ptr{BigInt}(x + GMP_MPQ_DEN_OFFSET)
@quarantine pin"julia/base/gmp.jl:923 gmpq" "an mpq_t operand of GMP's own code, its two numbers copied in" Core.UInt32 @noinline function mpq_operand(k::UInt32, x::Ptr{Base.GMP.MPQ._MPQ})::UInt32
    local n, d = gmp_num(x), gmp_den(x)
    local nn, dn = abs(Int(gmp_siz(n))), abs(Int(gmp_siz(d)))
    nn + dn >= 1 << 27 && gmp_overflow_in_mpz()
    local a = c_room(k, (24 + 8 * (nn + dn)) % UInt32)
    mpz_copy_in(a, a + UInt32(24), gmp_siz(n), n)
    mpz_copy_in(a + UInt32(12), a + ((24 + 8 * nn) % UInt32), gmp_siz(d), d)
    return a
end
@quarantine pin"julia/base/gmp.jl:944 sync_rational!" "an mpq_t result of GMP's own code, its two numbers copied out" Core.UInt32 @noinline function mpq_take(x::Ptr{Base.GMP.MPQ._MPQ})::Nothing
    mpz_take(gmp_num(x), UInt32(0))
    mpz_take(gmp_den(x), UInt32(1))
    mpz_done(gmp_num(x))
    return mpz_done(gmp_den(x))
end
@quarantine pin"julia/base/gmp.jl:923 gmpq" "Base's Rational{BigInt} constructor calls libgmp's __gmpq_canonicalize, GMP's own, over a copy it changes in place" Core.UInt32 @noinline function __gmpq_canonicalize(x::Ptr{Base.GMP.MPQ._MPQ})::Nothing
    ccall((:__gmpz_set, "julia_c"), Cvoid, (UInt32, UInt32), mpz_result(UInt32(0)), mpz_operand(UInt32(2), gmp_num(x)))
    ccall((:__gmpz_set, "julia_c"), Cvoid, (UInt32, UInt32), mpz_result(UInt32(1)), mpz_operand(UInt32(2), gmp_den(x)))
    ccall((:__gmpq_canonicalize, "julia_c"), Cvoid, (UInt32,), mpz_result(UInt32(0)))
    return mpq_take(x)
end
