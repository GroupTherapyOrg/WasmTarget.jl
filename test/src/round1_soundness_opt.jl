# Round 1 Soundness & Compiler Performance Regression Suite:
#   - P0-1: C3-exact dead @inbounds / constant-branch folding & unreachable block pruning
#   - P0-2: Large-CFG layout & PriorityQueue correctness
#   - P1-1: Config.strip_names honored when optimize = false
#   - P1-2: Float32 differential parity (arithmetic, conversions, comparisons, Vector{Float32})
module Round1SoundnessOptTest

using Test
using WasmTarget
const W = WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WTChild = Main.WTChild

function has_name_custom_section(bytes::Vector{UInt8})::Bool
    local pos = 9
    local n = length(bytes)
    while pos <= n
        local sec_id = bytes[pos]
        pos += 1
        local sz = 0
        local shift = 0
        while true
            local b = bytes[pos]
            pos += 1
            sz |= Int(b & 0x7f) << shift
            (b & 0x80) == 0 && break
            shift += 7
        end
        local sec_end = pos + sz - 1
        if sec_id == 0x00 && sz >= 5
            if bytes[pos] == 0x04 && String(bytes[pos+1:pos+4]) == "name"
                return true
            end
        end
        pos = sec_end + 1
    end
    return false
end

# Multi-access @inbounds vs checked indexing
@eval function many_inbounds_sum(n::Int64)::Int64
    local a = Vector{Int64}(undef, 8)
    @inbounds begin
        for k in 1:8
            a[k] = k + n
        end
        local s = Int64(0)
        $(Expr(:block, [:(a[(($i - 1) & 7) + 1] = a[(($i) & 7) + 1] + Int64($i); s += a[(($i - 1) & 7) + 1]) for i in 1:24]...))
    end
    return s
end

@eval function many_checked_sum(n::Int64)::Int64
    local a = Vector{Int64}(undef, 8)
    for k in 1:8
        a[k] = k + n
    end
    local s = Int64(0)
    $(Expr(:block, [:(a[(($i - 1) & 7) + 1] = a[(($i) & 7) + 1] + Int64($i); s += a[(($i - 1) & 7) + 1]) for i in 1:24]...))
    return s
end

function checked_index_read(idx::Int64)::Int64
    local a = Int64[10, 20, 30, 40]
    return a[idx]
end

function const_branch_and_phi(x::Int64)::Int64
    local c1 = !(true)
    local c2 = (true && !false)
    local y = Int64(0)
    if c1
        y = x * Int64(999)
    else
        y = x + Int64(7)
    end
    if c2
        y += Int64(3)
    else
        y -= Int64(500)
    end
    return y
end

function try_catch_with_inbounds(idx::Int64)::Int64
    local a = Int64[5, 10, 15, 20]
    local acc = Int64(0)
    @inbounds acc = a[1] + a[4]
    try
        acc += a[idx]
    catch
        acc += Int64(1000)
    end
    return acc
end

# Large CFG: 80 sequential if/else diamonds (~240 basic blocks)
@eval function branchy_80(x::Int64)::Int64
    local s = x
    $(Expr(:block, [:(if (s & $(Int64(1) << (i & 15))) != 0; s = s + Int64($i); else; s = s - Int64($i); end) for i in 1:80]...))
    return s
end

# Float32 differential test functions
function f32_arith_bits(a::Float32, b::Float32)::UInt32
    local r = ((a + b) * (a - b)) / (abs(b) + 1.5f0) + sqrt(abs(a) + 0.25f0) - (-a)
    return reinterpret(UInt32, r)
end

function f32_conversions(x::Float32, n::Int32)::Int64
    local d = Float64(x)
    local back = Float32(d * 1.25)
    local from_i32 = Float32(n)
    local sum_f32 = back + from_i32
    return Int64(unsafe_trunc(Int32, sum_f32)) + Int64(reinterpret(UInt32, Float32(Int64(n) * Int64(3))))
end

function f32_comparisons(a::Float32, b::Float32)::Int64
    local mask = Int64(0)
    (a < b)  && (mask |= Int64(1))
    (a <= b) && (mask |= Int64(2))
    (a == b) && (mask |= Int64(4))
    (a != b) && (mask |= Int64(8))
    (a > b)  && (mask |= Int64(16))
    (a >= b) && (mask |= Int64(32))
    return mask
end

function f32_minmax_bits(a::Float32, b::Float32)::UInt64
    local mn = min(a, b)
    local mx = max(a, b)
    # Wasm f32.min/f32.max NaN sign/payload bits are architecture-dependent across x86_64/ARM64
    # (see test/src/minmax_nan.jl), so canonicalize NaN while keeping exact signed-zero/ordered bits.
    local lo = isnan(mn) ? UInt32(0x7fc00000) : reinterpret(UInt32, mn)
    local hi = isnan(mx) ? UInt32(0x7fc00000) : reinterpret(UInt32, mx)
    return (UInt64(lo) << 32) | UInt64(hi)
end

function f32_vector_inbounds_bits(n::Int64, scale::Float32)::UInt32
    local v = Vector{Float32}(undef, n)
    @inbounds for i in 1:n
        v[i] = Float32(i) * scale + 0.5f0
    end
    local s = 0.0f0
    @inbounds for i in 1:n
        s += v[i]
    end
    return reinterpret(UInt32, s)
end

function f32_vector_checked_bits(n::Int64, scale::Float32)::UInt32
    local v = Vector{Float32}(undef, n)
    for i in 1:n
        v[i] = Float32(i) * scale + 0.5f0
    end
    local s = 0.0f0
    for i in 1:n
        s += v[i]
    end
    return reinterpret(UInt32, s)
end

@testset "Round 1 Soundness & Compiler Performance" begin
    @testset "P0-1: C3-exact dead @inbounds and constant-branch folding" begin
        # Verify NIR live blocks and statements shrink for @inbounds compared to checked
        local e_inb = Entry(many_inbounds_sum, (Int64,))
        local e_chk = Entry(many_checked_sum, (Int64,))
        local w_inb = W.ClosedWorld([e_inb], "", Base.get_world_counter(), true, String[], W.CLibrary[], W.OverlayLayers(), :control, false, :safe, false)
        local w_chk = W.ClosedWorld([e_chk], "", Base.get_world_counter(), true, String[], W.CLibrary[], W.OverlayLayers(), :control, false, :safe, false)
        local nw_inb = W.NirWorld(w_inb, "")
        local nw_chk = W.NirWorld(w_chk, "")
        local live_stmts_inb = count(s -> !(s isa W.NirNothing), nw_inb.bodies[1].stmts)
        local live_stmts_chk = count(s -> !(s isa W.NirNothing), nw_chk.bodies[1].stmts)
        local live_blks_inb = count(b -> b == 1 || !isempty(nw_inb.bodies[1].cfg.blocks[b].preds), 1:length(nw_inb.bodies[1].cfg.blocks))
        local live_blks_chk = count(b -> b == 1 || !isempty(nw_chk.bodies[1].cfg.blocks[b].preds), 1:length(nw_chk.bodies[1].cfg.blocks))
        # Under `Pkg.test()` (`--check-bounds=yes`, JLOptions().check_bounds == 1), Julia itself
        # disables @inbounds so C3 parity requires keeping bounds checks identical to checked IR.
        if Base.JLOptions().check_bounds == 1
            @test live_stmts_inb == live_stmts_chk
            @test live_blks_inb == live_blks_chk
        else
            @test live_stmts_inb < live_stmts_chk
            @test live_blks_inb < live_blks_chk
        end

        # Verify unoptimized Wasm binary size shrinks for @inbounds compared to checked
        local raw_inb = W.compile(e_inb; config = Config(; optimize = false, strip_names = true))
        local opt_inb = W.compile(e_inb; config = Config(; optimize = true, strip_names = true))
        local raw_chk = W.compile(e_chk; config = Config(; optimize = false, strip_names = true))
        local opt_chk = W.compile(e_chk; config = Config(; optimize = true, strip_names = true))
        if Base.JLOptions().check_bounds != 1
            @test length(raw_inb) < length(raw_chk)
        end

        # Differential execution: @inbounds and checked match native Julia
        local raw_cb = W.compile(Entry(const_branch_and_phi, (Int64,)); config = Config(; optimize = false, strip_names = true))
        local opt_cb = W.compile(Entry(const_branch_and_phi, (Int64,)); config = Config(; optimize = true, strip_names = true))
        local raw_tc = W.compile(Entry(try_catch_with_inbounds, (Int64,)); config = Config(; optimize = false, strip_names = true))
        local opt_tc = W.compile(Entry(try_catch_with_inbounds, (Int64,)); config = Config(; optimize = true, strip_names = true))

        local cases = [
            WTChild.RunCase("many_inbounds_5", raw_inb, opt_inb, (Int64(5),), many_inbounds_sum(Int64(5)), "many_inbounds_sum"),
            WTChild.RunCase("many_checked_5",  raw_chk, opt_chk, (Int64(5),), many_checked_sum(Int64(5)),  "many_checked_sum"),
            WTChild.RunCase("const_branch_12", raw_cb,  opt_cb,  (Int64(12),), const_branch_and_phi(Int64(12)), "const_branch_and_phi"),
            WTChild.RunCase("try_inbounds_ok", raw_tc,  opt_tc,  (Int64(2),), try_catch_with_inbounds(Int64(2)), "try_catch_with_inbounds"),
            WTChild.RunCase("try_inbounds_oob", raw_tc, opt_tc,  (Int64(9),), try_catch_with_inbounds(Int64(9)), "try_catch_with_inbounds"),
        ]
        for r in WTChild.run_cases(cases)
            @test (r.label => r.why) == (r.label => "")
        end

        # Checked indexing MUST still throw/trap on OOB in both unopt and opt builds
        local raw_oob = W.compile(Entry(checked_index_read, (Int64,)); config = Config(; optimize = false, strip_names = true))
        local opt_oob = W.compile(Entry(checked_index_read, (Int64,)); config = Config(; optimize = true, strip_names = true))
        local p_raw = tempname() * "_raw.wasm"
        local p_opt = tempname() * "_opt.wasm"
        write(p_raw, raw_oob)
        write(p_opt, opt_oob)
        local node = something(WTChild.node_binary(), "node")
        local js = """
        const fs = require('fs');
        const opts = { builtins: ['js-string'], importedStringConstants: '' };
        const imp = {
          dart: new Proxy({}, { get: () => () => null }),
          io: new Proxy({}, { get: () => () => 0 }),
        };
        function check(path) {
          const m = new WebAssembly.Module(fs.readFileSync(path), opts);
          const inst = new WebAssembly.Instance(m, imp);
          const f = inst.exports.checked_index_read;
          const ok = f(3n) === 30n;
          let oob0 = false;
          try { f(0n); } catch (e) { oob0 = true; }
          let oob5 = false;
          try { f(5n); } catch (e) { oob5 = true; }
          return ok && oob0 && oob5;
        }
        console.log(check(process.argv[1]) + ':' + check(process.argv[2]));
        """
        local out = readchomp(`$node -e $js $p_raw $p_opt`)
        rm(p_raw); rm(p_opt)
        @test out == "true:true"
    end

    @testset "P1-1: Config.strip_names honored when optimize = false" begin
        local e = Entry(const_branch_and_phi, (Int64,))
        local unopt_named = W.compile(e; config = Config(; optimize = false, strip_names = false))
        local unopt_strip = W.compile(e; config = Config(; optimize = false, strip_names = true))
        @test has_name_custom_section(unopt_named)
        @test !has_name_custom_section(unopt_strip)
        @test length(unopt_strip) < length(unopt_named)

        # Stripped unoptimized binary must still validate and execute identically
        local res = WTChild.run_cases([
            WTChild.RunCase("unopt_stripped_exec", unopt_strip, unopt_named, (Int64(42),), const_branch_and_phi(Int64(42)), "const_branch_and_phi"),
        ])
        @test (res[1].label => res[1].why) == ("unopt_stripped_exec" => "")
    end

    @testset "P0-2: Large-CFG layout and PriorityQueue correctness" begin
        local e = Entry(branchy_80, (Int64,))
        local raw = W.compile(e; config = Config(; optimize = false, strip_names = true))
        local opt = W.compile(e; config = Config(; optimize = true, strip_names = true))
        local cases = [
            WTChild.RunCase("branchy_0",    raw, opt, (Int64(0),),    branchy_80(Int64(0)),    "branchy_80"),
            WTChild.RunCase("branchy_1337", raw, opt, (Int64(1337),), branchy_80(Int64(1337)), "branchy_80"),
            WTChild.RunCase("branchy_neg",  raw, opt, (Int64(-77),),  branchy_80(Int64(-77)),  "branchy_80"),
        ]
        for r in WTChild.run_cases(cases)
            @test (r.label => r.why) == (r.label => "")
        end
    end

    @testset "P1-2: Float32 differential parity (native Julia vs Wasm)" begin
        local raw_arith = W.compile(Entry(f32_arith_bits, (Float32, Float32)); config = Config(; optimize = false, strip_names = true))
        local opt_arith = W.compile(Entry(f32_arith_bits, (Float32, Float32)); config = Config(; optimize = true, strip_names = true))
        local raw_conv  = W.compile(Entry(f32_conversions, (Float32, Int32)); config = Config(; optimize = false, strip_names = true))
        local opt_conv  = W.compile(Entry(f32_conversions, (Float32, Int32)); config = Config(; optimize = true, strip_names = true))
        local raw_cmp   = W.compile(Entry(f32_comparisons, (Float32, Float32)); config = Config(; optimize = false, strip_names = true))
        local opt_cmp   = W.compile(Entry(f32_comparisons, (Float32, Float32)); config = Config(; optimize = true, strip_names = true))
        local raw_mm    = W.compile(Entry(f32_minmax_bits, (Float32, Float32)); config = Config(; optimize = false, strip_names = true))
        local opt_mm    = W.compile(Entry(f32_minmax_bits, (Float32, Float32)); config = Config(; optimize = true, strip_names = true))
        local raw_vinb  = W.compile(Entry(f32_vector_inbounds_bits, (Int64, Float32)); config = Config(; optimize = false, strip_names = true))
        local opt_vinb  = W.compile(Entry(f32_vector_inbounds_bits, (Int64, Float32)); config = Config(; optimize = true, strip_names = true))
        local raw_vchk  = W.compile(Entry(f32_vector_checked_bits, (Int64, Float32)); config = Config(; optimize = false, strip_names = true))
        local opt_vchk  = W.compile(Entry(f32_vector_checked_bits, (Int64, Float32)); config = Config(; optimize = true, strip_names = true))

        local cases = [
            WTChild.RunCase("f32_arith_pos",   raw_arith, opt_arith, (3.25f0, 1.5f0),     f32_arith_bits(3.25f0, 1.5f0),     "f32_arith_bits"),
            WTChild.RunCase("f32_arith_neg",   raw_arith, opt_arith, (-7.5f0, 2.25f0),    f32_arith_bits(-7.5f0, 2.25f0),    "f32_arith_bits"),
            WTChild.RunCase("f32_arith_zero",  raw_arith, opt_arith, (0.0f0, -0.0f0),     f32_arith_bits(0.0f0, -0.0f0),     "f32_arith_bits"),
            WTChild.RunCase("f32_conv_pos",    raw_conv,  opt_conv,  (12.75f0, Int32(7)), f32_conversions(12.75f0, Int32(7)), "f32_conversions"),
            WTChild.RunCase("f32_conv_neg",    raw_conv,  opt_conv,  (-4.5f0, Int32(-9)), f32_conversions(-4.5f0, Int32(-9)), "f32_conversions"),
            WTChild.RunCase("f32_cmp_lt",      raw_cmp,   opt_cmp,   (-1.5f0, 2.5f0),     f32_comparisons(-1.5f0, 2.5f0),    "f32_comparisons"),
            WTChild.RunCase("f32_cmp_eq",      raw_cmp,   opt_cmp,   (0.0f0, -0.0f0),     f32_comparisons(0.0f0, -0.0f0),    "f32_comparisons"),
            WTChild.RunCase("f32_cmp_nan_l",   raw_cmp,   opt_cmp,   (NaN32, 1.0f0),      f32_comparisons(NaN32, 1.0f0),     "f32_comparisons"),
            WTChild.RunCase("f32_cmp_nan_b",   raw_cmp,   opt_cmp,   (NaN32, NaN32),      f32_comparisons(NaN32, NaN32),     "f32_comparisons"),
            WTChild.RunCase("f32_minmax_ord",  raw_mm,    opt_mm,    (-2.5f0, 3.5f0),     f32_minmax_bits(-2.5f0, 3.5f0),    "f32_minmax_bits"),
            WTChild.RunCase("f32_minmax_zero", raw_mm,    opt_mm,    (-0.0f0, 0.0f0),     f32_minmax_bits(-0.0f0, 0.0f0),    "f32_minmax_bits"),
            WTChild.RunCase("f32_minmax_nan",  raw_mm,    opt_mm,    (NaN32, 1.0f0),      f32_minmax_bits(NaN32, 1.0f0),     "f32_minmax_bits"),
            WTChild.RunCase("f32_vec_inb_32",  raw_vinb,  opt_vinb,  (Int64(32), 0.125f0), f32_vector_inbounds_bits(Int64(32), 0.125f0), "f32_vector_inbounds_bits"),
            WTChild.RunCase("f32_vec_chk_32",  raw_vchk,  opt_vchk,  (Int64(32), 0.125f0), f32_vector_checked_bits(Int64(32), 0.125f0),  "f32_vector_checked_bits"),
        ]
        for r in WTChild.run_cases(cases)
            @test (r.label => r.why) == (r.label => "")
        end
    end
end

end # module Round1SoundnessOptTest
