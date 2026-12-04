module StructReinterpretThreadsTest

using Test, LinearAlgebra
using WasmTarget
const W = WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WTChild = Main.WTChild

struct MockN0f8
    i::UInt8
end

struct MockRGB
    r::MockN0f8
    g::MockN0f8
    b::MockN0f8
end

function test_in_4tuple(k::Int)::Int64
    local s = k == 1 ? "symmetric" : (k == 2 ? "reflect" : "other")
    local hit = s in ("replicate", "circular", "symmetric", "reflect")
    return hit ? Int64(1) : Int64(0)
end

function test_threads_dce(x::Int)::Int64
    if Threads.nthreads() > 1
        local ch = Channel{Any}(1)
        wait(ch)
        return Int64(-1)
    end
    return Int64(x + Threads.threadid() + Threads.nthreads() + Threads.threadpoolsize() +
                 Threads.threadpoolsize(:default) + Threads.ngcthreads())
end

function test_reinterpret_nested_struct()::Int64
    local img = [MockRGB(MockN0f8(0x10), MockN0f8(0x20), MockN0f8(0x30)),
                 MockRGB(MockN0f8(0x40), MockN0f8(0x50), MockN0f8(0x60))]
    # Read MockN0f8 through Memory{MockRGB} (exact channelview(Matrix{RGB{N0f8}}) path)
    local ch = reinterpret(MockN0f8, img)
    local s1 = Int64(0)
    for x in ch
        s1 += Int64(x.i)
    end
    # Write MockN0f8 back into Memory{MockRGB}
    ch[2] = MockN0f8(0x77)
    ch[5] = MockN0f8(0x88)
    # Read UInt8 bytes directly through Memory{MockRGB}
    local raw = reinterpret(UInt8, img)
    local s2 = Int64(0)
    for b in raw
        s2 += Int64(b)
    end
    # Read and write Float64 through Memory{ComplexF64}
    local z = ComplexF64[1.5 + 2.5im, 3.5 - 0.5im]
    local rf = reinterpret(Float64, z)
    rf[2] = 10.0
    rf[3] = -2.25
    local s3 = round(Int64, (real(z[1]) + imag(z[1]) + real(z[2]) + imag(z[2])) * 100)
    return s1 * 1000000 + s2 * 1000 + s3
end

function test_reinterpret_reshape_nested_refvalue()::Int64
    local a = [MockRGB(MockN0f8(UInt8(i)), MockN0f8(UInt8(j)), MockN0f8(0x05)) for i in 1:4, j in 1:4]
    local rv = reinterpret(reshape, MockN0f8, a)
    local s1 = Int64(0)
    for v in rv
        s1 += Int64(v.i)
    end
    rv[2, 1, 2] = MockN0f8(0x2a)
    return s1 * 10000 + Int64(a[1, 2].g.i) * 100 + Int64(a[1, 2].r.i) + Int64(a[1, 2].b.i)
end

function test_unsafe_wrap_nd_and_offset()::Int64
    local buf = Float64[1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0]
    return GC.@preserve buf begin
        local m = unsafe_wrap(Array, pointer(buf), (2, 3))
        m[2, 2] = 40.0
        local sub = unsafe_wrap(Array, pointer(buf, 3), (2, 2))
        sub[1, 2] = 50.0
        local s0 = round(Int64, m[1, 1] + m[2, 2] + m[2, 3] + sub[1, 1] + sub[2, 1] + sub[1, 2] + sub[2, 2] + buf[4] + buf[5])
        s0 * 10 + Int64(Base.mightalias(m, buf)) + 2 * Int64(m[1, 3] == 50.0)
    end
end

function test_checked_uadd_usub_narrow(a8i::Int64, b8i::Int64, a16i::Int64, b16i::Int64)::Int64
    local a8 = Int8(a8i); local b8 = Int8(b8i)
    local a16 = Int16(a16i); local b16 = Int16(b16i)
    local (r1, o1) = Core.Intrinsics.checked_uadd_int(a8, b8)
    local (r2, o2) = Core.Intrinsics.checked_usub_int(a8, b8)
    local (r3, o3) = Core.Intrinsics.checked_uadd_int(a16, b16)
    local (r4, o4) = Core.Intrinsics.checked_usub_int(a16, b16)
    return Int64(r1) + Int64(r2) * Int64(1000) + Int64(r3) + Int64(r4) +
           (o1 ? Int64(1) : Int64(0)) * Int64(1000000) +
           (o2 ? Int64(2) : Int64(0)) * Int64(1000000) +
           (o3 ? Int64(4) : Int64(0)) * Int64(1000000) +
           (o4 ? Int64(8) : Int64(0)) * Int64(1000000)
end

mutable struct UndefTupleBox
    data::NTuple{2,Float64}
    UndefTupleBox() = new()
end

function test_pointerset_undef_isbits_field()::Int64
    local b = UndefTupleBox()
    GC.@preserve b begin
        local p = Ptr{Float64}(pointer_from_objref(b))
        unsafe_store!(p, 12.5, 1)
        unsafe_store!(p, 30.25, 2)
    end
    return round(Int64, (b.data[1] + b.data[2]) * 100.0)
end

function test_bytes_load_int8_signext()::Int64
    local v = Float64[-1.0] # IEEE-754 -1.0 has top byte 0xbf = -65 as signed Int8
    local p = Ptr{Int8}(pointer(v))
    local b7 = unsafe_load(p, 8)
    return Int64(b7)
end


struct MockGray
    val::Float64
end

struct MockPct{T} <: Real
    p::T
end

struct MockCB{T1,T2}
    a::T1
    b::T2
end

function test_reinterpret_isbits_wrapper_refvalue()::Int64
    local g = MockGray[MockGray(1.25), MockGray(-2.5), MockGray(3.75)]
    local rf = reinterpret(Float64, g)
    local s1 = rf[1] + rf[2] + rf[3]
    rf[2] = 4.5
    local f = Float64[10.0, -0.5]
    local rg = reinterpret(MockGray, f)
    local s2 = rg[1].val + rg[2].val
    local ru = reinterpret(UInt64, f)
    local u1 = ru[1]
    return round(Int64, (s1 + g[2].val + s2) * 100) + Int64(u1 == reinterpret(UInt64, 10.0))
end

function test_dead_typevar_and_custom_real_const()::Int64
    local cb = MockCB((), ())
    local hit = cb isa MockCB{<:AbstractVector, <:AbstractVector}
    local pct = MockPct(80)
    local t2 = Tuple(Iterators.take(Iterators.repeated(pct.p, 5), 2))
    local ls = String(Base.LazyString("v=", t2[1] + t2[2]))
    return Int64(hit ? 1000 : 0) + Int64(length(ls)) * 100 + Int64(t2[1] + t2[2])
end


struct _WrapF16
    x::Float16
end

function test_audit_v3_soundness()::Int64
    # C2: Float16 (:any) <-> UInt16 (:zext) via pointer_bitcast_prim must zero-extend upper 16 bits
    local wf = _WrapF16[_WrapF16(Float16(-1.5)), _WrapF16(Float16(2.25))]
    local ru = reinterpret(UInt16, wf)
    local u1 = UInt32(ru[1])
    local u2 = UInt32(ru[2])
    local c2_ok = (u1 == UInt32(reinterpret(UInt16, Float16(-1.5)))) && (u2 == UInt32(reinterpret(UInt16, Float16(2.25))))
    # H1: BLAS.asum on strided SubArray matches native C-pointer semantics
    local A = Float64[1.0 2.0 3.0; 4.0 5.0 6.0; 7.0 8.0 9.0]
    local V = view(A, 1:2, 1:2)
    local h1_val = round(Int64, LinearAlgebra.BLAS.asum(3, V, 1))
    # H2: _splitdir_nodrive on multi-byte UTF-8 paths
    local d1, t1 = Base.Filesystem._splitdir_nodrive("", "café/foo.jl")
    local d2, t2 = Base.Filesystem._splitdir_nodrive("", "foo/café")
    local h2_ok = (d1 == "café") && (t1 == "foo.jl") && (d2 == "foo") && (t2 == "café")
    # H3: String(::LazyString) formats Bool, Int32, Float32, Char without "<val>"
    local ls = String(Base.LazyString("b=", true, ",i=", Int32(7), ",c=", 'Z'))
    local h3_ok = (ls == "b=true,i=7,c=Z")
    # H4: Core._typevar rejects invalid lb with catchable TypeError
    local h4_ok = try
        local bad::Any = (Int64(123) == 123) ? 123 : Int64
        Core._typevar(:T, bad, Any)
        false
    catch e
        e isa TypeError
    end
    return (c2_ok ? 10000 : 0) + h1_val * 100 + (h2_ok ? 10 : 0) + (h3_ok ? 2 : 0) + (h4_ok ? 1 : 0)
end

function test_unsafe_wrap_neg_dim_throws(n::Int64)::Int64
    local buf = Float64[1.0, 2.0, 3.0, 4.0]
    local w = unsafe_wrap(Array, pointer(buf), (n,))
    return Int64(length(w))
end

@testset "Base.tail, Threads DCE, and isbits struct ReinterpretArray" begin
    cases = WTChild.RunCase[]
    for (lbl, f, argtypes, args) in [
        ("in_4tuple_hit", test_in_4tuple, (Int,), (1,)),
        ("in_4tuple_miss", test_in_4tuple, (Int,), (3,)),
        ("threads_dce", test_threads_dce, (Int,), (10,)),
        ("reinterpret_nested_struct", test_reinterpret_nested_struct, (), ()),
        ("reinterpret_reshape_nested_refvalue", test_reinterpret_reshape_nested_refvalue, (), ()),
        ("unsafe_wrap_nd_and_offset", test_unsafe_wrap_nd_and_offset, (), ()),
        ("checked_uadd_usub_narrow", test_checked_uadd_usub_narrow, (Int64, Int64, Int64, Int64), (Int64(-5), Int64(10), Int64(-100), Int64(50))),
        ("bytes_load_int8_signext", test_bytes_load_int8_signext, (), ()),
        ("pointerset_undef_isbits_field", test_pointerset_undef_isbits_field, (), ()),
        ("reinterpret_isbits_wrapper_refvalue", test_reinterpret_isbits_wrapper_refvalue, (), ()),
        ("dead_typevar_and_custom_real_const", test_dead_typevar_and_custom_real_const, (), ()),
        ("audit_v3_soundness", test_audit_v3_soundness, (), ()),
    ]
        unopt = W.compile(Entry(f, argtypes); config = Config(; optimize = false))
        opt = W.compile(Entry(f, argtypes); config = Config(; optimize = true))
        push!(cases, WTChild.RunCase(lbl, unopt, opt, args, f(args...), String(nameof(f))))
    end
    for r in WTChild.run_cases(cases)
        @test (r.label => r.why) == (r.label => "")
    end
    # Negative dimension in unsafe_wrap must trap loudly at runtime with provenance (H2)
    neg_unopt = W.compile(Entry(test_unsafe_wrap_neg_dim_throws, (Int64,)); config = Config(; optimize = false))
    neg_opt = W.compile(Entry(test_unsafe_wrap_neg_dim_throws, (Int64,)); config = Config(; optimize = true))
    neg_res = WTChild.run_cases([WTChild.RunCase("unsafe_wrap_neg_dim", neg_unopt, neg_opt, (Int64(-1),), Int64(0), "test_unsafe_wrap_neg_dim_throws")])
    @test occursin("jl_ptr_to_array with negative dimension", neg_res[1].why)
end

end # module StructReinterpretThreadsTest
