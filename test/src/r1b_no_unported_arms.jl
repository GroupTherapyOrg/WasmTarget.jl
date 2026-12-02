# Verification for Fix Track R1-B (CRIT-4, Charter C11): zero active `Unported(...)` or
# `"not ported"` / `"not yet ported"` `Unquarantined(...)` arms remain in `src/`, and every
# newly ported arm compiles and matches native Julia.
module R1BNoUnportedArmsTest

using Test
using WasmTarget

include(joinpath(@__DIR__, "..", "codegen_helpers.jl"))

@testset "static guard: zero Unported( or not-ported Unquarantined( calls in src/" begin
    local src_root = normpath(joinpath(@__DIR__, "..", "..", "src"))
    local unported_allowed = Set(["src/julia/reject.jl", "src/julia/parity.jl", "src/julia/late.jl"])
    local unported_hits = String[]
    local not_ported_hits = String[]
    for (dir, _, files) in walkdir(src_root)
        for fn in sort(files)
            endswith(fn, ".jl") || continue
            local full = joinpath(dir, fn)
            local rel = "src/" * replace(relpath(full, src_root), "\\" => "/")
            for (lineno, line) in enumerate(eachline(full))
                local s = lstrip(line)
                startswith(s, "#") && continue
                if !(rel in unported_allowed) && occursin("Unported(", line)
                    push!(unported_hits, "$rel:$lineno: $s")
                end
                if occursin("Unquarantined(", line) && occursin(r"not\s+(?:yet\s+)?ported"i, line)
                    push!(not_ported_hits, "$rel:$lineno: $s")
                end
            end
        end
    end
    isempty(unported_hits) || println("Unexpected Unported( hits:\n", join(unported_hits, "\n"))
    isempty(not_ported_hits) || println("Unexpected not-ported Unquarantined( hits:\n", join(not_ported_hits, "\n"))
    @test isempty(unported_hits)
    @test isempty(not_ported_hits)
end

@testset "wasm_builder: watch_points and _stack_traces record and serialize traces" begin
    local B = W.WasmBuilder
    local saved = B.Serializer_trace_enabled[]
    try
        local mb = B.ModuleBuilder("watch_test", nothing; watch_points = Int[0])
        local sig = B.define_function(mb.types[], IR.ValueType[IR.NumType_i32], IR.ValueType[IR.NumType_i32])
        local fb = B.define(mb.functions[], sig, "inc")
        local b = B.body(fb)
        B.local_get(b, B.locals(fb)[1])
        local patch = B.create_patchable_region(b, IR.ValueType[], IR.ValueType[IR.NumType_i32])
        B.i32_const(patch, 1)
        B.i32_add(b)
        B.var"end"(b)
        @test b._stack_traces !== nothing && !isempty(b._stack_traces)
        local m = B.build(mb)
        local s = B.Serializer()
        # Redirect stdout so watchpoint trace printout stays quiet during tests
        redirect_stdout(devnull) do
            B.serialize(s, m)
        end
        @test B.Serializer_trace_enabled[]
        @test !isempty(s._traces)
        @test length(B.data(s)) > 8
    finally
        B.Serializer_trace_enabled[] = saved
    end
end

@testset "code_generator: visit_return_statement with return_finalizers, set_source_map_file_offset, NirThrowUndefIfNot" begin
    local B = W.WasmBuilder

    # 1. visit_return_statement through return_finalizers (dart2wasm/lib/code_generator.dart:1384-1401)
    local g1 = ready_codegen_of(CodegenCases.f_add, (Int32,), [IR.NumType_i32], [IR.NumType_i32])
    local blk = B.block(g1.b[])
    local fin = D.TryBlockFinalizer(blk)
    push!(g1.return_finalizers, fin)
    local ops = emitted_by(() -> D.visit_return_statement(g1, W.NirReturn(W.NirConst(Core.Const(Int32(42))))), g1)
    @test fin.must_handle_return
    @test g1.return_value_local !== nothing
    @test ops == ["i32.const 42", "local.set", "br"]
    B.var"end"(g1.b[])
    pop!(g1.return_finalizers)

    # 2. set_source_map_file_offset records source mappings via nir_statement_frames
    local t = translator_of(CodegenCases.f_add, (Int32,))
    D._init_modules(t, nothing)
    collect(D.ClassInfoCollector(t))
    t.constants[] = D.Constants(t)
    local mb = B.ModuleBuilder("sm_test", "sm_test.wasm.map")
    local sig = B.define_function(mb.types[], IR.ValueType[IR.NumType_i32], IR.ValueType[IR.NumType_i32])
    local fb = B.define(mb.functions[], sig, "f_add")
    local mi = only(nb.ci.def for nb in t.component if nb.ci.def.def.name === :f_add)
    local g2 = D.get_inlinable_member_code_generator(t, fb.type, mi)
    g2.b[] = B.body(fb)
    g2.param_locals[] = B.locals(fb)
    g2.return_label[] = nothing
    @test B.record_source_maps(g2.b[])
    @test D.set_source_map_file_offset(g2, 1) == D.TreeNode_no_offset
    B.i32_const(g2.b[], 1)
    @test D.set_source_map_file_offset(g2, D.TreeNode_no_offset) == 1
    @test g2.b[]._source_mappings !== nothing && length(g2.b[]._source_mappings) == 2
    @test g2.b[]._source_mappings[1].source_info !== nothing
    @test g2.b[]._source_mappings[2].source_info === nothing

    # 3. NirThrowUndefIfNot in translate_expression (yields nothing / void without Unquarantined)
    local g3 = ready_codegen_of(CodegenCases.f_add, (Int32,), [IR.NumType_i32], [IR.NumType_i32])
    local check = W.NirThrowUndefIfNot(W.NirValue[W.NirConst(Core.Const(Symbol("##getfield##"))), W.NirConst(Core.Const(true))])
    local wt_void = D.translate_expression(g3, check, D.void_marker(g3))
    @test wt_void == D.void_marker(g3)
    local wt_val = D.translate_expression(g3, check, g3.translator.top_type[])
    @test wt_val == g3.translator.top_type[]
end

@testset "types.dart: _make_interface_type with bound TypeVar in type_locals" begin
    local g = ready_codegen_of(CodegenCases.f_add, (Int32,), [IR.NumType_i32], [IR.NumType_i32])
    local tv = TypeVar(:T)
    local types = D.types(g)
    # Register a type local for tv and make sure Core.SimpleVector and Base.RefValue{tv} work
    local l = D.add_local(g, D.non_nullable_type_type(types))
    g.type_locals[tv] = l
    # Pick a closed-world DataType class; register a parametric DataType whose parameter is tv
    local pt = Base.unwrap_unionall(Base.RefValue)
    local tv_ref = pt.parameters[1]::TypeVar
    g.type_locals[tv_ref] = l
    if haskey(g.translator.class_info, pt)
        local ops = emitted_by(() -> D._make_interface_type(types, g, pt), g)
        @test "array.new_fixed" in ops && "struct.new" in ops
    else
        # Without pt in class_info, verify it rejects cleanly without "not ported"
        local e = rejection(() -> D._make_interface_type(types, g, pt))
        @test e !== nothing && !occursin("not ported", sprint(showerror, e))
    end
end

module PortedIntrinsicsCases
struct Pair32
    a::Int32
    b::Float64
end
struct NestedBits
    p::Pair32
    tag::UInt16
    flag::Bool
end

# Site 13: atomic_pointerswap and atomic_pointerreplace
function atomic_swap_replace_i64(x::Int64, exp::Int64, des::Int64)
    local v = Memory{Int64}(undef, 2)
    v[1] = x
    v[2] = Int64(100)
    local r = GC.@preserve v begin
        local p = pointer(v)
        local old1 = Core.Intrinsics.atomic_pointerswap(p, x + 7, :acquire_release)
        local rep1 = Core.Intrinsics.atomic_pointerreplace(p, exp + 7, des, :sequentially_consistent, :acquire)
        local rep2 = Core.Intrinsics.atomic_pointerreplace(p, des, des + 1, :monotonic, :monotonic)
        old1 + rep1.old * 3 + Int64(rep1.success) * 5 + rep2.old * 11 + Int64(rep2.success) * 13 + v[1] * 17
    end
    return r
end

function atomic_replace_f64(bits_init::UInt64, bits_exp::UInt64, bits_des::UInt64)
    local v = Memory{Float64}(undef, 1)
    v[1] = reinterpret(Float64, bits_init)
    local res = GC.@preserve v begin
        local p = pointer(v)
        Core.Intrinsics.atomic_pointerreplace(p, reinterpret(Float64, bits_exp), reinterpret(Float64, bits_des), :sequentially_consistent, :acquire)
    end
    return Int64(res.success) * 1000 + Int64(reinterpret(UInt64, v[1]) & 0xff)
end

function atomic_invalid_order(x::Int64)
    local v = Memory{Int64}(undef, 1)
    v[1] = x
    try
        GC.@preserve v begin
            local p = pointer(v)
            if x == 1
                Core.Intrinsics.atomic_pointerswap(p, Int64(2), :acquire)
            else
                Core.Intrinsics.atomic_pointerreplace(p, Int64(0), Int64(1), :monotonic, :acquire)
            end
        end
        return Int64(0)
    catch e
        return e isa ConcurrencyViolationError ? Int64(1) : Int64(2)
    end
end

# Site 14: pointerref / pointerset on Int128, UInt128, isbitstype structs, tuples, ghost, invalid
function ptr_i128_roundtrip(lo::Int64, hi::Int64)
    local m = Memory{Int128}(undef, 2)
    local val = (Int128(hi) << 64) | Int128(reinterpret(UInt64, lo))
    local out1 = GC.@preserve m begin
        local p = pointer(m)
        unsafe_store!(p, val, 1)
        unsafe_store!(p, val + Int128(3), 2)
        unsafe_load(p, 1) + unsafe_load(p, 2)
    end
    local bytes = Memory{UInt8}(undef, 32)
    fill!(bytes, UInt8(0))
    local out2 = GC.@preserve bytes begin
        local p128 = Ptr{Int128}(pointer(bytes))
        unsafe_store!(p128, val, 1)
        unsafe_store!(p128, -val, 2)
        unsafe_load(p128, 1) - unsafe_load(p128, 2)
    end
    return Int64((out1 + out2) % Int64) + Int64(((out1 + out2) >> 64) % Int64)
end

function ptr_struct_roundtrip(a::Int32, b::Float64)
    local m = Memory{NestedBits}(undef, 2)
    local nb = NestedBits(Pair32(a, b), UInt16(0x1234), a > 0)
    local r1 = GC.@preserve m begin
        local p = pointer(m)
        unsafe_store!(p, nb, 1)
        unsafe_load(p, 1)
    end
    local buf = Memory{UInt8}(undef, 64)
    fill!(buf, UInt8(0))
    local r2 = GC.@preserve buf begin
        local ps = Ptr{NestedBits}(pointer(buf))
        unsafe_store!(ps, nb, 1)
        unsafe_load(ps, 1)
    end
    local cbuf = Memory{UInt8}(undef, 32)
    fill!(cbuf, UInt8(0))
    local c = GC.@preserve cbuf begin
        local pc = Ptr{ComplexF64}(pointer(cbuf))
        unsafe_store!(pc, ComplexF64(b, Float64(a)), 1)
        unsafe_load(pc, 1)
    end
    local g = unsafe_load(Ptr{Nothing}(C_NULL))
    local g_ok = g === nothing ? 1 : 0
    return Int64(r1.p.a) + Int64(r2.p.a) + Int64(r2.tag) + Int64(r2.flag) + Int64(round(r1.p.b + r2.p.b + real(c) + imag(c))) + g_ok
end

function ptr_invalid_eltype(x::Int64)
    try
        x < 0 && error("neg")
        local p = Ptr{String}(C_NULL)
        local s = unsafe_load(p)
        return Int64(ncodeunits(s))
    catch e
        return e isa ErrorException ? Int64(99) : Int64(-1)
    end
end

# Site 15: Float16 fma_float and muladd_float
function half_fma_muladd(a_bits::Int64, b_bits::Int64, c_bits::Int64)
    local a = reinterpret(Float16, a_bits % UInt16)
    local b = reinterpret(Float16, b_bits % UInt16)
    local c = reinterpret(Float16, c_bits % UInt16)
    local r1 = Core.Intrinsics.fma_float(a, b, c)
    local r2 = Core.Intrinsics.muladd_float(a, b, c)
    # Compare bit-exact for non-NaN, canonical NaN-ness for NaN
    local h1 = isnan(r1) ? UInt16(0x7e00) : reinterpret(UInt16, r1)
    local h2 = isnan(r2) ? UInt16(0x7e00) : reinterpret(UInt16, r2)
    return (Int64(h1) << 16) | Int64(h2)
end

# Bonus D: modifyfield! on @atomic Float64 and Float32
mutable struct AtomicFloats
    @atomic f64::Float64
    @atomic f32::Float32
end
function modify_atomic_floats(x::Float64, y::Float64)
    local af = AtomicFloats(x, Float32(x))
    local p1 = Core.modifyfield!(af, :f64, +, y, :sequentially_consistent)
    local p2 = Core.modifyfield!(af, :f32, +, Float32(y), :acquire_release)
    return Int64(round((p1[1] + p1[2] + Float64(p2[1]) + Float64(p2[2])) * 10.0))
end
end

@testset "Sites 13, 14, 15 & Bonus D: differential execution against native Julia" begin
    local b_atom = W.compile(PortedIntrinsicsCases.atomic_swap_replace_i64, (Int64, Int64, Int64); optimize = false)
    queue_native!("atomic_swap_replace_i64", b_atom, PortedIntrinsicsCases.atomic_swap_replace_i64,
        [(Int64(10), Int64(10), Int64(99)), (Int64(10), Int64(11), Int64(99)), (Int64(-5), Int64(-5), Int64(0))])

    # Test -0.0 vs +0.0 and NaN bit-egal in atomic_pointerreplace on Float64
    local b_f64 = W.compile(PortedIntrinsicsCases.atomic_replace_f64, (UInt64, UInt64, UInt64); optimize = false)
    local pos0 = reinterpret(UInt64, 0.0)
    local neg0 = reinterpret(UInt64, -0.0)
    local one = reinterpret(UInt64, 1.0)
    local nan1 = reinterpret(UInt64, NaN)
    queue_native!("atomic_replace_f64", b_f64, PortedIntrinsicsCases.atomic_replace_f64,
        [(pos0, pos0, one), (pos0, neg0, one), (neg0, neg0, one), (nan1, nan1, one)])

    local b_inv_ord = W.compile(PortedIntrinsicsCases.atomic_invalid_order, (Int64,); optimize = false)
    queue_native!("atomic_invalid_order", b_inv_ord, PortedIntrinsicsCases.atomic_invalid_order, [(Int64(1),), (Int64(2),)])

    local b_i128 = W.compile(PortedIntrinsicsCases.ptr_i128_roundtrip, (Int64, Int64); optimize = false)
    queue_native!("ptr_i128_roundtrip", b_i128, PortedIntrinsicsCases.ptr_i128_roundtrip,
        [(Int64(0), Int64(0)), (Int64(1), Int64(-1)), (Int64(0x123456789abcdef0), Int64(-42))])

    local b_struct = W.compile(PortedIntrinsicsCases.ptr_struct_roundtrip, (Int32, Float64); optimize = false)
    queue_native!("ptr_struct_roundtrip", b_struct, PortedIntrinsicsCases.ptr_struct_roundtrip,
        [(Int32(7), 2.5), (Int32(-3), -1.25), (Int32(0), 0.0)])

    local b_inv_el = W.compile(PortedIntrinsicsCases.ptr_invalid_eltype, (Int64,); optimize = false)
    queue_native!("ptr_invalid_eltype", b_inv_el, PortedIntrinsicsCases.ptr_invalid_eltype, [(Int64(1),)])

    local b_half = W.compile(PortedIntrinsicsCases.half_fma_muladd, (Int64, Int64, Int64); optimize = false)
    local vals16 = Int64[
        Int64(reinterpret(UInt16, Float16(0.0))),
        Int64(reinterpret(UInt16, Float16(-0.0))),
        Int64(reinterpret(UInt16, Float16(1.0))),
        Int64(reinterpret(UInt16, Float16(-1.5))),
        Int64(reinterpret(UInt16, Float16(3.25))),
        Int64(reinterpret(UInt16, nextfloat(Float16(0.0)))),
        Int64(reinterpret(UInt16, floatmax(Float16))),
        Int64(reinterpret(UInt16, Float16(Inf))),
        Int64(reinterpret(UInt16, Float16(NaN))),
    ]
    queue_native!("half_fma_muladd", b_half, PortedIntrinsicsCases.half_fma_muladd,
        [(a, b, c) for a in vals16 for b in (vals16[1], vals16[2], vals16[3], vals16[4], vals16[6], vals16[8]) for c in (vals16[2], vals16[5], vals16[9])])

    local b_mod = W.compile(PortedIntrinsicsCases.modify_atomic_floats, (Float64, Float64); optimize = false)
    queue_native!("modify_atomic_floats", b_mod, PortedIntrinsicsCases.modify_atomic_floats,
        [(1.5, 2.25), (-0.0, 0.0), (10.0, -3.5)])
end

@testset "the third oracle: every module queued above answers as native Julia" begin
    for r in WTChild.run_cases(NATIVE_RUNS)
        r.ok || println(r.label, ": ", r.why)
        @test r.ok
    end
end

end
