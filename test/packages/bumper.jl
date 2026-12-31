# Bumper: scratch arrays that live until the end of a block
module BumperPrograms
using Bumper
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
    d = default_buffer()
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
end
