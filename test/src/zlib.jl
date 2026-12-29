# zlib 1.3.1, linked into a program that calls it (src/julia/runtime/zlib.jl), over a stream of the layout CodecZlib.jl gives it: the
# bytes, each call's answer and what it leaves in every field of the stream, against the zlib Julia ships. And C's own memory functions.
module ZlibTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Streams
const libz = Sys.isapple() ? "@rpath/libz.1.dylib" : Sys.iswindows() ? "libz.dll" : "libz.so.1"
mutable struct ZS
    next_in::Ptr{UInt8}; avail_in::Cuint; total_in::Culong
    next_out::Ptr{UInt8}; avail_out::Cuint; total_out::Culong
    msg::Ptr{UInt8}; state::Ptr{Cvoid}
    zalloc::Ptr{Cvoid}; zfree::Ptr{Cvoid}; opaque::Ptr{Cvoid}
    data_type::Cint; adler::Culong; reserved::Culong
end
ZS() = ZS(C_NULL, 0, 0, C_NULL, 0, 0, C_NULL, C_NULL, C_NULL, C_NULL, C_NULL, 0, 0, 0)
# `step` over `data` with windows of `win` and `wout` bytes; each call's answer and counts are part of the text
function run!(step, z, data, win, wout, flush)
    out, log, buf, at = UInt8[], "", Vector{UInt8}(undef, wout), 0
    GC.@preserve data buf while true
        n = min(win, length(data) - at)
        z.next_in = pointer(data) + at; z.avail_in = n; z.next_out = pointer(buf); z.avail_out = wout
        r = step(z, at + n == length(data) ? flush : Cint(0))
        used, made = n - Int(z.avail_in), wout - Int(z.avail_out)
        z.next_in == pointer(data) + at + used && z.next_out == pointer(buf) + made || (log *= "moved wrong ")
        at += used; append!(out, view(buf, 1:made)); log = string(log, r, ":", used, ":", made, " ")
        r == 0 || break
    end
    return out, string(log, z.total_in, " ", z.total_out, " ", z.adler, " ", z.data_type, " ", z.msg == C_NULL ? "-" : unsafe_string(z.msg))
end
dinit(z, l, w) = ccall((:deflateInit2_, libz), Cint, (Ref{ZS}, Cint, Cint, Cint, Cint, Cint, Cstring, Cint), z, l, 8, w, 8, 0, "1.3.1", sizeof(ZS))
iinit(z, w; v = "1.3.1", s = sizeof(ZS)) = ccall((:inflateInit2_, libz), Cint, (Ref{ZS}, Cint, Cstring, Cint), z, w, v, s)
defl(z, f) = ccall((:deflate, libz), Cint, (Ref{ZS}, Cint), z, f)
infl(z, f) = ccall((:inflate, libz), Cint, (Ref{ZS}, Cint), z, f)
dend(z) = ccall((:deflateEnd, libz), Cint, (Ref{ZS},), z)
iend(z) = ccall((:inflateEnd, libz), Cint, (Ref{ZS},), z)
sample(n) = UInt8[(i * i ÷ 7 + (i % 13) * n) % 251 % (1 + i ÷ 50) for i in 0:2999]
function a1(n::Int64)
    z = ZS(); a = dinit(z, n == 2 ? 0 : 3n, n == 3 ? 31 : 15); c, l = run!(defl, z, sample(n), 700n, 400n, Cint(4)); e = dend(z)
    u = ZS(); b = iinit(u, 47); d, m = run!(infl, u, c, 90n, 512, Cint(0)); f = iend(u)
    # a gzip header's tenth byte names the system that wrote it, Unix here and another on a Mac
    n == 3 && (c[10] = 0x03)
    string(a, e, b, f, " ", d == sample(n), " ", bytes2hex(c), " ", l, " | ", m, " ", z.state == C_NULL, iend(u), infl(u, Cint(0)))
end
function a2(n::Int64)
    u = ZS(); bad = UInt8[0x78, 0x9c, 0x07 * n, 1, 2, 3, 4, 5]; r = iinit(u, 15); d, m = run!(infl, u, bad, 8, 64, Cint(0))
    s = ccall((:inflateReset, libz), Cint, (Ref{ZS},), u)
    string(r, " ", m, " ", s, " ", u.total_in, " ", iinit(ZS(), 15; v = "2.0"), iinit(ZS(), 15; s = 111), iinit(ZS(), 99), " ", iend(u))
end
a3(n::Int64) = (d = sample(n); string(ccall((:crc32, libz), Culong, (Culong, Ptr{UInt8}, Cuint), 0, d, length(d)), " ", ccall((:adler32, libz), Culong, (Culong, Ptr{UInt8}, Cuint), 1, d, length(d)), " ", unsafe_string(ccall((:zlibVersion, libz), Ptr{UInt8}, ())), " ", ccall((:compressBound, libz), Culong, (Culong,), 1000n), " ", unsafe_string(ccall((:zError, libz), Ptr{UInt8}, (Cint,), -n))))
end

module Allocations
function m1(n::Int64)
    p = Ptr{Float64}(Libc.malloc(8 * 4))
    for i in 1:4
        unsafe_store!(p, i / n, i)
    end
    b = Ptr{Float64}(Libc.realloc(p, 8 * 8))
    s = sum(unsafe_load(b, i) for i in 1:4)
    Libc.free(b)
    q = Ptr{UInt8}(Libc.calloc(3, 5))
    t = sum(Int(unsafe_load(q, i)) for i in 1:15)
    Libc.free(q)
    r = ccall(:jl_malloc, Ptr{Cvoid}, (Csize_t,), 16)
    unsafe_store!(Ptr{Int32}(r), Int32(7n), 3)
    v = unsafe_load(Ptr{Int32}(r), 3)
    ccall(:jl_free, Cvoid, (Ptr{Cvoid},), r)
    return string(s, " ", t, " ", v, " ", Libc.calloc(typemax(Int), 5) == C_NULL)
end
# the bytes at a pointer compared, and hashed as Julia's runtime does (DataStrings.jl's own strings)
function m2(n::Int64)
    a, b = Vector{UInt8}("one long enough text, $n"), Vector{UInt8}("one long enough text, 2")
    GC.@preserve a b begin
        c = ccall(:memcmp, Cint, (Ptr{UInt8}, Ptr{UInt8}, Csize_t), pointer(a), pointer(b), length(b))
        h = [ccall(Base.memhash, UInt, (Ptr{UInt8}, Csize_t, UInt32), pointer(a, k), length(a) - k + 1, 7n) for k in 1:length(a)]
    end
    return string(sign(c), " ", h)
end
end

@testset "zlib's streams answer as native" begin
    texts_match(Streams; inputs = 1:3)
end

@testset "memory a program allocates and frees by hand" begin
    texts_match(Allocations; inputs = 1:3)
end

@testset "a program calls its own Julia's zlib, and no other library of a like name" begin
    @test W.linked_function(:crc32, "@rpath/libz.1.dylib") === W.linked_function(:crc32, "libz.so.1") === :crc32
    @test W.linked_function(:crc32, "libzstd.so.1") === nothing
    @test W.linked_function(:gzopen, "libz.so.1") === nothing
end

end # module
