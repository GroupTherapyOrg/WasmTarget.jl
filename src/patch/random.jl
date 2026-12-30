# Random.XoshiroSimd bulk generation by overlay (julia/stdlib/Random/src/XoshiroSimd.jl:25 _lshr,
# :168 xoshiro_bulk, :180/:211 xoshiro_bulk_nosimd): Base's XoshiroSimd uses llvmcall SIMD vector
# intrinsics for multi-lane Xoshiro256++ and a Ref-pointer memcpy for trailing bytes, neither of
# which exists in WasmGC. These pure-Julia N-lane forkRand implementations reproduce Base's exact
# bulk stream bit-for-bit with zero llvmcall intrinsics. The overlays are consistent.
# precedent(dart: the wasm target's @patch libraries, sdk/lib/_internal/wasm; gpucompiler: a device's
# overlays of Base in its method table).

@quarantine pin"julia/stdlib/Random/src/XoshiroSimd.jl:25 _lshr" "julia/stdlib/Random/src/XoshiroSimd.jl:25 _lshr uses llvmcall for unsigned 64-bit shift right; use Julia's >>> operator" Random.XoshiroSimd._lshr @consistent_overlay METHOD_TABLE @inline function Random.XoshiroSimd._lshr(x::UInt64, y::Int64)::UInt64
    return x >>> (y % UInt64)
end

@quarantine pin"julia/stdlib/Random/src/XoshiroSimd.jl:253 xoshiro_bulk_simd" "pure-Julia N-lane forkRand Xoshiro256++ helper replacing llvmcall SIMD in julia/stdlib/Random/src/XoshiroSimd.jl:253 xoshiro_bulk_simd" Random.XoshiroSimd.forkRand function _xoshiro_bulk_simd(rng::Union{Random.TaskLocalRNG, Random.Xoshiro}, dst::Ptr{UInt8}, len::Int, ::Type{T}, ::Val{N}, f::F)::Int where {T, N, F}
    local fs0, fs1, fs2, fs3 = Random.XoshiroSimd.forkRand(rng, Val(N))
    local s0 = Vector{UInt64}(undef, N)
    local s1 = Vector{UInt64}(undef, N)
    local s2 = Vector{UInt64}(undef, N)
    local s3 = Vector{UInt64}(undef, N)
    @inbounds for k in 1:N
        s0[k] = fs0[k].value
        s1[k] = fs1[k].value
        s2[k] = fs2[k].value
        s3[k] = fs3[k].value
    end
    local i = 0
    local step = 8 * N
    while i + step <= len
        @inbounds for k in 1:N
            local a0 = s0[k]
            local a1 = s1[k]
            local a2 = s2[k]
            local a3 = s3[k]
            local sum03 = a0 + a3
            local res = ((sum03 << 23) | (sum03 >>> 41)) + a0
            local t = a1 << 17
            a2 = xor(a2, a0)
            a3 = xor(a3, a1)
            a1 = xor(a1, a2)
            a0 = xor(a0, a3)
            a2 = xor(a2, t)
            a3 = (a3 << 45) | (a3 >>> 19)
            s0[k] = a0
            s1[k] = a1
            s2[k] = a2
            s3[k] = a3
            unsafe_store!(reinterpret(Ptr{UInt64}, dst + i + (k - 1) * 8), f(res, T)::UInt64)
        end
        i += step
    end
    return i
end

@quarantine pin"julia/stdlib/Random/src/XoshiroSimd.jl:272 xoshiro_bulk_simd" "pure-Julia N-lane forkRand Xoshiro256++ Bool helper replacing llvmcall SIMD in julia/stdlib/Random/src/XoshiroSimd.jl:272 xoshiro_bulk_simd" Random.XoshiroSimd.forkRand function _xoshiro_bulk_simd(rng::Union{Random.TaskLocalRNG, Random.Xoshiro}, dst::Ptr{UInt8}, len::Int, ::Type{Bool}, ::Val{N}, f)::Int where {N}
    local fs0, fs1, fs2, fs3 = Random.XoshiroSimd.forkRand(rng, Val(N))
    local s0 = Vector{UInt64}(undef, N)
    local s1 = Vector{UInt64}(undef, N)
    local s2 = Vector{UInt64}(undef, N)
    local s3 = Vector{UInt64}(undef, N)
    local resv = Vector{UInt64}(undef, N)
    @inbounds for k in 1:N
        s0[k] = fs0[k].value
        s1[k] = fs1[k].value
        s2[k] = fs2[k].value
        s3[k] = fs3[k].value
    end
    local i = 0
    local step = 64 * N
    while i + step <= len
        @inbounds for k in 1:N
            local a0 = s0[k]
            local a1 = s1[k]
            local a2 = s2[k]
            local a3 = s3[k]
            local sum03 = a0 + a3
            resv[k] = ((sum03 << 23) | (sum03 >>> 41)) + a0
            local t = a1 << 17
            a2 = xor(a2, a0)
            a3 = xor(a3, a1)
            a1 = xor(a1, a2)
            a0 = xor(a0, a3)
            a2 = xor(a2, t)
            a3 = (a3 << 45) | (a3 >>> 19)
            s0[k] = a0
            s1[k] = a1
            s2[k] = a2
            s3[k] = a3
        end
        @inbounds for b in 0:7
            for k in 1:N
                local word = (resv[k] >>> (b % UInt64)) & 0x0101010101010101
                unsafe_store!(reinterpret(Ptr{UInt64}, dst + i + (b * N + k - 1) * 8), word)
            end
        end
        i += step
    end
    return i
end

@quarantine pin"julia/stdlib/Random/src/XoshiroSimd.jl:180 xoshiro_bulk_nosimd" "julia/stdlib/Random/src/XoshiroSimd.jl:180 xoshiro_bulk_nosimd copies trailing bytes via memcpy from a RefValue pointer; write trailing bytes directly via unsafe_store! on managed Ptr{UInt8}" Random.XoshiroSimd.xoshiro_bulk_nosimd @consistent_overlay METHOD_TABLE function Random.XoshiroSimd.xoshiro_bulk_nosimd(rng::Union{Random.TaskLocalRNG, Random.Xoshiro}, dst::Ptr{UInt8}, len::Int, ::Type{T}, f::F)::Nothing where {T, F}
    local s0, s1, s2, s3 = Random.getstate(rng)
    local i = 0
    while i + 8 <= len
        local sum03 = s0 + s3
        local res = ((sum03 << 23) | (sum03 >>> 41)) + s0
        unsafe_store!(reinterpret(Ptr{UInt64}, dst + i), f(res, T)::UInt64)
        local t = s1 << 17
        s2 = xor(s2, s0)
        s3 = xor(s3, s1)
        s1 = xor(s1, s2)
        s0 = xor(s0, s3)
        s2 = xor(s2, t)
        s3 = (s3 << 45) | (s3 >>> 19)
        i += 8
    end
    if i < len
        local sum03 = s0 + s3
        local res = ((sum03 << 23) | (sum03 >>> 41)) + s0
        local t = s1 << 17
        s2 = xor(s2, s0)
        s3 = xor(s3, s1)
        s1 = xor(s1, s2)
        s0 = xor(s0, s3)
        s2 = xor(s2, t)
        s3 = (s3 << 45) | (s3 >>> 19)
        local word = f(res, T)::UInt64
        for b in 0:(len - i - 1)
            unsafe_store!(dst + i + b, (word >>> (8 * b)) % UInt8)
        end
    end
    Random.setstate!(rng, (s0, s1, s2, s3, nothing))
    return nothing
end

@quarantine pin"julia/stdlib/Random/src/XoshiroSimd.jl:213 xoshiro_bulk_nosimd" "julia/stdlib/Random/src/XoshiroSimd.jl:211 Bool xoshiro_bulk_nosimd calls _lshr and copies trailing bytes via RefValue pointer; compute in pure Julia and write trailing bytes directly" Random.XoshiroSimd.xoshiro_bulk_nosimd @consistent_overlay METHOD_TABLE function Random.XoshiroSimd.xoshiro_bulk_nosimd(rng::Union{Random.TaskLocalRNG, Random.Xoshiro}, dst::Ptr{UInt8}, len::Int, ::Type{Bool}, f)::Nothing
    local s0, s1, s2, s3 = Random.getstate(rng)
    local i = 0
    while i + 8 <= len
        local sum03 = s0 + s3
        local res = ((sum03 << 23) | (sum03 >>> 41)) + s0
        local shift = 0
        while i + 8 <= len && shift < 8
            local resLoc = (res >>> (shift % UInt64)) & 0x0101010101010101
            unsafe_store!(reinterpret(Ptr{UInt64}, dst + i), resLoc)
            i += 8
            shift += 1
        end
        local t = s1 << 17
        s2 = xor(s2, s0)
        s3 = xor(s3, s1)
        s1 = xor(s1, s2)
        s0 = xor(s0, s3)
        s2 = xor(s2, t)
        s3 = (s3 << 45) | (s3 >>> 19)
    end
    if i < len
        local sum03 = s0 + s3
        local res = ((sum03 << 23) | (sum03 >>> 41)) + s0
        local resLoc = res & 0x0101010101010101
        for b in 0:(len - i - 1)
            unsafe_store!(dst + i + b, (resLoc >>> (8 * b)) % UInt8)
        end
        local t = s1 << 17
        s2 = xor(s2, s0)
        s3 = xor(s3, s1)
        s1 = xor(s1, s2)
        s0 = xor(s0, s3)
        s2 = xor(s2, t)
        s3 = (s3 << 45) | (s3 >>> 19)
    end
    Random.setstate!(rng, (s0, s1, s2, s3, nothing))
    return nothing
end

@quarantine pin"julia/stdlib/Random/src/XoshiroSimd.jl:168 xoshiro_bulk" "julia/stdlib/Random/src/XoshiroSimd.jl:168 xoshiro_bulk dispatches to llvmcall xoshiro_bulk_simd; route to pure-Julia N-lane _xoshiro_bulk_simd and xoshiro_bulk_nosimd" Random.XoshiroSimd.xoshiro_bulk @consistent_overlay METHOD_TABLE @inline function Random.XoshiroSimd.xoshiro_bulk(rng::Union{Random.TaskLocalRNG, Random.Xoshiro}, dst::Ptr{UInt8}, len::Int, T::Union{Type{UInt8}, Type{Bool}, Type{Float16}, Type{Float32}, Type{Float64}}, ::Val{N}, f::F)::Nothing where {N, F}
    if len >= Random.XoshiroSimd.simdThreshold(T)
        local written = _xoshiro_bulk_simd(rng, dst, len, T, Val(N), f)
        len -= written
        dst += written
    end
    if len != 0
        Random.XoshiroSimd.xoshiro_bulk_nosimd(rng, dst, len, T, f)
    end
    return nothing
end

@quarantine pin"julia/stdlib/Random/src/XoshiroSimd.jl:168 xoshiro_bulk" "5-arg default-f entry for julia/stdlib/Random/src/XoshiroSimd.jl:168 xoshiro_bulk routing to pure-Julia N-lane _xoshiro_bulk_simd and xoshiro_bulk_nosimd" Random.XoshiroSimd.xoshiro_bulk @consistent_overlay METHOD_TABLE @inline function Random.XoshiroSimd.xoshiro_bulk(rng::Union{Random.TaskLocalRNG, Random.Xoshiro}, dst::Ptr{UInt8}, len::Int, T::Union{Type{UInt8}, Type{Bool}, Type{Float16}, Type{Float32}, Type{Float64}}, ::Val{N})::Nothing where {N}
    return Random.XoshiroSimd.xoshiro_bulk(rng, dst, len, T, Val(N), Random.XoshiroSimd._id)
end

# MersenneTwister fills its cache by dSFMT, which writes sixteen bytes at a time and so asks for an array aligned to them. In a module
# it writes its own copy (src/julia/runtime/c_library.jl), aligned by its malloc, and the array has no address to ask
@quarantine pin"julia/stdlib/Random/src/DSFMT.jl:83 dsfmt_fill_array_close1_open2!" "Random asserts the array's address is a multiple of 16 before dSFMT fills it; a wasm module's array has no address, and the copy dSFMT fills is aligned" Random.DSFMT.dsfmt_fill_array_close1_open2! @consistent_overlay METHOD_TABLE function Random.DSFMT.dsfmt_fill_array_close1_open2!(s::Random.DSFMT.DSFMT_state, A::Ptr{Float64}, n::Int)::Nothing
    @assert Random.DSFMT.dsfmt_min_array_size <= n && iseven(n)
    ccall((:dsfmt_fill_array_close1_open2, :libdSFMT), Cvoid, (Ptr{Cvoid}, Ptr{Float64}, Int), s.val, A, n)
    return nothing
end
@quarantine pin"julia/stdlib/Random/src/DSFMT.jl:92 dsfmt_fill_array_close_open!" "Random asserts the array's address is a multiple of 16 before dSFMT fills it; a wasm module's array has no address, and the copy dSFMT fills is aligned" Random.DSFMT.dsfmt_fill_array_close_open! @consistent_overlay METHOD_TABLE function Random.DSFMT.dsfmt_fill_array_close_open!(s::Random.DSFMT.DSFMT_state, A::Ptr{Float64}, n::Int)::Nothing
    @assert Random.DSFMT.dsfmt_min_array_size <= n && iseven(n)
    ccall((:dsfmt_fill_array_close_open, :libdSFMT), Cvoid, (Ptr{Cvoid}, Ptr{Float64}, Int), s.val, A, n)
    return nothing
end
@quarantine pin"julia/stdlib/Random/src/RNGs.jl:566 rand!" "Random shifts what dSFMT writes by how far the array's address is from a multiple of 16; a wasm module's array has no address, and stands at one" Random.rand! @consistent_overlay METHOD_TABLE function Random.rand!(r::Random.MersenneTwister, A::Random.UnsafeView{Float64}, I::Random.SamplerTrivial{<:Random.FloatInterval_64})::Random.UnsafeView{Float64}
    local n = length(A)
    local n2 = (n - 2) ÷ 2 * 2
    n2 < Random.DSFMT.dsfmt_get_min_array_size() && return Random._rand_max383!(r, A, I[])
    Random.fill_array!(r, A.ptr, n2, I[])
    for i in n2+1:n
        A[i] = rand(r, I[])
    end
    return A
end

# a value of the host's random bits (src/julia/runtime/rtutils.jl jl_rand)
@quarantine pin"julia/base/libc.jl:426 getrandom!" "libuv fills a buffer with the OS's random bytes; a wasm array is written a value at a time" Base.reinterpret function random_bits(::Type{T})::T where {T}
    # Julia 1.13 seeds a generator with a tuple
    T <: NTuple && return ntuple(_ -> random_bits(eltype(T)), Val(fieldcount(T)))
    sizeof(T) == 1 && return reinterpret(T, jl_rand() % UInt8)
    sizeof(T) == 2 && return reinterpret(T, jl_rand() % UInt16)
    sizeof(T) == 4 && return reinterpret(T, jl_rand() % UInt32)
    sizeof(T) == 8 && return reinterpret(T, jl_rand())
    sizeof(T) == 16 && return reinterpret(T, (jl_rand() % UInt128) << 64 | jl_rand())
    throw(ArgumentError("random bytes fill values of 1, 2, 4, 8 or 16 bytes"))
end
@quarantine pin"julia/base/libc.jl:426 getrandom!" "libuv fills a buffer with the OS's random bytes, or fails; a wasm module has its host's, which do not" Base.Libc.getrandom! @overlay METHOD_TABLE function Base.Libc.getrandom!(A::Union{Array,Base.RefValue})::Union{Array,Base.RefValue}
    A isa Base.RefValue && (A[] = random_bits(eltype(A)); return A)
    for i in eachindex(A)
        A[i] = random_bits(eltype(A))
    end
    return A
end

# Random seeds the task a session starts in as it is loaded (RNGs.jl:433 __init__). A module's is seeded when it first draws a number, so
# one that draws none asks its host for no random bytes; a state of zeros alone is none a generator has
@quarantine pin"julia/stdlib/Random/src/Xoshiro.jl:225 getstate" "a module runs no __init__: the task's generator, never seeded, is seeded where its state is first read" Random.getstate @overlay METHOD_TABLE @inline function Random.getstate(x::Random.TaskLocalRNG)::NTuple{5,UInt64}
    local t = current_task()
    t.rngState0 | t.rngState1 | t.rngState2 | t.rngState3 == 0 && Random.seed!(x, nothing)
    return (t.rngState0, t.rngState1, t.rngState2, t.rngState3, t.rngState4)
end
