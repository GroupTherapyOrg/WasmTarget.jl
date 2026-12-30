# The :webgpu backend, its kernels run on a real device: the `webgpu` package of npm (Dawn, the
# implementation in Chrome) installed under ENV["WEBGPU_NODE"]. Without it the kernels are only made.

using Lux, Enzyme
const NNlib = Lux.NNlib

const HAS_GPU = haskey(ENV, "WEBGPU_NODE")

function check_gpu(f, args...; rtol = 1e-4, atol = 1e-5, label = "", kw...)
    if HAS_GPU
        check(f, args...; backends = (:webgpu,), rtol = rtol, atol = atol, label = label, kw...)
    else
        @test !isempty(WasmTarget.compile_reactant(f, args...; backend = :webgpu).wasm_bytes)
    end
end
HAS_GPU || println("WEBGPU_NODE is not set: WGSL kernels are generated, not run")

@testset "WebGPU" begin
    rng = Xoshiro(11)
    @testset "integers: $T" for T in (Int8, Int16, Int32, UInt8, UInt16, UInt32)
        vals = T <: Signed ? T[0, 1, -1, 2, -2, 7, -7, 100, typemax(T), typemin(T), typemin(T) + 1] : T[0, 1, 2, 7, 100, typemax(T), typemax(T) - 1, (typemax(T) >> 1) + 1]
        a, b = pairs_of(vals)
        m = MLIR_NAME[T]
        check_gpu(binaries(["add", "subtract", "multiply", "divide", "remainder", "maximum", "minimum", "and", "or", "xor", "shift_left", "shift_right_logical", "shift_right_arithmetic"], m, length(a)), a, b; label = "int $T")
        check_gpu(unaries(["negate", "not", "count_leading_zeros", "popcnt", (T <: Signed ? ["abs", "sign"] : [])...], m, length(vals)), vals; label = "int unary $T")
        check_gpu(compares(m, length(a), T <: Signed ? "SIGNED" : "UNSIGNED"), a, b; label = "int compare $T")
        check_gpu(converts(m, length(vals), ["i8", "i16", "i32", "ui8", "ui16", "ui32", "i1", "f32"]), vals; label = "convert $T")
        check_gpu(binaries(["power"], m, 5), T[0, 2, 3, 7, typemax(T)], T[0, 5, 3, 2, 3]; label = "int power")
    end
    @testset "Float32" begin
        vals = Float32[0, 1, -1, 0.5, -2.5, 2.5, 3.5, 1f-4, -1f-4, 20, -20, 80, -80]
        check_gpu(unaries(["negate", "abs", "floor", "ceil", "round_nearest_even", "round_nearest_afz", "sign", "cbrt", "exponential", "exponential_minus_one", "logistic", "tanh"], "f32", length(vals)), vals; label = "unary")
        check_gpu(unaries(["sine", "cosine", "tan"], "f32", 5), Float32[0, 0.1, -1.25, 3, 1]; label = "trig")
        pos = Float32[1, 0.5, 2.5, 1f-4, 20, 1f10]
        check_gpu(unaries(["sqrt", "rsqrt", "log", "log_plus_one"], "f32", 6), pos; label = "log")
        a, b = pairs_of(vals)
        check_gpu(binaries(["add", "subtract", "multiply", "maximum", "minimum", "atan2"], "f32", length(a)), a, b; label = "binary")
        check_gpu(compares("f32", length(a), "FLOAT"), a, b; label = "compare")
        pa, pb = pairs_of(Float32[1, -1, 2, -2, 0.5, -3])
        check_gpu(binaries(["divide", "remainder"], "f32", length(pa)), pa, pb; label = "divide")
        ra, rb = pairs_of(Float32[1, 0.1, 0.7, -0.7, 3, 0.3, 1f10, 360, 6.2831855, 7f-3])
        check_gpu(binaries(["remainder"], "f32", length(ra)), ra, rb; label = "remainder")
        check_gpu((x, y) -> (rem.(x, y), mod.(x, y)), ra, rb; label = "rem and mod")
        check_gpu(binaries(["power"], "f32", 8), Float32[2, -2, -2, 3, 0.5, 9, 1, 0], Float32[3, 3, -2, -1, 0.5, 1.5, 7, 0]; label = "power")
        check_gpu(converts("f32", 8, ["i8", "i16", "i32", "ui8", "ui16", "ui32", "i1"]), Float32[0, 1.5, -1.5, 127.9, 300, -300, 70000, 1f10]; label = "convert")
    end
    @testset "shapes" begin
        x = randn(rng, Float32, 6, 5)
        check_gpu(a -> (permutedims(a), a[2:3, 1:2:5], reverse(a; dims = 1), vcat(a, 2 .* a), reshape(a, 5, 6), circshift(a, (1, 2))), x; label = "shapes")
        check_gpu((a, i) -> a[:, i], x, Int32[3, 1, 5]; label = "gather")
        check_gpu((a, i) -> a[:, i], x, Int64[3, 1, 5]; label = "Int64 indices")
        if HAS_GPU
            art = WasmTarget.compile_reactant((a, i) -> a[:, i], x, Int64[3, 1, 5]; backend = :webgpu)
            @test_throws "does not fit" run_artifact(art, [Any[x, Int64[3, 1, 2^40]]])
        end
        check_gpu((a, b) -> a .* b, x, randn(rng, Float32, 1, 5); label = "broadcast")
        check_gpu(a -> a .> 0, x; label = "Bool output")
        check_gpu((a, m) -> ifelse.(m, a, 0f0), x, rand(rng, Bool, 6, 5); label = "Bool input")
        check_gpu(a -> (a, a .+ 1), x; label = "argument returned")
        check_gpu(a -> a .+ 1, zeros(Float32, 0, 3); label = "empty")
        # (Reactant counts the array of no elements among those the function changes)
        check_gpu(a -> sum(a; dims = 1), zeros(Float32, 0, 3); label = "sum of nothing", changed = 1)
        check_gpu((a, b) -> a * b, zeros(Float32, 3, 0), zeros(Float32, 0, 2); label = "product over nothing")
        check_gpu(a -> [sum(a), prod(a)], x; label = "array of numbers")
    end
    @testset "reductions" begin
        x = randn(rng, Float32, 6, 5)
        check_gpu(a -> (sum(a), sum(a; dims = 1), maximum(a; dims = 2), prod(a; dims = 1), minimum(a)), x; label = "reduce")
        # Int64 positions and counts, held in 32 bits
        check_gpu(a -> (argmax(a; dims = 1), findmax(a; dims = 2), argmin(a), sum(a .> 0)), x; label = "argmax and count")
        im = randn(rng, Float32, 8, 8, 3, 2)
        check_gpu(a -> (NNlib.maxpool(a, (2, 2)), NNlib.meanpool(a, (3, 3); pad = 1)), im; label = "pooling")
    end
    @testset "products and convolutions" begin
        check_gpu((a, b) -> a * b, randn(rng, Float32, 33, 40), randn(rng, Float32, 40, 17); label = "matmul")
        check_gpu((a, b) -> a' * b, randn(rng, Float32, 40, 33), randn(rng, Float32, 40, 17); label = "adjoint matmul")
        check_gpu((a, b) -> NNlib.batched_mul(a, b), randn(rng, Float32, 5, 4, 3), randn(rng, Float32, 4, 6, 3); label = "batched")
        im = randn(rng, Float32, 9, 9, 4, 2)
        check_gpu((a, w) -> NNlib.conv(a, w; pad = 1, stride = 2, dilation = 2), im, randn(rng, Float32, 3, 3, 4, 6); label = "conv")
        check_gpu((a, w) -> NNlib.conv(a, w; groups = 2), im, randn(rng, Float32, 3, 3, 2, 6); label = "grouped conv")
        up = Lux.ConvTranspose((3, 3), 4 => 5; stride = 2)
        ups, ust = Lux.setup(Xoshiro(6), up)
        check_gpu((a, p) -> first(up(a, p, ust)), im, ups; label = "transposed conv")
    end
    @testset "more than 65535 workgroups" begin
        n = 64 * 65535 + 100
        check_gpu(a -> a .* 2f0, collect(Float32, 1:n); label = "large")
    end
    @testset "a Lux model and its gradient" begin
        model = Lux.Chain(Lux.Conv((3, 3), 1 => 4, relu; pad = 1), Lux.MeanPool((2, 2)), Lux.FlattenLayer(), Lux.Dense(64 => 8, gelu), Lux.LayerNorm((8,)), Lux.Dense(8 => 3))
        ps, st = Lux.setup(Xoshiro(2), model)
        st = Lux.testmode(st)
        im = randn(rng, Float32, 8, 8, 1, 5)
        check_gpu((x, p) -> NNlib.softmax(first(model(x, p, st))), im, ps; label = "Lux CNN")
        mlp = Lux.Chain(Lux.Dense(4 => 16, tanh), Lux.Dense(16 => 2))
        mps, mst = Lux.setup(Xoshiro(3), mlp)
        loss(p, x, y) = sum(abs2, first(mlp(x, p, mst)) .- y)
        g(p, x, y) = Enzyme.gradient(Enzyme.Reverse, Enzyme.Const(loss), p, Enzyme.Const(x), Enzyme.Const(y))[1]
        check_gpu(g, mps, randn(rng, Float32, 4, 10), randn(rng, Float32, 2, 10); rtol = 1e-3, label = "gradient")
    end
    @testset "the error function" begin
        check_gpu(a -> NNlib.gelu_erf.(a), Float32[0, 1, -1, 2]; label = "gelu_erf")
    end
    @testset "refused" begin
        @test refused(a -> a .+ 1, randn(rng, 3); backend = :webgpu, words = ("Float64",))
        @test refused(a -> Float64.(a) .+ 1, randn(rng, Float32, 3); backend = :webgpu, words = ("Float64",))
        @test refused(a -> a .+ 1, Int64[1, 2]; backend = :webgpu, words = ("Int64", "Int32"))
        @test refused(a -> a .+ 1, Float16[1, 2]; backend = :webgpu, words = ("Float16",))
        @test refused(sort, randn(rng, Float32, 5); backend = :webgpu, words = ("stablehlo.sort", ":wasm_simd"))
    end
end
