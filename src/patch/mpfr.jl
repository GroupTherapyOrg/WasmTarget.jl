# A BigFloat's limbs begin with MPFR's struct, whose fourth word is the address of its own significand (julia/base/mpfr.jl:110
# BigFloatLayout). Natively the constructor stores a pointer there and each conversion for a foreign call checks it. A module's
# Memory of limbs cannot hold a pointer, and MPFR reads a copy of the number in its own memory, where the port writes the copy's
# address (src/julia/runtime/mpfr.jl): the word stays 0, and these two do what Base's do but for it.
@quarantine pin"julia/base/mpfr.jl:219 unsafe_convert" "a BigFloat's word for its significand's address is not stored in a module, whose Memory of limbs holds no pointer" Base.unsafe_convert @overlay METHOD_TABLE Base.unsafe_convert(::Type{Ref{BigFloat}}, x::Base.MPFR.BigFloatData)::Ptr{BigFloat} =
    Ptr{BigFloat}(Base.unsafe_convert(Ptr{Base.GMP.Limb}, getfield(x, :d)))
@quarantine pin"julia/base/mpfr.jl:302 BigFloat" "a BigFloat's word for its significand's address is not stored in a module, whose Memory of limbs holds no pointer" Base.MPFR.BigFloat @overlay METHOD_TABLE function Base.MPFR.BigFloat(; precision::Integer = Base.MPFR._precision_with_base_2(BigFloat))::BigFloat
    precision < 1 && throw(DomainError(precision, "`precision` cannot be less than 1."))
    local nb = ccall((:mpfr_custom_get_size, "libmpfr"), Csize_t, (Clong,), precision)
    local nl = (nb + Base.MPFR.offset_p + sizeof(Base.GMP.Limb) - 1) ÷ sizeof(Base.GMP.Limb)
    local d = Memory{Base.GMP.Limb}(undef, nl % Int)
    d[1] = Clong(precision) % UInt64
    d[2] = 1
    d[3] = Base.MPFR.mpfr_special_exponent_nan % UInt64
    return Base.MPFR._BigFloat(d)
end

# Base's export! passes GMP a pointer to elements of any integer type; here the words are taken from the number's limbs one at a
# time, by mpz_export's own definition (GMP 6.3.0 mpz/export.c): word i holds bits i * numb to (i + 1) * numb - 1 of the
# magnitude, numb = 8 * size - nails, most significant word first where order is 1, each word's bytes swapped where endian is 1
@quarantine pin"julia/base/gmp.jl:256 export!" "GMP's mpz_export writes words of any size through a void pointer; the words are read from the number's limbs, by its definition" Base.GMP.MPZ.export! @overlay METHOD_TABLE function Base.GMP.MPZ.export!(a::AbstractVector{T}, n::BigInt; order::Integer = -1, nails::Integer = 0, endian::Integer = 0)::Tuple{AbstractVector{T},Int} where {T<:Base.BitInteger}
    stride(a, 1) == 1 || throw(ArgumentError("a must have stride 1"))
    local ndigits = cld(Base.GMP.MPZ.sizeinbase(n, 2), 8 * sizeof(T) - nails)
    length(a) < ndigits && resize!(a, ndigits)
    local size = abs(Int(n.size))
    local count = size == 0 ? 0 : Int(ndigits)::Int
    local numb = 8 * sizeof(T) - Int(nails)::Int
    local mask = numb == 8 * sizeof(T) ? ~zero(unsigned(T)) : (one(unsigned(T)) << numb) - one(unsigned(T))
    for i in 0:count - 1
        local bit = i * numb
        local w = zero(unsigned(T))
        local got = 0
        while got < numb && (bit + got) >> 6 < size
            local k = bit + got
            w |= ((unsafe_load(n.d, (k >> 6) + 1) >> (k & 63)) % unsigned(T)) << got
            got += 64 - (k & 63)
        end
        w &= mask
        a[order == 1 ? count - i : i + 1] = (endian == 1 ? bswap(w) : w) % T
    end
    return a, count
end
