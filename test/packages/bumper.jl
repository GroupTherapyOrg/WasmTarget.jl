# Bumper: scratch arrays that live until the end of a block
module BumperPrograms
using Bumper, UnsafeArrays
using Bumper: alloc!, alloc_ptr!, checkpoint_save, checkpoint_restore!, reset_buffer!
# two scratch arrays in different slabs: an alias check compares them, and one is handed on as an `Array`
b1(n::Int64) = string(@no_escape begin
    x = @alloc(ComplexF64, 50_000, n)
    y = @alloc(ComplexF64, 50_000, n)
    unsafe_wrap(Array, pointer(y), size(y)) .= n
    x .= 2 .* y
    (Base.mightalias(x, y), sum(x))
end)
# raw memory, from the default buffer
b2(n::Int64) = string(@no_escape begin
    p = Ptr{Int64}(@alloc_ptr(8n))
    foreach(i -> unsafe_store!(p, i^2, i), 1:n)
    sum(i -> unsafe_load(p, i), 1:n)
end)

# Bumper's own tests (its test/runtests.jl), as programs
f(x, buf = default_buffer()) = @no_escape buf begin
    y = @alloc(eltype(x), length(x))
    y .= x .+ 1
    sum(y)
end
g(x, buf) = @no_escape buf begin
    y = alloc!(buf, eltype(x), length(x))
    y .= x .+ 1
    sum(y)
end
fails(h) = try h(); "no error" catch e; sprint(showerror, e) end
# each buffer, and that it is given back
function u1(n::Int64)
    v, b, s, r = [1, 2, n], AllocBuffer(100), SlabBuffer(), ResizeBuffer(1000)
    d = default_buffer(); reset_buffer!(d)      # (natively one buffer for all programs here)
    return string(f(v), d.current == d.slabs[1], f(v, b), b.offset, g(v, b), b.offset, f(v, s), g(v, s), s.current == s.slabs[1], f(v, r), g(v, r), r.offset)
end
# a slab that fills up, one of its own for a large array, and a block in a block
function u2(n::Int64)
    sb = SlabBuffer{16_384}()
    out = Any[]
    @no_escape sb begin
        p, e = sb.current, sb.slab_end
        @alloc(Int8, 16_384 ÷ 2 - 1)
        @alloc(Int8, 16_384 ÷ 2 - 1)
        for i in 1:n
            @no_escape sb begin
                push!(out, sb.current == p + 16_382, length(sb.slabs))
                y = @alloc(Int, 10)
                y .= i
                push!(out, sum(y), length(sb.slabs))
            end
        end
        z = @alloc(Int, 100_000)
        z .= n
        push!(out, sb.current == p + 16_382, sb.slab_end == e, pointer(z) == sb.custom_slabs[end], sum(z))
    end
    push!(out, isempty(sb.custom_slabs), sb.current == sb.slabs[1], sb.slab_end == sb.current + 16_384)
    return join(out, " ")
end
# an error leaves the buffer as it is, until it is reset
function u3(n::Int64)
    sb = SlabBuffer{16_384}()
    said = fails() do
        @no_escape sb begin
            @alloc(Int8, 16_383); @alloc(Int8, 100_000); @alloc(Int8, 10n)
            error("Boo!")
        end
    end
    before = (length(sb.custom_slabs), length(sb.slabs), sb.current == sb.slabs[2] + 10n)
    reset_buffer!(sb)
    return string(said, before, isempty(sb.custom_slabs), length(sb.slabs), sb.current == sb.slabs[1])
end
# a buffer over a program's own array, its room, and what it says when there is no more
function u4(n::Int64)
    b, v = AllocBuffer(100), [1, 2, n]
    out = Any[]
    @no_escape b begin
        y = @alloc(Int, length(v))
        off = b.offset
        @no_escape b begin
            z = @alloc(Int, length(v))
            push!(out, pointer(z) != pointer(y), b.offset - off)
        end
        push!(out, b.offset == off, b.offset)
    end
    push!(out, fails(() -> alloc!(b, Int, 100_000)), b.offset)
    reset_buffer!(b)
    own = zeros(Float64, 8)
    w = AllocBuffer(own)
    @no_escape w begin
        y = @alloc(Float64, 4)
        y .= n
        push!(out, pointer(y) == pointer(own))
    end
    return string(join(out, " "), own, b.offset)
end
# the buffer that grows
function u5(n::Int64)
    r = ResizeBuffer(100)
    out = Any[]
    @no_escape r begin
        x = @alloc(Int8, 50); y = @alloc(Int8, 60n)
        x .= 1; y .= 2
        push!(out, Int(r.offset), length(r.overflow), sum(x) + sum(y))
    end
    push!(out, Int(r.offset), length(r.overflow), Int(r.max_offset), Int(r.buf_len))
    @no_escape r begin
        x = @alloc(Int8, 150)
        push!(out, Int(r.max_offset), Int(r.buf_len), length(r.overflow))
        p, q = @alloc_ptr(10), @alloc_ptr(20)
        push!(out, q == p + 10, length(r.overflow))
    end
    reset_buffer!(r)
    return string(join(out, " "), " ", Int(r.offset), " ", Int(r.max_offset))
end
# which buffer is a task's own, and another for a while
function u6(n::Int64)
    s, a, r = default_buffer(), default_buffer(AllocBuffer), default_buffer(ResizeBuffer)
    s2, a2, r2 = SlabBuffer(), AllocBuffer(100n), ResizeBuffer(200)
    out = Any[default_buffer() === s, default_buffer() !== fetch(@async default_buffer()), default_buffer(ResizeBuffer) !== fetch(@async default_buffer(ResizeBuffer))]
    push!(out, with_buffer(() -> default_buffer() === s2, s2), with_buffer(() -> default_buffer(AllocBuffer) === a2, a2))
    with_buffer(r2) do
        push!(out, default_buffer(ResizeBuffer) === r2, with_buffer(() -> default_buffer(ResizeBuffer) !== r2, ResizeBuffer(300)), default_buffer(ResizeBuffer) === r2)
    end
    return join(push!(out, default_buffer() === s, default_buffer(AllocBuffer) === a, default_buffer(ResizeBuffer) === r), " ")
end
# what Bumper refuses: an array that leaves its block, an array made by another task
u7(n::Int64) = string(fails(() -> @no_escape(@alloc(Int, n))), "; ", fails(() -> @no_escape begin
    t = @async @alloc(Int, n)
    fetch(t)
end)[1:20])
# checkpoints by hand
function u8(n::Int64)
    b = SlabBuffer{1024}()
    cp = checkpoint_save(b)
    a = alloc!(b, Float32, 4, n); a .= 0.5f0
    c = alloc!(b, Float64, 200); c .= n
    s = sum(a) + sum(c)
    checkpoint_restore!(cp)
    return string(s, " ", b.current == b.slabs[1], length(b.slabs), length(b.custom_slabs), " ", checkpoint_save() isa Bumper.SlabBufferImpl.SlabCheckpoint)
end
struct P3; x::Float64; y::Float32; k::Int32; end
# arrays of other elements, shapes, views, and what else programs do with them
function v1(n::Int64)
    @no_escape begin
        A = @alloc(Float64, 3, n); B = @alloc(ComplexF64, 2, 2); C = @alloc(P3, n); D = @alloc(Bool, 5)
        for j in axes(A, 2), i in axes(A, 1); A[i, j] = i + 10j; end
        B .= [1 2im; 3 n]; D .= (1:5) .> 2
        for i in 1:n; C[i] = P3(i, 2i, 3i); end
        string(sum(A; dims = 1), A[2, :], view(A, :, n), maximum(A), " ", B * B, B', C[n], sum(c -> c.y, C), " ", count(D), size(A), typeof(A).name.name, " ", copy(A) isa Matrix{Float64}, reshape(A, n, 3)[1, :])
    end
end
function v2(n::Int64)
    @no_escape begin
        x = @alloc(Float64, 1000n); y = @alloc(Float64, 1000n)
        for i in eachindex(x); x[i] = 7919i % 1009 - 500; end
        copyto!(y, x); sort!(y); reverse!(x); fill!(view(x, 1:10), 0.0)
        string(y[1], " ", y[end], " ", sum(x), " ", x == y, issorted(y), " ", sum(abs2, x), " ", collect(view(y, 1:3)))
    end
end
# an array at an address no element of its size starts at
v4(n::Int64) = string(@no_escape begin
    a = @alloc(Int8, 3); a .= 1
    b = @alloc(Float64, n); b .= 1.5
    c = @alloc(Int32, n); c .= 7
    (sum(a), sum(b), sum(c), b[n], c[n])
end)

# What else an array over memory of its own must do as Julia's
struct P3; a::UInt8; b::UInt8; c::UInt8; end
struct PF; x::Float64; y::Int32; end
says(h) = try string(h()) catch e; first(sprint(showerror, e), 160) end
# element types: a struct of three bytes, a mixed one, Bool, Char, nothing, Int128, a tuple
function e1(n::Int64)
    @no_escape begin
        a = @alloc(P3, 5); b = @alloc(PF, 4); c = @alloc(Bool, 6); d = @alloc(Char, 4); q = @alloc(Nothing, 3); w = @alloc(Int128, 3); t = @alloc(Tuple{Int32,Float32}, 3)
        for i in 1:5; a[i] = P3(i, n, 2i); end
        for i in 1:4; b[i] = PF(i / 2, n); end
        c .= isodd.(1:6); d .= 'a' .+ (0:3); fill!(q, nothing); w .= Int128(2)^70 .+ n; for i in 1:3; t[i] = (Int32(i), Float32(n)); end
        back = PF[PF(9.5, i) for i in 1:4]; copyto!(b, 2, back, 1, 2)
        string(collect(b), a[4], collect(a), b[3], sum(x -> x.x, b), collect(c), count(c), String(collect(d)), length(q), q[2] === nothing, sum(w), t[2], collect(t))
    end
end
# read as another type, in another shape, and through views
function e2(n::Int64)
    @no_escape begin
        x = @alloc(Float64, 4, 3); x .= reshape(1:12, 4, 3) .+ n
        u = reinterpret(UInt64, x); y = reshape(x, 6, 2); v = view(x, 2:3, :); r = reinterpret(UInt8, view(x, :, 1))
        y[1, 2] = -1.5; v .+= 10
        string(u[1], " ", sum(u), " ", collect(y), collect(v), sum(x; dims = 1), Int(r[8]), " ", length(r), maximum(x), extrema(y), " ", sum(abs2, y))
    end
end
# overlapping views of one array, and broadcasts that grow a dimension
function e3(n::Int64)
    @no_escape begin
        x = @alloc(Int, 6); x .= 1:6
        z = @alloc(Int, 3, 4); row = @alloc(Int, 1, 4); col = @alloc(Int, 3)
        row .= reshape(1:4, 1, 4); col .= n .* (1:3); z .= col .* row .+ 1
        o = says(() -> (view(x, 2:6) .= view(x, 1:5) .* 2; sum(x)))
        copyto!(view(x, 1:3), view(x, 2:4))
        string(o, collect(x), collect(z), sum(z), mapreduce(abs, max, z), any(>(5), z), says(() -> (col .= row; 1)))
    end
end
# a user's own vectors as the memory
function e4(n::Int64)
    v = zeros(Float64, 8); w = zeros(UInt8, 64); b = AllocBuffer(v); c = AllocBuffer(w); m = AllocBuffer(Vector{Int32}(undef, 8))
    s = @no_escape b begin
        x = @alloc(Float64, 3); y = @alloc(Float64, 3); x .= n; y .= x .+ 1; i = @alloc(Int64, 2); i .= 7; sum(x) + sum(y) + sum(i)
    end
    t = @no_escape c begin
        x = @alloc(UInt8, 5); x .= 1:5; z = @alloc(Int32, 3); z .= n; sum(x) + sum(z)
    end
    k = @no_escape m begin; x = @alloc(Int32, 8); x .= 1:8; sum(x); end
    string(s, v[1:6], t, w[1:5], k, m.buf, says(() -> @no_escape(m, begin; x = @alloc(Int64, 5); x .= 1; sum(x); end)))
end
# nothing in them, a wrong index, an exception on the way out, and the buffer after it
function e5(n::Int64)
    d = default_buffer(); at = d.current
    a = @no_escape begin; x = @alloc(Float64, 0); y = @alloc(Int, 0, 3); x .= 1; string(sum(x), size(y), isempty(y), collect(x), sum(y)); end
    e = says(() -> @no_escape begin; x = @alloc(Int, 3); x .= 1; x[n + 3]; end)
    f = says(() -> @no_escape begin; x = @alloc(Int, 3); x[0] = 1; end)
    g = says(() -> @no_escape begin; x = @alloc(Int, 3); x[1] = 1.5; end)
    string(a, e, f, g, d.current == at)
end
# a buffer over a vector of another type, or of structs of three numbers; and what is copied out
struct Vec3; x::Float64; y::Float64; z::Float64; end
function e7(n::Int64)
    small = AllocBuffer(Int8[2, 3, -1, 0]); own = fill(Vec3(0, 0, 0), 8); w = AllocBuffer(own)
    a = @no_escape small begin b = @alloc(Bool, 4); b .= (true, false, true, n > 1); string(b[1], b[2] == false, sum(b), collect(b)) end
    c = @no_escape w begin y = @alloc(Vec3, 4); y .= Ref(Vec3(1, 2, n)); string(pointer(y) == pointer(own), copy(y)[2], sum(v -> v.z, y)) end
    d = @no_escape begin x = @alloc(ComplexF64, n + 2); x .= 1.0 + 2.0im; x[2] = n; y = copy(x); copyto!(x, reverse(y)); string(collect(x), deepcopy(x) == x) end
    return string(a, c, own[1], d)
end
# UnsafeArrays by itself: arrays of nothing, at no address, and which of two share memory
function e8(n::Int64)
    v = [1.0, 2.0, 3.0, 4.0 + n]; i = Int8[2, 3, -1, 0]
    none = UnsafeArray(Ptr{Float64}(0), (0,))
    GC.@preserve v i begin
        u = uview(v, 2:4); b = reinterpret(Bool, uview(i)); u .*= 2
        alias = (Base.mightalias(uview(v, 1:0), uview(v, 2:4)), Base.mightalias(uview(v, 3:2), uview(v)), Base.mightalias(u, uview(v, 1:2)), Base.mightalias(uview(v, 1:1), u), Base.mightalias(none, none), Base.mightalias(u, none))
        empty = uview(v, 1:0); empty .= none
        past = UnsafeArray(pointer(v) - 8, (4,))
        return string(v, sum(u), alias, length(empty), past[2:4], b[1] == true, b[2], Int(b[3]), uview(reinterpret(Int64, v), 1:2), u == v[2:4])
    end
end
end
