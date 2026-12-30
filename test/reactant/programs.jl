# Ordinary programs: Lux, NNlib, linear algebra, statistics and random numbers, against native Reactant.

using Lux, Enzyme
const NNlib = Lux.NNlib

struct Holder{A,B}; first::A; second::B; end

@testset "programs" begin
    rng = Xoshiro(21)
    v = randn(rng, Float32, 7)
    x = randn(rng, Float32, 6, 5)
    iv = Int32[4, 2, 9, 1]

    @testset "Base and broadcasting" begin
        check((a, b) -> (atan.(a, b), hypot.(a, b), mod.(a, b), rem.(a, b), copysign.(a, b), muladd.(a, b, a)), v, reverse(v); rtol = 1e-5, label = "binary")
        check(a -> (sinh.(a), cosh.(a), asinh.(a), atan.(a), asin.(tanh.(a)), acos.(tanh.(a)), atanh.(tanh.(a) ./ 2), 2 .^ a, sinpi.(a), cbrt.(a)), v; rtol = 1e-4, label = "unary")
        check(a -> (div.(a, Int32(3)), fld.(a, Int32(-3)), mod.(a, Int32(3)), a .^ 3, a .<< 2), iv; label = "integer")
        check(a -> (cumsum(a), cumprod(a), diff(a), reverse(a), circshift(a, 2), vcat(a, a)), v; rtol = 1e-5, label = "scans")
        check(a -> (argmax(a; dims = 1), maximum(a; dims = 1), extrema(a), sum(a .> 0), any(a .> 1)), x; label = "searches")
        check((a, i) -> (a[i], a[i] .+ 1), v, Int32[1, 3, 2]; label = "indexing")
        check(a -> (b = copy(a); b[2:3] .= 0; b), v; label = "assignment")
        check(a -> round.(Int32, a), v; label = "round to Int32")
    end
    @testset "arguments changed in place" begin
        check(a -> (a .= 2 .* a; a), copy(v); label = "changed and returned")
        check(a -> (a .= 2 .* a; (sum(a), a, a)), copy(v); rtol = 1e-5, label = "changed and returned twice")
        seeded_twice(a, s) = (r = Reactant.ReactantRNG(s, "DEFAULT"); (a .+ rand(r, Float32, 7), a .+ rand(r, Float32, 7)))
        check(seeded_twice, v, UInt64[17, 42]; rtol = 1e-6, changed = 1, label = "two draws")
        art = WasmTarget.compile_reactant((a, b) -> (b .+= a; sum(b)), copy(v), copy(v))
        total, b = run_artifact(art, [Any[v, v]])[1]
        @test b ≈ 2v && total[] ≈ 2sum(v)    # the result, then the changed argument
    end
    @testset "a struct of arrays" begin
        art = WasmTarget.compile_reactant((a, h) -> Holder(a .+ 1f0, 2 .* h.first), v, Holder(copy(v), copy(v)))
        first_out, second_out = run_artifact(art, [Any[v, v, v]])[1]
        @test first_out ≈ v .+ 1 && second_out ≈ 2v
        # Reactant leaves out an argument returned as it came and an array's second place, and returns a view's whole array
        for (f, why) in ((a -> Holder(a, a .+ 1f0), "is an argument"), (a -> (b = a .+ 1f0; Holder(b, b)), "occurs twice"), (a -> Holder(a .+ 1f0, (a .* 2f0)'), "is a view"))
            text = try; WasmTarget.lower_reactant(f, v); ""; catch e; sprint(showerror, e); end
            @test occursin(why, text)
        end
    end
    @testset "Statistics" begin
        check(a -> median(a), x[:, 1]; label = "median")
        check(a -> (mean(a), var(a; dims = 1), std(a), mean(a; dims = 2)), x; rtol = 1e-5, label = "statistics")
    end
    @testset "complex numbers" begin
        c = randn(rng, ComplexF32, 8)
        check(a -> (a .* conj.(a) .+ exp.(a), abs2.(a), real.(a), imag.(a), sum(a)), c; rtol = 1e-5, label = "complex")
        check((a, b) -> a * b, randn(rng, ComplexF64, 4, 3), randn(rng, ComplexF64, 3, 5); rtol = 1e-12, label = "complex matmul")
    end
    @testset "Float16" begin
        check(a -> (a .* 2 .+ 1, sum(a), exp.(a), maximum(a)), Float16.(v); rtol = 5e-3, label = "Float16")
    end
    @testset "random numbers" begin
        # the generator's state is an argument, so both runs draw from the same seed
        seeded(a, s) = (r = Reactant.ReactantRNG(s, "DEFAULT"); a .+ rand(r, Float32, 7))
        check(seeded, v, UInt64[17, 42]; rtol = 1e-6, changed = 1, label = "rand")
        normal(a, s) = (r = Reactant.ReactantRNG(s, "DEFAULT"); a .+ randn(r, Float32, 7))
        check(normal, v, UInt64[17, 42]; rtol = 1e-4, changed = 1, label = "randn")
    end
    @testset "NNlib" begin
        im = rand(rng, Float32, 4, 4, 2, 1)
        w = randn(rng, Float32, 3, 3, 1, 2)
        check(a -> NNlib.meanpool(a, (3, 3); pad = 1), im; rtol = 1e-5, label = "meanpool")
        up = Lux.ConvTranspose((3, 3), 2 => 1; stride = 2)
        ups, ust = Lux.setup(Xoshiro(6), up)
        check((a, p) -> first(up(a, p, ust)), im, ups; rtol = 1e-4, label = "transposed convolution")
        check((a, w) -> NNlib.depthwiseconv(a, w), im, w; rtol = 1e-4, label = "depthwiseconv")
        check(a -> (NNlib.upsample_nearest(a, (2, 2)), NNlib.upsample_bilinear(a, (2, 2))), im; rtol = 1e-4, label = "upsample")
        check(a -> (NNlib.elu.(a), NNlib.selu.(a), NNlib.mish.(a), NNlib.leakyrelu.(a), NNlib.hardsigmoid.(a), NNlib.softsign.(a), NNlib.logsigmoid.(a), NNlib.gelu_erf.(a)), v; rtol = 1e-4, label = "activations")
        check(a -> first(NNlib.dot_product_attention(a, a, a; nheads = 2)), rand(rng, Float32, 4, 5, 2); backends = BOTH, rtol = 1e-4, label = "attention")
        check((a, i) -> (NNlib.gather(a, i), NNlib.scatter(+, a[:, 1:3], i; dstsize = (6, 3))), x, Int32[1, 3, 1]; rtol = 1e-5, label = "gather and scatter")
    end
    @testset "Lux: $name" for (name, model, inp) in (
        ("BatchNorm", Lux.Chain(Lux.Conv((3, 3), 2 => 4), Lux.BatchNorm(4, relu)), randn(rng, Float32, 6, 6, 2, 3)),
        ("GroupNorm", Lux.Chain(Lux.Conv((3, 3), 2 => 4), Lux.GroupNorm(4, 2)), randn(rng, Float32, 6, 6, 2, 3)),
        ("LSTM", Lux.Recurrence(Lux.LSTMCell(3 => 5)), randn(rng, Float32, 3, 6, 2)),
        ("GRU", Lux.Recurrence(Lux.GRUCell(3 => 5)), randn(rng, Float32, 3, 6, 2)),
        ("Embedding", Lux.Chain(Lux.Embedding(9 => 4), Lux.Dense(4 => 2)), iv),
    )
        ps, st = Lux.setup(Xoshiro(4), model)
        check((x, p) -> first(model(x, p, st)), inp, ps; backends = BOTH, rtol = 1e-4, label = name)
    end
    @testset "a training step with BatchNorm in training mode" begin
        model = Lux.Chain(Lux.Dense(3 => 8, tanh), Lux.BatchNorm(8), Lux.Dense(8 => 1))
        ps, st = Lux.setup(Xoshiro(4), model)
        loss(p, x, y) = sum(abs2, first(model(x, p, st)) .- y)
        g(p, x, y) = Enzyme.gradient(Enzyme.Reverse, Enzyme.Const(loss), p, Enzyme.Const(x), Enzyme.Const(y))[1]
        check(g, ps, randn(rng, Float32, 3, 12), randn(rng, Float32, 1, 12); rtol = 1e-3, label = "training step")
    end
    @testset "what the JavaScript checks" begin
        # more than the 64 KiB a memory starts with
        check(a -> sum(a; dims = 1), randn(rng, 150, 150); rtol = 1e-12, label = "large input")
        art = WasmTarget.compile_reactant((a, b) -> a .+ b, Float32[1, 2, 3], Float32[4, 5, 6])
        @test_throws "Input 1 holds 2 elements, expected 3" run_artifact(art, [Any[Float32[1, 2, 3], Float32[1, 2]]])
    end
    @testset "bake" begin
        check_bake(art, inputs, ref) = @test agree(run_artifact(art, [inputs])[1], ref; rtol = 1e-6, atol = 0.0, label = "bake")
        f = (a, p, b) -> a .* p.w .+ p.c .- b
        p = (w = Float32[1, 2, 3], c = Float32[4, 5, 6])
        a, b = Float32[7, 8, 9], Float32[1, 1, 2]
        check_bake(WasmTarget.compile_reactant(f, a, p, b; bake = (2,)), Any[a, b], native(f, a, p, b))
        check_bake(WasmTarget.compile_reactant(f, a, p, b; bake = (1, 3)), Any[p.w, p.c], native(f, a, p, b))
        @test_throws ArgumentError WasmTarget.compile_reactant(f, a, p, b; bake = (4,))
    end
end

@testset "an entry of another name" begin
    local x = Float32[1, 2]
    for backend in (:wasm_simd, :webgpu)
        backend === :webgpu && !haskey(ENV, "WEBGPU_NODE") && continue
        local art = WasmTarget.compile_reactant(v -> v .+ 1.0f0, x; name = "predict", backend)
        @test only(only(run_artifact(art, [(x,)]))) == [2, 3]
    end
end
