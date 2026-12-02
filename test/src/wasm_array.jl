# The String data operations (src/julia/wasm_array.jl), dart:_wasm's WasmArray operations on a String's
# code units: natively each answers as Julia does, which an overlay written with them relies on.
module WasmArrayStringTest

using Test
using WasmTarget

const W = WasmTarget

@testset "wasm_array.jl: a String's data, natively" begin
    for s in ("", "ab", "héllo", "日本語", repeat("é", 300))
        @test W.wasm_string_length(s) == ncodeunits(s) == sizeof(s)
        @test [W.wasm_string_codeunit(s, i) for i in 0:ncodeunits(s) - 1] == collect(codeunits(s))
    end
    # concatenation as Base's _string makes it: a fresh String, the bytes copied in
    local a, b = "héllo", " 世界"
    local t = W.wasm_string_alloc(ncodeunits(a) + ncodeunits(b))
    W.wasm_string_copy!(t, 0, a, 0, ncodeunits(a))
    W.wasm_string_copy!(t, ncodeunits(a), b, 0, ncodeunits(b))
    @test t == a * b && ncodeunits(t) == ncodeunits(a) + ncodeunits(b)
    # a Char's bytes as Base's __unsafe_string! stores them: each written at its offset
    local u = W.wasm_string_alloc(3)
    for (i, v) in enumerate(codeunits("日"))
        W.wasm_string_write!(u, i - 1, v)
    end
    @test u == "日"
end

end

# a memory's element copy (wasm_memory_copy!) and an element left #undef (wasm_memory_unset!), which
# Base's unsafe_copyto! of two MemoryRefs and _unsetindex! are by overlay (src/patch/genericmemory.jl):
# natively Base's, overlapping ranges included; compiled, push! growing a Vector of each kind of element
# (bits, a reference, one admitting nothing with its set flags) past its memory several times, resize!
# shrinking and growing, pop! and popfirst!, deleteat!, append! and insert! (in range and past it), a byte
# memory's fill! and a byte Vector's from its reference's offset (wasm_memory_fill!), a Dict{Int64,Int64} built on them, a Dict{String,Int64} and a
# String's hash (src/patch/hashing.jl), Julia's egal of two MemoryRefs (an offset and a memory), and a copy
# between memories of different element types (wasm_memory_overlaps, the alias test of Base's fallback),
# boxed into unboxed and throwing where an element does not convert, and one of one element type out of range
module WasmArrayMemoryTest
using Test, WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WTChild = Main.WTChild
const W = WasmTarget
const KEYS = ["k$i" for i in 1:40]
function memory(k::Int64, n::Int64)
    if k == 1
        local v = Int64[]
        for i in 1:n; push!(v, i); end
        return v[end] + 100 * length(v)
    elseif k == 2
        local s = String[]
        for i in 1:n; push!(s, isodd(i) ? "a" : "bcd"); end
        return Int64(ncodeunits(s[end])) + 100 * length(s)
    elseif k == 3
        local u = Union{Nothing,String}[]
        for i in 1:n; push!(u, isodd(i) ? nothing : "x"); end
        return Int64(u[end] === nothing) + 10 * Int64(u[1] === nothing) + 100 * length(u)
    end
    if k == 5
        # shrink then grow within the memory: the dropped elements are #undef again (_deleteend!'s
        # _unsetindex!), a reference's null, a nothing-admitting element's set flag 0
        local s = Vector{String}(undef, 3)
        s[1] = "a"; s[2] = "bb"; s[3] = "ccc"
        resize!(s, 1); resize!(s, n)
        local u = Vector{Union{Nothing,String}}(undef, 3)
        u[1] = nothing; u[2] = nothing; u[3] = "x"
        resize!(u, 1); resize!(u, n)
        return Int64(isassigned(s, n)) + 10 * Int64(isassigned(u, n)) + 100 * length(s) + 1000 * Int64(u[1] === nothing)
    elseif k == 6
        local v = Vector{Int64}(undef, 4)
        v[1] = 1; v[2] = 2; v[3] = 3; v[4] = 4
        resize!(v, n)
        return length(v) + 10 * v[1]
    elseif k == 8
        # deleteat! (_deleteat!'s copy over the gap, then _deleteend!/_deletebeg!), past the end BoundsError
        local d = Vector{Int64}(undef, 6)
        for i in 1:6; d[i] = i; end
        deleteat!(d, n)
        return length(d) + 10 * d[1] + 100 * d[end]
    elseif k == 9
        # append! of a String vector (_growend!'s copy, then the elements copied in) and insert! (_growat!)
        local p = Vector{String}(undef, 2)
        p[1] = "a"; p[2] = "bb"
        local q = Vector{String}(undef, 1)
        q[1] = "ccc"
        append!(p, q)
        insert!(p, n, "dddd")
        return length(p) + 10 * Int64(ncodeunits(p[n])) + 100 * Int64(ncodeunits(p[end]))
    elseif k == 10
        # fill! of a byte memory (Base's memset, array.fill here), read in range and past it
        local f = Memory{UInt8}(undef, 4)
        fill!(f, 0x07)
        return Int64(f[n])
    elseif k == 20
        # fill! of a byte Vector (Base's memset from its reference's address, array.fill from its offset
        # here): zeros, then two popfirst! moving the reference past its memory's first two bytes and a
        # pop! leaving its last, filled for its length only, the bytes around it kept
        local z = zeros(UInt8, 6)
        z[1] = 0x01; z[2] = 0x02; z[6] = 0x06
        popfirst!(z); popfirst!(z); pop!(z)
        fill!(z, n)
        local m = z.ref.mem
        return Int64(length(z)) + 10 * Int64(z[1]) + 100 * Int64(z[end]) + 1000 * Int64(m[2]) + 10000 * Int64(m[6])
    elseif k == 11
        # a Dict{Int64,Int64}: inserted, grown past its first slots (rehash!'s fill! and copies),
        # deleted from (_unsetindex!), looked up present and absent
        local d = Dict{Int64,Int64}()
        for i in 1:n; d[i] = i * i; end
        delete!(d, 1)
        return length(d) + 10 * get(d, n, Int64(-1)) + 1000 * Int64(haskey(d, 1))
    elseif k == 12
        # a Dict{String,Int64}: each key hashed by Julia's runtime hash ported (memhash_seed), grown,
        # deleted from, looked up present and absent
        local sd = Dict{String,Int64}()
        for i in 1:n; sd[KEYS[i]] = i; end
        sd["bb"] = 2
        delete!(sd, "k1")
        return length(sd) + 10 * sd["bb"] + 100 * Int64(haskey(sd, "k1")) + 1000 * get(sd, KEYS[n], Int64(0))
    elseif k == 13
        # a String's hash, bit for bit native's: empty, 1, 7 and exactly 8 bytes, non-ASCII short (6 bytes)
        # and long (one 16-byte block and a tail), several blocks
        local hs = n == 0 ? "" : n == 1 ? "a" : n == 2 ? "héllo wörld, a longer one" : n == 4 ? "abcdefg" : n == 5 ? "abcdefgh" :
            n == 6 ? "日本" : "k1k1k1k1k1k1k1k1k1k1k1k1k1k1k1k1k1k1k1k1k1"
        return (hash(hs, n % UInt) % UInt(1000003)) % Int64
    elseif k == 14
        # 16-bit elements, each a packed i16 (WasmI16), a signed one read sign-extended, an unsigned not
        local a16 = Vector{Int16}(undef, 2)
        a16[1] = Int16(-2)
        local u16 = Vector{UInt16}(undef, 2)
        u16[1] = 0xfffe
        return Int64(a16[n]) + 100000 * Int64(u16[n])
    elseif k == 15
        # == of two bit-integer Vectors (Base's memcmp through their addresses, Base's generic == by
        # overlay, src/patch/genericmemory.jl): equal, an element apart, of other lengths, empty, bytes
        local x = Int64[1, 2, n]
        local by = UInt8[0x61, UInt8(n % 256)]
        return Int64(x == Int64[1, 2, 3]) + 10 * Int64(by == UInt8[0x61, 0x62]) + 100 * Int64(x == Int64[1, 2]) +
            1000 * Int64(Int64[] == Int64[]) + 10000 * Int64(Int8[-1, Int8(n % 128)] == Int8[-1, 3])
    elseif k == 16
        # bytes Base writes through a byte Vector's pointer, each by overlay: a Char's UTF-8 into map's
        # StringVector (src/patch/substring.jl __unsafe_string!), which grows and shrinks past its memory
        # (src/patch/genericmemory.jl array_new_memory); Ryu's digits shifted for the decimal point
        # (src/patch/ryu.jl writeshortest: 3.5, 0.75, -0.0045, 3.0e20) and the digits written into an
        # IOBuffer (src/patch/io.jl write); a byte Vector pushed past its memory
        local m = map(c -> c == 'b' ? 'ß' : c, n > 0 ? "abcabcabcabc" : "a")
        local io = IOBuffer()
        show(io, n + 0.5); print(io, ' '); show(io, n * 0.25); print(io, ' ')
        show(io, -n * 1.5e-3); print(io, ' '); show(io, n * 1.0e20)
        local s = String(take!(io))
        local g = UInt8[]
        for i in 1:n
            push!(g, UInt8(i % 256))
        end
        return Int64(ncodeunits(m)) + 100 * Int64(ncodeunits(s)) +
            10000 * (Int64(sum(codeunits(s))) + Int64(sum(codeunits(m)))) + 1000000000 * (Int64(sum(g)) % 1000)
    elseif k == 17
        # a copy between memories of different element types (Base's fallback unsafe_copyto! by overlay,
        # src/patch/genericmemory.jl, its alias test wasm_memory_overlaps): Int64s boxed into a
        # Memory{Real}, and Strings into a Memory{Union{Nothing,String}}, an unset one left unset
        local r = Memory{Real}(undef, 4)
        local i = Memory{Int64}(undef, 3)
        i[1] = n; i[2] = 2; i[3] = 3
        copyto!(r, 2, i, 1, 3)
        local a = Memory{String}(undef, 3)
        a[1] = "ab"; a[3] = "cde"
        local u = Memory{Union{Nothing,String}}(undef, 3)
        u[2] = "x"
        copyto!(u, 1, a, 1, 3)
        return (r[2]::Int64) + 10 * (r[4]::Int64) + 100 * Int64(ncodeunits(u[1]::String)) +
            1000 * Int64(isassigned(u, 2)) + 10000 * Int64(ncodeunits(u[3]::String))
    elseif k == 18
        # a copy between memories of one element type out of range: Base's own method (genericmemory.jl:141,
        # held in the overlay table beside the fallback) checks both ranges before anything is written
        local a = Memory{Int64}(undef, 4)
        for j in 1:4; a[j] = j; end
        local b = Memory{Int64}(undef, 3)
        b[1] = 10; b[2] = 20; b[3] = n
        local caught = try
            unsafe_copyto!(a, 4, b, 1, 3); Int64(0)
        catch e
            e isa BoundsError ? Int64(1) : Int64(2)
        end
        unsafe_copyto!(a, 1, b, 2, 2)
        return caught + 10 * a[4] + 100 * a[3] + 1000 * a[1] + 100000 * a[2]
    elseif k == 19
        # elements of a union into Int64s: each converted, a non-integral one throwing InexactError where it
        # stands, the elements before it written (a Memory{Real} source is outside the strict subset, its
        # convert(Int64, ::Real) a call Julia's trim verifier leaves unresolved)
        local r = Memory{Union{Int64,Float64}}(undef, 3)
        r[1] = n; r[2] = 2.0; r[3] = n == 1 ? 2.5 : 3.0
        local d = Memory{Int64}(undef, 3)
        d[1] = 0; d[2] = 0; d[3] = 0
        local caught = try
            copyto!(d, 1, r, 1, 3); Int64(0)
        catch e
            e isa InexactError ? Int64(1) : Int64(2)
        end
        return caught + 10 * d[1] + 100 * d[2] + 1000 * d[3]
    elseif k == 7
        local w = Vector{Int64}(undef, 4)
        w[1] = 1; w[2] = 2; w[3] = 3; w[4] = 4
        pop!(w); popfirst!(w)
        return length(w) + 10 * w[1] + 100 * w[n]
    end
    local m = Memory{Int64}(undef, 4)
    local r = Core.memoryrefnew(Core.memoryrefnew(m), n)
    return Int64(r === Core.memoryrefnew(Core.memoryrefnew(m), 2)) + 2 * Int64(r === Core.memoryrefnew(Core.memoryrefnew(Memory{Int64}(undef, 4)), n))
end
same_type_copy(n::Int64) = (a = Memory{Int64}(undef, 4); b = fill!(Memory{UInt8}(undef, 4), 0x01); c = Memory{UInt8}(undef, 4);
    unsafe_copyto!(c, 1, b, 1, n); copyto!(a, 1, Memory{Int64}(undef, 4), 1, n); Int64(c[1]) + length(copy(a)))
mixed_type_copy(n::Int64) = (r = Memory{Real}(undef, 4); i = Memory{Int64}(undef, 4); fill!(i, 0); copyto!(r, 1, i, 1, n); length(r))
@testset "runtime/hashing.jl: Julia's runtime hash of a String's bytes, ported, natively equal to the runtime's" begin
    # memhash_seed (hashing.c over MurmurHash3_x64_128) against the runtime's own, every tail length and
    # several blocks, under three seeds
    local agree = all(n -> all(seed -> (local s = String(UInt8[(37 * j + n) % 256 for j in 1:n]);
        W.memhash_seed(s, seed) == ccall(:memhash_seed, UInt, (Ptr{UInt8}, Csize_t, UInt32), s, sizeof(s), seed)),
        (UInt32(0), UInt32(7), 0xdeadbeef)), 0:70)
    @test agree
end
@testset "wasm_array.jl: a memory's elements copied, natively and as push! grows a Vector" begin
    local a = Memory{Union{Nothing,String}}(undef, 6)
    a[1] = "p"; a[2] = nothing; a[3] = "q"
    # overlapping, forwards: Base's copy keeps an unset element unset
    W.wasm_memory_copy!(Core.memoryrefnew(Core.memoryrefnew(a), 2), Core.memoryrefnew(a), 4)
    @test a[2] == "p" && a[3] === nothing && a[4] == "q" && !isassigned(a, 5)
    # an element left #undef, Base's _unsetindex! natively: a reference's, and an inline bits element kept
    W.wasm_memory_unset!(Core.memoryrefnew(Core.memoryrefnew(a), 2))
    local bits = Memory{Int64}(undef, 2); bits[1] = 7
    W.wasm_memory_unset!(Core.memoryrefnew(bits))
    @test !isassigned(a, 2) && a[4] == "q" && bits[1] == 7
    # Base's alias test of two memories of different element types, natively: the same storage read as
    # another type (unsafe_wrap over its address), its first element among the other's, and distinct memories
    local m8 = Memory{UInt8}(undef, 8)
    GC.@preserve m8 begin
        local m1 = unsafe_wrap(Memory{Int8}, Ptr{Int8}(pointer(m8)), 8)
        @test W.wasm_memory_overlaps(m1, 3, m8, 2, 4) && W.wasm_memory_overlaps(m1, 2, m8, 2, 1)
        @test !W.wasm_memory_overlaps(m1, 1, m8, 2, 4) && !W.wasm_memory_overlaps(m1, 6, m8, 2, 4)
    end
    @test !W.wasm_memory_overlaps(Memory{Real}(undef, 4), 1, Memory{Int64}(undef, 4), 1, 4)
    # elements of different sizes over one storage: Base's test compares addresses, where an element index
    # test would answer otherwise (the lowering's index test holds only for one data array, one storage)
    local b32 = Memory{Int8}(undef, 32)
    GC.@preserve b32 begin
        local w64 = unsafe_wrap(Memory{Int64}, Ptr{Int64}(pointer(b32)), 4)
        # byte 5 lies in the two Int64s from the first, index 5 past 1:2
        @test W.wasm_memory_overlaps(b32, 5, w64, 1, 2)
        # the third Int64 (bytes 17-24) past bytes 1-10, index 3 within 1:10
        @test !W.wasm_memory_overlaps(w64, 3, b32, 1, 10)
    end
    @test !W.wasm_memory_overlaps(b32, 1, Memory{Int64}(undef, 4), 1, 4)
    # a copy between memories of one element type takes Base's own method, its memoryrefs and the
    # MemoryRef copy (wasm_memory_copy!, array.copy); one between different element types the fallback's walk.
    # Each operation is lowered at its call (src/julia/lowered.jl), so the closed world holds a body's invoke of it
    local reached(f, T) = (local w = W.check_subset(f, T, "wasm_array", Base.get_world_counter());
        Set{Symbol}(Iterators.flatten(((Core.Compiler.get_ci_mi(x).def.name for x in w.codeinfos if x isa Core.CodeInstance),
            (Core.Compiler.get_ci_mi(e.args[1]).def.name for x in w.codeinfos if x isa Core.CodeInfo
             for e in (Meta.isexpr(st, :(=)) ? st.args[2] : st for st in x.code) if Meta.isexpr(e, :invoke) && e.args[1] isa Core.CodeInstance)))))
    local same = reached(same_type_copy, (Int64,))
    @test :wasm_memory_copy! in same && !(:wasm_memory_overlaps in same)
    local mixed = reached(mixed_type_copy, (Int64,))
    @test :wasm_memory_overlaps in mixed && !(:wasm_memory_copy! in mixed)
    local plain = W.compile(memory, (Int64, Int64); optimize = false)
    local argsets = [(1, 1), (1, 40), (2, 1), (2, 40), (3, 1), (3, 40), (5, 2), (5, 3), (6, 1), (6, 9),
                     (7, 1), (7, 3), (8, 1), (8, 3), (8, 6), (8, 9), (9, 1), (9, 4), (9, 9), (10, 1), (10, 4), (10, 5), (11, 1), (11, 2), (11, 40), (12, 1), (12, 30),
                     (13, 0), (13, 1), (13, 2), (13, 3), (13, 4), (13, 5), (13, 6), (14, 1), (14, 3), (15, 3), (15, 98), (15, 1), (16, 0), (16, 3), (16, 40), (17, 1), (17, 5), (18, 1), (18, 7), (19, 1), (19, 3), (20, 0), (20, 7), (4, 2), (4, 3)]
    local cases = [WTChild.RunCase("memory$a", plain, Int64.(a), WTChild.native_answer(memory, Int64.(a))) for a in argsets]
    for r in WTChild.run_cases(cases)
        @test r.ok || (@info r.label r.why; false)
    end
end
end
