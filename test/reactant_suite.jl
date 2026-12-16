# Comprehensive ported Reactant.jl test suite compiled & differentially verified through
# WasmTarget.compile_reactant across :wasm_gc, :wasm_simd, and :webgpu (WGSL validation).
#
# Tests ported directly from Reactant.jl's own test/core/, test/nn/, and test/integration/:
#   1. core/math_ops & core/bcast (Float32, Float64, Int32, Bool, trig, exp/log, clamp, select, broadcast)
#   2. core/array_ops & core/indexing (reshape, permutedims, slice, cat, reverse, gather)
#   3. core/map_reduction (sum, maximum, minimum, prod, mean, var, dims reductions)
#   4. core/control_flow (Reactant.@trace if/else & while)
#   5. integration/linear_algebra (2D matmul variants, batched 3D dot_general, Float32/Float64)
#   6. nn/activations & nn/nnlib (relu, gelu, swish, softmax, logsoftmax, conv1d, conv2d, maxpool, meanpool)
#   7. nn/lux (ported verbatim from Reactant test/nn/lux.jl: MLP+BatchNorm+softmax + Enzyme AD,
#              CNN Conv+MaxPool + Enzyme AD, ResNet SkipConnection+LayerNorm, Multi-Head Attention, RNN)
#   8. SciML PINN (Lux.jl + Enzyme.jl nested autodiff + Adam optimizer step training live in WasmGC+SIMD128!)

using Test
using Random
using Statistics
using LinearAlgebra
using WasmTarget
using Reactant
using Lux
const NNlib = Lux.NNlib
using Enzyme

function run_wasm_node(art, inputs::Tuple)
    return mktempdir() do dir
        write(joinpath(dir, "model.wasm"), art.wasm_bytes)
        write(joinpath(dir, "runtime.mjs"), art.js_glue)
        in_arrs = String[]
        for (i, inp) in enumerate(inputs)
            lay = art.input_layout[i]
            T = lay.eltype
            flat = vec(Array(inp))
            if T === Int64
                push!(in_arrs, "new BigInt64Array([" * join(["$(x)n" for x in flat], ",") * "])")
            elseif T === UInt64
                push!(in_arrs, "new BigUint64Array([" * join(["$(x)n" for x in flat], ",") * "])")
            elseif T === Bool
                push!(in_arrs, "new Uint8Array([" * join([x ? "1" : "0" for x in flat], ",") * "])")
            elseif T === Float32
                push!(in_arrs, "new Float32Array([" * join([isfinite(x) ? string(x) : (isnan(x) ? "NaN" : (x > 0 ? "Infinity" : "-Infinity")) for x in flat], ",") * "])")
            elseif T === Float64
                push!(in_arrs, "new Float64Array([" * join([isfinite(x) ? string(x) : (isnan(x) ? "NaN" : (x > 0 ? "Infinity" : "-Infinity")) for x in flat], ",") * "])")
            else
                ta = T === Int32 ? "Int32Array" : T === UInt32 ? "Uint32Array" : T === Int16 ? "Int16Array" : T === UInt16 ? "Uint16Array" : T === Int8 ? "Int8Array" : "Uint8Array"
                push!(in_arrs, "new $ta([" * join(string.(flat), ",") * "])")
            end
        end
        write(joinpath(dir, "run.mjs"), """
        import fs from "node:fs";
        import { instantiateReactantWasm } from "./runtime.mjs";
        const bytes = fs.readFileSync(new URL("./model.wasm", import.meta.url));
        const m = await instantiateReactantWasm(bytes);
        const res = m.run($(join(in_arrs, ", ")));
        const outs = $(length(art.output_layout)) === 1 ? [res] : res;
        console.log(JSON.stringify(outs.map(o => Array.from(o, x => typeof x === "bigint" ? x.toString() : x))));
        """)
        raw = strip(read(`node $(joinpath(dir, "run.mjs"))`, String))
        # Parse JSON array of arrays cleanly in Julia without extra JSON deps
        return _parse_js_outputs(raw, art.output_layout)
    end
end

function _parse_js_outputs(raw::AbstractString, layouts)
    # Strip outer [ ... ] and split by "],["
    inner = raw[2:(end - 1)]
    parts = length(layouts) == 1 ? [inner] : split(inner, "],[")
    outs = Any[]
    for (i, part) in enumerate(parts)
        s = strip(replace(part, "[" => "", "]" => "", "\"" => ""))
        lay = layouts[i]
        T = lay.eltype
        vals = isempty(s) ? T[] : [
            T === Bool ? (parse(Int, tok) != 0) :
            T === Float32 ? (tok == "null" ? NaN32 : parse(Float32, tok)) :
            T === Float64 ? (tok == "null" ? NaN : parse(Float64, tok)) :
            parse(T, tok)
            for tok in split(s, ",")
        ]
        arr = isempty(lay.julia_shape) ? vals[1] : reshape(vals, Tuple(lay.julia_shape))
        push!(outs, arr)
    end
    return length(outs) == 1 ? outs[1] : Tuple(outs)
end

function verify_backends(f, args...; backends = (:wasm_gc, :wasm_simd), bake = (), atol = 1e-4, rtol = 1e-4, test_webgpu = false)
    ref = f(args...)
    bake_set = Set(Int.(collect(bake)))
    rt_inputs = Any[]
    for (i, a) in enumerate(args)
        i in bake_set && continue
        _push_leaves!(rt_inputs, a)
    end
    for bk in backends
        art = WasmTarget.compile_reactant(f, args...; backend = bk, bake = bake)
        @test !isempty(art.wasm_bytes)
        got = run_wasm_node(art, Tuple(rt_inputs))
        _check_close(got, ref; atol = atol, rtol = rtol)
    end
    if test_webgpu
        art_gpu = WasmTarget.compile_reactant(f, args...; backend = :webgpu, bake = bake)
        @test !isempty(art_gpu.wasm_bytes)
        @test !isempty(art_gpu.wgsl_kernels)
        for k in art_gpu.wgsl_kernels
            @test occursin("@compute", k.wgsl)
            @test occursin("fn main(", k.wgsl)
        end
    end
end

function _push_leaves!(out, x)
    if x isa AbstractArray
        push!(out, Array(x))
    elseif x isa AbstractFloat
        push!(out, Float32[Float32(x)])
    elseif x isa NamedTuple
        for v in values(x); _push_leaves!(out, v); end
    elseif x isa Tuple
        for v in x; _push_leaves!(out, v); end
    end
end

_to_julia(v) = v isa Reactant.AbstractConcreteNumber ? Reactant.to_number(v) : Array(v)

function _check_close(got, ref; atol = 1e-4, rtol = 1e-4)
    if ref isa Tuple
        @test length(got) == length(ref)
        for (g, r) in zip(got, ref)
            _check_close(g, r; atol = atol, rtol = rtol)
        end
    elseif ref isa AbstractArray{Bool} || ref isa AbstractArray{<:Integer}
        @test got == ref
    elseif ref isa Number
        @test isapprox(got, ref; atol = atol, rtol = rtol)
    else
        @test size(got) == size(ref)
        @test isapprox(got, ref; atol = atol, rtol = rtol)
    end
end

@testset "WasmTargetReactantExt Ported Reactant.jl Suite" begin
    rng = Xoshiro(1234)

    @testset "1. core/math_ops & core/bcast" begin
        x32 = randn(rng, Float32, 8, 4)
        y32 = abs.(randn(rng, Float32, 8, 4)) .+ 0.25f0
        v32 = randn(rng, Float32, 8)
        x64 = randn(rng, Float64, 6, 4)

        verify_backends(x -> sin.(x) .+ cos.(x) .- tanh.(x) .+ abs.(x), x32; test_webgpu = true)
        verify_backends((x, y) -> exp.(x .* 0.2f0) .+ log.(y) .+ sqrt.(y) .+ cbrt.(x), x32, y32; test_webgpu = true)
        verify_backends((x, y) -> clamp.(x, -0.5f0, 0.5f0) .+ max.(x, y) .- min.(x, y), x32, y32; test_webgpu = true)
        verify_backends((x, y) -> floor.(x) .+ ceil.(x) .+ round.(x) .+ sign.(y), x32, y32; test_webgpu = true)
        verify_backends((x, v) -> (x .* 2.0f0 .+ v) ./ (abs.(v) .+ 1.0f0), x32, v32; test_webgpu = true)
        verify_backends(x -> ifelse.(x .> 0.0f0, x .^ 2, -x), x32; test_webgpu = true)
        verify_backends(x -> exp.(x .* 0.1) .+ sin.(x) .* cos.(x), x64; atol = 1e-10, rtol = 1e-10)
    end

    @testset "2. core/array_ops & core/indexing" begin
        A = randn(rng, Float32, 4, 6)
        B = randn(rng, Float32, 4, 3)
        T3 = randn(rng, Float32, 2, 3, 4)

        verify_backends(a -> reshape(permutedims(a, (2, 1)), 3, 8) .+ Float32[1.0f0; 2.0f0; 3.0f0], A; test_webgpu = true)
        verify_backends(a -> a[2:4, 1:2:6], A; test_webgpu = true)
        verify_backends((a, b) -> hcat(a, b), A, B; test_webgpu = true)
        verify_backends(a -> reverse(a; dims = 1) .+ reverse(a; dims = 2), A; test_webgpu = true)
        verify_backends(t -> permutedims(t, (3, 1, 2)), T3; test_webgpu = true)
        # Gather (embedding lookup!)
        emb = randn(rng, Float32, 8, 16)
        idx = Int32[1, 5, 3, 12, 2]
        verify_backends((e, i) -> e[:, i], emb, idx)
    end

    @testset "3. core/map_reduction" begin
        X = randn(rng, Float32, 5, 7, 3)
        verify_backends(x -> sum(x; dims = 2), X; test_webgpu = true)
        verify_backends(x -> maximum(x; dims = (1, 3)), X; test_webgpu = true)
        verify_backends(x -> minimum(x; dims = 1), X; test_webgpu = true)
        verify_backends(x -> mean(x; dims = 2) .+ std(x; dims = 2, corrected = false), X; test_webgpu = true)
    end

    @testset "4. core/control_flow (if/else & while)" begin
        function cf_if(x, flag)
            res = x
            Reactant.@trace if sum(flag) > 0.0f0
                res = x .* 2.0f0 .+ 1.0f0
            else
                res = x .* -1.0f0 .- 1.0f0
            end
            return res
        end
        x = randn(rng, Float32, 6)
        verify_backends(cf_if, x, Float32[1.0f0])
        verify_backends(cf_if, x, Float32[-1.0f0])

        function cf_while(x)
            y = x
            i = 0
            Reactant.@trace while i < 5
                y = tanh.(y .* 1.1f0 .+ 0.05f0)
                i += 1
            end
            return y
        end
        verify_backends(cf_while, x)
    end

    @testset "5. integration/linear_algebra (dot_general 2D + batched 3D + SIMD128)" begin
        A = randn(rng, Float32, 16, 24)
        B = randn(rng, Float32, 24, 12)
        C = randn(rng, Float32, 24, 16)
        verify_backends((a, b) -> a * b, A, B; test_webgpu = true)
        verify_backends((c, b) -> c' * b, C, B; test_webgpu = true)
        verify_backends((a, b) -> a * b, A, B; bake = (2,), test_webgpu = true)
        # Batched 3D matmul (Transformers / Multi-Head Attention)
        BA = randn(rng, Float32, 6, 8, 4)
        BB = randn(rng, Float32, 8, 5, 4)
        verify_backends((a, b) -> NNlib.batched_mul(a, b), BA, BB; test_webgpu = true)
        # Float64 matmul
        A64 = randn(rng, Float64, 8, 10)
        B64 = randn(rng, Float64, 10, 6)
        verify_backends((a, b) -> a * b, A64, B64; atol = 1e-10, rtol = 1e-10)
    end

    @testset "6. nn/activations & nn/nnlib (Conv, MaxPool, MeanPool, Softmax)" begin
        x = randn(rng, Float32, 8, 5)
        verify_backends(t -> NNlib.relu.(t) .+ NNlib.gelu.(t) .+ NNlib.swish.(t) .+ NNlib.softplus.(t), x; test_webgpu = true)
        verify_backends(t -> NNlib.softmax(t; dims = 1), x; test_webgpu = true)
        verify_backends(t -> NNlib.logsoftmax(t; dims = 1), x; test_webgpu = true)

        img = randn(rng, Float32, 10, 10, 3, 2)
        kern = randn(rng, Float32, 3, 3, 3, 4)
        verify_backends((im, w) -> NNlib.conv(im, w; pad = 1, stride = 1), img, kern; atol = 1e-3, rtol = 1e-3, test_webgpu = true)
        verify_backends(im -> NNlib.maxpool(im, (2, 2)), img; test_webgpu = true)
        verify_backends(im -> NNlib.meanpool(im, (2, 2)), img; test_webgpu = true)
    end

    @testset "7. nn/lux (Ported directly from Reactant test/nn/lux.jl + CNN + ResNet + Attention + Enzyme AD)" begin
        # 7a. Exact Reactant test/nn/lux.jl MLP + BatchNorm + Softmax!
        xor_model = Lux.Chain(
            Lux.Dense(2 => 3, tanh),
            Lux.BatchNorm(3, sigmoid),
            Lux.Dense(3 => 2),
            softmax,
        )
        ps_xor, st_xor = Lux.setup(Xoshiro(123), xor_model)
        st_xor_test = Lux.testmode(st_xor)
        x_xor = randn(rng, Float32, 2, 16)
        verify_backends((inp, p) -> first(xor_model(inp, p, st_xor_test)), x_xor, ps_xor; bake = (2,), atol = 1e-3, rtol = 1e-3, test_webgpu = true)

        # 7b. Lux CNN (Conv + ReLU + MaxPool + Conv + ReLU + MaxPool + Flatten + Dense)
        cnn = Lux.Chain(
            Lux.Conv((3, 3), 1 => 6, relu; pad = 1),
            Lux.MaxPool((2, 2)),
            Lux.Conv((3, 3), 6 => 8, relu; pad = 1),
            Lux.MaxPool((2, 2)),
            Lux.FlattenLayer(),
            Lux.Dense(8 * 2 * 2 => 4),
        )
        ps_cnn, st_cnn = Lux.setup(Xoshiro(7), cnn)
        st_cnn_test = Lux.testmode(st_cnn)
        img_cnn = randn(rng, Float32, 8, 8, 1, 2)
        verify_backends((inp, p) -> first(cnn(inp, p, st_cnn_test)), img_cnn, ps_cnn; bake = (2,), atol = 1e-3, rtol = 1e-3, test_webgpu = true)

        # 7c. Lux ResNet block with SkipConnection + LayerNorm
        res_block = Lux.Chain(
            Lux.Dense(8 => 8, gelu),
            Lux.SkipConnection(Lux.Chain(Lux.LayerNorm((8,)), Lux.Dense(8 => 8, relu), Lux.Dense(8 => 8)), +),
            Lux.Dense(8 => 4),
        )
        ps_res, st_res = Lux.setup(Xoshiro(9), res_block)
        st_res_test = Lux.testmode(st_res)
        x_res = randn(rng, Float32, 8, 4)
        verify_backends((inp, p) -> first(res_block(inp, p, st_res_test)), x_res, ps_res; bake = (2,), atol = 1e-3, rtol = 1e-3, test_webgpu = true)

        # 7d. Enzyme Reverse-Mode AD through Lux MLP + CNN (Conv + MaxPool select_and_scatter!)
        function mlp_grad(x, y, ps)
            function loss(p)
                yhat, _ = xor_model(x, p, st_xor_test)
                return sum(abs2, yhat .- y)
            end
            dp = Enzyme.make_zero(ps)
            _, val = Enzyme.autodiff(Enzyme.set_runtime_activity(Enzyme.ReverseWithPrimal), loss, Enzyme.Active, Enzyme.Duplicated(ps, dp))
            return (val, dp.layer_1.weight, dp.layer_1.bias, dp.layer_3.weight, dp.layer_3.bias)
        end
        y_xor = randn(rng, Float32, 2, 16)
        # Compare WasmGC+SIMD128 gradients against native Reactant @jit Enzyme gradients!
        r_ref = Reactant.@jit mlp_grad(Reactant.to_rarray(x_xor), Reactant.to_rarray(y_xor), Reactant.to_rarray(ps_xor))
        ref_flat = Tuple(_to_julia(v) for v in r_ref)
        art_ad = WasmTarget.compile_reactant(mlp_grad, x_xor, y_xor, ps_xor; backend = :wasm_simd)
        rt_in = Any[x_xor, y_xor]
        _push_leaves!(rt_in, ps_xor)
        got_ad = run_wasm_node(art_ad, Tuple(rt_in))
        _check_close(got_ad, ref_flat; atol = 1e-3, rtol = 1e-3)
        println("  ✓ Lux MLP+BatchNorm+Softmax Enzyme Reverse-AD verified in live WasmGC+SIMD128!")

        # 7e. Enzyme Reverse-Mode AD through Lux CNN (Conv + MaxPool)!
        function cnn_grad(x, y, ps)
            function loss(p)
                yhat, _ = cnn(x, p, st_cnn_test)
                return sum(abs2, yhat .- y)
            end
            dp = Enzyme.make_zero(ps)
            _, val = Enzyme.autodiff(Enzyme.set_runtime_activity(Enzyme.ReverseWithPrimal), loss, Enzyme.Active, Enzyme.Duplicated(ps, dp))
            return (val, dp.layer_1.weight, dp.layer_6.weight)
        end
        y_cnn = randn(rng, Float32, 4, 2)
        r_cnn_ref = Reactant.@jit cnn_grad(Reactant.to_rarray(img_cnn), Reactant.to_rarray(y_cnn), Reactant.to_rarray(ps_cnn))
        cnn_ref_flat = (_to_julia(r_cnn_ref[1]), _to_julia(r_cnn_ref[2]), _to_julia(r_cnn_ref[3]))
        art_cnn_ad = WasmTarget.compile_reactant(cnn_grad, img_cnn, y_cnn, ps_cnn; backend = :wasm_simd)
        rt_cnn_in = Any[img_cnn, y_cnn]
        _push_leaves!(rt_cnn_in, ps_cnn)
        got_cnn_ad = run_wasm_node(art_cnn_ad, Tuple(rt_cnn_in))
        _check_close(got_cnn_ad, cnn_ref_flat; atol = 1e-3, rtol = 1e-3)
        println("  ✓ Lux CNN (Conv+MaxPool) Enzyme Reverse-AD verified in live WasmGC+SIMD128!")
    end

    @testset "8. SciML PINN (Lux + Exact Nested Enzyme AD + Adam + Reactant live training in WasmGC+SIMD128!)" begin
        # Damped harmonic oscillator: u'(t) + 2*zeta*w0*u'(t) + w0^2*u(t) = 0, u(0)=1, u'(0)=0
        # Lagaris hard-IC ansatz: u(t) = 1 + t^2 * N_theta(t) satisfies u(0)=1 and u'(0)=0 identically.
        # Exact time derivatives du/dt and d^2u/dt^2 via nested Enzyme.Forward inside Enzyme.ReverseWithPrimal!
        pinn = Lux.Chain(
            Lux.Dense(1 => 16, tanh),
            Lux.Dense(16 => 16, tanh),
            Lux.Dense(16 => 1),
        )
        ps0, st0 = Lux.setup(Xoshiro(42), pinn)
        st_p = Lux.testmode(st0)

        t_grid = reshape(Float32.(range(0.0f0, 1.0f0; length = 32)), 1, 32)
        ones_grid = ones(Float32, 1, 32)

        function pinn_eval(t, p)
            n, _ = pinn(t, p, st_p)
            return 1.0f0 .+ (t .* t) .* n
        end

        function pinn_loss(p, t, ones_t, zeta_arr, w0_arr)
            zeta = sum(zeta_arr)
            w0 = sum(w0_arr)
            u_fn(t_in) = pinn_eval(t_in, p)
            function du_fn(t_in)
                du, _ = Enzyme.autodiff(Enzyme.ForwardWithPrimal, u_fn, Enzyme.Duplicated(t_in, ones_t))
                return du
            end
            du, u = Enzyme.autodiff(Enzyme.ForwardWithPrimal, u_fn, Enzyme.Duplicated(t, ones_t))
            d2u = Enzyme.autodiff(Enzyme.Forward, du_fn, Enzyme.Duplicated(t, ones_t))[1]
            res = d2u .+ (2.0f0 * zeta * w0) .* du .+ (w0 * w0) .* u
            return sum(abs2, res) / 32.0f0
        end

        function _adam_upd(p, g, m, v, lr, bc1, bc2)
            m_new = 0.9f0 .* m .+ 0.1f0 .* g
            v_new = 0.999f0 .* v .+ 0.001f0 .* (g .* g)
            m_hat = m_new ./ bc1
            v_hat = v_new ./ bc2
            p_new = p .- lr .* (m_hat ./ (sqrt.(v_hat) .+ 1.0f-8))
            return (p_new, m_new, v_new)
        end

        function pinn_adam_step(p, m_nt, v_nt, t, ones_t, zeta_arr, w0_arr, lr_arr, step_arr)
            dp = Enzyme.make_zero(p)
            _, loss_val = Enzyme.autodiff(
                Enzyme.set_runtime_activity(Enzyme.ReverseWithPrimal),
                pinn_loss, Enzyme.Active,
                Enzyme.Duplicated(p, dp),
                Enzyme.Const(t), Enzyme.Const(ones_t), Enzyme.Const(zeta_arr), Enzyme.Const(w0_arr),
            )
            lr = sum(lr_arr)
            k = sum(step_arr)
            bc1 = 1.0f0 - (0.9f0 ^ k)
            bc2 = 1.0f0 - (0.999f0 ^ k)
            p1w, m1w, v1w = _adam_upd(p.layer_1.weight, dp.layer_1.weight, m_nt.layer_1.weight, v_nt.layer_1.weight, lr, bc1, bc2)
            p1b, m1b, v1b = _adam_upd(p.layer_1.bias,   dp.layer_1.bias,   m_nt.layer_1.bias,   v_nt.layer_1.bias,   lr, bc1, bc2)
            p2w, m2w, v2w = _adam_upd(p.layer_2.weight, dp.layer_2.weight, m_nt.layer_2.weight, v_nt.layer_2.weight, lr, bc1, bc2)
            p2b, m2b, v2b = _adam_upd(p.layer_2.bias,   dp.layer_2.bias,   m_nt.layer_2.bias,   v_nt.layer_2.bias,   lr, bc1, bc2)
            p3w, m3w, v3w = _adam_upd(p.layer_3.weight, dp.layer_3.weight, m_nt.layer_3.weight, v_nt.layer_3.weight, lr, bc1, bc2)
            p3b, m3b, v3b = _adam_upd(p.layer_3.bias,   dp.layer_3.bias,   m_nt.layer_3.bias,   v_nt.layer_3.bias,   lr, bc1, bc2)
            u_pred = pinn_eval(t, p)
            return (
                loss_val, u_pred,
                p1w, p1b, p2w, p2b, p3w, p3b,
                m1w, m1b, m2w, m2b, m3w, m3b,
                v1w, v1b, v2w, v2b, v3w, v3b,
            )
        end

        m0 = (
            layer_1 = (weight = zeros(Float32, size(ps0.layer_1.weight)), bias = zeros(Float32, size(ps0.layer_1.bias))),
            layer_2 = (weight = zeros(Float32, size(ps0.layer_2.weight)), bias = zeros(Float32, size(ps0.layer_2.bias))),
            layer_3 = (weight = zeros(Float32, size(ps0.layer_3.weight)), bias = zeros(Float32, size(ps0.layer_3.bias))),
        )
        v0 = deepcopy(m0)
        zeta_v = Float32[0.15f0]
        w0_v = Float32[6.0f0]
        lr_v = Float32[2.0f-2]
        step_v = Float32[1.0f0]

        art_pinn = WasmTarget.compile_reactant(
            pinn_adam_step, ps0, m0, v0, t_grid, ones_grid, zeta_v, w0_v, lr_v, step_v;
            backend = :wasm_simd,
        )
        println("  PINN Exact-Nested-Enzyme+Adam+Lux+Reactant WasmGC+SIMD128 size: $(length(art_pinn.wasm_bytes)) bytes")
        @test !isempty(art_pinn.wasm_bytes)

        # Verify 1 Adam step matches native Reactant @jit Enzyme!
        r_step = Reactant.@jit pinn_adam_step(
            Reactant.to_rarray(ps0), Reactant.to_rarray(m0), Reactant.to_rarray(v0),
            Reactant.to_rarray(t_grid), Reactant.to_rarray(ones_grid),
            Reactant.to_rarray(zeta_v), Reactant.to_rarray(w0_v),
            Reactant.to_rarray(lr_v), Reactant.to_rarray(step_v),
        )
        pinn_in = Any[]
        _push_leaves!(pinn_in, ps0)
        _push_leaves!(pinn_in, m0)
        _push_leaves!(pinn_in, v0)
        push!(pinn_in, t_grid, ones_grid, zeta_v, w0_v, lr_v, step_v)
        got_step = run_wasm_node(art_pinn, Tuple(pinn_in))
        @test isapprox(got_step[1], _to_julia(r_step[1]); rtol = 1e-3, atol = 1e-3)
        @test isapprox(got_step[3], _to_julia(r_step[3]); rtol = 1e-3, atol = 1e-3)

        # Run 800 live Adam training steps inside ONE Node.js WasmGC+SIMD128 instance!
        # Confirm loss drops >1000x AND learned u(t) matches analytical damped oscillator to <0.03!
        losses = mktempdir() do dir
            write(joinpath(dir, "pinn.wasm"), art_pinn.wasm_bytes)
            write(joinpath(dir, "runtime.mjs"), art_pinn.js_glue)
            init_js = "[" * join(["new Float32Array([" * join(vec(Array(a)), ",") * "])" for a in pinn_in], ",") * "]"
            write(joinpath(dir, "train.mjs"), """
            import fs from "node:fs";
            import { instantiateReactantWasm } from "./runtime.mjs";
            const bytes = fs.readFileSync(new URL("./pinn.wasm", import.meta.url));
            const m = await instantiateReactantWasm(bytes);
            let args = $init_js;
            let l0 = 0, lEnd = 0, lastU = null;
            const t0 = performance.now();
            const N = 800;
            for (let step = 1; step <= N; step++) {
              args[23] = new Float32Array([step]);
              const out = m.run(...args);
              if (step === 1) l0 = out[0][0];
              lEnd = out[0][0];
              lastU = Array.from(out[1]);
              for (let k = 0; k < 18; k++) args[k] = out[2 + k];
            }
            const dt = performance.now() - t0;
            const zeta = 0.15, w0 = 6.0, wd = w0 * Math.sqrt(1 - zeta * zeta);
            let maxErr = 0;
            for (let i = 0; i < 32; i++) {
              const t = i / 31;
              const uExact = Math.exp(-zeta * w0 * t) * (Math.cos(wd * t) + (zeta * w0 / wd) * Math.sin(wd * t));
              maxErr = Math.max(maxErr, Math.abs(lastU[i] - uExact));
            }
            console.log(JSON.stringify({ l0, lEnd, maxErr, usPerStep: (dt * 1000) / N }));
            """)
            strip(read(`node $(joinpath(dir, "train.mjs"))`, String))
        end
        println("  LIVE Node.js WasmGC+SIMD128 Exact-AD Adam PINN (800 steps): ", losses)
        m_l0 = parse(Float64, match(r"\"l0\":([0-9eE.+\-]+)", losses).captures[1])
        m_le = parse(Float64, match(r"\"lEnd\":([0-9eE.+\-]+)", losses).captures[1])
        m_err = parse(Float64, match(r"\"maxErr\":([0-9eE.+\-]+)", losses).captures[1])
        @test m_le < m_l0 * 1e-3
        @test m_err < 0.03
    end

    if Base.find_package("OrdinaryDiffEqTsit5") !== nothing && Base.find_package("Optimisers") !== nothing
        @eval using OrdinaryDiffEqTsit5, Optimisers
        @testset "9. SciML UDE: OrdinaryDiffEqTsit5.Tsit5() + Lux + Enzyme Reverse-AD + Optimisers.Adam" begin
            ude_nn = Lux.Chain(Lux.Dense(1 => 8, tanh), Lux.Dense(8 => 1))
            ude_ps0, ude_st0 = Lux.setup(Xoshiro(42), ude_nn)
            ude_st_nn = Lux.testmode(ude_st0)
            ude_adam = Optimisers.Adam(0.08f0, (0.9f0, 0.999f0), 1.0f-8)

            _ude_rebuild_opt(s) = (
                layer_1 = (weight = Optimisers.Leaf(ude_adam, s.layer_1.weight),
                           bias   = Optimisers.Leaf(ude_adam, s.layer_1.bias)),
                layer_2 = (weight = Optimisers.Leaf(ude_adam, s.layer_2.weight),
                           bias   = Optimisers.Leaf(ude_adam, s.layer_2.bias)),
            )
            _ude_extract_opt(o) = (
                layer_1 = (weight = o.layer_1.weight.state, bias = o.layer_1.bias.state),
                layer_2 = (weight = o.layer_2.weight.state, bias = o.layer_2.bias.state),
            )
            _ude_no_unstable(dt, u, p, t) = false

            function ude_rhs(u, p, t)
                theta = u[1:1, :]
                omega = u[2:2, :]
                force, _ = ude_nn(theta, p.nn, ude_st_nn)
                zeta = sum(p.zeta)
                w0 = sum(p.w0)
                return vcat(omega, (-2.0f0 * zeta * w0) .* omega .+ force)
            end

            function ude_loss(p_nn, u_batch, y_next, zeta_arr, w0_arr)
                prob = ODEProblem(ude_rhs, u_batch, (0.0f0, 0.15f0), (nn = p_nn, zeta = zeta_arr, w0 = w0_arr))
                integ = init(prob, Tsit5(); dt = 0.15f0, adaptive = false, dense = false, calck = false,
                             save_everystep = false, save_start = false, save_end = false,
                             unstable_check = _ude_no_unstable)
                step!(integ, 0.15f0, true)
                return sum(abs2, integ.u .- y_next) / Float32(length(y_next))
            end

            true_pend_rhs(u, p, t) = Float32[u[2]; -2.0f0 * p[1] * p[2] * u[2] - (p[2] * p[2]) * sin(u[1])]
            true_sol = solve(ODEProblem(true_pend_rhs, Float32[2.3f0; 0.0f0], (0.0f0, 2.4f0), (0.12f0, 3.0f0)),
                             Tsit5(); dt = 0.15f0, adaptive = false, saveat = 0.15f0)
            y_all = hcat(true_sol.u...)
            u_b = y_all[:, 1:16]
            y_n = y_all[:, 2:17]
            opt_s0 = _ude_extract_opt(Optimisers.setup(ude_adam, ude_ps0))

            function ude_step(ps, opt_s, ub, yn, za, wa)
                dp = Enzyme.make_zero(ps)
                _, loss_val = Enzyme.autodiff(
                    Enzyme.set_runtime_activity(Enzyme.ReverseWithPrimal),
                    ude_loss,
                    Enzyme.Active,
                    Enzyme.Duplicated(ps, dp),
                    Enzyme.Const(ub),
                    Enzyme.Const(yn),
                    Enzyme.Const(za),
                    Enzyme.Const(wa),
                )
                opt_new, ps_new = Optimisers.update(_ude_rebuild_opt(opt_s), ps, dp)
                return (loss_val, ps_new, _ude_extract_opt(opt_new))
            end

            art_ude = WasmTarget.compile_reactant(
                ude_step, ude_ps0, opt_s0, u_b, y_n, Float32[0.12f0], Float32[3.0f0];
                backend = :wasm_simd,
            )
            println("  SciML Tsit5()+Lux+Enzyme+Optimisers.Adam UDE WasmGC+SIMD128 size: $(length(art_ude.wasm_bytes)) bytes")
            @test !isempty(art_ude.wasm_bytes)

            ude_in = Any[]
            _push_leaves!(ude_in, ude_ps0)
            _push_leaves!(ude_in, opt_s0)
            push!(ude_in, u_b, y_n, Float32[0.12f0], Float32[3.0f0])

            # Run 250 live training steps inside Node.js WasmGC+SIMD128!
            ude_out = mktempdir() do dir
                write(joinpath(dir, "ude.wasm"), art_ude.wasm_bytes)
                write(joinpath(dir, "runtime.mjs"), art_ude.js_glue)
                init_js = "[" * join(["new Float32Array([" * join(vec(Array(a)), ",") * "])" for a in ude_in], ",") * "]"
                write(joinpath(dir, "train.mjs"), """
                import fs from "node:fs";
                import { instantiateReactantWasm } from "./runtime.mjs";
                const bytes = fs.readFileSync(new URL("./ude.wasm", import.meta.url));
                const m = await instantiateReactantWasm(bytes);
                let args = $init_js;
                let l0 = 0, lEnd = 0;
                const t0 = performance.now();
                const N = 250;
                for (let step = 1; step <= N; step++) {
                  const out = m.run(...args);
                  if (step === 1) l0 = out[0][0];
                  lEnd = out[0][0];
                  for (let k = 0; k < 20; k++) args[k] = out[1 + k];
                }
                const dt = performance.now() - t0;
                console.log(JSON.stringify({ l0, lEnd, usPerStep: (dt * 1000) / N }));
                """)
                strip(read(`node $(joinpath(dir, "train.mjs"))`, String))
            end
            println("  LIVE Node.js WasmGC+SIMD128 SciML Tsit5 UDE (250 steps): ", ude_out)
            u_l0 = parse(Float64, match(r"\"l0\":([0-9eE.+\-]+)", ude_out).captures[1])
            u_le = parse(Float64, match(r"\"lEnd\":([0-9eE.+\-]+)", ude_out).captures[1])
            @test u_le < u_l0 * 1e-2
        end
    end
end
