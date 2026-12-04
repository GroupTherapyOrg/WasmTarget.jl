# libgmp's mpz functions Base.GMP calls (julia/base/gmp.jl's MPZ module, each a ccall of `(:__gmpz_<op>, libgmp)`),
# ported word for word from GMP 6.3.0, the version Julia's GMP_jll links (mpz/init2.c, mpz/realloc.c, mpz/mul_i.h with
# mpz/mul_si.c, mpn/generic/mul_1.c, mpz/cmp_si.c, mpz/scan1.c, mpz/clear.c), with GMP_NAIL_BITS 0 and a 64-bit limb,
# Julia's Limb (julia/base/gmp.jl:52 BITS_PER_LIMB). Julia's process links libgmp and calls each by its name; a wasm
# module has no libgmp, so a module holds a port where a foreign call of its program names it (src/julia/subset.jl
# libjulia_ports, reached_runtime_ports), as a static link pulls an archive member only where the program references it.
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
# rtutils.jl ptls_finalizers)
@quarantine pin"julia/src/gc-stock.c:3793 jl_gc_counted_free_with_size" "GMP's mpz_clear (mpz/clear.c) frees an mpz_t's limbs by the free function Julia sets (julia/base/gmp.jl:117), jl_gc_counted_free_with_size; a wasm module's limbs are a Memory{Limb} its collector frees, so the port frees nothing" Core.Nothing @noinline __gmpz_clear(x::Ptr{BigInt})::Nothing = nothing

# mpz/set_str.c mpz_set_str: parse a NUL-terminated ASCII integer string in base 0 or 2..62 into an mpz_t
@quarantine pin"julia/base/gmp.jl:253 set_str!" "Base.GMP.MPZ.set_str! calls libgmp __gmpz_set_str (GMP 6.3.0 mpz/set_str.c); a wasm module has no libgmp, so its body is ported" Base.unsafe_load @noinline function __gmpz_set_str(x::Ptr{BigInt}, str::Ptr{UInt8}, base::Cint)::Cint
    local i = 0
    local c = unsafe_load(str, 1)
    while c == 0x20 || (c >= 0x09 && c <= 0x0d)
        i += 1
        c = unsafe_load(str, i + 1)
    end
    local neg = false
    if c == 0x2d # minus
        neg = true
        i += 1
        c = unsafe_load(str, i + 1)
    end
    local b = Int(base)
    if b == 0
        if c == 0x30
            local c2 = unsafe_load(str, i + 2)
            if c2 == 0x78 || c2 == 0x58
                b = 16
                i += 2
                c = unsafe_load(str, i + 1)
            elseif c2 == 0x62 || c2 == 0x42
                b = 2
                i += 2
                c = unsafe_load(str, i + 1)
            else
                b = 8
            end
        else
            b = 10
        end
    end
    (b < 2 || b > 62) && return Cint(-1)
    local sz = 0
    local alloc = Int(gmp_alloc(x))
    local mp = alloc == 0 ? gmp_mpz_realloc(x, 1) : gmp_ptr(x)
    alloc = Int(gmp_alloc(x))
    local saw_digit = false
    while c != 0x00
        if c == 0x20 || (c >= 0x09 && c <= 0x0d)
            i += 1
            c = unsafe_load(str, i + 1)
            continue
        end
        local d::Int = if c >= 0x30 && c <= 0x39
            Int(c - 0x30)
        elseif c >= 0x41 && c <= 0x5a
            Int(c - 0x41) + 10
        elseif c >= 0x61 && c <= 0x7a
            b <= 36 ? Int(c - 0x61) + 10 : Int(c - 0x61) + 36
        else
            return Cint(-1)
        end
        d >= b && return Cint(-1)
        saw_digit = true
        local carry = UInt128(d)
        local ub = UInt128(b)
        for k in 1:sz
            local limb = UInt128(unsafe_load(mp, k))
            local prod = limb * ub + carry
            unsafe_store!(mp, Base.GMP.Limb(prod & UInt128(typemax(UInt64))), k)
            carry = prod >> 64
        end
        if carry != UInt128(0)
            if sz >= alloc
                mp = gmp_mpz_realloc(x, max(alloc * 2, sz + 1))
                alloc = Int(gmp_alloc(x))
            end
            sz += 1
            unsafe_store!(mp, Base.GMP.Limb(carry), sz)
        end
        i += 1
        c = unsafe_load(str, i + 1)
    end
    saw_digit || return Cint(-1)
    gmp_set_siz!(x, neg ? Cint(-sz) : Cint(sz))
    return Cint(0)
end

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

# mpz/mul.c mpz_mul (via mpn_mul_basecase): w = u * v; handles w == u or w == v aliasing via fresh limbs
@quarantine pin"julia/base/gmp.jl:200 mul_si!" "Base's MPZ.mul! (julia/base/gmp.jl:171) calls libgmp's __gmpz_mul (GMP 6.3.0 mpz/mul.c, mpn/generic/mul_basecase.c), BigInt's product with a BigInt; a wasm module has no libgmp, so its body is ported" Base.abs @noinline function __gmpz_mul(w::Ptr{BigInt}, u::Ptr{BigInt}, v::Ptr{BigInt})::Nothing
    local usize = Int(gmp_siz(u))
    local vsize = Int(gmp_siz(v))
    if usize == 0 || vsize == 0
        gmp_set_siz!(w, Cint(0))
        return nothing
    end
    local sign_product = usize ⊻ vsize
    local un = abs(usize)
    local vn = abs(vsize)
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
